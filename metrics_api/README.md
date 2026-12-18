# opentelemetry-metrics-api

The `opentelemetry-metrics-api` gem is an alpha implementation of the [OpenTelemetry Metrics API][metrics-api] for Ruby applications. Using `opentelemetry-metrics-api`, a library or application can code against the OpenTelemetry interfaces to produce metric data.

## What is OpenTelemetry?

[OpenTelemetry][opentelemetry-home] is an open source observability framework, providing a general-purpose API, SDK, and related tools required for the instrumentation of cloud-native software, frameworks, and libraries.

OpenTelemetry provides a single set of APIs, libraries, agents, and collector services to capture distributed traces, metrics, and logs from your application. You can analyze them using Prometheus, Jaeger, and other observability tools.

## How does this gem fit in?

The `opentelemetry-metrics-api` gem defines the core OpenTelemetry interfaces in the form of abstract classes and no-op implementations. That is, it defines interfaces and data types sufficient for a library or application to code against to produce telemetry data, but does not actually collect, analyze, or export the data.

To collect and analyze telemetry data, _applications_ should also install a concrete implementation of the API, such as the `opentelemetry-metrics-sdk` gem. However, _libraries_ that produce telemetry data should depend only on `opentelemetry-metrics-api`, deferring the choice of concrete implementation to the application developer.

This code is still under development and is not a complete implementation of the Metrics API. Until the code becomes stable, Metrics API functionality will live outside the `opentelemetry-api` library.

## How do I get started?

Applications install the SDK gems, which depend on `opentelemetry-metrics-api`:

```sh
gem install opentelemetry-sdk
gem install opentelemetry-metrics-sdk
```

Or, if you use [bundler][bundler-home], include `opentelemetry-sdk` and `opentelemetry-metrics-sdk` in your `Gemfile`. Libraries only need `opentelemetry-metrics-api`; see [Using the API from a library](#using-the-api-from-a-library).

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

By default, `OpenTelemetry::SDK.configure` exports metrics over OTLP, which requires the `opentelemetry-exporter-otlp-metrics` gem. See the [`opentelemetry-metrics-sdk` README][metrics-sdk-readme] to configure readers and exporters.

### Instruments

A meter creates two groups of instruments: synchronous and asynchronous. `unit` and `description` are optional.

Instrument names must start with a letter, contain only letters, digits, `_`, `.`, `-` and `/`, and be at most 255 characters long. The SDK raises `OpenTelemetry::Metrics::Meter::InstrumentNameError` for an invalid name. Names are case-insensitive: creating `Requests` after `requests` logs a warning and returns the existing instrument.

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

A `Counter` only accepts non-negative increments. The SDK logs a warning and ignores a negative value.

Attribute keys are Strings. Values must be non-nil Strings, Booleans or Numerics, or Arrays of one of those types.

Asynchronous (observable) instruments report through callbacks that the SDK runs each time metrics are collected. Each callback returns the instrument's current value as a Numeric:

```ruby
jobs = []

meter.create_observable_counter(
  'process.cpu.time',
  callback: proc { Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) },
  unit: 's'
)
meter.create_observable_gauge('ruby.gc.heap.live_slots', callback: proc { GC.stat(:heap_live_slots) }, unit: '1')
meter.create_observable_up_down_counter('jobs.pending', callback: proc { jobs.size }, unit: '1')
```

`callback:` also accepts an Array of callbacks. Callbacks can also be registered after the instrument is created, and removed again:

```ruby
pending = meter.create_observable_up_down_counter('jobs.pending', unit: '1')
callback = proc { jobs.size }

meter.register_callback([pending], callback)
meter.unregister([pending], callback)
```

With the SDK's Sum aggregation, eligible Numeric callback values are added together into one observation. LastValue keeps the last value, while histogram views record each value separately. Callback exceptions are reported through `OpenTelemetry.handle_error`; non-Numeric results are silently skipped. Each callback runs on its own thread, but callbacks have no timeout by default, so keep them fast and bounded.

### Instrument options

Every `create_*` method accepts these optional keyword arguments in addition to `unit:` and `description:`:

- `advisory:` a Hash of recommendations from the instrument author, such as `{ attributes: ['http.method'], explicit_bucket_boundaries: [0, 10, 100] }`. Implementations may ignore them, and the API does not validate them. The current SDK accepts but does not yet apply advisory parameters.
- `exemplar_filter:` and `exemplar_reservoir:` control which measurements may become exemplars and how they are sampled. They are honored only by an SDK that supports exemplars, such as `opentelemetry-metrics-sdk`; see its README for the available filters and reservoirs.

The values for `exemplar_filter:` and `exemplar_reservoir:` are SDK classes, so the example below needs `opentelemetry-metrics-sdk` loaded. Libraries that depend only on the API should leave these options out.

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

Meters and instruments created before the application configures the SDK are proxies. Measurements recorded through them before then are dropped. Once the application runs `OpenTelemetry::SDK.configure` with `opentelemetry-metrics-sdk` loaded, they start recording through the SDK's meter provider, and callbacks registered on them carry over. It is safe to create them at load time.

Proxies do not validate instrument names. An invalid name is only rejected when the SDK is configured: `OpenTelemetry::SDK.configure` then reports a configuration error through `OpenTelemetry.handle_error`, and the application's metrics are not set up. Check instrument names in your library's tests.

Filtering attributes, changing aggregations, cardinality limits, metric producers and exporters are configured by the application through the SDK, not through the API. See the [`opentelemetry-metrics-sdk` README][metrics-sdk-readme] for views (`attribute_keys`), `MetricProducer` and `MetricFilter`.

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

The OpenTelemetry Ruby gems are maintained by the OpenTelemetry Ruby special interest group (SIG). You can get involved by joining us in [GitHub Discussions][discussions-url] or attending our weekly meeting. See the [meeting calendar][community-meetings] for dates and times. For more information on this and other language SIGs, see the OpenTelemetry [community page][ruby-sig].

There's still work to be done, to get to a spec-compliant metrics implementation and we'd love to have more folks contributing to the project. Check the [repo][repo-github] for issues and PRs labeled with `metrics` to see what's available.

## Feedback

During this experimental stage, we're looking for lots of community feedback about this gem. Please add your comments to Issue [#1662][1662].

## License

The `opentelemetry-metrics-api` gem is distributed under the Apache 2.0 license. See [LICENSE][license-github] for more information.

[metrics-api]: https://opentelemetry.io/docs/specs/otel/metrics/api/
[metrics-sdk-readme]: https://github.com/open-telemetry/opentelemetry-ruby/tree/main/metrics_sdk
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
