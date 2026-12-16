# OpenTelemetry Ruby Metrics SDK Examples

These scripts show how to use `opentelemetry-metrics-sdk`. Run them from this directory: each one uses `bundler/inline` to install its gems, loading the metrics API, SDK and OTLP exporter from this repository and the other gems from rubygems.org.

Most examples print to the console. `metrics_collect_otlp.rb` sends metrics to an OpenTelemetry Collector.

The scripts only configure metrics, so `OpenTelemetry::SDK.configure` logs a warning that the trace exporter cannot be configured. You can ignore it, or set `OTEL_TRACES_EXPORTER=none` to silence it.

## metrics_collect.rb

Records a histogram measurement and prints the collected metric data to the console with `ConsoleMetricPullExporter`.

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

Uses the trace-based exemplar filter (the default) and prints the exemplars (value, trace id and span id) attached to data points recorded inside a sampled span.

```sh
ruby metrics_exemplars.rb
```

## metrics_collect_otlp.rb

Records a histogram measurement and sends it to an OpenTelemetry Collector with the OTLP HTTP exporter (`opentelemetry-exporter-otlp-metrics`). The sample Collector configuration below prints the metrics it receives to its log.

### 1. Run the OpenTelemetry Collector

Save this configuration as `config.yaml` in the current directory:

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

With Docker installed, start the Collector:

```sh
docker run --rm -v $(pwd)/config.yaml:/etc/otel/config.yaml -p 4317:4317 -p 4318:4318 otel/opentelemetry-collector --config /etc/otel/config.yaml
```

For more on setting up the Collector, see the [quick start docs](https://opentelemetry.io/docs/collector/quick-start/). [`examples/otel-collector`](../otel-collector) has a Docker Compose setup that also runs Jaeger and Zipkin for traces.

### 2. Run the script

```sh
ruby metrics_collect_otlp.rb
```

The exporter sends to `http://localhost:4318/v1/metrics` by default. If the Collector runs elsewhere, set the endpoint first. For example, when the script runs inside a Docker container and the Collector runs on the host:

```sh
export OTEL_EXPORTER_OTLP_METRICS_ENDPOINT=http://host.docker.internal:4318/v1/metrics
```

The Collector log shows the received metric, including `Name: histogram` and `Sum: 123.000000`.
