# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
#
# SPDX-License-Identifier: Apache-2.0

require 'test_helper'

describe OpenTelemetry::SDK do
  it 'shuts down a registered in-memory pull exporter with a timeout' do
    meter_provider = OpenTelemetry::SDK::Metrics::MeterProvider.new
    metric_exporter = OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new
    meter_provider.add_metric_reader(metric_exporter)

    _(meter_provider.shutdown(timeout: 1)).must_equal(OpenTelemetry::SDK::Metrics::Export::SUCCESS)
  end

  describe '#configure' do
    before { reset_metrics_sdk }

    it 'does not collect or export metrics after shutdown' do
      OpenTelemetry::SDK.configure

      metric_exporter = OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new
      OpenTelemetry.meter_provider.add_metric_reader(metric_exporter)

      counter = OpenTelemetry.meter_provider.meter('test').create_counter('counter')
      counter.add(1)

      _(OpenTelemetry.meter_provider.shutdown).must_equal(OpenTelemetry::SDK::Metrics::Export::SUCCESS)

      _(metric_exporter.pull).must_equal(OpenTelemetry::SDK::Metrics::Export::FAILURE)
      _(metric_exporter.collect).must_be_empty
      _(metric_exporter.metric_snapshots).must_be_empty
    end

    it 'emits metrics' do
      OpenTelemetry::SDK.configure

      metric_exporter = OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new
      OpenTelemetry.meter_provider.add_metric_reader(metric_exporter)

      meter = OpenTelemetry.meter_provider.meter('test')
      counter = meter.create_counter('counter', unit: 'smidgen', description: 'a small amount of something')

      counter.add(1)
      counter.add(2, attributes: { 'a' => 'b' })
      counter.add(2, attributes: { 'a' => 'b' })
      counter.add(3, attributes: { 'b' => 'c' })
      counter.add(4, attributes: { 'd' => 'e' })

      metric_exporter.pull
      last_snapshot = metric_exporter.metric_snapshots

      _(last_snapshot).wont_be_empty
      _(last_snapshot[0].name).must_equal('counter')
      _(last_snapshot[0].unit).must_equal('smidgen')
      _(last_snapshot[0].description).must_equal('a small amount of something')

      _(last_snapshot[0].instrumentation_scope.name).must_equal('test')

      _(last_snapshot[0].data_points[0].value).must_equal(1)
      _(last_snapshot[0].data_points[0].attributes).must_equal({})

      _(last_snapshot[0].data_points[1].value).must_equal(4)
      _(last_snapshot[0].data_points[1].attributes).must_equal({ 'a' => 'b' })

      _(last_snapshot[0].data_points[2].value).must_equal(3)
      _(last_snapshot[0].data_points[2].attributes).must_equal({ 'b' => 'c' })

      _(last_snapshot[0].data_points[3].value).must_equal(4)
      _(last_snapshot[0].data_points[3].attributes).must_equal({ 'd' => 'e' })

      _(last_snapshot[0].aggregation_temporality).must_equal(:cumulative)
    end

    describe 'cardinality limit' do
      before do
        OpenTelemetry::SDK.configure
      end
      it 'accepts cardinality_limit parameter on initialization' do
        metric_exporter = OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new(aggregation_cardinality_limit: 100)
        OpenTelemetry.meter_provider.add_metric_reader(metric_exporter)

        meter = OpenTelemetry.meter_provider.meter('test')
        counter = meter.create_counter('test_counter')
        counter.add(1)

        metric_exporter.pull
        last_snapshot = metric_exporter.metric_snapshots

        _(last_snapshot).wont_be_empty
      end

      it 'enforces cardinality limit when collecting metrics' do
        metric_exporter = OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new(aggregation_cardinality_limit: 2)
        OpenTelemetry.meter_provider.add_metric_reader(metric_exporter)

        meter = OpenTelemetry.meter_provider.meter('test')
        counter = meter.create_counter('test_counter')

        # Add more data points than the cardinality limit
        counter.add(1, attributes: { 'key' => 'a' })
        counter.add(2, attributes: { 'key' => 'b' })
        counter.add(3, attributes: { 'key' => 'c' }) # Should trigger overflow

        metric_exporter.pull
        last_snapshot = metric_exporter.metric_snapshots

        _(last_snapshot[0].data_points.size).must_equal(2)

        # Find overflow data point
        overflow_point = last_snapshot[0].data_points.find do |dp|
          dp.attributes == { 'otel.metric.overflow' => true }
        end
        _(overflow_point).wont_be_nil
        _(overflow_point.value).must_equal(5)
      end

      it 'handles zero cardinality limit' do
        metric_exporter = OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new(aggregation_cardinality_limit: 0)
        OpenTelemetry.meter_provider.add_metric_reader(metric_exporter)

        meter = OpenTelemetry.meter_provider.meter('test')
        counter = meter.create_counter('test_counter')

        counter.add(42, attributes: { 'key' => 'value' })

        metric_exporter.pull
        last_snapshot = metric_exporter.metric_snapshots

        _(last_snapshot[0].data_points.size).must_equal(1)

        # All should go to overflow
        overflow_point = last_snapshot[0].data_points.find do |dp|
          dp.attributes == { 'otel.metric.overflow' => true }
        end
        _(overflow_point).wont_be_nil
        _(overflow_point.value).must_equal(42)
      end

      describe ':default key cardinality limit' do
        let(:exporter) do
          OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new(
            aggregation_cardinality_limit: { counter: 2, default: 3 }
          )
        end

        before { OpenTelemetry.meter_provider.add_metric_reader(exporter) }

        def points_for(name)
          exporter.pull
          exporter.metric_snapshots.find { |m| m.name == name }.data_points
        end

        it 'applies the limit configured for the instrument kind' do
          counter = OpenTelemetry.meter_provider.meter('test').create_counter('counter')
          %w[a b c].each { |k| counter.add(1, attributes: { 'key' => k }) }

          _(points_for('counter').size).must_equal(2)
        end

        it 'applies the provided default for kinds not in the hash' do
          histogram = OpenTelemetry.meter_provider.meter('test').create_histogram('histogram')
          %w[a b c].each { |k| histogram.record(1, attributes: { 'key' => k }) }

          _(points_for('histogram').size).must_equal(3)
        end
      end

      describe 'per-instrument-kind cardinality limit' do
        let(:exporter) do
          OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new(
            aggregation_cardinality_limit: { counter: 2, observable_gauge: 2 }
          )
        end

        before { OpenTelemetry.meter_provider.add_metric_reader(exporter) }

        def points_for(name)
          exporter.pull
          exporter.metric_snapshots.find { |m| m.name == name }.data_points
        end

        it 'applies the limit configured for the instrument kind' do
          counter = OpenTelemetry.meter_provider.meter('test').create_counter('counter')
          %w[a b c].each { |k| counter.add(1, attributes: { 'key' => k }) }

          _(points_for('counter').size).must_equal(2)
        end

        it 'falls back to the SDK default for kinds not in the limit hash' do
          histogram = OpenTelemetry.meter_provider.meter('test').create_histogram('histogram')
          %w[a b c].each { |k| histogram.record(1, attributes: { 'key' => k }) }

          _(points_for('histogram').size).must_equal(3)
        end

        it 'applies the limit to asynchronous instruments' do
          gauge = OpenTelemetry.meter_provider.meter('test').create_observable_gauge('og', callback: proc { 1 })
          %w[a b c].each { |k| gauge.observe(attributes: { 'key' => k }) }

          _(points_for('og').size).must_equal(2)
        end

        it 'lets a view override the reader limit' do
          OpenTelemetry.meter_provider.add_view('view_counter', aggregation: OpenTelemetry::SDK::Metrics::Aggregation::Sum.new, aggregation_cardinality_limit: 4)
          counter = OpenTelemetry.meter_provider.meter('test').create_counter('view_counter')
          %w[a b c].each { |k| counter.add(1, attributes: { 'key' => k }) }

          _(points_for('view_counter').size).must_equal(3)
        end
      end
    end
  end
end
