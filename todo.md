# zokor todo

Work top to bottom, one item at a time, one branch and one PR each. Tick an
item when it has landed **with its tests**; an item that only has code is not
done. `make check` must stay green after every one. Ticked items are cleared
from this file once landed; their write-ups (what was measured, why each
design was chosen) are in the PR descriptions and in git history -- the
file as it stood before this rewrite is `git show e5cdcaaodo.md`.

Every item says what it is, what it depends on, and how we know it is done.
Anything marked **[slang]** is a change to the language or its standard
library, made and merged there first.

## 0. Before anything else

- [x] **CI on every platform slang ships for.** `.github/workflows/ci.yml`
  already runs `make check` (tests, both examples, the guide's programs,
  `api-check`) against slang's `dev` on every PR and push to `main`/`dev`,
  but on Linux x86_64 only. Add linux-arm64 and macOS (Apple Silicon), the
  other two platforms slang's own CI covers, so a platform-specific break
  in zokor or in slang is caught here rather than by a user. Done in
  #42: a matrix over linux-x86_64, linux-arm64 and macos-arm64.

## 1. Operability: you cannot run what you cannot see

- [x] **Structured request logging, pluggable.** One record per request:
  time, request id, method, route *pattern* (not the path), status,
  duration, bytes, client address; plus the server's own lines (routes
  mapped, listening, shutting down, stopped, panics, readiness changes).
  On by default; NestJS-style colour on a TTY, JSON lines otherwise;
  `LOG_FORMAT`, `LOG_LEVEL` (`off` included), `LOG_REQUESTS`, `NO_COLOR`.
  A `Logger` is a channel plus a level: `channel_logger` hands records to
  another package, `new_log_format` lends it zokor's formats. The serve
  loop never waits: a full queue drops and counts. Cost measured at ~3
  allocations per request, after slang's channel fix (fix/chan-stale-slots:
  an old channel used to promote every value sent through it). Not done:
  redaction of configured headers -- no header is logged at all, so there
  is nothing to redact until one is.
- [x] **Client address and trusted proxies.** `X-Forwarded-For` and
  `Forwarded` are believed only from proxies listed in
  `TRUSTED_PROXIES` (comma-separated addresses and CIDRs); otherwise the
  socket's peer is the client. `c.client_ip()`. Logging and the rate
  limiter both use it, so a spoofed header can neither hide a client nor
  frame one.
- [x] **Health and readiness**: `/healthz` (the process is up) and
  `/readyz` (dependencies reachable, through checks a service
  registers), with readiness turning false as graceful shutdown starts so
  a load balancer stops sending traffic before the drain. `r.health()`,
  `r.ready_check(name, fn)`. Answered by the router on a miss, so a
  service's own route wins and no `before` runs; checks run concurrently
  in their own tasks, bounded, a running one joined rather than
  restarted. Not unit-tested: the `shutting_down` answer, since
  `proc.shutdown_requested()` cannot be raised inside `slangc test`
  without stopping the run.
- [x] **Server-wide connection cap**: a `ServerConfig` limit on open
  connections across every acceptor (a shared, concurrency-safe count);
  past it, accept and close at once rather than let idle connections
  exhaust file descriptors. `max_connections` / `MAX_CONNECTIONS`, default
  10,000; past it a `503` with `Retry-After: 1`, refusals logged once a
  second. Also fixed: a failed accept (out of file descriptors) was
  retried at once, forever -- a full core on Linux at the limit; it now
  logs once and backs off 5ms -> 1s.

## 2. Browser-facing APIs

- [x] **Sessions, CSRF and passwords** (2026-11-06, feat/sessions):
  `sessions_in_memory`/`sessions_redis` with the store holding only a
  SHA-256 of the token, rotation at login, idle and absolute limits on the
  server, `end_all`, and 503 rather than a pass when the store is down.
  `csrf_check` follows Sec-Fetch-Site, then Origin against Host, with
  trusted origins, plus a per-session token as a second layer.
  `hash_password` and friends wrap the `argon` package, a new dependency.
  Argon2id needs OpenSSL 3.2, so on Ubuntu 24.04's 3.0 these return err and
  their tests skip: Linux CI does not exercise them. Not done: concurrent
  saves race (last wins), and no login throttling helper beyond `rate_limit`.
