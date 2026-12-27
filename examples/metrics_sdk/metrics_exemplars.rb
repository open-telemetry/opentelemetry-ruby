# frozen_string_literal: true

require 'bundler/inline'

gemfile(true) do
  source 'https://rubygems.org'
  gem "opentelemetry-api"
  gem "opentelemetry-common"
  gem "opentelemetry-sdk"

  gem 'opentelemetry-metrics-api', path: '../../metrics_api'
  gem 'opentelemetry-metrics-sdk', path: '../../metrics_sdk'
end

require 'opentelemetry/sdk'
require 'opentelemetry-metrics-sdk'

# this example manually configures the exporter, turn off automatic configuration
ENV['OTEL_METRICS_EXPORTER'] = 'none'

OpenTelemetry::SDK.configure

# Exemplars link a metric data point to the trace that produced a measurement.
# TraceBasedExemplarFilter is the default: only measurements inside a sampled span are eligible.
# Use AlwaysOnExemplarFilter to make every measurement eligible, or disable_exemplar_filter to turn them off.
OpenTelemetry.meter_provider.enable_exemplar_filter(
  exemplar_filter: OpenTelemetry::SDK::Metrics::Exemplar::TraceBasedExemplarFilter
)

exporter = OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new
OpenTelemetry.meter_provider.add_metric_reader(exporter)

meter = OpenTelemetry.meter_provider.meter('my_app')
tracer = OpenTelemetry.tracer_provider.tracer('my_app')

counter = meter.create_counter('requests.total', unit: '1')
histogram = meter.create_histogram('request.duration', unit: 'ms')

# Outside of a span: no exemplar is recorded.
counter.add(1, attributes: { 'route' => '/untraced' })

# Inside a sampled span: the measurement can become an exemplar carrying the trace and span ids.
tracer.in_span('handle_request') do
  counter.add(1, attributes: { 'route' => '/users' })
  histogram.record(42, attributes: { 'route' => '/users' })
end

exporter.pull

exporter.metric_snapshots.each do |metric|
  metric.data_points.each do |data_point|
    exemplars = data_point.exemplars || []
    puts "#{metric.name} #{data_point.attributes.inspect}: #{exemplars.size} exemplar(s)"
    exemplars.each do |exemplar|
      puts "  value=#{exemplar.value} trace_id=#{exemplar.trace_id&.unpack1('H*')} span_id=#{exemplar.span_id&.unpack1('H*')}"
    end
  end
end

OpenTelemetry.meter_provider.shutdown
