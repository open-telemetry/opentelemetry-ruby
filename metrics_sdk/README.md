# opentelemetry-metrics-sdk

The `opentelemetry-metrics-sdk` is an alpha implementation of the [OpenTelemetry Metrics SDK][metrics-sdk] for Ruby. It should be used in conjunction with the `opentelemetry-sdk` to collect, analyze and export metrics.

## What is OpenTelemetry?

[OpenTelemetry][opentelemetry-home] is an open source observability framework, providing a general-purpose API, SDK, and related tools required for the instrumentation of cloud-native software, frameworks, and libraries.

OpenTelemetry provides a single set of APIs, libraries, agents, and collector services to capture distributed traces, metrics, and logs from your application. You can analyze them using Prometheus, Jaeger, and other observability tools.

## How does this gem fit in?

Metrics is one of the core signals in OpenTelemetry. This package allows you to emit OpenTelemetry metrics using Ruby. It leverages an alpha implementation of the OpenTelemetry Metrics API. At the current stage, things may break and APIs may change. Use this tool with caution.

This gem does not yet have a full implementation of the Metrics SDK specification. Work is in progress.

At this time, you should be able to:

* Create all synchronous instruments:
  * `Counter`
  * `UpDownCounter`
  * `Histogram`
  * `Gauge`
* Create all asynchronous (observable) instruments:
  * `ObservableCounter`
  * `ObservableGauge`
  * `ObservableUpDownCounter`
* Use all aggregation types:
  * `ExplicitBucketHistogram` (default for histograms)
  * `ExponentialBucketHistogram`
  * `Sum` (default for counters and up-down counters)
  * `LastValue` (default for gauges)
  * `Drop`
* Configure aggregation temporality: delta, cumulative, or low-memory
* Customize metric collection with Views (match by name, type, unit, meter name and version; set the aggregation, retained attribute keys, and cardinality limit)
* Limit cardinality on a reader (for all instrument kinds or per kind) or on a view
* Configure metric readers from environment variables or in `OpenTelemetry::SDK.configure`
* Export metrics using pull-based exporters:
  * `ConsoleMetricPullExporter`
  * `InMemoryMetricPullExporter` (for testing)
* Export metrics on a schedule using `PeriodicMetricReader` with any compatible push exporter (e.g. OTLP via `opentelemetry-exporter-otlp-metrics`)
* Bridge pre-aggregated third-party metrics with `MetricProducer`, and trim them with a `MetricFilter`
* Collect metrics together with a `CollectionResult` status (`MetricReader#collect_with_result`)
* Attach exemplars to metric data points for trace correlation:
  * `AlwaysOnExemplarFilter`: every measurement is eligible
  * `AlwaysOffExemplarFilter`: no exemplars collected
  * `TraceBasedExemplarFilter`: only measurements inside a sampled trace (default)

We do not yet have support for:

* `schema_url` in view configuration

These lists are incomplete and are intended to give a broad description of what's available.

Until the Ruby implementation of OpenTelemetry Metrics becomes stable, the functionality to create and export metrics will remain in a gem separate from the stable features available from the `opentelemetry-sdk`.

## How do I get started?

Install the gems using:

```sh
gem install opentelemetry-metrics-sdk
gem install opentelemetry-sdk
```

Or, if you use [bundler][bundler-home], include `opentelemetry-metrics-sdk` and `opentelemetry-sdk` in your `Gemfile`.

Then, configure the SDK according to your desired handling of telemetry data, and use the OpenTelemetry interfaces to produce metrics. Following is a basic example.

```ruby
require 'opentelemetry/sdk'
require 'opentelemetry-metrics-sdk'

# Disable automatic exporter configuration so we can set one manually.
ENV['OTEL_METRICS_EXPORTER'] = 'none'

OpenTelemetry::SDK.configure

# Create an exporter and register it with the meter provider.
console_exporter = OpenTelemetry::SDK::Metrics::Export::ConsoleMetricPullExporter.new
OpenTelemetry.meter_provider.add_metric_reader(console_exporter)

# Create a meter and instrument.
meter = OpenTelemetry.meter_provider.meter('my_app')
histogram = meter.create_histogram('http.request.duration', unit: 'ms', description: 'HTTP request duration')

# Record a measurement.
histogram.record(200, attributes: { 'http.method' => 'GET', 'http.status_code' => '200' })

# Flush metrics to the exporter.
OpenTelemetry.meter_provider.metric_readers.each(&:pull)

OpenTelemetry.meter_provider.shutdown
```

