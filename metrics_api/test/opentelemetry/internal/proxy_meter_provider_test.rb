# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
#
# SPDX-License-Identifier: Apache-2.0

require 'test_helper'

describe OpenTelemetry::Internal::ProxyMeterProvider do
  class RecordingDelegateMeterProvider < OpenTelemetry::Metrics::MeterProvider
    attr_reader :requested

    def initialize
      super
      @requested = []
    end

    def meter(name, version: nil, attributes: nil, schema_url: nil)
      @requested << { name: name, attributes: attributes, schema_url: schema_url }
      super
    end
  end

  let(:proxy_meter_provider) { OpenTelemetry::Internal::ProxyMeterProvider.new }
  let(:delegate_meter_provider) { RecordingDelegateMeterProvider.new }
  let(:schema_url) { 'https://opentelemetry.io/schemas/1.45.0' }

  describe '#delegate=' do
    it 'passes schema_url to the delegate for a meter created before the delegate was set' do
      proxy_meter_provider.meter('a_meter', schema_url: schema_url)
      proxy_meter_provider.delegate = delegate_meter_provider

      _(delegate_meter_provider.requested).must_equal([{ name: 'a_meter', attributes: nil, schema_url: schema_url }])
    end

    it 'passes attributes to the delegate for a meter created before the delegate was set' do
      proxy_meter_provider.meter('a_meter', attributes: { 'key' => 'value' })
      proxy_meter_provider.delegate = delegate_meter_provider

      _(delegate_meter_provider.requested).must_equal([{ name: 'a_meter', attributes: { 'key' => 'value' }, schema_url: nil }])
    end
  end

  describe '#meter after the delegate is set' do
    it 'passes schema_url to the delegate for a meter created after the delegate was set' do
      proxy_meter_provider.delegate = delegate_meter_provider
      proxy_meter_provider.meter('a_meter', schema_url: schema_url)

      _(delegate_meter_provider.requested).must_equal([{ name: 'a_meter', attributes: nil, schema_url: schema_url }])
    end
  end
end
