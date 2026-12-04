# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
# SPDX-License-Identifier: Apache-2.0

module OpenTelemetry
  module Config
    # Builds components nested in a provider's configuration, using built-in
    # components and registered providers alike. Passed to
    # {ComponentProvider#create}.
    #
    # @example A span processor that wraps any configured exporter
    #   def create(properties, components)
    #     exporter = components.span_exporter(properties.properties('exporter'))
    #     MyProcessor.new(exporter)
    #   end
    class Components
      # @param properties [OpenTelemetry::ConfigProperties, nil] a SpanExporter configuration
      # @raise [ArgumentError] if the configuration is missing or invalid
      def span_exporter(properties)
        Trace.build_span_exporter(Model::SpanExporter.from_hash(properties&.to_h))
      end

      # @param properties [OpenTelemetry::ConfigProperties, nil] a Sampler configuration
      # @raise [ArgumentError] if the configuration is invalid
      def sampler(properties)
        Trace.build_sampler(Model::Sampler.from_hash(properties&.to_h))
      end

      # @param properties [OpenTelemetry::ConfigProperties, nil] a LogRecordExporter configuration
      # @raise [ArgumentError] if the configuration is missing or invalid
      def log_record_exporter(properties)
        Logs.build_log_record_exporter(Model::LogRecordExporter.from_hash(properties&.to_h))
      end
    end
  end
end