### Configuring metric readers

`OpenTelemetry::SDK.configure` sets up metric readers from the `OTEL_METRICS_EXPORTER` environment variable, a comma-separated list of:

| Value | Reader |
| --- | --- |
| `otlp` (default) | `PeriodicMetricReader` with the OTLP exporter. Requires the `opentelemetry-exporter-otlp-metrics` gem; without it, a warning is logged and no metrics are exported. |
| `console` | `PeriodicMetricReader` with `ConsoleMetricPullExporter`, exporting every 10 seconds unless `OTEL_METRIC_EXPORT_INTERVAL` is set |
| `in-memory` | `InMemoryMetricPullExporter` |
| `none` | No reader |

To choose readers in code instead, add them in the `configure` block. Readers added this way replace the ones from `OTEL_METRICS_EXPORTER`:

```ruby
reader = OpenTelemetry::SDK::Metrics::Export::PeriodicMetricReader.new(
  exporter: OpenTelemetry::Exporter::OTLP::Metrics::MetricsExporter.new
)

OpenTelemetry::SDK.configure do |c|
  c.add_metric_reader(reader)
end
```

Readers can also be added after configuration with `OpenTelemetry.meter_provider.add_metric_reader`, as the examples in this README do. A reader can only be registered with one meter provider.

### All synchronous instruments

```ruby
meter = OpenTelemetry.meter_provider.meter('my_app')

# Counter: monotonically increasing value
counter = meter.create_counter('requests.total', unit: '1', description: 'Total requests')
counter.add(1, attributes: { 'service' => 'web' })

# UpDownCounter: value that can increase or decrease
queue_depth = meter.create_up_down_counter('queue.depth', unit: '1', description: 'Items in queue')
queue_depth.add(5)
queue_depth.add(-3)

# Histogram: distribution of measurements
duration = meter.create_histogram('db.query.duration', unit: 'ms', description: 'Database query duration')
duration.record(42, attributes: { 'db.operation' => 'SELECT' })

# Gauge: current, non-additive value
temperature = meter.create_gauge('system.temperature', unit: 'cel', description: 'Current temperature')
temperature.record(23.5, attributes: { 'sensor' => 'cpu' })
```

### Asynchronous (observable) instruments

Asynchronous instruments report through callbacks. The SDK runs the callbacks each time a reader collects metrics, and each callback returns the instrument's current value.

```ruby
require 'opentelemetry/sdk'
require 'opentelemetry-metrics-sdk'

ENV['OTEL_METRICS_EXPORTER'] = 'none'
OpenTelemetry::SDK.configure

console_exporter = OpenTelemetry::SDK::Metrics::Export::ConsoleMetricPullExporter.new
OpenTelemetry.meter_provider.add_metric_reader(console_exporter)

meter = OpenTelemetry.meter_provider.meter('my_app')
jobs = []

# ObservableCounter: monotonically increasing value, such as total CPU time
meter.create_observable_counter(
  'process.cpu.time',
  callback: proc { Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) },
  unit: 's'
)

# ObservableGauge: current, non-additive value
meter.create_observable_gauge('ruby.gc.heap.live_slots', callback: proc { GC.stat(:heap_live_slots) }, unit: '1')

# ObservableUpDownCounter: value that can increase or decrease
meter.create_observable_up_down_counter('jobs.queue.depth', callback: proc { jobs.size }, unit: '1')

# Each pull runs the callbacks and exports their current values.
OpenTelemetry.meter_provider.metric_readers.each(&:pull)
OpenTelemetry.meter_provider.shutdown
```

Callbacks can also be added after the instrument is created with `meter.register_callback([instrument], callback)` and removed with `meter.unregister([instrument], callback)`. `instrument.add_attributes(hash)` sets attributes reported with every observation.

### Views

Views let you customize how metrics are collected and exported: change the aggregation, restrict attribute keys, set a cardinality limit, or drop instruments entirely.

