# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
# SPDX-License-Identifier: Apache-2.0

module OpenTelemetry
  # Config module — resource configuration helpers.
  module Config
    class << self
      private

      # Priority: attributes > attribute_list > detected > base
      def build_resource(resource_cfg)
        base = default_resource

        return base unless resource_cfg

        detected = build_detected_attributes(resource_cfg.detection_development)

        explicit = {}
        Array(resource_cfg.attributes).each do |attr|
          next unless attr.name && !attr.value.nil?

          explicit[attr.name] = coerce_attribute_value(attr.value, attr.type)
        end

        if resource_cfg.attributes_list.is_a?(String)
          resource_cfg.attributes_list.split(',').each do |pair|
            key, value = pair.strip.split('=', 2)
            explicit[key] ||= value if key && value
          end
        end

        OpenTelemetry.logger.warn('Config: schema_url is not supported; ignoring.') if resource_cfg.schema_url

        attrs = detected.merge(explicit)
        custom = OpenTelemetry::SDK::Resources::Resource.create(attrs)
        base.merge(custom)
      end

      # Builds the intrinsic SDK resource without consulting OTEL_* environment
      # variables. File-based configuration and environment configuration are
      # intentionally separate sources.
      def default_resource
        resource_class = OpenTelemetry::SDK::Resources::Resource

        resource_class.create(
          OpenTelemetry::SemanticConventions::Resource::SERVICE_NAME => 'unknown_service',
          OpenTelemetry::SemanticConventions::Resource::TELEMETRY_SDK_NAME => 'opentelemetry',
          OpenTelemetry::SemanticConventions::Resource::TELEMETRY_SDK_LANGUAGE => 'ruby',
          OpenTelemetry::SemanticConventions::Resource::TELEMETRY_SDK_VERSION => OpenTelemetry::SDK::VERSION
        ).merge(resource_class.process)
      end

      # type coercion
      def coerce_attribute_value(value, type)
        case type
        when 'string'       then value.to_s
        when 'bool'         then coerce_bool?(value)
        when 'int'          then Integer(value)
        when 'double'       then Float(value)
        when 'string_array' then Array(value).map(&:to_s)
        when 'bool_array'   then Array(value).map { |v| coerce_bool?(v) }
        when 'int_array'    then Array(value).map { |v| Integer(v) }
        when 'double_array' then Array(value).map { |v| Float(v) }
        else value # no type field → use the YAML-parsed value as-is
        end
      end

      def coerce_bool?(value)
        case value
        when true,  'true',  1 then true
        when false, 'false', 0 then false
        else !!value
        end
      end

      # Extract the attributes from an ExperimentalResourceDetection struct.
      def build_detected_attributes(detection_cfg)
        return {} unless detection_cfg

        included_patterns = Array(detection_cfg.attributes&.included)
        excluded_patterns = Array(detection_cfg.attributes&.excluded)
        detectors         = detectors_from(detection_cfg.detectors)

        raw = detectors.each_with_object({}) do |(name, properties), attrs|
          attrs.merge!(detect_with(name, properties).attribute_enumerator.to_h)
        end

        # File.fnmatch: * matches any chars except /, so "process.*" covers
        # "process.pid", "process.runtime.name", etc.
        raw.select do |key, _|
          included = included_patterns.empty? || included_patterns.any? { |pat| File.fnmatch(pat, key) }
          excluded = excluded_patterns.any? { |pat| File.fnmatch(pat, key) }
          included && !excluded
        end
      end

      # Flattens an array of ExperimentalResourceDetector structs into
      # [name, properties] pairs for the detectors whose presence flag is set
      # (e.g. container, host) and for any other named detectors.
      def detectors_from(detectors)
        Array(detectors).flat_map do |detector|
          next [] unless detector

          names = detector.members.filter_map do |m|
            next if m == :additional_properties

            [m.to_s, nil] if detector[m]
          end
          names + (detector.additional_properties || {}).map { |name, properties| [name.to_s, properties] }
        end
      end

      # Runs the detector registered as +name+, or a built-in detector.
      def detect_with(name, properties)
        return run_detector(name) unless ComponentRegistry.lookup(ResourceDetectorProvider, name)

        ComponentRegistry.create(ResourceDetectorProvider, name, properties).detect
      end

      # Returns a Resource for the given detector name.
      def run_detector(name)
        case name
        when 'container'
          detect_resource('OpenTelemetry::Resource::Detector::Container')
        when 'aws'
          # Run all AWS sub-detectors; each returns an empty resource if not on that platform.
          detect_resource('OpenTelemetry::Resource::Detector::AWS', %i[ec2 ecs eks lambda])
        when 'azure'
          detect_resource('OpenTelemetry::Resource::Detector::Azure')
        when 'google_cloud_platform'
          detect_resource('OpenTelemetry::Resource::Detector::GoogleCloudPlatform')
        else
          OpenTelemetry.logger.warn("Config: unknown resource detector '#{name}'; skipping.")
          OpenTelemetry::SDK::Resources::Resource.create({})
        end
      end

      # Looks up a resource detector class by fully-qualified name and calls detect.
      def detect_resource(class_name, *)
        Kernel.const_get(class_name).detect(*)
      rescue NameError
        OpenTelemetry.logger.warn("Config: resource detector '#{class_name}' is not available — is the gem installed?")
        OpenTelemetry::SDK::Resources::Resource.create({})
      end
    end
  end
end
