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

Export = OpenTelemetry::SDK::Metrics::Export
Aggregation = OpenTelemetry::SDK::Metrics::Aggregation

# A MetricProducer bridges a third-party source that already aggregates its own metrics.
class LegacyStatsProducer < Export::MetricProducer
  SCOPE = OpenTelemetry::SDK::InstrumentationScope.new('legacy_stats_bridge', '1.0')

  def produce(resource: nil, metric_filter: nil, timeout: nil)
    now = OpenTelemetry::Common::Utilities.time_in_nanoseconds
    metrics = [
      number_metric('legacy.cache.hits', 'sum', resource, now, [[{ 'cache' => 'users' }, 120], [{ 'cache' => 'orders' }, 30]]),
      number_metric('legacy.cache.size', 'gauge', resource, now, [[{ 'cache' => 'users' }, 512]]),
      number_metric('legacy.debug.counter', 'sum', resource, now, [[{}, 1]])
    ]

    # The reader hands over its filter. Apply it so unwanted streams and data points are never exported.
    metrics = metric_filter.filter(metrics) if metric_filter
    Result.new(metrics: metrics, status: Export::SUCCESS, errors: [])
  rescue StandardError => e
    Result.new(metrics: [], status: Export::FAILURE, errors: [e])
  end

  private

  def number_metric(name, kind, resource, now, points)
    OpenTelemetry::SDK::Metrics::State::MetricData.new(
      name, '', '1', kind == 'sum' ? :observable_counter : :observable_gauge, resource, SCOPE,
      points.map { |attributes, value| Aggregation::NumberDataPoint.new(attributes, now - 1_000_000_000, now, value, 0, []) },
      aggregation_temporality, now - 1_000_000_000, now,
      kind == 'sum' ? true : nil # only sums set is_monotonic, which is how gauges are recognized
    )
  end
end

# A MetricFilter decides per stream (test_metric) and, for ACCEPT_PARTIAL, per data point (test_attributes).
class LegacyStatsFilter < Export::MetricFilter
  Result = Export::MetricFilter::MetricFilterResult
  AttributesResult = Export::MetricFilter::AttributesFilterResult

  def test_metric(instrumentation_scope:, name:, kind:, unit:)
    return Result::DROP if name.start_with?('legacy.debug.')

    # kind is the data model point kind (:sum, :gauge, :histogram, :exponential_histogram).
    kind == :sum ? Result::ACCEPT_PARTIAL : Result::ACCEPT
  end

  def test_attributes(instrumentation_scope:, name:, kind:, unit:, attributes:)
    attributes['cache'] == 'orders' ? AttributesResult::DROP : AttributesResult::ACCEPT
  end
end

producer = LegacyStatsProducer.new(aggregation_temporality: :cumulative)

# The producer's output is merged with the SDK metrics on every collection.
exporter = Export::InMemoryMetricPullExporter.new(
  metric_producers: [producer],
  metric_filter: LegacyStatsFilter.new
)
OpenTelemetry.meter_provider.add_metric_reader(exporter)

meter = OpenTelemetry.meter_provider.meter('my_app')
meter.create_counter('requests.total', unit: '1').add(1)

# collect_with_result reports whether the collection succeeded, failed or timed out.
result = exporter.collect_with_result(timeout: 5)
puts "status=#{result.success? ? 'success' : 'not successful'}"

result.metrics.each do |metric|
  puts "#{metric.name} (#{metric.instrumentation_scope.name}): #{metric.data_points.map { |dp| [dp.attributes, dp.value] }.inspect}"
end
# Expected output (order may vary):
#   status=success
#   requests.total (my_app): [[{}, 1]]
#   legacy.cache.hits (legacy_stats_bridge): [[{"cache" => "users"}, 120]]
#   legacy.cache.size (legacy_stats_bridge): [[{"cache" => "users"}, 512]]
# legacy.debug.counter is dropped and the "orders" data point is filtered out.
# The filter is only handed to producers, so SDK metrics are not filtered.

OpenTelemetry.meter_provider.shutdown
