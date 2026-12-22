---
title: Idempotency keys
description: Make retried POST requests safe in zokor so that a client that times out and tries again never creates the same order or payment twice.
api: idempotency_in_memory, idempotency_redis, Router.idempotency
---

A client sends a payment and the connection drops. Did it go through? If the client tries again, it might pay twice.

An idempotency key solves this. The client makes up a key and sends it with every attempt. zokor runs the request once and gives later attempts the same answer.

```slang
let store = zokor.idempotency_redis(pool);     // or idempotency_in_memory()
store.scope_local = "user_id";
r.idempotency(store);
```

```sh
curl -X POST localhost:8080/orders \
  -H 'Idempotency-Key: 5f1c-first-order' \
  -d '{"item":"shovel"}'
```

A repeated answer carries `Idempotent-Replayed: true`, and the handler does not run.

> [!WARNING]
> Set `scope_local` to the value your authentication stores with `set_local`. Keys then belong to one user, and nobody can replay another person's answer.

## How each case is answered

| The client sends | It gets |
|---|---|
| The same key and request again | The first answer |
| The same key while the first is still running | `409` |
| The same key with a different body or path | `422` |
| A key that is empty or over 255 characters | `400` |

- This applies to `POST` and `PATCH`. Answers are kept for 24 hours (`store.ttl`).
- Temporary failures (`5xx`, `408` and `429`) are not kept, so the next attempt runs for real.
- With Redis, every instance agrees. If Redis is unreachable, the request gets a `503` and does not risk running twice.

To insist on a key for every `POST` and `PATCH`, set `store.required = true`.
