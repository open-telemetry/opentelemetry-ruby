# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
#
# SPDX-License-Identifier: Apache-2.0

require 'test_helper'

describe OpenTelemetry::SDK::Metrics::Aggregation::Sum do
  let(:data_points) { {} }
  let(:sum_aggregation) { OpenTelemetry::SDK::Metrics::Aggregation::Sum.new(aggregation_temporality:, monotonic:) }
  let(:aggregation_temporality) { :delta }
  let(:monotonic) { false }
  let(:cardinality_limit) { 2000 }

  # Time in nano
  let(:start_time) { (Time.now.to_r * 1_000_000_000).to_i }
  let(:end_time) { ((Time.now + 60).to_r * 1_000_000_000).to_i }

  describe '#initialize' do
    it 'defaults to the cumulative aggregation temporality' do
      exp = OpenTelemetry::SDK::Metrics::Aggregation::Sum.new
      _(exp.aggregation_temporality).must_equal :cumulative
    end

    it 'sets parameters from the environment to cumulative' do
      exp = OpenTelemetry::TestHelpers.with_env('OTEL_EXPORTER_OTLP_METRICS_TEMPORALITY_PREFERENCE' => 'cumulative') do
        OpenTelemetry::SDK::Metrics::Aggregation::Sum.new
      end
      _(exp.aggregation_temporality).must_equal :cumulative
    end

    it 'sets parameters from the environment to delta' do
      exp = OpenTelemetry::TestHelpers.with_env('OTEL_EXPORTER_OTLP_METRICS_TEMPORALITY_PREFERENCE' => 'delta') do
        OpenTelemetry::SDK::Metrics::Aggregation::Sum.new
      end
      _(exp.aggregation_temporality).must_equal :delta
    end

    it 'sets parameters from the environment and converts them to symbols' do
      exp = OpenTelemetry::TestHelpers.with_env('OTEL_EXPORTER_OTLP_METRICS_TEMPORALITY_PREFERENCE' => 'potato') do
        OpenTelemetry::SDK::Metrics::Aggregation::Sum.new
      end
      _(exp.aggregation_temporality).must_equal :cumulative
    end

    it 'invalid aggregation_temporality from parameters return default to cumulative' do
      exp = OpenTelemetry::SDK::Metrics::Aggregation::Sum.new(aggregation_temporality: 'pickles')
      _(exp.aggregation_temporality).must_equal :cumulative
    end

    it 'valid aggregation_temporality delta from parameters' do
      exp = OpenTelemetry::SDK::Metrics::Aggregation::Sum.new(aggregation_temporality: 'delta')
      _(exp.aggregation_temporality).must_equal :delta
    end

    it 'valid aggregation_temporality cumulative from parameters' do
      exp = OpenTelemetry::SDK::Metrics::Aggregation::Sum.new(aggregation_temporality: 'cumulative')
      _(exp.aggregation_temporality).must_equal :cumulative
    end

    it 'valid aggregation_temporality delta as symbol from parameters' do
      exp = OpenTelemetry::SDK::Metrics::Aggregation::Sum.new(aggregation_temporality: :delta)
      _(exp.aggregation_temporality).must_equal :delta
    end

    it 'valid aggregation_temporality cumulative as symbol from parameters' do
      exp = OpenTelemetry::SDK::Metrics::Aggregation::Sum.new(aggregation_temporality: :cumulative)
      _(exp.aggregation_temporality).must_equal :cumulative
    end

    it 'prefers explicit parameters rather than the environment and converts them to symbols' do
      exp = OpenTelemetry::TestHelpers.with_env('OTEL_EXPORTER_OTLP_METRICS_TEMPORALITY_PREFERENCE' => 'potato') do
        OpenTelemetry::SDK::Metrics::Aggregation::Sum.new(aggregation_temporality: 'pickles')
      end
      _(exp.aggregation_temporality).must_equal :cumulative
    end

    it 'function arguments have higher priority than environment' do
      exp = OpenTelemetry::TestHelpers.with_env('OTEL_EXPORTER_OTLP_METRICS_TEMPORALITY_PREFERENCE' => 'cumulative') do
        OpenTelemetry::SDK::Metrics::Aggregation::Sum.new(aggregation_temporality: :delta)
      end
      _(exp.aggregation_temporality).must_equal :delta
    end
  end

  it 'sets the timestamps' do
    sum_aggregation.update(0, {}, data_points, cardinality_limit)
    ndp = sum_aggregation.collect(start_time, end_time, data_points)[0]
    _(ndp.start_time_unix_nano).must_equal(start_time)
    _(ndp.time_unix_nano).must_equal(end_time)
  end

  it 'includes flags on the collected data point' do
    sum_aggregation.update(0, {}, data_points, cardinality_limit)
    ndp = sum_aggregation.collect(start_time, end_time, data_points)[0]
    _(ndp).must_respond_to(:flags)
    _(ndp.flags).must_equal(0)
  end

  it 'aggregates and collects' do
    sum_aggregation.update(1, {}, data_points, cardinality_limit)
    sum_aggregation.update(2, {}, data_points, cardinality_limit)

    sum_aggregation.update(2, { 'foo' => 'bar' }, data_points, cardinality_limit)
    sum_aggregation.update(2, { 'foo' => 'bar' }, data_points, cardinality_limit)

    ndps = sum_aggregation.collect(start_time, end_time, data_points)
    _(ndps[0].value).must_equal(3)
    _(ndps[0].attributes).must_equal({}, data_points)

    _(ndps[1].value).must_equal(4)
    _(ndps[1].attributes).must_equal({ 'foo' => 'bar' })
  end

  it 'aggregates and collects negative values' do
    sum_aggregation.update(1, {}, data_points, cardinality_limit)
    sum_aggregation.update(-2, {}, data_points, cardinality_limit)

    ndps = sum_aggregation.collect(start_time, end_time, data_points)
    _(ndps[0].value).must_equal(-1)
  end

  it 'ignores NaN measurements so they do not poison the sum' do
    sum_aggregation.update(1, {}, data_points, cardinality_limit)
    sum_aggregation.update(Float::NAN, {}, data_points, cardinality_limit)
    sum_aggregation.update(2, {}, data_points, cardinality_limit)

    ndps = sum_aggregation.collect(start_time, end_time, data_points)
    _(ndps[0].value).must_equal(3)
  end

  it 'ignores +/-Infinity measurements so they do not poison the sum' do
    sum_aggregation.update(1, {}, data_points, cardinality_limit)
    sum_aggregation.update(Float::INFINITY, {}, data_points, cardinality_limit)
    sum_aggregation.update(-Float::INFINITY, {}, data_points, cardinality_limit)
    sum_aggregation.update(2, {}, data_points, cardinality_limit)

    ndps = sum_aggregation.collect(start_time, end_time, data_points)
    _(ndps[0].value).must_equal(3)
  end

  it 'does not aggregate between collects' do
    sum_aggregation.update(1, {}, data_points, cardinality_limit)
    sum_aggregation.update(2, {}, data_points, cardinality_limit)
    ndps = sum_aggregation.collect(start_time, end_time, data_points)

    sum_aggregation.update(1, {}, data_points, cardinality_limit)
    # Assert that the recent update does not
    # impact the already collected metrics
    _(ndps[0].value).must_equal(3)

    ndps = sum_aggregation.collect(start_time, end_time, data_points)
    # Assert that we are not accumulating values
    # between calls to collect
    _(ndps[0].value).must_equal(1)
  end

  describe 'when aggregation_temporality is not delta' do
    let(:aggregation_temporality) { :not_delta }

    it 'allows metrics to accumulate' do
      sum_aggregation.update(1, {}, data_points, cardinality_limit)
      sum_aggregation.update(2, {}, data_points, cardinality_limit)
      ndps = sum_aggregation.collect(start_time, end_time, data_points)

      sum_aggregation.update(1, {}, data_points, cardinality_limit)
      # Assert that the recent update does not
      # impact the already collected metrics
      _(ndps[0].value).must_equal(3)

      ndps = sum_aggregation.collect(start_time, end_time, data_points)
      # Assert that we are accumulating values
      # and not just capturing the delta since
      # the previous collect call
      _(ndps[0].value).must_equal(4)
    end
  end

  describe 'when sum type is monotonic' do
    let(:aggregation_temporality) { :not_delta }
    let(:monotonic) { true }

    it 'does not allow negative values to accumulate' do
      sum_aggregation.update(1, {}, data_points, cardinality_limit)
      sum_aggregation.update(-2, {}, data_points, cardinality_limit)
      ndps = sum_aggregation.collect(start_time, end_time, data_points)

      _(ndps[0].value).must_equal(1)
    end
  end

  describe 'cardinality limit' do
    describe 'with cumulative aggregation' do
      it 'preserves pre-overflow attributes after overflow starts' do
        cardinality_limit = 3
        sum_aggregation.update(1, { 'key' => 'a' }, data_points, cardinality_limit)
        sum_aggregation.update(2, { 'key' => 'b' }, data_points, cardinality_limit)
        sum_aggregation.update(3, { 'key' => 'c' }, data_points, cardinality_limit)
        sum_aggregation.update(4, { 'key' => 'd' }, data_points, cardinality_limit) # This should overflow
        sum_aggregation.update(5, { 'key' => 'e' }, data_points, cardinality_limit)
        sum_aggregation.update(5, { 'key' => 'a' }, data_points, cardinality_limit)

        _(data_points.size).must_equal(3) # 2 original + 1 overflow
        _(data_points[{ 'key' => 'a' }].value).must_equal(6) # 1 + 5
        _(data_points[{ 'key' => 'b' }].value).must_equal(2)
        _(data_points[{ 'otel.metric.overflow' => true }].value).must_equal(12)
        _(data_points[{ 'key' => 'd' }]).must_be_nil
        _(data_points[{ 'key' => 'e' }]).must_be_nil
      end
    end

    describe 'edge cases' do
      it 'handles cardinality limits 0' do
        # Test cardinality limit of 0 - everything overflows
        cardinality_limit = 0
        sum_aggregation.update(10, { 'key' => 'a' }, data_points, cardinality_limit)
        sum_aggregation.update(12, { 'key' => 'd' }, data_points, cardinality_limit)

        _(data_points.size).must_equal(1)
        overflow_point = data_points[{ 'otel.metric.overflow' => true }]
        _(overflow_point.value).must_equal(22)
      end
    end
  end

  # https://github.com/open-telemetry/opentelemetry-ruby/issues/2300
  it 'keeps exemplar reservoirs independent per stream when streams share one aggregation instance' do
    attrs = { 'outcome' => 'success' }
    stream_a_dps = {}
    stream_b_dps = {}

    sum_aggregation.update(1, attrs, stream_a_dps, cardinality_limit, exemplar_offer: true)
    sum_aggregation.update(2, attrs, stream_b_dps, cardinality_limit, exemplar_offer: true)

    a_ndp = sum_aggregation.collect(start_time, end_time, stream_a_dps).first
    b_ndp = sum_aggregation.collect(start_time, end_time, stream_b_dps).first

    _(a_ndp.exemplars.map(&:value)).must_equal([1])
    _(b_ndp.exemplars.map(&:value)).must_equal([2])
  end

  describe '#observe' do
    let(:monotonic) { true }

    describe 'with cumulative aggregation' do
      let(:aggregation_temporality) { :cumulative }

      it 'reports the latest observation rather than adding observations up' do
        values = [1000, 1000, 1500].map do |value|
          sum_aggregation.observe(value, {}, data_points, cardinality_limit)
          sum_aggregation.collect(start_time, end_time, data_points).first.value
        end

        _(values).must_equal([1000, 1000, 1500])
      end

      it 'keeps only the latest of several observations made before a collect' do
        sum_aggregation.observe(25, {}, data_points, cardinality_limit)
        sum_aggregation.observe(25, {}, data_points, cardinality_limit)

        _(sum_aggregation.collect(start_time, end_time, data_points).first.value).must_equal(25)
      end

      it 'restarts the data point when a monotonic sum observes a lower value' do
        sum_aggregation.observe(30, {}, data_points, cardinality_limit)
        _(sum_aggregation.collect(0, 1000, data_points).first.start_time_unix_nano).must_equal(0)

        sum_aggregation.observe(10, {}, data_points, cardinality_limit)
        ndp = sum_aggregation.collect(1000, 2000, data_points).first

        _(ndp.value).must_equal(10)
        _(ndp.start_time_unix_nano).must_equal(1000)
      end

      it 'reports a lower value of a non-monotonic sum without restarting it' do
        sum_aggregation = OpenTelemetry::SDK::Metrics::Aggregation::Sum.new(aggregation_temporality: :cumulative, monotonic: false)
        sum_aggregation.observe(1000, {}, data_points, cardinality_limit)
        sum_aggregation.collect(0, 1000, data_points)

        sum_aggregation.observe(400, {}, data_points, cardinality_limit)
        ndp = sum_aggregation.collect(1000, 2000, data_points).first

        _(ndp.value).must_equal(400)
        _(ndp.start_time_unix_nano).must_equal(0)
      end

      it 'keeps attribute sets separate' do
        sum_aggregation.observe(10, { 'a' => 1 }, data_points, cardinality_limit)
        sum_aggregation.observe(20, { 'b' => 1 }, data_points, cardinality_limit)
        sum_aggregation.observe(15, { 'a' => 1 }, data_points, cardinality_limit)

        ndps = sum_aggregation.collect(start_time, end_time, data_points)
        _(ndps.to_h { |ndp| [ndp.attributes, ndp.value] }).must_equal({ { 'a' => 1 } => 15, { 'b' => 1 } => 20 })
      end

      it 'sums the latest observations of the attribute sets over the cardinality limit in the overflow data point' do
        2.times do
          sum_aggregation.observe(1, { 'host' => 'a' }, data_points, 2)
          sum_aggregation.observe(20, { 'host' => 'b' }, data_points, 2)
          sum_aggregation.observe(10, { 'host' => 'c' }, data_points, 2)
          sum_aggregation.observe(10, { 'host' => 'c' }, data_points, 2)

          ndps = sum_aggregation.collect(start_time, end_time, data_points)
          _(ndps.to_h { |ndp| [ndp.attributes, ndp.value] }).must_equal({ { 'host' => 'a' } => 1, { 'otel.metric.overflow' => true } => 30 })
        end
      end

      it 'does not restart the overflow data point when its attribute sets are steady' do
        sum_aggregation.observe(20, { 'host' => 'b' }, data_points, 1)
        sum_aggregation.observe(10, { 'host' => 'c' }, data_points, 1)
        sum_aggregation.collect(0, 1000, data_points)

        sum_aggregation.observe(20, { 'host' => 'b' }, data_points, 1)
        sum_aggregation.observe(10, { 'host' => 'c' }, data_points, 1)

        _(sum_aggregation.collect(1000, 2000, data_points).first.start_time_unix_nano).must_equal(0)
      end

      it 'keeps the latest value of an overflowed attribute set that is no longer observed' do
        sum_aggregation.observe(20, { 'host' => 'b' }, data_points, 1)
        sum_aggregation.observe(10, { 'host' => 'c' }, data_points, 1)
        sum_aggregation.collect(0, 1000, data_points)

        sum_aggregation.observe(21, { 'host' => 'b' }, data_points, 1)
        ndp = sum_aggregation.collect(1000, 2000, data_points).first

        _(ndp.value).must_equal(31)
        _(ndp.start_time_unix_nano).must_equal(0)
      end

      it 'restarts the overflow data point when one of its attribute sets is reset' do
        sum_aggregation.observe(20, { 'host' => 'b' }, data_points, 1)
        sum_aggregation.observe(10, { 'host' => 'c' }, data_points, 1)
        sum_aggregation.collect(0, 1000, data_points)

        sum_aggregation.observe(5, { 'host' => 'b' }, data_points, 1)
        sum_aggregation.observe(15, { 'host' => 'c' }, data_points, 1)
        ndp = sum_aggregation.collect(1000, 2000, data_points).first

        _(ndp.value).must_equal(20)
        _(ndp.start_time_unix_nano).must_equal(1000)
      end

      it 'exports the observed value exactly' do
        sum_aggregation.observe(0.2, {}, data_points, cardinality_limit)
        sum_aggregation.collect(start_time, end_time, data_points)
        sum_aggregation.observe(0.9, {}, data_points, cardinality_limit)

        _(sum_aggregation.collect(start_time, end_time, data_points).first.value).must_equal(0.9)
      end

      it 'tracks no more attribute sets than the cardinality limit' do
        1000.times { |i| sum_aggregation.observe(i, { 'key' => i }, data_points, 3) }
        sum_aggregation.collect(start_time, end_time, data_points)

        _(data_points.keys).must_equal([{ 'key' => 0 }, { 'key' => 1 }, { 'otel.metric.overflow' => true }])
        _(sum_aggregation.instance_variable_get(:@reported_values)[data_points].keys).must_equal(data_points.keys)
        _(sum_aggregation.instance_variable_get(:@observations)[data_points]).must_be_empty
      end

      it 'ignores negative observations of a monotonic sum' do
        sum_aggregation.observe(10, {}, data_points, cardinality_limit)
        sum_aggregation.observe(-5, {}, data_points, cardinality_limit)

        _(sum_aggregation.collect(start_time, end_time, data_points).first.value).must_equal(10)
      end

      it 'ignores NaN and infinite observations' do
        values = [10, Float::NAN, Float::INFINITY, -Float::INFINITY, 12].map do |value|
          sum_aggregation.observe(value, {}, data_points, cardinality_limit)
          sum_aggregation.collect(start_time, end_time, data_points).first.value
        end

        _(values).must_equal([10, 10, 10, 10, 12])
      end
    end

    describe 'with delta aggregation' do
      let(:aggregation_temporality) { :delta }

      it 'reports the change since the previous collect' do
        values = [1000, 1500, 1800, 1800].map do |value|
          sum_aggregation.observe(value, {}, data_points, cardinality_limit)
          sum_aggregation.collect(start_time, end_time, data_points).first.value
        end

        _(values).must_equal([1000, 500, 300, 0])
      end

      it 'ignores NaN and infinite observations' do
        values = [10, Float::NAN, Float::INFINITY, 12, 13].map do |value|
          sum_aggregation.observe(value, {}, data_points, cardinality_limit)
          sum_aggregation.collect(start_time, end_time, data_points).first&.value
        end

        _(values).must_equal([10, nil, nil, 2, 1])
      end

      it 'reports the whole new value when a monotonic sum observes a lower value' do
        sum_aggregation.observe(30, {}, data_points, cardinality_limit)
        sum_aggregation.collect(start_time, end_time, data_points)

        sum_aggregation.observe(10, {}, data_points, cardinality_limit)

        _(sum_aggregation.collect(start_time, end_time, data_points).first.value).must_equal(10)
      end

      it 'reports a negative change when a non-monotonic sum observes a lower value' do
        sum_aggregation = OpenTelemetry::SDK::Metrics::Aggregation::Sum.new(aggregation_temporality: :delta, monotonic: false)
        values = [100, 40].map do |value|
          sum_aggregation.observe(value, {}, data_points, cardinality_limit)
          sum_aggregation.collect(start_time, end_time, data_points).first.value
        end

        _(values).must_equal([100, -60])
      end

      it 'tracks no more attribute sets than the cardinality limit across collections' do
        1000.times do |i|
          sum_aggregation.observe(i, { 'key' => i }, data_points, 3)
          sum_aggregation.collect(start_time, end_time, data_points)
        end

        _(sum_aggregation.instance_variable_get(:@reported_values)[data_points].size).must_equal(3)
      end

      it 'reports no change in the overflow data point when its attribute sets are steady' do
        values = Array.new(2) do
          sum_aggregation.observe(1, { 'host' => 'a' }, data_points, 2)
          sum_aggregation.observe(20, { 'host' => 'b' }, data_points, 2)
          sum_aggregation.observe(10, { 'host' => 'c' }, data_points, 2)
          sum_aggregation.collect(start_time, end_time, data_points).to_h { |ndp| [ndp.attributes, ndp.value] }[{ 'otel.metric.overflow' => true }]
        end

        _(values).must_equal([30, 0])
      end

      it 'reports only the change of the overflowed attribute sets that are still observed' do
        sum_aggregation.observe(20, { 'host' => 'b' }, data_points, 1)
        sum_aggregation.observe(10, { 'host' => 'c' }, data_points, 1)
        sum_aggregation.collect(start_time, end_time, data_points)

        sum_aggregation.observe(21, { 'host' => 'b' }, data_points, 1)

        _(sum_aggregation.collect(start_time, end_time, data_points).first.value).must_equal(1)
      end

      it 'reports the whole new value of an overflowed attribute set that is reset' do
        sum_aggregation.observe(20, { 'host' => 'b' }, data_points, 1)
        sum_aggregation.observe(10, { 'host' => 'c' }, data_points, 1)
        sum_aggregation.collect(start_time, end_time, data_points)

        sum_aggregation.observe(5, { 'host' => 'b' }, data_points, 1)
        sum_aggregation.observe(12, { 'host' => 'c' }, data_points, 1)

        _(sum_aggregation.collect(start_time, end_time, data_points).first.value).must_equal(7)
      end

      it 'keeps reporting a tracked attribute set after an overflowed one is observed first' do
        sum_aggregation.observe(10, { 'a' => 1 }, data_points, 3)
        sum_aggregation.observe(20, { 'b' => 1 }, data_points, 3)
        sum_aggregation.observe(30, { 'c' => 1 }, data_points, 3)
        sum_aggregation.collect(start_time, end_time, data_points)

        sum_aggregation.observe(35, { 'c' => 1 }, data_points, 3)
        sum_aggregation.observe(12, { 'a' => 1 }, data_points, 3)
        sum_aggregation.observe(25, { 'b' => 1 }, data_points, 3)

        ndps = sum_aggregation.collect(start_time, end_time, data_points)
        _(ndps.to_h { |ndp| [ndp.attributes, ndp.value] }).must_equal({ { 'otel.metric.overflow' => true } => 5, { 'a' => 1 } => 2, { 'b' => 1 } => 5 })
      end

      it 'keeps the previous observations of each stream sharing the aggregation separate' do
        other_data_points = {}
        sum_aggregation.observe(100, {}, data_points, cardinality_limit)
        sum_aggregation.observe(5, {}, other_data_points, cardinality_limit)
        sum_aggregation.collect(start_time, end_time, data_points)
        sum_aggregation.collect(start_time, end_time, other_data_points)

        sum_aggregation.observe(110, {}, data_points, cardinality_limit)
        sum_aggregation.observe(7, {}, other_data_points, cardinality_limit)

        _(sum_aggregation.collect(start_time, end_time, data_points).first.value).must_equal(10)
        _(sum_aggregation.collect(start_time, end_time, other_data_points).first.value).must_equal(2)
      end
    end
  end
end
