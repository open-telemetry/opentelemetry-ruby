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
        # The MetricStore module provides SDK internal functionality that is not a part of the
        # public API.
        class MetricStore
          # @param [optional Integer, Hash{Symbol => Integer}] cardinality_limit the
          #   default cardinality limit for registered streams. An Integer applies to
          #   every instrument kind; a Hash is keyed by instrument kind, with an
          #   optional +:default+ key for kinds it omits (otherwise the SDK default).
          def initialize(cardinality_limit: nil)
            @mutex = Mutex.new
            @epoch_start_time = OpenTelemetry::Common::Utilities.time_in_nanoseconds
            @epoch_end_time = nil
            @metric_streams = []
            @cardinality_limit = cardinality_limit
          end

          # Collects a snapshot of metric data from all registered metric streams.
          def collect
            @mutex.synchronize do
              @epoch_end_time = OpenTelemetry::Common::Utilities.time_in_nanoseconds
              snapshot = @metric_streams.flat_map { |ms| ms.collect(@epoch_start_time, @epoch_end_time) }
              @epoch_start_time = @epoch_end_time

              snapshot
            end
          end

          # Registers a metric stream so it is included in future collections.
          def add_metric_stream(metric_stream)
            @mutex.synchronize do
              metric_stream.cardinality_limit = cardinality_limit_for(metric_stream.instrument_kind)
              @metric_streams = @metric_streams.dup.push(metric_stream)
              nil
            end
          end

          private

          def cardinality_limit_for(instrument_kind)
            return @cardinality_limit unless @cardinality_limit.is_a?(Hash)

            @cardinality_limit.fetch(instrument_kind) { @cardinality_limit[:default] }
          end
        end
      end
    end
  end
end
