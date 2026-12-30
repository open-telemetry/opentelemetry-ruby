# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
#
# SPDX-License-Identifier: Apache-2.0

require 'test_helper'

describe OpenTelemetry::SDK::Metrics::Export::PeriodicMetricReader do
  PeriodicMetricReader = OpenTelemetry::SDK::Metrics::Export::PeriodicMetricReader
  SUCCESS = OpenTelemetry::SDK::Metrics::Export::SUCCESS

  class TestExporter
    def initialize(status_codes: nil, force_flush_status: SUCCESS, shutdown_status: SUCCESS)
      @status_codes = status_codes || []
      @exported_metrics = []
      @export_batches = []
      @force_flush_status = force_flush_status
      @shutdown_status = shutdown_status
      @force_flush_count = 0
    end

    attr_reader :exported_metrics, :export_batches, :export_timeout, :force_flush_count, :force_flush_timeout, :shutdown_timeout

    def export(metrics, timeout: nil)
      @export_timeout = timeout
      s = @status_codes.shift
      if s.nil? || s == SUCCESS
        @exported_metrics.concat(metrics)
        @export_batches << metrics
        SUCCESS
      else
        s
      end
    end

    def shutdown(timeout: nil)
      @shutdown_timeout = timeout
      @shutdown_status
    end

    def force_flush(timeout: nil)
      @force_flush_count += 1
      @force_flush_timeout = timeout
      @force_flush_status
    end
  end

  describe 'succesful exporter' do
    let(:exporter) { TestExporter.new(status_codes: [SUCCESS]) }
    let(:reader) { PeriodicMetricReader.new(exporter: exporter) }

    it 'logs successful export as debug' do
      mock_logger = Minitest::Mock.new
      mock_logger.expect(:debug, nil, ['Successfully exported metrics'])

      # Stub collect to return a non-empty array so export is actually called
      reader.stub(:collect, ['mock_metric']) do
        OpenTelemetry.stub(:logger, mock_logger) do
          reader.force_flush
        end
      end

      reader.shutdown
      mock_logger.verify
    end

    it 'returns no metrics and does not export after shutdown' do
      meter_provider = OpenTelemetry::SDK::Metrics::MeterProvider.new
      meter_provider.add_metric_reader(reader)
      counter = meter_provider.meter('test').create_counter('counter')

      reader.shutdown
      counter.add(1)

      _(reader.collect).must_equal []
      reader.force_flush
      _(exporter.exported_metrics).must_be_empty
    end
  end

  describe 'collection status' do
    collection_result = OpenTelemetry::SDK::Metrics::Export::CollectionResult
    export = OpenTelemetry::SDK::Metrics::Export

    let(:exporter) { TestExporter.new }
    let(:reader) { PeriodicMetricReader.new(exporter: exporter) }

    after { reader.shutdown }

    it 'does not export when collection fails' do
      failed = collection_result.new([], export::FAILURE)

      reader.stub(:collect_with_result, failed) do
        _(reader.send(:export)).must_equal export::FAILURE
      end

      _(exporter.exported_metrics).must_be_empty
    end

    it 'warns and still exports partial metrics when time remains' do
      timed_out = collection_result.new(['mock_metric'], export::TIMEOUT)

      with_test_logger do |log_stream|
        reader.stub(:collect_with_result, timed_out) do
          _(reader.force_flush).must_equal export::TIMEOUT
        end

        _(log_stream.string).must_match(/Timed out while collecting metrics/)
      end
      _(exporter.exported_metrics).must_equal ['mock_metric']
    end

    it 'exports the collected metrics when collection succeeds' do
      succeeded = collection_result.new(['mock_metric'], export::SUCCESS)

      reader.stub(:collect_with_result, succeeded) do
        _(reader.send(:export)).must_equal export::SUCCESS
      end

      _(exporter.exported_metrics).must_equal ['mock_metric']
    end

    it 'passes the export timeout to collection' do
      captured_timeout = nil
      collect_stub = lambda do |timeout:|
        captured_timeout = timeout
        collection_result.new([], export::SUCCESS)
      end

      reader.stub(:collect_with_result, collect_stub) { reader.force_flush(timeout: 5) }

      _(captured_timeout).must_equal 5
    end

    it 'passes only the time remaining after collection to the exporter' do
      succeeded = collection_result.new(['mock_metric'], export::SUCCESS)
      clock = [0, 3]

      reader.stub(:collect_with_result, succeeded) do
        OpenTelemetry::Common::Utilities.stub(:timeout_timestamp, -> { clock.shift }) do
          reader.send(:export, timeout: 5)
        end
      end

      _(exporter.export_timeout).must_equal 2
    end

    it 'counts time spent waiting for an in-flight export against the timeout' do
      succeeded = collection_result.new(['mock_metric'], export::SUCCESS)
      export_mutex = reader.instance_variable_get(:@export_mutex)

      reader.stub(:collect_with_result, succeeded) do
        export_mutex.lock
        waiter = Thread.new { reader.send(:export, timeout: 1) }
        Thread.pass until waiter.status == 'sleep'
        sleep 0.2
        export_mutex.unlock
        waiter.join
      end

      _(exporter.export_timeout).must_be :<=, 0.8
    end
  end

  describe '#force_flush status' do
    export = OpenTelemetry::SDK::Metrics::Export

    after { reader.shutdown }

    describe 'when the export fails' do
      let(:exporter) { TestExporter.new(status_codes: [export::FAILURE]) }
      let(:reader) { PeriodicMetricReader.new(exporter: exporter) }

      it 'returns FAILURE' do
        reader.stub(:collect, ['mock_metric']) { _(reader.force_flush).must_equal export::FAILURE }
      end
    end

    describe 'when the export times out' do
      let(:exporter) { TestExporter.new(status_codes: [export::TIMEOUT]) }
      let(:reader) { PeriodicMetricReader.new(exporter: exporter) }

      it 'returns TIMEOUT' do
        reader.stub(:collect, ['mock_metric']) { _(reader.force_flush).must_equal export::TIMEOUT }
      end
    end

    describe "when the exporter's force_flush fails" do
      let(:exporter) { TestExporter.new(force_flush_status: export::FAILURE) }
      let(:reader) { PeriodicMetricReader.new(exporter: exporter) }

      it 'returns FAILURE even though the export succeeded' do
        reader.stub(:collect, ['mock_metric']) { _(reader.force_flush).must_equal export::FAILURE }
        _(exporter.exported_metrics).must_equal ['mock_metric']
      end
    end

    describe "when both the export and the exporter's force_flush fail" do
      let(:exporter) { TestExporter.new(status_codes: [export::TIMEOUT], force_flush_status: export::FAILURE) }
      let(:reader) { PeriodicMetricReader.new(exporter: exporter) }

      it 'returns the most severe result' do
        reader.stub(:collect, ['mock_metric']) { _(reader.force_flush).must_equal export::TIMEOUT }
      end
    end

    describe 'when a timeout is given' do
      let(:exporter) { TestExporter.new }
      let(:reader) { PeriodicMetricReader.new(exporter: exporter) }

      it "passes the time remaining after export to the exporter's force_flush" do
        # force_flush start, export start, export remaining, force_flush remaining
        clock = [0, 0, 1, 4]

        reader.stub(:collect_with_result, OpenTelemetry::SDK::Metrics::Export::CollectionResult.new(['mock_metric'], export::SUCCESS)) do
          OpenTelemetry::Common::Utilities.stub(:timeout_timestamp, -> { clock.shift }) do
            reader.force_flush(timeout: 5)
          end
        end

        _(exporter.export_timeout).must_equal 4
        _(exporter.force_flush_timeout).must_equal 1
      end
    end

    describe 'when there is nothing to export' do
      let(:exporter) { TestExporter.new }
      let(:reader) { PeriodicMetricReader.new(exporter: exporter) }

      it "returns SUCCESS and still calls the exporter's force_flush" do
        reader.stub(:collect, []) { _(reader.force_flush).must_equal export::SUCCESS }
        _(exporter.force_flush_count).must_equal 1
      end
    end
  end

  describe '#shutdown status' do
    export = OpenTelemetry::SDK::Metrics::Export

    it 'returns TIMEOUT without flushing or shutting down the exporter when the worker does not stop in time' do
      thread = Minitest::Mock.new
      thread.expect(:join, nil, [1])
      exporter = TestExporter.new
      reader = Thread.stub(:new, -> { thread }) { PeriodicMetricReader.new(exporter: exporter) }

      _(reader.shutdown(timeout: 1)).must_equal export::TIMEOUT
      _(exporter.force_flush_count).must_equal 0
      _(exporter.shutdown_timeout).must_be_nil
      thread.verify
    end

    it "returns FAILURE when the exporter's shutdown fails" do
      reader = PeriodicMetricReader.new(exporter: TestExporter.new(shutdown_status: export::FAILURE))

      _(reader.shutdown).must_equal export::FAILURE
    end

    it "returns FAILURE when the exporter's force_flush fails" do
      reader = PeriodicMetricReader.new(exporter: TestExporter.new(force_flush_status: export::FAILURE))

      _(reader.shutdown).must_equal export::FAILURE
    end

    it 'treats an exporter that reports no status as SUCCESS' do
      reader = PeriodicMetricReader.new(exporter: TestExporter.new(force_flush_status: nil, shutdown_status: nil))

      _(reader.shutdown).must_equal export::SUCCESS
    end

    it 'passes the time remaining to the exporter' do
      exporter = TestExporter.new
      reader = PeriodicMetricReader.new(exporter: exporter)
      # shutdown start, exporter force_flush remaining, exporter shutdown remaining
      clock = [0, 0.25, 0.75]

      reader.stub(:export, nil) do
        OpenTelemetry::Common::Utilities.stub(:timeout_timestamp, -> { clock.shift }) do
          reader.shutdown(timeout: 1)
        end
      end

      _(exporter.force_flush_timeout).must_equal 0.75
      _(exporter.shutdown_timeout).must_equal 0.25
    end
  end

  describe 'with metric producers' do
    export = OpenTelemetry::SDK::Metrics::Export

    class TimeoutRecordingExporter < TestExporter
      attr_reader :timeouts

      def initialize
        super
        @timeouts = []
      end

      def export(metrics, timeout: nil)
        @timeouts << timeout
        super
      end
    end

    # Advances a fake clock while producing, like a bridge that takes time to respond.
    class ClockAdvancingMetricProducer < OpenTelemetry::SDK::Metrics::Export::MetricProducer
      attr_reader :timeouts

      def initialize(clock, duration)
        super(aggregation_temporality: :cumulative)
        @clock = clock
        @duration = duration
        @timeouts = []
      end

      def produce(resource:, metric_filter: nil, timeout: nil)
        @timeouts << timeout
        @clock[0] += @duration
        Result.new(metrics: [OpenTelemetry::SDK::Metrics::State::MetricData.new('producer_metric')], status: SUCCESS, errors: [])
      end
    end

    let(:clock) { [0.0] }
    let(:exporter) { TimeoutRecordingExporter.new }

    def build_reader(producer)
      PeriodicMetricReader.new(exporter: exporter, metric_producers: [producer], export_timeout_millis: 30_000)
    end

    def with_fake_clock(&)
      OpenTelemetry::Common::Utilities.stub(:timeout_timestamp, -> { clock[0] }, &)
    end

    it 'hands the force_flush timeout to producers and the remainder to the exporter' do
      producer = ClockAdvancingMetricProducer.new(clock, 0.5)
      reader = build_reader(producer)

      with_fake_clock { reader.force_flush(timeout: 2) }

      _(producer.timeouts).must_equal([2])
      _(exporter.timeouts.length).must_equal(1)
      _(exporter.timeouts[0]).must_be_within_delta(1.5, 1e-9)
    ensure
      reader&.shutdown
    end

    it 'shares the export timeout when force_flush is not given one' do
      producer = ClockAdvancingMetricProducer.new(clock, 0.5)
      reader = build_reader(producer)

      with_fake_clock { reader.force_flush }

      _(producer.timeouts).must_equal([30.0])
      _(exporter.timeouts.length).must_equal(1)
      _(exporter.timeouts[0]).must_be_within_delta(29.5, 1e-9)
    ensure
      reader&.shutdown
    end

    it 'skips the export when producers use up the timeout' do
      producer = ClockAdvancingMetricProducer.new(clock, 3)
      reader = build_reader(producer)
      handled = []

      with_fake_clock do
        OpenTelemetry.stub(:handle_error, ->(exception: nil, message: nil) { handled << [exception, message] }) do
          _(reader.force_flush(timeout: 2)).must_equal export::TIMEOUT
        end
      end

      _(exporter.timeouts).must_be_empty
      _(handled.map(&:last)).must_equal(['PeriodicMetricReader timed out while collecting metrics; skipped exporting them.'])
    ensure
      reader&.shutdown
    end
  end

  describe 'max_export_batch_size' do
    export = OpenTelemetry::SDK::Metrics::Export

    let(:exporter) { TestExporter.new }
    let(:reader) { PeriodicMetricReader.new(exporter: exporter, max_export_batch_size: 2) }

    after { reader.shutdown }

    def metric_data(name, data_points)
      OpenTelemetry::SDK::Metrics::State::MetricData.new(
        name, nil, nil, :counter, nil, nil, data_points, :cumulative, nil, nil, true
      )
    end

    def export_collection(reader, metrics)
      collection = OpenTelemetry::SDK::Metrics::Export::CollectionResult.new(
        metrics,
        OpenTelemetry::SDK::Metrics::Export::SUCCESS
      )
      reader.stub(:collect_with_result, collection) { reader.force_flush }
    end

    def batch_summaries(exporter)
      exporter.export_batches.map do |batch|
        batch.map { |metric| [metric.name, metric.data_points] }
      end
    end

    it 'splits metrics into ordered batches of at most the configured number of data points' do
      first = metric_data('first', [1, 2, 3])
      second = metric_data('second', [4, 5])

      export_collection(reader, [first, second])

      expected = [
        [['first', [1, 2]]],
        [['first', [3]], ['second', [4]]],
        [['second', [5]]]
      ]
      _(batch_summaries(exporter)).must_equal(expected)
      _(first.data_points).must_equal([1, 2, 3])
      _(second.data_points).must_equal([4, 5])
    end

    it 'does not export an empty collection' do
      export_collection(reader, [])

      _(exporter.export_batches).must_be_empty
    end

    it 'keeps metrics without data points in the current batch' do
      first = metric_data('first', [1, 2])
      empty = metric_data('empty', [])
      second = metric_data('second', [3])

      export_collection(reader, [first, empty, second])

      expected = [
        [['first', [1, 2]], ['empty', []]],
        [['second', [3]]]
      ]
      _(batch_summaries(exporter)).must_equal(expected)
    end

    it 'skips remaining batches when the export timeout expires between batches' do
      metrics = [metric_data('first', [1, 2]), metric_data('second', [3, 4])]
      # force_flush start, export start, after collection, batch 1, batch 2
      clock = [0, 0, 1, 2, 3]
      handled = []

      reader.stub(:collect_with_result, export::CollectionResult.new(metrics, export::SUCCESS)) do
        OpenTelemetry::Common::Utilities.stub(:timeout_timestamp, -> { clock.shift }) do
          OpenTelemetry.stub(:handle_error, ->(exception: nil, message: nil) { handled << [exception, message] }) do
            _(reader.force_flush(timeout: 2)).must_equal export::TIMEOUT
          end
        end
      end

      _(exporter.export_batches.length).must_equal(1)
      _(handled.map(&:last)).must_equal(['PeriodicMetricReader timed out while exporting metrics; skipped remaining batches.'])
    end

    it 'rejects non-positive or non-integer batch sizes' do
      _ { PeriodicMetricReader.new(exporter: exporter, max_export_batch_size: 0) }.must_raise ArgumentError
      _ { PeriodicMetricReader.new(exporter: exporter, max_export_batch_size: -1) }.must_raise ArgumentError
      _ { PeriodicMetricReader.new(exporter: exporter, max_export_batch_size: 1.5) }.must_raise ArgumentError
    end

    describe 'when max_export_batch_size is unspecified' do
      let(:reader) { PeriodicMetricReader.new(exporter: exporter) }

      it 'exports all metrics in a single batch' do
        metrics = [metric_data('first', [1, 2, 3]), metric_data('second', [4, 5])]

        export_collection(reader, metrics)

        _(exporter.export_batches).must_equal([metrics])
      end
    end

    describe 'when max_export_batch_size is at least the number of data points' do
      let(:reader) { PeriodicMetricReader.new(exporter: exporter, max_export_batch_size: 5) }

      it 'exports all metrics in a single batch' do
        metrics = [metric_data('first', [1, 2, 3]), metric_data('second', [4, 5])]

        export_collection(reader, metrics)

        _(exporter.export_batches).must_equal([metrics])
      end
    end
  end
end
