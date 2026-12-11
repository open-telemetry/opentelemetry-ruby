# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
#
# SPDX-License-Identifier: Apache-2.0

require 'test_helper'
require 'yaml'

describe OpenTelemetry::ConfigProperties do
  let(:yaml) do
    <<~YAML
      endpoint: http://localhost:4318
      timeout: 5000
      ratio: 1
      enabled: false
      console:
      drop_span_names: [health]
      weights: [1, 2.5]
      flags: [true, false]
      counts: [1, 2]
      http:
        client:
          request_captured_headers: [x-id]
      exporter:
        otlp_http:
          endpoint: http://collector:4318
      rules:
        - name: a
          keep: true
        - name: b
    YAML
  end
  let(:properties) { OpenTelemetry::ConfigProperties.new(YAML.safe_load(yaml)) }
  let(:mismatch) { OpenTelemetry::ConfigProperties::TypeMismatchError }

  describe '.new' do
    it 'treats nil as an empty mapping' do
      _(OpenTelemetry::ConfigProperties.new(nil)).must_be :empty?
    end

    it 'rejects a non-Hash' do
      _ { OpenTelemetry::ConfigProperties.new([]) }.must_raise ArgumentError
    end

    it 'does not share state with the given Hash' do
      hash = { 'endpoint' => +'a', 'http' => {} }
      props = OpenTelemetry::ConfigProperties.new(hash)
      hash['endpoint'] << 'b'
      hash['http']['client'] = 'c'

      _(props.string('endpoint')).must_equal 'a'
      _(props.key?('http', 'client')).must_equal false
    end
  end

  describe 'scalar getters' do
    it 'returns values of the requested type' do
      _(properties.string('endpoint')).must_equal 'http://localhost:4318'
      _(properties.integer('timeout')).must_equal 5000
      _(properties.boolean('enabled')).must_equal false
    end

    it 'reads integers as floats' do
      _(properties.float('ratio')).must_equal 1.0
      _(properties.float('ratio')).must_be_instance_of Float
    end

    it 'returns nil for missing and null properties' do
      _(properties.string('missing')).must_be_nil
      _(properties.string('console')).must_be_nil
    end

    it 'returns the default for missing and null properties' do
      _(properties.integer('missing', default: 10)).must_equal 10
      _(properties.string('console', default: 'x')).must_equal 'x'
    end

    it 'returns false rather than a default of true' do
      _(properties.boolean('enabled', default: true)).must_equal false
    end

    it 'raises on a type mismatch' do
      error = _ { properties.integer('endpoint') }.must_raise mismatch
      _(error.message).must_equal 'expected integer at endpoint, got String'
    end

    it 'does not read floats as integers' do
      _ { properties.integer('weights') }.must_raise mismatch
    end
  end

  describe 'array getters' do
    it 'returns arrays of the requested type' do
      _(properties.string_array('drop_span_names')).must_equal ['health']
      _(properties.integer_array('counts')).must_equal [1, 2]
      _(properties.boolean_array('flags')).must_equal [true, false]
      _(properties.float_array('weights')).must_equal [1.0, 2.5]
    end

    it 'raises when an element has the wrong type' do
      _ { properties.integer_array('weights') }.must_raise mismatch
      _ { properties.string_array('endpoint') }.must_raise mismatch
    end
  end

  describe 'key paths' do
    it 'reads through nested mappings' do
      _(properties.string_array('http', 'client', 'request_captured_headers')).must_equal ['x-id']
    end

    it 'returns nil when an intermediate key is missing' do
      _(properties.string('http', 'server', 'name')).must_be_nil
    end

    it 'raises when an intermediate value is not a mapping' do
      error = _ { properties.string('endpoint', 'host') }.must_raise mismatch
      _(error.message).must_equal 'expected mapping at endpoint, got String'
    end

    it 'rejects an empty path' do
      _ { properties.string }.must_raise ArgumentError
    end

    it 'rejects non-String keys' do
      _ { properties.string(:endpoint) }.must_raise ArgumentError
    end
  end

  describe '#properties' do
    it 'returns a nested mapping' do
      exporter = properties.properties('exporter', 'otlp_http')

      _(exporter.string('endpoint')).must_equal 'http://collector:4318'
    end

    it 'returns nil for missing and null mappings' do
      _(properties.properties('missing')).must_be_nil
      _(properties.properties('console')).must_be_nil
    end

    it 'includes the full path in errors from a nested mapping' do
      error = _ { properties.properties('exporter').integer('otlp_http', 'endpoint') }.must_raise mismatch
      _(error.message).must_equal 'expected integer at exporter.otlp_http.endpoint, got String'
    end
  end

  describe '#properties_list' do
    it 'returns a list of mappings' do
      _(properties.properties_list('rules').map { |rule| rule.string('name') }).must_equal %w[a b]
    end

    it 'includes the index in error paths' do
      error = _ { properties.properties_list('rules').first.integer('name') }.must_raise mismatch
      _(error.message).must_equal 'expected integer at rules[0].name, got String'
    end

    it 'raises for a list of scalars' do
      _ { properties.properties_list('drop_span_names') }.must_raise mismatch
    end
  end

  describe '#key?' do
    it 'is true for present properties, including null ones' do
      _(properties.key?('endpoint')).must_equal true
      _(properties.key?('console')).must_equal true
      _(properties.key?('http', 'client')).must_equal true
    end

    it 'is false for missing properties' do
      _(properties.key?('missing')).must_equal false
      _(properties.key?('endpoint', 'host')).must_equal false
    end
  end

  describe '#keys' do
    it 'returns the keys of the mapping' do
      _(properties.properties('http').keys).must_equal ['client']
    end
  end

  describe '#to_h' do
    it 'returns the frozen mapping' do
      hash = properties.properties('exporter').to_h

      _(hash).must_equal({ 'otlp_http' => { 'endpoint' => 'http://collector:4318' } })
      _(hash).must_be :frozen?
      _(hash['otlp_http']).must_be :frozen?
    end
  end

  describe '#unread_paths' do
    it 'returns every leaf before any reads' do
      props = OpenTelemetry::ConfigProperties.new('a' => 1, 'b' => { 'c' => 2 })

      _(props.unread_paths).must_equal [['a'], %w[b c]]
    end

    it 'excludes properties read through any getter' do
      properties.string('endpoint')
      properties.integer('timeout')
      properties.float('ratio')
      properties.boolean('enabled')
      properties.string('console')
      properties.string_array('drop_span_names')
      properties.float_array('weights')
      properties.boolean_array('flags')
      properties.integer_array('counts')
      properties.properties('http', 'client').string_array('request_captured_headers')
      properties.properties('exporter').to_h
      properties.properties_list('rules').each { |rule| rule.string('name') }

      _(properties.unread_paths).must_equal [['rules', 0, 'keep']]
    end

    it 'is scoped to the node it is called on' do
      exporter = properties.properties('exporter')

      _(exporter.unread_paths).must_equal [%w[exporter otlp_http endpoint]]
    end
  end
end
