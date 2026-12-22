// Startup, and nothing else: read the configuration once, open the
// database, build the app state, mount every feature's routes, serve
// until SIGTERM.
import "zokor";
import "platform/app" as app;
import "platform/config" as config;
import "platform/db" as db;
// zokor:imports -- `zokor add feature` adds each feature's server

let cfg = zokor.load_config();
let settings = config.settings_from(cfg);
guard let _ok = zokor.check(cfg) else |e| {
    println(e);
    exit(2);
}
guard let pool = db.open(cfg) else |e| {
    println("cannot open the database: " + e);
    exit(1);
}
guard let state = app.build(settings, pool) else |e| {
    println("cannot start: " + e);
    exit(1);
}
let r = zokor.new_router(state);
r.health();
// zokor:mount
let served = zokor.listen_and_serve_with(r, settings.port, settings.server);
guard let _done = served else {
    exit(1);
}
