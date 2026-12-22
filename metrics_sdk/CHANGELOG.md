# Release History: opentelemetry-metrics-sdk

### v0.24.1 / 2026-12-22

* FIXED: Record asynchronous Sum observations as absolute values (#2492)
* FIXED: Exporter/reader should stop exporting after it shutdown (#2428)

### v0.24.0 / 2026-12-15

* BREAKING CHANGE: Metric_reader return collection result (#2430)
* ADDED: Metric_reader return collection result (#2430)
* ADDED: Allow setting cardinality limits by instrument kind (#2537)

### v0.23.0 / 2026-12-08

* BREAKING CHANGE: Add the attribute_keys filter for view (#2426)
* ADDED: Add metrics producer and filter (#2418)
* FIXED: Add the attribute_keys filter for view (#2426)
* FIXED: Register_view late will apply to all meters (#2425)

### v0.22.1 / 2026-12-01

* FIXED: Declare required common dependency (#2489)
* FIXED: Guard update number to avoid nan and infinite (#2424)

### v0.22.0 / 2026-10-20

* ADDED: Support OTEL_EXPORTER_OTLP_METRICS_DEFAULT_HISTOGRAM_AGGREGATION env var (#2389)

### v0.21.0 / 2026-10-13

* ADDED: Fix duplicate instrument registration warning (#2417)

### v0.20.0 / 2026-10-05

* BREAKING CHANGE: Move the global meter provider behind an opt-in require (#2416)
* ADDED: Move the global meter provider behind an opt-in require (#2416)

### v0.19.0 / 2026-09-29

* BREAKING CHANGE: Update api for spec compliance (#2309)
* ADDED: Update api for spec compliance (#2309)
* ADDED: Move otlp exporter uri builder to common (#2240)
* FIXED: Scope shared aggregation state to the owning stream (#2300) (#2314)
* FIXED: Size exponential histogram exemplars (#2392)
* FIXED: Accept arbitrary instrument metadata (#2395)
* FIXED: Prevent readers spanning providers (#2393)

### v0.18.0 / 2026-09-09

* BREAKING CHANGE: Align with the spec for metrics sdk and metrics otlp exporter (#2301)
* FIXED: Align with the spec for metrics sdk and metrics otlp exporter (#2301)

### v0.17.0 / 2026-09-01

* ADDED: Add flags to metrics data model (#2302)

### v0.16.0 / 2026-08-04

* ADDED: Add attributes to Meter InstrumentationScope (#2273)

### v0.15.0 / 2026-06-16

* BREAKING CHANGE: Metrics cardinality limit (#1909)
* ADDED: Metrics cardinality limit (#1909)

### v0.14.0 / 2026-05-12

* BREAKING CHANGE: Use trace_based exemplar filter by default (#2112)
* ADDED: Use trace_based exemplar filter by default (#2112)
* ADDED: Add git tag to source URI in gemspec (#2101)
* FIXED: Return false if it is noop_exemplar_reservoir (#2104)

### v0.13.1 / 2026-04-15

* FIXED: Move the metrics-sdk requires to support "require 'opentelemetry/sdk/metrics'" (#1956)

### v0.13.0 / 2026-04-07

* ADDED: Min Ruby Version 3.3 (#2070)
* ADDED: Add basic support for metrics exemplar (#1609)

### v0.12.0 / 2026-02-11

* BREAKING CHANGE: Fix the issue of mixed scale with multiple attributes

* FIXED: Fix the issue of mixed scale with multiple attributes

### v0.11.2 / 2025-12-02

* FIXED: Add merge logic for exponential histogram when the temporality cumulative

### v0.11.1 / 2025-11-04

* FIXED: Do not log error when there are no metrics to export

### v0.11.0 / 2025-10-28

* ADDED: Add logging about export status to Metrics SDK

### v0.10.1 / 2025-10-21

* FIXED: Update callback timeout mechanism to use Thread

### v0.10.0 / 2025-10-14

* ADDED: Use common method for returning timestamp in nanoseconds

### v0.9.1 / 2025-09-16

* FIXED: Use mapping scale outside of rescale logic

### v0.9.0 / 2025-08-19

* ADDED: Add `LOWMEMORY` option to `OTEL_EXPORTER_OTLP_METRICS_TEMPORALITY_PREFERENCE`

### v0.8.0 / 2025-08-14

- BREAKING CHANGE: Update default aggregation temporality for counter, histogram, and up down counter to cumulative

- ADDED: Support asynchronous instruments: ObservableGauge, ObservableCounter and ObservableUpDownCounter
- FIXED: Validate scale range on exponential histograms and raise exception if out of bounds
- FIXED: Update max instrument name length from 63 to 255 characters and allow `/` in instrument names
- FIXED: Validate scale range and raise exception if out of bounds for exponential histograms

### v0.7.3 / 2025-07-09

- FIXED: Stop exporting metrics with empty data points

### v0.7.2 / 2025-07-03

- FIXED: Coerce aggregation temporality to be a symbol for exponential histograms

### v0.7.1 / 2025-05-28

- FIXED: Recover periodic metric readers after forking

### v0.7.0 / 2025-05-13

- ADDED: Add basic exponential histogram

### v0.6.1 / 2025-04-09

- FIXED: Use condition signal to replace sleep and remove timeout.timeout…

### v0.6.0 / 2025-02-25

- ADDED: Support 3.1 Min Version
- FIXED: Add is_monotonic flag to sum

### v0.5.0 / 2025-01-08

- ADDED: Add synchronous gauge

### v0.4.1 / 2024-12-04

- FIXED: Handle float value in NumberDataPoint

### v0.4.0 / 2024-11-20

- ADDED: Update metrics configuration patch

### v0.3.0 / 2024-10-22

- ADDED: Add basic metrics view
- FIXED: Coerce aggregation_temporality to symbol
- FIXED: Add warning if invalid meter name given

### v0.2.0 / 2024-08-27

- ADDED: Add basic periodic exporting metric_reader

### v0.1.0 / 2024-07-31

Initial release.
