# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
#
# SPDX-License-Identifier: Apache-2.0

module OpenTelemetry
  module SDK
    # The Metrics module contains the OpenTelemetry metrics reference
    # implementation.
    module Metrics
      # {MeterProvider} is the SDK implementation of {OpenTelemetry::Metrics::MeterProvider}.
      # rubocop:disable-next Metrics/ClassLength
      class MeterProvider < OpenTelemetry::Metrics::MeterProvider
        EMPTY_ATTRIBUTES = {}.freeze
        READER_OWNERS = ObjectSpace::WeakMap.new
        READER_OWNERS_MUTEX = Mutex.new
        READER_OWNERSHIP_ERROR = 'MetricReader cannot be registered with more than one MeterProvider'

        private_constant :READER_OWNERS, :READER_OWNERS_MUTEX, :READER_OWNERSHIP_ERROR

        Key = Struct.new(:name, :version, :attributes, :schema_url)
        private_constant(:Key)

        attr_reader :resource, :metric_readers, :registered_views, :exemplar_filter

        def initialize(resource: OpenTelemetry::SDK::Resources::Resource.create)
          @mutex = Mutex.new
          @meter_registry = {}
          @stopped = false
          @metric_readers = []
          @resource = resource
          @registered_views = []
          exemplar_filter_setup
        end

        # Returns a {Meter} instance.
        #
        # @param [String] name Instrumentation scope name
        # @param [optional String] version Instrumentation scope version
        # @param [optional Hash{String => String, Numeric, Boolean, Array<String, Numeric, Boolean>}] attributes
        #   Instrumentation scope attributes
        # @param [optional String] schema_url Instrumentation scope schema URL
        #
        # @return [Meter]
        def meter(name, version: nil, attributes: nil, schema_url: nil)
          version ||= ''
          attributes = attributes&.dup&.freeze || EMPTY_ATTRIBUTES
          schema_url = schema_url&.dup&.freeze || ''

          if @stopped
            OpenTelemetry.logger.warn 'calling MeterProvider#meter after shutdown, a noop meter will be returned.'
            OpenTelemetry::Metrics::Meter.new
          else
            OpenTelemetry.logger.warn "Invalid meter name provided: #{name.nil? ? 'nil' : 'empty'} value" if name.to_s.empty?
            @mutex.synchronize { @meter_registry[Key.new(name, version, attributes, schema_url)] ||= Meter.new(name, version, self, attributes: attributes, schema_url: schema_url) }
          end
        end

        # Attempts to stop all the activity for this {MeterProvider}.
        #
        # Calls MetricReader#shutdown for all registered MetricReaders.
        #
        # After this is called all the newly created {Meter}s will be no-op.
        #
        # @param [optional Numeric] timeout An optional timeout in seconds.
        # @return [Integer] Export::SUCCESS if no error occurred, Export::FAILURE if
        #   a non-specific failure occurred, Export::TIMEOUT if a timeout occurred.
        def shutdown(timeout: nil)
          @mutex.synchronize do
            if @stopped
              OpenTelemetry.logger.warn('calling MetricProvider#shutdown multiple times.')
              Export::FAILURE
            else
              start_time = OpenTelemetry::Common::Utilities.timeout_timestamp
              results = @metric_readers.map do |metric_reader|
                remaining_timeout = OpenTelemetry::Common::Utilities.maybe_timeout(timeout, start_time)
                if remaining_timeout&.zero?
                  Export::TIMEOUT
                else
                  metric_reader.shutdown(timeout: remaining_timeout)
                end
              end

              @stopped = true
              results.max || Export::SUCCESS
            end
          end
        end

        # This method provides a way for provider to notify the registered
        # {MetricReader} instances, so they can do as much as they could to consume
        # or send the metrics. Note: unlike Push Metric Exporter which can send data on
        # its own schedule, Pull Metric Exporter can only send the data when it is
        # being asked by the scraper, so ForceFlush would not make much sense.
        #
        # @param [optional Numeric] timeout An optional timeout in seconds.
        # @return [Integer] Export::SUCCESS if no error occurred, Export::FAILURE if
        #   a non-specific failure occurred, Export::TIMEOUT if a timeout occurred.
        def force_flush(timeout: nil)
          @mutex.synchronize do
            if @stopped
              Export::SUCCESS
            else
              start_time = OpenTelemetry::Common::Utilities.timeout_timestamp
              results = @metric_readers.map do |metric_reader|
                remaining_timeout = OpenTelemetry::Common::Utilities.maybe_timeout(timeout, start_time)
                if remaining_timeout&.zero?
                  Export::TIMEOUT
                else
                  metric_reader.force_flush(timeout: remaining_timeout)
                end
              end

              results.max || Export::SUCCESS
            end
          end
        end

        # Adds a new MetricReader to this {MeterProvider}.
        #
        # @param metric_reader the new MetricReader to be added.
        def add_metric_reader(metric_reader)
          @mutex.synchronize do
            if @stopped
              OpenTelemetry.logger.warn('calling MetricProvider#add_metric_reader after shutdown.')
            else
              register_metric_reader(metric_reader)
              metric_reader.register_resource(@resource) if metric_reader.respond_to?(:register_resource)
              @metric_readers.push(metric_reader)
              @meter_registry.each_value { |meter| meter.add_metric_reader(metric_reader) }
            end

            nil
          end
        end

        def register_metric_reader(metric_reader)
          READER_OWNERS_MUTEX.synchronize do
            owner = READER_OWNERS[metric_reader]
            raise ArgumentError, READER_OWNERSHIP_ERROR if owner && !owner.equal?(self)

            READER_OWNERS[metric_reader] = self
          end

          metric_reader.register_meter_provider(self) if metric_reader.respond_to?(:register_meter_provider)
        end
        private :register_metric_reader

        # @api private
        #
        # Returns the reader's preferred aggregation classes, or nil for a reader that
        # does not provide any. Readers are duck typed, so the method may be absent.
        def self.reader_config(metric_reader)
          metric_reader.default_aggregation if metric_reader.respond_to?(:default_aggregation)
        end

        # @api private
        def register_synchronous_instrument(instrument)
          @mutex.synchronize do
            @metric_readers.each do |mr|
              instrument.register_with_new_metric_store(mr.metric_store, default_aggregation: MeterProvider.reader_config(mr))
            end
          end
        end
        alias register_asynchronous_instrument register_synchronous_instrument

        # Selects the exemplar filter class based on the OTEL_METRICS_EXEMPLAR_FILTER env var.
        def exemplar_filter_setup
          case ENV.fetch('OTEL_METRICS_EXEMPLAR_FILTER', nil)
          when 'always_on'
            @exemplar_filter = Exemplar::AlwaysOnExemplarFilter
          when nil, '', 'trace_based'
            @exemplar_filter = Exemplar::TraceBasedExemplarFilter
          when 'always_off'
            @exemplar_filter = Exemplar::AlwaysOffExemplarFilter
          else
            OpenTelemetry.logger.warn("OTEL_METRICS_EXEMPLAR_FILTER #{ENV.fetch('OTEL_METRICS_EXEMPLAR_FILTER', nil)} is not part of the provided exemplar filters. Using trace_based.")
            @exemplar_filter = Exemplar::TraceBasedExemplarFilter
          end
        end

        # Adds a new exemplar_filter to replace exist exemplar_filter
        # Default to TraceBasedExemplarFilter
        #
        # @param exemplar_filter the new ExemplarFilter to be added.
        def enable_exemplar_filter(exemplar_filter: Exemplar::TraceBasedExemplarFilter)
          @exemplar_filter = exemplar_filter
        end

        # turn off exemplar_filter by setting the exemplar_fitler to AlwaysOffExemplarFilter
        def disable_exemplar_filter
          @exemplar_filter = Exemplar::AlwaysOffExemplarFilter
        end

        # A View provides SDK users with the flexibility to customize the metrics that are output by the SDK.
        #
        # Example:
        #
        #   OpenTelemetry.meter_provider.add_view('test', :aggregation => Aggregation::Drop.new,
        #                                         :type => :counter, :unit => 'smidgen',
        #                                         :meter_name => 'test', :meter_version => '1.0')
        #
        #
        # @param [String] name Name of the view.
        # @param [optional Hash] options For more precise matching, {View} and {MetricsStream}
        #   options may include:
        #     aggregation: An instance of an aggregation class, e.g. {ExplicitBucketHistogram}, {Sum}, {LastValue}
        #     type: A Symbol representing the instrument kind, e.g. :observable_gauge, :counter
        #     unit: A String matching an instrumentation unit, e.g. 'smidgen'
        #     meter_name: A String matching a meter name, e.g. meter_provider.meter('sample_meter_name', version: '1.2.0'), would be 'sample_meter_name'
        #     meter_version: A String matching a meter version, e.g. meter_provider.meter('sample_meter_name', version: '1.2.0'), would be '1.2.0'
        #     meter_schema_url: A String matching a meter schema URL, e.g. meter_provider.meter('sample_meter_name', schema_url: 'https://opentelemetry.io/schemas/1.45.0'), would be 'https://opentelemetry.io/schemas/1.45.0'
        #     attribute_keys: The measurement attribute keys to keep in the metric stream. Accepts either
        #       an Array of keys to keep, e.g. ['http.method'], or a Hash of an allow-list and an
        #       exclude-list, e.g. { included: ['http.method'], excluded: ['http.url'] }. Attributes whose
        #       keys are not allowed are dropped from the stream. If omitted, all attributes are kept.
        #       A key that is both included and excluded is treated as excluded and a warning is logged.
        #     aggregation_cardinality_limit: An Integer limiting the number of data points the view emits
        #       per collection, e.g. 1000
        #
        # @return [nil] returns nil
        #
        def add_view(name, **)
          @mutex.synchronize do
            if @stopped
              OpenTelemetry.logger.warn('calling MetricProvider#add_view after shutdown.')
            else
              view = View::RegisteredView.new(name, **)
              @registered_views += [view]
              @meter_registry.each_value { |meter| meter.add_view(view) }
            end

            nil
          end
        end
      end
    end
  end
end
