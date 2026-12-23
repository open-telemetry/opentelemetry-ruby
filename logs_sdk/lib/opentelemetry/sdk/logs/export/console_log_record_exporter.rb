# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
#
# SPDX-License-Identifier: Apache-2.0

module OpenTelemetry
  module SDK
    module Logs
      module Export
        # Outputs {LogRecordData} to the console.
        #
        # This exporter is intended for debugging and learning purposes. It is not recommended for production use. The output format is not standardized and can change at any time.
        class ConsoleLogRecordExporter
          def initialize
            @stopped = false
          end

          # Exports the supplied log records to standard output.
          def export(log_records, timeout: nil)
            return FAILURE if @stopped

            Array(log_records).each { |s| pp s }

            SUCCESS
          end

          # Flushes any buffered log records.
          def force_flush(timeout: nil)
            SUCCESS
          end

          # Shuts down the exporter.
          def shutdown(timeout: nil)
            @stopped = true
            SUCCESS
          end
        end
      end
    end
  end
end
