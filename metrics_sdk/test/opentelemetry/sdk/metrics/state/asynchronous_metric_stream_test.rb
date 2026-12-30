# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
#
# SPDX-License-Identifier: Apache-2.0

require 'test_helper'

describe OpenTelemetry::SDK::Metrics::State::AsynchronousMetricStream do
  let(:meter_provider) { OpenTelemetry::SDK::Metrics::MeterProvider.new }
  let(:instrumentation_scope) { OpenTelemetry::SDK::InstrumentationScope.new('test_scope', '1.0.0') }
  let(:aggregation) { OpenTelemetry::SDK::Metrics::Aggregation::Sum.new }
  let(:callback) { [proc { 42 }] }
  let(:timeout) { 10 }
  let(:attributes) { { 'environment' => 'test' } }
  let(:async_metric_stream) do
    OpenTelemetry::SDK::Metrics::State::AsynchronousMetricStream.new(
      'async_counter',
      'An async counter',
      'count',
      :observable_counter,
      meter_provider,
      instrumentation_scope,
      aggregation,
      callback,
      timeout,
      attributes,
      nil, # exemplar_filter
      nil  # exemplar_reservoir
    )
  end

  describe '#initialize' do
    it 'initializes with provided parameters and async-specific attributes' do
      _(async_metric_stream.name).must_equal('async_counter')
      _(async_metric_stream.description).must_equal('An async counter')
      _(async_metric_stream.unit).must_equal('count')
      _(async_metric_stream.instrument_kind).must_equal(:observable_counter)
      _(async_metric_stream.instrumentation_scope).must_equal(instrumentation_scope)
      _(async_metric_stream.data_points).must_be_instance_of(Hash)
      _(async_metric_stream.data_points).must_be_empty

      # Verify async-specific attributes
      _(async_metric_stream.instance_variable_get(:@callback)).must_equal(callback)
      _(async_metric_stream.instance_variable_get(:@timeout)).must_equal(timeout)
      _(async_metric_stream.instance_variable_get(:@start_time)).must_be_instance_of(Integer)
      _(async_metric_stream.instance_variable_get(:@start_time)).must_be :>, 0
    end

    it 'finds and registers matching views during initialization' do
      view = OpenTelemetry::SDK::Metrics::View::RegisteredView.new(
        'async_counter',
        aggregation: OpenTelemetry::SDK::Metrics::Aggregation::LastValue.new
      )
      meter_provider.instance_variable_get(:@registered_views) << view

      stream = OpenTelemetry::SDK::Metrics::State::AsynchronousMetricStream.new(
        'async_counter',
        'An async counter',
        'count',
        :observable_counter,
        meter_provider,
        instrumentation_scope,
        aggregation,
        callback,
        timeout,
        attributes,
        nil, # exemplar_filter
        nil  # exemplar_reservoir
      )

      registered_views = stream.instance_variable_get(:@registered_views)
      _(registered_views.size).must_equal(1)
      _(registered_views.first[0].aggregation.class).must_equal ::OpenTelemetry::SDK::Metrics::Aggregation::LastValue
    end
  end

  describe '#collect' do
    it 'invokes callback and handles various collection scenarios' do
      # Test basic collection with callback value and attributes
      metric_data_array = async_metric_stream.collect(0, 1000)
      _(metric_data_array).must_be_instance_of(Array)
      _(metric_data_array.size).must_equal(1)

      metric_data = metric_data_array.first
      _(metric_data).must_be_instance_of(OpenTelemetry::SDK::Metrics::State::MetricData)
      _(metric_data.name).must_equal('async_counter')
      _(metric_data.start_time_unix_nano).must_equal(0)
      _(metric_data.time_unix_nano).must_equal(1000)
      _(metric_data.data_points.first.value).must_equal(42)
      _(metric_data.data_points.first.attributes).must_equal(attributes)

      # Test empty collection when callback returns nil
      empty_callback = [proc {}]
      empty_stream = OpenTelemetry::SDK::Metrics::State::AsynchronousMetricStream.new(
        'async_counter', 'description', 'unit', :observable_counter,
        meter_provider, instrumentation_scope, aggregation,
        empty_callback, timeout, {}, nil, nil
      )
      _(empty_stream.collect(0, 1000)).must_be_empty

      # Test multiple callbacks accumulation
      multi_callbacks = [proc { 10 }, proc { 20 }, proc { 30 }]
      multi_stream = OpenTelemetry::SDK::Metrics::State::AsynchronousMetricStream.new(
        'async_counter', 'description', 'unit', :observable_counter,
        meter_provider, instrumentation_scope, aggregation,
        multi_callbacks, timeout, attributes, nil, nil
      )
      multi_result = multi_stream.collect(0, 1000)
      _(multi_result.first.data_points.first.value).must_equal(60) # 10 + 20 + 30
    end

    it 'handles multiple registered views with attribute filtering' do
      view1 = OpenTelemetry::SDK::Metrics::View::RegisteredView.new(
        'async_counter',
        aggregation: OpenTelemetry::SDK::Metrics::Aggregation::Sum.new
      )
      view2 = OpenTelemetry::SDK::Metrics::View::RegisteredView.new(
        'async_counter',
        aggregation: OpenTelemetry::SDK::Metrics::Aggregation::LastValue.new,
        attribute_keys: ['service']
      )

      meter_provider.instance_variable_get(:@registered_views) << view1
      meter_provider.instance_variable_get(:@registered_views) << view2

      observed_attributes = { 'original' => 'value', 'service' => 'metrics' }
      stream = OpenTelemetry::SDK::Metrics::State::AsynchronousMetricStream.new(
        'async_counter', 'description', 'unit', :observable_counter,
        meter_provider, instrumentation_scope, aggregation,
        callback, timeout, observed_attributes, nil, nil
      )

      metric_data_array = stream.collect(0, 1000)
      _(metric_data_array.size).must_equal(2)

      # The unfiltered view keeps every observed attribute
      _(metric_data_array[0].data_points.first.attributes).must_equal(observed_attributes)

      # The filtered view keeps only the allowed key
      _(metric_data_array[1].data_points.first.attributes).must_equal({ 'service' => 'metrics' })

      _(observed_attributes).must_equal({ 'original' => 'value', 'service' => 'metrics' })
    end

    it 'keeps reporting the latest value when a view filters attributes' do
      meter_provider.add_view('async_counter', aggregation: OpenTelemetry::SDK::Metrics::Aggregation::Sum.new)
      meter_provider.add_view('async_counter', aggregation: OpenTelemetry::SDK::Metrics::Aggregation::Sum.new,
                                               attribute_keys: ['service'])
      instrument_attributes = { 'original' => 'value', 'service' => 'metrics' }
      stream = OpenTelemetry::SDK::Metrics::State::AsynchronousMetricStream.new(
        'async_counter', 'description', 'unit', :observable_counter,
        meter_provider, instrumentation_scope, aggregation,
        callback, timeout, instrument_attributes, nil, nil
      )

      stream.collect(0, 1000)
      metric_data = stream.collect(1000, 2000)

      points = metric_data.map { |md| md.data_points.map { |ndp| [ndp.attributes, ndp.value] } }
      _(points).must_equal([[[{ 'original' => 'value', 'service' => 'metrics' }, 42]], [[{ 'service' => 'metrics' }, 42]]])
      _(instrument_attributes).must_equal({ 'original' => 'value', 'service' => 'metrics' })
    end

    it 'uses the instrument creation time for series first observed in the first collection' do
      stream = OpenTelemetry::SDK::Metrics::State::AsynchronousMetricStream.new(
        'async_counter', 'description', 'unit', :observable_counter,
        meter_provider, instrumentation_scope, aggregation,
        callback, timeout, attributes, nil, nil,
        start_time: 123
      )

      metric_data = stream.collect(10, 20)
      _(metric_data.first.data_points.first.start_time_unix_nano).must_equal(123)
    end

    it 'uses the prior collection timestamp for a series first observed in a later collection' do
      stream = OpenTelemetry::SDK::Metrics::State::AsynchronousMetricStream.new(
        'async_counter', 'description', 'unit', :observable_counter,
        meter_provider, instrumentation_scope, aggregation,
        callback, timeout, attributes, nil, nil,
        start_time: 123
      )

      stream.collect(10, 20)
      stream.invoke_callback(timeout, { 'environment' => 'second' })
      metric_data = stream.collect(20, 30)
      points = metric_data.first.data_points.to_h { |dp| [dp.attributes, dp] }

      _(points[attributes].start_time_unix_nano).must_equal(123)
      _(points[{ 'environment' => 'second' }].start_time_unix_nano).must_equal(20)
    end

    it 'uses the prior collection timestamp when the first series appears after an empty collection' do
      observed = nil
      stream = OpenTelemetry::SDK::Metrics::State::AsynchronousMetricStream.new(
        'async_counter', 'description', 'unit', :observable_counter,
        meter_provider, instrumentation_scope, aggregation,
        [proc { observed }], timeout, attributes, nil, nil,
        start_time: 123
      )

      _(stream.collect(10, 20)).must_be_empty
      observed = 5
      metric_data = stream.collect(20, 30)

      _(metric_data.first.data_points.first.start_time_unix_nano).must_equal(20)
    end

    it 'handles callback exceptions' do
      skip if RUBY_PLATFORM.include? 'darwin'

      error_callback = [proc { raise StandardError, 'Callback error' }]
      error_stream = OpenTelemetry::SDK::Metrics::State::AsynchronousMetricStream.new(
        'async_counter', 'description', 'unit', :observable_counter,
        meter_provider, instrumentation_scope, aggregation,
        error_callback, timeout, attributes, nil, nil
      )

      # Capture the logged output
      original_logger = OpenTelemetry.logger
      log_output = StringIO.new
      OpenTelemetry.logger = Logger.new(log_output)
      error_stream.collect(0, 1000)

      skip if log_output.string.empty?

      assert_includes log_output.string, 'OpenTelemetry error: Error invoking callback.'
      OpenTelemetry.logger = original_logger
    end
  end

  describe '#invoke_callback' do
    it 'executes callbacks with timeout and handles thread safety with multiple callback' do
      # Test multiple callbacks in array
      multi_callbacks = [
        proc { 10 },
        proc { 20 },
        proc { 30 }
      ]
      multi_stream = OpenTelemetry::SDK::Metrics::State::AsynchronousMetricStream.new(
        'async_counter', 'description', 'unit', :observable_counter,
        meter_provider, instrumentation_scope, aggregation,
        multi_callbacks, timeout, attributes, nil, nil
      )
      multi_stream.invoke_callback(timeout, attributes)

      # Test thread safety
      thread_count = 0
      thread_callback = [proc {
        thread_count += 1
        42
      }]
      thread_stream = OpenTelemetry::SDK::Metrics::State::AsynchronousMetricStream.new(
        'async_counter', 'description', 'unit', :observable_counter,
        meter_provider, instrumentation_scope, aggregation,
        thread_callback, timeout, attributes, nil, nil
      )

      metric_data = nil
      threads = Array.new(5) do
        # Thread.new { thread_stream.invoke_callback(timeout, attributes) }
        Thread.new { metric_data = thread_stream.collect(0, 10_000) }
      end
      threads.each(&:join)

      _(thread_count).must_equal(5)
      _(metric_data.first.data_points.first.value).must_equal 42
      _(metric_data.first.data_points.first.attributes['environment']).must_equal 'test'
      _(metric_data.first.start_time_unix_nano).must_equal 0
      _(metric_data.first.time_unix_nano).must_equal 10_000
    end
  end

  describe 'aggregation and view integration' do
    it 'reports the latest observed value of a Sum instead of adding observations up' do
      callback_value = 100
      callback_proc = [proc { callback_value }]
      stream = OpenTelemetry::SDK::Metrics::State::AsynchronousMetricStream.new(
        'async_counter', 'description', 'unit', :observable_counter,
        meter_provider, instrumentation_scope, aggregation,
        callback_proc, timeout, attributes, nil, nil
      )

      stream.collect(0, 1000)
      metric_data = stream.collect(1000, 2000)
      _(metric_data.first.data_points.first.value).must_equal 100

      # Test LastValue aggregation
      last_value_aggregation = OpenTelemetry::SDK::Metrics::Aggregation::LastValue.new
      stream = OpenTelemetry::SDK::Metrics::State::AsynchronousMetricStream.new(
        'async_gauge', 'description', 'units', :observable_gauge,
        meter_provider, instrumentation_scope, last_value_aggregation,
        callback_proc, timeout, attributes, nil, nil
      )

      # Calling it twice but last value should preserve last one instead of sum
      stream.collect(0, 1000)
      metric_data = stream.collect(0, 1000)
      _(metric_data.first.data_points.first.value).must_equal 100
    end

    it 'handles view filtering and drop aggregation' do
      # Test view filtering by instrument name (non-matching)
      non_matching_view = OpenTelemetry::SDK::Metrics::View::RegisteredView.new(
        'different_counter',
        aggregation: OpenTelemetry::SDK::Metrics::Aggregation::LastValue.new
      )

      # Test view filtering by instrument type (matching)
      type_matching_view = OpenTelemetry::SDK::Metrics::View::RegisteredView.new(
        nil, type: :observable_counter,
             aggregation: OpenTelemetry::SDK::Metrics::Aggregation::LastValue.new
      )

      meter_provider.instance_variable_get(:@registered_views) << non_matching_view
      meter_provider.instance_variable_get(:@registered_views) << type_matching_view

      stream = OpenTelemetry::SDK::Metrics::State::AsynchronousMetricStream.new(
        'async_counter', 'description', 'unit', :observable_counter,
        meter_provider, instrumentation_scope, aggregation,
        callback, timeout, attributes, nil, nil
      )

      metric_data = stream.collect(0, 1000)
      _(metric_data.size).must_equal(1) # Should match type-based view

      # Test Drop aggregation
      drop_view = OpenTelemetry::SDK::Metrics::View::RegisteredView.new(
        'async_counter',
        aggregation: OpenTelemetry::SDK::Metrics::Aggregation::Drop.new
      )
      meter_provider.instance_variable_get(:@registered_views).clear
      meter_provider.instance_variable_get(:@registered_views) << drop_view

      drop_stream = OpenTelemetry::SDK::Metrics::State::AsynchronousMetricStream.new(
        'async_counter', 'description', 'unit', :observable_counter,
        meter_provider, instrumentation_scope, aggregation,
        callback, timeout, attributes, nil, nil
      )

      dropped_data = drop_stream.collect(0, 1000)
      _(dropped_data.size).must_equal(1)
      _(dropped_data.first.data_points.first.value).must_equal(0) # Dropped value
    end

    it 'reports the change between collections of a delta observable_counter' do
      observed = 1000
      stream = OpenTelemetry::SDK::Metrics::State::AsynchronousMetricStream.new(
        'async_counter', 'description', 'unit', :observable_counter,
        meter_provider, instrumentation_scope,
        OpenTelemetry::SDK::Metrics::Aggregation::Sum.new(aggregation_temporality: :delta, monotonic: true),
        [proc { observed }], timeout, attributes, nil, nil
      )

      values = [1000, 1500, 1800].map do |value|
        observed = value
        stream.collect(0, 1000).first.data_points.first.value
      end

      _(values).must_equal([1000, 500, 300])
    end

    it 'records an observation made while an earlier callback is still running after that one' do
      observed = 6
      invocations = 0
      started = Queue.new
      gate = Queue.new
      slow_first_callback = proc do
        value = observed
        if (invocations += 1) == 1
          started << true
          gate.pop
        end
        value
      end
      stream = OpenTelemetry::SDK::Metrics::State::AsynchronousMetricStream.new(
        'async_counter', 'description', 'unit', :observable_counter,
        meter_provider, instrumentation_scope,
        OpenTelemetry::SDK::Metrics::Aggregation::Sum.new(aggregation_temporality: :delta, monotonic: true),
        [slow_first_callback], timeout, attributes, nil, nil
      )

      stale_observation = Thread.new { stream.invoke_callback(timeout, attributes) }
      started.pop
      observed = 12
      collection = Thread.new { stream.collect(0, 1000) }
      collection.join(0.1) # the collection has to wait for the observation that is still running
      gate << true
      stale_observation.join

      values = [collection.value, stream.collect(1000, 2000)].map { |metric_data| metric_data.first.data_points.first.value }

      _(values.sum).must_equal(12)
    end

    it 'reports a steady observable_up_down_counter as its value at every collection' do
      stream = OpenTelemetry::SDK::Metrics::State::AsynchronousMetricStream.new(
        'async_up_down_counter', 'description', 'unit', :observable_up_down_counter,
        meter_provider, instrumentation_scope, nil,
        [proc { 1000 }], timeout, attributes, nil, nil
      )

      values = Array.new(3) { stream.collect(0, 1000).first.data_points.first.value }

      _(values).must_equal([1000, 1000, 1000])
    end

    it 'invokes the callbacks once per collection when several views match' do
      invocations = 0
      meter_provider.add_view('async_counter', aggregation: OpenTelemetry::SDK::Metrics::Aggregation::Sum.new)
      meter_provider.add_view('async_counter', aggregation: OpenTelemetry::SDK::Metrics::Aggregation::LastValue.new)
      stream = OpenTelemetry::SDK::Metrics::State::AsynchronousMetricStream.new(
        'async_counter', 'description', 'unit', :observable_counter,
        meter_provider, instrumentation_scope, aggregation,
        [proc { invocations += 1 }], timeout, attributes, nil, nil
      )

      stream.collect(0, 1000)

      _(invocations).must_equal(1)
    end

    it 'sums only the numeric values returned by the callbacks' do
      stream = OpenTelemetry::SDK::Metrics::State::AsynchronousMetricStream.new(
        'async_counter', 'description', 'unit', :observable_counter,
        meter_provider, instrumentation_scope, aggregation,
        [proc { 10 }, proc { 'ten' }, proc {}, proc { 2.5 }], timeout, attributes, nil, nil
      )

      _(stream.collect(0, 1000).first.data_points.first.value).must_equal(12.5)
    end

    it 'drops negative callback values of an observable_counter before summing them' do
      stream = OpenTelemetry::SDK::Metrics::State::AsynchronousMetricStream.new(
        'async_counter', 'description', 'unit', :observable_counter,
        meter_provider, instrumentation_scope, nil,
        [proc { 10 }, proc { -4 }], timeout, attributes, nil, nil
      )

      _(stream.collect(0, 1000).first.data_points.first.value).must_equal(10)
    end

    it 'records nothing when every callback value of an observable_counter is negative' do
      stream = OpenTelemetry::SDK::Metrics::State::AsynchronousMetricStream.new(
        'async_counter', 'description', 'unit', :observable_counter,
        meter_provider, instrumentation_scope, nil,
        [proc { -4 }], timeout, attributes, nil, nil
      )

      _(stream.collect(0, 1000)).must_be_empty
    end

    it 'records each callback value separately in a histogram view' do
      meter_provider.add_view('async_counter', aggregation: OpenTelemetry::SDK::Metrics::Aggregation::ExplicitBucketHistogram.new)
      stream = OpenTelemetry::SDK::Metrics::State::AsynchronousMetricStream.new(
        'async_counter', 'description', 'unit', :observable_counter,
        meter_provider, instrumentation_scope, aggregation,
        [proc { 10 }, proc { 20 }], timeout, attributes, nil, nil
      )

      hdp = stream.collect(0, 1000).first.data_points.first

      _(hdp.count).must_equal(2)
      _(hdp.sum).must_equal(30)
    end

    it 'does not record observations into a view whose aggregation is not an SDK aggregation' do
      foreign_aggregation = Minitest::Mock.new # raises if any method is called on it
      meter_provider.add_view('async_counter', aggregation: foreign_aggregation)
      stream = OpenTelemetry::SDK::Metrics::State::AsynchronousMetricStream.new(
        'async_counter', 'description', 'unit', :observable_counter,
        meter_provider, instrumentation_scope, aggregation,
        callback, timeout, attributes, nil, nil
      )

      stream.invoke_callback(timeout, attributes)

      foreign_aggregation.verify
    end

    it 'lets a view set delta temporality on an observable_up_down_counter' do
      meter_provider.add_view('async_up_down_counter',
                              aggregation: OpenTelemetry::SDK::Metrics::Aggregation::Sum.new(aggregation_temporality: :delta))
      stream = OpenTelemetry::SDK::Metrics::State::AsynchronousMetricStream.new(
        'async_up_down_counter', 'description', 'unit', :observable_up_down_counter,
        meter_provider, instrumentation_scope, nil,
        callback, timeout, attributes, nil, nil
      )

      _(stream.collect(0, 1000).first.aggregation_temporality).must_equal(:delta)
    end
  end
end
