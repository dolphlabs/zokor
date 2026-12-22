---
title: All settings
description: Every environment variable zokor reads, with its default and the function that reads it, for the server, security, sign-in, data and mail.
---

A setting takes effect when your service calls the function named above its table. Nothing is read behind your back. [Configuration](configuration.md) explains where values come from.

Durations are written like `30s`. Lists are separated by commas.

## Profile

Read by `zokor.load_config()`.

| Setting | Default |
|---|---|
| `ZOKOR_PROFILE` | `dev`; also `test`, `prod` |

## Server

Read by `zokor.server_config_from(cfg)`, except where noted. See [The server](server.md).

| Setting | Default |
|---|---|
| `IDLE_TIMEOUT` | `60s` |
| `READ_HEADER_TIMEOUT` | `5s` |
| `READ_BODY_TIMEOUT` | `30s` |
| `WRITE_TIMEOUT` | `10s` |
| `SHUTDOWN_TIMEOUT` | `30s` |
| `REQUEST_TIMEOUT` | off; read by `request_timeout_from` |
| `MAX_REQUEST_BYTES` | `16384` |
| `MAX_CONNECTIONS` | `10000` |
| `MAX_REQUESTS_PER_CONN` | `100000` |
| `REQUEST_IDS` | `false` |
| `TRUSTED_PROXIES` | none |
| `PROXY_HEADER` | `X-Forwarded-For`; or `forwarded` |
| `TLS_CERT_FILE`, `TLS_KEY_FILE` | off |
| `TLS_CLIENT_CA_FILE` | off |
| `TLS_HANDSHAKE_TIMEOUT` | `10s` |

## Logging

Read by `zokor.server_config_from(cfg)`. See [Logging](logging.md).

| Setting | Default |
|---|---|
| `LOG_FORMAT` | `pretty` in a terminal, otherwise `json` |
| `LOG_LEVEL` | `log` |
| `LOG_REQUESTS` | `false` |
| `NO_COLOR` | unset |

## Data

| Setting | Default | Read by |
|---|---|---|
| `DATABASE_URL` | none | `pg_from_config`, `zokor migrate` |
| `DB_POOL_SIZE` | `10` | `pg_from_config` |
| `REDIS_URL` | none | `redis_from_config` |
| `REDIS_POOL_SIZE` | `8` | `redis_from_config` |

The limits for `zokor migrate` are in [Migrations](migrations.md#limits).

## Users and access

| Setting | Read by |
|---|---|
| `JWT_SECRETS`, `JWT_AUDIENCE`, `JWT_ISSUER`, `JWT_LEEWAY` | [`jwt_auth_from`](authentication.md#jwts) |
| `API_KEYS` | [`api_keys_from`](authentication.md#api-keys) |
| `COOKIE_KEYS` | [`cookie_keys_from`](cookies.md#signed-cookies) |
| `CSRF_TRUSTED_ORIGINS` | [`csrf_guard_from`](sessions.md#protecting-forms-csrf) |
| `OAUTH_<NAME>_*` | [`oauth_from_config`](oauth.md#settings) |

## CORS

Read by `zokor.cors_from(cfg)`. See [CORS](browser-security.md).

| Setting | Default |
|---|---|
| `CORS_ORIGINS` | none (off) |
| `CORS_METHODS` | `GET, HEAD, POST, PUT, PATCH, DELETE` |
| `CORS_HEADERS` | `Content-Type, Authorization, X-Request-Id` |
| `CORS_EXPOSE` | `X-Request-Id` |
| `CORS_CREDENTIALS` | `false` |
| `CORS_MAX_AGE` | `600` |

## Security headers

Read by `zokor.security_from(cfg)`, then passed to `r.security_headers(...)`.

| Setting | Values |
|---|---|
| `SECURITY_HEADERS` | `false` turns them all off |
| `CONTENT_SECURITY_POLICY` | a policy, or `off` |
| `HSTS_MAX_AGE` | seconds; `0` is off |
| `HSTS_INCLUDE_SUBDOMAINS`, `HSTS_PRELOAD` | `true` or `false` |
| `FRAME_OPTIONS` | `DENY`, `SAMEORIGIN` or `off` |
| `REFERRER_POLICY` | a standard policy, or `off` |
| `CROSS_ORIGIN_OPENER_POLICY`, `CROSS_ORIGIN_RESOURCE_POLICY` | the standard values |

`MONGO_SANITIZE` (`off`, `reject` or `strip`) is read by `zokor.sanitize_from(cfg)`.

## Mail

Read by `zokor.mailer_from_config(cfg)`. See [Mail](mail.md).

| Setting | Default |
|---|---|
| `SMTP_URL` | none |
| `SMTP_FROM` | none |
| `SMTP_TIMEOUT` | `30s` |
| `SMTP_HELO`, `SMTP_CA_FILE` | none |

## Tracing

Read by `zokor.span_exporter_from(cfg)`: `OTEL_EXPORTER_OTLP_ENDPOINT`, `OTEL_SERVICE_NAME` and `OTEL_EXPORTER_OTLP_HEADERS`. See [Tracing](tracing.md).
