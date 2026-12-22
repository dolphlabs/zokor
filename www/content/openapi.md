---
title: OpenAPI
description: Generate an OpenAPI 3.1 document from your zokor routes, describe requests and responses, and catch mistakes when the service starts.
api: new_openapi, openapi_document, api_operation, api_parameter, api_response
---

An OpenAPI document describes your API for other tools: documentation pages, client generators and testers. zokor knows your routes, and you describe the data.

```slang
let api = zokor.new_openapi("Users API", "1.0.0");

api.schema("User", "{\"type\":\"object\",\"properties\":{\"id\":{\"type\":\"integer\"}},\"required\":[\"id\"]}");

let op = zokor.api_operation(zokor.Method.GET, "/users/:id");
op.operation_id = "getUser";
push(op.parameters, zokor.api_parameter("id", "path", "integer"));
push(op.responses, zokor.api_response(200, "User"));
push(op.errors, "not_found");
api.operation(op);

let doc = zokor.openapi_document(r.routes_list(), r.errors, api);
```

`doc` is a result: the finished JSON, or every mistake at once, such as an unknown schema or a description of a route that does not exist.

zokor does not publish it for you. Serve it from a route, or save it during your build.

## Good to know

- `/users/:id` becomes `/users/{id}`.
- Routes you have not described still appear, marked as undeclared. Nothing is guessed.
- Your error codes and messages are included.
- To describe the default error shape, register `zokor.api_default_error_schema()` under a name and set `api.error_schema` to that name.
- Hide a route with `api.omit(method, pattern)`. Wildcard and `CONNECT` routes must be hidden, because OpenAPI cannot describe them.
- Authentication is not worked out from your middleware. Add security schemes to the JSON yourself.
