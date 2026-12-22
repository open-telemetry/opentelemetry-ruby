# Release History: opentelemetry-exporter-otlp-metrics

### v0.15.2 / 2026-12-22

* FIXED: Exporter/reader should stop exporting after it shutdown (#2428)

### v0.15.1 / 2026-12-01

* FIXED: Declare required SDK and OTLP common versions (#2487)

### v0.15.0 / 2026-10-20

* ADDED: Support OTEL_EXPORTER_OTLP_METRICS_DEFAULT_HISTOGRAM_AGGREGATION env var (#2389)
* FIXED: Follow HTTP redirects in the OTLP metrics exporter (#2411)

### v0.14.0 / 2026-10-13

* ADDED: Use centralized otlp metric encoding (#2435)

### v0.13.0 / 2026-09-29

* ADDED: Move otlp exporter uri builder to common (#2240)
* FIXED: Normalize UTF-8 attribute strings (#2259)

### v0.12.0 / 2026-09-09

* BREAKING CHANGE: Align with the spec for metrics sdk and metrics otlp exporter (#2301)
* FIXED: Align with the spec for metrics sdk and metrics otlp exporter (#2301)

### v0.11.0 / 2026-09-01

* ADDED: Add flags to metrics data model (#2302)

### v0.10.0 / 2026-06-16

* BREAKING CHANGE: Metrics cardinality limit (#1909)
* ADDED: Metrics cardinality limit (#1909)

### v0.9.1 / 2026-06-02

* FIXED: `URI.join` dropping path prefix in logs and metrics exporters (#2158)

### v0.9.0 / 2026-05-12

* ADDED: Add git tag to source URI in gemspec (#2101)

### v0.8.0 / 2026-04-07

* ADDED: Min Ruby Version 3.3 (#2070)
* ADDED: Handle HTTP 2XX responses as successful in OTLP exporters (#2044)
* ADDED: Add basic support for metrics exemplar (#1609)
* FIXED: Issue with sending traces to IPv6 endpoints (#1935)

### v0.7.0 / 2026-03-10

* ADDED: Replace cgi with uri for encode and decode (#2028)

### v0.6.1 / 2025-10-17

* FIXED: Increase OTLP Proto version to 1.8.0 to match version in opentelemetry-exporter-otlp

### v0.6.0 / 2025-08-14

- ADDED: Add support for exporting asynchronous instruments

### v0.5.0 / 2025-06-23

- ADDED: Add exponential histogram in otlp metrics exporter

### v0.4.1 / 2025-04-17

- FIXED: Update out-of-date google-protobuf-any

### v0.4.0 / 2025-02-25

- ADDED: Support 3.1 Min Version
- FIXED: Add is_monotonic flag to sum

### v0.3.0 / 2025-01-08

- ADDED: Gauge metrics exporter encoding

### v0.2.1 / 2024-12-04

- FIXED: Handle float value in NumberDataPoint

### v0.2.0 / 2024-11-20

- ADDED: Add basic metrics view
- FIXED: Remove Metrics OTLP exporter `Util#measure_request_duration` and duplicate files
- FIXED: Add mTLS for metrics exporter

### v0.1.0 / 2024-08-27

Initial release.
