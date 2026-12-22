---
title: Project layout
description: How a zokor project is organised, when to use the small or the layered layout, and what zokor check enforces to keep it that way.
---

There are two starting points. Pick by size, and start small if you are unsure.

| Command | What you get | Good for |
|---|---|---|
| `zokor new billing` | Startup, settings and a health check | Learning, small services |
| `zokor newcomp billing` | The full layered layout with a sample notes API | Services with several features, or several people |

Add `--db pg` to `newcomp` for Postgres. The default keeps data in memory.

## The layered layout

```text
src/main.sl              startup only: settings, state, routes, serve
src/platform/config/     every setting, read once
src/platform/app/        App: the state handlers see as c.state
src/platform/auth/       who the caller is
src/platform/db/         the Postgres pool (--db pg)
src/orders/
  domain/                types and rules, with no I/O
  service/               what the feature does, and what it needs from storage
  store/                 the code that talks to storage
  server/                routes, request bodies, error codes
migrations/              numbered SQL files (--db pg)
```

Each feature is a folder with the same four parts. Imports go one way: `server` uses `service`, and `service` uses `domain`. `store` implements what `service` asks for, and `platform/app` joins them together.

The point is that your rules never depend on a database or a web framework, so you can [test them with fakes](ports-and-fakes.md).

## Grow it a slice at a time

```sh
zokor add feature orders
zokor add route orders POST /:id/cancel cancel_order
```

The first writes all four parts, with tests, and connects them in `main.sl`. The second adds `POST /orders/:id/cancel` behind the feature's authentication. The new handler answers `501` until you write it.

Both need a project made with `newcomp`. They insert code at the `// zokor:` comments, so leave those in place. If a name is already taken, nothing is written.

## Keep it tidy

```sh
zokor check
```

This fails when:

- an import goes the wrong way
- anything outside `store/` or `platform/db` talks to Postgres directly
- `domain` or `service` does I/O
- SQL is built by joining strings
- a setting is read outside `platform/config`
- a package has no tests

Each problem is one line: `file:line: rule: message`. Add `--json` for one JSON object per line.

Two stricter rules are optional. Turn them on in a `zokor.rules` file at the project's root:

```text title=zokor.rules
tenant                  # every public use case takes tenant_id
auth require_session    # every server.sl calls this guard, or says // zokor:public
```
