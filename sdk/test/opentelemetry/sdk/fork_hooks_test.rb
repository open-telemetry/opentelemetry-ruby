# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
#
# SPDX-License-Identifier: Apache-2.0

return if Gem.win_platform? || %w[jruby truffleruby].include?(RUBY_ENGINE) # forking is not available on these platforms or runtimes

require 'test_helper'
require 'json'
require 'timeout'

describe OpenTelemetry::SDK::ForkHooks do
  # Runs the block in a child process, which keeps the hooks out of this one,
  # and returns what the block or its descendants report.
  def in_child
    reader, writer = IO.pipe
    pid = fork do
      reader.close
      yield ->(result) { writer.puts(JSON.generate(result)) }
    ensure
      exit!
    end
    writer.close
    result = Timeout.timeout(10) { reader.gets }
    Process.wait(pid)
    JSON.parse(result)
  ensure
    reader.close
  end

  def configure
    # Other tests may have cached the process ID of the process running them.
    OpenTelemetry::SDK::Resources::Resource.instance_variable_set(:@default, nil)
    OpenTelemetry::TestHelpers.with_env('OTEL_TRACES_EXPORTER' => 'none') { OpenTelemetry::SDK.configure }
  end

  def pids(tracer)
    { 'actual' => Process.pid, 'reported' => tracer.start_span('test').resource.attribute_enumerator.to_h['process.pid'] }
  end

  it 'updates the process ID in a forked process' do
    result = in_child do |report|
      configure
      tracer = OpenTelemetry.tracer_provider.tracer('test')
      Process.wait(fork { report.call(pids(tracer)) })
    end

    _(result['reported']).must_equal(result['actual'])
  end

  it 'updates the process ID in a process forked from a forked process' do
    result = in_child do |report|
      configure
      tracer = OpenTelemetry.tracer_provider.tracer('test')
      Process.wait(fork { Process.wait(fork { report.call(pids(tracer)) }) })
    end

    _(result['reported']).must_equal(result['actual'])
  end

  it 'updates the process ID when a forked process configures the SDK again' do
    result = in_child do |report|
      configure
      Process.wait(fork do
        OpenTelemetry::TestHelpers.with_env('OTEL_TRACES_EXPORTER' => 'none') { OpenTelemetry::SDK.configure }
        report.call(pids(OpenTelemetry.tracer_provider.tracer('test')))
      end)
    end

    _(result['reported']).must_equal(result['actual'])
  end

  it 'updates the process ID in a daemon' do
    result = in_child do |report|
      configure
      tracer = OpenTelemetry.tracer_provider.tracer('test')
      Process.daemon(true, true)
      report.call(pids(tracer))
    end

    _(result['reported']).must_equal(result['actual'])
  end

  it 'keeps the process ID in the parent' do
    result = in_child do |report|
      configure
      tracer = OpenTelemetry.tracer_provider.tracer('test')
      Process.wait(fork {})
      report.call(pids(tracer))
    end

    _(result['reported']).must_equal(result['actual'])
  end

  it 'reports errors instead of raising' do
    provider = Object.new
    def provider.after_fork(_parent_pid) = raise('failed')
    errors = []

    OpenTelemetry.stub(:tracer_provider, provider) do
      OpenTelemetry.stub(:handle_error, ->(exception:, **) { errors << exception.message }) do
        OpenTelemetry::SDK::ForkHooks.after_fork(1)
      end
    end

    _(errors).must_equal(['failed'])
  end
end
