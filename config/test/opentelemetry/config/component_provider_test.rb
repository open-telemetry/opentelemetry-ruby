# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
# SPDX-License-Identifier: Apache-2.0

require 'test_helper'

module ComponentProviderTest
  # A span exporter that records its configured endpoint.
  class Exporter < OpenTelemetry::SDK::Trace::Export::SpanExporter
    attr_reader :endpoint

    # @param endpoint [String, nil]
    def initialize(endpoint = nil)
      super()
      @endpoint = endpoint
    end

    # Compares by endpoint.
    def ==(other)
      other.is_a?(Exporter) && other.endpoint == endpoint
    end
  end

  Processor = Struct.new(:exporter, :prefix)
  Propagator = Struct.new(:header)

  # A resource detector that returns fixed attributes.
  Detector = Struct.new(:attributes) do
    # Returns a resource with the fixed attributes.
    def detect
      OpenTelemetry::SDK::Resources::Resource.create(attributes)
    end
  end
end

describe OpenTelemetry::Config::ComponentProvider do
  let(:config) { OpenTelemetry::Config }
  let(:log) { StringIO.new }

  before { OpenTelemetry.logger = Logger.new(log) }
  after { OpenTelemetry::Config::ComponentRegistry.reset }

  # Defines and registers a provider of +type+ whose create runs +block+.
  def provider(type, name, &block)
    Class.new(type) do
      component_name name
      define_method(:create, &block)
    end
  end

  # Creates the SDK components described by +yaml+.
  def create_sdk(yaml)
    with_config(yaml) { |path| config.create(config.parse(path)) }
  end

  # Returns the span processors added to the tracer provider.
  def span_processors(sdk)
    sdk.tracer_provider.instance_variable_get(:@span_processors)
  end

  # Returns the exporter of the first span processor.
  def span_exporter(sdk)
    span_processors(sdk).first.instance_variable_get(:@span_exporter)
  end

  describe '.component_name' do
    it 'registers the provider for its component type' do
      klass = provider(OpenTelemetry::Config::SpanExporterProvider, 'my_exporter') { |_p, _c| nil }

      _(klass.component_name).must_equal 'my_exporter'
      _(OpenTelemetry::Config::ComponentRegistry.lookup(OpenTelemetry::Config::SpanExporterProvider, 'my_exporter')).must_equal klass
    end

    it 'uses the component type of an intermediate superclass' do
      base = Class.new(OpenTelemetry::Config::SamplerProvider)
      klass = Class.new(base) { component_name 'my_sampler' }

      _(klass.component_type).must_equal OpenTelemetry::Config::SamplerProvider
    end

    it 'raises when the name is already registered for the type' do
      provider(OpenTelemetry::Config::SpanExporterProvider, 'my_exporter') { |_p, _c| nil }

      error = _ { provider(OpenTelemetry::Config::SpanExporterProvider, 'my_exporter') { |_p, _c| nil } }.must_raise ArgumentError
      _(error.message).must_match(/a span exporter named 'my_exporter' is already registered/)
    end

    it 'allows the same name for different types' do
      provider(OpenTelemetry::Config::SpanExporterProvider, 'my_component') { |_p, _c| nil }
      provider(OpenTelemetry::Config::LogRecordExporterProvider, 'my_component') { |_p, _c| nil }
    end

    it 'replaces a provider with the same class name' do
      first = Class.new(OpenTelemetry::Config::SpanExporterProvider)
      second = Class.new(OpenTelemetry::Config::SpanExporterProvider)
      [first, second].each { |klass| klass.define_singleton_method(:name) { 'MyExporterProvider' } }
      first.component_name 'my_exporter'
      second.component_name 'my_exporter'

      _(OpenTelemetry::Config::ComponentRegistry.lookup(OpenTelemetry::Config::SpanExporterProvider, 'my_exporter')).must_equal second
    end

    it 'raises for a built-in name' do
      error = _ { provider(OpenTelemetry::Config::TextMapPropagatorProvider, 'xray') { |_p, _c| nil } }.must_raise ArgumentError
      _(error.message).must_equal "'xray' is a built-in text map propagator"
    end

    it 'raises for an empty name' do
      _ { Class.new(OpenTelemetry::Config::SpanExporterProvider) { component_name '' } }.must_raise ArgumentError
    end

    it 'raises when called on a class that is not a component type' do
      _ { OpenTelemetry::Config::ComponentProvider.component_name 'x' }.must_raise ArgumentError
    end
  end

  describe '#create' do
    it 'raises when not implemented' do
      klass = Class.new(OpenTelemetry::Config::SpanExporterProvider) { component_name 'my_exporter' }

      _ { klass.new.create(OpenTelemetry::ConfigProperties.new({}), nil) }.must_raise NotImplementedError
    end
  end

  describe 'span exporters' do
    it 'creates the exporter with its properties' do
      provider(OpenTelemetry::Config::SpanExporterProvider, 'my_exporter') { |p, _c| ComponentProviderTest::Exporter.new(p.string('endpoint')) }

      sdk = create_sdk(<<~YAML)
        file_format: "1.0"
        tracer_provider:
          processors:
            - simple:
                exporter:
                  my_exporter:
                    endpoint: http://example.com
      YAML

      _(span_exporter(sdk)).must_equal ComponentProviderTest::Exporter.new('http://example.com')
    end

    it 'passes empty properties when the value is null' do
      provider(OpenTelemetry::Config::SpanExporterProvider, 'my_exporter') { |p, _c| ComponentProviderTest::Exporter.new(p.empty?) }

      sdk = create_sdk(<<~YAML)
        file_format: "1.0"
        tracer_provider:
          processors:
            - simple:
                exporter:
                  my_exporter:
      YAML

      _(span_exporter(sdk)).must_equal ComponentProviderTest::Exporter.new(true)
    end

    it 'warns about properties the provider did not read' do
      provider(OpenTelemetry::Config::SpanExporterProvider, 'my_exporter') { |p, _c| ComponentProviderTest::Exporter.new(p.string('endpoint')) }

      create_sdk(<<~YAML)
        file_format: "1.0"
        tracer_provider:
          processors:
            - simple:
                exporter:
                  my_exporter:
                    endpoint: http://example.com
                    retries: 3
                    tls:
                      ca_file: /ca.pem
      YAML

      _(log.string).must_include "span exporter 'my_exporter' ignored unsupported properties: retries, tls.ca_file"
    end

    it 'raises when no provider is registered' do
      error = _ do
        create_sdk(<<~YAML)
          file_format: "1.0"
          tracer_provider:
            processors:
              - simple:
                  exporter:
                    missing_exporter:
        YAML
      end.must_raise ArgumentError
      _(error.message).must_equal "unknown span exporter 'missing_exporter'; no provider is registered"
    end

    it 'raises when a provider exporter is combined with a built-in one' do
      provider(OpenTelemetry::Config::SpanExporterProvider, 'my_exporter') { |_p, _c| raise 'must not be created' }

      error = _ do
        create_sdk(<<~YAML)
          file_format: "1.0"
          tracer_provider:
            processors:
              - simple:
                  exporter:
                    console:
                    my_exporter:
        YAML
      end.must_raise ArgumentError
      _(error.message).must_equal 'must not specify multiple exporters'
    end

    it 'raises when the provider raises' do
      provider(OpenTelemetry::Config::SpanExporterProvider, 'my_exporter') { |p, _c| ComponentProviderTest::Exporter.new(p.integer('endpoint')) }

      error = _ do
        create_sdk(<<~YAML)
          file_format: "1.0"
          tracer_provider:
            processors:
              - simple:
                  exporter:
                    my_exporter:
                      endpoint: http://example.com
        YAML
      end.must_raise OpenTelemetry::ConfigProperties::TypeMismatchError
      _(error.message).must_equal 'expected integer at endpoint, got String'
    end
  end

  describe 'span processors' do
    it 'builds a nested built-in exporter through components' do
      provider(OpenTelemetry::Config::SpanProcessorProvider, 'my_processor') do |p, c|
        ComponentProviderTest::Processor.new(c.span_exporter(p.properties('exporter')), p.string('prefix'))
      end

      sdk = create_sdk(<<~YAML)
        file_format: "1.0"
        tracer_provider:
          processors:
            - my_processor:
                prefix: app
                exporter:
                  console:
      YAML

      processor = span_processors(sdk).first
      _(processor.exporter).must_be_instance_of OpenTelemetry::SDK::Trace::Export::ConsoleSpanExporter
      _(processor.prefix).must_equal 'app'
      _(log.string).wont_include 'ignored unsupported properties'
    end

    it 'builds a nested provider exporter through components' do
      provider(OpenTelemetry::Config::SpanExporterProvider, 'my_exporter') { |p, _c| ComponentProviderTest::Exporter.new(p.string('endpoint')) }
      provider(OpenTelemetry::Config::SpanProcessorProvider, 'my_processor') do |p, c|
        ComponentProviderTest::Processor.new(c.span_exporter(p.properties('exporter')))
      end

      sdk = create_sdk(<<~YAML)
        file_format: "1.0"
        tracer_provider:
          processors:
            - my_processor:
                exporter:
                  my_exporter:
                    endpoint: http://example.com
      YAML

      _(span_processors(sdk).first.exporter).must_equal ComponentProviderTest::Exporter.new('http://example.com')
    end
  end

  describe 'samplers' do
    it 'creates the sampler, including as a parent_based root' do
      sampler = OpenTelemetry::SDK::Trace::Samplers::ALWAYS_OFF
      provider(OpenTelemetry::Config::SamplerProvider, 'my_sampler') { |_p, _c| sampler }

      sdk = create_sdk(<<~YAML)
        file_format: "1.0"
        tracer_provider:
          sampler:
            parent_based:
              root:
                my_sampler:
      YAML

      root = sdk.tracer_provider.sampler.instance_variable_get(:@root)
      _(root).must_equal sampler
    end

    it 'builds a nested sampler through components' do
      provider(OpenTelemetry::Config::SamplerProvider, 'my_sampler') { |p, c| c.sampler(p.properties('delegate')) }

      sdk = create_sdk(<<~YAML)
        file_format: "1.0"
        tracer_provider:
          sampler:
            my_sampler:
              delegate:
                always_off:
      YAML

      _(sdk.tracer_provider.sampler).must_equal OpenTelemetry::SDK::Trace::Samplers::ALWAYS_OFF
    end

    it 'raises when no provider is registered' do
      error = _ do
        create_sdk(<<~YAML)
          file_format: "1.0"
          tracer_provider:
            sampler:
              missing_sampler:
        YAML
      end.must_raise ArgumentError
      _(error.message).must_equal "unknown sampler 'missing_sampler'; no provider is registered"
    end
  end

  describe 'log record processors and exporters' do
    it 'creates a processor with a nested provider exporter' do
      provider(OpenTelemetry::Config::LogRecordExporterProvider, 'my_exporter') { |p, _c| ComponentProviderTest::Exporter.new(p.string('endpoint')) }
      provider(OpenTelemetry::Config::LogRecordProcessorProvider, 'my_processor') do |p, c|
        ComponentProviderTest::Processor.new(c.log_record_exporter(p.properties('exporter')))
      end

      sdk = create_sdk(<<~YAML)
        file_format: "1.0"
        logger_provider:
          processors:
            - my_processor:
                exporter:
                  my_exporter:
                    endpoint: http://example.com
      YAML

      processor = sdk.logger_provider.instance_variable_get(:@log_record_processors).first
      _(processor.exporter).must_equal ComponentProviderTest::Exporter.new('http://example.com')
    end
  end

  describe 'text map propagators' do
    it 'creates propagators named in composite and composite_list' do
      provider(OpenTelemetry::Config::TextMapPropagatorProvider, 'my_propagator') { |p, _c| ComponentProviderTest::Propagator.new(p.string('header')) }
      provider(OpenTelemetry::Config::TextMapPropagatorProvider, 'other_propagator') { |_p, _c| ComponentProviderTest::Propagator.new('other') }

      sdk = create_sdk(<<~YAML)
        file_format: "1.0"
        propagator:
          composite:
            - tracecontext:
            - my_propagator:
                header: x-custom
          composite_list: other_propagator
      YAML

      propagators = sdk.propagator.instance_variable_get(:@propagators)
      _(propagators[1..]).must_equal [ComponentProviderTest::Propagator.new('x-custom'), ComponentProviderTest::Propagator.new('other')]
    end
  end

  describe 'resource detectors' do
    it 'merges the detected resource' do
      provider(OpenTelemetry::Config::ResourceDetectorProvider, 'my_detector') do |p, _c|
        ComponentProviderTest::Detector.new({ 'my.attribute' => p.string('value') })
      end

      sdk = create_sdk(<<~YAML)
        file_format: "1.0"
        resource:
          detection/development:
            detectors:
              - my_detector:
                  value: detected
      YAML

      _(sdk.resource.attribute_enumerator.to_h['my.attribute']).must_equal 'detected'
    end

    it 'warns and skips when no provider is registered' do
      create_sdk(<<~YAML)
        file_format: "1.0"
        resource:
          detection/development:
            detectors:
              - missing_detector:
      YAML

      _(log.string).must_include "unknown resource detector 'missing_detector'; skipping."
    end
  end
end
