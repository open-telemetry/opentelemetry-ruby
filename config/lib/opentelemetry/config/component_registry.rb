# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
# SPDX-License-Identifier: Apache-2.0

module OpenTelemetry
  module Config
    # Registered {ComponentProvider}s, keyed by component type and name.
    #
    # @api private
    module ComponentRegistry
      # Names the configuration resolves without a provider: the schema's
      # property names plus names the Ruby SDK supports natively.
      BUILTIN_NAMES = {
        SpanExporterProvider => %w[console otlp_file/development otlp_grpc otlp_http],
        SpanProcessorProvider => %w[batch simple],
        SamplerProvider => %w[always_off always_on composite/development jaeger_remote/development parent_based
                              probability/development trace_id_ratio_based],
        TextMapPropagatorProvider => %w[b3 b3multi baggage google_cloud_trace_context jaeger ottrace tracecontext xray],
        ResourceDetectorProvider => %w[aws azure container google_cloud_platform host process service],
        LogRecordExporterProvider => %w[console otlp_file/development otlp_grpc otlp_http],
        LogRecordProcessorProvider => %w[batch simple]
      }.freeze

      @lock = Mutex.new
      @providers = {}

      module_function

      # Registers +provider+ for +type+ and +name+. A class with the same
      # constant name replaces an earlier registration, so reloaded code can
      # register again.
      #
      # @raise [ArgumentError] if +name+ is built in or already registered for +type+
      def register(type, name, provider)
        raise ArgumentError, "'#{name}' is a built-in #{describe(type)}" if BUILTIN_NAMES.fetch(type).include?(name)

        @lock.synchronize do
          existing = @providers[[type, name]]
          raise ArgumentError, "a #{describe(type)} named '#{name}' is already registered: #{existing}" if existing && existing != provider && (existing.name.nil? || existing.name != provider.name)

          @providers[[type, name]] = provider
        end
      end

      # @return [Class, nil] the provider registered for +type+ and +name+
      def lookup(type, name)
        @lock.synchronize { @providers[[type, name]] }
      end

      # Creates a component with the provider registered for +type+ and +name+.
      #
      # @param properties [Hash, nil] the component's configuration
      # @raise [ArgumentError] if no provider is registered
      def create(type, name, properties)
        provider = lookup(type, name)
        raise ArgumentError, "unknown #{describe(type)} '#{name}'; no provider is registered" unless provider

        properties = OpenTelemetry::ConfigProperties.new(properties)
        component = provider.new.create(properties, Components.new)
        warn_unread(type, name, properties)
        component
      end

      # Removes all registered providers.
      def reset
        @lock.synchronize { @providers.clear }
      end

      # Returns e.g. "span exporter" for {SpanExporterProvider}.
      def describe(type)
        type.name.split('::').last.delete_suffix('Provider').gsub(/(?<!^)([A-Z])/, ' \1').downcase
      end

      # Warns about +properties+ the provider did not read.
      def warn_unread(type, name, properties)
        unread = properties.unread_paths
        return if unread.empty?

        paths = unread.map do |path|
          path.each_with_object(+'') do |key, out|
            out << (key.is_a?(Integer) ? "[#{key}]" : "#{'.' unless out.empty?}#{key}")
          end
        end
        OpenTelemetry.logger.warn("Config: #{describe(type)} '#{name}' ignored unsupported properties: #{paths.join(', ')}")
      end
    end
  end
end
