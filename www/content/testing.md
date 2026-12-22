---
title: Testing
description: Test zokor services by sending requests straight to the router: build requests, read responses and errors, and avoid sleeps and open ports.
api: request, get_request, resp_status, resp_json, resp_error_code, resp_error_fields
---

A zokor test sends a request to the router and looks at the answer. There is no server to start and no port to choose, so tests are fast and can run anywhere.

```slang
fn test_create_order() {
    let r = service();     // your own function: builds the router

    let resp = r.serve(zokor.request(zokor.Method.POST, "/orders")
        .bearer("token")
        .json_body("{\"item\":\"shovel\"}")
        .build());

    assert(zokor.resp_status(resp) == 201);
    assert(zokor.resp_json(resp).get("item").str_or("") == "shovel");
}
```

Put it in a file ending in `_test.sl` beside the code it tests, in a function starting with `test_`. Then:

```sh
make test                              # the whole project
slangc test src/orders                 # one package
slangc test src/orders --run create    # tests whose name contains "create"
```

`_test.sl` files are never part of your built service.

## Building a request

`zokor.request(method, path)` or `zokor.get_request(path)`, then any of these, then `.build()`:

| Method | Adds |
|---|---|
| `.header(name, value)` | a header |
| `.bearer(token)`, `.basic(user, password)` | credentials |
| `.json_body(text)` | a JSON body and its content type |
| `.body_str(text)`, `.content_type(type)` | any other body |
| `.multipart(boundary, fields, files)` | a form, with files made by `zokor.upload_part` |

## Reading the answer

| Function | Gives |
|---|---|
| `zokor.resp_status(resp)` | the status |
| `zokor.resp_text(resp)` | the body |
| `zokor.resp_json(resp)` | the body, ready to walk |
| `zokor.resp_header(resp, name)` | one header |
| `zokor.resp_error_code(resp)` | the error's code |
| `zokor.resp_error_fields(resp)` | the names of the bad fields |

## Time and dependencies

- **Time.** Parts that depend on the clock let you supply it. The rate limiter has `take_at(key, now)`, and jobs accept a fixed clock. A test should never need to sleep.
- **Settings.** `zokor.config_from_values(map)` builds a configuration without touching the environment.
- **Databases and other services.** Replace them with [fakes](ports-and-fakes.md).

> [!TIP]
> Before trusting a new test, break the code it covers and check that it fails.
