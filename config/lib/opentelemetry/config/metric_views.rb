# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
# SPDX-License-Identifier: Apache-2.0

module OpenTelemetry
  module Config
    # View builder for registering metric views from declarative config.
    module MetricViews
      INSTRUMENT_TYPES = %w[
        counter gauge histogram observable_counter observable_gauge observable_up_down_counter up_down_counter
      ].freeze
      MONOTONIC_INSTRUMENT_TYPES = %i[counter histogram observable_counter].freeze
      UP_DOWN_INSTRUMENT_TYPES = %i[up_down_counter observable_up_down_counter].freeze
      private_constant :INSTRUMENT_TYPES, :MONOTONIC_INSTRUMENT_TYPES, :UP_DOWN_INSTRUMENT_TYPES

      module_function

      # Registers a view on the meter provider from its selector and stream config.
      def add_view(meter_provider, view_cfg)
        selector = view_cfg.selector
        stream = view_cfg.stream
        raise ArgumentError, 'view requires a selector' unless selector
        raise ArgumentError, 'view requires a stream' unless stream

        type = build_instrument_type(selector.instrument_type)
        Metrics.warn_unsupported('selector.meter_schema_url') if selector.meter_schema_url
        Metrics.warn_unsupported('stream.name') if stream.name
        Metrics.warn_unsupported('stream.description') if stream.description

        opts = {
          aggregation: build_aggregation(stream.aggregation, type),
          type: type,
          unit: selector.unit,
          meter_name: selector.meter_name,
          meter_version: selector.meter_version,
          attribute_keys: build_attribute_keys(stream.attribute_keys),
          aggregation_cardinality_limit: stream.aggregation_cardinality_limit
        }.compact

        meter_provider.add_view(selector.instrument_name, **opts)
      end

      # Returns the view's attribute_keys option, or nil when unset or unsupported.
      # The SDK matches keys exactly, so wildcard patterns are ignored.
      def build_attribute_keys(cfg)
        return unless cfg

        unless OpenTelemetry::SDK::Metrics::View::RegisteredView.method_defined?(:filter_attributes)
          Metrics.warn_unsupported('stream.attribute_keys (requires opentelemetry-metrics-sdk >= 0.23.0)')
          return
        end

        keys = Array(cfg.included) + Array(cfg.excluded)
        if keys.any? { |key| key.match?(/[*?]/) }
          Metrics.warn_unsupported('stream.attribute_keys wildcard patterns')
          return
        end

        { included: cfg.included, excluded: cfg.excluded }.compact
      end

      # Converts a schema instrument type to the SDK instrument kind symbol.
      def build_instrument_type(name)
        return unless name
        raise ArgumentError, "unknown instrument_type #{name}" unless INSTRUMENT_TYPES.include?(name)

        name.to_sym
      end

      # Builds an SDK aggregation from config. A view without an SDK aggregation
      # drops its data, so default resolves from the selected instrument type.
      def build_aggregation(cfg, type)
        a = OpenTelemetry::SDK::Metrics::Aggregation

        if cfg&.drop
          a::Drop.new
        elsif cfg&.sum
          build_sum(type)
        elsif cfg&.last_value
          a::LastValue.new
        elsif (hist = cfg&.explicit_bucket_histogram)
          opts = { boundaries: hist.boundaries, record_min_max: hist.record_min_max }.compact
          a::ExplicitBucketHistogram.new(**opts)
        elsif (hist = cfg&.base2_exponential_bucket_histogram)
          opts = { max_scale: hist.max_scale, max_size: hist.max_size, record_min_max: hist.record_min_max }.compact
          a::ExponentialBucketHistogram.new(**opts)
        else
          build_default_aggregation(type)
        end
      end

      # Returns the aggregation the SDK instrument of the given type uses by default.
      def build_default_aggregation(type)
        a = OpenTelemetry::SDK::Metrics::Aggregation

        case type
        when :counter, :observable_counter, :up_down_counter, :observable_up_down_counter then build_sum(type)
        when :histogram then a::ExplicitBucketHistogram.new
        when :gauge, :observable_gauge then a::LastValue.new
        else raise ArgumentError, 'default aggregation requires selector.instrument_type'
        end
      end

      # Builds a Sum with the monotonicity and temporality the SDK gives the
      # instrument type. Up-down counters stay cumulative under any temporality
      # preference.
      def build_sum(type)
        opts = { monotonic: MONOTONIC_INSTRUMENT_TYPES.include?(type), instrument_kind: type }
        opts[:aggregation_temporality] = :cumulative if UP_DOWN_INSTRUMENT_TYPES.include?(type)
        OpenTelemetry::SDK::Metrics::Aggregation::Sum.new(**opts)
      end
    end

    private_constant :MetricViews
  end
end
