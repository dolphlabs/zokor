---
title: Authentication
description: Identify callers in zokor with JWTs, API keys, opaque bearer tokens or HTTP Basic, and choose the right one for browsers, apps and services.
api: JwtAuth, bearer_claims, sign_token, ApiKeys, TokenStore, basic_matches
---

Authentication answers "who is this?". zokor has a helper for each common way to ask, and leaves the decision about what they may do to you.

| Your callers are | Use |
|---|---|
| People in a browser | [Sessions](sessions.md), or [sign-in with Google and others](oauth.md) |
| A mobile app, or your own front end | Opaque tokens, below |
| Other systems that already issue JWTs | JWTs, below |
| Other companies' servers | API keys, below |

All of them follow the same pattern: keep the keys in your `App`, check them in a [`before`](middleware.md), and attach it to a group.

## Opaque tokens

A random token that your service remembers. You can revoke it at any moment, which makes it the simplest good choice for your own apps.

```slang
gc struct App { tokens: zokor.TokenStore }

let app = App { tokens: zokor.new_token_store(86400000000000) };   // one day

// signing in
let t = c.state.tokens.issue(user.id);

// checking
fn require_user(c: zokor.Ctx[App]) -> opt[http.Response] {
    guard let user = zokor.bearer_subject(c, c.state.tokens) else {
        return some(zokor.respond(c.errors, "unauthorized", c.request_id));
    }
    c.set_local("user", user);
    return none;
}

// signing out
c.state.tokens.revoke(c.bearer());          // this device
c.state.tokens.revoke_subject(user);        // every device
```

`new_token_store` keeps tokens in memory, so they end with the process. With more than one instance, use `zokor.token_store_redis(pool, ttl)`. Only a hash of each token is stored there. If Redis is unreachable, requests are refused, not let through.

## JWTs

```slang
gc struct App { jwt: zokor.JwtAuth }
struct Claims { sub: str, role: str, exp: int }

fn require_user(c: zokor.Ctx[App]) -> opt[http.Response] {
    let r: result[Claims, http.Response] = zokor.bearer_claims(c, c.state.jwt);
    guard let claims = r else let deny = err_of(r) { return some(deny); }
    c.set_local("user_id", claims.sub);
    return none;
}
```

`zokor.jwt_auth_from(cfg)` builds the `JwtAuth` from these settings:

| Setting | Meaning |
|---|---|
| `JWT_SECRETS` | Comma-separated, newest first, at least 32 bytes each |
| `JWT_AUDIENCE`, `JWT_ISSUER` | Checked when set |
| `JWT_LEEWAY` | Seconds of clock difference to allow. Default 30 |

- Tokens are HS256. The signature, algorithm, `exp` (required), `nbf`, audience and issuer are all checked before your claims are decoded.
- Every failure looks the same to the caller: a `401`. For your logs, `zokor.token_problem(token, auth, now)` gives the real reason.
- `zokor.sign_token(claims, auth)` signs with the newest secret, and older listed secrets still verify. You can change secrets without signing anyone out.

## API keys

```env
API_KEYS=billing:a-long-random-key-of-24-bytes,search:another-long-random-key
```

```slang
let keys = zokor.api_keys_from(cfg);

// in a before
guard let client = zokor.api_key_client(c, c.state.keys) else {
    return some(zokor.respond(c.errors, "unauthorized", c.request_id));
}
c.set_local("client", client);     // "billing"
```

The key arrives in `X-Api-Key`. You get back the client's *name*, so you can see who called. Keys must be at least 24 bytes, and only their hashes are kept in memory.

## HTTP Basic

Handy for an internal page that a browser opens:

```slang
guard let creds = zokor.basic_credentials(c) else {
    return some(zokor.basic_denied(c, "admin"));      // the browser asks for a login
}
if !zokor.basic_matches(creds, c.state.user, c.state.password) {
    return some(zokor.basic_denied(c, "admin"));
}
```

> [!NOTE]
> All of these compare secrets in constant time, so response times do not leak how close a guess was.
