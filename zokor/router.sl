// The router: a request goes in, a response comes out, and the
// application's own state comes with it.
//
// `Router[S]` is generic over S, the application's state, because a
// framework cannot know what a service needs to answer a request -- a
// database pool, its configuration, its services. Without that, the
// only way to reach them from a handler is to pass each as a separate
// parameter: a real control plane ended up with a twelve-parameter
// `dispatch`, widened again by every new service. Here it is one value,
// declared by the application, reaching every handler through `Ctx[S]`.
//
// Matching is done on segments, split once per request, against
// patterns split once at registration. No regular expressions, no
// per-request compilation, and a literal segment costs a comparison.

import "http";
import "internal/path";
import "strings";
import "json";
import "builder";
import "context";
import "time";

// The HTTP methods, as a closed set. A service names `zokor.Method.GET`,
// not "GET": a typo is then a compile error rather than a route that
// silently never matches, and `r.handle(m, ...)` takes a value the
// compiler has already checked. The variant names are exactly the
// tokens on the wire, so `to_str` and `from_str` are the conversion.
pub enum Method {
    GET,
    HEAD,
    POST,
    PUT,
    PATCH,
    DELETE,
    OPTIONS,
    TRACE,
    CONNECT,
}

pub gc struct Ctx[S] {
    state: S,
    req: http.Request,
    // Path parameters by the name in the pattern: `/orgs/:id` binds
    // "id". opt: none when the route binds nothing AND no middleware
    // ran -- the common GET case -- so the serve path allocates no
    // map at all. some(map) once a binding is inserted or a before
    // hook runs. Accessors below treat none as empty; set_local
    // materialises on first write. See lazy_params/lazy_locals.
    params: opt[map[str]str],
    // The single-`:id`-route fast path (Route.fkind == 2, the common
    // shape: `/orgs/:id`, one binding). Set directly from the frame
    // match with no map at all -- `params` stays `none` here, same as
    // the no-params case, so this costs nothing extra for routes that
    // don't use it. `param1_name` "" means unused; a real binding is
    // never an empty name (`:id`'s segment name always has a letter).
    // `param()` below checks this before `params`. A route with more
    // than one param (Route.fkind == 0) still goes through the general
    // `params` map -- this lane exists for the shape that is common
    // enough to be worth a second field, not every shape.
    param1_name: str,
    param1_value: str,
    // The PATTERN that matched, not the path: `/orgs/7` and `/orgs/9`
    // report as one route, so metrics and logs stay one series per
    // route instead of one per id.
    route: str,
    // Set by the server for each connection; carried into logs and
    // onto every error response.
    request_id: str,
    // Who the request came from: the socket's peer, or behind a trusted
    // proxy the address its forwarding header names (client.sl). "" when
    // the request did not come through the serve loop (tests, fixtures).
    client_ip: str,
    // Headers a hook or handler asked for with `add_header`, written onto
    // whatever response this request ends with. none until the first
    // add_header: a shared none, so a request that adds none allocates
    // nothing.
    out: opt[[str]],
    // What middleware hands to the handler. Authentication resolves a
    // token and puts the user here; a tenant resolver puts the tenant
    // here. Without it a `before` can only stop a request, never
    // contribute to it -- which is how services end up re-doing the
    // same lookup in every handler. opt for the same reason as
    // params: none until the first set_local.
    locals: opt[map[str]str],
    // The router's own registry, carried here so a helper like `dto`
    // can answer a failure without asking the application's state to
    // also hold one by convention.
    errors: Registry,
    // Set by a WebSocket route's handshake (ws_serve.sl): the socket the
    // serve loop takes the connection over for once the 101 is written.
    // A shared none otherwise.
    upgrade: opt[Socket],
    // When this request must be finished by, as an absolute time.mono()
    // in ns; 0 for no deadline (the router has no request_timeout). An
    // int, not a Context, so a request that never asks costs nothing:
    // deadline() and deadline_within() turn it into an `until`.
    deadline_ns: int,
    // The request's Context, made by the first call to context() and
    // released when the request ends. A shared none until then.
    cx: opt[context.Context],
}

// A response and the route pattern that produced it, for the request
// log. A value struct: returned by value, never allocated.
pub struct Served {
    resp: http.Response,
    route: str,
    // The socket to hand the connection to after a 101 (Ctx.upgrade).
    upgrade: opt[Socket],
}

pub gc struct Route[S] {
    method: Method,
    pattern: str,
    // Middleware for THIS route: whatever its group carried when it was
    // registered, plus anything added to the route itself. Router-wide
    // hooks run first, then these.
    befores: [fn(Ctx[S]) -> opt[http.Response]],
    afters: [fn(Ctx[S], http.Response) -> http.Response],
    segs: [str],
    // Precomputed so matching never inspects a segment's first byte:
    // "" for a literal, the name for `:id`, and `wild` for a `*rest`
    // tail, which matches the rest of the path.
    names: [str],
    wild: int,
    // Frame-matching fast path: how this route matches raw request
    // bytes with NO segs list. 0 = general (match_segs), 1 = exact
    // path (path_is), 2 = single trailing :id (path_param with
    // prefix below). Computed once at registration; serve_frame
    // uses it so the hot routes never split the path at all.
    fkind: int,
    fpath: str,
    handler: fn(Ctx[S]) -> http.Response,
    // Static fast path: when set, the route is a fixed body at a fixed
    // content type whose handler never reads the request -- `GET /`
    // returning "Hello, World!" is the shape. serve_frame answers
    // WITHOUT building a Request, without params/locals maps, without
    // a Ctx, without calling the handler: the handler ran ONCE here,
    // at registration, and its status/content_type/body are stored.
    // Empty body + empty content_type = not static. A static route
    // with middleware still runs the middleware (which needs a Ctx),
    // so static only applies when befores/afters are all empty --
    // checked at registration, not per request.
    has_static: bool,
    static_status: i32,
    static_ctype: str,
    static_body: bytes,
    static_rendered: bytes,
    // The answer match_static gives for this route, built once at
    // registration: some(StaticBody) for a static route, none
    // otherwise. A slang opt is a heap object even when none, so a
    // per-request some() or none costs an allocation; these are
    // never mutated, so every request can share them.
    static_hit: opt[http.StaticBody],
    // The same answer for a connection that is closing: its prebuilt
    // bytes say `Connection: close`, and are sent the same way.
    static_close_hit: opt[http.StaticBody],
    // A none to start a Ctx's params and locals from, for the same
    // reason. Safe to share: nothing writes into an opt in place --
    // set_local replaces the field with a fresh some().
    no_map: opt[map[str]str],
    // A WebSocket or Socket.IO route: its index in Router.sockets, whose
    // handshake runs instead of `handler`. -1 for every other route.
    ws: int,
}

// A `before` runs ahead of the handler and may end the request by
// returning a response; `none` carries on. An `after` sees whatever
// response was produced and returns the one to send, so logging,
// headers and envelopes are written once rather than in every handler.
//
// slang has no closures, so these are top-level functions -- which is
// why they take the whole Ctx instead of captured state.
pub gc struct Router[S] {
    routes: [Route[S]],
    befores: [fn(Ctx[S]) -> opt[http.Response]],
    afters: [fn(Ctx[S], http.Response) -> http.Response],
    state: S,
    errors: Registry,
    // OPTIONS and HEAD answered by the router when no route claims
    // them. On by default; both are what a correct HTTP server does.
    auto_options: bool,
    auto_head: bool,
    ready: Readiness[S],
    // Off until `r.cors(policy)`; see cors.sl.
    cors: Cors,
    // On by default; see security.sl.
    security: Security,
    // Off until `r.mongo_sanitize(mode)`; see sanitize.sl.
    sanitize: SanitizeMode,
    // Off until `r.etags()`; see conditional.sl.
    auto_etag: bool,
    // The route index (route_index.sl): empty below index_from() routes,
    // else one trie root kept in step with `routes` at registration.
    rindex: [RNode],
    // With an index: the first static GET route for each exact path, so
    // static_index needs no scan.
    static_paths: map[str]int,
    // Off until `r.idempotency(store)`; see idempotency.sl.
    idem: opt[Idempotency],
    // Off until `r.compress(compression())`; see compression.sl.
    gzip: opt[Compression],
    // Directories served by `r.files(mount)`; see files.sl.
    mounts: [FileMount],
    // The none every Ctx's `out` starts as.
    no_lines: opt[[str]],
    observations: opt[Metrics],
    tracer: opt[Tracer],
    no_tracer: opt[Tracer],
    // Set by export_spans: sampled requests become server spans.
    spans: opt[SpanExporter],
    request_locals: opt[map[str]str],
    // WebSocket and Socket.IO routes (ws_serve.sl), by Route.ws.
    sockets: [WsRoute[S]],
    // The none every Ctx's and Served's `upgrade` starts as.
    no_socket: opt[Socket],
    // Cached boolean flags for opt/slice-heavy fields so hot request paths
    // can skip unpacking opts or checking empty containers on every call.
    has_any_static: bool,
    has_idem: bool,
    has_gzip: bool,
    has_security: bool,
    // Off (0) until `r.request_timeout(ns)` or REQUEST_TIMEOUT; see
    // Ctx.deadline.
    request_timeout_ns: int,
    // The none every Ctx's `cx` starts as.
    no_cx: opt[context.Context],
}

