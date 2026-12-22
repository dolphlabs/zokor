# zokor

> A backend framework for slang.

Zokor is a backend framework for Slang, with routing, sign-in, validation, Postgres, background jobs, WebSockets and metrics that work together.

## Start here

- [What zokor is](guide/what-is-zokor.md): What zokor does, who it is for, how it relates to the slang language, and the handful of ideas you need before writing your first service.
- [Install](guide/install.md): Install the slang compiler and the zokor command, check that both work, and learn how to add zokor to a slang project you already have.
- [Your first service](guide/first-service.md): Build a small, tested HTTP API with zokor from an empty folder: a route, stored data, input checks, a token, and automated tests.
- [Project layout](guide/project-layout.md): How a zokor project is organised, when to use the small or the layered layout, and what zokor check enforces to keep it that way.

## The basics

- [Routing](guide/routing.md): Match methods and paths to handlers in zokor, with path parameters, wildcards and groups, and see what the router answers on its own.
- [Handlers and responses](guide/handlers.md): Read path parameters, query strings, headers and bodies from a zokor request, share state safely, and send back JSON, text or files.
- [Middleware](guide/middleware.md): Run code before and after zokor handlers for authentication, limits and headers, attach it to groups or single routes, and pass values along.
- [Errors](guide/errors.md): How zokor turns every failure into one JSON shape, how to register your own error codes, and how to change the shape if you already have one.
- [Validation and JSON](guide/validation.md): Decode JSON bodies into slang structs, check their values, report every bad field at once, and read or build JSON with no declared shape.
- [Configuration](guide/configuration.md): Load zokor settings from .env files and the environment, check them all at startup, use dev, test and prod profiles, and keep secrets hidden.
- [Testing](guide/testing.md): Test zokor services by sending requests straight to the router: build requests, read responses and errors, and avoid sleeps and open ports.

## Users and access

- [Authentication](guide/authentication.md): Identify callers in zokor with JWTs, API keys, opaque bearer tokens or HTTP Basic, and choose the right one for browsers, apps and services.
- [Sessions and passwords](guide/sessions.md): Sign people in from a browser with zokor: server-side sessions, safe cookies, CSRF protection, Argon2id passwords and hashes from old systems.
- [Sign in with Google and others](guide/oauth.md): Add OAuth 2.0 and OpenID Connect sign-in to zokor with two handlers, for Google, Microsoft, GitHub, Okta, Auth0 or Keycloak accounts.
- [Rate limits](guide/rate-limits.md): Limit how often each client can call a zokor service, by API key, user or address, and share the count across instances with Redis.

## Data and work

- [Postgres](guide/postgres.md): Query Postgres from zokor into your own structs, run transactions that roll back safely, and turn database errors into clear responses.
- [Migrations](guide/migrations.md): Change your Postgres schema with numbered SQL files that zokor applies once, in order and in a single transaction, from the CLI or at startup.
- [Redis](guide/redis.md): Connect a zokor service to Redis, call it directly through slang's redis package, and see which zokor features can share state through it.
- [Background jobs](guide/jobs.md): Run scheduled and queued work in zokor with time zones, retries and an optional Postgres queue that survives restarts and runs on any instance.
- [Mail](guide/mail.md): Send email from zokor over SMTP with text, HTML and attachments, required TLS, and errors that tell you whether trying again could help.

## More HTTP

- [File uploads](guide/uploads.md): Accept files from forms in zokor with limits on type and size, filenames that are safe to store, and clear errors for anything unexpected.
- [Static files](guide/static-files.md): Serve a folder of images, styles and scripts from a zokor service with caching, ranges and index pages, and no way out of the folder.
- [Cookies](guide/cookies.md): Read and set cookies in zokor with safe defaults, sign them so they cannot be changed, and rotate signing keys without signing people out.
- [Caching and compression](guide/caching.md): Save bandwidth in zokor with ETags and 304 answers, stop people overwriting each other's edits with If-Match, and gzip larger responses.
- [Pagination](guide/pagination.md): Return long lists a page at a time in zokor with cursors or offsets, one response shape for both, and Link headers for the next page.
- [Idempotency keys](guide/idempotency.md): Make retried POST requests safe in zokor so that a client that times out and tries again never creates the same order or payment twice.
- [CORS and security headers](guide/browser-security.md): Let web pages on other origins call your zokor API with CORS, understand the security headers sent by default, and block MongoDB operators.
- [Formats and redirects](guide/negotiation.md): Offer the same zokor resource as JSON or HTML depending on what the client accepts, and redirect safely, including to other websites.

## Realtime

- [WebSockets](guide/websockets.md): Hold live connections in zokor with WebSocket routes, rooms, broadcasting and safe defaults for slow, silent or crashed clients.
- [Socket.IO](guide/socket-io.md): Serve socket.io-client 3 and 4 from zokor, with events, acknowledgements, namespaces, binary attachments and long polling as a fallback.

## Running it

- [The server](guide/server.md): Run a zokor service in production: time limits, size limits, HTTPS, proxies, request ids, request deadlines and shutting down without dropping work.
- [Logging](guide/logging.md): Read zokor's logs in a terminal or as JSON, choose what is recorded, write your own lines, and see what is never logged for privacy.
- [Health checks](guide/health.md): Tell Kubernetes or a load balancer when a zokor service is alive and when it is ready for traffic, with checks for each dependency.
- [Metrics](guide/metrics.md): Expose zokor request counts and response times to Prometheus, add your own counters and gauges, and keep the number of series under control.
- [Tracing](guide/tracing.md): Follow one request across several services with zokor traces, send spans to Jaeger, Tempo or Honeycomb, and choose how many to keep.
- [OpenAPI](guide/openapi.md): Generate an OpenAPI 3.1 document from your zokor routes, describe requests and responses, and catch mistakes when the service starts.

## Reference

- [The zokor command](guide/cli.md): Every zokor command and its options: create projects, add features and routes, check the layout, watch for changes and run migrations.
- [All settings](guide/settings.md): Every environment variable zokor reads, with its default and the function that reads it, for the server, security, sign-in, data and mail.
- [Ports and fakes](guide/ports-and-fakes.md): Keep business rules apart from databases and outside services in zokor, so you can test them quickly and swap what is behind them.
- [Using AI assistants](guide/agents.md): Give a coding assistant what it needs to write correct zokor code: a one-page guide, a compact API list and Markdown versions of every page.
