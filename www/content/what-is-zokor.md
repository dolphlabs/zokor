---
title: What zokor is
description: What zokor does, who it is for, how it relates to the slang language, and the handful of ideas you need before writing your first service.
---

zokor is a framework for building backend services: the programs that sit behind an app or a website, answer HTTP requests, talk to a database and send the emails.

Every backend needs the same plumbing. Something has to match URLs to code, check who is asking, reject bad input, read settings, and shut down cleanly. zokor gives you that plumbing, already connected, so the code you write is about what your service *does*.

> [!NOTE]
> A zokor is a small burrowing animal with enormous claws. It spends its life building well-organised tunnels underground, where nobody sees them. That is the job here too.

## And slang?

[slang](https://slang.dolphlabs.com) is the language you write zokor services in. It is compiled and statically typed, and it is made for servers. If you have read Go, Rust or TypeScript, you can follow it.

Four things look different at first:

| In slang | What it means |
|---|---|
| `result[T, E]` and `opt[T]` | A function that can fail, or find nothing, says so in its type. There are no exceptions to catch. |
| `guard let x = r else { ... }` | Take the good value out, or leave the function. You will see this in almost every handler. |
| `gc struct` | A struct that is shared by reference. Your app's state is one of these. |
| No closures | A function cannot capture variables around it. What a handler needs reaches it through its context, `c`. |

That last one shapes zokor more than anything else, and it is why every handler takes exactly one argument.

## A whole service

```slang runs title=main.sl
import "http";
import "zokor";

gc struct App {
    greeting: str,
}

fn hello(c: zokor.Ctx[App]) -> http.Response {
    return zokor.text(200, c.state.greeting + ", " + c.param("name"));
}

let r = zokor.new_router(App { greeting: "hello" });
r.get("/hello/:name", hello);

let resp = r.serve(zokor.get_request("/hello/ada").build());
assert(zokor.resp_text(resp) == "hello, ada");
```

1. **`App`** is your state: whatever your handlers share, such as a database pool or a set of keys. You define it.
2. **`hello`** is a handler. It receives a context and returns a response.
3. **The router** connects a method and a path to a handler.
4. The last two lines send a request straight to the router, with no network. That is also how you [write tests](testing.md). To accept real traffic, you call `zokor.listen_and_serve(r, 8080)` instead.

## Three opinions

zokor is flexible about most things and firm about three, because these are what drift apart when every service invents its own.

- **One error shape.** Every failure, from a mistyped URL to a crashed handler, reaches the client as the same JSON object. See [Errors](errors.md).
- **One place settings are read.** Configuration is loaded and checked once, at startup. If six settings are wrong, you hear about all six. See [Configuration](configuration.md).
- **One router.** Paths, permissions and limits are declared in one place, so you can read a service from the top. See [Routing](routing.md).

## Is it for you?

zokor fits when you want a compiled service with one file to deploy, and you would rather have sessions, jobs, rate limits and metrics that already work together than choose a library for each.

It is young. slang has not reached 1.0, the community is small, and there is no MongoDB adapter yet. Linux on x86_64 and arm64 is tested on every change. macOS works for development, but its automated tests are switched off for now.

## Next

[Install zokor](install.md), then [build your first service](first-service.md).