// An application builds its router from its state alone; everything else
// starts empty or at the default a correct server should have. This used
// to be a seven-field struct literal every service wrote out by hand --
// `new_router` needed a generic function, which slang did not have until
// generics PR 3.
pub fn new_router[S](state: S) -> Router[S] {
    let no_routes: [Route[S]] = [];
    let no_befores: [fn(Ctx[S]) -> opt[http.Response]] = [];
    let no_afters: [fn(Ctx[S], http.Response) -> http.Response] = [];
    let no_tracer: opt[Tracer] = none;
    return Router[S] {
        routes: no_routes,
        befores: no_befores,
        afters: no_afters,
        state: state,
        errors: new_registry(),
        auto_options: true,
        auto_head: true,
        ready: Readiness[S] { live_path: "", ready_path: "", checks: [], timeout: default_ready_timeout(), logger: no_logger() },
        cors: cors_off(),
        security: security_compile(default_security_headers()),
        sanitize: SanitizeMode.OFF,
        auto_etag: false,
        rindex: [],
        static_paths: {},
        idem: none,
        gzip: none,
        mounts: [],
        no_lines: none,
        observations: none,
        tracer: no_tracer,
        no_tracer: no_tracer,
        spans: none,
        request_locals: none,
        sockets: [],
        no_socket: none,
        has_any_static: false,
        has_idem: false,
        has_gzip: false,
        has_security: true,
        request_timeout_ns: 0,
        no_cx: none
    };
}

// The function-call equivalent of `r.group(prefix)`, for a service that
// wants its setup to read as a list of constructors rather than a mix of
// functions and methods:
//
//     let api = zokor.new_group(r, "/api");
//
// Identical to the method; kept as a thin alias so both styles exist and
// neither is the "real" one.
pub fn new_group[S](r: Router[S], prefix: str) -> Group[S] {
    return r.group(prefix);
}

impl Router[S] {
    // Every method goes through here, including the ones with their own
    // helper below, so a pattern is split exactly once and the rules
    // about `:params` and `*rest` live in one place.
    pub fn handle(self: Router[S], method: Method, pattern: str,
                  h: fn(Ctx[S]) -> http.Response) -> int {
        let no_before: [fn(Ctx[S]) -> opt[http.Response]] = [];
        let no_after: [fn(Ctx[S], http.Response) -> http.Response] = [];
        return self.handle_with(method, pattern, h, no_before, no_after);
    }

    // The one registration path: a pattern is split exactly once, and
    // the rules about `:params` and `*rest` live here alone. The
    // frame fast-path shape is computed alongside: an exact path or
    // a single trailing :id never needs the segs list at serve time.
    pub fn handle_with(self: Router[S], method: Method, pattern: str,
                       h: fn(Ctx[S]) -> http.Response,
                       befores: [fn(Ctx[S]) -> opt[http.Response]],
                       afters: [fn(Ctx[S], http.Response) -> http.Response]) -> int {
        let segs = path.split(pattern);
        let names: [str] = [];
        let wild = -1;
        let i = 0;
        while i < len(segs) {
            let w = path.wildcard_name(segs[i]);
            if len(w) > 0 {
                wild = i;
                push(names, w);
            } else {
                push(names, path.param_name(segs[i]));
            }
            i = i + 1;
        }
        let fk = 0;
        let fp = "";
        if wild < 0 {
            let nparams = 0;
            let pidx = -1;
            let k = 0;
            while k < len(names) {
                if len(names[k]) > 0 {
                    nparams = nparams + 1;
                    pidx = k;
                }
                k = k + 1;
            }
            if nparams == 0 {
                fk = 1;
                fp = pattern;
            } else if nparams == 1 && pidx == len(segs) - 1 {
                fk = 2;
                let pre = "/";
                let q = 0;
                while q < pidx {
                    if q > 0 {
                        pre = pre + "/";
                    }
                    pre = pre + segs[q];
                    q = q + 1;
                }
                fp = pre + "/";
            }
        }
        // Static snapshot is opt-IN via `static` below, never
        // inferred: calling the handler here to probe it would run
        // user code at registration (a state counter, a clock read)
        // and corrupt service state or snapshot nondeterminism.
        // Plain `handle` routes stay dynamic, however static their
        // output looks; `static` stores caller-provided bytes.
        let hs = false;
        let ss: i32 = 0;
        let sc = "";
        let sb: bytes = b"";
        push(self.routes, Route[S] {
            method: method,
            pattern: pattern,
            befores: befores,
            afters: afters,
            segs: segs,
            names: names,
            wild: wild,
            fkind: fk,
            fpath: fp,
            handler: h,
            has_static: hs,
            static_status: ss,
            static_ctype: sc,
            static_body: sb,
            static_rendered: b"",
            static_hit: none,
            static_close_hit: none,
            no_map: none,
            ws: -1
        });
        self.has_any_static = true;
        self.index_route(len(self.routes) - 1);
        return len(self.routes);
    }

    // Keeps the route index in step with `routes`: built whole when the
    // router passes index_from() routes, then one insert per route.
    fn index_route(self: Router[S], i: int) {
        if len(self.rindex) == 0 {
            if len(self.routes) <= index_from() {
                return;
            }
            push(self.rindex, rnode());
            let k = 0;
            while k < len(self.routes) {
                self.index_one(k);
                k = k + 1;
            }
            return;
        }
        self.index_one(i);
    }

    fn index_one(self: Router[S], k: int) {
        let r = self.routes[k];
        rindex_insert(self.rindex[0], k, r.segs, r.names, r.wild);
        if r.has_static && r.method == Method.GET && r.fkind == 1 && !has(self.static_paths, r.fpath) {
            self.static_paths[r.fpath] = k;
        }
    }

    // The full set of HTTP methods, so no service has to fall back to
    // `handle` with a string for anything standard.
    //
    // A STATIC route: an exact GET whose body is fixed bytes at a
    // fixed content type. The caller provides the bytes AND the
    // handler: the handler is stored (so serve/serve_frame/serve_id
    // keep working for tests and fixtures) but serve_static never
    // CALLS it -- the static path answers from the snapshot with no
    // Request, maps, Ctx, or handler call. write_static emits the
    // fixed layout in one pass. The contract is on the caller: the
    // bytes must equal what the handler would return for every
    // request -- no request/state/time dependence. `GET /`
    // returning "Hello, World!" is the shape; a state counter or
    // `c.param` is not -- those stay on `get`.
    pub fn static_bytes(self: Router[S], p: str, status: i32,
                        content_type: str, body: bytes,
                        h: fn(Ctx[S]) -> http.Response) -> int {
        let segs = path.split(p);
        let names: [str] = [];
        let wild = -1;
        let i = 0;
        while i < len(segs) {
            let w = path.wildcard_name(segs[i]);
            if len(w) > 0 {
                wild = i;
                push(names, w);
            } else {
                push(names, path.param_name(segs[i]));
            }
            i = i + 1;
        }
        // Exact paths only: a param or wildcard body is dynamic by
        // definition. Non-exact patterns fall back to a dynamic
        // route is WRONG -- the bytes would be served for every
        // match. So: refuse (return -1), don't downgrade.
        if wild >= 0 {
            return -1;
        }
        let k = 0;
        while k < len(names) {
            if len(names[k]) > 0 {
                return -1;
            }
            k = k + 1;
        }
        let no_befores: [fn(Ctx[S]) -> opt[http.Response]] = [];
        let no_afters: [fn(Ctx[S], http.Response) -> http.Response] = [];
        let rendered = static_render_with(status, content_type, self.security.lines, body, true);
        let closing_bytes = static_render_with(status, content_type, self.security.lines, body, false);
        push(self.routes, Route[S] {
            method: Method.GET,
            pattern: p,
            befores: no_befores,
            afters: no_afters,
            segs: segs,
            names: names,
            wild: wild,
            fkind: 1,
            fpath: p,
            handler: h,
            has_static: true,
            static_status: status,
            static_ctype: content_type,
            static_body: body,
            static_rendered: rendered,
            static_hit: some(http.StaticBody {
                status: status,
                content_type: content_type,
                body: body,
                keep_alive: rendered
            }),
            static_close_hit: some(http.StaticBody {
                status: status,
                content_type: content_type,
                body: body,
                keep_alive: closing_bytes
            }),
            no_map: none,
            ws: -1
        });
        self.has_any_static = true;
        self.index_route(len(self.routes) - 1);
        return len(self.routes);
    }
    // A WebSocket route (ws_serve.sl). `open` is the handshake's handler:
    // it runs after every `before`, sees the socket as c.socket(), and
    // returns c.accept_ws() to accept or any other response to refuse.
    pub fn websocket(self: Router[S], p: str, open: fn(Ctx[S]) -> http.Response,
                     w: WsRoute[S]) -> int {
        push(self.sockets, w);
        let n = self.handle(Method.GET, p, open);
        self.routes[n - 1].ws = len(self.sockets) - 1;
        return n;
    }

    // A Socket.IO route (sio_serve.sl), usually at "/socket.io/". `open` is
    // the Engine.IO handshake's handler, as for websocket().
    pub fn socketio(self: Router[S], p: str, open: fn(Ctx[S]) -> http.Response,
                    s: SioRoute[S]) -> int {
        let n = self.websocket(p, open, sio_as_ws(s));
        // long-polling's client-to-server packets
        let m = self.handle(Method.POST, p, open);
        self.routes[m - 1].ws = len(self.sockets) - 1;
        return n;
    }

    pub fn get(self: Router[S], p: str, h: fn(Ctx[S]) -> http.Response) -> int {
        return self.handle(Method.GET, p, h);
    }
    pub fn head(self: Router[S], p: str, h: fn(Ctx[S]) -> http.Response) -> int {
        return self.handle(Method.HEAD, p, h);
    }
    pub fn post(self: Router[S], p: str, h: fn(Ctx[S]) -> http.Response) -> int {
        return self.handle(Method.POST, p, h);
    }
    pub fn put(self: Router[S], p: str, h: fn(Ctx[S]) -> http.Response) -> int {
        return self.handle(Method.PUT, p, h);
    }
    pub fn patch(self: Router[S], p: str, h: fn(Ctx[S]) -> http.Response) -> int {
        return self.handle(Method.PATCH, p, h);
    }
    pub fn delete(self: Router[S], p: str, h: fn(Ctx[S]) -> http.Response) -> int {
        return self.handle(Method.DELETE, p, h);
    }
    pub fn options(self: Router[S], p: str, h: fn(Ctx[S]) -> http.Response) -> int {
        return self.handle(Method.OPTIONS, p, h);
    }
    pub fn trace(self: Router[S], p: str, h: fn(Ctx[S]) -> http.Response) -> int {
        return self.handle(Method.TRACE, p, h);
    }
    pub fn connect(self: Router[S], p: str, h: fn(Ctx[S]) -> http.Response) -> int {
        return self.handle(Method.CONNECT, p, h);
    }

