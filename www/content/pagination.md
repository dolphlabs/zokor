---
title: Pagination
description: Return long lists a page at a time in zokor with cursors or offsets, one response shape for both, and Link headers for the next page.
api: page_of, offset_page, cursor_page, cursor_parts
---

Two styles, one response shape:

| Style | Request | Best for |
|---|---|---|
| Cursor | `?limit=20&cursor=...` | Long or busy lists. Fast at any depth, with nothing skipped or repeated. |
| Offset | `?limit=20&offset=40` | Short lists, and pages with numbers |

```json
{
  "data": [],
  "page": { "limit": 20, "cursor": "WyIyMDI2...", "next": "WyIyMDI2...", "total": null }
}
```

A `Link` header points to the next page too.

## With a cursor

```slang
fn list_orders(c: zokor.Ctx[App]) -> http.Response {
    let pr = zokor.page_of(c, 20, 100);        // 20 by default, 100 at most
    guard let p = pr else let bad = err_of(pr) { return bad; }

    let after = zokor.cursor_parts(p);         // [] on the first page
    // where (created, id) < ($1, $2)
    // order by created desc, id desc
    // limit p.fetch()
    let rows = load_orders(c, after, p.fetch());
    return zokor.cursor_page(c, p, rows, order_key);
}

fn order_key(o: Order) -> [str] {
    return [o.created, to_str(o.id)];
}
```

- **`order_key`** returns the values you sort by. They become the cursor. End with something unique, such as the id.
- **`p.fetch()`** asks for one row more than the page. If the extra row exists there is another page, and no `COUNT(*)` was needed.

For offsets, finish with `zokor.offset_page(c, p, rows, total)`. The total is optional.

## What is checked

`limit` must be between 1 and your maximum, and `offset` at most 1,000,000. A request cannot use both `offset` and `cursor`. Each problem is a `422` naming the field.

> [!WARNING]
> A cursor is encoded, not encrypted. Do not sort by anything secret, and check that the caller may see the list in the first place.
