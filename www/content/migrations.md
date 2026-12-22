---
title: Migrations
description: Change your Postgres schema with numbered SQL files that zokor applies once, in order and in a single transaction, from the CLI or at startup.
api: load_migrations, migrate, migration_limits
---

A migration is a numbered SQL file. zokor applies each one once and remembers it.

```sql title=migrations/001_create_users.sql
create table users (
    id    bigint generated always as identity primary key,
    email text not null unique
);
```

```sh
zokor migrate
```

It reads `DATABASE_URL` and the `migrations` folder. Pass another folder as an argument.

## The rules

- **Names** are a positive number, an underscore and a description: `002_add_orders.sql`. Numbers must be unique.
- **Forward only.** To undo something, write a new migration.
- **Never edit an applied file.** zokor stores a checksum of each and refuses to continue if one has changed or disappeared.
- **All or nothing.** Everything pending runs in one transaction. If the third file fails, the first two are rolled back too.
- **Safe to run twice at once.** A lock makes a second run wait.

A file can hold several statements, comments and functions. It cannot contain `COPY` or its own transaction commands. `CREATE INDEX CONCURRENTLY` cannot run in a transaction, so do that separately.

## At startup

To apply migrations when the service starts:

```slang
let mr = zokor.load_migrations("migrations", zokor.migration_limits());
guard let files = mr else let e = err_of(mr) { println(e); exit(1); }

let done = zokor.migrate(db, files, until_of(time.mono() + 60000000000));
guard let _applied = done else let e = err_of(done) { println(e); exit(1); }
```

## Limits

| Setting | Default |
|---|---|
| `MIGRATION_MAX_FILES` | 1000 |
| `MIGRATION_MAX_FILE_BYTES` | 1 MiB |
| `MIGRATION_MAX_TOTAL_BYTES` | 16 MiB |
| `MIGRATION_TIMEOUT_SECONDS` | 60 |
