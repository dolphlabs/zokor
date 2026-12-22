---
title: Socket.IO
description: Serve socket.io-client 3 and 4 from zokor, with events, acknowledgements, namespaces, binary attachments and long polling as a fallback.
api: Router.socketio, sio_route, SioEvent, Socket
---

If your front end already uses `socket.io-client` (version 3 or 4), zokor can answer it directly.

```slang
fn on_chat(app: App, s: zokor.Socket, e: zokor.SioEvent) {
    if e.name == "chat message" {
        app.hub.emit_to_room("lobby", e.namespace, "chat message", e.args_json, s.id);
        if e.ack >= 0 {
            s.ack(e.namespace, e.ack, "[\"delivered\"]");
        }
    }
}

r.socketio("/socket.io/", chat_open, zokor.sio_route(on_chat));
```

`chat_open` is the same kind of function as for a [WebSocket](websockets.md). The client needs no special options:

```js
const socket = io("https://api.example.com");
socket.emit("chat message", "hello", (reply) => console.log(reply));
```

It starts with ordinary HTTP requests and moves to a WebSocket when it can. Your handlers cannot tell the difference.

## Sending

| Call | Does |
|---|---|
| `s.emit(...)` | Sends an event to one client |
| `s.emit_with_ack(...)` | The same, and the reply arrives as an event |
| `hub.emit_all(...)`, `hub.emit_to_room(...)` | Sends to many |
| `s.ack(...)` | Answers a client that asked for a reply |

One hub can hold both kinds of client. `to_room` reaches the plain WebSockets and `emit_to_room` reaches the Socket.IO ones, so a mixed chat calls both.

## Namespaces

`sio_route(on_chat).on_connect(joined).on_disconnect(left)` adds hooks. `joined` returns `ok(true)` to accept a namespace, or `err(message)`, which the client sees as a `connect_error`. Without it, every namespace is accepted.

## Binary data

An event's files arrive in `e.attachments`, up to 16 per event. Send some with `s.emit_binary(...)` or `hub.emit_binary_to_room(...)`.

> [!NOTE]
> While a client is still polling, each batch of events is one HTTP request, limited to 16 KB by default. Raise `MAX_REQUEST_BYTES` if your clients send larger ones.

## Limits

They live in the route's `settings`:

| Field | Default | |
|---|---|---|
| `ping_interval_ms`, `ping_timeout_ms` | 25000, 20000 | How soon a silent client is noticed |
| `max_payload` | 1000000 | The largest message, in bytes |
| `max_polling_sessions` | 10000 | Clients using plain HTTP at once. Past it, new ones get `503`. |
| `max_attachments` | 16 | Files in one event |

```slang
let chat = zokor.sio_route(on_chat);
chat.settings.max_payload = 65536;
```
