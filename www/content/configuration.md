---
title: Configuration
description: Load zokor settings from .env files and the environment, check them all at startup, use dev, test and prod profiles, and keep secrets hidden.
api: load_config, check, require_port, require_one_of, config_from_values
---

Settings are read once, at startup, into a value you hold. Nothing reads the environment while serving.

```slang
let cfg = zokor.load_config();

let port = zokor.require_port(cfg, "PORT");
let dsn  = zokor.require_dsn(cfg, "DATABASE_URL");
let from = zokor.require_email(cfg, "ALERT_FROM");
let mode = zokor.require_one_of(cfg, "MODE", ["dev", "prod"]);

let ready = zokor.check(cfg);
guard let _ok = ready else let e = err_of(ready) {
    println(e);
    exit(1);
}
```

`require_*` does not stop at the first problem. It makes a note, and `check` reports everything together:

```text
configuration is not usable (read from .env and the environment):
  PORT must be a TCP port (1-65535), got '0'
  DATABASE_URL is required but not set, got (empty)
  ALERT_FROM must be an email address, got 'ops@'
  MODE must be one of: dev, prod, got 'staging'
```

Values whose names look secret, such as `*_TOKEN`, `*_PASSWORD`, `*_KEY` or `*_URL`, are shown as `(24 characters, hidden)`, because this text usually ends up in a log.

## Where values come from

Later sources win:

1. `.env`
2. `.env.<profile>`, if it exists
3. the environment, including empty values

The profile is `dev`, `test` or `prod`. Set it with `ZOKOR_PROFILE`; the default is `dev`. `cfg.profile` says which one was used and `cfg.sources` lists the files that were tried.

| Call | Reads |
|---|---|
| `load_config()` | the files above, then the environment |
| `load_config_profile("test")` | the same, with the profile chosen in code |
| `load_config_from("/etc/app/env")` | one file, then the environment |
| `load_config_with(options)` | the same as `load_config()`, from another folder or with another size limit |
| `config_from_values(map)` | only the values you pass: ideal for tests |

A missing file is fine. A file that cannot be read, or is over 1 MiB, is reported by `check`.

The options come from `zokor.config_load()`, with `profile`, `directory` and `max_file_bytes`.

## Checks

| Kind | Functions |
|---|---|
| Any text | `require`, `require_min_len`, `require_max_len`, `require_one_of` |
| Numbers | `require_int`, `require_range`, `require_port`, `require_float` |
| Others | `require_bool`, `require_duration`, `require_uuid` |
| Addresses | `require_email`, `require_url`, `require_dsn`, `require_host`, `require_ipv4` |
| Optional, with a fallback | `str_or`, `int_or`, `bool_or`, `duration_or` |
| Optional, but valid if set | `optional_url`, `optional_one_of`, `optional_dsn` |

Durations are written like `30s` and arrive as nanoseconds.

> [!TIP]
> Pass settings to handlers through your `App`. A handler that reads the environment itself is hard to test and can change behaviour without a deploy.

zokor's own settings, such as timeouts and log levels, are listed in [All settings](settings.md).
