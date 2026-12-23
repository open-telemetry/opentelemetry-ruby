# opentelemetry-config-api

The `opentelemetry-config-api` gem provides `OpenTelemetry::ConfigProperties`, a typed, read-only view of a mapping from a declarative configuration file. It implements [ConfigProperties][config-properties] from the OpenTelemetry declarative configuration API.

## What is OpenTelemetry?

[OpenTelemetry][opentelemetry-home] is an open source observability framework, providing a general-purpose API, SDK, and related tools required for the instrumentation of cloud-native software, frameworks, and libraries.

OpenTelemetry provides a single set of APIs, libraries, agents, and collector services to capture distributed traces, metrics, and logs from your application. You can analyze them using Prometheus, Jaeger, and other observability tools.

## How does this gem fit in?

Code that reads declarative configuration, such as component providers for the `opentelemetry-config` gem, depends on this gem rather than on the configuration SDK.

This code is still under development. Until it becomes stable, declarative configuration API functionality will live outside the `opentelemetry-api` library.

## How do I get started?

Install the gem using:

```sh
gem install opentelemetry-config-api
```

Or, if you use [bundler][bundler-home], include `opentelemetry-config-api` in your `Gemfile`.

```ruby
require 'opentelemetry-config-api'

properties = OpenTelemetry::ConfigProperties.new(
  'endpoint' => 'http://localhost:4318',
  'http' => { 'client' => { 'request_captured_headers' => ['x-id'] } }
)

properties.string('endpoint') # => "http://localhost:4318"
properties.string_array('http', 'client', 'request_captured_headers') # => ["x-id"]
properties.integer('timeout', default: 10_000) # => 10000
properties.key?('timeout') # => false
```

Getters take a key path, like `Hash#dig`, and return `nil`, or the `default:`, when the property is missing or null. A present value of the wrong type raises `OpenTelemetry::ConfigProperties::TypeMismatchError`.

`unread_paths` returns the properties that no getter has read, which callers can use to warn about unsupported configuration.

## How can I get involved?

The `opentelemetry-config-api` gem source is [on github][repo-github], along with related gems including `opentelemetry-config`.

The OpenTelemetry Ruby gems are maintained by the OpenTelemetry-Ruby special interest group (SIG). You can get involved by joining us in [GitHub Discussions][discussions-url] or attending our weekly meeting. See the [meeting calendar][community-meetings] for dates and times. For more information on this and other language SIGs, see the OpenTelemetry [community page][ruby-sig].

## License

The `opentelemetry-config-api` gem is distributed under the Apache 2.0 license. See [LICENSE][license-github] for more information.

[config-properties]: https://opentelemetry.io/docs/specs/otel/configuration/api/#configproperties
[opentelemetry-home]: https://opentelemetry.io
[bundler-home]: https://bundler.io
[repo-github]: https://github.com/open-telemetry/opentelemetry-ruby
[license-github]: https://github.com/open-telemetry/opentelemetry-ruby/blob/main/LICENSE
[ruby-sig]: https://github.com/open-telemetry/community#ruby-sig
[community-meetings]: https://github.com/open-telemetry/community#community-meetings
[discussions-url]: https://github.com/open-telemetry/opentelemetry-ruby/discussions