A view applies to matching instruments that already exist as well as to instruments created later, so it can be added at any point in the process lifetime. Measurements that a matching instrument recorded before the view was added keep the aggregation they were recorded with and are not reported under the new view, so registering views during startup remains the recommendation.

> **Note:** always pass `aggregation:` to `add_view`. An instrument matched by a view without an `aggregation` currently exports no data for that view.

#### Change the aggregation

```ruby
require 'opentelemetry/sdk'
require 'opentelemetry-metrics-sdk'

ENV['OTEL_METRICS_EXPORTER'] = 'none'
OpenTelemetry::SDK.configure

console_exporter = OpenTelemetry::SDK::Metrics::Export::ConsoleMetricPullExporter.new
OpenTelemetry.meter_provider.add_metric_reader(console_exporter)

# Use exponential histogram aggregation for any histogram whose name contains "exponential".
# The view name supports * (match any characters) and ? (match one character) wildcards.
OpenTelemetry.meter_provider.add_view(
  '*exponential*',
  aggregation: OpenTelemetry::SDK::Metrics::Aggregation::ExponentialBucketHistogram.new(
    aggregation_temporality: :cumulative,
    max_scale: 20
  ),
  type: :histogram,
  unit: 'ms'
)

meter = OpenTelemetry.meter_provider.meter('my_app')
hist = meter.create_histogram('http.exponential.latency', unit: 'ms', description: 'Latency distribution')
(1..10).each { |i| hist.record(i ** 2, attributes: { 'env' => 'prod' }) }

OpenTelemetry.meter_provider.metric_readers.each(&:pull)
OpenTelemetry.meter_provider.shutdown
```

`ExponentialBucketHistogram` defaults to delta temporality, unlike the other aggregations, so pass `aggregation_temporality: :cumulative` as above if your backend expects cumulative data.

#### Drop an instrument

```ruby
# Drop all metrics from a specific meter, which is useful for suppressing noisy or low-value instrumentation.
OpenTelemetry.meter_provider.add_view(
  '*',
  aggregation: OpenTelemetry::SDK::Metrics::Aggregation::Drop.new,
  meter_name: 'noisy_library'
)
```

Measurements are discarded, but after measurements have been recorded, a dropped stream still exports zero-valued, attribute-free data points. The current implementation keeps one point per distinct retained measurement attribute set, so a collection may contain multiple empty points.

#### Restrict which attribute keys are retained

`attribute_keys` controls which measurement attributes are kept in the metric stream. Pass an Array as an allow-list: only the listed keys are kept, and every other attribute is dropped.

```ruby
# Only keep the 'http.method' and 'http.status_code' attributes; all others are dropped.
OpenTelemetry.meter_provider.add_view(
  'http.request.duration',
  aggregation: OpenTelemetry::SDK::Metrics::Aggregation::ExplicitBucketHistogram.new,
  attribute_keys: ['http.method', 'http.status_code']
)
```

Or pass a Hash with `excluded:` to keep everything except a few keys:

```ruby
# Keep every attribute except 'http.url', which may carry high-cardinality or sensitive values.
OpenTelemetry.meter_provider.add_view(
  'http.request.duration',
  aggregation: OpenTelemetry::SDK::Metrics::Aggregation::ExplicitBucketHistogram.new,
  attribute_keys: { excluded: ['http.url'] }
)
```

`included:` works like the Array form, and both may be given together (`{ included: [...], excluded: [...] }`). If a key appears in both, `add_view` logs a warning and treats the key as excluded. The `:included` / `:excluded` keys must be Symbols and cannot be mixed with attribute keys in the same Hash; if they are, `add_view` logs a warning and ignores `attribute_keys`, keeping all attributes. Omitting `attribute_keys` keeps all attributes; passing an empty Array (`attribute_keys: []`) drops all of them.

