# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
#
# SPDX-License-Identifier: Apache-2.0

require 'test_helper'

describe OpenTelemetry::SDK::Metrics::View::RegisteredView do
  describe '#registered_view' do
    before { reset_metrics_sdk }

    it 'emits metrics with no data_points if view is drop' do
      OpenTelemetry::SDK.configure

      metric_exporter = OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new
      OpenTelemetry.meter_provider.add_metric_reader(metric_exporter)

      meter = OpenTelemetry.meter_provider.meter('test')
      OpenTelemetry.meter_provider.add_view('counter', aggregation: ::OpenTelemetry::SDK::Metrics::Aggregation::Drop.new)

      counter = meter.create_counter('counter', unit: 'smidgen', description: 'a small amount of something')

      counter.add(1)
      counter.add(2, attributes: { 'a' => 'b' })

      metric_exporter.pull
      last_snapshot = metric_exporter.metric_snapshots

      _(last_snapshot).wont_be_empty
      _(last_snapshot[0].name).must_equal('counter')
      _(last_snapshot[0].unit).must_equal('smidgen')
      _(last_snapshot[0].description).must_equal('a small amount of something')

      _(last_snapshot[0].instrumentation_scope.name).must_equal('test')

      _(last_snapshot[0].data_points[0].value).must_equal 0
      _(last_snapshot[0].data_points[0].start_time_unix_nano).must_equal 0
      _(last_snapshot[0].data_points[0].time_unix_nano).must_equal 0

      _(last_snapshot[0].data_points[1].value).must_equal 0
      _(last_snapshot[0].data_points[1].start_time_unix_nano).must_equal 0
      _(last_snapshot[0].data_points[1].time_unix_nano).must_equal 0
    end

    it 'emits metrics with only last value in data_points if view is last_value' do
      OpenTelemetry::SDK.configure

      metric_exporter = OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new
      OpenTelemetry.meter_provider.add_metric_reader(metric_exporter)

      meter = OpenTelemetry.meter_provider.meter('test')
      OpenTelemetry.meter_provider.add_view('counter', aggregation: ::OpenTelemetry::SDK::Metrics::Aggregation::LastValue.new)

      counter = meter.create_counter('counter', unit: 'smidgen', description: 'a small amount of something')

      counter.add(1)
      counter.add(2)
      counter.add(3)
      counter.add(4)

      metric_exporter.pull
      last_snapshot = metric_exporter.metric_snapshots

      _(last_snapshot[0].data_points).wont_be_empty
      _(last_snapshot[0].data_points[0].value).must_equal 4
    end

    it 'emits metrics with sum of value in data_points if view is last_value but not matching to instrument' do
      OpenTelemetry::SDK.configure

      metric_exporter = OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new
      OpenTelemetry.meter_provider.add_metric_reader(metric_exporter)

      meter = OpenTelemetry.meter_provider.meter('test')
      OpenTelemetry.meter_provider.add_view('retnuoc', aggregation: ::OpenTelemetry::SDK::Metrics::Aggregation::LastValue.new)

      counter = meter.create_counter('counter', unit: 'smidgen', description: 'a small amount of something')

      counter.add(1)
      counter.add(2)
      counter.add(3)
      counter.add(4)

      metric_exporter.pull
      last_snapshot = metric_exporter.metric_snapshots

      _(last_snapshot[0].data_points).wont_be_empty
      _(last_snapshot[0].data_points[0].value).must_equal 10
    end
  end

  describe '#registered_view added after instrument creation' do
    before { reset_metrics_sdk }

    it 'applies the view to an already created instrument' do
      OpenTelemetry::SDK.configure

      metric_exporter = OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new
      OpenTelemetry.meter_provider.add_metric_reader(metric_exporter)

      meter = OpenTelemetry.meter_provider.meter('test')
      counter = meter.create_counter('counter', unit: 'smidgen', description: 'a small amount of something')

      OpenTelemetry.meter_provider.add_view('counter', aggregation: ::OpenTelemetry::SDK::Metrics::Aggregation::LastValue.new)

      counter.add(1)
      counter.add(2)
      counter.add(3)

      metric_exporter.pull
      last_snapshot = metric_exporter.metric_snapshots

      _(last_snapshot[0].name).must_equal('counter')
      _(last_snapshot[0].data_points).wont_be_empty
      _(last_snapshot[0].data_points[0].value).must_equal 3
    end

    it 'does not apply a view that does not match an already created instrument' do
      OpenTelemetry::SDK.configure

      metric_exporter = OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new
      OpenTelemetry.meter_provider.add_metric_reader(metric_exporter)

      meter = OpenTelemetry.meter_provider.meter('test')
      counter = meter.create_counter('counter', unit: 'smidgen', description: 'a small amount of something')

      OpenTelemetry.meter_provider.add_view('retnuoc', aggregation: ::OpenTelemetry::SDK::Metrics::Aggregation::LastValue.new)

      counter.add(1)
      counter.add(2)
      counter.add(3)

      metric_exporter.pull
      last_snapshot = metric_exporter.metric_snapshots

      _(last_snapshot[0].data_points).wont_be_empty
      _(last_snapshot[0].data_points[0].value).must_equal 6
    end

    it 'applies the view to an already created asynchronous instrument' do
      OpenTelemetry::SDK.configure

      metric_exporter = OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new
      OpenTelemetry.meter_provider.add_metric_reader(metric_exporter)

      meter = OpenTelemetry.meter_provider.meter('test')
      callback = proc { 42 }
      meter.create_observable_counter('async_counter', unit: 'smidgen', description: 'an async counter', callback: callback)

      OpenTelemetry.meter_provider.add_view('async_counter', aggregation: ::OpenTelemetry::SDK::Metrics::Aggregation::Drop.new)

      metric_exporter.pull
      last_snapshot = metric_exporter.metric_snapshots

      _(last_snapshot[0].name).must_equal('async_counter')
      _(last_snapshot[0].data_points[0].value).must_equal 0
    end

    it 'applies the view to instruments of every meter and metric reader' do
      OpenTelemetry::SDK.configure

      first_exporter = OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new
      second_exporter = OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new
      OpenTelemetry.meter_provider.add_metric_reader(first_exporter)
      OpenTelemetry.meter_provider.add_metric_reader(second_exporter)

      first_counter = OpenTelemetry.meter_provider.meter('first').create_counter('counter')
      second_counter = OpenTelemetry.meter_provider.meter('second').create_counter('counter')

      OpenTelemetry.meter_provider.add_view('counter', aggregation: ::OpenTelemetry::SDK::Metrics::Aggregation::LastValue.new)

      first_counter.add(1)
      first_counter.add(2)
      second_counter.add(3)
      second_counter.add(4)

      [first_exporter, second_exporter].each do |exporter|
        exporter.pull

        _(exporter.metric_snapshots.map { |snapshot| snapshot.data_points[0].value }.sort).must_equal [2, 4]
      end
    end

    it 'does not report measurements recorded before the view was added' do
      OpenTelemetry::SDK.configure

      metric_exporter = OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new
      OpenTelemetry.meter_provider.add_metric_reader(metric_exporter)

      meter = OpenTelemetry.meter_provider.meter('test')
      counter = meter.create_counter('counter')
      counter.add(5)

      OpenTelemetry.meter_provider.add_view('counter', aggregation: ::OpenTelemetry::SDK::Metrics::Aggregation::Sum.new)

      counter.add(1)

      metric_exporter.pull
      last_snapshot = metric_exporter.metric_snapshots

      _(last_snapshot[0].data_points[0].value).must_equal 1
    end
  end

  describe '#registered_view with asynchronous counters' do
    before { reset_metrics_sdk }

    it 'emits asynchronous counter metrics with no data_points if view is drop' do
      OpenTelemetry::SDK.configure

      metric_exporter = OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new
      OpenTelemetry.meter_provider.add_metric_reader(metric_exporter)

      meter = OpenTelemetry.meter_provider.meter('test')
      OpenTelemetry.meter_provider.add_view('async_counter', aggregation: ::OpenTelemetry::SDK::Metrics::Aggregation::Drop.new)

      callback = proc { 42 }
      meter.create_observable_counter('async_counter', unit: 'smidgen', description: 'an async counter', callback: callback)

      metric_exporter.pull
      last_snapshot = metric_exporter.metric_snapshots

      _(last_snapshot).wont_be_empty
      _(last_snapshot[0].name).must_equal('async_counter')
      _(last_snapshot[0].unit).must_equal('smidgen')
      _(last_snapshot[0].description).must_equal('an async counter')
      _(last_snapshot[0].instrumentation_scope.name).must_equal('test')

      _(last_snapshot[0].data_points[0].value).must_equal 0
      _(last_snapshot[0].data_points[0].start_time_unix_nano).must_equal 0
      _(last_snapshot[0].data_points[0].time_unix_nano).must_equal 0
    end

    it 'emits asynchronous counter metrics with only last value in data_points if view is last_value' do
      OpenTelemetry::SDK.configure

      metric_exporter = OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new
      OpenTelemetry.meter_provider.add_metric_reader(metric_exporter)

      meter = OpenTelemetry.meter_provider.meter('test')
      OpenTelemetry.meter_provider.add_view('async_counter', aggregation: ::OpenTelemetry::SDK::Metrics::Aggregation::LastValue.new)

      # Create a callback that returns different values each time it's called
      call_count = 0
      callback = proc do
        call_count += 1
        final_count = call_count * 10
        final_count
      end

      meter.create_observable_counter('async_counter', unit: 'smidgen', description: 'an async counter', callback: callback)

      # Trigger multiple collections to simulate multiple callback invocations
      3.times { metric_exporter.pull }
      last_snapshot = metric_exporter.metric_snapshots

      # Reason that use 3rd from last_snapshot, because in_memory_metrics_pull exporter
      # will store each collected metrics into its own data store unit (special case for the type of exporter)
      _(last_snapshot[2].data_points).wont_be_empty
      _(last_snapshot[2].data_points[0].value).must_equal 30
    end

    it 'emits asynchronous counter metrics with sum of values if view is drop but not matching to instrument' do
      OpenTelemetry::SDK.configure

      metric_exporter = OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new
      OpenTelemetry.meter_provider.add_metric_reader(metric_exporter)

      meter = OpenTelemetry.meter_provider.meter('test')
      # View name doesn't match the instrument name
      OpenTelemetry.meter_provider.add_view('retnuoc_cnysa', aggregation: ::OpenTelemetry::SDK::Metrics::Aggregation::Drop.new)

      callback = proc { 15 }
      meter.create_observable_counter('async_counter', unit: 'smidgen', description: 'an async counter', callback: callback)

      metric_exporter.pull
      last_snapshot = metric_exporter.metric_snapshots

      _(last_snapshot[0].data_points).wont_be_empty
      # Since view doesn't match, it should use default aggregation (sum for counters)
      _(last_snapshot[0].data_points[0].value).must_equal 15
    end

    it 'emits asynchronous counter metrics with multiple registered views' do
      OpenTelemetry::SDK.configure

      metric_exporter = OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new
      OpenTelemetry.meter_provider.add_metric_reader(metric_exporter)

      meter = OpenTelemetry.meter_provider.meter('test')
      # Add multiple views for the same instrument
      OpenTelemetry.meter_provider.add_view('async_counter', aggregation: ::OpenTelemetry::SDK::Metrics::Aggregation::Sum.new)
      OpenTelemetry.meter_provider.add_view('async_counter', aggregation: ::OpenTelemetry::SDK::Metrics::Aggregation::LastValue.new)

      callback = proc { 25 }
      asynch_counter = meter.create_observable_counter('async_counter', unit: 'smidgen', description: 'an async counter', callback: callback)
      asynch_counter.observe
      asynch_counter.observe

      metric_exporter.pull
      last_snapshot = metric_exporter.metric_snapshots

      # Should have multiple metric data entries (one for each view)
      _(last_snapshot.size).must_be :>=, 2

      # All should have the same instrument metadata
      last_snapshot.each do |snapshot|
        _(snapshot.name).must_equal('async_counter')
        _(snapshot.unit).must_equal('smidgen')
        _(snapshot.description).must_equal('an async counter')
        _(snapshot.instrumentation_scope.name).must_equal('test')
        _(snapshot.data_points).wont_be_empty
      end

      _(last_snapshot[0].data_points.first.value).must_equal 75 # view aggregation sum
      _(last_snapshot[1].data_points.first.value).must_equal 25 # view aggregation last value
    end

    it 'emits asynchronous counter metrics with view attribute filtering' do
      OpenTelemetry::SDK.configure

      metric_exporter = OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new
      OpenTelemetry.meter_provider.add_metric_reader(metric_exporter)

      meter = OpenTelemetry.meter_provider.meter('test')

      # Create a view that keeps only some of the observed attributes
      view_with_attributes = OpenTelemetry::SDK::Metrics::View::RegisteredView.new(
        'async_counter',
        aggregation: ::OpenTelemetry::SDK::Metrics::Aggregation::Sum.new,
        attribute_keys: ['environment']
      )
      OpenTelemetry.meter_provider.instance_variable_get(:@registered_views) << view_with_attributes

      callback = proc { 35 }
      observable_counter = meter.create_observable_counter('async_counter', unit: 'smidgen', description: 'an async counter', callback: callback)
      observable_counter.add_attributes({ 'environment' => 'test', 'original' => 'value' })

      metric_exporter.pull
      last_snapshot = metric_exporter.metric_snapshots

      _(last_snapshot[0].data_points).wont_be_empty
      _(last_snapshot[0].data_points[0].value).must_equal 35

      # Attributes not in the allow-list are dropped from the stream
      _(last_snapshot[0].data_points[0].attributes).must_equal({ 'environment' => 'test' })
    end
  end

  describe '#filter_attributes' do
    let(:attributes) { { 'env' => 'prod', 'region' => 'us-east-1', 'host' => 'a' } }

    def view(**options)
      OpenTelemetry::SDK::Metrics::View::RegisteredView.new('counter', **options)
    end

    it 'keeps all attributes when attribute_keys is not configured' do
      _(view.filter_attributes(attributes)).must_equal(attributes)
    end

    it 'returns an empty Hash for nil attributes' do
      _(view.filter_attributes(nil)).must_equal({})
      _(view(attribute_keys: ['env']).filter_attributes(nil)).must_equal({})
    end

    it 'keeps only the listed keys when given an Array' do
      _(view(attribute_keys: %w[env host]).filter_attributes(attributes)).must_equal({ 'env' => 'prod', 'host' => 'a' })
    end

    it 'drops all attributes when given an empty Array' do
      _(view(attribute_keys: []).filter_attributes(attributes)).must_equal({})
    end

    it 'accepts a single key' do
      _(view(attribute_keys: 'env').filter_attributes(attributes)).must_equal({ 'env' => 'prod' })
    end

    it 'accepts symbol keys' do
      _(view(attribute_keys: [:env]).filter_attributes(attributes)).must_equal({ 'env' => 'prod' })
    end

    it 'does not modify the measurement attributes' do
      view(attribute_keys: { excluded: ['host'] }).filter_attributes(attributes)
      _(attributes).must_equal({ 'env' => 'prod', 'region' => 'us-east-1', 'host' => 'a' })
    end

    describe 'with a Hash' do
      let(:attributes) { { 'env' => 'prod', 'region' => 'us-east-1', 'host' => 'a', 'included' => 'i', 'excluded' => 'e' } }

      all_keys = %w[env region host included excluded]

      [
        # Empty
        [{}, all_keys],
        # Only Symbol :included / :excluded keys
        [{ included: ['env'] }, %w[env]],
        [{ excluded: ['env'] }, %w[region host included excluded]],
        [{ included: %w[env region], excluded: ['host'] }, %w[env region]],
        [{ included: [] }, []],
        [{ excluded: [] }, all_keys],
        [{ included: nil }, all_keys],
        [{ included: 'env' }, %w[env]],
        # Only attribute keys: legacy allow-list, values ignored
        [{ 'env' => nil, 'host' => nil }, %w[env host]],
        [{ env: 'x' }, %w[env]],
        # String 'included' / 'excluded' are attribute names, not the new form
        [{ 'included' => [] }, %w[included]],
        [{ 'included' => nil }, %w[included]],
        [{ 'excluded' => nil }, %w[excluded]],
        [{ 'included' => 'env' }, %w[included]],
        [{ 'included' => ['env'] }, %w[included]],
        [{ 'included' => nil, 'host' => nil }, %w[host included]]
      ].each do |attribute_keys, kept|
        it "keeps #{kept.inspect} for #{attribute_keys.inspect}" do
          _(view(attribute_keys: attribute_keys).filter_attributes(attributes)).must_equal(attributes.slice(*kept))
        end
      end

      it 'treats a key that is both included and excluded as excluded and warns' do
        OpenTelemetry::TestHelpers.with_test_logger do |log_stream|
          filtered = view(attribute_keys: { included: %w[env host], excluded: ['host'] }).filter_attributes(attributes)

          _(filtered).must_equal({ 'env' => 'prod' })
          _(log_stream.string).must_match(/attribute_keys \["host"\] are both included and excluded/)
        end
      end

      [
        { included: ['env'], 'host' => nil },
        { excluded: ['env'], host: nil },
        { included: ['env'], excluded: ['host'], 'region' => nil },
        { included: ['env'], 'included' => ['host'] },
        { 'included' => ['env'], excluded: ['host'] }
      ].each do |attribute_keys|
        it "warns and keeps all attributes for #{attribute_keys.inspect}" do
          OpenTelemetry::TestHelpers.with_test_logger do |log_stream|
            filtered = view(attribute_keys: attribute_keys).filter_attributes(attributes)

            _(filtered).must_equal(attributes)
            _(log_stream.string).must_match(%r{attribute_keys cannot mix :included/:excluded with other keys})
          end
        end
      end
    end
  end

  describe '#registered_view stream configuration' do
    let(:metric_exporter) { OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new }
    let(:meter) { OpenTelemetry.meter_provider.meter('test') }

    before do
      reset_metrics_sdk
      OpenTelemetry::SDK.configure
      OpenTelemetry.meter_provider.add_metric_reader(metric_exporter)
    end

    it 'exposes description and exemplar_reservoir from options' do
      reservoir = OpenTelemetry::SDK::Metrics::Exemplar::SimpleFixedSizeExemplarReservoir.new(max_size: 1)
      view = OpenTelemetry::SDK::Metrics::View::RegisteredView.new(
        'counter',
        aggregation: OpenTelemetry::SDK::Metrics::Aggregation::Sum.new,
        description: 'view description',
        exemplar_reservoir: reservoir
      )

      _(view.description).must_equal('view description')
      _(view.exemplar_reservoir).must_equal(reservoir)
      _(view.aggregation.exemplar_reservoir).must_equal(reservoir)
    end

    it 'defaults description and exemplar_reservoir to nil' do
      aggregation = OpenTelemetry::SDK::Metrics::Aggregation::Sum.new
      default_reservoir = aggregation.exemplar_reservoir
      view = OpenTelemetry::SDK::Metrics::View::RegisteredView.new('counter', aggregation: aggregation)

      _(view.description).must_be_nil
      _(view.exemplar_reservoir).must_be_nil
      _(view.aggregation.exemplar_reservoir).must_equal(default_reservoir)
    end

    it 'ignores exemplar_reservoir for aggregations without a reservoir' do
      reservoir = OpenTelemetry::SDK::Metrics::Exemplar::SimpleFixedSizeExemplarReservoir.new(max_size: 1)
      view = OpenTelemetry::SDK::Metrics::View::RegisteredView.new(
        'counter',
        aggregation: OpenTelemetry::SDK::Metrics::Aggregation::Drop.new,
        exemplar_reservoir: reservoir
      )

      _(view.exemplar_reservoir).must_equal(reservoir)
      _(view.valid_aggregation?).must_equal true
    end

    it 'overrides the instrument description with the view description' do
      OpenTelemetry.meter_provider.add_view('counter',
                                            aggregation: OpenTelemetry::SDK::Metrics::Aggregation::Sum.new,
                                            description: 'view description')

      counter = meter.create_counter('counter', unit: 'smidgen', description: 'instrument description')
      counter.add(1)

      metric_exporter.pull
      last_snapshot = metric_exporter.metric_snapshots

      _(last_snapshot.size).must_equal 1
      _(last_snapshot[0].description).must_equal('view description')
      _(last_snapshot[0].data_points[0].value).must_equal 1
    end

    it 'keeps the instrument description when the view has no description' do
      OpenTelemetry.meter_provider.add_view('counter', aggregation: OpenTelemetry::SDK::Metrics::Aggregation::Sum.new)

      counter = meter.create_counter('counter', unit: 'smidgen', description: 'instrument description')
      counter.add(1)

      metric_exporter.pull
      last_snapshot = metric_exporter.metric_snapshots

      _(last_snapshot[0].description).must_equal('instrument description')
    end

    it 'applies description per view when multiple views match' do
      OpenTelemetry.meter_provider.add_view('counter',
                                            aggregation: OpenTelemetry::SDK::Metrics::Aggregation::Sum.new,
                                            description: 'sum view')
      OpenTelemetry.meter_provider.add_view('counter',
                                            aggregation: OpenTelemetry::SDK::Metrics::Aggregation::LastValue.new)

      counter = meter.create_counter('counter', description: 'instrument description')
      counter.add(1)
      counter.add(2)

      metric_exporter.pull
      last_snapshot = metric_exporter.metric_snapshots

      _(last_snapshot.size).must_equal 2
      _(last_snapshot[0].description).must_equal('sum view')
      _(last_snapshot[0].data_points[0].value).must_equal 3
      _(last_snapshot[1].description).must_equal('instrument description')
      _(last_snapshot[1].data_points[0].value).must_equal 2
    end

    it 'overrides the asynchronous instrument description with the view description' do
      OpenTelemetry.meter_provider.add_view('async_counter',
                                            aggregation: OpenTelemetry::SDK::Metrics::Aggregation::Sum.new,
                                            description: 'view description')

      callback = proc { 10 }
      async_counter = meter.create_observable_counter('async_counter', unit: 'smidgen', description: 'instrument description', callback: callback)
      async_counter.observe

      metric_exporter.pull
      last_snapshot = metric_exporter.metric_snapshots

      _(last_snapshot[0].description).must_equal('view description')
    end

    describe 'exemplar_reservoir' do
      before do
        OpenTelemetry.meter_provider.enable_exemplar_filter(exemplar_filter: OpenTelemetry::SDK::Metrics::Exemplar::AlwaysOnExemplarFilter)
      end

      it 'uses the view exemplar_reservoir for the view aggregation' do
        OpenTelemetry.meter_provider.add_view(
          'counter',
          aggregation: OpenTelemetry::SDK::Metrics::Aggregation::Sum.new,
          exemplar_reservoir: OpenTelemetry::SDK::Metrics::Exemplar::SimpleFixedSizeExemplarReservoir.new(max_size: 1)
        )

        counter = meter.create_counter('counter')
        counter.add(1, attributes: { 'a' => 'b' })
        counter.add(2, attributes: { 'a' => 'b' })
        counter.add(3, attributes: { 'a' => 'b' })

        metric_exporter.pull
        last_snapshot = metric_exporter.metric_snapshots

        _(last_snapshot[0].data_points[0].value).must_equal 6
        _(last_snapshot[0].data_points[0].exemplars.size).must_equal 1
      end

      it 'drops exemplars when the view exemplar_reservoir is noop' do
        OpenTelemetry.meter_provider.add_view(
          'counter',
          aggregation: OpenTelemetry::SDK::Metrics::Aggregation::Sum.new,
          exemplar_reservoir: OpenTelemetry::SDK::Metrics::Exemplar::NoopExemplarReservoir.new
        )

        counter = meter.create_counter('counter')
        counter.add(1)
        counter.add(2)

        metric_exporter.pull
        last_snapshot = metric_exporter.metric_snapshots

        _(last_snapshot[0].data_points[0].value).must_equal 3
        _(last_snapshot[0].data_points[0].exemplars).must_be_empty
      end

      it 'uses the view exemplar_reservoir for histogram aggregation' do
        OpenTelemetry.meter_provider.add_view(
          'histogram',
          aggregation: OpenTelemetry::SDK::Metrics::Aggregation::ExplicitBucketHistogram.new,
          exemplar_reservoir: OpenTelemetry::SDK::Metrics::Exemplar::SimpleFixedSizeExemplarReservoir.new(max_size: 1)
        )

        histogram = meter.create_histogram('histogram')
        histogram.record(1)
        histogram.record(50)
        histogram.record(500)

        metric_exporter.pull
        last_snapshot = metric_exporter.metric_snapshots

        _(last_snapshot[0].data_points[0].count).must_equal 3
        _(last_snapshot[0].data_points[0].exemplars.size).must_equal 1
      end

      it 'uses the view exemplar_reservoir for asynchronous instruments' do
        OpenTelemetry.meter_provider.add_view(
          'async_counter',
          aggregation: OpenTelemetry::SDK::Metrics::Aggregation::Sum.new,
          exemplar_reservoir: OpenTelemetry::SDK::Metrics::Exemplar::NoopExemplarReservoir.new
        )

        callback = proc { 10 }
        async_counter = meter.create_observable_counter('async_counter', callback: callback)
        async_counter.observe

        metric_exporter.pull
        last_snapshot = metric_exporter.metric_snapshots

        _(last_snapshot[0].data_points[0].exemplars).must_be_empty
      end
    end
  end

  describe '#registered_view select instrument' do
    let(:registered_view) { OpenTelemetry::SDK::Metrics::View::RegisteredView.new(nil, aggregation: ::OpenTelemetry::SDK::Metrics::Aggregation::LastValue.new) }
    let(:instrumentation_scope) do
      OpenTelemetry::SDK::InstrumentationScope.new('test_scope', '1.0.1')
    end

    let(:metric_stream) do
      OpenTelemetry::SDK::Metrics::State::MetricStream.new('test', 'description', 'smidgen', :counter, nil, instrumentation_scope, nil, nil, nil)
    end

    it 'registered view with matching name' do
      registered_view.instance_variable_set(:@name, 'test')
      registered_view.send(:generate_regex_pattern, 'test')
      _(registered_view.match_instrument?(metric_stream)).must_equal true
    end

    it 'registered view with matching type' do
      registered_view.instance_variable_set(:@options, { type: :counter })
      _(registered_view.match_instrument?(metric_stream)).must_equal true
    end

    it 'registered view with matching version' do
      registered_view.instance_variable_set(:@options, { meter_version: '1.0.1' })
      _(registered_view.match_instrument?(metric_stream)).must_equal true
    end

    it 'registered view with matching meter_name' do
      registered_view.instance_variable_set(:@options, { meter_name: 'test_scope' })
      _(registered_view.match_instrument?(metric_stream)).must_equal true
    end

    it 'do not registered view with unmatching name and matching type' do
      registered_view.instance_variable_set(:@options, { type: :counter })
      registered_view.instance_variable_set(:@name, 'tset')
      _(registered_view.match_instrument?(metric_stream)).must_equal false
    end

    describe '#name_match' do
      it 'name_match_for_wild_card' do
        registered_view.instance_variable_set(:@name, 'log*2024?.txt')
        registered_view.send(:generate_regex_pattern, 'log*2024?.txt')
        _(registered_view.name_match('logfile20242.txt')).must_equal true
        _(registered_view.name_match('log2024a.txt')).must_equal true
        _(registered_view.name_match('log_test_2024.txt')).must_equal false
      end

      it 'name_match_for_*' do
        registered_view.instance_variable_set(:@name, '*')
        registered_view.send(:generate_regex_pattern, '*')
        _(registered_view.name_match('*')).must_equal true
        _(registered_view.name_match('aaaaaaaaa')).must_equal true
        _(registered_view.name_match('!@#$%^&')).must_equal true
      end
    end

    describe 'cardinality limit in views' do
      before { reset_metrics_sdk }

      it 'applies cardinality limit from view configuration' do
        OpenTelemetry::SDK.configure

        metric_exporter = OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new
        OpenTelemetry.meter_provider.add_metric_reader(metric_exporter)

        meter = OpenTelemetry.meter_provider.meter('test')

        # Create a view with cardinality limit
        OpenTelemetry.meter_provider.add_view(
          'test_counter',
          aggregation: OpenTelemetry::SDK::Metrics::Aggregation::Sum.new,
          aggregation_cardinality_limit: 3
        )

        counter = meter.create_counter('test_counter')

        # Add more data points than the view's cardinality limit
        counter.add(1, attributes: { 'key' => 'a' })
        counter.add(2, attributes: { 'key' => 'b' })
        counter.add(3, attributes: { 'key' => 'c' }) # Should trigger overflow

        metric_exporter.pull
        last_snapshot = metric_exporter.metric_snapshots

        _(last_snapshot).wont_be_empty
        _(last_snapshot[0].data_points.size).must_equal(3)

        # Find overflow data point
        overflow_point = last_snapshot[0].data_points.find do |dp|
          dp.attributes == { 'otel.metric.overflow' => true }
        end
        _(overflow_point).wont_be_nil
        _(overflow_point.value).must_equal(3)
      end

      it 'view cardinality limit overrides global limit' do
        OpenTelemetry::SDK.configure

        metric_exporter = OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new(aggregation_cardinality_limit: 10)
        OpenTelemetry.meter_provider.add_metric_reader(metric_exporter)

        meter = OpenTelemetry.meter_provider.meter('test')

        # View with stricter cardinality limit than global
        OpenTelemetry.meter_provider.add_view(
          'test_counter',
          aggregation: OpenTelemetry::SDK::Metrics::Aggregation::Sum.new,
          aggregation_cardinality_limit: 2
        )

        counter = meter.create_counter('test_counter')

        counter.add(1, attributes: { 'key' => 'a' })
        counter.add(2, attributes: { 'key' => 'b' }) # Should trigger overflow immediately

        metric_exporter.pull
        last_snapshot = metric_exporter.metric_snapshots

        _(last_snapshot[0].data_points.size).must_equal(2) # Limited by view's cardinality limit

        overflow_point = last_snapshot[0].data_points.find do |dp|
          dp.attributes == { 'otel.metric.overflow' => true }
        end
        _(overflow_point).wont_be_nil
        _(overflow_point.value).must_equal(2)
      end

      it 'handles zero cardinality limit in view' do
        OpenTelemetry::SDK.configure

        metric_exporter = OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new
        OpenTelemetry.meter_provider.add_metric_reader(metric_exporter)

        meter = OpenTelemetry.meter_provider.meter('test')

        OpenTelemetry.meter_provider.add_view(
          'test_counter',
          aggregation: OpenTelemetry::SDK::Metrics::Aggregation::Sum.new,
          aggregation_cardinality_limit: 0
        )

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

      it 'works with histogram aggregation and cardinality limit' do
        OpenTelemetry::SDK.configure

        metric_exporter = OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new
        OpenTelemetry.meter_provider.add_metric_reader(metric_exporter)

        meter = OpenTelemetry.meter_provider.meter('test')

        OpenTelemetry.meter_provider.add_view(
          'test_histogram',
          aggregation: OpenTelemetry::SDK::Metrics::Aggregation::ExplicitBucketHistogram.new,
          aggregation_cardinality_limit: 2
        )

        histogram = meter.create_histogram('test_histogram')

        histogram.record(5, attributes: { 'key' => 'a' })
        histogram.record(15, attributes: { 'key' => 'b' }) # Should trigger overflow
        histogram.record(20, attributes: { 'key' => 'c' })

        metric_exporter.pull
        last_snapshot = metric_exporter.metric_snapshots

        _(last_snapshot[0].data_points.size).must_equal(2)

        overflow_point = last_snapshot[0].data_points.find do |dp|
          dp.attributes == { 'otel.metric.overflow' => true }
        end
        _(overflow_point).wont_be_nil
        _(overflow_point.count).must_equal(2)
        _(overflow_point.sum).must_equal(35)
      end
    end
  end
end