    // One handler for several methods on one pattern.
    pub fn any(self: Router[S], methods: [Method], p: str,
               h: fn(Ctx[S]) -> http.Response) -> int {
        let i = 0;
        while i < len(methods) {
            self.handle(methods[i], p, h);
            i = i + 1;
        }
        return len(self.routes);
    }

    // A prefix with its own middleware. Router-wide hooks still run
    // first, for everything.
    pub fn group(self: Router[S], prefix: str) -> Group[S] {
        let bs: [fn(Ctx[S]) -> opt[http.Response]] = [];
        let as_: [fn(Ctx[S], http.Response) -> http.Response] = [];
        return Group[S] {
            router: self,
            prefix: prefix,
            befores: bs,
            afters: as_
        };
    }

    // Middleware for one route, which is the other half of the same
    // need: `r.guarded(Method.DELETE, "/orgs/:id", drop, [require_admin])`.
    pub fn guarded(self: Router[S], method: Method, pattern: str,
                   h: fn(Ctx[S]) -> http.Response,
                   befores: [fn(Ctx[S]) -> opt[http.Response]]) -> int {
        let no_after: [fn(Ctx[S], http.Response) -> http.Response] = [];
        return self.handle_with(method, pattern, h, befores, no_after);
    }

    pub fn before(self: Router[S], f: fn(Ctx[S]) -> opt[http.Response]) -> int {
        push(self.befores, f);
        return len(self.befores);
    }

    pub fn after(self: Router[S], f: fn(Ctx[S], http.Response) -> http.Response) -> int {
        push(self.afters, f);
        return len(self.afters);
    }

    // Tags every 200 answer to a GET or HEAD with a strong ETag -- a hash
    // of the body it sends -- and answers a matching If-None-Match with a
    // 304 and no body. Off by default: it hashes every such body. A
    // response that already carries an ETag (a handler's own, from
    // `with_validators`) is left alone. Static routes are not tagged.
    // Gives every request a deadline `ns` from when routing starts, which
    // Ctx.deadline() hands to whatever the handler waits on: one budget
    // for the whole request, however many database or upstream calls it
    // makes, instead of a fresh timeout for each. Sessions, bearer tokens
    // and idempotency keys stop at it too. Nothing interrupts a handler
    // that is computing rather than waiting; the calls it waits on fail
    // once the deadline passes, and the handler answers from that. 0, the
    // default, is no deadline. Returns -1, changing nothing, for ns < 0.
    pub fn request_timeout(self: Router[S], ns: int) -> int {
        if ns < 0 {
            return -1;
        }
        self.request_timeout_ns = ns;
        return 0;
    }

    // The deadline a request routed now gets: one clock read, and only
    // when a timeout is set.
    fn request_deadline(self: Router[S]) -> int {
        if self.request_timeout_ns == 0 {
            return 0;
        }
        return (time.mono() as int) + self.request_timeout_ns;
    }

    pub fn etags(self: Router[S]) -> int {
        self.auto_etag = true;
        return 0;
    }

    // Answers a retried POST or PATCH that carries an Idempotency-Key
    // with the first answer, from `store` (see idempotency.sl). Runs
    // after the `before`s, so a key can be scoped to the authenticated
    // caller.
    pub fn idempotency(self: Router[S], store: Idempotency) -> int {
        self.idem = some(store);
        self.has_idem = true;
        return 0;
    }

    // Gzips answers worth it for clients that accept it (see
    // compression.sl). Static routes are sent as rendered.
    pub fn compress(self: Router[S], z: Compression) -> int {
        self.gzip = some(z);
        self.has_gzip = true;
        return 0;
    }

    // Serves the directory of `m` under its prefix (see files.sl): a GET
    // or HEAD no route claims. Routes registered under the prefix win.
    pub fn files(self: Router[S], m: FileMount) -> int {
        push(self.mounts, m);
        return len(self.mounts);
    }

    // Replaces the security headers (see security.sl);
    // no_security_headers() turns them off. -1, changing nothing, when `h`
    // has a problem; security_problem(h) says what. Static routes already
    // registered are re-rendered with the new set.
    pub fn security_headers(self: Router[S], h: SecurityHeaders) -> int {
        if len(security_problem(h)) > 0 {
            return -1;
        }
        self.security = security_compile(h);
        self.has_security = len(self.security.lines) > 0;
        for rt in self.routes {
            if rt.has_static {
                let ka = static_render_with(rt.static_status, rt.static_ctype,
                                            self.security.lines, rt.static_body, true);
                let cl = static_render_with(rt.static_status, rt.static_ctype,
                                            self.security.lines, rt.static_body, false);
                rt.static_rendered = ka;
                rt.static_hit = some(http.StaticBody { status: rt.static_status,
                    content_type: rt.static_ctype, body: rt.static_body, keep_alive: ka });
                rt.static_close_hit = some(http.StaticBody { status: rt.static_status,
                    content_type: rt.static_ctype, body: rt.static_body, keep_alive: cl });
            }
        }
        return len(self.security.lines);
    }

    // Turns the operator-injection guard on (REJECT, STRIP) or off; see
    // sanitize.sl.
    pub fn mongo_sanitize(self: Router[S], mode: SanitizeMode) -> int {
        self.sanitize = mode;
        return 0;
    }

    // Turns CORS on with `p` (see cors.sl). -1, leaving CORS off, when the
    // policy has a problem; cors_problem(p) says what.
    pub fn cors(self: Router[S], p: CorsPolicy) -> int {
        if len(cors_problem(p)) > 0 {
            return -1;
        }
        self.cors = cors_compile(p);
        return len(p.origins);
    }

    // Answers GET /healthz (liveness) and GET /readyz (the checks
    // below). See health.sl for what each one says. The router answers
    // them itself, only for a path no route claims, so a service's own
    // route at the same path wins, and they run no `before`: an auth
    // hook that refused the orchestrator would restart healthy pods.
    pub fn health(self: Router[S]) -> int {
        return self.health_at("/healthz", "/readyz");
    }

    // The same at paths of the service's choosing. -1 when either is
    // not an absolute path or both are the same.
    pub fn health_at(self: Router[S], live_path: str, ready_path: str) -> int {
        if !strings.has_prefix(live_path, "/") || !strings.has_prefix(ready_path, "/") ||
           live_path == ready_path {
            return -1;
        }
        self.ready.live_path = live_path;
        self.ready.ready_path = ready_path;
        return 2;
    }

    // Registers a dependency /readyz waits on. `f` returns err with
    // the reason when the dependency is unusable. -1 when the name is
    // not 1-64 of [A-Za-z0-9_.-] or is already registered.
    pub fn ready_check(self: Router[S], name: str,
                       f: fn(S) -> result[int, str]) -> int {
        if !check_name_ok(name) {
            return -1;
        }
        for ch in self.ready.checks {
            if ch.name == name {
                return -1;
            }
        }
        push(self.ready.checks, ReadyCheck[S] {
            name: name,
            check: f,
            lock: make_mutex(),
            started: 0,
            finished: 0,
            passed: false,
            reported: ""
        });
        return len(self.ready.checks);
    }

    // How long /readyz waits for its checks, in nanoseconds; below 1ms
    // is raised to 1ms. Default 0.9s (default_ready_timeout).
    pub fn ready_timeout(self: Router[S], ns: int) -> int {
        let t = ns;
        if t < 1000000 {
            t = 1000000;
        }
        self.ready.timeout = t;
        return t;
    }

    // "METHOD /pattern" per route, in registration order: for a boot
    // log, for `zokor check`, and for a test that pins down the surface
    // a service exposes.
    pub fn routes_list(self: Router[S]) -> [str] {
        let out: [str] = [];
        let i = 0;
        while i < len(self.routes) {
            push(out, to_str(self.routes[i].method) + " " +
                      self.routes[i].pattern);
            i = i + 1;
        }
        return out;
    }

    // Opt-in Prometheus endpoint; a service's explicit route still wins.
    pub fn metrics(self: Router[S], m: Metrics) -> int {
        self.observations = some(m);
        return 0;
    }

    pub fn tracing(self: Router[S], driver: Tracer) -> int {
        self.tracer = some(driver);
        return 0;
    }

    // Sends a span for every sampled request to `e`. Needs tracing() too:
    // that decides what is sampled.
    pub fn export_spans(self: Router[S], e: SpanExporter) -> int {
        self.spans = some(e);
        return 0;
    }

    // When a span for this request would start, 0 when none will be
    // made, so a request that is not sampled reads no extra clock.
    fn span_start(self: Router[S], ctx: TraceContext) -> int {
        if !ctx.sampled {
            return 0;
        }
        guard let _e = self.spans else {
            return 0;
        }
        return span_clock();
    }

    fn span_end(self: Router[S], ctx: TraceContext, method: str, route: str, status: int,
                start: int) {
        if start == 0 {
            return;
        }
        guard let e = self.spans else {
            return;
        }
        e.server_span(ctx, method, route, status, start);
    }

    fn metrics_pattern(self: Router[S], verb: str, raw: str) -> str {
        let parsed = Method.from_str(verb);
        guard let method = parsed else { return ""; }
        let segs = path.split(path.strip_query(raw));
        if len(self.rindex) > 0 {
            let i = rindex_best(self.routes, self.rindex[0], segs, 0, method, self.auto_head && method == Method.HEAD);
            if i >= 0 { return self.routes[i].pattern; }
            return "";
        }
        for route in self.routes {
            if route_fits(route.method, method, self.auto_head && method == Method.HEAD) && self.match_only(route, segs) { return route.pattern; }
        }
        return "";
    }

