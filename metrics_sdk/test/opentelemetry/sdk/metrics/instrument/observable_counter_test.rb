# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
#
# SPDX-License-Identifier: Apache-2.0

require 'test_helper'

describe OpenTelemetry::SDK::Metrics::Instrument::ObservableCounter do
  let(:metric_exporter) { OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new }
  let(:meter) { OpenTelemetry.meter_provider.meter('test') }

  before do
    reset_metrics_sdk
    OpenTelemetry::SDK.configure
    OpenTelemetry.meter_provider.add_metric_reader(metric_exporter)
  end

  it 'counts without observe' do
    callback = proc { 10 }
    meter.create_observable_counter('counter', unit: 'smidgen', description: 'a small amount of something', callback: callback)

    metric_exporter.pull
    last_snapshot = metric_exporter.metric_snapshots

    _(last_snapshot[0].name).must_equal('counter')
    _(last_snapshot[0].unit).must_equal('smidgen')
    _(last_snapshot[0].description).must_equal('a small amount of something')
    _(last_snapshot[0].instrumentation_scope.name).must_equal('test')
    _(last_snapshot[0].data_points[0].value).must_equal(10)
    _(last_snapshot[0].data_points[0].attributes).must_equal({})
    _(last_snapshot[0].aggregation_temporality).must_equal(:cumulative)
  end

  it 'counts with set timeout and attributes' do
    callback = proc { 10 }
    observable_counter = meter.create_observable_counter('counter', unit: 'smidgen', description: 'a small amount of something', callback: callback)
    observable_counter.add_attributes({ 'foo' => 'bar' })
    observable_counter.timeout(10)

    metric_exporter.pull
    last_snapshot = metric_exporter.metric_snapshots

    _(last_snapshot[0].name).must_equal('counter')
    _(last_snapshot[0].unit).must_equal('smidgen')
    _(last_snapshot[0].description).must_equal('a small amount of something')
    _(last_snapshot[0].instrumentation_scope.name).must_equal('test')
    _(last_snapshot[0].data_points[0].value).must_equal(10)
    _(last_snapshot[0].data_points[0].attributes).must_equal({ 'foo' => 'bar' })
    _(last_snapshot[0].aggregation_temporality).must_equal(:cumulative)
  end

  it 'counts with observe' do
    callback = proc { 10 }
    observable_counter = meter.create_observable_counter('counter', unit: 'smidgen', description: 'a small amount of something', callback: callback)
    observable_counter.observe(timeout: 10, attributes: { 'foo' => 'bar' }) # observe will make another data points modification

    metric_exporter.pull
    last_snapshot = metric_exporter.metric_snapshots

    _(last_snapshot[0].name).must_equal('counter')
    _(last_snapshot[0].unit).must_equal('smidgen')
    _(last_snapshot[0].description).must_equal('a small amount of something')
    _(last_snapshot[0].instrumentation_scope.name).must_equal('test')
    _(last_snapshot[0].data_points[0].value).must_equal(10)
    _(last_snapshot[0].data_points[0].attributes).must_equal({ 'foo' => 'bar' })

    _(last_snapshot[0].data_points[1].value).must_equal(10)
    _(last_snapshot[0].data_points[1].attributes).must_equal({})
    _(last_snapshot[0].aggregation_temporality).must_equal(:cumulative)
  end

  it 'counts with observe after initialization' do
    callback_first = proc { 10 }
    observable_counter = meter.create_observable_counter('counter', unit: 'smidgen', description: 'a small amount of something', callback: callback_first)
    _(observable_counter.instance_variable_get(:@callbacks).size).must_equal 1

    callback_second = proc { 20 }
    observable_counter.register_callback(callback_second)
    _(observable_counter.instance_variable_get(:@callbacks).size).must_equal 2

    metric_exporter.pull
    last_snapshot = metric_exporter.metric_snapshots

    _(last_snapshot[0].name).must_equal('counter')
    _(last_snapshot[0].unit).must_equal('smidgen')
    _(last_snapshot[0].description).must_equal('a small amount of something')
    _(last_snapshot[0].instrumentation_scope.name).must_equal('test')
    _(last_snapshot[0].data_points[0].value).must_equal(30) # two callback aggregate value to 30
    _(last_snapshot[0].data_points[0].attributes).must_equal({})
  end

  it 'remove the callback after initialization result no metrics data' do
    callback_first = proc { 10 }
    observable_counter = meter.create_observable_counter('counter', unit: 'smidgen', description: 'a small amount of something', callback: callback_first)
    _(observable_counter.instance_variable_get(:@callbacks).size).must_equal 1

    observable_counter.unregister(callback_first)
    _(observable_counter.instance_variable_get(:@callbacks).size).must_equal 0

    metric_exporter.pull
    last_snapshot = metric_exporter.metric_snapshots

    _(last_snapshot.size).must_equal 0
  end

  it 'creation of instruments with more than one callabck' do
    callback_first  = proc { 10 }
    callback_second = proc { 20 }
    observable_counter = meter.create_observable_counter('counter', unit: 'smidgen', description: 'a small amount of something', callback: [callback_first, callback_second])
    _(observable_counter.instance_variable_get(:@callbacks).size).must_equal 2

    metric_exporter.pull
    last_snapshot = metric_exporter.metric_snapshots

    _(last_snapshot[0].name).must_equal('counter')
    _(last_snapshot[0].unit).must_equal('smidgen')
    _(last_snapshot[0].description).must_equal('a small amount of something')
    _(last_snapshot[0].instrumentation_scope.name).must_equal('test')
    _(last_snapshot[0].data_points[0].value).must_equal(30)
  end

  it 'creation of instruments with more than one invalid callabck should result no callback' do
    callback_first  = 'callback_first'
    callback_second = 'callback_second'
    observable_counter = meter.create_observable_counter('counter', unit: 'smidgen', description: 'a small amount of something', callback: [callback_first, callback_second])
    _(observable_counter.instance_variable_get(:@callbacks).size).must_equal 0

    metric_exporter.pull
    last_snapshot = metric_exporter.metric_snapshots
    _(last_snapshot.size).must_equal 0
  end

  it 'creation of instruments with invalid argument result no callback' do
    callback_first = 'callback_first'
    observable_counter = meter.create_observable_counter('counter', unit: 'smidgen', description: 'a small amount of something', callback: callback_first)
    _(observable_counter.instance_variable_get(:@callbacks).size).must_equal 0

    metric_exporter.pull
    last_snapshot = metric_exporter.metric_snapshots
    _(last_snapshot.size).must_equal 0
  end

  it 'uses the instrument creation time for the first collection and the prior collection time for new attribute sets' do
    created_at = OpenTelemetry::Common::Utilities.time_in_nanoseconds
    instrument = meter.create_observable_counter('counter', unit: 'smidgen', description: 'a small amount of something', callback: proc { 10 })
    created_by = OpenTelemetry::Common::Utilities.time_in_nanoseconds

    metric_exporter.pull
    first_snapshot = metric_exporter.metric_snapshots[0]
    first_point = first_snapshot.data_points[0]
    _(first_point.start_time_unix_nano).must_be :>=, created_at
    _(first_point.start_time_unix_nano).must_be :<=, created_by

    instrument.observe(attributes: { 'key' => 'value' })
    metric_exporter.reset
    metric_exporter.pull
    points = metric_exporter.metric_snapshots[0].data_points.to_h { |dp| [dp.attributes, dp] }

    _(points[{}].start_time_unix_nano).must_equal(first_point.start_time_unix_nano)
    _(points[{ 'key' => 'value' }].start_time_unix_nano).must_equal(first_snapshot.time_unix_nano)
  end

  it 'uses the instrument creation time when a reader is added after instrument creation' do
    reset_metrics_sdk
    OpenTelemetry::SDK.configure
    modifier_meter = OpenTelemetry.meter_provider.meter('test')
    created_at = OpenTelemetry::Common::Utilities.time_in_nanoseconds
    modifier_meter.create_observable_counter('counter', callback: proc { 10 })
    created_by = OpenTelemetry::Common::Utilities.time_in_nanoseconds

    exporter = OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new
    OpenTelemetry.meter_provider.add_metric_reader(exporter)
    exporter.pull

    start_time = exporter.metric_snapshots[0].data_points[0].start_time_unix_nano
    _(start_time).must_be :>=, created_at
    _(start_time).must_be :<=, created_by
  end

  it 'exports a steady observed value unchanged at every collection' do
    meter.create_observable_counter('counter', unit: 'smidgen', description: 'a small amount of something', callback: proc { 1000 })

    values = Array.new(3) do
      metric_exporter.reset
      metric_exporter.pull
      metric_exporter.metric_snapshots[0].data_points[0].value
    end

    _(values).must_equal([1000, 1000, 1000])
  end

  it 'exports the latest value when observed more than once before a collection' do
    instrument = meter.create_observable_counter('counter', unit: 'smidgen', description: 'a small amount of something', callback: proc { 25 })
    instrument.observe
    instrument.observe

    metric_exporter.pull

    _(metric_exporter.metric_snapshots[0].data_points[0].value).must_equal(25)
  end

  it 'exports the change since the previous collection with delta temporality' do
    observed = 1000
    OpenTelemetry::TestHelpers.with_env('OTEL_EXPORTER_OTLP_METRICS_TEMPORALITY_PREFERENCE' => 'delta') do
      meter.create_observable_counter('counter', unit: 'smidgen', description: 'a small amount of something', callback: proc { observed })
    end

    values = [1000, 1500, 1800].map do |value|
      observed = value
      metric_exporter.reset
      metric_exporter.pull
      metric_exporter.metric_snapshots[0].data_points[0].value
    end

    _(values).must_equal([1000, 500, 300])
    _(metric_exporter.metric_snapshots[0].aggregation_temporality).must_equal(:delta)
  end
end
