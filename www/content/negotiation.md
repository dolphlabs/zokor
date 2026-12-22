---
title: Formats and redirects
description: Offer the same zokor resource as JSON or HTML depending on what the client accepts, and redirect safely, including to other websites.
api: new_negotiator, negotiate, redirect_to, redirect_checked, redirect_rules
---

## One address, several formats

A browser asks for HTML and a program asks for JSON. List what you can offer once, at startup:

```slang
guard let formats = zokor.new_negotiator(["application/json", "text/html"],
    zokor.accept_limits()) else |e| { println(e); exit(1); }
```

Keep `formats` in your `App` and let it choose:

```slang
guard let media = zokor.negotiate(c, c.state.formats) else |bad| { return bad; }

if media == "text/html" {
    return zokor.html(200, page);
}
return zokor.ok_json(body);
```

If the client accepts none of them, `bad` is a `406`. With no `Accept` header, it gets the first format in your list.

## Redirects

```slang
let r = zokor.redirect_to("/orders/123");      // 303: what you want after a form
```

`redirect_to` returns a result, because it checks the destination. Only paths on your own site are allowed. That matters when the address comes from the visitor, such as a `?next=` parameter: without the check, a link to your site could send people to somebody else's.

To allow other sites, say so:

```slang
let rules = zokor.redirect_rules();
rules.allow_external = true;
let moved = zokor.redirect_checked(307, "https://app.example.com/orders", rules);
```

You still decide which hosts are acceptable. For a fixed address that you wrote yourself, `zokor.redirect(status, location)` skips the checks.