    // Does this route's pattern match these segments? Binds parameters
    // into `params` only on a match, so a near miss costs no map.
    //
    // Two entry points because the 405/OPTIONS path (`allowed`) only
    // needs to know WHETHER a route matches, while dispatch needs the
    // bindings: `match_only` skips the params map entirely (no alloc,
    // no join) and `match_segs` binds on success. One shape check, not
    // two -- `match_only` is the shape check, `match_segs` is the shape
    // check plus the bindings.
    fn match_only(self: Router[S], r: Route[S], segs: [str]) -> bool {
        if r.wild >= 0 {
            if len(segs) < r.wild {
                return false;
            }
        } else {
            if len(r.segs) != len(segs) {
                return false;
            }
        }
        let i = 0;
        while i < len(r.segs) {
            if i == r.wild {
                return true;
            }
            if len(r.names[i]) == 0 && r.segs[i] != segs[i] {
                return false;
            }
            i = i + 1;
        }
        return true;
    }

    fn match_segs(self: Router[S], r: Route[S], segs: [str],
                  params: map[str]str) -> bool {
        if !self.match_only(r, segs) {
            return false;
        }
        let i = 0;
        while i < len(r.segs) {
            if i == r.wild {
                // one join instead of one concatenation per segment
                params[r.names[i]] = strings.join(segs[i..len(segs)], "/");
                return true;
            }
            if len(r.names[i]) > 0 {
                params[r.names[i]] = segs[i];
            }
            i = i + 1;
        }
        return true;
    }

    // The methods registered for a path, for `Allow` on a 405 and for
    // an automatic OPTIONS. Match-only: no params map per route, which
    // used to cost one map (plus the wild join) per route per 405 --
    // pure overhead on a path that answers without bindings.
    pub fn allowed(self: Router[S], p: str) -> [Method] {
        let segs = path.split(path.strip_query(p));
        let out: [Method] = [];
        let i = 0;
        while i < len(self.routes) {
            if self.match_only(self.routes[i], segs) {
                let m = self.routes[i].method;
                let seen = false;
                let j = 0;
                while j < len(out) {
                    if out[j] == m {
                        seen = true;
                    }
                    j = j + 1;
                }
                if !seen {
                    push(out, m);
                }
            }
            i = i + 1;
        }
        if self.auto_head {
            let has_get = false;
            let has_head = false;
            let k = 0;
            while k < len(out) {
                if out[k] == Method.GET { has_get = true; }
                if out[k] == Method.HEAD { has_head = true; }
                k = k + 1;
            }
            if has_get && !has_head {
                push(out, Method.HEAD);
            }
        }
        if len(out) > 0 && self.auto_options {
            let has_opt = false;
            let k2 = 0;
            while k2 < len(out) {
                if out[k2] == Method.OPTIONS { has_opt = true; }
                k2 = k2 + 1;
            }
            if !has_opt {
                push(out, Method.OPTIONS);
            }
        }
        return out;
    }

    // Dispatch: befores, the handler, then afters -- and the afters run
    // even when a before ended the request, so a logging or header hook
    // cannot be skipped by a short circuit.
    pub fn serve(self: Router[S], req: http.Request) -> http.Response {
        return self.serve_id(req, "");
    }

    // Frame dispatch: route on the ALREADY-PARSED method/path strs,
    // with no raw bytes, no offsets, no segs list, no params map
    // unless the matched route needs one. The WireFrame carries
    // method/path/headers/body straight out of the wire scan, so
    // the Request is one struct pack (wire_request) shared by every
    // path below -- never rebuilt per route. Middleware/befores/
    // afters and error shapes are identical -- only the matching is
    // cheaper.
    //
    // serve() stays for callers that already hold a Request (tests,
    // middleware fixtures); serve_conn uses this.
    //
    // Static dispatch rides alongside, not inside, the frame loop:
    // an exact GET route with has_static answers WITHOUT a Request,
    // maps, Ctx, or handler call -- status/ctype/body come from the
    // registration snapshot (see handle_with). The result is a
    // StaticBody, not a Response: no struct, no extra list, nothing
    // for write to shape-check. `err` means "not static": the
    // error VALUE is the dynamic response serve_conn should send
    // (built by serve_frame with request_id ""), so the serve loop
    // never frames twice -- one call, either a static body or the
    // response to write.
    // The static check alone, with no dynamic fallback: `none` means
    // "not a static route," not "not found" (a 404 is itself a
    // dynamic response, built by serve_frame). Split out from
    // `serve_static` below so a caller that wants to isolate the
    // dynamic path (a handler call, which is the only place in this
    // router that can panic) can run this cheap, panic-free check
    // first without paying for that isolation on every request --
    // see serve_conn's own use of it.
    pub fn match_static(self: Router[S], f: http.WireFrame) -> opt[http.StaticBody] {
        let i = self.static_index(f);
        if i < 0 {
            return none;
        }
        return self.routes[i].static_hit;
    }

    // The index of the static route answering `f`, or -1. serve_conn
    // asks this rather than match_static so a dynamic request -- the
    // common miss -- costs no opt allocation.
    //
    // Static routes are exact GETs, so the check is str compares
    // on the already-parsed method/path -- no raw bytes, no
    // offsets, no from_str chain. Anything that is not exactly
    // ("GET", <static-path>) falls to the dynamic path, which
    // parses properly (501s, 405s, 404s all live there).
    fn static_index(self: Router[S], f: http.WireFrame) -> int {
        // A static answer is fixed bytes, and a cross-origin request needs
        // headers that depend on its Origin: it takes the dynamic path.
        if self.cors.on && strings.find_field(f.headers, "origin") >= 0 {
            return -1;
        }
        if f.method == "GET" {
            if len(self.rindex) > 0 {
                if has(self.static_paths, f.path) {
                    return self.static_paths[f.path];
                }
                return -1;
            }
            let i = 0;
            while i < len(self.routes) {
                let r = self.routes[i];
                if r.fkind == 1 && r.has_static && f.path == r.fpath {
                    return i;
                }
                i = i + 1;
            }
        }
        return -1;
    }

    pub fn serve_static(self: Router[S], f: http.WireFrame) -> result[http.StaticBody, http.Response] {
        if let metrics = self.observations {
            let i = self.static_index(f);
            if i >= 0 && path.strip_query(f.path) != metrics.path {
                let start = time.mono();
                metrics.enter();
                let hit = self.routes[i].static_hit;
                guard let body = hit else {
                    metrics.leave(f.method, self.routes[i].pattern, 500, (time.mono() - start) as int);
                    return err(respond(self.errors, "internal", ""));
                }
                metrics.leave(f.method, self.routes[i].pattern, body.status as int, (time.mono() - start) as int);
                return ok(body);
            }
        }
        let m = self.match_static(f);
        guard let sb = m else {
            return err(self.serve_frame(f, ""));
        }
        return ok(sb);
    }

    // serve() stays for callers that already hold a Request (tests,
    // middleware fixtures); serve_conn uses this via serve_static.
    pub fn serve_frame(self: Router[S], f: http.WireFrame,
                       request_id: str) -> http.Response {
        return self.serve_frame_for(f, request_id, "");
    }

    // serve_frame, with the client's address for Ctx.client_ip.
    pub fn serve_frame_for(self: Router[S], f: http.WireFrame,
                           request_id: str, client_ip: str) -> http.Response {
        return head_dropped(f.method, self.serve_frame_routed(f, request_id, client_ip).resp);
    }

    // What the serve loop calls: the response, and the route pattern that
    // answered it for the request log ("" when none did). A value struct,
    // so returning the pattern costs no allocation.
    pub fn serve_frame_routed(self: Router[S], f: http.WireFrame,
                              request_id: str, client_ip: str) -> Served {
        if let m = self.observations { return metrics_frame(self, m, f, request_id, client_ip); }
        return self.serve_frame_core(f, request_id, client_ip);
    }

    fn new_scratch_ctx(self: Router[S]) -> Ctx[S] {
        let no_m: opt[map[str]str] = none;
        return Ctx[S] {
            state: self.state,
            req: http.Request {
                method: "",
                path: "",
                version: "HTTP/1.1",
                raw_headers: b"",
                body: b""
            },
            params: no_m,
            param1_name: "",
            param1_value: "",
            route: "",
            request_id: "",
            client_ip: "",
            out: self.no_lines,
            locals: self.request_locals,
            errors: self.errors,
            upgrade: self.no_socket,
            deadline_ns: 0,
            cx: self.no_cx
        };
    }

