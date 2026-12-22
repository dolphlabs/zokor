---
title: Metrics
description: Expose zokor request counts and response times to Prometheus, add your own counters and gauges, and keep the number of series under control.
api: new_metrics, metrics_config, Router.metrics, Metrics.counter, Metrics.gauge
---

```slang
let mr = zokor.new_metrics(zokor.metrics_config());
guard let metrics = mr else let e = err_of(mr) { println(e); exit(1); }
r.metrics(metrics);
```

`GET /metrics` now answers in Prometheus format:

| Metric | Tells you |
|---|---|
| `zokor_http_requests_total` | How many requests, by method, route and status |
| `zokor_http_request_duration_seconds` | How long they took, as a histogram |
| `zokor_http_in_flight` | How many are being handled now |

Routes appear as patterns, such as `/orders/:id`. Unknown paths are counted together as `__unmatched__`, so a scanner cannot flood your metrics with made-up addresses.

> [!WARNING]
> Your `before` hooks do not run for `/metrics`. Do not expose it to the internet: block it at your proxy, or choose another path in the config.

## Your own numbers

```slang
let cr = metrics.counter("jobs_completed_total", "Completed jobs");
let gr = metrics.gauge("queue_depth", "Queued jobs");
```

Each returns a result holding a `Metric`. Use `add(1)` on a counter and `set(value)` on a gauge. Names starting with `zokor_` are reserved.

## Limits

`metrics_config()` has `max_series` (1000), `max_custom` (100), the path, and the histogram's `buckets_ns`. Past the series limit, requests are counted in `zokor_http_observations_dropped_total`.
