# opentelemetry-metrics-api

The `opentelemetry-metrics-api` gem is an alpha implementation of the [OpenTelemetry Metrics API][metrics-api] for Ruby applications. Using `opentelemetry-metrics-api`, a library or application can code against the OpenTelemetry interfaces to produce metric data.

## What is OpenTelemetry?

[OpenTelemetry][opentelemetry-home] is an open source observability framework, providing a general-purpose API, SDK, and related tools required for the instrumentation of cloud-native software, frameworks, and libraries.

OpenTelemetry provides a single set of APIs, libraries, agents, and collector services to capture distributed traces and metrics from your application. You can analyze them using Prometheus, Jaeger, and other observability tools.

## How does this gem fit in?

The `opentelemetry-metrics-api` gem defines the core OpenTelemetry interfaces in the form of abstract classes and no-op implementations. That is, it defines interfaces and data types sufficient for a library or application to code against to produce telemetry data, but does not actually collect, analyze, or export the data.

To collect and analyze telemetry data, _applications_ should also
install a concrete implementation of the API, such as the
`opentelemetry-metrics-sdk` gem. However, _libraries_ that produce
telemetry data should depend only on `opentelemetry-metrics-api`,
deferring the choice of concrete implementation to the application developer.

This code is still under development and is not a complete implementation of the Metrics API. Until the code becomes stable, Metrics API functionality will live outside the `opentelemetry-api` library.

## How do I get started?

Install the gems using:

```sh
gem install opentelemetry-sdk
gem install opentelemetry-metrics-sdk
```

Or, if you use [bundler][bundler-home], include `opentelemetry-sdk` and `opentelemetry-metrics-sdk` in your `Gemfile`. The SDK depends on `opentelemetry-metrics-api`.