    fn serve_frame_with_ctx(self: Router[S], f: http.WireFrame,
                            request_id: str, client_ip: str,
                            c: Ctx[S]) -> Served {
        if let driver = self.tracer {
            let generated = trace_context(driver, f.headers);
            guard let tc = generated else { return trace_failed(self, http.wire_request(f), request_id, client_ip); }
            let scoped = trace_router(self, tc);
            let start = self.span_start(tc);
            let served = scoped.serve_frame_with_ctx(f, request_id, client_ip, c);
            self.span_end(tc, f.method, served.route, served.resp.status as int, start);
            return served;
        }
        let method = Method.GET;
        if f.method == "GET" {
            method = Method.GET;
        } else if f.method == "POST" {
            method = Method.POST;
        } else if f.method == "HEAD" {
            method = Method.HEAD;
        } else {
            let parsed = Method.from_str(f.method);
            guard let m = parsed else {
                return self.serve_id_core(http.wire_request(f), request_id, client_ip);
            }
            method = m;
            if self.cors.on && method == Method.OPTIONS {
                return self.serve_id_core(http.wire_request(f), request_id, client_ip);
            }
        }
        let head_of_get = self.auto_head && method == Method.HEAD;
        let req = http.wire_request(f);
        if len(self.rindex) > 0 {
            return self.serve_id_core(req, request_id, client_ip);
        }
        let p = req.path;
        if strings.find(p, "?") >= 0 {
            p = path.strip_query(p);
        }
        let dl = 0;
        if self.request_timeout_ns > 0 {
            dl = (time.mono() as int) + self.request_timeout_ns;
        }
        let i = 0;
        while i < len(self.routes) {
            let r = self.routes[i];
            if r.fkind == 1 {
                if p != r.fpath {
                    i = i + 1;
                    continue;
                }
                let m = r.method == method;
                if !m && head_of_get && r.method == Method.GET {
                    m = true;
                }
                if !m {
                    i = i + 1;
                    continue;
                }
                c.state = self.state;
                c.req = req;
                c.params = r.no_map;
                c.param1_name = "";
                c.param1_value = "";
                c.route = r.pattern;
                c.request_id = request_id;
                c.client_ip = client_ip;
                c.out = self.no_lines;
                c.locals = self.request_locals;
                c.errors = self.errors;
                c.upgrade = self.no_socket;
                c.deadline_ns = dl;
                c.cx = self.no_cx;
                let resp = self.run(c, r);
                return Served { resp: resp, route: r.pattern, upgrade: c.upgrade };
            }
            if r.fkind == 2 {
                if !strings.has_prefix(p, r.fpath) {
                    i = i + 1;
                    continue;
                }
                if len(p) <= len(r.fpath) {
                    i = i + 1;
                    continue;
                }
                let m = r.method == method;
                if !m && head_of_get && r.method == Method.GET {
                    m = true;
                }
                if !m {
                    i = i + 1;
                    continue;
                }
                let id = strings.slice(p, len(r.fpath), len(p));
                c.state = self.state;
                c.req = req;
                c.params = r.no_map;
                c.param1_name = r.names[len(r.names) - 1];
                c.param1_value = id;
                c.route = r.pattern;
                c.request_id = request_id;
                c.client_ip = client_ip;
                c.out = self.no_lines;
                c.locals = self.request_locals;
                c.errors = self.errors;
                c.upgrade = self.no_socket;
                c.deadline_ns = dl;
                c.cx = self.no_cx;
                let resp = self.run(c, r);
                return Served { resp: resp, route: r.pattern, upgrade: c.upgrade };
            }
            i = i + 1;
        }
        return self.serve_id_core(req, request_id, client_ip);
    }

    fn serve_frame_core(self: Router[S], f: http.WireFrame,
                         request_id: str, client_ip: str) -> Served {
        if let driver = self.tracer {
            let generated = trace_context(driver, f.headers);
            guard let tc = generated else { return trace_failed(self, http.wire_request(f), request_id, client_ip); }
            let scoped = trace_router(self, tc);
            let start = self.span_start(tc);
            let served = scoped.serve_frame_core(f, request_id, client_ip);
            self.span_end(tc, f.method, served.route, served.resp.status as int, start);
            return served;
        }
        // Method without from_str: the frame path already holds the
        // method str, and only the enum comparison matters below.
        // Compare inline (GET/POST/HEAD cover the bench + almost all
        // real traffic); anything else resolves via from_str once.
        // Unknown verbs still 501 through the same path as before.
        let mget = f.method == "GET";
        let mpost = f.method == "POST";
        let mhead = f.method == "HEAD";
        let method = Method.GET;
        if mpost {
            method = Method.POST;
        } else if mhead {
            method = Method.HEAD;
        } else if !mget {
            let parsed = Method.from_str(f.method);
            guard let m = parsed else {
                return self.serve_id_core(http.wire_request(f), request_id, client_ip);
            }
            method = m;
            if self.cors.on && method == Method.OPTIONS {
                // A preflight is answered before routing, in serve_id.
                return self.serve_id_core(http.wire_request(f), request_id, client_ip);
            }
        }
        let head_of_get = self.auto_head && method == Method.HEAD;
        let req = http.wire_request(f);
        if len(self.rindex) > 0 {
            // a big router: one trie walk instead of the per-route scan
            return self.serve_id_core(req, request_id, client_ip);
        }
        // Query strings never route: strip once, compare the rest.
        // Guard with find("?") first so query-free paths skip strip_query.
        let p = req.path;
        if strings.find(p, "?") >= 0 {
            p = path.strip_query(p);
        }
        let dl = 0;
        if self.request_timeout_ns > 0 {
            dl = (time.mono() as int) + self.request_timeout_ns;
        }
        let path_seen = false;
        let i = 0;
        while i < len(self.routes) {
            let r = self.routes[i];
            if r.fkind == 1 {
                if p != r.fpath {
                    i = i + 1;
                    continue;
                }
                path_seen = true;
                let m = r.method == method;
                if !m && head_of_get && r.method == Method.GET {
                    m = true;
                }
                if !m {
                    i = i + 1;
                    continue;
                }
                // No maps: exact routes bind nothing, and locals
                // starts none -- set_local materialises on first
                // write. A map here cost 5 allocs (header + 4
                // buffers). A `none` is itself a heap object in
                // slang, so both fields share the route's.
                let c = Ctx[S] {
                    state: self.state,
                    req: req,
                    params: r.no_map,
                    param1_name: "",
                    param1_value: "",
                    route: r.pattern,
                    request_id: request_id,
                    client_ip: client_ip,
                    out: self.no_lines,
                    locals: self.request_locals,
                    errors: self.errors,
                    upgrade: self.no_socket,
                    deadline_ns: dl,
                    cx: self.no_cx
                };
                let resp = self.run(c, r);
                return Served { resp: resp, route: r.pattern, upgrade: c.upgrade };
            }
            if r.fkind == 2 {
                // Single trailing :id: prefix compare on the str,
                // then slice the id -- one allocation (the id), no segs
                // list. strings.slice takes byte offsets, the same
                // offsets has_prefix matched, and copies only the id;
                // going through to_bytes copied the whole path first
                // (5 allocations, bench/allocs).
                if !strings.has_prefix(p, r.fpath) {
                    i = i + 1;
                    continue;
                }
                if len(p) <= len(r.fpath) {
                    i = i + 1;
                    continue;
                }
                path_seen = true;
                let m = r.method == method;
                if !m && head_of_get && r.method == Method.GET {
                    m = true;
                }
                if !m {
                    i = i + 1;
                    continue;
                }
                let id = strings.slice(p, len(r.fpath), len(p));
                // No map at all: this is exactly the shape param1_name/
                // param1_value exist for, one binding, name already
                // known from the route -- a map here was one allocation
                // (header + buckets) to hold a single key, and it
                // measured as the single largest contributor to this
                // route's own tail latency under load (bench/vs-go's
                // docs/benchmarks.md, "Where the tail actually comes
                // from"). locals stays none until set_local
                // materialises it, same as before.
                let c = Ctx[S] {
                    state: self.state,
                    req: req,
                    params: r.no_map,
                    param1_name: r.names[len(r.names) - 1],
                    param1_value: id,
                    route: r.pattern,
                    request_id: request_id,
                    client_ip: client_ip,
                    out: self.no_lines,
                    locals: self.request_locals,
                    errors: self.errors,
                    upgrade: self.no_socket,
                    deadline_ns: dl,
                    cx: self.no_cx
                };
                let resp = self.run(c, r);
                return Served { resp: resp, route: r.pattern, upgrade: c.upgrade };
            }
            i = i + 1;
        }
        // General routes (wildcards, multi-param) or no frame hit:
        // the Request is already built -- use the classic path.
        return self.serve_id_core(req, request_id, client_ip);
    }

    pub fn serve_id(self: Router[S], req: http.Request,
                    request_id: str) -> http.Response {
        return self.serve_id_for(req, request_id, "");
    }

    pub fn serve_id_for(self: Router[S], req: http.Request,
                        request_id: str, client_ip: str) -> http.Response {
        return head_dropped(req.method, self.serve_id_routed(req, request_id, client_ip).resp);
    }

    pub fn serve_id_routed(self: Router[S], req: http.Request,
                           request_id: str, client_ip: str) -> Served {
        if let m = self.observations { return metrics_request(self, m, req, request_id, client_ip); }
        return self.serve_id_core(req, request_id, client_ip);
    }

