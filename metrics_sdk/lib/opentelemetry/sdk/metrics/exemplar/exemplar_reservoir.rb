# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
#
# SPDX-License-Identifier: Apache-2.0

module OpenTelemetry
  module SDK
    module Metrics
      module Exemplar
        # ExemplarReservoir base class
        # Subclasses must implement offer and collect methods
        #
        # Implementations must make all methods safe for concurrent use. The
        # built-in reservoirs do not yet synchronize internally and rely on the
        # SDK serializing calls per metric stream (see
        # https://github.com/open-telemetry/opentelemetry-ruby/issues/2367).
        class ExemplarReservoir
          # Store the info into exemplars bucket
          #
          # @param [Numeric] value Value of the measurement
          # @param [Integer] timestamp Time of recording in nanoseconds
          # @param [Hash] attributes Complete set of Attributes of the measurement
          # @param [Context] context SpanContext of the measurement, which covers the Baggage and the current active Span.
          #
          # @return [Nil]
          def offer(value: nil, timestamp: nil, attributes: nil, context: nil)
            raise NotImplementedError, "#{self.class} must implement #offer"
          end

          # Return list of Exemplars based on given attributes
          #
          # @param [Hash] attributes Value of the measurement
          # @param [Symbol] aggregation_temporality Should remove the original exemplars or not, default delta
          #
          # @return [Array] exemplars Array of exemplars
          def collect(attributes: nil, aggregation_temporality: :delta)
            raise NotImplementedError, "#{self.class} must implement #collect"
          end

          # Called after dup to reset internal state before reuse for a new attribute set.
          # Subclasses that hold mutable per-attribute state must override this.
          def reset; end

          # Returns true if this reservoir never stores exemplars.
          # Used to skip the exemplar filter and timestamp lookups entirely.
          #
          # @return [Boolean]
          def noop?
            false
          end
        end
      end
    end
  end
end
