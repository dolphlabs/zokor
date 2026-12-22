<p align="center">
  <a href="https://zokor.dolphlabs.com"><img src="assets/zokor.png" alt="The zokor, a round marigold animal with big claws" width="200"></a>
</p>

<h1 align="center">zokor</h1>

<p align="center">
  A backend framework for <a href="https://slang.dolphlabs.com">slang</a>, a compiled language for servers.
</p>

<p align="center">
  <a href="https://zokor.dolphlabs.com"><b>Documentation</b></a> ·
  <a href="https://zokor.dolphlabs.com/guide/first-service"><b>Build your first service</b></a> ·
  <a href="https://zokor.dolphlabs.com/api/"><b>API</b></a>
</p>

<p align="center">
  <a href="https://flossafrica.com/m/xlaez?p=zokor"><img src="https://flossafrica.com/badge.svg" alt="Fund my work on FLOSSAfrica"></a>
</p>

Every service needs routing, settings, error responses, sign-in and limits.
zokor brings them ready-made and already working together, so your code can be
about what your service does.

```slang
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
zokor.listen_and_serve(r, 8080);
```

## Start

You need [slang](https://slang.dolphlabs.com/#install) 0.3.3 or later. Then:

```sh
curl -fsSL https://raw.githubusercontent.com/dolphlabs/zokor_cli/main/install.sh | sh
zokor new burrow
cd burrow && slangc get
cp .env.example .env
zokor watch
```

[The tutorial](https://zokor.dolphlabs.com/guide/first-service) goes on from
here. To add zokor to a project you already have, put this in `slang.project`
and run `slangc get`:

```
pkg zokor git https://github.com/dolphlabs/zokor tag v0.3.3 dir zokor
```

## What is in it

- **Requests:** [routing](https://zokor.dolphlabs.com/guide/routing),
  [middleware](https://zokor.dolphlabs.com/guide/middleware),
  [validation](https://zokor.dolphlabs.com/guide/validation),
  [one error format](https://zokor.dolphlabs.com/guide/errors),
  [uploads](https://zokor.dolphlabs.com/guide/uploads)
- **Users:** [bearer tokens and JWTs](https://zokor.dolphlabs.com/guide/authentication),
  [sessions and passwords](https://zokor.dolphlabs.com/guide/sessions),
  [Google and other sign-in](https://zokor.dolphlabs.com/guide/oauth),
  [rate limits](https://zokor.dolphlabs.com/guide/rate-limits)
- **Data and work:** [Postgres](https://zokor.dolphlabs.com/guide/postgres),
  [migrations](https://zokor.dolphlabs.com/guide/migrations),
  [Redis](https://zokor.dolphlabs.com/guide/redis),
  [background jobs](https://zokor.dolphlabs.com/guide/jobs),
  [mail](https://zokor.dolphlabs.com/guide/mail)
- **Live connections:** [WebSockets](https://zokor.dolphlabs.com/guide/websockets)
  and [Socket.IO](https://zokor.dolphlabs.com/guide/socket-io)
- **Running it:** [checked configuration](https://zokor.dolphlabs.com/guide/configuration),
  [health](https://zokor.dolphlabs.com/guide/health),
  [metrics](https://zokor.dolphlabs.com/guide/metrics),
  [tracing](https://zokor.dolphlabs.com/guide/tracing),
  [OpenAPI](https://zokor.dolphlabs.com/guide/openapi)

Whole services to read and run are in [examples/](examples).

Writing zokor code with an AI agent? Give it
[docs/llms-small.txt](docs/llms-small.txt), one page whose programs all compile
and run, and [docs/api.txt](docs/api.txt), every public name in one file.

## Contributing

[CONTRIBUTING.md](CONTRIBUTING.md) says how to build, test and send a change,
and [todo.md](todo.md) lists what is left. Report security problems privately,
as [SECURITY.md](SECURITY.md) describes. Everyone taking part follows the
[Code of Conduct](CODE_OF_CONDUCT.md).

zokor is [MIT-licensed](LICENSE), by Dolph Tech Limited.
