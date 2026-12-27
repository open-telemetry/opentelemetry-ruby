# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
# SPDX-License-Identifier: Apache-2.0

module OpenTelemetry
  module Config
    # Base class for plugin component providers. Subclass the provider class
    # for a component type, declare the name the configuration file uses, and
    # implement {#create}.
    #
    # @example
    #   class MyExporterProvider < OpenTelemetry::Config::SpanExporterProvider
    #     component_name 'my_exporter'
    #
    #     def create(properties, _components)
    #       MyExporter.new(endpoint: properties.string('endpoint'))
    #     end
    #   end
    class ComponentProvider
      class << self
        # Registers this provider under +name+, or returns its name when
        # called without arguments.
        #
        # @param name [String] the name used in the configuration file
        # @raise [ArgumentError] if the name is built in or already registered
        #   for this component type
        # @return [String, nil]
        def component_name(name = nil)
          return @component_name if name.nil?

          raise ArgumentError, 'component_name must be a non-empty String' unless name.is_a?(String) && !name.empty?

          ComponentRegistry.register(component_type, name, self)
          @component_name = name
        end

        # Returns the provider class for this provider's component type, e.g.
        # {SpanExporterProvider}.
        #
        # @return [Class]
        def component_type
          type = self
          type = type.superclass until type.nil? || type.superclass == ComponentProvider
          raise ArgumentError, "#{self} must subclass a component type, e.g. SpanExporterProvider" if type.nil?

          type
        end
      end

      # Creates the component.
      #
      # @param properties [OpenTelemetry::ConfigProperties] the component's configuration
      # @param components [Components] builds components nested in +properties+
      # @raise [StandardError] if the configuration is invalid
      # @return [Object] the component
      def create(properties, components)
        raise NotImplementedError, "#{self.class} must implement create"
      end
    end

    # Provides span exporters.
    class SpanExporterProvider < ComponentProvider; end

    # Provides span processors.
    class SpanProcessorProvider < ComponentProvider; end

    # Provides samplers.
    class SamplerProvider < ComponentProvider; end

    # Provides text map propagators.
    class TextMapPropagatorProvider < ComponentProvider; end

    # Provides resource detectors. {#create} returns an object that responds to
    # +detect+ and returns an {OpenTelemetry::SDK::Resources::Resource}.
    class ResourceDetectorProvider < ComponentProvider; end

    # Provides log record exporters.
    class LogRecordExporterProvider < ComponentProvider; end

    # Provides log record processors.
    class LogRecordProcessorProvider < ComponentProvider; end
  end
end
