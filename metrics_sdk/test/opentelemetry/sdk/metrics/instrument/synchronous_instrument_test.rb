# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
#
# SPDX-License-Identifier: Apache-2.0

require 'test_helper'

describe OpenTelemetry::SDK::Metrics::Instrument::SynchronousInstrument do
  let(:metric_exporter) { OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new }
  let(:meter) { OpenTelemetry.meter_provider.meter('test') }
  let(:drop) { OpenTelemetry::SDK::Metrics::Aggregation::Drop.new }
  let(:sum) { OpenTelemetry::SDK::Metrics::Aggregation::Sum.new }

  before do
    reset_metrics_sdk
    OpenTelemetry::SDK.configure
    OpenTelemetry.meter_provider.add_metric_reader(metric_exporter)
  end

  {
    counter: ->(m) { m.create_counter('inst') },
    up_down_counter: ->(m) { m.create_up_down_counter('inst') },
    histogram: ->(m) { m.create_histogram('inst') },
    gauge: ->(m) { m.create_gauge('inst') }
  }.each do |kind, generator|
    describe kind.to_s do
      let(:instrument) { generator.call(meter) }

      it 'is enabled without views' do
        _(instrument.enabled?).must_equal(true)
      end

      it 'is disabled when the only matching view uses Drop' do
        OpenTelemetry.meter_provider.add_view('inst', aggregation: drop)
        _(instrument.enabled?).must_equal(false)
      end

      it 'is enabled when a view with a non-Drop aggregation also matches' do
        OpenTelemetry.meter_provider.add_view('inst', aggregation: drop)
        OpenTelemetry.meter_provider.add_view('inst', aggregation: sum)
        _(instrument.enabled?).must_equal(true)
      end

      it 'is enabled when the Drop view does not match' do
        OpenTelemetry.meter_provider.add_view('other', aggregation: drop)
        _(instrument.enabled?).must_equal(true)
      end

      it 'reflects views registered after the instrument was created' do
        _(instrument.enabled?).must_equal(true)
        OpenTelemetry.meter_provider.add_view('inst', aggregation: drop)
        _(instrument.enabled?).must_equal(false)
      end
    end
  end
end
