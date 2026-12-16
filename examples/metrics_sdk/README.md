# OpenTelemetry Ruby Metrics SDK Example

## metrics_collect.rb

Run the script to see the metric data from console

```sh
ruby metrics_collect.rb
```

## async_metrics_collect.rb

Observes an `ObservableCounter` with a callback and prints the result to the console.

```sh
ruby async_metrics_collect.rb
```

## metrics_collect_exp_histogram.rb

Uses a view to aggregate a histogram with `ExponentialBucketHistogram`.

```sh
ruby metrics_collect_exp_histogram.rb
```

## metrics_views.rb

Uses views to customize metric streams:

* `attribute_keys` keeps only an allow-list of attributes (as an Array or an `included:` Hash), excludes specific attributes (`excluded:`), or drops all attributes (empty Array).
* `aggregation_cardinality_limit` limits the number of data points per stream, per instrument kind on the reader (`{ counter: 5, histogram: 3, default: 10 }`) and per view (`2`). Measurements past the limit are folded into an `otel.metric.overflow` data point.

```sh
ruby metrics_views.rb
```

## metrics_producer_filter.rb

Bridges pre-aggregated metrics from a third-party source with a `MetricProducer`, trims the producer output with a `MetricFilter` (dropping a whole stream and individual data points), and reads the result with `collect_with_result`.

```sh
ruby metrics_producer_filter.rb
```

## metrics_exemplars.rb

Enables the trace-based exemplar filter and prints the exemplars (value, trace id and span id) attached to data points recorded inside a sampled span.

```sh
ruby metrics_exemplars.rb
```

## metrics_collect_otlp.rb

**WARN: this example doesn't work on alpine aarch64 container due to grpc installation issues.**

This example tests both the metrics sdk and the metrics otlp http exporter.

You can view the metrics in your favored backend (e.g. jaeger).

### 1. Set up the local opentelemetry-collector.

Given you have a `config.yml` file in your current directory and Docker is installed on your machine, run the following commands to pull the collector image and run the collector.

```sh
docker pull otel/opentelemetry-collector
docker run --rm -v $(pwd)/config.yaml:/etc/otel/config.yaml -p 4317:4317 -p 4318:4318 otel/opentelemetry-collector --config /etc/otel/config.yaml
```

Sample config.yaml

```yaml
receivers:
  otlp:
    protocols:
      grpc:
        endpoint: 0.0.0.0:4317
      http:
        endpoint: 0.0.0.0:4318

exporters:
  debug:
    verbosity: detailed

service:
  pipelines:
    traces:
      receivers: [otlp]
      exporters: [debug]
    metrics:
      receivers: [otlp]
      exporters: [debug]
```

More information on how to setup the OTel collector can be found in the in [quick start docs](https://opentelemetry.io/docs/collector/quick-start/).

### 2. Assign the endpoint value to your destination address

```sh
# Using environment variable
ENV['OTEL_EXPORTER_OTLP_METRICS_ENDPOINT'] = 'http://host.docker.internal:4318/v1/metrics'

# Or using export command
export OTEL_EXPORTER_OTLP_METRICS_ENDPOINT=http://host.docker.internal:4318/v1/metrics
```

### 3. Run the script to send metric data to OTLP collector

```sh
ruby metrics_collect_otlp.rb
```

You should see metric data appear in the collector.
