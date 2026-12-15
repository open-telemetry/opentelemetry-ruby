# Release History: opentelemetry-exporter-otlp-common

### v0.6.0 / 2026-12-15

* ADDED: Export instrumentation scope attributes (#2523)

### v0.5.0 / 2026-12-08

* ADDED: Add schema_url support to instrumentation scope for tracers (#2402)

### v0.4.1 / 2026-12-01

* FIXED: Require uri where the utilities use it (#2490)

### v0.4.0 / 2026-10-13

* ADDED: Use centralized otlp log encoding (#2434)
* ADDED: Use centralized otlp metric encoding (#2435)

### v0.3.0 / 2026-09-29

* ADDED: Move otlp exporter uri builder to common (#2240)
* FIXED: Normalize UTF-8 attribute strings (#2259)

### v0.2.0 / 2026-09-03

* ADDED: Support InstrumentationScope, and update OTLP proto to 0.18.0 (#1345)
* ADDED: Bump google_protobuf >=3.18, < 5.a (#1645)
* ADDED: Use common conversion including supporting flags (#2250)
* FIXED: Untraced only works with parent-based sampler (#1412)
* FIXED: Move the logs-sdk and metrics-sdk requires (#1956)
* DOCS: Update docs for exporter/otlp-common before initial release (#2315)