Attributes dropped from a metric stream this way may still be exported on exemplars as filtered attributes. If that is not acceptable, for example when removing an attribute that carries sensitive data, disable exemplars (see [Disabling exemplars](#disabling-exemplars) below).

#### Full view options reference

```ruby
OpenTelemetry.meter_provider.add_view(
  'instrument_name_pattern',   # supports * and ? wildcards; matches against instrument name
  aggregation:   OpenTelemetry::SDK::Metrics::Aggregation::ExplicitBucketHistogram.new,
  type:          :histogram,   # instrument kind: :counter, :up_down_counter, :histogram,
                               #   :gauge, :observable_counter, :observable_gauge,
                               #   :observable_up_down_counter
  unit:          'ms',         # matches instruments with this unit
  meter_name:    'my_meter',   # matches instruments from this meter
  meter_version: '1.0',        # matches instruments from this meter version
  attribute_keys: ['env', 'region'],  # allow-list of attribute keys to retain; may also be
                                      #   { included: [...], excluded: [...] }
  aggregation_cardinality_limit: 1000 # max data points kept for this view's stream
)
```

All options except the name are optional. A view applies to an instrument only when every option you give matches.

### Cardinality limits

Sum, LastValue and histogram streams export at most 2000 data points per collection by default. When a new attribute set cannot get its own data point within the limit, its measurement goes into a single overflow data point with the attribute `otel.metric.overflow = true`, which counts toward the limit. Sum and histogram aggregations combine overflow measurements; LastValue retains only the latest overflow value. Drop does not enforce this limit. The limit can be changed in two places:

```ruby
# On a reader: an Integer applies to every instrument kind...
reader = OpenTelemetry::SDK::Metrics::Export::PeriodicMetricReader.new(
  exporter: otlp_exporter,
  aggregation_cardinality_limit: 5_000
)

# ...or a Hash sets the limit per instrument kind. Kinds that are not listed use
# the :default entry, or 2000 when there is none.
reader = OpenTelemetry::SDK::Metrics::Export::PeriodicMetricReader.new(
  exporter: otlp_exporter,
  aggregation_cardinality_limit: { counter: 5_000, histogram: 500, default: 1_000 }
)

# On a view: takes precedence over the reader's limit for the streams it matches.
OpenTelemetry.meter_provider.add_view(
  'http.request.duration',
  aggregation: OpenTelemetry::SDK::Metrics::Aggregation::ExplicitBucketHistogram.new,
  aggregation_cardinality_limit: 100
)
```

Instrument kinds are `:counter`, `:up_down_counter`, `:histogram`, `:gauge`, `:observable_counter`, `:observable_gauge` and `:observable_up_down_counter`. `ConsoleMetricPullExporter` and `InMemoryMetricPullExporter` accept the same `aggregation_cardinality_limit:` option.

### Aggregation temporality

Aggregation temporality controls whether exported values represent measurements since the last export (delta) or since the process started (cumulative). Set a preference with the `OTEL_EXPORTER_OTLP_METRICS_TEMPORALITY_PREFERENCE` environment variable, or set it per aggregation in a view:

```ruby
# Via environment variable:
# OTEL_EXPORTER_OTLP_METRICS_TEMPORALITY_PREFERENCE=cumulative  (or delta, or lowmemory)

# Per aggregation:
sum_agg = OpenTelemetry::SDK::Metrics::Aggregation::Sum.new(aggregation_temporality: :delta)
hist_agg = OpenTelemetry::SDK::Metrics::Aggregation::ExplicitBucketHistogram.new(
  aggregation_temporality: :cumulative,
  boundaries: [0, 10, 50, 100, 500, 1000]
)

OpenTelemetry.meter_provider.add_view('my_counter', aggregation: sum_agg, type: :counter)
OpenTelemetry.meter_provider.add_view('my_histogram', aggregation: hist_agg, type: :histogram)
```

Despite its name, the environment variable is read by the SDK aggregations, so it applies to every exporter, not only OTLP. It only affects aggregations created without an explicit `aggregation_temporality:`. The default aggregation for each instrument kind follows this table:

| Temporality preference | Counter | Observable Counter | Histogram | UpDownCounter | Observable UpDownCounter |
| --- | --- | --- | --- | --- | --- |
| `cumulative` (default) | Cumulative | Cumulative | Cumulative | Cumulative | Cumulative |
| `delta` | Delta | Delta | Delta | Cumulative | Cumulative |
| `lowmemory` | Delta | Cumulative | Delta | Cumulative | Cumulative |

### Periodic exporting with PeriodicMetricReader

Use `PeriodicMetricReader` to wrap any push exporter (such as the OTLP exporter) and automatically export on a schedule:

```ruby
require 'opentelemetry/sdk'
require 'opentelemetry-metrics-sdk'
require 'opentelemetry-exporter-otlp-metrics'

ENV['OTEL_METRICS_EXPORTER'] = 'none'
OpenTelemetry::SDK.configure

otlp_exporter = OpenTelemetry::Exporter::OTLP::Metrics::MetricsExporter.new
periodic_reader = OpenTelemetry::SDK::Metrics::Export::PeriodicMetricReader.new(
  export_interval_millis: 5_000,   # default: OTEL_METRIC_EXPORT_INTERVAL (60_000 ms)
  export_timeout_millis:  1_000,   # default: OTEL_METRIC_EXPORT_TIMEOUT  (30_000 ms)
  exporter: otlp_exporter
)
OpenTelemetry.meter_provider.add_metric_reader(periodic_reader)

meter  = OpenTelemetry.meter_provider.meter('my_app')
counter = meter.create_counter('requests.total', unit: '1')
counter.add(1, attributes: { 'service' => 'web' })

# Export now instead of waiting for the next interval.
OpenTelemetry.meter_provider.force_flush

# Shutdown exports any remaining metrics and stops the reader's background thread.
OpenTelemetry.meter_provider.shutdown
```

<<<<<<< HEAD
After `shutdown`, a reader stops collecting and exporting. Calling `shutdown` again logs a warning and returns `FAILURE`. The same applies to `ConsoleMetricPullExporter` and `InMemoryMetricPullExporter`, which are readers too.

The reader exports from a background thread. When the process forks (for example in Puma or Unicorn workers), the SDK restarts that thread in the child and skips metrics already recorded in the parent, so each worker reports only its own measurements. This applies to readers on the global meter provider set up by `OpenTelemetry::SDK.configure`.
=======
The reader exports from a background thread. When the process forks (for example in Puma or Unicorn workers), the SDK restarts that thread in the child and performs an initial collection. This clears pending delta data, but cumulative aggregations retain measurements recorded in the parent, so workers are not guaranteed to report only their own measurements. This applies to readers on the global meter provider set up by `OpenTelemetry::SDK.configure`.
>>>>>>> 6dfa08f7d11ab4671962cb4f38a64a0017ea0691

### Bridging pre-aggregated metrics with MetricProducer

Subclass `MetricProducer` when a third-party source already provides aggregated metric data. Implement `produce` and return a `MetricProducer::Result` containing `MetricData` instances. The producer receives the SDK resource, an optional filter, and an optional timeout from the reader. The timeout is the time left in the current collection: a `PeriodicMetricReader` splits its export timeout (or the timeout passed to `force_flush`) across its producers and then the exporter, and skips producers once it runs out.

```ruby
class ThirdPartyProducer < OpenTelemetry::SDK::Metrics::Export::MetricProducer
  def produce(resource: nil, metric_filter: nil, timeout: nil)
    metrics = read_aggregated_metrics # any source that returns an Array of OpenTelemetry::SDK::Metrics::State::MetricData
    metrics = metric_filter.filter(metrics) if metric_filter
    Result.new(metrics: metrics, status: OpenTelemetry::SDK::Metrics::Export::SUCCESS, errors: [])
  rescue StandardError => e
    Result.new(metrics: [], status: OpenTelemetry::SDK::Metrics::Export::FAILURE, errors: [e])
  end
end

producer = ThirdPartyProducer.new(aggregation_temporality: :delta)
reader = OpenTelemetry::SDK::Metrics::Export::PeriodicMetricReader.new(
  exporter: otlp_exporter,
  metric_producers: [producer]
)
OpenTelemetry.meter_provider.add_metric_reader(reader)
```

The producer's aggregation temporality is optional, supports `:delta` and `:cumulative`, and defaults to `:cumulative`. A producer can include successfully produced metrics in a failure result so the reader can still export partial data. When a producer reports a non-success status, the reader keeps those metrics and reports the failure through `OpenTelemetry.handle_error`. The reader also replaces the resource on produced metrics with its own, so every metric in a collection reports the same resource.

#### Filtering producer output with MetricFilter

Subclass `MetricFilter` and return values from `MetricFilter::MetricFilterResult`. Return `ACCEPT` or `DROP` from `test_metric` to handle an entire stream. Return `ACCEPT_PARTIAL` and implement `test_attributes` to decide which data points to retain; return values for it come from `MetricFilter::AttributesFilterResult`. Both methods receive the stream's data model point kind as `kind` (`:sum`, `:gauge`, `:histogram`, or `:exponential_histogram`) rather than its instrument kind, so a counter aggregated by a `LastValue` view is passed as `:gauge`. Configure the filter on the reader, which hands it to every configured producer on each collection:

```ruby
class MyMetricFilter < OpenTelemetry::SDK::Metrics::Export::MetricFilter
  Result = OpenTelemetry::SDK::Metrics::Export::MetricFilter::MetricFilterResult
  AttributesResult = OpenTelemetry::SDK::Metrics::Export::MetricFilter::AttributesFilterResult

  def test_metric(instrumentation_scope:, name:, kind:, unit:)
    return Result::DROP if name.start_with?('legacy.debug.')

    kind == :sum ? Result::ACCEPT_PARTIAL : Result::ACCEPT
  end

  def test_attributes(instrumentation_scope:, name:, kind:, unit:, attributes:)
    attributes['cache'] == 'orders' ? AttributesResult::DROP : AttributesResult::ACCEPT
  end
end

reader = OpenTelemetry::SDK::Metrics::Export::PeriodicMetricReader.new(
  exporter: otlp_exporter,
  metric_producers: [producer],
  metric_filter: MyMetricFilter.new
)
```

The filter is only applied by producers that call `metric_filter.filter(metrics)`, as `ThirdPartyProducer` does above. The reader does not apply it to metrics collected by the SDK itself; use [views](#views) for those.

### Reading the collection status

`MetricReader#collect` returns the collected metrics. Use `collect_with_result` to obtain a `CollectionResult` with `metrics` and a `status` of `OpenTelemetry::SDK::Metrics::Export::SUCCESS`, `FAILURE` or `TIMEOUT`. Producer failures are reported separately through `OpenTelemetry.handle_error` and do not necessarily change the collection status; SUCCESS may include partial producer data:

```ruby
result = reader.collect_with_result(timeout: 5)

if result.success?
  result.metrics.each { |metric| puts metric.name }
elsif result.timeout?
  # Metrics gathered before the timeout are still returned.
  OpenTelemetry.logger.warn("collected #{result.metrics.size} metrics before timing out")
else # result.failure?: the error was reported to OpenTelemetry.handle_error and metrics is empty
  OpenTelemetry.logger.warn('collection failed')
end
```

After the reader is shut down, `collect` logs a warning and returns an empty Array, so `collect_with_result` reports `SUCCESS` with empty `metrics`.

### Exemplars

Exemplars attach individual raw measurements, along with the trace context active at the time of the measurement, to an exported metric data point. This lets you jump from a metric spike directly to the trace that caused it.

Exemplars are enabled by default with `TraceBasedExemplarFilter`, which only considers measurements recorded inside a sampled span.

#### Choosing an exemplar filter

Set the filter with an environment variable before `OpenTelemetry::SDK.configure` runs:

```bash
# Only measurements recorded inside a sampled span (default)
export OTEL_METRICS_EXEMPLAR_FILTER=trace_based

# Every measurement, regardless of trace context
export OTEL_METRICS_EXEMPLAR_FILTER=always_on

# No exemplars
export OTEL_METRICS_EXEMPLAR_FILTER=always_off
```

Or set it on the meter provider in code. The filter applies to instruments created afterwards.

```ruby
# Every measurement is eligible
OpenTelemetry.meter_provider.enable_exemplar_filter(
  exemplar_filter: OpenTelemetry::SDK::Metrics::Exemplar::AlwaysOnExemplarFilter
)

# Back to the default, trace-based filter
OpenTelemetry.meter_provider.enable_exemplar_filter
```

A custom filter implements `should_sample?` as a class method:

```ruby
class LargeValueExemplarFilter < OpenTelemetry::SDK::Metrics::Exemplar::ExemplarFilter
  def self.should_sample?(value, timestamp, attributes, context)
    value > 1_000
  end
end

OpenTelemetry.meter_provider.enable_exemplar_filter(exemplar_filter: LargeValueExemplarFilter)
```

#### Per-instrument filters and reservoirs

A filter and a reservoir can also be set for a single instrument. The reservoir decides which eligible measurements are kept. By default, explicit bucket histograms use `AlignedHistogramBucketExemplarReservoir`, which keeps one exemplar per bucket, and the other aggregations use `SimpleFixedSizeExemplarReservoir`.

```ruby
latency = meter.create_histogram(
  'http.request.duration',
  unit: 'ms',
  exemplar_filter: OpenTelemetry::SDK::Metrics::Exemplar::AlwaysOnExemplarFilter,
  exemplar_reservoir: OpenTelemetry::SDK::Metrics::Exemplar::SimpleFixedSizeExemplarReservoir.new(max_size: 4)
)
```

#### Disabling exemplars

```ruby
OpenTelemetry.meter_provider.disable_exemplar_filter
```

This applies to instruments created afterwards that do not specify their own `exemplar_filter:`. Set `OTEL_METRICS_EXEMPLAR_FILTER=always_off` before configuration to make disabled exemplars the provider's initial default; explicit per-instrument filters and later calls to `enable_exemplar_filter` can override it.

### Using InMemoryMetricPullExporter for testing

```ruby
require 'opentelemetry/sdk'
require 'opentelemetry-metrics-sdk'

ENV['OTEL_METRICS_EXPORTER'] = 'none'
OpenTelemetry::SDK.configure

exporter = OpenTelemetry::SDK::Metrics::Export::InMemoryMetricPullExporter.new
OpenTelemetry.meter_provider.add_metric_reader(exporter)

meter   = OpenTelemetry.meter_provider.meter('test_meter')
counter = meter.create_counter('test.counter', unit: '1')
counter.add(5, attributes: { 'env' => 'test' })

exporter.pull
snapshots = exporter.metric_snapshots  # Array of MetricData structs
snapshots.first.data_points.first.value # => 5

exporter.reset  # clear accumulated snapshots between test cases
```

Once the exporter is shut down, `pull` no longer adds snapshots.

For runnable examples covering views, attribute keys, cardinality limits, producers and filters, exemplars and asynchronous instruments, see the [examples on github][examples-github] (`examples/metrics_sdk`).

## How can I get involved?

The `opentelemetry-metrics-sdk` gem source is [on github][repo-github], along with related gems including `opentelemetry-sdk`.

The OpenTelemetry Ruby gems are maintained by the OpenTelemetry Ruby special interest group (SIG). You can get involved by joining us in [GitHub Discussions][discussions-url] or attending our weekly meeting. See the [meeting calendar][community-meetings] for dates and times. For more information on this and other language SIGs, see the OpenTelemetry [community page][ruby-sig].

There's still work to be done, to get to a spec-compliant metrics implementation and we'd love to have more folks contributing to the project. Check the [repo][repo-github] for issues and PRs labeled with `metrics` to see what's available.

## Feedback

During this experimental stage, we're looking for lots of community feedback about this gem. Please add your comments to Issue [#1662][1662].

## License

The `opentelemetry-metrics-sdk` gem is distributed under the Apache 2.0 license. See [LICENSE][license-github] for more information.

[metrics-sdk]: https://opentelemetry.io/docs/specs/otel/metrics/sdk/
[opentelemetry-home]: https://opentelemetry.io
[bundler-home]: https://bundler.io
[repo-github]: https://github.com/open-telemetry/opentelemetry-ruby
[license-github]: https://github.com/open-telemetry/opentelemetry-ruby/blob/main/LICENSE
[examples-github]: https://github.com/open-telemetry/opentelemetry-ruby/tree/main/examples/
[ruby-sig]: https://github.com/open-telemetry/community#ruby-sig
[community-meetings]: https://github.com/open-telemetry/community#community-meetings
[discussions-url]: https://github.com/open-telemetry/opentelemetry-ruby/discussions
[1662]: https://github.com/open-telemetry/opentelemetry-ruby/issues/1662
