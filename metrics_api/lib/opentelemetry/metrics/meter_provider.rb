# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
#
# SPDX-License-Identifier: Apache-2.0

module OpenTelemetry
  module Metrics
    # No-op implementation of a meter provider.
    #
    # Implementations must make all methods safe for concurrent use.
    class MeterProvider
      # Returns a {Meter} instance.
      #
      # @param [String] name Instrumentation scope name
      # @param [optional String] version Instrumentation scope version
      # @param [optional Hash{String => String, Numeric, Boolean, Array<String, Numeric, Boolean>}] attributes
      #   Instrumentation scope attributes
      #
      # @return [Meter]
      def meter(name, version: nil, attributes: nil)
        @meter ||= Meter.new
      end
    end
  end
end
