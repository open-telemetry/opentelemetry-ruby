# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
#
# SPDX-License-Identifier: Apache-2.0

module OpenTelemetry
  module SDK
    module Metrics
      module Instrument
        # {SynchronousInstrument} contains the common functionality shared across
        # the synchronous instruments SDK instruments.
        class SynchronousInstrument
          attr_reader :exemplar_reservoir

          def initialize(name, unit, description, instrumentation_scope, meter_provider, exemplar_filter, exemplar_reservoir)
            @name = name
            @unit = unit
            @description = description
            @instrumentation_scope = instrumentation_scope
            @meter_provider = meter_provider
            @metric_streams = []
            @exemplar_filter = exemplar_filter || meter_provider.exemplar_filter
            @exemplar_reservoir = exemplar_reservoir

            meter_provider.register_synchronous_instrument(self)
          end

          # Returns whether this instrument is enabled for recording measurements.
          #
          # Returns false when every resulting metric stream uses the Drop aggregation,
          # otherwise true. Reflects Views registered after the instrument was created.
          #
          # @return [Boolean]
          def enabled?
            streams = @metric_streams
            streams.empty? || streams.any? { |ms| !ms.drop? }
          end

          # @api private
          def register_with_new_metric_store(metric_store, aggregation: nil, default_aggregation: nil)
            ms = OpenTelemetry::SDK::Metrics::State::MetricStream.new(
              @name,
              @description,
              @unit,
              instrument_kind,
              @meter_provider,
              @instrumentation_scope,
              aggregation,
              @exemplar_filter,
              @exemplar_reservoir,
              default_aggregation: default_aggregation
            )
            @metric_streams << ms
            metric_store.add_metric_stream(ms)
          end

          # @api private
          def register_view(view)
            @metric_streams.each { |ms| ms.register_view(view) }
          end

          private

          def update(value, attributes)
            @metric_streams.each { |ms| ms.update(value, attributes) }
          end
        end
      end
    end
  end
end
