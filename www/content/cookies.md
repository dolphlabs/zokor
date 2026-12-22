---
title: Cookies
description: Read and set cookies in zokor with safe defaults, sign them so they cannot be changed, and rotate signing keys without signing people out.
api: new_cookie, set_cookie, clear_cookie, signed_cookie, signed_value
---

For signing people in, use [sessions](sessions.md), which manage their own cookie. This page is for everything else.

```slang
let theme = c.cookie("theme");                  // "" when not sent

let ck = zokor.new_cookie("theme", "dark");
ck.max_age = 2592000;                           // 30 days, in seconds
return zokor.set_cookie(resp, ck) ?? resp;
```

A new cookie is `HttpOnly`, `Secure`, `SameSite=Lax` and limited to your host. Without a `max_age`, it lasts until the browser closes.

`set_cookie` returns an error for a cookie that browsers would drop or that could be abused, such as a value containing `;`. To delete one, use `zokor.clear_cookie(resp, name, path, domain)`.

## Signed cookies

Visitors can edit their cookies. A signature lets you notice:

```slang
let keys = zokor.cookie_keys_from(cfg);         // COOKIE_KEYS=newest,older

let ck = zokor.signed_cookie("uid", "42", keys);
let uid = zokor.signed_value(c, "uid", keys);   // none when missing or changed
```

Keys must be at least 32 bytes. To change them, put the new key first and keep the old one until the cookies it signed have expired.

> [!WARNING]
> Signed does not mean secret. Visitors can still *read* the value.
