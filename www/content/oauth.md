---
title: Sign in with Google and others
description: Add OAuth 2.0 and OpenID Connect sign-in to zokor with two handlers, for Google, Microsoft, GitHub, Okta, Auth0 or Keycloak accounts.
api: oauth_from_config, oauth_start, oauth_finish, oauth_done, oauth_userinfo
---

Two handlers: one sends the visitor to the provider, the other welcomes them back.

```slang
fn login(c: zokor.Ctx[App]) -> http.Response {
    return zokor.oauth_start(c, c.state.google, c.query("next")) ??
        zokor.text(500, "sign-in is not configured");
}

fn callback(c: zokor.Ctx[App]) -> http.Response {
    let r = zokor.oauth_finish(c, c.state.google);
    guard let login = r else let e = err_of(r) {
        return zokor.text(401, "sign-in failed");      // e.code says why
    }
    // find or create the user by login.subject, then start a session
    let resp = zokor.redirect(303, login.return_to);
    return zokor.oauth_done(resp, c.state.google);
}
```

Build the provider once, at startup:

```slang
let keys = zokor.cookie_keys_from(cfg);            // COOKIE_KEYS
let gr = zokor.oauth_from_config(cfg, "google", keys,
                                 until_of(time.mono() + 10000000000));
guard let google = gr else let e = err_of(gr) { println(e); exit(1); }
```

## Settings

The provider's name becomes part of each setting. For `google`:

| Setting | |
|---|---|
| `OAUTH_GOOGLE_ISSUER` | For OpenID Connect, such as `https://accounts.google.com`. The endpoints and keys are found from it. |
| `OAUTH_GOOGLE_AUTHORIZE_URL`, `OAUTH_GOOGLE_TOKEN_URL` | For plain OAuth 2.0 providers such as GitHub, in place of an issuer |
| `OAUTH_GOOGLE_CLIENT_ID`, `OAUTH_GOOGLE_CLIENT_SECRET` | From the provider. Leave the secret blank for a public client. |
| `OAUTH_GOOGLE_REDIRECT_URL` | Your callback's address |
| `OAUTH_GOOGLE_SCOPES` | Space-separated. With an issuer, the default is `openid email profile`. |
| `OAUTH_GOOGLE_USERINFO_URL` | Optional; read it with `zokor.oauth_userinfo` |

## What you get back

- `login.subject` is the provider's permanent id for this person. Store this one: emails change.
- `login.email` is set only when the provider says it is verified.
- `login.return_to` is where the visitor was heading.

When sign-in fails, `e.code` is a short reason such as `access_denied`, `state_mismatch` or `flow_expired`.

## What is checked for you

- The flow uses PKCE. Its state is sealed in an encrypted cookie for ten minutes, so your service stores nothing between the two requests.
- ID tokens are verified: signature, issuer, audience, expiry and nonce.
- Every address must be `https`, except on `localhost`.

## Beyond the settings

- `zokor.oauth_refresh(o, refresh_token, [])` gets new tokens.
- `zokor.oidc_provider(...)` and `zokor.oauth_provider(...)` build a provider in code, for example one per customer.
- `o.extra` adds parameters to the provider's address, such as `prompt=consent`.
- `o.secret_in_body` is for providers that want the client secret in the request body.

## Not supported yet

The implicit and device flows, `private_key_jwt`, and signing out at the provider.
