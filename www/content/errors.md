---
title: Errors
description: How zokor turns every failure into one JSON shape, how to register your own error codes, and how to change the shape if you already have one.
api: respond, respond_with, respond_fields, register, set_renderer, ErrorView
---

Every failure has a **code**. You register each code once, with a status and a message, and refer to it by name everywhere else:

```slang
zokor.register(r.errors, "order.not_found", 404, "no such order");

fn show_order(c: zokor.Ctx[App]) -> http.Response {
    guard let order = find_order(c.state.db, c.param("id")) else {
        return zokor.respond(c.errors, "order.not_found", c.request_id);
    }
    return zokor.ok_json(json.encode(order));
}
```

The client receives:

```json
{
  "error": {
    "code": "order.not_found",
    "message": "no such order",
    "status": 404
  }
}
```

A client only has to understand one shape. zokor's own failures use it too: unknown paths, oversized bodies, rate limits and crashed handlers.

With [request ids](server.md#request-ids) on, the object also has a `request_id`, so a user can quote it and you can find the matching log line.

## Three ways to answer

| Use | When |
|---|---|
| `zokor.respond(c.errors, code, c.request_id)` | The registered message is right |
| `zokor.respond_with(c.errors, code, detail, c.request_id)` | This case needs its own wording |
| `zokor.respond_fields(c.errors, code, fields, c.request_id)` | Particular fields are wrong |

## Built-in codes

Every HTTP failure status already has one. The ones you will use most:

| Code | Status |
|---|---|
| `bad_request` | 400 |
| `unauthorized`, `invalid_credentials` | 401 |
| `forbidden` | 403 |
| `not_found` | 404 |
| `conflict` | 409 |
| `payload_too_large` | 413 |
| `validation_failed` | 422 |
| `rate_limited` | 429 |
| `internal` | 500 |
| `unavailable` | 503 |

Register one again to change its wording:

```slang
zokor.register(r.errors, "rate_limited", 429, "slow down a little");
```

> [!NOTE]
> A code nobody registered answers `500` and names itself. A typo shows up the first time you test it.

## Use your own shape

If your clients already expect something else, replace the renderer. Codes and statuses stay the same:

```slang
fn problem_json(v: zokor.ErrorView) -> http.Response {
    let body = zokor.jobj()
        .set_str("type", "about:blank")
        .set_str("title", v.code)
        .set_str("detail", v.message)
        .set_int("status", v.status as int)
        .render();
    return zokor.bytes_of(v.status, "application/problem+json", to_bytes(body));
}

zokor.set_renderer(r.errors, problem_json);
```

`ErrorView` also carries `request_id`, `trace_id` and `fields`. There is one renderer per registry, so every failure still looks the same.
