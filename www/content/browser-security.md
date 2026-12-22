---
title: CORS and security headers
description: Let web pages on other origins call your zokor API with CORS, understand the security headers sent by default, and block MongoDB operators.
api: cors_policy, cors_from, security_from, no_security_headers, sanitize_from
---

## Calling your API from another site (CORS)

Browsers stop a page on `app.example.com` from reading answers from `api.example.com` unless the API allows it. List the origins you trust:

```slang
r.cors(zokor.cors_policy(["https://app.example.com"]));
```

Or from settings, with `r.cors(zokor.cors_from(cfg))`:

| Setting | Default |
|---|---|
| `CORS_ORIGINS` | none, so CORS is off |
| `CORS_METHODS` | `GET, HEAD, POST, PUT, PATCH, DELETE` |
| `CORS_HEADERS` | `Content-Type, Authorization, X-Request-Id` |
| `CORS_EXPOSE` | `X-Request-Id` |
| `CORS_CREDENTIALS` | `false` |
| `CORS_MAX_AGE` | `600` seconds |

An origin is a scheme and a host, with no path and no slash at the end. `https://*.example.com` allows every subdomain. `*` allows everyone, but not together with credentials.

Preflight requests are answered before your hooks run, so authentication cannot break them. Errors carry the CORS headers too, so your front end sees the real `401` and not a confusing CORS failure.

> [!NOTE]
> CORS protects people's browsers. It does not protect your server: any program can still call your API. You still need [authentication](authentication.md).

## Security headers

On by default, on every response:

```http
content-security-policy: default-src 'none'; frame-ancestors 'none'
strict-transport-security: max-age=31536000; includeSubDomains
x-content-type-options: nosniff
x-frame-options: DENY
referrer-policy: no-referrer
```

These suit a JSON API. If you serve HTML pages, the first line will block their scripts and styles, so set a policy that fits:

```slang
r.security_headers(zokor.security_from(cfg));     // CONTENT_SECURITY_POLICY and others
```

A handler can also set its own value for one response with `with_header`. Every setting is in [All settings](settings.md#security-headers). `zokor.no_security_headers()` turns them off.

## MongoDB operators

MongoDB treats a key that starts with `$` as a command. If a login body goes straight into a query, `{"password":{"$ne":""}}` matches any password. This guard refuses such keys:

```slang
r.mongo_sanitize(zokor.SanitizeMode.REJECT);
```

`STRIP` removes them instead. Values are never touched, so `"$5 off"` is fine.

SQL needs no such guard: the [Postgres helpers](postgres.md) keep values and SQL apart.
