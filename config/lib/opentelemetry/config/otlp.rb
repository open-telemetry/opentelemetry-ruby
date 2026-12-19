# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
# SPDX-License-Identifier: Apache-2.0

require 'uri'

module OpenTelemetry
  module Config
    # Helpers shared by the OTLP exporter builders of every signal.
    module OTLP
      module_function

      # Converts the OTLP exporter headers (array of NameStringValuePair structs)
      # into a flat Hash. Falls back to the comma-separated headers_list string,
      # whose names and values are percent-decoded as in OTEL_EXPORTER_OTLP_HEADERS.
      def headers_to_hash(cfg)
        headers = {}

        Array(cfg.headers).each do |pair|
          headers[pair.name] = pair.value if pair&.name
        end

        if headers.empty? && cfg.headers_list.is_a?(String)
          cfg.headers_list.split(',').each do |entry|
            key, value = entry.strip.split('=', 2)
            headers[percent_decode(key)] = percent_decode(value) if key && value
          end
        end

        headers
      end

      # Returns +value+ percent-decoded, or unchanged when it is not valid
      # percent-encoding.
      def percent_decode(value)
        URI.decode_uri_component(value)
      rescue ArgumentError
        value
      end
    end

    private_constant :OTLP
  end
end
