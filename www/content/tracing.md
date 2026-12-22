---
title: Tracing
description: Follow one request across several services with zokor traces, send spans to Jaeger, Tempo or Honeycomb, and choose how many to keep.
api: new_tracer, trace_config, span_exporter_from, traced_send, SpanExporter.start
---

A trace shows where one request spent its time, even when it passed through several services.

```slang
let tc = zokor.trace_config();
tc.sample_ratio = 0.1;                       // keep one new trace in ten
let tr = zokor.new_tracer(tc);
guard let tracer = tr else let e = err_of(tr) { println(e); exit(1); }
r.tracing(tracer);

let er = zokor.span_exporter_from(cfg);
guard let spans = er else let e = err_of(er) { println(e); exit(1); }
r.export_spans(spans);
```

| Setting | |
|---|---|
| `OTEL_EXPORTER_OTLP_ENDPOINT` | Your collector: Jaeger, Tempo, Datadog, Honeycomb or anything that accepts OTLP over HTTP |
| `OTEL_SERVICE_NAME` | What to call this service |
| `OTEL_EXPORTER_OTLP_HEADERS` | Extra headers, such as an API key |

> [!NOTE]
> The default `sample_ratio` is `0.0`, which sends nothing. If your collector stays empty, check this first.

When the server returns, send what is left:

```slang
spans.flush(5000000000);
```

## Time your own steps

```slang
let sp = c.state.spans.start(c.trace(), "charge card");
sp.attr("provider", "stripe");
// do the work
sp.finish();
```

## Call another service

```slang
let resp = zokor.traced_send(c.state.spans, c.trace(), request, c.deadline());
```

This records the call and passes the trace on, so the other service's work appears in the same picture.

## Good to know

- A request that arrives with a trace keeps it, and follows the caller's decision about sampling.
- Spans are named after the route, not the path, so ids stay out. `attr` sends whatever you give it.
- Spans are sent in batches in the background. If the collector is slow, spans are dropped and requests are not delayed. `spans.stats()` counts them.
- Without an exporter, `c.trace_request(request)` still passes the trace on to the next service.
- [Background jobs](jobs.md) do not start traces on their own.