- [x] **CORS**: allowed origins, methods, headers, credentials, max-age,
  correct `Vary: Origin`, and a real preflight answer. `r.cors(policy)` /
  `cors_from(cfg)` (`CORS_*`); applied by the router, so preflights skip
  `before`s and every answer, errors and the panic 500 included, carries
  the headers. Static routes stay static for requests without an Origin.
- [x] **Security headers**: HSTS, `X-Content-Type-Options`, frame options,
  referrer policy, a configurable CSP; on by default, off by choice.
  Applied by the router and baked into static renderings (both the
  keep-alive and the close variant); COOP/CORP opt-in. +10 allocations per
  dynamic response (2 per line in http.write's emit, slang-side).
- [x] **Cookies**: parse, set with every attribute (`Secure`,
  `HttpOnly`, `SameSite`, `Max-Age`, `Domain`, `Path`), and signed
  cookies with a rotating key. Safe defaults, every attribute checked
  (`set_cookie` returns err), `Partitioned`, `__Host-`/`__Secure-` rules,
  HMAC-SHA256 over name and value with `COOKIE_KEYS` rotation and a
  constant-time compare. `expires` (an instant from slang's `timez`) is
  written as `Expires` beside `Max-Age`, and `clear_cookie` sends the 1970
  date for clients that read only `Expires`.
- [x] **Input sanitisation against injection**, opt-in and configurable:
  - **NoSQL (Mongo-style operator injection)**, like `express-mongo-sanitize`:
    object keys starting with `$` or containing `.` in JSON bodies and
    query parameters are rejected (400, the default) or stripped, before a
    body reaches a query built for slang's MongoDB driver
    (`dolphlabs/mongo`) or anything else that treats `$` keys as operators.
  - **SQL**: pattern-blacklisting is not a defence -- it rejects
    `O'Brien` and still misses real attacks. The defence is parameterised
    queries only: the Postgres helpers (section 3) expose no string-built
    SQL, and `zokor check` flags SQL assembled by concatenation.
  Done: `r.mongo_sanitize(mode)` / `MONGO_SANITIZE`, applied by the router
  ahead of every hook. Form bodies are not checked: zokor reads them as
  flat strings, never as objects a `$` key could reach. The SQL side:
  the Postgres helpers take `$n` parameters and `zokor check` flags SQL
  built by concatenation.
- [x] **Auth helpers**: Bearer extraction (exists), opaque bearer
  tokens (`TokenStore`, exists, in memory), Basic, API keys with
  constant-time comparison, and JWT through the `dolphlabs/jwt` package
  (HS256, typed claims) rather than a second implementation here: a
  `before` hook that verifies and puts the claims on the request, with
  `exp` / `nbf` / `aud` checks. Password hashing points at
  `dolphlabs/argon` (Argon2id). RS256 once slang can verify it.
  Done: `bearer_claims` (jwt v0.1.0, pinned), `jwt_auth_from` (secret
  rotation, aud/iss, leeway), `basic_credentials`/`basic_matches`,
  `api_keys_from`/`api_key_client`. Password hashing is still a pointer to
  dolphlabs/argon, not a helper here.
- [x] **Shared state across instances** (2026-11-06, feat/shared-state):
  `rate_limiter_redis` runs the sliding log in an atomic script on Redis's
  clock and falls back to a local count when Redis does not answer;
  `token_store_redis` keeps only token hashes and refuses when Redis is
  gone; `hub.share` relays sends over Redis pub/sub through a bounded queue,
  so a send still never waits. Not done: pub/sub is at most once, rooms and
  counts stay per instance, and a Redis that hangs adds `timeout` to every
  rate-limited request.
- [x] **Rate limiter, finished**: `RateLimiter`/`rate_limit` exist
  (sliding window, per key, time injected via `take_at`, `429` +
  `Retry-After`). Still owed: sharding, `RateLimit-*` headers, and keying
  on the trusted client address. Done: 16 shards (8 tasks on distinct
  keys: 17.3 -> 2.0 us a check), `RateLimit-Limit/-Remaining/-Reset` on
  every answer via the new `c.add_header`, `rate_limit_client`. Left for
  later: a shared store (Redis) for limits across instances; each
  process counts on its own.

## 3. Building real services

- [x] **Postgres helpers**: pool setup from config, transactions
  (`tx.run(fn)` that commits or rolls back), rows into structs, and the
  error shape for a unique violation. Parameterised queries only; only one
  package imports `pg`. Done: `pg_from_config`, `query_all`/`query_one`/
  `rows_as` (rows by column name through JSON), `transaction` (rollback on
  err or panic, connection always returned), `db_failure` (SQLSTATE ->
  409/422/503/500, message withheld). Live tests run on Linux CI against
  postgres:16. Not done: retrying serialization failures, and streaming
  large results into structs (use `pg.stream` directly).
- [x] **Map rows into structs without JSON text.** `rows_as` delegates to
  slang's compiler-backed `pg.rows_as` (slang #427), binding column names
  once and preserving NULL, nested JSON, exact numerics, binary scalars,
  timestamps and bytea. The existing error prefix is retained; invalid
  metadata and cell widths return row/field errors instead of panicking
  or accepting an empty result. `row_json` remains available explicitly.
  Hermetic mapping-only benchmark in slang's `bench/pg_rows_as`, Intel
  macOS ABBA x4, 1,000 rows: legacy JSON adapter 3.792 ms, direct 0.263 ms;
  23,040 -> 3,671 allocations and 1,864,778 -> 255,780 allocated bytes.
  This excludes query/request latency. Requires slang dev until release.
- [ ] **MongoDB helpers**: a pool from `MONGODB_URI` through
  `dolphlabs/mongo` (optional, like `redis_from_config`), and the error
  shape for a duplicate key, so a service on Mongo gets what a service on
  Postgres does.
- [ ] **Intermittent: `test_tls_https_request_through_serve_tls_conn`
  (found 2026-11-20, feat/legacy-passwords CI; not fixed).** Fails at
  zokor/tls_test.sl:157: the second response on a keep-alive TLS
  connection reads back empty. Seen on linux-x86_64 (dev, 2026-10-29,
  run 40895108387) and linux-arm64 (PR #128, run 44724740319); 20 of 20
  local macOS runs pass. Suspect the server closing after the
  `Connection: close` reply before the client's tls_recv_until reads it.
- [x] **Carried-over password hashes**: `check_password` verifies bcrypt
  ($2a$/$2b$/$2y$) and Django's pbkdf2_sha256 and scrypt formats, and
  `password_needs_rehash` is true for them, so a migrated user base is
  re-hashed to Argon2id at login. Uses slang's `crypto.bcrypt_verify` and
  `crypto.scrypt` (slang dev, after 0.2.8).
- [x] **Mail over SMTP**: `mailer_from_config` (`SMTP_URL` as
  `smtps://`, `smtp://` with STARTTLS required, or `smtp+plain://` for
  loopback only), `new_mail`, `m.send`. Protocol and MIME are sans-io in
  `internal/smtp`. Every field is checked before connecting, every problem
  at once. TLS is always verified, credentials go only inside TLS, and
  replies injected before the handshake are refused. Errors carry the SMTP
  code and `permanent` for job retries. Tested against an in-process fake
  and against Mailpit v1.27 (plain, STARTTLS and implicit TLS with AUTH).
  Not done: connection reuse across mails, XOAUTH2, SMTPUTF8.
- [x] **[slang] A sufficient `time` package**: slang's `timez` (slang
  #409): calendar time, RFC 3339 / HTTP / RFC 2822 dates, strftime,
  durations, IANA zones from the system tz database, test clocks and
  cron. Pure slang, no C interop.
- [x] **Pagination**: `page_of` reads and checks `limit` with `offset` or
  `cursor` (a 422 naming each bad one); `offset_page` and `cursor_page`
  answer in one envelope (`data`, `page.limit/offset|cursor/next/prev/
  total`) with a `Link` header that keeps the other query parameters.
  `fetch()` asks for one row past the page, so "is there a next" needs no
  count. Keyset cursors are base64url JSON of the row's sort key.
- [x] **Idempotency keys**: `r.idempotency(store)` -- in memory
  (`idempotency_in_memory`, 16 shards, swept) or Redis
  (`idempotency_redis`, `SET NX PX` so instances agree). A POST/PATCH with
  `Idempotency-Key` runs once; a retry gets the kept answer
  (`Idempotent-Replayed: true`), a retry while it runs 409, the key with
  another body 422. Scoped by method, route and `scope_local` (the
  caller). 5xx/408/429 and bodies over `max_body` are not kept; a panic
  frees the key after `lock_ttl`.
- [x] **Compression**: `r.compress(compression())` gzips 2xx bodies of
  at least 1 KB with an allowlisted type (text, JSON, JS, XML, SVG, form,
  +json/+xml) for clients whose Accept-Encoding allows gzip (q values
  read; `gzip;q=0` refuses), adds `Vary: Accept-Encoding` to every
  variant and weakens a strong ETag. Level 1 by default: 14 KB JSON in
  36 us at 10% of its size (level 5: 74 us, 10%). Not done: static
  routes are sent as rendered (pre-compressing them at registration).
- [x] **Conditional requests**: `preconditions` (RFC 9110 13.2.2 order:
  `If-Match`, `If-Unmodified-Since`, `If-None-Match`, `If-Modified-Since`;
  304 for reads, 412 for writes), `etag_of`, `with_validators`, and an
  opt-in `r.etags()` that hashes 200 GET bodies (`bench/conditional`:
  +1.5 us at 128 B, +2.7 us at 1 KB, +20 us at 16 KB; nothing when off).
  Not done: static routes are not tagged; a native fast hash in slang
  would cut the per-byte cost about tenfold (FNV-1a in slang runs at
  1.1 ns/byte).
- [x] **Static files**: `files_at(prefix, dir)` and `r.files(mount)`.
  Traversal-safe (encoded separators, `..`/`.`/dot-file segments,
  backslashes, NULs: 404; the real path, every symlink resolved, must stay
  under the real root); index files; ETag from size and mtime,
  Last-Modified, 304/412; one `Range` (206, 416, If-Range), several get
  the whole file; Content-Type by extension; Cache-Control per mount
  (`max_age`, `immutable`). Needs slang's fs.realpath/fs.fstat. Not done:
  streaming files larger than `max_size` (64 MB), pre-compressed `.gz`
  variants.
- [x] **A HEAD answer says the GET's `Content-Length`** (RFC 9110 9.3.2).
  The routed calls keep the body; the serve loop writes a HEAD answer
  with slang's `http.write_head` (the length, no body); the public
  `serve`/`serve_frame`/`serve_id` still hand back an empty body.
- [x] **Migrations**: `load_migrations` reads bounded `N_description.sql`
  files in numeric order; `migrate` validates immutable SHA-256 history
  and applies the pending batch in one transaction under a Postgres
  advisory lock. `make cli` builds `bin/zokor migrate [directory]`.
  Tests cover replay, changed/missing history, rollback across files,
  concurrent runners, SQL boundaries, file limits and embedded NULs.
- [x] **Metrics**: `new_metrics` (check its result) and `r.metrics`
  opt into Prometheus `/metrics`, request
  counts and cumulative latency histograms by method/pattern/status,
  and an in-flight gauge balanced on static, dynamic and panic paths.
  Bounded series/custom metrics, counter/gauge registration, escaped
  exposition, concurrent updates and a real blocked-handler scrape are
  tested. Default-off probe: +1 startup allocation (64 bytes), none per
  request; 974 -> 1,000.5 ns medians in ABBA x4, inside the run spread.
- [x] **Span export** (2026-11-06, feat/span-export): OTLP/HTTP JSON to
  any collector. `sample_ratio`, server spans named for the route pattern,
  `exporter.start` for manual spans, `traced_send` for client spans, a bounded
  queue that drops and counts. Verified against a real Jaeger 1.62: two services
  gave one trace, no warnings, every parent link intact. Not done: no retry on
  429 or 503, no protobuf, no spans from static routes, background jobs start
  no trace, and `trace_request` alone still leaves a hole in the tree.
- [x] **Tracing**: opt-in W3C `traceparent`/`tracestate` parsing, explicit
  request contexts and outbound request copies with child spans. Context
  survives frame fallback, static dispatch and handler panic isolation.
  Request-bound logging and error registries avoid shared mutation;
  custom renderers receive the trace id. Disabled probe (ABBA x4):
  728.5 -> 714.5 ns medians, inside the spread; +2 startup allocations
  (144 bytes), none per request. Idempotent replay bodies retain their
  original trace id, while each replay's log records its new trace.
  No span exporter is included.
- [x] **Background work**: `new_jobs` -- cron schedules read in a time zone
  (timez), one run at a time per job, missed turns not replayed, each run
  its own task (a panic is that run's failure); an in-memory queue with
  per-kind attempts and exponential backoff (1 s doubling, capped at an
  hour); stops starting runs on SIGTERM. Tests drive it with `tick` on a
  fixed clock.
- [x] **Durable jobs** (2026-11-06, feat/durable-jobs): `jobs.durable(db)`
  moves the queue to a `zokor_jobs` table (`jobs_schema()`), and `enqueue_tx`
  queues inside the caller's transaction. Claims use `FOR UPDATE SKIP
  LOCKED` under a lease, writes after a claim are fenced on worker and
  attempt, attempts are counted at the claim so a crash loop ends, and a job
  out of attempts stays with `dead_at` and `last_error`. At least once.
  A durable queue also runs each cron turn once across instances, through
  `zokor_job_turns`. Not done: no lease heartbeat, so a run that
  ignores its deadline past timeout + 30 s runs twice; no LISTEN/NOTIFY, so
  a new job waits up to `poll_every`; `retry_dead` is SQL in the README.
- [x] **OpenAPI**: generate a startup OpenAPI 3.1.1 document from
  `routes_list`, explicit JSON wire DTO definitions and the error registry.
  Request/response/parameter metadata, local recursive schema references,
  explicit private/unsupported-route omissions and custom error contracts.
  Bounded generation collects metadata failures; unknown responses are
  labelled undeclared. Deterministic output and template collisions tested;
  generated fixture accepted by openapi-spec-validator 0.9.0. No automatic
  endpoint or reflection, and no request-path changes.
- [x] **Config profiles**: `dev`/`test`/`prod` selected by `ZOKOR_PROFILE`
  (default dev) or an explicit loader; base .env then profile file then
  environment. Fix accessors reading live environment: values now form
  a startup snapshot, including empty overrides. Pure value-map factory
  supports fakes. Caller-bounded regular-file reads reject NUL and collect
  failures from both files; tests cover selection, precedence, snapshots,
  invalid profiles, limits and aggregate errors.
- [x] **Content negotiation and redirects**: startup-compiled offers,
  caller-bounded Accept parsing, q/specificity/wildcards and quoted parameters;
  repeated lines combine without changing quoted values. Named 400/406
  envelopes and Vary: Accept, preserving compression/CORS fields. Checked
  301/302/303/307/308 redirects with relative defaults and explicit HTTP(S)
  destinations; no secret destination echoed in failures. The existing raw
  redirect constructor is retained. Fixed Vary substring matching (Accept
  was incorrectly treated as present in Accept-Encoding).
- [x] **`zokor check`**: the layout checker. Import direction, only the
  database adapter imports `pg`, no SQL built by concatenation, every
  package has tests, routes private by default, tenant id an explicit
  parameter. `tyto`'s `AGENTS.md` is the seed and the reason this exists.
  Done: `zokor check [--json]` with rules imports, pure, pg, sql, config,
  tenant, auth, layout and tests; run by a generated project's
  `make check`; tests/scaffold.sh injects a violation of each.
- [x] **Ports and fakes**, documented as *the* dependency pattern: a struct of
  `fn` values wired at startup, and a fake for tests. slang has no reflection
  or closures, so this is the answer to what Spring and Nest do with a
  container; it needs a guide and a worked example, not a framework. The
  logger (section 1) is its first instance. Done: existing README recipe
  and examples/ports, with explicit generic adapter context, tenant-bound
  calls, immutable memory wiring and test-only success/absence/failure fakes.
  All four packages are tested; authentication, tenant binding, validation
  and registered HTTP error mapping are exercised hermetically.

Compiler follow-up: a generic HTTP helper whose argument contained its
own generic `App[C]` failed with `<package> is not an imported package`
when calling generic Ctx helpers. Reproduced with both http and web package
names. The example uses concrete route contexts and passes explicit values
to its generic response helper. No compiler change is included here.

## 4. Realtime and transport

- [x] TLS termination through slang's `net.tls_*`, or a documented decision to
  leave it to a proxy. Done: terminated here. `TLS_CERT_FILE`/`TLS_KEY_FILE`
  (`sc.tls`, `tls_files`), loaded once before binding so a bad pair stops
  the server starting; each handshake in its connection's own task under
  `TLS_HANDSHAKE_TIMEOUT`; mutual TLS with `TLS_CLIENT_CA_FILE`; failed
  handshakes closed and logged at debug; no plaintext 503 past
  MAX_CONNECTIONS. Needs slang's `link.tls_accept` ([slang]). Not done:
  reloading a renewed certificate without a restart, SNI, ALPN/HTTP2.
- [x] Wire WebSocket and Socket.IO into the loop: upgrade a connection in
  place, hand it to `receive`, and run the Engine.IO ping timer. Also
  replaces `examples/chat`'s stand-in requests. Done: `r.websocket` /
  `r.socketio` (the handshake is a routed request, `before`s included;
  `c.socket()`, `c.accept_ws()`), `Socket` (sends from any task, never
  waiting; a full queue closes it) and `Hub` (rooms, broadcast, emit).
  Each connection is a reader and a writer task over slang's
  `link.split()`. Pings on silence for WebSocket, on schedule for
  Engine.IO; 1011 on a panicking handler, 1001 on SIGTERM; wss:// over
  TLS. examples/chat serves both kinds of client on one room; checked
  against socket.io-client 4.7.5 and `ws` 8. Needs slang's `link.split`
  ([slang]).
- [x] Socket.IO over HTTP long-polling, so a client works without
  `transports: ["websocket"]`; and binary attachment frames. Done: the
  polling transport (GET waits for packets, POST carries the client's,
  record-separated, binary as base64), the probe-and-upgrade to WebSocket
  with the session kept, one heartbeat task per route, a session cap
  (`max_polling_sessions`, 503 past it), overlapping GETs/POSTs ending the
  session; attachments assembled both ways (`e.attachments`,
  `s.emit_binary`), even when an event straddles the upgrade. Checked
  against socket.io-client 4.7.5 on polling, websocket and the default
  polling-then-upgrade. Not done: a POST is bounded by MAX_REQUEST_BYTES,
  not by maxPayload.

## 5. Shipping it

- [x] `LICENSE` (MIT, Dolph Tech Limited, matching slang), `CONTRIBUTING.md`,
  `SECURITY.md` and a code of conduct. Done: the licence and code of conduct
  as slang's; CONTRIBUTING covers building against slang `dev`, live
  Postgres/Redis tests, what a change needs and the branch workflow;
  SECURITY scopes zokor's own surface and sends slang problems to slang.
- [x] **Docs site**, generated from the README, the `zokor/` signatures and the
  examples, the way slang's `www/build.py` does. Uses `assets/zokor.png`:
  the header, the social card, and a favicon. The source image is 1024 x 1024
  and 358 KB, so produce sized variants (a 64 px favicon, a ~256 px header,
  a 1200 x 630 card) instead of shipping the original everywhere. Done:
  `www/build.py` renders README guide pages, the generated `docs/api.txt`
  signatures and source examples into `docs/`, with Markdown twins, search,
  `llms.txt`, and `api.json`. `make docs-check` checks freshness in CI. The
  64 px, 256 px and 1200 x 630 assets are resized derivatives of the source.
- [x] **The website, rewritten for newcomers.** Its pages are now their own
  files (`www/content`), not slices of the README: what zokor is, a tutorial,
  one page a topic, and every setting. New zokor, new look, demos that show
  recorded answers, search by section. `www/check_content.sh` builds the
  tutorial and the demo in CI. Not done: the pages exist in English only.
- [x] A `slangc new`-style scaffold: `zokor new <name>` producing a service
  with the layout, config, one route and one test. Done: feature-first, one
  package per layer (`domain/ service/ store/ server/`) plus `platform/`
  (config, app state, auth, db); a tenant-scoped example feature with an
  in-memory store, fakes and tests in every package; `--db pg` adds the
  pool, a Postgres adapter behind `store.sl` and numbered migrations;
  `zokor add feature <name>` writes and wires a new slice. AGENTS.md,
  .env.example and a Makefile in every project. tests/scaffold.sh runs
  both kinds of project in `make check` (live Postgres on Linux CI).
  `zokor add route <feature> <METHOD> <path> <handler>` registers a route
  at the server's marker with a 501 handler and an auth-and-mounted test.
  `zokor check` enforces the layout (section 3).
- [x] Tag `v0.2.0` (2026-10-15). `v0.1.0` was tagged 2026-09-30,
  before the `src/` -> `zokor/` rename.
- [x] Tag `v0.2.1` (2026-11-20): durable jobs, sessions, shared state,
  span export, multi-instance cron and mail over SMTP, on slang 0.2.8.
  The README and `zokor new` pin it.

## Performance

- [ ] **Measure the server matrix again on slang 0.4.1 or later**
  (`bench/vs-go/run.sh`, on a quiet Linux host with `ulimit -n` above 2000).
  Every timing in docs/benchmarks.md predates slang 0.4.0, which replaced the
  garbage collector with reference counts.
- [ ] **The rest of the gap to plain slang** (docs/benchmarks.md, "Five
  servers on a quiet Linux host"). Measured fresh on 2026-10-15, with Go
  net/http and Fiber in the same harness (bench/vs-go/run.sh: latgen,
  pinned cores, CPU per request, RSS). Found and fixed: slang's
  `crypto.rand` ran OpenSSL under a global mutex, and it was 17% of
  zokor's CPU at c=50 and the whole c=2000 tail (slang #430: -13-21% CPU,
  p99.9 186 -> 53 ms, RSS 89 -> 32 MiB at c=2000). Left, by size, on
  `/users/:id`:
  - ~~The parked-connection GC root set: ~2.4 us a request at c=2000.~~
    slang 0.4.0 removed the collector.
  - The security headers (~1.6 us): precompute the header bytes. The request
    id (~2.3 us) is off by default since v0.3.2; for those who turn it on,
    buffer the randomness.
  - Panic isolation (~2 us). slang 0.4.0 unwinds a panicked task, so see
    whether the handler still needs a task of its own.
  - Not allocations: since 2026-12-23 zokor's dynamic routes make no more of
    them than plain slang's (12 and 14 a request).
  - `Ctx`/routing: under 0.5 us, now noise.
  The c=2000 collapse did not reproduce in 48 c=2000 samples of the
  slang-built servers.
- [x] **Index the routes instead of scanning them** (route_index.sl).
  Above 16 routes the router keeps a segment trie in step with `routes`
  at registration; a lookup walks the path's literal and `:param`
  children and takes the smallest matching index whose method fits --
  the route a scan in registration order picks (a differential test
  checks 3,200 random requests over random 60-route routers against the
  scan). Static GETs get an exact path map. Measured, ns per request to
  the last of n one-param routes, dev -> index: 64: 4,600-4,900 ->
  2,100-3,000; 128: 8,300 -> 2,900-3,500; 256: 16,800-18,200 ->
  3,200-3,700; 512: 33,900-34,600 -> 3,300-5,200. Three routes (not
  indexed), ABBA x4: medians 1,612 vs 1,646 ns, inside the spread.
  The frame path and the general one now agree on precedence for an
  indexed router (the frame path used to skip general routes).
