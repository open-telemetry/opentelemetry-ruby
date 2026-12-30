# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
#
# SPDX-License-Identifier: Apache-2.0

module OpenTelemetry
  module SDK
    module Metrics
      module State
        # @api private
        #
        # The AsynchronousMetricStream class provides SDK internal functionality that is not a part of the
        # public API. It extends MetricStream to support asynchronous instruments.
        class AsynchronousMetricStream < MetricStream
          DEFAULT_TIMEOUT = 30

          def initialize(
            name,
            description,
            unit,
            instrument_kind,
            meter_provider,
            instrumentation_scope,
            aggregation,
            callback,
            timeout,
            attributes,
            exemplar_filter,
            exemplar_reservoir,
            default_aggregation: nil,
            start_time: nil
          )
            # Call parent constructor with common parameters
            super(name, description, unit, instrument_kind, meter_provider, instrumentation_scope, aggregation, exemplar_filter, exemplar_reservoir,
                  default_aggregation: default_aggregation)

            # Initialize asynchronous-specific attributes
            @callback = callback
            @start_time = start_time || OpenTelemetry::Common::Utilities.time_in_nanoseconds
            @timeout = timeout
            @attributes = attributes
            @first_collection = true
          end

          # When collect, if there are asynchronous SDK Instruments involved, their callback functions will be triggered.
          # Related spec: https://github.com/open-telemetry/opentelemetry-specification/blob/main/specification/metrics/sdk.md#collect
          # invoke_callback will update the data_points in aggregation
          def collect(start_time, end_time)
            invoke_callback(@timeout, @attributes)

            data_point_start_time = @mutex.synchronize do
              if @first_collection
                @first_collection = false
                @start_time
              end
            end

            # Call parent collect method for the core collection logic
            super(start_time, end_time, data_point_start_time: data_point_start_time)
          end

          # Invokes each registered callback once and records the values they observe. The stream
          # stays locked throughout, so observations are recorded in the order they were made.
          #
          # The callbacks together report the instrument's current value for these attributes, so
          # their values are summed into a single observation. Aggregations that understand
          # absolute observations (Sum) record it with #observe; the others receive each value.
          def invoke_callback(timeout, attributes)
            @mutex.synchronize do
              values = @callback.filter_map do |cb|
                value = safe_guard_callback(cb, timeout: timeout)
                value if value.is_a?(Numeric) # ignore if value is not valid number
              end

              if @registered_views.empty?
                resolved_cardinality_limit = resolve_cardinality_limit(nil)
                record_observation(@default_aggregation, values, attributes, @data_points, resolved_cardinality_limit)
              else
                @registered_views.each do |view, data_points|
                  next unless view.valid_aggregation?

                  resolved_cardinality_limit = resolve_cardinality_limit(view)
                  record_observation(view.aggregation, values, view.filter_attributes(attributes), data_points, resolved_cardinality_limit)
                end
              end
            end
          end

          private

          def record_observation(aggregation, values, attributes, data_points, cardinality_limit)
            values = values.reject(&:negative?) if aggregation.respond_to?(:monotonic?) && aggregation.monotonic?
            return if values.empty?

            if aggregation.respond_to?(:observe)
              total = values.sum
              aggregation.observe(total, attributes, data_points, cardinality_limit, exemplar_offer: should_offer_exemplar?(total, attributes))
            else
              values.each do |value|
                aggregation.update(value, attributes, data_points, cardinality_limit, exemplar_offer: should_offer_exemplar?(value, attributes))
              end
            end
          end

          def safe_guard_callback(callback, timeout: DEFAULT_TIMEOUT)
            result = nil
            thread = Thread.new do
              result = callback.call
            rescue StandardError => e
              OpenTelemetry.handle_error(exception: e, message: 'Error invoking callback.')
              result = :error
            end

            unless thread.join(timeout)
              thread.kill
              OpenTelemetry.handle_error(message: "Timeout while invoking callback after #{timeout} seconds")
              return nil
            end

            result == :error ? nil : result
          rescue StandardError => e
            OpenTelemetry.handle_error(exception: e, message: 'Unexpected error in callback execution.')
            nil
          end
        end
      end
    end
  end
end
