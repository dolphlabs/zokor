---
title: Validation and JSON
description: Decode JSON bodies into slang structs, check their values, report every bad field at once, and read or build JSON with no declared shape.
api: dto, checker, Json, decode_failed, snake_keys, jobj
---

Checking a request body takes two steps: is it the right *shape*, and are the *values* acceptable?

## The shape

Declare a struct and let `dto` fill it:

```slang
gc struct CreateOrg {
    name: str,
    plan: str,
    seats: i32,
    website: opt[str],
}

fn create_org(c: zokor.Ctx[App]) -> http.Response {
    let r: result[CreateOrg, http.Response] = zokor.dto(c);
    guard let org = r else let bad = err_of(r) { return bad; }
    // org.name, org.seats ...
}
```

- A missing field is an error, never a silent zero. Use `opt` for a field that may be left out.
- JSON's `camelCase` keys fill `snake_case` fields. There are no tags to write.
- When it fails, `bad` is the finished `422`, naming the field:

```json
{"error":{"code":"validation_failed","message":"some fields are not valid","status":422,
          "fields":[{"field":"seats","reason":"expected a number, got a string"}]}}
```

## The values

A `checker` collects every problem, so a client can fix a form in one go:

```slang
let v = zokor.checker();
if len(org.name) == 0 { v.note("name", "must not be empty"); }
if org.seats < 1 || org.seats > 500 { v.note("seats", "must be between 1 and 500"); }

if v.failed() {
    return zokor.respond_fields(c.errors, "validation_failed", v.fields, c.request_id);
}
```

## Both at once

The checker can also read directly from JSON, with common rules built in:

```slang
let jr = c.json_body();
guard let body = jr else let e = err_of(jr) {
    return zokor.respond_with(c.errors, e.code, e.detail, c.request_id);
}

let v = zokor.checker();
let name  = v.req_str(body, "name", 1, 80);
let email = v.req_email(body, "email");
let role  = v.req_one_of(body, "role", ["admin", "member"]);
let age   = v.opt_int(body, "age", 0, 150, 0);
```

There are also `req_int`, `req_bool`, `req_url`, `req_uuid`, `req_strs`, `req_obj` and `opt_str`. For a nested object, `under("address", inner)` reports its fields as `address.city`.

## JSON you did not design

A webhook's body belongs to somebody else. Walk it without declaring anything:

```slang
body.get("type").str_or("unknown");
body.path("data.customer.address.city").str_or("nowhere");
body.path("data.items.0.sku").str_or("none");
body.path("data.items").size();
body.has_key("note");      // true even when it is null
```

A missing key gives null instead of an error, so you can follow a long path and set a fallback once, at the end.

Large numbers keep the text they arrived with, so a 64-bit id survives. The parser refuses what the JSON standard refuses, and anything nested more than 64 levels deep.
