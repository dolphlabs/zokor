---
title: Redis
description: Connect a zokor service to Redis, call it directly through slang's redis package, and see which zokor features can share state through it.
api: redis_from_config
---

Redis is optional. With no `REDIS_URL`, nothing connects.

```slang
let pr = zokor.redis_from_config(cfg);     // REDIS_URL, REDIS_POOL_SIZE
guard let pool = pr else let e = err_of(pr) {
    println(e);
    exit(1);
}
```

From there, call slang's `redis` package directly. zokor does not wrap it.

```slang
let cr = redis.acquire(pool, c.deadline());
guard let conn = cr else {
    return zokor.respond(c.errors, "unavailable", c.request_id);
}
let r = redis.get(conn, "greeting", c.deadline());
redis.release(pool, conn);
```

## What zokor can share through it

Run more than one instance and some things have to be shared. Hand these the pool, or the URL for a hub:

| Feature | In memory | Shared |
|---|---|---|
| [Sessions](sessions.md) | `sessions_in_memory()` | `sessions_redis(pool)` |
| [Rate limits](rate-limits.md) | `new_rate_limiter(...)` | `rate_limiter_redis(pool, ...)` |
| [Tokens](authentication.md#opaque-tokens) | `new_token_store(ttl)` | `token_store_redis(pool, ttl)` |
| [Idempotency keys](idempotency.md) | `idempotency_in_memory()` | `idempotency_redis(pool)` |
| [WebSocket rooms](websockets.md#several-instances) | a `Hub` | `hub.share(redis_url, channel)` |

[Background jobs](jobs.md) use Postgres instead, because a job should not vanish.
