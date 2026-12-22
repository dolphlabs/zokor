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
