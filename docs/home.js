/* The homepage: the dig, and the two things you can play with. */
(function () {
  "use strict";
  var $ = function (id) { return document.getElementById(id); };
  var calm = matchMedia("(prefers-reduced-motion: reduce)");
  var clamp = function (v, lo, hi) { return Math.max(lo, Math.min(hi, v)); };


  /* ---- the zokor on the surface ---- */
  var hero = $("hero-zokor"), body = hero.querySelector(".hero-body"), figure = body.querySelector("svg");
  var eyes = hero.querySelector(".z-eyes"), nose = hero.querySelector(".z-nose");
  var look = { x: 0, y: 0, tx: 0, ty: 0, on: false };
  function gaze() {
    look.x += (look.tx - look.x) * 0.16;
    look.y += (look.ty - look.y) * 0.16;
    eyes.setAttribute("transform", "translate(" + (look.x * 7).toFixed(2) + " " + (look.y * 5).toFixed(2) + ")");
    nose.setAttribute("transform", "translate(" + (look.x * 4).toFixed(2) + " " + (look.y * 3).toFixed(2) + ")");
    if (Math.abs(look.tx - look.x) + Math.abs(look.ty - look.y) > 0.01) requestAnimationFrame(gaze);
    else look.on = false;
  }
  if (matchMedia("(pointer: fine)").matches) {
    addEventListener("pointermove", function (event) {
      if (calm.matches || scrollY > innerHeight) return;
      var box = hero.getBoundingClientRect();
      var dx = event.clientX - (box.left + box.width / 2), dy = event.clientY - (box.top + box.height * 0.4);
      var far = Math.hypot(dx, dy) || 1, pull = Math.min(1, far / 220);
      look.tx = dx / far * pull;
      look.ty = dy / far * pull;
      if (!look.on) { look.on = true; requestAnimationFrame(gaze); }
    }, { passive: true });
  }
  function crumbs(parent, x, y, count, up) {
    for (var i = 0; i < count; i++) {
      var bit = document.createElement("span");
      bit.className = "crumb";
      parent.appendChild(bit);
      var dx = (Math.random() - 0.5) * 190, high = up * (0.6 + Math.random() * 0.7);
      var size = 0.5 + Math.random() * 0.9, turn = Math.random() * 400 - 200;
      var at = function (px, py, scale) { return "translate(" + px + "px," + py + "px) rotate(" + turn * scale + "deg) scale(" + size + ")"; };
      bit.animate([
        { transform: at(x, y, 0), opacity: 1, easing: "cubic-bezier(.2,.7,.4,1)" },
        { transform: at(x + dx * 0.6, y - high, 0.6), opacity: 1, offset: 0.45, easing: "cubic-bezier(.5,0,.9,.5)" },
        { transform: at(x + dx, y + 50, 1), opacity: 0 }
      ], { duration: 620 + Math.random() * 320 }).finished.then(function (bit) { bit.remove(); }.bind(null, bit), function () {});
    }
  }
  hero.addEventListener("click", function () {
    if (calm.matches) return;
    figure.getAnimations().forEach(function (animation) { animation.cancel(); });
    figure.animate([
      { transform: "none" }, { transform: "scale(1.14,.8)", offset: 0.16, easing: "cubic-bezier(.2,.8,.3,1)" },
      { transform: "translateY(-15%) scale(.93,1.1)", offset: 0.42, easing: "cubic-bezier(.6,0,.9,.6)" },
      { transform: "scale(1.09,.89)", offset: 0.66 }, { transform: "scale(.98,1.03)", offset: 0.83 }, { transform: "none" }
    ], { duration: 680 });
    var box = hero.getBoundingClientRect(), home = hero.parentElement.getBoundingClientRect();
    crumbs(hero.parentElement, box.left - home.left + box.width / 2, box.bottom - home.top, 9, 90);
  });

  /* ---- the tunnel ---- */
  var earth = $("earth"), svg = $("tunnel"), digger = $("digger"), nest = $("nest");
  var paths = svg.querySelectorAll("path");
  var table = [], length = 0, bottom = 0, top = 0;
  var y = 0, target = 0, running = false, last = 0, lastCrumb = 0;

  function plan() {
    var box = earth.getBoundingClientRect(), width = box.width, wide = width > 1040;
    top = box.top + scrollY;
    var mound = hero.getBoundingClientRect();
    var points = [{ x: mound.left + mound.width / 2, y: -40 }];
    document.querySelectorAll("[data-dig]").forEach(function (wrap, i) {
      var layer = wrap.closest(".layer").getBoundingClientRect(), side = wrap.dataset.dig;
      var start = layer.top - box.top, tall = layer.height;
      if (side === "end") {
        var hole = nest.getBoundingClientRect();
        points.push({ x: wide ? width * 0.8 : width * 0.9, y: start + 120 });
        points.push({ x: hole.left + hole.width / 2 + hole.width * 0.3, y: hole.top - box.top - 60 });
        points.push({ x: hole.left + hole.width / 2, y: hole.top - box.top + hole.height * 0.55 });
        return;
      }
      var inner = wrap.getBoundingClientRect(), x;
      if (!wide) x = width * (side === "l" ? 0.1 : 0.9);
      else if (side === "r") x = Math.min(inner.right - 200, (inner.left + 760 + width) / 2);
      else if (side === "l") x = Math.max(inner.left + 200, (inner.right - 760) / 2);
      else x = width - Math.max(20, (width - 1080) / 4);
      if (side === "r" && wrap.querySelector(".env")) x = Math.max(x, Math.min(width - 90, inner.left + 940));
      var sway = wide && side !== "c" ? 46 : 8;
      points.push({ x: x + sway, y: start + tall * 0.24 });
      points.push({ x: x - sway, y: start + tall * 0.52 });
      points.push({ x: x + sway * 0.6, y: start + tall * 0.8 });
    });
    var d = "M" + points[0].x + " " + points[0].y;
    for (var i = 1; i < points.length; i++) {
      var a = points[i - 1], b = points[i], mid = (b.y - a.y) * 0.5;
      d += "C" + a.x + " " + (a.y + mid) + " " + b.x + " " + (b.y - mid) + " " + b.x + " " + b.y;
    }
    svg.setAttribute("viewBox", "0 0 " + width + " " + box.height);
    paths.forEach(function (path) { path.setAttribute("d", d); });
    length = paths[0].getTotalLength();
    bottom = points[points.length - 1].y;
    table = [];
    for (var s = 0; s <= 400; s++) {
      var point = paths[0].getPointAtLength(length * s / 400);
      table.push({ x: point.x, y: point.y, l: length * s / 400 });
    }
    paths.forEach(function (path) { path.style.strokeDasharray = length; });
  }
  function find(depth) {
    var lo = 0, hi = table.length - 1;
    while (hi - lo > 1) { var m = (lo + hi) >> 1; if (table[m].y < depth) lo = m; else hi = m; }
    var a = table[lo], b = table[hi], t = clamp((depth - a.y) / (b.y - a.y || 1), 0, 1);
    return { x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t, l: a.l + (b.l - a.l) * t,
             turn: Math.atan2(b.x - a.x, b.y - a.y) };
  }
  function draw(speed) {
    var at = find(y), home = y > bottom - 26;
    paths.forEach(function (path) { path.style.strokeDashoffset = length - at.l; });
    digger.style.transform = "translate(" + at.x.toFixed(1) + "px," + at.y.toFixed(1) + "px) rotate(" + (-at.turn).toFixed(3) + "rad)";
    digger.classList.toggle("out", y > 30 && !home);
    nest.classList.toggle("home", home);
    digger.classList.toggle("digging", Math.abs(speed) > 1.2);
    return at;
  }
  function aim() {
    document.documentElement.classList.toggle("under", scrollY > top - 80);
    target = clamp(scrollY - top + innerHeight * 0.62, -40, bottom);
    var atEnd = scrollY + innerHeight > document.documentElement.scrollHeight - 160;
    if (atEnd) target = bottom;
    body.style.transform = "translateY(" + clamp(scrollY / (innerHeight * 0.3), 0, 1) * 100 + "%)";
  }
  function step(now) {
    var dt = Math.min(48, now - last || 16);
    last = now;
    var move = (target - y) * (1 - Math.exp(-dt / 110));
    y += move;
    var at = draw(move);
    if (move > 5 && now - lastCrumb > 85 && y > 60) {
      lastCrumb = now;
      crumbs(earth, at.x, at.y + 30, 2, 34);
    }
    if (Math.abs(target - y) > 0.4) requestAnimationFrame(step);
    else { running = false; y = target; draw(0); }
  }
  function go() {
    if (calm.matches) { document.documentElement.classList.toggle("under", scrollY > top - 80); return; }
    aim();
    if (!running) { running = true; last = 0; requestAnimationFrame(step); }
  }
  function settle() {
    plan();
    if (calm.matches) { y = bottom; draw(0); digger.classList.remove("out"); return; }
    aim();
    if (Math.abs(target - y) > innerHeight) y = target;
    draw(0);
    go();
  }
  settle();
  addEventListener("scroll", go, { passive: true });
  calm.addEventListener("change", settle);
  var replan;
  new ResizeObserver(function () { clearTimeout(replan); replan = setTimeout(settle, 90); }).observe(earth);

  /* ---- the three parts of a service ---- */
  var sample = $("sample"), rows = sample.querySelectorAll(".ln"), parts = $("parts").querySelectorAll("button");
  var pinned = null;
  function light(button) {
    var range = button ? button.dataset.lines.split("-").map(Number) : null;
    sample.classList.toggle("focus", !!range);
    rows.forEach(function (row, i) { row.classList.toggle("on", !!range && i + 1 >= range[0] && i + 1 <= range[1]); });
    parts.forEach(function (part) { part.setAttribute("aria-pressed", String(part === button)); });
  }
  parts.forEach(function (part) {
    part.addEventListener("click", function () { pinned = pinned === part ? null : part; light(pinned); });
    part.addEventListener("pointerenter", function (event) { if (event.pointerType === "mouse") light(part); });
    part.addEventListener("pointerleave", function (event) { if (event.pointerType === "mouse") light(pinned); });
  });

  /* ---- follow a request ---- */
  var recorded = JSON.parse($("recorded").textContent);
  var why = {
    "good": "Every stop ran. The body fitted the struct and its values were fine, so the handler created the order.",
    "no-token": "The before hook stopped it, so your handler never ran.",
    "bad-values": "The handler checked the values and reported both problems together.",
    "wrong-type": "The body did not fit the struct. The answer names the field, and the handler wrote no code for that.",
    "no-route": "Nothing is registered at /api/oders, so there was nothing to check. After hooks still run."
  };
  var stoppedAt = { "no-token": "before", "bad-values": "handler", "wrong-type": "handler", "no-route": "router" };
  var pipe = $("pipe"), parcel = $("parcel"), answer = $("answer");
  var stops = Array.from(pipe.querySelectorAll(".stop")), buttons = document.querySelectorAll("[data-case]");
  var timers = [];
  function paint(target, json) {
    target.textContent = "";
    json.split(/("(?:\\.|[^"\\])*"(?=:)|"(?:\\.|[^"\\])*"|\b\d+\b)/).forEach(function (piece, i, all) {
      var span = document.createElement("span");
      if (i % 2) span.className = piece[0] !== '"' ? "tok-number" : (all[i + 1] || "")[0] === ":" ? "tok-type" : "tok-string";
      span.textContent = piece;
      target.appendChild(span);
    });
  }
  function result(it) {
    $("sent").textContent = "POST " + it.path + "  " + it.sent;
    var status = $("status");
    status.textContent = it.status;
    status.classList.toggle("bad", it.status >= 400);
    paint($("answer-body"), JSON.stringify(JSON.parse(it.body), null, 2)
      .replace(/\{\s*("field": "[^"]*"),\s*("reason": "[^"]*")\s*\}/g, "{ $1, $2 }"));
    $("why").textContent = why[it.name];
    answer.classList.remove("waiting");
  }
  function send(name, still) {
    var it = recorded.requests.find(function (entry) { return entry.name === name; });
    timers.forEach(clearTimeout);
    timers = [];
    buttons.forEach(function (button) { button.setAttribute("aria-pressed", String(button.dataset.case === name)); });
    stops.forEach(function (stop) { stop.classList.remove("ran", "stopped", "skipped"); });
    var mark = function (stop) {
      var id = stop.dataset.stop;
      var ran = id === "router" || it.trace.indexOf(id) >= 0;
      stop.classList.add(stoppedAt[name] === id ? "stopped" : ran ? "ran" : "skipped");
    };
    if (still || calm.matches) { stops.forEach(mark); result(it); return; }
    answer.classList.add("waiting");
    var origin = pipe.getBoundingClientRect().left;
    var centre = function (stop) { var box = stop.getBoundingClientRect(); return box.left - origin + box.width / 2; };
    parcel.style.transition = "none";
    parcel.style.transform = "translateX(" + (centre(stops[0]) - 60) + "px)";
    parcel.classList.add("moving");
    parcel.getBoundingClientRect();
    parcel.style.transition = "";
    stops.forEach(function (stop, i) {
      timers.push(setTimeout(function () { parcel.style.transform = "translateX(" + centre(stop) + "px) rotate(" + i * 90 + "deg)"; }, i * 460 + 20));
      timers.push(setTimeout(mark, i * 460 + 380, stop));
    });
    timers.push(setTimeout(function () { parcel.classList.remove("moving"); result(it); }, stops.length * 460 + 40));
  }
  buttons.forEach(function (button) { button.addEventListener("click", function () { send(button.dataset.case); }); });
  send("good", true);
  var watch = new IntersectionObserver(function (seen) {
    if (seen[0].isIntersecting) { watch.disconnect(); if (!timers.length) send("good"); }
  }, { threshold: 0.8 });
  watch.observe(pipe);

  /* ---- break a setting ---- */
  var switches = document.querySelectorAll("[data-env]"), out = $("env-out");
  var report = recorded.config.split("\n");
  function startUp() {
    var lines = report.slice(1).filter(function (line) {
      return Array.from(switches).some(function (box) { return box.checked && line.trim().indexOf(box.dataset.env + " ") === 0; });
    });
    switches.forEach(function (box) {
      var value = box.parentElement.querySelector("b");
      value.textContent = (box.checked ? value.dataset.bad : value.dataset.good) || "\u00a0";
    });
    var add = function (text, kind) {
      var span = document.createElement("span");
      span.className = kind;
      span.textContent = text + "\n";
      out.appendChild(span);
    };
    out.textContent = "";
    if (lines.length) {
      add(report[0], "");
      lines.forEach(function (line) { add(line, "bad"); });
    } else add("[zokor] 51734  - 2026-12-22 18:47:01.123Z     LOG [Server] Listening on :8080", "fine");
  }
  switches.forEach(function (box) { box.addEventListener("change", startUp); });
  startUp();
})();
