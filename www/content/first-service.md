---
title: Your first service
description: Build a small, tested HTTP API with zokor from an empty folder: a route, stored data, input checks, a token, and automated tests.
api: dto, checker, respond, created, request
---

You are going to build a small API that keeps track of a zokor's tunnels. By the end it will store data, reject bad input, require a token for writes, and have tests.

You need [slang and the zokor command](install.md) installed.

## 1. Create the project

```sh
zokor new burrow
cd burrow
slangc get
cp .env.example .env
```

The files that matter:

```text
src/main.sl               starts everything
src/platform/config/      every setting, read once
.env                      settings for your own machine
```

## 2. Run it

```sh
zokor watch
```

This builds the service, runs it, and rebuilds every time you save. In another terminal:

```sh
curl localhost:8080/healthz
```

```json
{"status":"ok"}
```

You have a running service. `/healthz` comes from `r.health()` in `src/main.sl`. Everything from here on is yours.

## 3. Add a feature

A feature is a folder. Create `src/tunnels/tunnels.sl`:

```slang title=src/tunnels/tunnels.sl
import "http";
import "json";
import "zokor";

pub gc struct Tunnel {
    id: str,
    name: str,
    depth: int,
}

pub gc struct App {
    token: str,
    tunnels: map[str]Tunnel,
    lock: mutex,
}

pub fn new_app(token: str) -> App {
    return App { token: token, tunnels: {}, lock: make_mutex() };
}

gc struct NewTunnel {
    name: str,
    depth: int,
}

fn dig(c: zokor.Ctx[App]) -> http.Response {
    let r: result[NewTunnel, http.Response] = zokor.dto(c);
    guard let body = r else let bad = err_of(r) {
        return bad;
    }

    let v = zokor.checker();
    if len(body.name) == 0 {
        v.note("name", "must not be empty");
    }
    if body.depth < 1 || body.depth > 200 {
        v.note("depth", "must be between 1 and 200");
    }
    if v.failed() {
        return zokor.respond_fields(c.errors, "validation_failed",
                                    v.fields, c.request_id);
    }

    mutex_lock(c.state.lock);
    let id = "t" + to_str(len(c.state.tunnels) + 1);
    let made = Tunnel { id: id, name: body.name, depth: body.depth };
    c.state.tunnels[id] = made;
    mutex_unlock(c.state.lock);
    return zokor.created(json.encode(made), "/tunnels/" + id);
}

fn show(c: zokor.Ctx[App]) -> http.Response {
    mutex_lock(c.state.lock);
    let found = has(c.state.tunnels, c.param("id"));
    let t = Tunnel { id: "", name: "", depth: 0 };
    if found {
        t = c.state.tunnels[c.param("id")];
    }
    mutex_unlock(c.state.lock);
    if !found {
        return zokor.respond(c.errors, "tunnel.not_found", c.request_id);
    }
    return zokor.ok_json(json.encode(t));
}

fn require_token(c: zokor.Ctx[App]) -> opt[http.Response] {
    if c.bearer() != c.state.token {
        return some(zokor.respond(c.errors, "unauthorized", c.request_id));
    }
    return none;
}

pub fn mount(r: zokor.Router[App]) {
    zokor.register(r.errors, "tunnel.not_found", 404, "no such tunnel");
    r.get("/tunnels/:id", show);

    let writes = r.group("/tunnels");
    writes.before(require_token);
    writes.post("/", dig);
}
```

It is one file, in five parts:

- **`App`** is the state every handler shares. Requests run at the same time, so a `lock` protects the map while it is read or changed.
- **`dig`** handles `POST /tunnels`. `zokor.dto` turns the JSON body into a `NewTunnel`. If a field is missing or has the wrong type, `bad` is already the response to send. The checker then tests the *values* and collects every problem.
- **`show`** handles `GET /tunnels/:id`. When there is no such tunnel, it names an error code instead of writing JSON by hand.
- **`require_token`** runs before the write route. Returning `none` means "carry on". Returning `some(response)` stops there.
- **`mount`** is the feature's table of contents: its error codes and its routes.

