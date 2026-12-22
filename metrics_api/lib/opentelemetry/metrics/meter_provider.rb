# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
#
# SPDX-License-Identifier: Apache-2.0

module OpenTelemetry
  module Metrics
    # No-op implementation of a meter provider.
    class MeterProvider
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
        @meter ||= Meter.new
      end
    end
  end
end
