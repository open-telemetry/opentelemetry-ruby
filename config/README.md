# opentelemetry-config

The `opentelemetry-config` gem provides file-based, declarative configuration of the OpenTelemetry Ruby SDK from a single YAML file. It replaces the need to write programmatic setup code for common provider and exporter patterns.

## What is OpenTelemetry?

[OpenTelemetry][opentelemetry-home] is an open source observability framework, providing a general-purpose API, SDK, and related tools required for the instrumentation of cloud-native software, frameworks, and libraries.

OpenTelemetry provides a single set of APIs, libraries, agents, and collector services to capture distributed traces, metrics, and logs from your application. You can analyze them using Prometheus, Jaeger, and other observability tools.

## How does this gem fit in?

The `opentelemetry-config` gem sits on top of the OpenTelemetry Ruby SDK. Instead of calling `OpenTelemetry::SDK.configure` with a block of Ruby code, you describe your desired configuration in a YAML file and let `opentelemetry-config` wire up all the opentelemetry components for you.

It works with:

- `opentelemetry-sdk` — Traces
- `opentelemetry-exporter-otlp` — OTLP HTTP exporter
- `opentelemetry-instrumentation-all` — Instrumentation for gems
- `opentelemetry-metrics-sdk` — Metrics (optional, see [Metrics](#metrics))
- `opentelemetry-exporter-otlp-metrics` — OTLP HTTP metric exporter (optional)
- `opentelemetry-logs-sdk` — Logs (optional, see [Logs](#logs))
- `opentelemetry-exporter-otlp-logs` — OTLP HTTP log exporter (optional)

This code is still under development and is not a complete implementation of the declarative configuration specification. Until the code becomes stable, declarative configuration functionality will live outside stable OpenTelemetry libraries.

Some features we still need to implement include:

- Using declarative configuration without a call in your code
- Declarative configuration instrumentation API and SDK

This is not an exhaustive list.

## How do I get started?

Install the gem using:

```sh
gem install opentelemetry-config
```

Or, if you use [bundler][bundler-home], include `opentelemetry-config` in your `Gemfile`.

### Automatic configuration via environment variable

Set `OTEL_CONFIG_FILE` to the path of your YAML config file. Call `OpenTelemetry::Config.configure` early in your application; it installs the configured components as the global OpenTelemetry state and returns a `RubySDK` handle you can use to shut them down.

```sh
OTEL_CONFIG_FILE=/path/to/otel-config.yaml bundle exec ruby app.rb
```

```ruby
require 'opentelemetry-sdk'
require 'opentelemetry-config'

sdk = OpenTelemetry::Config.configure
at_exit { sdk.shutdown }

tracer = OpenTelemetry.tracer_provider.tracer('my_app', '1.0.0')
tracer.in_span('my-operation') do |span|
  span.set_attribute('key', 'value')
end
```

If you have a config file path at hand, call `configure_from_file` instead:

```ruby
sdk = OpenTelemetry::Config.configure_from_file('/path/to/otel-config.yaml')
```

If the file can't be read or parsed, or a component can't be created, `configure` and `configure_from_file` report the error through `OpenTelemetry.handle_error`, leave the global state untouched, and return a no-op handle. Configuration is applied as a whole: one invalid component means none are installed.

### Environment variables and SDK-specific settings

File-based configuration uses the values in the YAML file and the schema defaults
for omitted settings. It does not inherit the SDK's `OTEL_*` environment-variable
defaults.

To use an environment variable in the file, reference it in a value as
`${NAME}`, `${env:NAME}`, or `${NAME:-default}`. The default applies when the
variable is unset or empty. Use `$$` for a literal `$`. Values are typed after
substitution, so quote a reference to keep it a string.

```yaml
resource:
  attributes:
    - name: service.name
      value: ${OTEL_SERVICE_NAME:-unknown_service}
tracer_provider:
  processors:
    - batch:
        exporter:
          otlp_http:
            endpoint: ${OTEL_EXPORTER_OTLP_ENDPOINT:-http://localhost:4318}/v1/traces
```

Some Ruby-specific SDK settings have no equivalent in the configuration schema:

- `OTEL_RUBY_BSP_START_THREAD_ON_BOOT` is ignored. A configured batch span
  processor starts its worker thread during construction. Applications that need
  to delay worker startup should use programmatic SDK configuration instead.
- `OTEL_RUBY_EXPORTER_OTLP_SSL_VERIFY_NONE` and
  `OTEL_RUBY_EXPORTER_OTLP_SSL_VERIFY_PEER` are ignored. The OTLP HTTP exporter
  verifies the server certificate. For a private certificate authority, set
  `tls.ca_file` rather than disabling verification. For mutual TLS, also set
  `tls.cert_file` and `tls.key_file`.

```yaml
tracer_provider:
  processors:
    - batch:
        exporter:
          otlp_http:
            endpoint: https://collector.example.com:4318/v1/traces
            tls:
              ca_file: /path/to/ca.pem
              cert_file: /path/to/client.pem
              key_file: /path/to/client-key.pem
```

### Parse, create, and install

`configure` is a convenience wrapper around the three [SDK operations][sdk-operations]. Call them individually when you need to inspect the configuration model or delay installing the global state:

```ruby
config = OpenTelemetry::Config.parse(ENV['OTEL_CONFIG_FILE']) # => configuration model
sdk    = OpenTelemetry::Config.create(config)                 # => RubySDK, no globals touched
OpenTelemetry::Config.install(sdk)                            # => assigns the globals
```

Or

```ruby
sdk = OpenTelemetry::Config.install(
  OpenTelemetry::Config.create(
    OpenTelemetry::Config.parse(ENV.fetch('OTEL_CONFIG_FILE', nil))
  )
)
```

Unlike `configure`, `parse` and `create` raise. `parse` raises when the file can't be read or parsed, and `create` raises when a component can't be created, after shutting down the providers it already created.

## YAML configuration reference

See full configuration reference in [declarative-configuration](https://opentelemetry.io/docs/languages/sdk-configuration/declarative-configuration/).

### Disabling the SDK

Set `disabled: true` to keep all providers as no-ops without removing the config file. This is useful for running tests or CI pipelines without telemetry overhead.

```yaml
file_format: "1.0"
disabled: true
```

### Resource attributes

Attributes can be provided as a structured array, a comma-separated string, or both. When the same key appears in both, the `attributes` array takes priority.

```yaml
resource:
  attributes:
    - name: service.name
      value: "my-service"
    - name: deployment.environment
      value: "staging"
  attributes_list: "service.namespace=my-namespace,service.version=1.0.0"
```

### Samplers

| Sampler | YAML key |
| ------- | -------- |
| Always on | `always_on:` |
| Always off | `always_off:` |
| Trace-ID ratio | `trace_id_ratio_based: { ratio: 0.25 }` |
| Parent-based | `parent_based: { root: ... }` |

```yaml
tracer_provider:
  sampler:
    parent_based:
      root:
        trace_id_ratio_based:
          ratio: 0.1
      remote_parent_sampled:
        always_on:
      remote_parent_not_sampled:
        always_off:
      local_parent_sampled:
        always_on:
      local_parent_not_sampled:
        always_off:
```

### Propagators

Propagators can be listed either as a YAML array or as a comma-separated string.

```yaml
# Array form
propagator:
  composite:
    - tracecontext:
    - baggage:

# String form (equivalent)
propagator:
  composite_list: "tracecontext,baggage"
```

Supported propagator names: `tracecontext`, `baggage`, `b3`, `b3multi`, `jaeger`, `ottrace`, `xray`, `google_cloud_trace_context`. An unknown name, or a name whose gem isn't loaded, is an error.

### Metrics

Metrics support is optional. Add `opentelemetry-metrics-sdk` to your Gemfile, along with `opentelemetry-exporter-otlp-metrics` if you use the `otlp_http` exporter, and require them before calling `configure`. If a required gem isn't loaded, the meter provider or reader that needs it is skipped with a warning.

```ruby
require 'opentelemetry-sdk'
require 'opentelemetry-metrics-sdk'
require 'opentelemetry-exporter-otlp-metrics'
require 'opentelemetry-config'
```

The configured meter provider is installed as `OpenTelemetry.meter_provider`, and periodic readers restart in forked child processes.

```yaml
meter_provider:
  exemplar_filter: trace_based
  readers:
    - periodic:
        interval: 60000
        exporter:
          otlp_http:
            endpoint: http://localhost:4318/v1/metrics
  views:
    - selector:
        instrument_name: http.server.request.duration
        instrument_type: histogram
      stream:
        aggregation:
          explicit_bucket_histogram:
            boundaries: [0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5]
```

Supported readers: `periodic`. Supported exporters: `console`, `otlp_http`. Supported view aggregations: `default`, `drop`, `sum`, `last_value`, `explicit_bucket_histogram`, `base2_exponential_bucket_histogram`. A view with the `default` aggregation, or no aggregation, must set `selector.instrument_type`. View `stream.attribute_keys` matches keys exactly; wildcard patterns are not supported.

Settings omitted from `meter_provider` use the metrics SDK and exporter defaults, which read `OTEL_*` environment variables.

The following settings are not supported. They are ignored with a warning, or the reader or view that uses them is skipped:

- `pull` readers and the `otlp_grpc` and `otlp_file/development` exporters
- `producers`
- per-instrument-kind `cardinality_limits`; only `default` applies
- exporter `temporality_preference` and `encoding: json`
- view `stream.name`, `stream.description`, and `selector.meter_schema_url`

### Logs

Logs support is optional. Add `opentelemetry-logs-sdk` to your Gemfile, along with `opentelemetry-exporter-otlp-logs` if you use the `otlp_http` exporter, and require them before calling `configure`. If `opentelemetry-logs-sdk` isn't loaded, the logger provider is skipped with a warning. Using the `otlp_http` exporter without `opentelemetry-exporter-otlp-logs` is an error.

```ruby
require 'opentelemetry-sdk'
require 'opentelemetry-logs-sdk'
require 'opentelemetry-exporter-otlp-logs'
require 'opentelemetry-config'
```

The configured logger provider is installed as `OpenTelemetry.logger_provider`.

```yaml
logger_provider:
  limits:
    attribute_count_limit: 128
  processors:
    - batch:
        exporter:
          otlp_http:
            endpoint: http://localhost:4318/v1/logs
    - simple:
        exporter:
          console:
```

Supported processors: `batch`, `simple`. Supported exporters: `console`, `otlp_http`.

### Custom components

To use a component the gem doesn't build itself, register a component provider for it. Subclass the provider class for the component type, declare the name the configuration file uses, and return the component from `create`:

```ruby
class MyExporterProvider < OpenTelemetry::Config::SpanExporterProvider
  component_name 'my_exporter'

  def create(properties, _components)
    MyExporter.new(endpoint: properties.string('endpoint'))
  end
end
```

```yaml
tracer_provider:
  processors:
    - batch:
        exporter:
          my_exporter:
            endpoint: http://localhost:9999
```

`properties` is an `OpenTelemetry::ConfigProperties` from the `opentelemetry-config-api` gem. Getters raise `OpenTelemetry::ConfigProperties::TypeMismatchError` for a value of the wrong type, and properties the provider doesn't read are logged as unsupported. `components` builds components nested in the provider's configuration, such as the exporter of a custom processor: `components.span_exporter(properties.properties('exporter'))`.

Provider classes: `SpanExporterProvider`, `SpanProcessorProvider`, `SamplerProvider`, `TextMapPropagatorProvider`, `ResourceDetectorProvider`, `LogRecordExporterProvider`, `LogRecordProcessorProvider`. A resource detector provider returns an object that responds to `detect`.

Load provider code before calling `configure`. A name that is built in or already registered for the same type raises `ArgumentError`. A name with no registered provider is an error, except for resource detectors, which are skipped with a warning.

## Examples

A runnable example application is available in the [`example/`][example-dir] directory. It demonstrates traces configured from YAML with console output.

```sh
cd config/example
bundle exec ruby app.rb
```

## How can I get involved?

The `opentelemetry-config` gem source is [on GitHub][repo-github], along with related gems including `opentelemetry-sdk`.

The OpenTelemetry Ruby gems are maintained by the OpenTelemetry Ruby special interest group (SIG). You can get involved by joining us in [GitHub Discussions][discussions-url] or attending our weekly meeting. See the [meeting calendar][community-meetings] for dates and times. For more information on this and other language SIGs, see the OpenTelemetry [community page][ruby-sig].

## License

The `opentelemetry-config` gem is distributed under the Apache 2.0 license. See [LICENSE][license-github] for more information.

[opentelemetry-home]: https://opentelemetry.io
[bundler-home]: https://bundler.io
[example-dir]: https://github.com/open-telemetry/opentelemetry-ruby/tree/main/config/example
[sdk-operations]: https://github.com/open-telemetry/opentelemetry-specification/blob/main/specification/configuration/sdk.md#sdk-operations
[repo-github]: https://github.com/open-telemetry/opentelemetry-ruby
[license-github]: https://github.com/open-telemetry/opentelemetry-ruby/blob/main/LICENSE
[ruby-sig]: https://github.com/open-telemetry/community#ruby-sig
[community-meetings]: https://github.com/open-telemetry/community#community-meetings
[discussions-url]: https://github.com/open-telemetry/opentelemetry-ruby/discussions
