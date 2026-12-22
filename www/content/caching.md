---
title: Caching and compression
description: Save bandwidth in zokor with ETags and 304 answers, stop people overwriting each other's edits with If-Match, and gzip larger responses.
api: preconditions, with_validators, etag_of, compression
---

## Do not send what they already have

Give each version of a resource a tag. When the client sends the tag back and nothing has changed, the answer is an empty `304`:

```slang
fn get_doc(c: zokor.Ctx[App]) -> http.Response {
    let doc = load(c);
    let tag = zokor.etag_of(to_bytes(to_str(doc.version)));
    if let stop = zokor.preconditions(c, tag, some(doc.updated_at)) {
        return stop;
    }
    let resp = zokor.ok_json(json.encode(doc));
    return zokor.with_validators(resp, tag, some(doc.updated_at));
}
```

## Do not overwrite someone else's edit

Put the same `preconditions` check at the top of the `PUT` handler. A client that sends its tag in `If-Match` gets a `412` if somebody saved a newer version in between. No locks needed.

For something that does not exist yet, pass `""` as the tag. `If-None-Match: *` then means "create it, but never replace it".

## Or let the router do it

```slang
r.etags();
```

This tags every successful `GET` by hashing its body. It is one line and needs no version number, but your handler still does its work every time. For large responses, use a version you already have.

## Compression

```slang
r.compress(zokor.compression());
```

Text and JSON responses of 1 KB or more are gzipped for clients that accept it. `compression()` returns a value with `min_size`, `level` and `types`, if you want other limits.

> [!WARNING]
> Do not compress a page that contains both a secret and text an attacker can choose, such as a CSRF token next to a search term. The compressed size can reveal the secret. This attack is known as BREACH.
