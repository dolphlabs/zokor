---
title: Handlers and responses
description: Read path parameters, query strings, headers and bodies from a zokor request, share state safely, and send back JSON, text or files.
api: Ctx, ok_json, created, text, query_as, jobj
---

A handler is a function that takes a context and returns a response:

```slang
fn show_order(c: zokor.Ctx[App]) -> http.Response {
    return zokor.ok_json("{\"id\":\"" + c.param("id") + "\"}");
}
```

`Ctx[App]` holds the request, your state and the error registry. It must be a normal top-level function, because slang has no closures.

## Reading the request

| You want | Write |
|---|---|
| A path parameter | `c.param("id")`, `c.param_int("id", 0)` |
| A query value | `c.query("q")`, `c.query_int("page", 1)` |
| A header | `c.header("x-client-id")` |
| A bearer token | `c.bearer()` |
| A cookie | `c.cookie("theme")` |
| The body as text | `c.body_str()` |
| The body as a struct | `zokor.dto(c)`, covered in [Validation](validation.md) |
| The caller's address | `c.client_ip` |
| The request's id | `c.request_id` |

Text values are `""` when they are missing. The number versions take a fallback.

### A query string as a struct

```slang
gc struct Search { q: str, page: i32 }

fn search(c: zokor.Ctx[App]) -> http.Response {
    let r: result[Search, http.Response] = zokor.query_as(c);
    guard let s = r else let bad = err_of(r) { return bad; }
    return zokor.ok_json(zokor.jobj().set_str("q", s.q).set_int("page", s.page).render());
}
```

A missing or mistyped value becomes a `422` that names the field.

> [!TIP]
> The type on `let r: result[Search, ...]` is required. It is how the compiler learns which struct to fill.

## Sending a response

| Helper | Status |
|---|---|
| `zokor.ok_json(body)` | 200 |
| `zokor.created(body, location)` | 201, with a `Location` header |
| `zokor.accepted(body)` | 202 |
| `zokor.no_content()` | 204 |
| `zokor.text(status, body)`, `zokor.html(status, body)` | your choice |
| `zokor.bytes_of(status, content_type, data)` | your choice |

For a failure, use `zokor.respond` with an [error code](errors.md).

To build JSON, encode a struct with slang's `json.encode(order)`, or build an object as you go:

```slang
let body = zokor.jobj()
    .set_str("id", id)
    .set_int("seats", seats)
    .set_opt_str("website", website)     // left out when there is none
    .set("tags", zokor.jarr().add_str("new").add_str("eu"))
    .render();
```

Both handle quoting for you. Joining strings with `+` does not.

To add a header, wrap the response: `zokor.with_header(resp, "x-total", "42")`. `zokor.no_store(resp)` and `zokor.cache_for(resp, seconds)` set `Cache-Control`.

## Shared state

Your `App` is one object, shared by every request, and requests run at the same time. Anything a handler *changes* needs a lock:

```slang
gc struct App {
    visits: int,
    lock: mutex,
}

fn count(c: zokor.Ctx[App]) -> http.Response {
    mutex_lock(c.state.lock);
    c.state.visits += 1;
    let n = c.state.visits;
    mutex_unlock(c.state.lock);
    return zokor.text(200, to_str(n));
}
```

Do not `return` while holding the lock. State that never changes after startup, such as settings, needs none. zokor's own limiters, token stores and pools already do their own locking.

## When a handler crashes

A panic becomes a `500` for that one request. The process and every other request carry on. The connection closes afterwards, and the log gets the reason.
