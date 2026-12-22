---
title: The zokor command
description: Every zokor command and its options: create projects, add features and routes, check the layout, watch for changes and run migrations.
---

[Install it](install.md#2-install-the-zokor-command) once, then run it from your project's root.

| Command | Does |
|---|---|
| `zokor new <name>` | Creates a small service |
| `zokor newcomp <name>` | Creates the [layered layout](project-layout.md). `--db pg` for Postgres |
| `zokor add feature <name>` | Adds a feature. `--entity <singular>` names its type |
| `zokor add route <feature> <METHOD> <path> <handler>` | Adds a route, with a test |
| `zokor watch` | Runs the service and rebuilds on every save |
| `zokor start` | Builds and runs it once |
| `zokor check` | Checks the layout rules. `--json` for tools |
| `zokor migrate [folder]` | Applies [migrations](migrations.md) |
| `zokor version` | Shows the CLI's version and the zokor version new projects use |

A new project's `Makefile` has shortcuts: `make dev` is `zokor watch`, and `make check` runs the checks, the tests and a build.

## Watching

`zokor watch` builds beside the running server and switches over only when the build works. A typo prints an error and the old version keeps serving.

- Saving during a build starts a fresh one.
- If the service crashes, the watcher waits for your next save.
- Builds are quick and unoptimised. Add `--release` for the real thing.

## Options for start and watch

| Option | |
|---|---|
| `--entry <path>` | The file to build. Default `src/main.sl`, then `main.sl` |
| `--bin <path>` | Where to put the program |
| `--verbose` | Say more |
| `--debounce <ms>` | How long `watch` waits for a burst of saves. Default 50 |
| `-- <arguments>` | Passed to your service, as in `zokor watch -- --port 9000` |

## Pinning zokor

`new` and `newcomp` use the zokor release that the command was built with. To choose another, add `--zokor-tag v0.3.3`, or `--zokor-git <url>` for a fork.
