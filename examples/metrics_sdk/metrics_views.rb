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

Aggregation = OpenTelemetry::SDK::Metrics::Aggregation

# The reader-level cardinality limit can be an Integer applied to every instrument kind, or a Hash keyed by
# instrument kind. Kinds missing from the Hash use :default, or the SDK default of 2000.
exporter = OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new(
  aggregation_cardinality_limit: { counter: 5, histogram: 3, default: 10 }
)
OpenTelemetry.meter_provider.add_metric_reader(exporter)

# A view needs an explicit aggregation: a matching view without one produces no data.

# --- Restricting attribute keys ---

# attribute_keys as an Array is an allow-list: only these keys stay on the metric stream.
OpenTelemetry.meter_provider.add_view(
  'http.request.count',
  aggregation: Aggregation::Sum.new,
  attribute_keys: ['http.method', 'http.status_code']
)

# attribute_keys as a Hash with :excluded keeps everything except the listed keys.
OpenTelemetry.meter_provider.add_view(
  'http.request.duration',
  aggregation: Aggregation::ExplicitBucketHistogram.new,
  attribute_keys: { excluded: ['http.url'] }
)

# A Hash with :included is an allow-list, like an Array.
OpenTelemetry.meter_provider.add_view(
  'db.query.count',
  aggregation: Aggregation::Sum.new,
  attribute_keys: { included: ['db.system', 'db.operation'] }
)

# An empty Array drops every attribute.
OpenTelemetry.meter_provider.add_view(
  'jobs.processed',
  aggregation: Aggregation::Sum.new,
  attribute_keys: []
)

# --- Cardinality limits ---

# A view's limit takes precedence over the reader's limit.
OpenTelemetry.meter_provider.add_view(
  'limited.by.view',
  aggregation: Aggregation::Sum.new,
  aggregation_cardinality_limit: 2
)

meter = OpenTelemetry.meter_provider.meter('my_app')

attributes = {
  'http.method' => 'GET',
  'http.status_code' => 200,
  'http.url' => 'https://example.com/users/42?token=secret'
}

meter.create_counter('http.request.count', unit: '1').add(1, attributes: attributes)
meter.create_histogram('http.request.duration', unit: 'ms').record(42, attributes: attributes)
meter.create_counter('db.query.count', unit: '1')
     .add(1, attributes: { 'db.system' => 'postgresql', 'db.operation' => 'SELECT', 'db.statement' => 'SELECT * FROM users' })
meter.create_counter('jobs.processed', unit: '1').add(3, attributes: { 'queue' => 'default' })

counter = meter.create_counter('requests', unit: '1')
histogram = meter.create_histogram('latency', unit: 'ms')
up_down_counter = meter.create_up_down_counter('queue.depth', unit: '1')
view_limited = meter.create_counter('limited.by.view', unit: '1')

20.times do |i|
  user = { 'user.id' => i }
  counter.add(1, attributes: user)
  histogram.record(i, attributes: user)
  up_down_counter.add(1, attributes: user)
  view_limited.add(1, attributes: user)
end

exporter.pull

metrics = exporter.metric_snapshots.to_h { |metric| [metric.name, metric] }

puts 'Attribute keys:'
%w[http.request.count http.request.duration db.query.count jobs.processed].each do |name|
  metrics[name].data_points.each do |data_point|
    puts "  #{name}: attributes=#{data_point.attributes.inspect}"
  end
end
# Expected output:
#   http.request.count: attributes={"http.method" => "GET", "http.status_code" => 200}
#   http.request.duration: attributes={"http.method" => "GET", "http.status_code" => 200}
#   db.query.count: attributes={"db.system" => "postgresql", "db.operation" => "SELECT"}
#   jobs.processed: attributes={}

# Measurements past the limit are folded into a single data point flagged with
# otel.metric.overflow=true, so no measurement is lost.
puts 'Cardinality limits:'
%w[requests latency queue.depth limited.by.view].each do |name|
  data_points = metrics[name].data_points
  overflow = data_points.count { |dp| dp.attributes['otel.metric.overflow'] }
  puts "  #{name}: #{data_points.size} data points (#{overflow} overflow)"
end
# Expected output:
#   requests: 5 data points (1 overflow)
#   latency: 3 data points (1 overflow)
#   queue.depth: 10 data points (1 overflow)
#   limited.by.view: 2 data points (1 overflow)

OpenTelemetry.meter_provider.shutdown
