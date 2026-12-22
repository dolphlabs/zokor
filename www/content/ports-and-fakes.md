---
title: Ports and fakes
description: Keep business rules apart from databases and outside services in zokor, so you can test them quickly and swap what is behind them.
---

Your rules should not need a running database to be tested. Describe what they need as a struct of functions, and pass in the real thing or a stand-in.

```slang
pub gc struct StockPort[C] {
    context: C,
    lookup: fn(C, str, str) -> result[opt[Stock], str],
}
```

This is a **port**: "I need something that can look up stock." Your service calls `port.lookup(port.context, tenant, sku)` and does not know what answers.

- The real **adapter** is a function that queries Postgres.
- The **fake** is a function that returns whatever the test needs.

`context` is there because slang has no closures. Whatever the function needs, such as a pool or a list of canned answers, travels in it.

## Who imports whom

1. The service defines the port. It imports neither Postgres nor HTTP.
2. The adapter imports the port's definition and implements it.
3. `main.sl` imports both and connects them.

`zokor newcomp` sets this up for you, and `zokor check` keeps it that way. See [Project layout](project-layout.md).

## Fakes stay out of production

Put fakes in a file ending in `_test.sl`. The compiler leaves those files out of your service.

A good fake can answer all three ways: found, not found, and broken. The `lookup` type keeps "not found" (`ok` with none) apart from "broken" (`err`), so your handler can answer `404` for one and `503` for the other.

## A complete example

[Ports and fakes](/examples/ports) is a small stock service with its adapter and routes.
