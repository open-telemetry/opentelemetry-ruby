# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
#
# SPDX-License-Identifier: Apache-2.0

require 'test_helper'

describe OpenTelemetry::SDK::Metrics::Aggregation::ExponentialBucketHistogram do
  let(:expbh) do
    OpenTelemetry::SDK::Metrics::Aggregation::ExponentialBucketHistogram.new(
      aggregation_temporality: aggregation_temporality,
      record_min_max: record_min_max,
      max_size: max_size,
      max_scale: max_scale,
      zero_threshold: 0
    )
  end

  let(:data_points) { {} }
  let(:record_min_max) { true }
  let(:max_size) { 20 }
  let(:max_scale) { 5 }
  let(:aggregation_temporality) { :delta }
  # Time in nano
  let(:start_time) { Process.clock_gettime(Process::CLOCK_REALTIME, :nanosecond) }
  let(:end_time) { Process.clock_gettime(Process::CLOCK_REALTIME, :nanosecond) + (60 * 1_000_000_000) }
  let(:cardinality_limit) { 2000 }

  describe '#initialize' do
    it 'defaults to the cumulative aggregation temporality' do
      exp = OpenTelemetry::SDK::Metrics::Aggregation::ExponentialBucketHistogram.new
      _(exp.aggregation_temporality).must_equal :cumulative
    end

    it 'sets parameters from the environment to cumulative' do
      exp = OpenTelemetry::TestHelpers.with_env('OTEL_EXPORTER_OTLP_METRICS_TEMPORALITY_PREFERENCE' => 'cumulative') do
        OpenTelemetry::SDK::Metrics::Aggregation::ExponentialBucketHistogram.new
      end
      _(exp.aggregation_temporality).must_equal :cumulative
    end

    it 'sets parameters from the environment to delta' do
      exp = OpenTelemetry::TestHelpers.with_env('OTEL_EXPORTER_OTLP_METRICS_TEMPORALITY_PREFERENCE' => 'delta') do
        OpenTelemetry::SDK::Metrics::Aggregation::ExponentialBucketHistogram.new
      end
      _(exp.aggregation_temporality).must_equal :delta
    end

    it 'falls back to cumulative for an unrecognized environment value' do
      exp = OpenTelemetry::TestHelpers.with_env('OTEL_EXPORTER_OTLP_METRICS_TEMPORALITY_PREFERENCE' => 'potato') do
        OpenTelemetry::SDK::Metrics::Aggregation::ExponentialBucketHistogram.new
      end
      _(exp.aggregation_temporality).must_equal :cumulative
    end

    it 'falls back to cumulative for an invalid aggregation_temporality parameter' do
      exp = OpenTelemetry::SDK::Metrics::Aggregation::ExponentialBucketHistogram.new(aggregation_temporality: 'pickles')
      _(exp.aggregation_temporality).must_equal :cumulative
    end

    it 'accepts a delta aggregation_temporality parameter' do
      exp = OpenTelemetry::SDK::Metrics::Aggregation::ExponentialBucketHistogram.new(aggregation_temporality: 'delta')
      _(exp.aggregation_temporality).must_equal :delta
    end

    it 'sizes the default exemplar reservoir to the number of buckets up to 20' do
      [[4, 4], [20, 20], [32, 20]].each do |max_size, expected_size|
        histogram = OpenTelemetry::SDK::Metrics::Aggregation::ExponentialBucketHistogram.new(max_size: max_size)

        _(histogram.exemplar_reservoir.instance_variable_get(:@max_size)).must_equal expected_size
      end
    end
  end

  describe '#collect' do
    it 'returns all the data points' do
      expbh.update(1.03, {}, data_points, cardinality_limit)
      expbh.update(1.23, {}, data_points, cardinality_limit)
      expbh.update(0, {}, data_points, cardinality_limit)

      expbh.update(1.45, { 'foo' => 'bar' }, data_points, cardinality_limit)
      expbh.update(1.67, { 'foo' => 'bar' }, data_points, cardinality_limit)

      exphdps = expbh.collect(start_time, end_time, data_points)

      _(exphdps.size).must_equal(2)
      _(exphdps[0].attributes).must_equal({})
      _(exphdps[0].count).must_equal(3)
      _(exphdps[0].sum).must_equal(2.26)
      _(exphdps[0].min).must_equal(0)
      _(exphdps[0].max).must_equal(1.23)
      _(exphdps[0].scale).must_equal(5)
      _(exphdps[0].zero_count).must_equal(1)
      _(exphdps[0].positive.counts).must_equal([1, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0])
      _(exphdps[0].negative.counts).must_equal([0])
      _(exphdps[0].zero_threshold).must_equal(0)

      _(exphdps[1].attributes).must_equal({ 'foo' => 'bar' })
      _(exphdps[1].count).must_equal(2)
      _(exphdps[1].sum).must_equal(3.12)
      _(exphdps[1].min).must_equal(1.45)
      _(exphdps[1].max).must_equal(1.67)
      _(exphdps[1].scale).must_equal(5)
      _(exphdps[1].zero_count).must_equal(0)
      _(exphdps[1].positive.counts).must_equal([1, 0, 0, 0, 0, 0, 1, 0])
      _(exphdps[1].negative.counts).must_equal([0])
      _(exphdps[1].zero_threshold).must_equal(0)
    end

    it 'includes flags on the collected data point' do
      expbh.update(1.03, {}, data_points, cardinality_limit)
      exphdps = expbh.collect(start_time, end_time, data_points)
      _(exphdps[0]).must_respond_to(:flags)
      _(exphdps[0].flags).must_equal(0)
    end

    it 'ignores non-normal values (NaN, +Inf, -Inf) so they do not pollute sum/min/max/count' do
      expbh.update(1, {}, data_points, cardinality_limit)
      expbh.update(Float::NAN, {}, data_points, cardinality_limit)
      expbh.update(Float::INFINITY, {}, data_points, cardinality_limit)
      expbh.update(-Float::INFINITY, {}, data_points, cardinality_limit)
      expbh.update(2, {}, data_points, cardinality_limit)

      exphdps = expbh.collect(start_time, end_time, data_points)
      _(exphdps[0].count).must_equal(2)
      _(exphdps[0].sum).must_equal(3)
      _(exphdps[0].min).must_equal(1)
      _(exphdps[0].max).must_equal(2)
    end

    it 'rescales with alternating growth 0' do
      # Tests insertion of [2, 4, 1]. The index of 2 (i.e., 0) becomes
      # `indexBase`, the 4 goes to its right and the 1 goes in the last
      # position of the backing array. With 3 binary orders of magnitude
      # and MaxSize=4, this must finish with scale=0; with minimum value 1
      # this must finish with offset=-1 (all scales).

      # The corresponding Go test is TestAlternatingGrowth1 where:
      # agg := NewFloat64(NewConfig(WithMaxSize(4)))
      # agg is an instance of (go package) github.com/lightstep/otel-launcher-go/lightstep/sdk/metric/aggregator/histogram/structure.Histogram[float64]
      # agg permalink: https://github.com/lightstep/otel-launcher-go/blob/v1.34.0/lightstep/sdk/metric/aggregator/histogram/histogram.go#L34
      expbh = OpenTelemetry::SDK::Metrics::Aggregation::ExponentialBucketHistogram.new(
        aggregation_temporality: aggregation_temporality,
        record_min_max: record_min_max,
        max_size: 4,
        max_scale: 20, # use default value of max scale; should downscale to 0
        zero_threshold: 0
      )

      expbh.update(2, {}, data_points, cardinality_limit)
      expbh.update(4, {}, data_points, cardinality_limit)
      expbh.update(1, {}, data_points, cardinality_limit)

      exphdps = expbh.collect(start_time, end_time, data_points)

      _(exphdps.size).must_equal(1)
      _(exphdps[0].attributes).must_equal({})
      _(exphdps[0].count).must_equal(3)
      _(exphdps[0].sum).must_equal(7)
      _(exphdps[0].min).must_equal(1)
      _(exphdps[0].max).must_equal(4)
      _(exphdps[0].scale).must_equal(0)
      _(exphdps[0].zero_count).must_equal(0)
      _(exphdps[0].positive.offset).must_equal(-1)
      _(exphdps[0].positive.counts).must_equal([1, 1, 1, 0])
      _(exphdps[0].negative.counts).must_equal([0])
      _(exphdps[0].zero_threshold).must_equal(0)
    end

    it 'rescale_with_alternating_growth_1' do
      # Tests insertion of [2, 2, 4, 1, 8, 0.5].  The test proceeds as
      # above but then downscales once further to scale=-1, thus index -1
      # holds range [0.25, 1.0), index 0 holds range [1.0, 4), index 1
      # holds range [4, 16).
      expbh = OpenTelemetry::SDK::Metrics::Aggregation::ExponentialBucketHistogram.new(
        aggregation_temporality: aggregation_temporality,
        record_min_max: record_min_max,
        max_size: 4,
        max_scale: 20, # use default value of max scale; should downscale to 0
        zero_threshold: 0
      )

      expbh.update(2, {}, data_points, cardinality_limit)
      expbh.update(2, {}, data_points, cardinality_limit)
      expbh.update(2, {}, data_points, cardinality_limit)
      expbh.update(1, {}, data_points, cardinality_limit)
      expbh.update(8, {}, data_points, cardinality_limit)
      expbh.update(0.5, {}, data_points, cardinality_limit)

      exphdps = expbh.collect(start_time, end_time, data_points)

      _(exphdps.size).must_equal(1)
      _(exphdps[0].attributes).must_equal({})
      _(exphdps[0].count).must_equal(6)
      _(exphdps[0].sum).must_equal(15.5)
      _(exphdps[0].min).must_equal(0.5)
      _(exphdps[0].max).must_equal(8)
      _(exphdps[0].scale).must_equal(-1)
      _(exphdps[0].zero_count).must_equal(0)
      _(exphdps[0].positive.offset).must_equal(-1)
      _(exphdps[0].positive.counts).must_equal([2, 3, 1, 0])
      _(exphdps[0].negative.counts).must_equal([0])
      _(exphdps[0].zero_threshold).must_equal(0)
    end

    it 'adjusts_scale_after_initial_zero_value' do
      expbh = OpenTelemetry::SDK::Metrics::Aggregation::ExponentialBucketHistogram.new(
        aggregation_temporality: aggregation_temporality,
        record_min_max: record_min_max,
        zero_threshold: 0
      )

      expbh.update(0, {}, data_points, cardinality_limit)
      expbh.update(10_000, {}, data_points, cardinality_limit)

      exphdps = expbh.collect(start_time, end_time, data_points)

      _(exphdps.size).must_equal(1)
      _(exphdps[0].count).must_equal(2)
      _(exphdps[0].sum).must_equal(10_000)
      _(exphdps[0].min).must_equal(0)
      _(exphdps[0].max).must_equal(10_000)
      _(exphdps[0].scale).must_equal(20)
      _(exphdps[0].zero_count).must_equal(1)
      _(exphdps[0].zero_threshold).must_equal(0)
    end

    it 'test_permutations' do
      test_cases = [
        [
          [0.5, 1.0, 2.0],
          {
            scale: -1,
            offset: -1,
            len: 2,
            at_zero: 2,
            at_one: 1
          }
        ],
        [
          [1.0, 2.0, 4.0],
          {
            scale: -1,
            offset: -1,
            len: 2,
            at_zero: 1,
            at_one: 2
          }
        ],
        [
          [0.25, 0.5, 1.0],
          {
            scale: -1,
            offset: -2,
            len: 2,
            at_zero: 1,
            at_one: 2
          }
        ]
      ]

      test_cases.each do |test_values, expected|
        test_values.permutation.each do |permutation|
          expbh = OpenTelemetry::SDK::Metrics::Aggregation::ExponentialBucketHistogram.new(
            aggregation_temporality: aggregation_temporality,
            record_min_max: record_min_max,
            max_size: 2,
            max_scale: 20, # use default value of max scale; should downscale to 0
            zero_threshold: 0
          )

          permutation.each do |value|
            expbh.update(value, {}, data_points, cardinality_limit)
          end

          exphdps = expbh.collect(start_time, end_time, data_points)

          assert_equal expected[:scale], exphdps[0].scale
          assert_equal expected[:offset], exphdps[0].positive.offset
          assert_equal expected[:len], exphdps[0].positive.length
          assert_equal expected[:at_zero], exphdps[0].positive.counts[0]
          assert_equal expected[:at_one], exphdps[0].positive.counts[1]
        end
      end
    end

    it 'test_full_range' do
      expbh = OpenTelemetry::SDK::Metrics::Aggregation::ExponentialBucketHistogram.new(
        aggregation_temporality: aggregation_temporality,
        record_min_max: record_min_max,
        max_size: 2,
        max_scale: 20, # use default value of max scale; should downscale to 0
        zero_threshold: 0
      )

      expbh.update(Float::MAX, {}, data_points, cardinality_limit)
      expbh.update(1, {}, data_points, cardinality_limit)
      expbh.update(2**-1074, {}, data_points, cardinality_limit)

      exphdps = expbh.collect(start_time, end_time, data_points)

      assert_equal Float::MAX, exphdps[0].sum
      assert_equal 3, exphdps[0].count
      assert_equal(-10, exphdps[0].scale)

      assert_equal 2, exphdps[0].positive.length
      assert_equal(-1, exphdps[0].positive.offset)
      assert_operator exphdps[0].positive.counts[0], :<=, 2
      assert_operator exphdps[0].positive.counts[1], :<=, 1
    end

    it 'test_aggregator_min_max' do
      expbh = OpenTelemetry::SDK::Metrics::Aggregation::ExponentialBucketHistogram.new(
        aggregation_temporality: aggregation_temporality,
        record_min_max: record_min_max,
        zero_threshold: 0
      )

      [1, 3, 5, 7, 9].each do |value|
        expbh.update(value, {}, data_points, cardinality_limit)
      end

      exphdps = expbh.collect(start_time, end_time, data_points)

      assert_equal 1, exphdps[0].min
      assert_equal 9, exphdps[0].max

      expbh = OpenTelemetry::SDK::Metrics::Aggregation::ExponentialBucketHistogram.new(
        aggregation_temporality: aggregation_temporality,
        record_min_max: record_min_max,
        zero_threshold: 0
      )

      [-1, -3, -5, -7, -9].each do |value|
        expbh.update(value, {}, data_points, cardinality_limit)
      end

      exphdps = expbh.collect(start_time, end_time, data_points)

      assert_equal(-9, exphdps[0].min)
      assert_equal(-1, exphdps[0].max)
    end

    it 'test_merge' do
      # TODO
    end

    it 'test_invalid_scale_validation' do
      error = assert_raises(ArgumentError) do
        OpenTelemetry::SDK::Metrics::Aggregation::ExponentialBucketHistogram.new(max_scale: 100)
      end
      assert_equal('Scale 100 is larger than maximum scale 20', error.message)

      error = assert_raises(ArgumentError) do
        OpenTelemetry::SDK::Metrics::Aggregation::ExponentialBucketHistogram.new(max_scale: -20)
      end
      assert_equal('Scale -20 is smaller than minimum scale -10', error.message)
    end

    it 'test_invalid_size_validation' do
      assert_raises ArgumentError do
        OpenTelemetry::SDK::Metrics::Aggregation::ExponentialBucketHistogram.new(max_size: 1)
      end

      assert_raises ArgumentError do
        OpenTelemetry::SDK::Metrics::Aggregation::ExponentialBucketHistogram.new(max_size: 16_385)
      end
    end

    describe 'cardinality limit' do
      it 'handles overflow data points and merges overflow measurements correctly' do
        cardinality_limit = 3

        expbh.update(1.5, { 'key' => 'a' }, data_points, cardinality_limit)
        expbh.update(2.5, { 'key' => 'b' }, data_points, cardinality_limit)
        expbh.update(3.5, { 'key' => 'c' }, data_points, cardinality_limit) # This should start overflow
        expbh.update(4.5, { 'key' => 'd' }, data_points, cardinality_limit)
        expbh.update(0, { 'key' => 'e' }, data_points, cardinality_limit)

        exphdps = expbh.collect(start_time, end_time, data_points)

        _(exphdps.size).must_equal(3)

        overflow_point = exphdps.find { |hdp| hdp.attributes == { 'otel.metric.overflow' => true } }

        _(overflow_point).wont_be_nil
        _(overflow_point.count).must_equal(3)
        _(overflow_point.sum).must_equal(8)
        _(overflow_point.scale).must_equal(5)
        _(overflow_point.min).must_equal(0)
        _(overflow_point.max).must_equal(4.5)
        _(overflow_point.positive.counts).must_equal([1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0])
        _(overflow_point.negative.counts).must_equal([0])
        _(overflow_point.zero_count).must_equal(1)
      end
    end
  end

  # https://github.com/open-telemetry/opentelemetry-ruby/issues/2300
  describe 'when multiple streams share one aggregation instance via a view' do
    it 'keeps delta scale and bucket state independent per stream, matching independent instances' do
      attrs = { 'outcome' => 'success' }
      duration_values = [0.143741, 0.327218, 0.156199, 0.201044, 0.118377]
      batch_size_values = [1.0, 2.0, 1.0, 2.0, 1.0]
      body_size_values = [351.0, 2269.0, 640.0, 1810.0, 402.0]

      independent_result = lambda do |values|
        agg = OpenTelemetry::SDK::Metrics::Aggregation::ExponentialBucketHistogram.new(aggregation_temporality: :delta, zero_threshold: 0)
        dps = {}
        values.each { |v| agg.update(v, attrs, dps, cardinality_limit) }
        agg.collect(start_time, end_time, dps).first
      end

      expected_duration = independent_result.call(duration_values)
      expected_batch_size = independent_result.call(batch_size_values)
      expected_body_size = independent_result.call(body_size_values)

      shared = OpenTelemetry::SDK::Metrics::Aggregation::ExponentialBucketHistogram.new(aggregation_temporality: :delta, zero_threshold: 0)
      duration_dps = {}
      batch_size_dps = {}
      body_size_dps = {}

      duration_values.each_index do |i|
        shared.update(duration_values[i], attrs, duration_dps, cardinality_limit)
        shared.update(batch_size_values[i], attrs, batch_size_dps, cardinality_limit)
        shared.update(body_size_values[i], attrs, body_size_dps, cardinality_limit)
      end

      duration_hdp = shared.collect(start_time, end_time, duration_dps).first
      batch_size_hdp = shared.collect(start_time, end_time, batch_size_dps).first
      body_size_hdp = shared.collect(start_time, end_time, body_size_dps).first

      _(duration_hdp.scale).must_equal(expected_duration.scale)
      _(duration_hdp.count).must_equal(expected_duration.count)
      _(duration_hdp.positive.counts).must_equal(expected_duration.positive.counts)

      _(batch_size_hdp.scale).must_equal(expected_batch_size.scale)
      _(batch_size_hdp.count).must_equal(expected_batch_size.count)
      _(batch_size_hdp.positive.counts).must_equal(expected_batch_size.positive.counts)

      _(body_size_hdp.scale).must_equal(expected_body_size.scale)
      _(body_size_hdp.count).must_equal(expected_body_size.count)
      _(body_size_hdp.positive.counts).must_equal(expected_body_size.positive.counts)
    end

    it 'keeps cumulative previous-state independent per stream across collect cycles' do
      attrs = { 'outcome' => 'success' }
      shared = OpenTelemetry::SDK::Metrics::Aggregation::ExponentialBucketHistogram.new(aggregation_temporality: :cumulative, zero_threshold: 0)
      stream_a_dps = {}
      stream_b_dps = {}

      shared.update(1.0, attrs, stream_a_dps, cardinality_limit)
      shared.update(1000.0, attrs, stream_b_dps, cardinality_limit)

      a_first = shared.collect(start_time, end_time, stream_a_dps).first
      b_first = shared.collect(start_time, end_time, stream_b_dps).first

      _(a_first.count).must_equal(1)
      _(b_first.count).must_equal(1)

      shared.update(2.0, attrs, stream_a_dps, cardinality_limit)
      shared.update(2000.0, attrs, stream_b_dps, cardinality_limit)

      a_second = shared.collect(start_time, end_time, stream_a_dps).first
      b_second = shared.collect(start_time, end_time, stream_b_dps).first

      _(a_second.count).must_equal(2)
      _(a_second.positive.counts.sum).must_equal(2)
      _(b_second.count).must_equal(2)
      _(b_second.positive.counts.sum).must_equal(2)
    end

    it 'keeps exemplar reservoirs independent per stream' do
      attrs = { 'outcome' => 'success' }
      shared = OpenTelemetry::SDK::Metrics::Aggregation::ExponentialBucketHistogram.new(aggregation_temporality: :delta, zero_threshold: 0)
      stream_a_dps = {}
      stream_b_dps = {}

      shared.update(1.0, attrs, stream_a_dps, cardinality_limit, exemplar_offer: true)
      shared.update(2.0, attrs, stream_b_dps, cardinality_limit, exemplar_offer: true)

      a_hdp = shared.collect(start_time, end_time, stream_a_dps).first
      b_hdp = shared.collect(start_time, end_time, stream_b_dps).first

      _(a_hdp.exemplars.map(&:value)).must_equal([1.0])
      _(b_hdp.exemplars.map(&:value)).must_equal([2.0])
    end
  end
end
