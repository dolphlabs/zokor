---
title: WebSockets
description: Hold live connections in zokor with WebSocket routes, rooms, broadcasting and safe defaults for slow, silent or crashed clients.
api: Router.websocket, ws_route, ws_allowing, Hub, Socket
---

A WebSocket stays open, so your service can send a message whenever it likes. A route needs two functions: one to accept the connection, one for each message.

```slang
fn chat_open(c: zokor.Ctx[App]) -> http.Response {
    if c.local("user") == "" {                    // set by your auth before
        return zokor.respond(c.errors, "unauthorized", c.request_id);
    }
    let s = c.socket();
    s.set_local("user", c.local("user"));
    c.state.hub.join_room(s, "lobby");
    return c.accept_ws();
}

fn chat_message(app: App, s: zokor.Socket, m: zokor.Message) {
    app.hub.to_room("lobby", s.local("user") + ": " + m.text, s.id);
}

r.websocket("/chat", chat_open,
            zokor.ws_route(zokor.ws_allowing(["chat"]), chat_message));
```

Opening a connection is an ordinary request. It passes through your [middleware](middleware.md), so authentication and rate limits work as usual. `c.accept_ws()` accepts it; any other response refuses.

To know when somebody leaves, add `.on_close(chat_left)`. It runs once, however the connection ended.

## Sending

From any handler, job or task:

| Call | Reaches |
|---|---|
| `s.send_text(text)`, `s.send_binary(data)` | one client |
| `hub.to_room(room, text, except_id)` | everyone in a room but one |
| `hub.broadcast(...)` | everyone in the hub |

Sending never waits: the message joins a queue and is written by the connection's own task. A `Hub` lives in your `App`, and a socket leaves its rooms by itself when it closes.

## When things go wrong

| Situation | What zokor does |
|---|---|
| A client stops reading | Closes it once 256 messages are waiting |
| A client vanishes silently | Pings after 25 seconds of silence, and closes after 20 more |
| Your handler crashes | Closes that connection. The others carry on. |
| The service is shutting down | Closes every socket politely, so clients reconnect elsewhere |
| A message is over 8 MB, or one frame is over 1 MB | Closes that connection |

To change a number, set it on the rules before you add the route:

```slang
let rules = zokor.ws_allowing(["chat"]);
rules.max_message_bytes = 65536;
r.websocket("/chat", chat_open, zokor.ws_route(rules, chat_message));
```

The others are `max_frame_bytes`, `max_queue`, `ping_interval` and `pong_timeout`. Over HTTPS the same route serves `wss://`.

## Several instances

A hub knows only its own instance's sockets. Connect hubs through Redis:

```slang
hub.share(redis_url, "chat");
```

Every send now reaches every instance. Delivery is at most once: an instance that loses Redis for a moment misses what was sent meanwhile, and `hub.relay_losses()` counts it. `room_size` and `count` still describe one instance.

> [!WARNING]
> Anyone who can publish to that Redis channel can message your users.

## Try it

The [chat example](/examples/chat) is a complete service.
