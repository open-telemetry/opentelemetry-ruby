# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
#
# SPDX-License-Identifier: Apache-2.0

require 'test_helper'

describe OpenTelemetry::SDK::Metrics::State::MetricStream do
  let(:meter_provider) { OpenTelemetry::SDK::Metrics::MeterProvider.new }
  let(:instrumentation_scope) { OpenTelemetry::SDK::InstrumentationScope.new('test_scope', '1.0.0') }
  let(:aggregation) { OpenTelemetry::SDK::Metrics::Aggregation::Sum.new }
  let(:metric_stream) do
    OpenTelemetry::SDK::Metrics::State::MetricStream.new(
      'test_counter',
      'A test counter',
      'count',
      :counter,
      meter_provider,
      instrumentation_scope,
      aggregation,
      nil,
      nil
    )
  end

  describe '#initialize' do
    it 'initializes with provided parameters' do
      _(metric_stream.name).must_equal('test_counter')
      _(metric_stream.description).must_equal('A test counter')
      _(metric_stream.unit).must_equal('count')
      _(metric_stream.instrument_kind).must_equal(:counter)
      _(metric_stream.instrumentation_scope).must_equal(instrumentation_scope)
      _(metric_stream.data_points).must_be_instance_of(Hash)
      _(metric_stream.data_points).must_be_empty
    end

    it 'initializes registered views from meter provider' do
      view = OpenTelemetry::SDK::Metrics::View::RegisteredView.new(
        'test_counter',
        aggregation: OpenTelemetry::SDK::Metrics::Aggregation::LastValue.new
      )
      meter_provider.instance_variable_get(:@registered_views) << view

      stream = OpenTelemetry::SDK::Metrics::State::MetricStream.new(
        'test_counter',
        'A test counter',
        'count',
        :counter,
        meter_provider,
        instrumentation_scope,
        aggregation,
        nil,
        nil
      )

      registered_views = stream.instance_variable_get(:@registered_views)
      _(registered_views.size).must_equal(1)
      _(registered_views.first[0]).must_equal(view)
    end
  end

  describe '#build_aggregation' do
    def temporality_under_delta_preference(instrument_kind)
      stream = OpenTelemetry::TestHelpers.with_env('OTEL_EXPORTER_OTLP_METRICS_TEMPORALITY_PREFERENCE' => 'delta') do
        OpenTelemetry::SDK::Metrics::State::MetricStream.new(
          'test_instrument',
          '',
          '',
          instrument_kind,
          meter_provider,
          instrumentation_scope,
          nil,
          nil,
          nil
        )
      end
      stream.update(1, {})
      stream.aggregate_metric_data(0, 1000).aggregation_temporality
    end

    it 'defaults up_down_counter kinds to cumulative under a delta preference' do
      _(temporality_under_delta_preference(:up_down_counter)).must_equal(:cumulative)
      _(temporality_under_delta_preference(:observable_up_down_counter)).must_equal(:cumulative)
    end

    it 'lets a view set delta temporality on an up_down_counter' do
      meter_provider.add_view('test_instrument',
                              aggregation: OpenTelemetry::SDK::Metrics::Aggregation::Sum.new(aggregation_temporality: :delta))
      stream = OpenTelemetry::SDK::Metrics::State::MetricStream.new(
        'test_instrument',
        '',
        '',
        :up_down_counter,
        meter_provider,
        instrumentation_scope,
        nil,
        nil,
        nil
      )

      stream.update(5, {})
      first = stream.collect(0, 1000).first
      stream.update(3, {})
      second = stream.collect(1000, 2000).first

      _(first.aggregation_temporality).must_equal(:delta)
      _(first.data_points.first.value).must_equal(5)
      _(second.data_points.first.value).must_equal(3)
    end

    it 'applies a delta preference to counters' do
      _(temporality_under_delta_preference(:counter)).must_equal(:delta)
    end
  end

  describe '#update' do
    it 'updates aggregation with various value and attribute combinations' do
      # Test updates with different attributes (should create separate data points)
      metric_stream.update(10, { 'key' => 'value' })
      metric_stream.update(20, { 'same_key' => 'same_value' })
      metric_stream.update(30, { 'same_key' => 'same_value' }) # Accumulated value
      metric_stream.update(5, { 'key1' => 'value1' })
      metric_stream.update(8, { 'key2' => 'value2' })

      snapshot = metric_stream.collect(0, 1000)
      _(snapshot.size).must_equal(1)

      # Verify data points for different attribute combinations
      data_points = snapshot.first.data_points
      _(data_points.size).must_be :>=, 3 # At least 3 different attribute combinations

      # Verify accumulated value for same_key attributes
      same_key_point = data_points.find { |dp| dp.attributes['same_key'] == 'same_value' }
      _(same_key_point).wont_be_nil
      _(same_key_point.value).must_equal(50) # 20 + 30 = 50

      # Verify individual attribute combinations
      key1_point = data_points.find { |dp| dp.attributes['key1'] == 'value1' }
      key2_point = data_points.find { |dp| dp.attributes['key2'] == 'value2' }
      _(key1_point).wont_be_nil
      _(key2_point).wont_be_nil
      _(key1_point.value).must_equal(5)
      _(key2_point.value).must_equal(8)
    end

    it 'handles registered views with attribute filtering' do
      view = OpenTelemetry::SDK::Metrics::View::RegisteredView.new(
        'test_counter',
        aggregation: OpenTelemetry::SDK::Metrics::Aggregation::LastValue.new,
        attribute_keys: ['original']
      )
      meter_provider.instance_variable_get(:@registered_views) << view

      stream = OpenTelemetry::SDK::Metrics::State::MetricStream.new(
        'test_counter',
        'A test counter',
        'count',
        :counter,
        meter_provider,
        instrumentation_scope,
        aggregation,
        nil,
        nil
      )

      stream.update(10, { 'original' => 'value', 'dropped' => 'value' })
      stream.update(20, { 'original' => 'value', 'dropped' => 'value' })

      snapshot = stream.collect(0, 1000)
      _(snapshot.size).must_equal(1)

      # Only the allowed attribute key is kept
      _(snapshot.first.data_points.first.attributes).must_equal({ 'original' => 'value' })

      value = snapshot.first.data_points.first.value
      _(value).must_equal 20
    end

    it 'does not modify the measurement attributes of other registered views' do
      view1 = OpenTelemetry::SDK::Metrics::View::RegisteredView.new(
        'test_counter',
        aggregation: OpenTelemetry::SDK::Metrics::Aggregation::Sum.new
      )
      view2 = OpenTelemetry::SDK::Metrics::View::RegisteredView.new(
        'test_counter',
        aggregation: OpenTelemetry::SDK::Metrics::Aggregation::Sum.new,
        attribute_keys: { excluded: ['region'] }
      )
      registered_views = meter_provider.instance_variable_get(:@registered_views)
      registered_views << view1
      registered_views << view2

      stream = OpenTelemetry::SDK::Metrics::State::MetricStream.new(
        'test_counter',
        'A test counter',
        'count',
        :counter,
        meter_provider,
        instrumentation_scope,
        aggregation,
        nil,
        nil
      )

      attributes = { 'env' => 'prod', 'region' => 'us-east-1' }
      stream.update(5, attributes)

      _(attributes).must_equal({ 'env' => 'prod', 'region' => 'us-east-1' })

      snapshot = stream.collect(0, 1000)
      _(snapshot.size).must_equal(2)
      _(snapshot[0].data_points.first.attributes).must_equal({ 'env' => 'prod', 'region' => 'us-east-1' })
      _(snapshot[1].data_points.first.attributes).must_equal({ 'env' => 'prod' })
    end
  end

  describe '#collect' do
    it 'returns empty array when no data points' do
      snapshot = metric_stream.collect(0, 1000)
      _(snapshot).must_be_instance_of(Array)
      _(snapshot).must_be_empty
    end

    it 'returns metric data when data points exist' do
      metric_stream.update(10, { 'key' => 'value' })
      snapshot = metric_stream.collect(0, 1000)

      _(snapshot.size).must_equal(1)
      metric_data = snapshot.first
      _(metric_data).must_be_instance_of(OpenTelemetry::SDK::Metrics::State::MetricData)
      _(metric_data.name).must_equal('test_counter')
      _(metric_data.description).must_equal('A test counter')
      _(metric_data.unit).must_equal('count')
      _(metric_data.instrument_kind).must_equal(:counter)
    end

    it 'handles multiple registered views' do
      view1 = OpenTelemetry::SDK::Metrics::View::RegisteredView.new(
        'test_counter',
        aggregation: OpenTelemetry::SDK::Metrics::Aggregation::Sum.new
      )
      view2 = OpenTelemetry::SDK::Metrics::View::RegisteredView.new(
        'test_counter',
        aggregation: OpenTelemetry::SDK::Metrics::Aggregation::LastValue.new
      )

      meter_provider.instance_variable_get(:@registered_views) << view1
      meter_provider.instance_variable_get(:@registered_views) << view2

      stream = OpenTelemetry::SDK::Metrics::State::MetricStream.new(
        'test_counter',
        'A test counter',
        'count',
        :counter,
        meter_provider,
        instrumentation_scope,
        aggregation,
        nil,
        nil
      )

      stream.update(10, {})
      snapshot = stream.collect(0, 1000)

      # Should have one metric data per view
      _(snapshot.size).must_equal(2)
    end

    it 'passes correct timestamps to metric data' do
      metric_stream.update(10, {})
      start_time = 1000
      end_time = 2000

      snapshot = metric_stream.collect(start_time, end_time)
      metric_data = snapshot.first

      _(metric_data.start_time_unix_nano).must_equal(start_time)
      _(metric_data.time_unix_nano).must_equal(end_time)
    end
  end

  describe '#aggregate_metric_data' do
    it 'creates metric data with default aggregation' do
      metric_stream.update(10, {})
      metric_stream.update(20, {})
      metric_data = metric_stream.aggregate_metric_data(0, 1000)

      _(metric_data).must_be_instance_of(OpenTelemetry::SDK::Metrics::State::MetricData)
      _(metric_data.name).must_equal('test_counter')
      _(metric_data.data_points.first.value).must_equal 30
    end

    it 'creates metric data with custom aggregation' do
      # This test case is not relevant in this context.
      # The instrument is already updated using the default aggregation, so the custom aggregation will not impact the collection process.
      # The aggregation parameter in aggregate_metric_data(start_time, end_time, aggregation: nil) is intended
    end
  end

  describe '#find_registered_view' do
    it 'only find matching views by name' do
      view1 = OpenTelemetry::SDK::Metrics::View::RegisteredView.new(
        'test_counter',
        aggregation: OpenTelemetry::SDK::Metrics::Aggregation::LastValue.new
      )

      view2 = OpenTelemetry::SDK::Metrics::View::RegisteredView.new(
        'other_counter',
        aggregation: OpenTelemetry::SDK::Metrics::Aggregation::Drop.new
      )

      meter_provider.instance_variable_get(:@registered_views) << view1
      meter_provider.instance_variable_get(:@registered_views) << view2

      stream = OpenTelemetry::SDK::Metrics::State::MetricStream.new(
        'test_counter',
        'A test counter',
        'count',
        :counter,
        meter_provider,
        instrumentation_scope,
        aggregation,
        nil,
        nil
      )

      registered_views = stream.instance_variable_get(:@registered_views)

      _(registered_views.size).must_equal 1
      _(registered_views.first[0].aggregation.class).must_equal ::OpenTelemetry::SDK::Metrics::Aggregation::LastValue
    end
  end

  describe '#register_view' do
    let(:matching_view) do
      OpenTelemetry::SDK::Metrics::View::RegisteredView.new(
        'test_counter',
        aggregation: OpenTelemetry::SDK::Metrics::Aggregation::LastValue.new
      )
    end

    it 'registers a view that matches the instrument' do
      metric_stream.register_view(matching_view)

      registered_views = metric_stream.instance_variable_get(:@registered_views)

      _(registered_views.size).must_equal 1
      _(registered_views.first[0]).must_equal matching_view
      _(registered_views.first[1]).must_be_empty
    end

    it 'ignores a view that does not match the instrument' do
      non_matching_view = OpenTelemetry::SDK::Metrics::View::RegisteredView.new(
        'other_counter',
        aggregation: OpenTelemetry::SDK::Metrics::Aggregation::LastValue.new
      )

      metric_stream.register_view(non_matching_view)

      _(metric_stream.instance_variable_get(:@registered_views)).must_be_empty
    end

    it 'does not register the same view twice' do
      metric_stream.register_view(matching_view)
      metric_stream.register_view(matching_view)

      _(metric_stream.instance_variable_get(:@registered_views).size).must_equal 1
    end

    it 'keeps the data points of previously registered views' do
      metric_stream.register_view(matching_view)
      metric_stream.update(10, {})

      wildcard_view = OpenTelemetry::SDK::Metrics::View::RegisteredView.new(
        '*',
        aggregation: OpenTelemetry::SDK::Metrics::Aggregation::Sum.new
      )
      metric_stream.register_view(wildcard_view)

      registered_views = metric_stream.instance_variable_get(:@registered_views)

      _(registered_views.size).must_equal 2
      _(registered_views[matching_view].values.first.value).must_equal 10
      _(registered_views[wildcard_view]).must_be_empty
    end

    it 'aggregates subsequent measurements with the newly registered view' do
      metric_stream.update(1, {})
      metric_stream.register_view(matching_view)
      metric_stream.update(2, {})

      metric_data = metric_stream.collect(0, 1)

      _(metric_data.size).must_equal 1
      _(metric_data.first.data_points.first.value).must_equal 2 # reported the metrics only from the newly registered view
    end
  end

  describe '#to_s' do
    it 'returns string representation without data points' do
      str = metric_stream.to_s
      _(str).must_be_instance_of(String)
      _(str).must_be_empty # No data points yet
    end

    it 'includes data points in string representation' do
      metric_stream.update(10, { 'key1' => 'value1' })
      metric_stream.update(20, { 'key2' => 'value2' })
      str = metric_stream.to_s

      _(str).must_include('test_counter')
      _(str).must_include('A test counter')
      _(str).must_include('count')
      _(str).must_include('key')
      _(str).must_include('value')
      _(str).must_include('key1')
      _(str).must_include('key2')
      _(str.lines.size).must_be :>=, 2
    end
  end

  describe 'avoid exemplar sampling overhead when always turn off' do
    let(:build_stream) do
      lambda do |filter, reservoir = nil|
        OpenTelemetry::SDK::Metrics::State::MetricStream.new(
          'test_counter', 'A test counter', 'count', :counter, meter_provider,
          instrumentation_scope, aggregation, filter, reservoir
        )
      end
    end

    it 'skips context, timestamp and filter work when the filter is always_off' do
      stream = build_stream.call(OpenTelemetry::SDK::Metrics::Exemplar::AlwaysOffExemplarFilter)
      assert_exemplar_sampling_skipped(stream)
    end

    it 'skips exemplar sampling when the reservoir is a no-op' do
      reservoir = OpenTelemetry::SDK::Metrics::Exemplar::NoopExemplarReservoir.new
      stream = build_stream.call(OpenTelemetry::SDK::Metrics::Exemplar::AlwaysOnExemplarFilter, reservoir)
      assert_exemplar_sampling_skipped(stream)
    end

    def assert_exemplar_sampling_skipped(stream)
      OpenTelemetry::Context.stub(:current, -> { raise 'context should not be read' }) do
        OpenTelemetry::Common::Utilities.stub(:time_in_nanoseconds, -> { raise 'time should not be read' }) do
          stream.update(1, {})
        end
      end

      _(stream.data_points.size).must_equal(1)

      data_point = stream.data_points[{}]
      assert_nil(data_point.start_time_unix_nano)
      assert_nil(data_point.time_unix_nano)
      assert_nil(data_point.exemplars)
      _(data_point.value).must_equal(1)
    end

    it 'skips exemplar work when the filter is a subclass of always_off' do
      custom_off_filter = Class.new(OpenTelemetry::SDK::Metrics::Exemplar::AlwaysOffExemplarFilter)
      stream = build_stream.call(custom_off_filter)

      OpenTelemetry::Context.stub(:current, -> { raise 'context should not be read' }) do
        stream.update(1, {})
      end

      _(stream.data_points[{}].exemplars).must_be_nil
    end

    it 'still consults the filter when it is not always_off' do
      stream = build_stream.call(OpenTelemetry::SDK::Metrics::Exemplar::AlwaysOnExemplarFilter)

      _(stream.should_offer_exemplar?(1, {})).must_equal(true)
    end
  end
end
