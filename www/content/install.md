---
title: Install
description: Install the slang compiler and the zokor command, check that both work, and learn how to add zokor to a slang project you already have.
---

You need two things: the slang compiler and the `zokor` command.

## 1. Install slang

Follow [slang's install guide](https://slang.dolphlabs.com/#install), then check it:

```sh
slangc --version
```

zokor needs slang 0.3.3 or later. Use 0.4.1 or newer if you can: it fixes a crash that could happen while recovering from a panic.

## 2. Install the zokor command

```sh
curl -fsSL https://raw.githubusercontent.com/dolphlabs/zokor_cli/main/install.sh | sh
```

This builds the latest release with your own `slangc` and puts it at `~/.local/bin/zokor`. It needs `git` and `make`.

```sh
zokor version
```

> [!TIP]
> "Command not found"? Add `~/.local/bin` to your `PATH`, or choose another folder by putting `PREFIX=/usr/local` before `sh`.

To install a particular release, set `ZOKOR_CLI_VERSION=v0.3.1` the same way.

## Without the command

The command creates projects and restarts your server as you edit. The framework itself is an ordinary slang package, so you can add it to any project by hand. Put this line in `slang.project`:

```text title=slang.project
name app
version 0.1.0

pkg zokor git https://github.com/dolphlabs/zokor tag v0.3.3 dir zokor
```

Then fetch it:

```sh
slangc get
```

Now `import "zokor";` works in that project. The `dir zokor` part says the package is a folder inside the repository, so its examples and tests stay out of your build.

## Next

[Build your first service](first-service.md).