    fn serve_id_core(self: Router[S], req: http.Request,
                      request_id: str, client_ip: str) -> Served {
        if let driver = self.tracer {
            let generated = trace_context(driver, req.raw_headers);
            guard let tc = generated else { return trace_failed(self, req, request_id, client_ip); }
            let scoped = trace_router(self, tc);
            let start = self.span_start(tc);
            let served = scoped.serve_id_core(req, request_id, client_ip);
            self.span_end(tc, req.method, served.route, served.resp.status as int, start);
            return served;
        }
        let p = path.strip_query(req.path);
        let segs = path.split(p);
        // An unknown verb cannot match any route, and is not a 404: the
        // path may well exist. 501 is what it is.
        let parsed = Method.from_str(req.method);
        guard let method = parsed else {
            let uc = Ctx[S] {
                state: self.state,
                req: req,
                params: none,
                param1_name: "",
                param1_value: "",
                route: "",
                request_id: request_id,
                client_ip: client_ip,
                out: self.no_lines,
                locals: self.request_locals,
                errors: self.errors,
                upgrade: self.no_socket,
                deadline_ns: self.request_deadline(),
                cx: self.no_cx
            };
            return Served { resp: self.finish(uc, respond(self.errors, "not_implemented",
                                                          request_id)),
                            route: "", upgrade: self.no_socket };
        }
        if self.cors.on && method == Method.OPTIONS &&
           is_preflight(req.method, req.raw_headers) && self.path_exists(segs, p) {
            // Before routing, so a route's own OPTIONS handler or a `before`
            // demanding a token cannot turn a preflight away: browsers send
            // preflights without credentials.
            let pf = self.cors.preflight(http.header(req, "origin") ?? "");
            if len(request_id) > 0 {
                pf = http.with_header(pf, "x-request-id", request_id);
            }
            return Served { resp: self.security.apply(pf), route: "", upgrade: self.no_socket };
        }
        // A HEAD with no HEAD route is served by the GET one, and the
        // body dropped after the handler and the hooks have run -- so
        // the headers a client gets are the ones it would get from GET.
        let head_of_get = false;
        if self.auto_head && method == Method.HEAD {
            head_of_get = true;
        }
        let path_seen = false;
        let i = 0;
        if len(self.rindex) > 0 {
            // The trie names the route the scan below would stop at, so the
            // scan starts there; none matching ends it at once, and only
            // then is "does any method match" asked (405 against 404).
            let best = rindex_best(self.routes, self.rindex[0], segs, 0, method, head_of_get);
            if best >= 0 {
                i = best;
            } else {
                i = len(self.routes);
                path_seen = rindex_any(self.rindex[0], segs, 0);
            }
        }
        while i < len(self.routes) {
            let r = self.routes[i];
            // Shape first, bindings after: a near miss costs no map, and
            // a path hit with the wrong method costs no map either --
            // the params map is built only when this route will actually
            // run. On a two-route bench router that saves one map per
            // request; on a fifty-route service it saves fifty.
            if !self.match_only(r, segs) {
                i = i + 1;
                continue;
            }
            path_seen = true;
            let m = r.method == method;
            if !m && head_of_get && r.method == Method.GET {
                m = true;
            }
            if !m {
                i = i + 1;
                continue;
            }
            let pmap: map[str]str = {};
            self.match_segs(r, segs, pmap);
            // some() iff the route bound something; otherwise the
            // route's shared none. A bound route pays one map + one
            // wrapper, earned.
            let popt = r.no_map;
            if len(pmap) > 0 {
                popt = some(pmap);
            }
            let c = Ctx[S] {
                state: self.state,
                req: req,
                params: popt,
                param1_name: "",
                param1_value: "",
                route: r.pattern,
                request_id: request_id,
                client_ip: client_ip,
                out: self.no_lines,
                locals: self.request_locals,
                errors: self.errors,
                upgrade: self.no_socket,
                deadline_ns: self.request_deadline(),
                cx: self.no_cx
            };
            let resp = self.run(c, r);
            return Served { resp: resp, route: r.pattern, upgrade: c.upgrade };
        }

        let c = Ctx[S] {
            state: self.state,
            req: req,
            params: none,
            param1_name: "",
            param1_value: "",
            route: "",
            request_id: request_id,
            client_ip: client_ip,
            out: self.no_lines,
            locals: self.request_locals,
            errors: self.errors,
            upgrade: self.no_socket,
            deadline_ns: self.request_deadline(),
            cx: self.no_cx
        };
        if !path_seen {
            if let m = self.observations {
                if p == m.path {
                    c.route = m.path;
                    let resp = metrics_response(m);
                    if method != Method.GET && method != Method.HEAD {
                        resp = http.with_header(respond(self.errors, "method_not_allowed", request_id), "allow", "GET, HEAD");
                    }
                    return Served { resp: self.finish(c, resp), route: m.path, upgrade: self.no_socket };
                }
            }
            if len(self.ready.live_path) > 0 &&
               (p == self.ready.live_path || p == self.ready.ready_path) {
                c.route = p;
                if method != Method.GET && method != Method.HEAD {
                    let na = respond(self.errors, "method_not_allowed", request_id);
                    return Served { resp: self.finish(c, http.with_header(na, "allow", "GET, HEAD")),
                                    route: c.route, upgrade: self.no_socket };
                }
                let hr = live_response();
                if p == self.ready.ready_path {
                    hr = ready_response(self.ready, self.state);
                }
                let fr = self.finish(c, hr);
                return Served { resp: fr, route: c.route, upgrade: self.no_socket };
            }
            for m in self.mounts {
                guard let rest = mount_rest(m, p) else {
                    continue;
                }
                c.route = m.prefix + "/*";
                if method != Method.GET && method != Method.HEAD {
                    let na = respond(self.errors, "method_not_allowed", request_id);
                    return Served { resp: self.finish(c, http.with_header(na, "allow", "GET, HEAD")),
                                    route: c.route, upgrade: self.no_socket };
                }
                let ff = self.finish(c, serve_file(m, c, rest));
                return Served { resp: ff, route: c.route, upgrade: self.no_socket };
            }
            return Served { resp: self.finish(c, respond(self.errors, "not_found", request_id)),
                            route: "", upgrade: self.no_socket };
        }
        let allow = self.allowed(p);
        if self.auto_options && method == Method.OPTIONS {
            let none_extra: [str] = allow_extra(allow);
            let ok_resp = http.Response {
                status: 204,
                status_text: "No Content",
                content_type: "",
                location: "",
                extra: none_extra,
                body: to_bytes("")
            };
            return Served { resp: self.finish(c, ok_resp), route: "", upgrade: self.no_socket };
        }
        let resp = respond(self.errors, "method_not_allowed", request_id);
        resp = http.with_header(resp, "allow", join_methods(allow));
        return Served { resp: self.finish(c, resp), route: "", upgrade: self.no_socket };
    }

    // Whether any route, or a mounted health path, answers `p`.
    fn path_exists(self: Router[S], segs: [str], p: str) -> bool {
        for r in self.routes {
            if self.match_only(r, segs) {
                return true;
            }
        }
        return len(self.ready.live_path) > 0 &&
               (p == self.ready.live_path || p == self.ready.ready_path);
    }

    // Router-wide `before`s, then the route's own, then the handler.
    // A `before` that returns a response stops the rest -- but the
    // `after`s still run, so a logging or header hook cannot be skipped
    // by a short circuit.
    fn run(self: Router[S], c: Ctx[S], r: Route[S]) -> http.Response {
        if self.sanitize == SanitizeMode.OFF && len(self.befores) == 0 &&
           len(r.befores) == 0 && r.ws < 0 && !self.has_idem &&
           len(r.afters) == 0 && len(self.afters) == 0 && !self.auto_etag &&
           !self.has_gzip && !self.cors.on {
            let h = r.handler;
            let out = h(c);
            if len(c.request_id) > 0 &&
               (len(out.extra) == 0 || !http.has_resp_header(out, "x-request-id")) {
                push(out.extra, "x-request-id: " + c.request_id);
            }
            if let lines = c.out {
                out = http.with_headers(out, lines);
            }
            if self.has_security {
                out = self.security.apply(out);
            }
            if let k = c.cx {
                context.release(k);
            }
            return out;
        }
        let resp = self.run_hooks(c, r);
        // The request is over: anything still waiting under its context
        // (a task the handler started, a watched fd) is cancelled with it.
        if let k = c.cx {
            context.release(k);
        }
        return resp;
    }

    fn run_hooks(self: Router[S], c: Ctx[S], r: Route[S]) -> http.Response {
        // Ahead of every hook, so nothing downstream sees an unchecked body.
        if self.sanitize != SanitizeMode.OFF {
            let why = sanitize_request(c.req, self.sanitize);
            if len(why) > 0 {
                return self.finish_route(c, r, respond_with(self.errors, "bad_request",
                    why + " is not allowed: a key may not start with $ or contain a dot",
                    c.request_id));
            }
        }
        let i = 0;
        while i < len(self.befores) {
            let b = self.befores[i];
            let stop = b(c);
            guard let resp = stop else {
                i = i + 1;
                continue;
            }
            return self.finish_route(c, r, resp);
        }
        let j = 0;
        while j < len(r.befores) {
            let rb = r.befores[j];
            let stop2 = rb(c);
            guard let resp2 = stop2 else {
                j = j + 1;
                continue;
            }
            return self.finish_route(c, r, resp2);
        }
        if r.ws >= 0 {
            return self.finish_route(c, r, ws_handshake(self, c, r));
        }
        let h = r.handler;
        if let ip = self.idem {
            if idem_method(c.req.method) {
                let st = idem_start(ip, c, r.pattern);
                if let stop = st.stop {
                    return self.finish_route(c, r, stop);
                }
                let resp = h(c);
                ip.finish(st, resp);
                return self.finish_route(c, r, resp);
            }
        }
        return self.finish_route(c, r, h(c));
    }

    // The route's own `after`s run first, then the router-wide ones:
    // the nearest hook to the handler is the innermost.
    fn finish_route(self: Router[S], c: Ctx[S], r: Route[S],
                    resp: http.Response) -> http.Response {
        let out = resp;
        let i = 0;
        while i < len(r.afters) {
            let a = r.afters[i];
            out = a(c, out);
            i = i + 1;
        }
        return self.finish(c, out);
    }

    fn finish(self: Router[S], c: Ctx[S],
              resp: http.Response) -> http.Response {
        let out = resp;
        // A response with no extra lines cannot already carry the id, and
        // the line is written lowercase as with_header would: the check
        // and with_header's own lowercasing each cost an allocation.
        if len(c.request_id) > 0 &&
           (len(out.extra) == 0 || !http.has_resp_header(out, "x-request-id")) {
            push(out.extra, "x-request-id: " + c.request_id);
        }
        if let lines = c.out {
            out = http.with_headers(out, lines);
        }
        let i = 0;
        while i < len(self.afters) {
            let a = self.afters[i];
            out = a(c, out);
            i = i + 1;
        }
        // After the afters, so the tag is of the body that is sent.
        if self.auto_etag && out.status == 200 && len(out.body) > 0 &&
           is_read(c.req.method) && !http.has_resp_header(out, "etag") {
            out = tag_response(c.header("if-none-match"), out);
        }
        // After the tag, which is of the uncompressed bytes (and made weak).
        if let z = self.gzip {
            out = maybe_gzip(z, c.header("accept-encoding"), c.req.method, out);
        }
        // Last, so every answer carries it -- a 404, a 422, a `before`'s
        // 401 -- unless an `after` already wrote its own.
        if self.cors.on && !http.has_resp_header(out, "access-control-allow-origin") {
            out = self.cors.apply(out, c.header("origin"));
        }
        return self.security.apply(out);
    }

