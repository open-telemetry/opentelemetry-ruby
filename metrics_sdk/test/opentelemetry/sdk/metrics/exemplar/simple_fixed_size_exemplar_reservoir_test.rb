# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
#
# SPDX-License-Identifier: Apache-2.0

require 'test_helper'

describe OpenTelemetry::SDK::Metrics::Exemplar::SimpleFixedSizeExemplarReservoir do
  let(:reservoir) { OpenTelemetry::SDK::Metrics::Exemplar::SimpleFixedSizeExemplarReservoir.new(max_size: max_size) }
  let(:max_size) { 4 }
  let(:context) do
    ::OpenTelemetry::Trace.context_with_span(
      ::OpenTelemetry::Trace.non_recording_span(
        ::OpenTelemetry::Trace::SpanContext.new(
          trace_id: Array('77cb6ccc522d310611014dd6ecbb70036a').pack('H*'),
          span_id: Array('31e175128efc4018').pack('H*'),
          trace_flags: ::OpenTelemetry::Trace::TraceFlags::DEFAULT
        )
      )
    )
  end
  let(:timestamp) { 123_456_789 }
  let(:attributes) { { 'key' => 'value' } }

  describe '#initialize' do
    it 'uses DEFAULT_SIZE when max_size is not provided' do
      reservoir = OpenTelemetry::SDK::Metrics::Exemplar::SimpleFixedSizeExemplarReservoir.new
      100.times { |i| reservoir.offer(value: i, timestamp: timestamp, attributes: attributes, context: context) }
      exemplars = reservoir.collect
      _(exemplars.size).must_equal Etc.nprocessors
    end

    it 'respects the provided max_size' do
      reservoir = OpenTelemetry::SDK::Metrics::Exemplar::SimpleFixedSizeExemplarReservoir.new(max_size: 2)
      3.times { |i| reservoir.offer(value: i, timestamp: timestamp, attributes: attributes, context: context) }
      exemplars = reservoir.collect
      _(exemplars.size).must_equal 2
    end
  end

  describe '#offer' do
    it 'stores correct exemplar data and uses reservoir sampling when exceeding max_size' do
      (max_size * 3).times { |i| reservoir.offer(value: i, timestamp: timestamp + i, attributes: attributes, context: context) }
      exemplars = reservoir.collect

      _(exemplars.size).must_equal max_size

      exemplars.each do |exemplar|
        _(exemplar).must_be_kind_of OpenTelemetry::SDK::Metrics::Exemplar::Exemplar
        _(exemplar.value).must_be :<, max_size * 3
        _(exemplar.time_unix_nano).must_equal(timestamp + exemplar.value)
        _(exemplar.span_id.unpack1('H*')).must_equal '31e175128efc4018'
        _(exemplar.trace_id.unpack1('H*')).must_equal '77cb6ccc522d310611014dd6ecbb70036a'
      end
    end
  end

  describe '#collect' do
    it 'returns empty array when no exemplars offered' do
      exemplars = reservoir.collect
      _(exemplars).must_equal []
    end

    it 'filters collected attributes already present on a point' do
      reservoir.offer(value: 1, timestamp: timestamp, attributes: { 'shared' => 'value', 'unique' => 'keep' }, context: context)

      exemplars = reservoir.collect(attributes: { 'shared' => 'value' })

      _(exemplars.size).must_equal 1
      _(exemplars.first.filtered_attributes).must_equal({ 'unique' => 'keep' })
    end

    it 'resets measurement counter for delta temporality' do
      max_size.times { |i| reservoir.offer(value: i, timestamp: timestamp, attributes: attributes, context: context) }

      exemplars = reservoir.collect(aggregation_temporality: :delta)
      _(exemplars.size).must_equal max_size

      _(reservoir.collect(aggregation_temporality: :delta)).must_equal []

      reservoir.offer(value: 100, timestamp: timestamp, attributes: attributes, context: context)
      exemplars = reservoir.collect
      _(exemplars[0].value).must_equal 100
    end
  end

  describe 'concurrency' do
    let(:max_size) { 32 }

    it 'offers from multiple threads without losing measurements' do
      thread_count = 4
      offers_per_thread = 25
      total = thread_count * offers_per_thread

      threads = Array.new(thread_count) do |thread_index|
        Thread.new do
          offers_per_thread.times do |i|
            value = (thread_index * offers_per_thread) + i
            reservoir.offer(value: value, timestamp: timestamp + value, attributes: attributes, context: context)
          end
        end
      end
      threads.each(&:join)

      _(reservoir.instance_variable_get(:@num_measurements_seen)).must_equal total
      exemplars = reservoir.collect
      _(exemplars.size).must_equal max_size
      exemplars.each do |exemplar|
        _(exemplar).must_be_kind_of OpenTelemetry::SDK::Metrics::Exemplar::Exemplar
        _(exemplar.value).must_be :<, total
        _(exemplar.time_unix_nano).must_equal(timestamp + exemplar.value)
      end
    end

    it 'keeps all measurements when concurrent offers equal max_size' do
      threads = Array.new(max_size) do |value|
        Thread.new { reservoir.offer(value: value, timestamp: timestamp + value, attributes: attributes, context: context) }
      end
      threads.each(&:join)

      exemplars = reservoir.collect
      _(exemplars.size).must_equal max_size
      _(exemplars.map(&:value).sort).must_equal (0...max_size).to_a
    end

    it 'keeps exemplars consistent when offers and collections interleave' do
      thread_count = 4
      offers_per_thread = 25

      offer_threads = Array.new(thread_count) do |thread_index|
        Thread.new do
          offers_per_thread.times do |i|
            value = (thread_index * offers_per_thread) + i
            reservoir.offer(value: value, timestamp: timestamp + value, attributes: attributes, context: context)
          end
        end
      end
      collect_threads = Array.new(2) do
        Thread.new do
          50.times.flat_map { reservoir.collect(aggregation_temporality: :delta) }
        end
      end

      (offer_threads + collect_threads).each(&:join)
      collected = collect_threads.flat_map(&:value)
      collected.each do |exemplar|
        _(exemplar).must_be_kind_of OpenTelemetry::SDK::Metrics::Exemplar::Exemplar
        _(exemplar.value).must_be :>=, 0
        _(exemplar.value).must_be :<, thread_count * offers_per_thread
        _(exemplar.time_unix_nano).must_equal(timestamp + exemplar.value)
      end

      reservoir.collect(aggregation_temporality: :delta).each do |exemplar|
        _(exemplar.time_unix_nano).must_equal(timestamp + exemplar.value)
      end
    end
  end
end
