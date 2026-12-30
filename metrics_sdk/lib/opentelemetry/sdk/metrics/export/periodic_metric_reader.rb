# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
#
# SPDX-License-Identifier: Apache-2.0

module OpenTelemetry
  module SDK
    module Metrics
      module Export
        # PeriodicMetricReader provides a minimal example implementation.
        class PeriodicMetricReader < MetricReader # rubocop:disable Metrics/ClassLength
          # Returns a new instance of the {PeriodicMetricReader}.
          #
          # @param [Integer] export_interval_millis the maximum interval time.
          #   Defaults to the value of the OTEL_METRIC_EXPORT_INTERVAL environment
          #   variable, if set, or 60_000.
          # @param [Integer] export_timeout_millis the maximum export timeout.
          #   Defaults to the value of the OTEL_METRIC_EXPORT_TIMEOUT environment
          #   variable, if set, or 30_000.
          # @param [optional Integer] max_export_batch_size the maximum number of
          #   metric data points provided to a single export. When nil, collected
          #   metrics are exported in a single batch.
          # @param [MetricReader] exporter the (duck type) MetricReader to where the
          #   recorded metrics are pushed after certain interval.
          #
          # @return a new instance of the {PeriodicMetricReader}.
          def initialize(export_interval_millis: Float(ENV.fetch('OTEL_METRIC_EXPORT_INTERVAL', 60_000)),
                         export_timeout_millis: Float(ENV.fetch('OTEL_METRIC_EXPORT_TIMEOUT', 30_000)),
                         max_export_batch_size: nil,
                         exporter: nil,
                         aggregation_cardinality_limit: nil,
                         metric_producers: [],
                         metric_filter: nil)
            raise ArgumentError, 'max_export_batch_size must be a positive Integer' unless max_export_batch_size.nil? || (max_export_batch_size.is_a?(Integer) && max_export_batch_size.positive?)

            # The exporter knows what the destination prefers, so this reader defers to it.
            super(aggregation_cardinality_limit: aggregation_cardinality_limit,
                  default_aggregation: (exporter.default_aggregation if exporter.respond_to?(:default_aggregation)),
                  metric_producers: metric_producers,
                  metric_filter: metric_filter,
                  timeout: export_timeout_millis / 1000.0)

            @export_interval = export_interval_millis / 1000.0
            @export_timeout = export_timeout_millis / 1000.0
            @max_export_batch_size = max_export_batch_size
            @exporter = exporter
            @thread   = nil
            @continue = false
            @mutex = Mutex.new
            @condition = ConditionVariable.new
            @export_mutex = Mutex.new

            start
          end

          # Waits for the worker to stop before flushing and shutting down the exporter.
          # If the wait times out, the exporter is not flushed or shut down.
          #
          # @param [optional Numeric] timeout An optional timeout in seconds.
          #   When omitted, the wait for the worker uses the export interval.
          # @return [Integer] SUCCESS if no error occurred, FAILURE if a
          #   non-specific failure occurred, TIMEOUT if a timeout occurred.
          def shutdown(timeout: nil)
            return Export::FAILURE if @stopped

            start_time = OpenTelemetry::Common::Utilities.timeout_timestamp
            thread = lock do
              @continue = false # force termination in next iteration
              @condition.signal
              @thread
            end
            return Export::TIMEOUT if thread && thread.join(timeout || @export_interval).nil?

            flush_result = @exporter.force_flush(timeout: OpenTelemetry::Common::Utilities.maybe_timeout(timeout, start_time)) if @exporter.respond_to?(:force_flush)
            worst_result(flush_result, @exporter.shutdown(timeout: OpenTelemetry::Common::Utilities.maybe_timeout(timeout, start_time)))
          rescue StandardError => e
            OpenTelemetry.handle_error(exception: e, message: 'Fail to shutdown PeriodicMetricReader.')
            Export::FAILURE
          ensure
            # Runs after the worker's final export so that collection is not dropped.
            # On a repeat call, super logs the already-shutdown warning.
            super
          end

          # Export all metrics to the configured `Exporter` that have not yet
          # been exported.
          #
          # This method should only be called in cases where it is absolutely
          # necessary, such as when using some FaaS providers that may suspend
          # the process after an invocation, but before the `PeriodicMetricReader` exports
          # the completed metrics.
          #
          # Reports the most severe status of the export and of the exporter's own
          # force_flush, as the spec requires ForceFlush to fail if either fails or times out.
          #
          # @param [optional Numeric] timeout An optional timeout in seconds.
          # @return [Integer] SUCCESS if no error occurred, FAILURE if a
          #   non-specific failure occurred, TIMEOUT if a timeout occurred.
          def force_flush(timeout: nil)
            start_time = OpenTelemetry::Common::Utilities.timeout_timestamp
            export_result = export(timeout:)

            # exporter force flush won't do anything since currently all exporter force_flush implementations
            # return immediately with success.
            flush_result = @exporter.force_flush(timeout: OpenTelemetry::Common::Utilities.maybe_timeout(timeout, start_time)) if @exporter.respond_to?(:force_flush)
            worst_result(export_result, flush_result)
          rescue StandardError
            Export::FAILURE
          end

          # Restarts the periodic export thread after a process fork.
          def after_fork
            @exporter.reset if @exporter.respond_to?(:reset)
            collect # move past previously reported metrics from parent process
            @thread = nil
            start
          end

          # Check both @thread and @continue object to determine if current
          # PeriodicMetricReader is still alive. If one of them is true/alive,
          # then PeriodicMetricReader is determined as alive
          def alive?
            @continue || @thread.alive?
          end

          private

          # Start a thread that continously export metrics within fixed duration.
          # The wait mechanism is using to check @mutex lock with conditional variable
          def start
            @continue = true
            if @exporter.nil?
              OpenTelemetry.logger.warn 'Missing exporter in PeriodicMetricReader.'
            elsif @thread&.alive?
              OpenTelemetry.logger.warn 'PeriodicMetricReader is still running. Please shutdown it if it needs to restart.'
            else
              @thread = Thread.new do
                while @continue
                  lock do
                    @condition.wait(@mutex, @export_interval)
                    export(timeout: @export_timeout)
                  end
                end
              end
            end
          end

          # Helper function for the defined exporter to export metrics.
          # It only exports nonempty collections that did not fail and have time remaining.
          # A collection timeout is reported even if partial metrics can be exported.
          # Collection and export share a single timeout budget.
          #
          # @param [optional Numeric] timeout An optional timeout in seconds.
          # @return [Integer] SUCCESS if no error occurred, FAILURE if a
          #   non-specific failure occurred, TIMEOUT if a timeout occurred.
          def export(timeout: nil)
            start_time = OpenTelemetry::Common::Utilities.timeout_timestamp
            @export_mutex.synchronize do
              timeout ||= @export_timeout
              collection = collect_with_result(timeout: timeout)
              return collection.status if collection.failure?

              collected_metrics = collection.metrics
              remaining_timeout = OpenTelemetry::Common::Utilities.maybe_timeout(timeout, start_time) unless collected_metrics.empty?
              if remaining_timeout&.zero?
                OpenTelemetry.handle_error(message: 'PeriodicMetricReader timed out while collecting metrics; skipped exporting them.')
                return Export::TIMEOUT
              end

              OpenTelemetry.logger.warn 'Timed out while collecting metrics' if collection.timeout?
              result_code = nil
              split_batches(collected_metrics).each_with_index do |batch, index|
                batch_timeout = index.zero? ? remaining_timeout : OpenTelemetry::Common::Utilities.maybe_timeout(timeout, start_time)
                if batch_timeout&.zero?
                  OpenTelemetry.handle_error(message: 'PeriodicMetricReader timed out while exporting metrics; skipped remaining batches.')
                  result_code = worst_result(result_code, Export::TIMEOUT)
                  break
                end

                batch_result = @exporter.export(batch, timeout: batch_timeout)
                report_result(batch_result)
                result_code = worst_result(result_code, batch_result)
              end
              worst_result(collection.status, result_code)
            end
          end

          # Splits collected metrics into ordered batches of at most
          # max_export_batch_size data points. A metric's data points may span
          # batches, but batches are never reordered or combined.
          def split_batches(metrics)
            return [] if metrics.empty?
            return [metrics] if @max_export_batch_size.nil? || total_data_points(metrics) <= @max_export_batch_size

            batches = []
            current = []
            current_size = 0

            metrics.each do |metric|
              points = metric.data_points
              if points.empty?
                current << metric
                next
              end

              offset = 0
              while offset < points.size
                if current_size == @max_export_batch_size
                  batches << current
                  current = []
                  current_size = 0
                end

                size = [@max_export_batch_size - current_size, points.size - offset].min
                chunk = points[offset, size]
                current << if chunk.size == points.size
                             metric
                           else
                             metric.dup.tap { |copy| copy.data_points = chunk }
                           end
                current_size += size
                offset += size
              end
            end

            batches << current unless current.empty?
            batches
          end

          def total_data_points(metrics)
            metrics.sum { |metric| metric.data_points.size }
          end

          # Returns the most severe of the given result codes (SUCCESS < FAILURE < TIMEOUT).
          # A nil or non-Integer result (nothing exported, or a duck-typed exporter
          # that reports no status) counts as SUCCESS.
          def worst_result(*results)
            results.map { |result| result.is_a?(Integer) ? result : Export::SUCCESS }.max
          end

          def report_result(result_code)
            OpenTelemetry.logger.debug 'Successfully exported metrics' if result_code == Export::SUCCESS
          end

          def lock(&)
            @mutex.synchronize(&)
          end
        end
      end
    end
  end
end
