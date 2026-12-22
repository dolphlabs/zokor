---
title: Logging
description: Read zokor's logs in a terminal or as JSON, choose what is recorded, write your own lines, and see what is never logged for privacy.
api: Logger, logger_from, channel_logger, no_logger
---

The server logs its routes, when it starts and when it stops. In a terminal, that is easy to read:

```text
[zokor] 51734  - 2026-10-12 18:47:01.123Z     LOG [Router] Mapped {/users/:id, GET} route
[zokor] 51734  - 2026-10-12 18:47:01.124Z     LOG [Server] Listening on :8080 +1ms
```

Anywhere else, such as in a container, each line is one JSON object.

## Settings

| Setting | Values | Default |
|---|---|---|
| `LOG_FORMAT` | `pretty`, `json` | `pretty` in a terminal, otherwise `json` |
| `LOG_LEVEL` | `debug`, `log`, `warn`, `error`, `off` | `log` |
| `LOG_REQUESTS` | `true`, `false` | `false` |
| `NO_COLOR` | anything | colour in a terminal |

These are read by `server_config_from(cfg)`.

## Logging requests

Set `LOG_REQUESTS=true` for a line per request:

```text
[zokor] 51734  - 2026-10-12 18:47:03.551Z     LOG [HTTP] GET /users/:id 200 28B 10.0.0.4 req_1a2b… +0.41ms
[zokor] 51734  - 2026-10-12 18:47:04.002Z    WARN [HTTP] GET /nope 404 124B 10.0.0.4 req_9f3c… +0.16ms
```

A `4xx` is a warning and a `5xx` is an error. Add `LOG_LEVEL=warn` to keep only the requests that went wrong.

A request never waits for the log. Lines go to a queue that is written in batches. If it fills up, lines are dropped, and a warning says how many.

## What is never logged

Query strings, bodies and headers. A request is logged by its route, `/users/:id`, and not by the actual path, so ids stay out of your logs.

## Your own lines

```slang
sc.logger.warn("Billing", "card declined");
```

The first argument says which part of your service is speaking. Keep the logger in your `App` to use it in handlers. With [tracing](tracing.md) on, `c.logger(c.state.logger)` adds the trace and request ids.

To send records somewhere else, `zokor.channel_logger(ch, level, requests)` puts them on a channel that your own task reads. `zokor.no_logger()` turns logging off.
