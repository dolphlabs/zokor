---
title: Rate limits
description: Limit how often each client can call a zokor service, by API key, user or address, and share the count across instances with Redis.
api: new_rate_limiter, rate_limit, rate_limit_client, rate_limiter_redis
---

A rate limit stops one caller from using up what everyone shares, and slows down password guessing.

```slang
gc struct App { limiter: zokor.RateLimiter }

// 100 requests a minute for each client
let app = App { limiter: zokor.new_rate_limiter(100, 60000000000) };

fn limit(c: zokor.Ctx[App]) -> opt[http.Response] {
    return zokor.rate_limit(c, c.state.limiter, c.header("x-api-key"));
}

r.before(limit);
```

The last argument is the key: whoever shares it, shares the budget.

| Limit by | Use |
|---|---|
| API key, user or tenant | `rate_limit(c, limiter, that value)` |
| Network address | `rate_limit_client(c, limiter)` |

An empty key counts as one shared "anonymous" caller.

> [!WARNING]
> Behind a load balancer, every request seems to come from the balancer. Set [`TRUSTED_PROXIES`](server.md#behind-a-proxy) so that `rate_limit_client` sees the real address.

## What the client sees

Past the limit: a `429` with your `rate_limited` error and a `Retry-After` in seconds. Refused requests do not count against the budget.

Every answer carries `RateLimit-Limit`, `RateLimit-Remaining` and `RateLimit-Reset`, so a polite client can slow down in time.

## More than one instance

A limiter in memory counts for its own process. Three instances would allow three times as much. Share the count through Redis:

```slang
let limiter = zokor.rate_limiter_redis(pool, "login", 5, 60000000000);
```

The name keeps this limiter's counts apart from any other. If Redis does not answer within 100 ms, the limiter falls back to counting locally, so an outage weakens the limit but does not stop your service.

> [!NOTE]
> Durations are nanoseconds. Write the number out: in slang, `60 * 1000000000` overflows, because two literals are multiplied as 32-bit numbers.
