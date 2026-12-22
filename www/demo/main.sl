// The service behind the homepage's two demos. `make demo` runs it and saves
// what it prints as recorded.json, so the site shows zokor's own answers
// rather than ones somebody typed. The service part is shown on the page.
import "http";
import "../../zokor" as zokor;

gc struct App {
    token: str,
    trace: [str],
}

// <service>
gc struct NewOrder {
    item: str,
    qty: i32,
}

fn require_token(c: zokor.Ctx[App]) -> opt[http.Response] {
    push(c.state.trace, "before");
    if c.bearer() != c.state.token {
        return some(zokor.respond(c.errors, "unauthorized", c.request_id));
    }
    return none;
}

fn create_order(c: zokor.Ctx[App]) -> http.Response {
    push(c.state.trace, "handler");
    let r: result[NewOrder, http.Response] = zokor.dto(c);
    guard let order = r else let bad = err_of(r) { return bad; }

    let v = zokor.checker();
    if len(order.item) == 0 { v.note("item", "must not be empty"); }
    if order.qty < 1 { v.note("qty", "must be at least 1"); }
    if v.failed() {
        return zokor.respond_fields(c.errors, "validation_failed",
                                    v.fields, c.request_id);
    }
    return zokor.created(zokor.jobj().set_str("id", "ord_1")
        .set_str("item", order.item).set_int("qty", order.qty as int)
        .render(), "/orders/ord_1");
}

fn stamp(c: zokor.Ctx[App], resp: http.Response) -> http.Response {
    push(c.state.trace, "after");
    return zokor.with_header(resp, "x-served-by", "burrow-1");
}
// </service>

fn record(r: zokor.Router[App], name: str, path: str, token: str, body: str) -> zokor.Json {
    r.state.trace = [];
    let b = zokor.request(zokor.Method.POST, path).header("X-Request-Id", "req-42");
    if len(token) > 0 { b = b.bearer(token); }
    let resp = r.serve(b.json_body(body).build());
    let trace = zokor.jarr();
    for t in r.state.trace { trace = trace.add_str(t); }
    return zokor.jobj().set_str("name", name).set_str("path", path)
        .set_str("token", token).set_str("sent", body)
        .set_int("status", zokor.resp_status(resp) as int)
        .set_str("served_by", zokor.resp_header(resp, "x-served-by"))
        .set("trace", trace).set_str("body", zokor.resp_text(resp));
}

let r = zokor.new_router(App { token: "s3cret", trace: [] });
r.after(stamp);
let api = r.group("/api");
api.before(require_token);
api.post("/orders", create_order);

let good = "{\"item\":\"shovel\",\"qty\":2}";
let cases = zokor.jarr()
    .add(record(r, "good", "/api/orders", "s3cret", good))
    .add(record(r, "no-token", "/api/orders", "", good))
    .add(record(r, "bad-values", "/api/orders", "s3cret", "{\"item\":\"\",\"qty\":0}"))
    .add(record(r, "wrong-type", "/api/orders", "s3cret", "{\"item\":\"shovel\",\"qty\":\"two\"}"))
    .add(record(r, "no-route", "/api/oders", "s3cret", good));

// Four settings, all wrong at once: the report the config demo is cut from.
let bad: map[str]str = {"PORT": "0", "ALERT_FROM": "ops@", "MODE": "staging"};
let cfg = zokor.config_from_values(bad);
let _p = zokor.require_port(cfg, "PORT");
let _d = zokor.require_dsn(cfg, "DATABASE_URL");
let _e = zokor.require_email(cfg, "ALERT_FROM");
let _m = zokor.require_one_of(cfg, "MODE", ["dev", "prod"]);
let checked = zokor.check(cfg);
guard let _ok = checked else let e = err_of(checked) {
    println(zokor.jobj().set("requests", cases).set_str("config", e).render());
    exit(0);
}
println("the configuration demo reported nothing");
exit(1);
