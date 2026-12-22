---
title: Health checks
description: Tell Kubernetes or a load balancer when a zokor service is alive and when it is ready for traffic, with checks for each dependency.
api: Router.health, Router.ready_check, Router.ready_timeout, Router.health_at
---

```slang
r.health();
r.ready_check("db", db_ready);

fn db_ready(s: App) -> result[int, str] {
    let q = s.db.query("select 1");
    guard let _rows = q else let e = err_of(q) { return err(to_str(e)); }
    return ok(0);
}
```

That adds two addresses, answering two different questions:

| Address | Question | If it fails |
|---|---|---|
| `/healthz` | Is the process alive? | Restart it |
| `/readyz` | Can it do useful work now? | Send traffic elsewhere |

`/healthz` never looks at the database. If it did, a database outage would restart every copy of your service and make things worse.

`/readyz` runs every check at once:

```json
{"status":"ok","checks":{"db":"ok"}}
```

If one does not pass, the answer is `503`, with `failing` or `timeout` beside its name. It also answers `503` as soon as shutdown begins.

## Good to know

- All checks together get 0.9 seconds, just under Kubernetes' usual one-second limit. Change it with `r.ready_timeout(ns)`.
- A check that crashes counts as failed. A check that hangs is not started again until it finishes.
- The reason goes to the log, never into the response, because database errors can name hosts and users.
- Your [middleware](middleware.md) does not run here, so authentication cannot break a probe.
- For other paths, use `r.health_at("/live", "/ready")`.