    // The registry's codes, rendered with this request's id. A handler
    // reports a failure with `r.fail(c, "org.not_found")`, never by
    // writing JSON.
    pub fn fail(self: Router[S], c: Ctx[S], code: str) -> http.Response {
        return respond(c.errors, code, c.request_id);
    }

    pub fn fail_with(self: Router[S], c: Ctx[S], code: str,
                     detail: str) -> http.Response {
        return respond_with(c.errors, code, detail, c.request_id);
    }

    pub fn fail_fields(self: Router[S], c: Ctx[S], code: str,
                       fields: [FieldError]) -> http.Response {
        return respond_fields(c.errors, code, fields, c.request_id);
    }
}

// The empty Ctx contract, documented where it is enforced: never
// called by registration (probing user code at registration runs
// state counters and clocks -- the bug static_bytes exists to
// avoid). static_bytes takes caller-provided bytes AND the handler;
// only the bytes serve statically.
fn static_probe[S](state: S, errors: Registry) -> Ctx[S] {
    return Ctx[S] {
        state: state,
        req: http.Request {
            method: "",
            path: "",
            version: "HTTP/1.1",
            raw_headers: b"",
            body: b""
        },
        params: none,
        param1_name: "",
        param1_value: "",
        route: "",
        request_id: "",
        client_ip: "",
        out: none,
        locals: none,
        errors: errors,
        upgrade: none,
        deadline_ns: 0,
        cx: none
    };
}

// `Method.from_str` without the allocation: the frame path already
// holds the method bytes, and from_str builds on to_str + a string
// chain. Static dispatch only serves GET (only GET routes snapshot),
// so this answers Some(GET) for "GET" and None for everything else
// with zero allocs -- unknown verbs and non-GETs fall through to
// the dynamic path, which parses properly.
fn static_method(mname: str) -> opt[Method] {
    if mname == "GET" {
        return some(Method.GET);
    }
    return none;
}

pub fn join_methods(ms: [Method]) -> str {
    let out = "";
    let i = 0;
    while i < len(ms) {
        if i > 0 {
            out = out + ", ";
        }
        out = out + to_str(ms[i]);
        i = i + 1;
    }
    return out;
}

fn allow_extra(allow: [Method]) -> [str] {
    let out: [str] = [];
    push(out, "allow: " + join_methods(allow));
    return out;
}


// A prefix and the middleware that goes with it.
//
// Without groups, middleware is either global or written into the
// handler -- which is how a service ends up with `if path == "/health"
// || path == "/login"` at the top of its authentication hook, a list
// that is wrong the moment somebody adds a route. A group says it once:
//
//     let api = r.group("/api/v1");
//     api.before(require_token);           // everything below is guarded
//     api.get("/orgs/:id", show_org);
//     api.post("/orgs", create_org);
//
//     let admin = api.group("/admin");     // groups nest: /api/v1/admin
//     admin.before(require_admin);
//     admin.delete("/orgs/:id", drop_org);
//
// Middleware applies to the routes registered AFTER it, on that group,
// which is the rule every other framework uses and the only one that
// reads top to bottom.
pub gc struct Group[S] {
    router: Router[S],
    prefix: str,
    befores: [fn(Ctx[S]) -> opt[http.Response]],
    afters: [fn(Ctx[S], http.Response) -> http.Response],
}

fn join_prefix(a: str, b: str) -> str {
    let left = a;
    let lb = to_bytes(left);
    if len(lb) > 0 && lb[len(lb) - 1] == 47 {
        left = to_str(lb[0..len(lb) - 1]);
    }
    let right = b;
    let rb = to_bytes(right);
    if len(rb) == 0 {
        return left;
    }
    if rb[0] != 47 {
        right = "/" + right;
    }
    return left + right;
}

impl Group[S] {
    // A route takes a COPY of the middleware as it stands when it is
    // registered, so adding another hook later cannot silently change a
    // route that already exists. (Methods, not functions: a generic
    // function is not a thing slang has yet.)
    fn copied_befores(self: Group[S]) -> [fn(Ctx[S]) -> opt[http.Response]] {
        let out: [fn(Ctx[S]) -> opt[http.Response]] = [];
        let i = 0;
        while i < len(self.befores) {
            push(out, self.befores[i]);
            i = i + 1;
        }
        return out;
    }

    fn copied_afters(self: Group[S]) -> [fn(Ctx[S], http.Response) -> http.Response] {
        let out: [fn(Ctx[S], http.Response) -> http.Response] = [];
        let i = 0;
        while i < len(self.afters) {
            push(out, self.afters[i]);
            i = i + 1;
        }
        return out;
    }

    // A group inside this one: the prefixes join and the middleware
    // accumulates.
    pub fn group(self: Group[S], prefix: str) -> Group[S] {
        return Group[S] {
            router: self.router,
            prefix: join_prefix(self.prefix, prefix),
            befores: self.copied_befores(),
            afters: self.copied_afters()
        };
    }

    pub fn before(self: Group[S], f: fn(Ctx[S]) -> opt[http.Response]) -> int {
        push(self.befores, f);
        return len(self.befores);
    }

    pub fn after(self: Group[S], f: fn(Ctx[S], http.Response) -> http.Response) -> int {
        push(self.afters, f);
        return len(self.afters);
    }

    pub fn handle(self: Group[S], method: Method, pattern: str,
                  h: fn(Ctx[S]) -> http.Response) -> int {
        return self.router.handle_with(method,
                                       join_prefix(self.prefix, pattern), h,
                                       self.copied_befores(),
                                       self.copied_afters());
    }

    // r.websocket, under the group's prefix and with its hooks.
    pub fn websocket(self: Group[S], p: str, open: fn(Ctx[S]) -> http.Response,
                     w: WsRoute[S]) -> int {
        push(self.router.sockets, w);
        let n = self.handle(Method.GET, p, open);
        self.router.routes[n - 1].ws = len(self.router.sockets) - 1;
        return n;
    }

    pub fn get(self: Group[S], p: str, h: fn(Ctx[S]) -> http.Response) -> int {
        return self.handle(Method.GET, p, h);
    }
    pub fn head(self: Group[S], p: str, h: fn(Ctx[S]) -> http.Response) -> int {
        return self.handle(Method.HEAD, p, h);
    }
    pub fn post(self: Group[S], p: str, h: fn(Ctx[S]) -> http.Response) -> int {
        return self.handle(Method.POST, p, h);
    }
    pub fn put(self: Group[S], p: str, h: fn(Ctx[S]) -> http.Response) -> int {
        return self.handle(Method.PUT, p, h);
    }
    pub fn patch(self: Group[S], p: str, h: fn(Ctx[S]) -> http.Response) -> int {
        return self.handle(Method.PATCH, p, h);
    }
    pub fn delete(self: Group[S], p: str, h: fn(Ctx[S]) -> http.Response) -> int {
        return self.handle(Method.DELETE, p, h);
    }
    pub fn options(self: Group[S], p: str, h: fn(Ctx[S]) -> http.Response) -> int {
        return self.handle(Method.OPTIONS, p, h);
    }
}

// The earlier of a request deadline (0 for none) and ns from now, as an
// absolute time.mono() in ns.
fn earlier_deadline(deadline_ns: int, ns: int) -> int {
    let at = (time.mono() as int) + ns;
    if deadline_ns != 0 && deadline_ns < at {
        return deadline_ns;
    }
    return at;
}

impl Ctx[S] {
    fn clear_transient(self: Ctx[S], empty_req: http.Request,
                       no_lines: opt[[str]],
                       no_locals: opt[map[str]str],
                       no_socket: opt[Socket],
                       no_cx: opt[context.Context]) {
        self.req = empty_req;
        self.param1_name = "";
        self.param1_value = "";
        self.request_id = "";
        self.out = no_lines;
        self.locals = no_locals;
        self.upgrade = no_socket;
        self.cx = no_cx;
    }

    // When this request must be done by, for every call that waits:
    //
    //     zokor.query_all[User](pool, sql, args, c.deadline())
    //
    // Never, when the router has no request_timeout.
    pub fn deadline(self: Ctx[S]) -> until {
        if self.deadline_ns == 0 {
            return until_never();
        }
        return until_of(self.deadline_ns);
    }

    // The earlier of the request's deadline and ns from now: for a call
    // that should give up sooner than the request has to.
    pub fn deadline_within(self: Ctx[S], ns: int) -> until {
        return until_of(earlier_deadline(self.deadline_ns, ns));
    }

    // Nanoseconds left before the request's deadline (0 once passed), or
    // -1 without one: for a timeout another protocol carries, such as a
    // database statement_timeout or an outgoing grpc-timeout.
    pub fn remaining(self: Ctx[S]) -> int {
        if self.deadline_ns == 0 {
            return -1;
        }
        let left = self.deadline_ns - (time.mono() as int);
        if left < 0 {
            return 0;
        }
        return left;
    }

    // The request as a context.Context, for code that takes one: it ends
    // at the request's deadline, and it is cancelled ("released") when
    // the request ends, so a task the handler started to work for it
    // stops with it. Made on first call; a request that never calls this
    // allocates nothing for it.
    pub fn context(self: Ctx[S]) -> context.Context {
        if let k = self.cx {
            return k;
        }
        // A root of its own, not a child of one shared server context:
        // releasing a child walks its parent's list of children, so a
        // shared parent would cost every request time in proportion to
        // how many others are in flight.
        let k = context.with_deadline_at(context.background(), self.deadline_ns);
        self.cx = some(k);
        return k;
    }

