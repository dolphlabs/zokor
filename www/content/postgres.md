---
title: Postgres
description: Query Postgres from zokor into your own structs, run transactions that roll back safely, and turn database errors into clear responses.
api: pg_from_config, query_all, query_one, transaction, db_failure
---

zokor uses slang's own `pg` driver and adds the parts every service writes on top of it.

## Connect

```slang
let pr = zokor.pg_from_config(cfg);      // DATABASE_URL, DB_POOL_SIZE
guard let db = pr else let e = err_of(pr) { println(e); exit(1); }
```

This gives you a pool of 10 connections by default. Keep it in your `App`.

## Query

```slang
struct User { id: int, email: str, name: opt[str] }

fn list_users(c: zokor.Ctx[App]) -> http.Response {
    let r: result[[User], str] = zokor.query_all(c.state.db,
        "select id, email, name from users where org = $1",
        [pg.arg_int(c.param_int("org", 0))], c.deadline());
    guard let users = r else let e = err_of(r) {
        return zokor.db_failure(c.errors, e, c.request_id);
    }
    return zokor.ok_json(json.encode(users));
}
```

`query_all` returns every row. `query_one` returns the first, or none. The last argument is when to give up; [`c.deadline()`](server.md#request-deadlines) uses the request's own time limit.

> [!WARNING]
> Always pass values as `$1`, `$2` and so on. Never join them into the SQL. That is what stops SQL injection.

## How columns become fields

Columns fill the struct field with the same name:

| Postgres | slang |
|---|---|
| integers, floats, numeric | a number |
| boolean | `bool` |
| text, uuid | `str` |
| `json`, `jsonb` | a nested struct |
| `timestamptz`, `timestamp` | `timez.Time`, or `str` in RFC 3339 form |
| `bytea` | `bytes` |
| NULL | none, so make that field an `opt` |

Extra columns are ignored. A field with no matching column must be an `opt`; otherwise the error names it.

## Transactions

```slang
fn move_stock(conn: pg.Conn, m: Move) -> result[int, str] {
    // several queries using conn
    return ok(0);
}

let r = zokor.transaction(c.state.db, move, move_stock, c.deadline());
```

It commits when the function returns `ok`. An `err` or a crash rolls everything back, and the connection always returns to the pool. slang has no closures, so whatever the function needs travels in the second argument. Inside it, use `zokor.conn_query_all`.

## When a query fails

`db_failure` picks a sensible answer from the database's error code:

| What happened | Response |
|---|---|
| Duplicate value | `409 already_exists` |
| Broken reference to another row | `409 conflict` |
| Missing or unacceptable value | `422` |
| Deadlock or timeout | `503` |
| Anything else | `500` |

The database's own message names tables and values, so it never reaches the client. To handle duplicates yourself, use `zokor.is_unique_violation(e)`.

## Next

Create your tables with [migrations](migrations.md).
