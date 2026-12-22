---
title: Middleware
description: Run code before and after zokor handlers for authentication, limits and headers, attach it to groups or single routes, and pass values along.
api: Router.before, Router.after, Router.guarded, Ctx.set_local, Ctx.add_header
---

Middleware is code that runs around your handlers. There are two kinds: `before` and `after`.

## Before

A `before` looks at the request first. It returns `none` to carry on, or `some(response)` to stop:

```slang
fn require_token(c: zokor.Ctx[App]) -> opt[http.Response] {
    guard let user = find_user(c.state.db, c.bearer()) else {
        return some(zokor.respond(c.errors, "unauthorized", c.request_id));
    }
    c.set_local("user_id", user.id);
    return none;
}
```

`set_local` leaves a note for the handler, which reads it with `c.local("user_id")`. The user is looked up once, at the edge, and not again in every handler.

## After

An `after` sees the response on its way out and returns it, changed or not:

```slang
fn stamp(c: zokor.Ctx[App], resp: http.Response) -> http.Response {
    return zokor.with_header(resp, "x-served-by", c.state.name);
}
```

An `after` always runs, even when a `before` stopped the request or no route matched. A hook that logs or adds headers cannot be skipped.

## Where to attach it

```slang
r.after(stamp);                           // the whole service

let api = r.group("/api");
api.before(require_token);                // everything in this group
api.post("/orders", create_order);

r.guarded(zokor.Method.DELETE, "/orders/:id",
          drop_order, [require_admin]);   // one route
```

> [!WARNING]
> Order matters. A hook applies to routes registered **after** it. Add your `before` first, then the routes it protects.

That rule is what makes a route predictable: a hook added further down the file can never change a route that already exists.

## The order things run

1. `before` hooks, outermost first: the router's, then the group's, then the route's.
2. The handler, unless a `before` stopped the request.
3. `after` hooks, innermost first: the route's, then the router's.

You can watch this happen on the [homepage](/#request).

## Headers from a before

A `before` that lets the request through has no response to change yet. `c.add_header(name, value)` adds a header to whatever answer the request ends with. The [rate limiter](rate-limits.md) uses it.