    // Empty identifiers when tracing is off. Reserved __zokor_ locals
    // reuse the hook context without increasing every untraced Ctx.
    pub fn trace(self: Ctx[S]) -> TraceContext {
        return TraceContext { trace_id: self.local("__zokor_trace_id"),
            parent_id: self.local("__zokor_parent_id"), span_id: self.local("__zokor_span_id"),
            sampled: self.local("__zokor_sampled") == "1", state: self.local("__zokor_tracestate") };
    }

    pub fn trace_request(self: Ctx[S], req: httpc.Request) -> result[httpc.Request, str] {
        return trace_request(self.trace(), req);
    }

    pub fn logger(self: Ctx[S], log: Logger) -> TraceLogger {
        let bound = traced_logger(log, self.trace());
        bound.request_id = self.request_id;
        return bound;
    }

    pub fn param(self: Ctx[S], name: str) -> str {
        if len(self.param1_name) > 0 && self.param1_name == name {
            return self.param1_value;
        }
        guard let m = self.params else {
            return "";
        }
        if has(m, name) {
            return m[name];
        }
        return "";
    }

    pub fn param_int(self: Ctx[S], name: str, fallback: int) -> int {
        return to_int(self.param(name)) ?? fallback;
    }

    pub fn header(self: Ctx[S], name: str) -> str {
        return http.header(self.req, name) ?? "";
    }

    // Adds a header to whatever response this request ends with: the
    // handler's, or a `before`'s short-circuit, or an error. How a
    // `before` that lets the request through still puts a header on its
    // answer (a rate limit's remaining count, a refreshed cookie).
    pub fn add_header(self: Ctx[S], name: str, value: str) -> int {
        let line = strings.to_lower(name) + ": " + value;
        if let lines = self.out {
            push(lines, line);
            return len(lines);
        }
        let fresh: [str] = [line];
        self.out = some(fresh);
        return 1;
    }

    // The value of cookie `name`, "" when the request carried none.
    pub fn cookie(self: Ctx[S], name: str) -> str {
        let h = http.header(self.req, "cookie") ?? "";
        if len(h) == 0 {
            return "";
        }
        let all = parse_cookies(h);
        if has(all, name) {
            return all[name];
        }
        return "";
    }

    // Every cookie the request carried.
    pub fn cookies(self: Ctx[S]) -> map[str]str {
        return parse_cookies(http.header(self.req, "cookie") ?? "");
    }

    // What a `before` resolved, read by the handler: the user a token
    // belongs to, the tenant a subdomain names, the plan a customer is
    // on. The lookup happens once, at the edge, not in every handler.
    // Materialises locals on first write: none -> some({key: v}).
    pub fn set_local(self: Ctx[S], key: str, v: str) -> int {
        guard let m = self.locals else {
            let nm: map[str]str = {};
            nm[key] = v;
            self.locals = some(nm);
            return 1;
        }
        m[key] = v;
        self.locals = some(m);
        return len(m);
    }

    // The socket a WebSocket route's handshake is opening: put it in a
    // hub, set its locals. Only on a route registered with websocket()
    // (or socketio()); anywhere else it is a programming error.
    pub fn socket(self: Ctx[S]) -> Socket {
        guard let s = self.upgrade else {
            panic("c.socket() outside a WebSocket handshake: register the route with r.websocket");
        }
        return s;
    }

    // The 101 that accepts the upgrade. From the moment it is written the
    // connection belongs to the socket.
    pub fn accept_ws(self: Ctx[S]) -> http.Response {
        guard let s = self.upgrade else {
            panic("c.accept_ws() outside a WebSocket handshake: register the route with r.websocket");
        }
        s.accepted = true;
        return s.handshake;
    }

    pub fn local(self: Ctx[S], key: str) -> str {
        guard let m = self.locals else {
            return "";
        }
        if has(m, key) {
            return m[key];
        }
        return "";
    }

    pub fn has_local(self: Ctx[S], key: str) -> bool {
        guard let m = self.locals else {
            return false;
        }
        return has(m, key);
    }

    pub fn body_str(self: Ctx[S]) -> str {
        return to_str(self.req.body);
    }

    pub fn body_bytes(self: Ctx[S]) -> bytes {
        return self.req.body;
    }

    // The verb as a checked value. An unknown one never reaches a
    // handler (serve answers 501), so this cannot fail here.
    pub fn method(self: Ctx[S]) -> Method {
        return Method.from_str(self.req.method) ?? Method.GET;
    }

    // The verb exactly as the client sent it, for logs.
    pub fn method_str(self: Ctx[S]) -> str {
        return self.req.method;
    }

    pub fn path(self: Ctx[S]) -> str {
        return path.strip_query(self.req.path);
    }

    // One query parameter, percent-decoded, or "".
    pub fn query(self: Ctx[S], name: str) -> str {
        return path.query_get(path.query_of(self.req.path), name);
    }

    pub fn query_int(self: Ctx[S], name: str, fallback: int) -> int {
        let v = self.query(name);
        if len(v) == 0 {
            return fallback;
        }
        return to_int(v) ?? fallback;
    }

    // The bearer token without its scheme, or "".
    pub fn bearer(self: Ctx[S]) -> str {
        let h = self.header("authorization");
        let b = to_bytes(h);
        if len(b) < 8 {
            return "";
        }
        if to_str(b[0..7]) != "Bearer " {
            return "";
        }
        return to_str(b[7..len(b)]);
    }

    pub fn content_type(self: Ctx[S]) -> str {
        return self.header("content-type");
    }

    // The body as a JSON value, for a shape you have not declared.
    // A declared one goes through slang's `json.decode` with your
    // struct as the annotation, and `decode_failed` renders its error.
    pub fn json_body(self: Ctx[S]) -> result[Json, FormError] {
        return parse_body(self.content_type(), self.req.body);
    }

    // The multipart form this request carries, under the caller's
    // rules. The failure names a registered code, so a handler reports
    // it the same way it reports anything else.
    pub fn form(self: Ctx[S], rules: UploadRules) -> result[Form, FormError] {
        return parse_form(self.content_type(), self.req.body, rules);
    }

    // The same, refused unless the request is a POST/PUT/PATCH: a body
    // on a GET is a client doing something strange.
    pub fn upload(self: Ctx[S], rules: UploadRules) -> result[Form, FormError] {
        let m = self.method();
        if m != Method.POST && m != Method.PUT && m != Method.PATCH {
            return err(FormError {
                code: "method_not_allowed",
                detail: "a file upload must be POST, PUT or PATCH"
            });
        }
        return self.form(rules);
    }

    pub fn wants_close(self: Ctx[S]) -> bool {
        return http.wants_close(self.req);
    }
}

// The body decoded into a declared shape, in one call: the wire's
// camelCase keys become the struct's snake_case fields (slang's
// `json.decode`, same as writing it out by hand), and a decode failure
// is already the response to return, rendered through `decode_failed`
// against this router's own registry --
//
//     let r: result[CreateOrg, http.Response] = zokor.dto(c);
//     guard let body = r else let resp = err_of(r) {
//         return resp;
//     }
//
// instead of decoding, naming the registry, and rendering the failure
// separately in every handler that takes a body. A plain function, not
// a method on `Ctx[S]`: a generic method cannot yet declare a type
// parameter of its own beyond the struct's (`T` here, next to `Ctx`'s
// own `S`) -- see "Generic structs" in slang's README.
pub fn dto[S, T](c: Ctx[S]) -> result[T, http.Response] {
    let r: result[T, str] = json.decode(dto_text(c.body_bytes()));
    guard let v = r else let e = err_of(r) {
        return err(decode_failed(c.errors, e, c.request_id));
    }
    return ok(v);
}

// A query value that reads as a number or `true`/`false` is written
// into the object `query_as` builds bare; anything else is a quoted
// string. slang has no reflection, so there is no way to ask T what
// type each field wants and convert to just that -- this is the same
// trade `dto` doesn't have to make (a body already arrives typed), and
// it covers the common query shapes (str, int, float, bool fields)
// without one.
fn query_json_value(v: str) -> str {
    if v == "true" || v == "false" {
        return v;
    }
    let ir: result[int, str] = to_int(v);
    guard let _n = ir else {
        let fr: result[float, str] = to_float(v);
        guard let _f = fr else {
            return quote(v);
        }
        return v;
    }
    return v;
}

fn query_json(qs: str) -> str {
    let sb = builder.new_str();
    sb.write("{");
    let first = true;
    for k, v in path.query_all(qs) {
        if !first {
            sb.write(",");
        }
        first = false;
        sb.write(quote(k));
        sb.write(":");
        sb.write(query_json_value(v));
    }
    sb.write("}");
    return sb.finish();
}

// The query string bound into a declared shape, in one call, with the
// same field-level errors a bad body gets --
//
//     let r: result[Search, http.Response] = zokor.query_as(c);
//     guard let q = r else let resp = err_of(r) {
//         return resp;
//     }
//
// A missing field is an error the same way it is for `dto` unless T
// declares it `opt[...]`; there is no fallback value to reach for
// silently. A plain function for the same reason `dto` is one.
pub fn query_as[S, T](c: Ctx[S]) -> result[T, http.Response] {
    let r: result[T, str] = json.decode(snake_keys(query_json(path.query_of(c.req.path))));
    guard let v = r else let e = err_of(r) {
        return err(decode_failed(c.errors, e, c.request_id));
    }
    return ok(v);
}

// What the public serve calls hand back for a HEAD: the answer without
// its body. The routed calls keep the body, so the serve loop can frame
// its length (http.write_head) as RFC 9110 has a HEAD answer do.
fn head_dropped(method: str, resp: http.Response) -> http.Response {
    if method == "HEAD" {
        resp.body = to_bytes("");
    }
    return resp;
}
