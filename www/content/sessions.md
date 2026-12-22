---
title: Sessions and passwords
description: Sign people in from a browser with zokor: server-side sessions, safe cookies, CSRF protection, Argon2id passwords and hashes from old systems.
api: session_start, session_require, session_end, csrf_guard, hash_password, check_password
---

A browser login has three parts: check the password, start a session, and protect the forms.

## Signing in

```slang
fn login(c: zokor.Ctx[App]) -> http.Response {
    // read email and password from the body, then look the user up
    guard let user = found else {
        zokor.password_decoy(password);      // take as long as a real check
        return zokor.respond(c.errors, "invalid_credentials", c.request_id);
    }

    let cr = zokor.check_password(password, user.password_hash);
    guard let right = cr else {
        return zokor.respond(c.errors, "internal", c.request_id);
    }
    if !right {
        return zokor.respond(c.errors, "invalid_credentials", c.request_id);
    }

    let sr = zokor.session_start(c, c.state.sessions, to_str(user.id));
    guard let s = sr else {
        return zokor.respond(c.errors, "unavailable", c.request_id);
    }
    let resp = zokor.no_content();
    return zokor.session_cookie(resp, c.state.sessions, s) ?? resp;
}
```

`password_decoy` matters. Without it, an unknown email answers faster than a wrong password, and that tells an attacker which emails have accounts.

## Using the session

```slang
fn me(c: zokor.Ctx[App]) -> http.Response {
    let r = zokor.session_require(c, c.state.sessions);
    guard let s = r else let denied = err_of(r) { return denied; }
    return zokor.ok_json(zokor.jobj().set_str("user", s.subject).render());
}
```

To sign out, `zokor.session_end(c, sessions, resp)` ends this session and clears the cookie. `sessions.end_all(subject)` ends every device: use it after a password change.

## Where sessions live

| Store | For |
|---|---|
| `zokor.sessions_in_memory()` | One instance. Sessions end with the process. |
| `zokor.sessions_redis(pool)` | Several instances |

- The cookie holds a random token. The store keeps only its hash, so a leaked backup contains no usable login.
- A session ends after 2 hours without a request (`idle_ttl`), or 24 hours after signing in (`absolute_ttl`).
- Signing in always issues a new token. Call `session_start` again whenever someone's privileges change.
- If the store is down, `session_require` answers `503`. It never lets the request through.

> [!TIP]
> The cookie is `Secure`, so browsers will not send it over plain `http`. In development, set `sessions.cookie.name = "sid"` and `sessions.cookie.secure = false`.

`s.get`, `s.set` and `s.remove` hold small values, saved with `sessions.save(s)`. When two requests save at once, the last one wins, so keep real data in your database.

## Protecting forms (CSRF)

Browsers attach cookies to a request no matter which site caused it. Any service that signs people in with cookies needs this guard:

```slang
let app = App { csrf: zokor.csrf_guard([]), sessions: sessions };

fn csrf(c: zokor.Ctx[App]) -> opt[http.Response] {
    return zokor.csrf_check(c, c.state.csrf);
}
r.before(csrf);
```

Your pages do not change. The guard reads the headers browsers already send and refuses writes that come from another site with a `403`. Programs that are not browsers keep working.

If your front end is on another origin, or a proxy rewrites `Host`, list the public origin: `zokor.csrf_guard(["https://app.example.com"])`, or `CSRF_TRUSTED_ORIGINS` with `zokor.csrf_guard_from(cfg)`.

## Storing passwords

```slang
let hash = zokor.hash_password(password);       // result: store the text
```

Hashes are Argon2id. After a successful login, `zokor.password_needs_rehash(stored)` says whether to store a fresh one.

> [!WARNING]
> Argon2id needs OpenSSL 3.2 or newer. Ubuntu 24.04 ships 3.0, where these calls return an error. Call `hash_password` once at startup so you find out on day one.

### Users from an older system

`check_password` also reads bcrypt hashes (Rails, Laravel) and Django's PBKDF2 and scrypt. Import them unchanged. `password_needs_rehash` is always true for these, so if you store a new hash after each successful login, the old ones disappear as people come back.