> [!WARNING]
> Never `return` between `mutex_lock` and `mutex_unlock`: the lock would stay held and the next request would wait forever.

## 4. Connect it

Replace `src/main.sl`:

```slang title=src/main.sl
// Read configuration once, build the state, and serve until SIGTERM.
import "zokor";
import "platform/config" as config;
import "tunnels";

let cfg = zokor.load_config();
let settings = config.settings_from(cfg);
let token = zokor.require(cfg, "API_TOKEN");
let checked = zokor.check(cfg);
guard let _ok = checked else let e = err_of(checked) {
    println(e);
    exit(2);
}

let r = zokor.new_router(tunnels.new_app(token));
r.health();
tunnels.mount(r);

let served = zokor.listen_and_serve_with(r, settings.port, settings.server);
guard let _done = served else {
    exit(1);
}
```

Save, and the watcher reports a problem:

```text
configuration is not usable (read from .env and the environment):
  API_TOKEN is required but not set, got (empty)
```

That is on purpose. A service that is missing a setting should refuse to start, not fail on its first request. Add the setting to `.env`:

```env title=.env
PORT=8080
API_TOKEN=s3cret
```

Then save `src/main.sl` again to restart.

## 5. Try it

Dig a tunnel:

```sh
curl -X POST localhost:8080/tunnels \
  -H 'Authorization: Bearer s3cret' \
  -H 'Content-Type: application/json' \
  -d '{"name":"pantry","depth":12}'
```

```json
{"id":"t1","name":"pantry","depth":12}
```

Leave out the token:

```json
{"error":{"code":"unauthorized","message":"authentication is required","status":401}}
```

Send an empty name and a depth of 900. Both problems come back together:

```json
{
  "error": {
    "code": "validation_failed",
    "message": "some fields are not valid",
    "status": 422,
    "fields": [
      { "field": "name", "reason": "must not be empty" },
      { "field": "depth", "reason": "must be between 1 and 200" }
    ]
  }
}
```

## 6. Test it

Tests live beside the code, in a file ending in `_test.sl`. They send requests straight to the router, so they need no server and no open port.

```slang title=src/tunnels/tunnels_test.sl
import "zokor";

fn service() -> zokor.Router[App] {
    let r = zokor.new_router(new_app("s3cret"));
    mount(r);
    return r;
}

fn test_dig_and_show() {
    let r = service();
    let made = r.serve(zokor.request(zokor.Method.POST, "/tunnels")
        .bearer("s3cret")
        .json_body("{\"name\":\"pantry\",\"depth\":12}")
        .build());
    assert(zokor.resp_status(made) == 201);

    let shown = r.serve(zokor.get_request("/tunnels/t1").build());
    assert(zokor.resp_json(shown).get("name").str_or("") == "pantry");
}

fn test_digging_needs_a_token() {
    let r = service();
    let denied = r.serve(zokor.request(zokor.Method.POST, "/tunnels").build());
    assert(zokor.resp_error_code(denied) == "unauthorized");
}

fn test_every_bad_field_is_named() {
    let r = service();
    let bad = r.serve(zokor.request(zokor.Method.POST, "/tunnels")
        .bearer("s3cret")
        .json_body("{\"name\":\"\",\"depth\":900}")
        .build());
    let fields = zokor.resp_error_fields(bad);
    assert(len(fields) == 2);
    assert(fields[0] == "name");
    assert(fields[1] == "depth");
}
```

```sh
make test
```

```text
ok: 3 passed (686us)
```

## Where to go next

The tunnels disappear when the service stops, because they live in memory. [Postgres](postgres.md) fixes that.

- [Project layout](project-layout.md) shows how a larger service is organised.
- [Routing](routing.md), [Middleware](middleware.md) and [Errors](errors.md) explain what you just used.
- [Authentication](authentication.md) replaces the single token with real users.
