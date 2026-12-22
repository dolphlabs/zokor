---
title: Routing
description: Match methods and paths to handlers in zokor, with path parameters, wildcards and groups, and see what the router answers on its own.
api: new_router, Router, Group, Method
---

A route connects a method and a path to a handler:

```slang
let r = zokor.new_router(app);

r.get("/orders", list_orders);
r.post("/orders", create_order);
r.get("/orders/:id", show_order);
r.get("/files/*rest", download);
```

`app` is your own state. Every handler receives it as `c.state`.

## Paths

| Pattern | Matches | In the handler |
|---|---|---|
| `/orders` | exactly that path | |
| `/orders/:id` | one segment, such as `/orders/42` | `c.param("id")` |
| `/files/*rest` | everything after it, such as `/files/a/b.txt` | `c.param("rest")` |

## Methods

There is a function for each: `get`, `post`, `put`, `patch`, `delete`, `head`, `options`, `trace` and `connect`. To register one handler for several:

```slang
r.any([zokor.Method.GET, zokor.Method.POST], "/search", search);
```

> [!NOTE]
> These return a number, not the router, so they cannot be chained. Write one per line.

## Groups

A group shares a prefix, and usually a rule about who may call it:

```slang
r.get("/health", health);               // public

let api = r.group("/api/v1");
api.before(require_token);              // guards everything below
api.get("/orders/:id", show_order);     // GET /api/v1/orders/:id

let admin = api.group("/admin");        // /api/v1/admin
admin.before(require_admin);            // runs after require_token
admin.delete("/orders/:id", drop_order);
```

A nested group keeps its parent's rules. [Middleware](middleware.md) covers what `before` can do.

## What the router does for you

- **`HEAD`** is answered for every `GET` route.
- **`OPTIONS`** lists the methods a path accepts.
- **Wrong method** on a path that exists gets `405`, with an `Allow` header.
- **Unknown path** gets `404`.
- **A made-up verb** gets `501`, because the path itself may be fine.

These all use your service's one [error shape](errors.md).

## See every route

```slang
for line in r.routes_list() {
    println(line);
}
```

Each line is a method and a pattern. The server also logs them when it starts.