Requiring `opentelemetry-metrics-sdk` defines the global `OpenTelemetry.meter_provider` accessor. Requiring `opentelemetry-metrics-api` on its own does not. See [Upgrading to 0.9.0](#upgrading-to-090).

Then, use the OpenTelemetry interfaces to produce metrics and other telemetry data. Following is a basic example.

```ruby
require 'opentelemetry/sdk'
require 'opentelemetry-metrics-sdk'

OpenTelemetry::SDK.configure                         # Metric initialization
provider = OpenTelemetry.meter_provider              # Obtain the current default meter provider
meter = provider.meter('my_app', version: '1.0')     # Create a meter
histogram = meter.create_histogram('histogram',      # Create an instrument
                                    unit: 's',
                                    description: 'duration in seconds')
histogram.record(123, attributes: {'foo' => 'bar'})  # Record a metric
```

### Instruments

A meter creates two groups of instruments. Names are case-insensitive and must start with a letter; `unit` and `description` are optional.

Synchronous instruments record a measurement when your code calls them:

```ruby
meter = OpenTelemetry.meter_provider.meter('my_app', version: '1.0')

# Counter: monotonically increasing value
requests = meter.create_counter('requests.total', unit: '1', description: 'Total requests')
requests.add(1, attributes: { 'route' => '/users' })

# UpDownCounter: value that can increase or decrease
queue_depth = meter.create_up_down_counter('queue.depth', unit: '1')
queue_depth.add(5)
queue_depth.add(-2)

# Histogram: distribution of measurements
duration = meter.create_histogram('http.request.duration', unit: 'ms')
duration.record(42, attributes: { 'http.method' => 'GET' })

# Gauge: current, non-additive value
temperature = meter.create_gauge('system.temperature', unit: 'cel')
temperature.record(23.5, attributes: { 'sensor' => 'cpu' })
```

Asynchronous (observable) instruments report through a callback that the SDK invokes when metrics are collected. The callback returns the current value:

```ruby
meter.create_observable_counter('process.cpu.time', callback: proc { cpu_time_seconds }, unit: 's')
meter.create_observable_gauge('process.memory.usage', callback: proc { rss_bytes }, unit: 'By')
meter.create_observable_up_down_counter('jobs.pending', callback: proc { JobQueue.depth }, unit: '1')
```

Callbacks can also be registered after the instrument is created, and removed again:

```ruby
pending = meter.create_observable_up_down_counter('jobs.pending', unit: '1')
callback = proc { JobQueue.depth }

meter.register_callback([pending], callback)
meter.unregister([pending], callback)
```

### Instrument options

Every `create_*` method accepts these optional keyword arguments in addition to `unit:` and `description:`:

- `advisory:` a Hash of recommendations from the instrument author, such as `{ attributes: ['http.method'], explicit_bucket_boundaries: [0, 10, 100] }`. Implementations may ignore them, and the API does not validate them. The current SDK accepts but does not yet apply advisory parameters.
- `exemplar_filter:` and `exemplar_reservoir:` control which measurements may become exemplars and how they are sampled. They are honored only by an SDK that supports exemplars, such as `opentelemetry-metrics-sdk`; see its README for the available filters and reservoirs.

```ruby
duration = meter.create_histogram(
  'http.request.duration',
  unit: 'ms',
  advisory: { explicit_bucket_boundaries: [5, 25, 100, 500] },
  exemplar_filter: OpenTelemetry::SDK::Metrics::Exemplar::AlwaysOnExemplarFilter
)
```

### Using the API from a library

Libraries should depend on `opentelemetry-metrics-api` only. Without an SDK, every instrument is a no-op, so instrumented code needs no guards and has negligible overhead. Require `opentelemetry/metrics/global` to get the `OpenTelemetry.meter_provider` accessor without the SDK:

```ruby
require 'opentelemetry-metrics-api'
require 'opentelemetry/metrics/global'

module MyLibrary
  METER = OpenTelemetry.meter_provider.meter('my_library', version: MyLibrary::VERSION)
  CALLS = METER.create_counter('my_library.calls', unit: '1')

  def self.call
    CALLS.add(1)
  end
end
```

Instruments created before the application installs an SDK are proxies: once the application configures `opentelemetry-metrics-sdk`, they start recording through the SDK's meter provider, so it is safe to create them at load time.

Filtering attributes, changing aggregations, cardinality limits, metric producers and exporters are configured by the application through the SDK, not through the API. See the [`opentelemetry-metrics-sdk` README](https://github.com/open-telemetry/opentelemetry-ruby/tree/main/metrics_sdk) for views (`attribute_keys`), `MetricProducer` and `MetricFilter`.

For additional examples, see the [examples on github][examples-github].

## Upgrading to 0.9.0

The Metrics API is experimental. To keep it off the public `OpenTelemetry` module until it stabilizes, `opentelemetry-metrics-api` 0.9.0 no longer defines `OpenTelemetry.meter_provider` or `OpenTelemetry.meter_provider=`. `opentelemetry-metrics-sdk` 0.20.0 and later define both when required.

- **Applications using `opentelemetry-metrics-sdk`:** Upgrade the SDK to 0.20.0 or later. No code changes are needed.
- **Code that requires only `opentelemetry-metrics-api`:** Calling `OpenTelemetry.meter_provider` raises `NoMethodError`. Require `opentelemetry-metrics-sdk`, or `opentelemetry/metrics/global` to define the accessors without the SDK.
- **Applications on `opentelemetry-metrics-sdk` 0.19.0 or earlier:** These versions allow `opentelemetry-metrics-api` 0.9.0, so bundler can pair them. A compatibility shim in the API keeps them working and logs this warning:

  ```text
  opentelemetry-metrics-sdk 0.19.0 and earlier register the global meter provider through a compatibility shim in opentelemetry-metrics-api. Upgrade to opentelemetry-metrics-sdk 0.20.0 or later.
  ```

  The shim will be removed in a future release ([#2414][2414]). Upgrade the SDK to clear the warning.

## How can I get involved?

The `opentelemetry-metrics-api` gem source is [on github][repo-github], along with related gems including `opentelemetry-metrics-sdk`.

The OpenTelemetry Ruby gems are maintained by the OpenTelemetry-Ruby special interest group (SIG). You can get involved by joining us in [GitHub Discussions][discussions-url] or attending our weekly meeting. See the [meeting calendar][community-meetings] for dates and times. For more information on this and other language SIGs, see the OpenTelemetry [community page][ruby-sig].

There's still work to be done, to get to a spec-compliant metrics implementation and we'd love to have more folks contributing to the project. Check the [repo][repo-github] for issues and PRs labeled with `metrics` to see what's available.

## Feedback

During this experimental stage, we're looking for lots of community feedback about this gem. Please add your comments to Issue [#1662][1662].

## License

The `opentelemetry-api` gem is distributed under the Apache 2.0 license. See [LICENSE][license-github] for more information.

[metrics-api]: https://opentelemetry.io/docs/specs/otel/metrics/api/
[opentelemetry-home]: https://opentelemetry.io
[bundler-home]: https://bundler.io
[repo-github]: https://github.com/open-telemetry/opentelemetry-ruby
[license-github]: https://github.com/open-telemetry/opentelemetry-ruby/blob/main/LICENSE
[examples-github]: https://github.com/open-telemetry/opentelemetry-ruby/tree/main/examples
[ruby-sig]: https://github.com/open-telemetry/community#ruby-sig
[community-meetings]: https://github.com/open-telemetry/community#community-meetings
[discussions-url]: https://github.com/open-telemetry/opentelemetry-ruby/discussions
[1662]: https://github.com/open-telemetry/opentelemetry-ruby/issues/1662
[2414]: https://github.com/open-telemetry/opentelemetry-ruby/issues/2414
