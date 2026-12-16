# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
# SPDX-License-Identifier: Apache-2.0

require 'date'
require 'yaml'

require 'opentelemetry-config-api'

require_relative 'config/component_provider'
require_relative 'config/component_registry'
require_relative 'config/components'
require_relative 'config/defaults'
require_relative 'config/env_substitution'
require_relative 'config/logs'
require_relative 'config/metric_views'
require_relative 'config/metrics'
require_relative 'config/otlp'
require_relative 'config/propagation'
require_relative 'config/resource'
require_relative 'config/constants'
require_relative 'config/trace'

module OpenTelemetry
  # Config module handles declarative configuration of OpenTelemetry components
  # from YAML files.
  module Config
    ENV_CONFIG_FILE = 'OTEL_CONFIG_FILE'
    private_constant :ENV_CONFIG_FILE

    class << self
      # Parses the file referenced by +OTEL_CONFIG_FILE+, creates the components
      # it describes, and installs them as the global OpenTelemetry state.
      #
      # @return [RubySDK] the installed SDK handle, or {NOOP_SDK} when
      #   configuration fails
      def configure
        configure_from_file(ENV.fetch(ENV_CONFIG_FILE, nil))
      end

      # Same as {configure}, but reads the configuration from an explicit path.
      # Errors are reported to +OpenTelemetry.handle_error+ and leave the global
      # state untouched.
      #
      # @param path [String] path to a declarative configuration YAML file
      # @return [RubySDK] the installed SDK handle, or {NOOP_SDK} when
      #   configuration fails
      def configure_from_file(path)
        install(create(parse(path)))
      rescue StandardError => e
        OpenTelemetry.handle_error(exception: e, message: 'Failed to configure OpenTelemetry from the configuration file')
        NOOP_SDK
      end

      # Parses a declarative configuration file into the configuration model.
      #
      # @param path [String, nil] path to a declarative configuration YAML file
      # @return [Model::OpenTelemetryConfiguration, nil] nil when the file is
      #   unset, missing, or invalid
      def parse(path)
        if path.to_s.empty?
          OpenTelemetry.logger.info('No OTEL_CONFIG_FILE defined.')
          return nil
        end

        content = File.read(path)
        OpenTelemetry::Config::Model::OpenTelemetryConfiguration.from_hash(EnvSubstitution.load(content))
      rescue Errno::ENOENT => e
        OpenTelemetry.logger.error("Config file not found: #{e.message}")
        nil
      rescue Psych::SyntaxError => e
        OpenTelemetry.logger.error("YAML parse error: #{e.message}")
        nil
      rescue EnvSubstitution::Error => e
        OpenTelemetry.logger.error("Config file substitution error: #{e.message}")
        nil
      end

      # Creates the components described by a configuration model without
      # modifying global OpenTelemetry state.
      #
      # @param config [Model::OpenTelemetryConfiguration, nil]
      # @raise [StandardError] if a component can't be created. Providers
      #   created before the failure are shut down.
      # @return [RubySDK] {NOOP_SDK} when the configuration is absent,
      #   disabled, or opentelemetry-sdk isn't loaded
      def create(config)
        return NOOP_SDK if config.nil?

        unless defined?(OpenTelemetry::SDK)
          warn '[opentelemetry-config] opentelemetry-sdk is not loaded. ' \
               'Add `gem "opentelemetry-sdk"` to your Gemfile.'
          return NOOP_SDK
        end

        if config.disabled
          OpenTelemetry.logger.info('OpenTelemetry SDK disabled by configuration.')
          return NOOP_SDK
        end

        resource = build_resource(config.resource)

        # tracer_provider will be noop if opentelemetry-sdk is not installed
        tracer_provider = Trace.build_tracer_provider(config.tracer_provider, resource)
        meter_provider = Metrics.build_meter_provider(config.meter_provider, resource)
        logger_provider = Logs.build_logger_provider(config.logger_provider, resource)

        propagators = configure_propagation(config.propagator)

        RubySDK.new(
          tracer_provider: tracer_provider,
          meter_provider: meter_provider,
          logger_provider: logger_provider,
          propagator: propagators,
          resource: resource
        )
      rescue StandardError
        [tracer_provider, logger_provider].each { |provider| provider.shutdown if provider.respond_to?(:shutdown) }
        raise
      end

      # Assigns the components of a RubySDK to the global OpenTelemetry state.
      # NOOP_SDK will skip installation and leave the global state untouched.
      #
      # @param ruby_sdk [RubySDK]
      # @return [RubySDK] the same SDK handle
      def install(ruby_sdk)
        return ruby_sdk if ruby_sdk.equal?(NOOP_SDK)

        OpenTelemetry.tracer_provider = ruby_sdk.tracer_provider if ruby_sdk.tracer_provider
        install_meter_provider(ruby_sdk.meter_provider) if ruby_sdk.meter_provider
        install_logger_provider(ruby_sdk.logger_provider) if ruby_sdk.logger_provider
        OpenTelemetry.propagation = ruby_sdk.propagator if ruby_sdk.propagator
        ruby_sdk
      end

      private

      # Installs the meter provider as the global and restarts its periodic
      # readers in forked child processes.
      def install_meter_provider(provider)
        unless OpenTelemetry.respond_to?(:meter_provider=)
          OpenTelemetry.logger.warn('Cannot install the configured meter provider: OpenTelemetry.meter_provider= ' \
                                    'is not defined. Require opentelemetry-metrics-sdk.')
          return
        end

        OpenTelemetry.meter_provider = provider
        OpenTelemetry::SDK::Metrics::ForkHooks.attach!
      end

      def install_logger_provider(provider)
        if OpenTelemetry.respond_to?(:logger_provider=)
          OpenTelemetry.logger_provider = provider
        else
          OpenTelemetry.logger.warn('Cannot install the configured logger provider: OpenTelemetry.logger_provider= ' \
                                    'is not defined. Require opentelemetry-logs-sdk.')
        end
      end
    end
  end
end
