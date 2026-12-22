---
title: The server
description: Run a zokor service in production: time limits, size limits, HTTPS, proxies, request ids, request deadlines and shutting down without dropping work.
api: listen_and_serve, listen_and_serve_with, server_config_from, request_timeout_from
---

```slang
let sc = zokor.server_config_from(cfg);
let served = zokor.listen_and_serve_with(r, port, sc);
guard let _done = served else let e = err_of(served) { println(e); exit(1); }
```

This blocks until the process is asked to stop. `zokor.listen_and_serve(r, port)` does the same with every default. The defaults are safe for the open internet, so change one only when you have a reason.

## Time limits

| Setting | Default | Limits |
|---|---|---|
| `IDLE_TIMEOUT` | 60s | Waiting for the next request on an open connection |
| `READ_HEADER_TIMEOUT` | 5s | Receiving the headers |
| `READ_BODY_TIMEOUT` | 30s | Receiving the body |
| `WRITE_TIMEOUT` | 10s | Sending the response |

They are separate because a quiet connection is normal, while one that sends half a header and stops is usually an attack.

## Size limits

| Setting | Default | Past it |
|---|---|---|
| `MAX_REQUEST_BYTES` | 16384 (16 KB) | `413`, or `431` if it is the headers |
| `MAX_CONNECTIONS` | 10000 | `503` with `Retry-After: 1` |
| `MAX_REQUESTS_PER_CONN` | 100000 | The connection closes after answering |

> [!TIP]
> 16 KB suits JSON APIs. Raise `MAX_REQUEST_BYTES` if you accept [uploads](uploads.md). Keep the system's open-file limit (`ulimit -n`) above `MAX_CONNECTIONS`.

## Set them in code

`server_config_from` returns an ordinary value, so you can change it before serving. Times are nanoseconds.

```slang
let sc = zokor.server_config_from(cfg);
sc.max_request_bytes = 1048576;
sc.shutdown_timeout = 60000000000;
```

The other fields are `idle_timeout`, `header_timeout`, `body_timeout`, `write_timeout`, `max_requests_per_conn`, `max_connections`, `request_ids` and `tls` (`zokor.tls_files(cert, key)`).

## Request deadlines

The limits above are about the connection. A deadline is about your work:

```slang
r.request_timeout(zokor.request_timeout_from(cfg));      // REQUEST_TIMEOUT=10s
```

Pass `c.deadline()` to everything that waits. Two queries in one request then share its ten seconds, and do not get ten each:

```slang
let user   = zokor.query_one[User](c.state.db, sql_user, args, c.deadline());
let orders = zokor.query_all[Order](c.state.db, sql_orders, args, c.deadline());
```

`c.deadline_within(ns)` gives up sooner, and `c.remaining()` is the time left, or -1 with no deadline. For code that takes a `context.Context`, pass `c.context()`: it is cancelled when the request ends.

Nothing interrupts a handler that is computing; its next wait fails, and it answers from there.

## Shutting down

On `SIGTERM` or Ctrl+C, the service stops accepting connections, lets running requests finish, and exits. It waits at most `SHUTDOWN_TIMEOUT` (30s), so one stuck request cannot hold up a deploy. [Readiness](health.md) starts failing at once, so a load balancer sends traffic elsewhere.

## HTTPS

Give zokor a certificate and it serves HTTPS itself:

```env
TLS_CERT_FILE=/etc/certs/api.pem
TLS_KEY_FILE=/etc/certs/api-key.pem
```

The files are checked before the port opens, so a wrong key stops startup with a clear message. To require client certificates, set `TLS_CLIENT_CA_FILE`. A renewed certificate needs a restart.

If a proxy or load balancer already handles HTTPS, leave these unset.

## Behind a proxy

Then the network says every request comes from the proxy. List the proxies you trust:

```env
TRUSTED_PROXIES=10.0.0.0/8,192.168.1.10
```

`c.client_ip` is now the real client's address, read from `X-Forwarded-For`. Addresses a client wrote there itself are ignored. If your proxy sends `Forwarded` instead, set `PROXY_HEADER=forwarded`.

## Request ids

With `REQUEST_IDS=true`, each request gets an id: the caller's own `X-Request-Id` if it is well formed, or a new one. It appears in the response, in every error and in the log, and handlers read it as `c.request_id`.
