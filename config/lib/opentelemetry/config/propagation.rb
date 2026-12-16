# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
# SPDX-License-Identifier: Apache-2.0

module OpenTelemetry
  # Config module — propagation configuration helpers.
  module Config
    class << self
      private

      # Configures the global text-map propagator from the propagator_cfg hash.
      def configure_propagation(propagator_cfg)
        return unless propagator_cfg

        propagators = extract_propagator_names(propagator_cfg)
        return if propagators.empty?

        plugin_properties = Array(propagator_cfg.composite).compact.reduce({}) do |props, entry|
          props.merge(entry.additional_properties || {})
        end
        composite_propagators = propagators.map { |name| resolve_propagator(name, plugin_properties[name]) }

        OpenTelemetry::Context::Propagation::CompositeTextMapPropagator.compose_propagators(composite_propagators)
      end

      # Extracts an ordered, deduplicated list of propagator name strings from
      # the config. Names from +composite+ come first, then any additional names
      # from +composite_list+ that were not already included.
      def extract_propagator_names(cfg)
        propagators = []
        Array(cfg.composite).each do |entry|
          next unless entry

          entry.members.each do |m|
            next if m == :additional_properties

            propagators << m.to_s if entry[m]
          end
          (entry.additional_properties || {}).each_key { |k| propagators << k.to_s }
        end
        propagators += cfg.composite_list.split(',').map(&:strip) if cfg.composite_list.is_a?(String)
        propagators.uniq
      end

      # Returns the built-in propagator for +name+, or the one a registered
      # provider creates from +properties+.
      def resolve_propagator(name, properties)
        case name
        when 'tracecontext'
          OpenTelemetry::Trace::Propagation::TraceContext.text_map_propagator
        when 'baggage'
          OpenTelemetry::Baggage::Propagation.text_map_propagator
        when 'b3'
          const_get_propagator('OpenTelemetry::Propagator::B3::Single')
        when 'b3multi'
          const_get_propagator('OpenTelemetry::Propagator::B3::Multi')
        when 'jaeger'
          const_get_propagator('OpenTelemetry::Propagator::Jaeger')
        when 'ottrace'
          const_get_propagator('OpenTelemetry::Propagator::OTTrace')
        when 'xray'
          const_get_propagator('OpenTelemetry::Propagator::XRay')
        when 'google_cloud_trace_context'
          const_get_propagator('OpenTelemetry::Propagator::GoogleCloudTraceContext')
        else
          ComponentRegistry.create(TextMapPropagatorProvider, name, properties)
        end
      end

      # Looks up a propagator class by fully-qualified name and returns its text_map_propagator.
      def const_get_propagator(class_name)
        Kernel.const_get(class_name).text_map_propagator
      rescue NameError
        raise ArgumentError, "propagator #{class_name} is not available; is the gem installed?"
      end
    end
  end
end
