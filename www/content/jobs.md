---
title: Background jobs
description: Run scheduled and queued work in zokor with time zones, retries and an optional Postgres queue that survives restarts and runs on any instance.
api: new_jobs, jobs_schema, enqueue_tx, JobCtx
---

Some work should not make a visitor wait, such as sending an email. Some should happen every morning. Both are jobs.

```slang
fn send_welcome(j: zokor.JobCtx[App]) -> result[int, str] {
    // j.payload, j.state, j.attempt, j.deadline
    return ok(0);
}

let jobs = zokor.new_jobs(app);
jobs.zone = timez.load_zone("Europe/Berlin") ?? timez.utc_zone();

jobs.every("digest", "0 9 * * MON-FRI", send_digest, 60 * timez.SECOND);
jobs.handle("welcome_email", send_welcome, 5);      // up to 5 attempts
jobs.start();
```

Then, from a handler:

```slang
jobs.enqueue("welcome_email", to_str(user.id), timez.now());
```

Call `jobs.start()` before the server starts. Jobs stop on their own when the service shuts down.

## Scheduled work

`every` takes a name, a five-field cron schedule, a function and a time limit.

- The schedule follows the clocks in `jobs.zone`, so 09:00 stays 09:00 when daylight saving changes.
- If a run is still going when the next is due, that turn is skipped with a warning.
- Turns missed while the service was down are not made up later.

## Queued work

If a job returns `err` or crashes, it is retried after 1 second, then 2, then 4, up to an hour apart, until its attempts run out.

> [!WARNING]
> By default the queue is in memory, so queued jobs are lost when the process stops. For anything that matters, make it durable.

## A queue that survives restarts

Put the SQL from `zokor.jobs_schema()` in a [migration](migrations.md), then:

```slang
let dr = jobs.durable(db);
guard let _d = dr else let e = err_of(dr) { println(e); exit(1); }
jobs.start();
```

The queue is now a Postgres table shared by every instance. Each job goes to one worker, and each scheduled turn runs once overall.

You can also queue a job inside a transaction, so that it exists only if the change it belongs to was saved:

```slang
fn create_user(conn: pg.Conn, u: NewUser) -> result[int, str] {
    // insert the user with conn
    return zokor.enqueue_tx(conn, "welcome_email", u.email, timez.now(), u.deadline);
}
```

### Make jobs safe to repeat

A durable job runs **at least** once. If a worker dies halfway, another one starts the job again. Use `j.job_id`, which stays the same across attempts, to avoid doing something twice.

### When attempts run out

The row stays, with `dead_at` and `last_error` filled in. `jobs.dead(deadline)` counts these. To try one again:

```sql
update zokor_jobs set dead_at = null, attempt = 0, run_at = now() where id = $1;
```

| Setting on `jobs` | Default | |
|---|---|---|
| `max_running` | 16 | Runs at the same time |
| `poll_every` | 1 s | How often the table is checked |
| `store_timeout` | 5 s | Limit on each call to the table |

## Testing

Give jobs a fixed clock with `jobs.clock = timez.fixed_clock(start)`, move time with `jobs.tick(instant)`, and wait with `jobs.wait_runs(timeout)`. No sleeping.
