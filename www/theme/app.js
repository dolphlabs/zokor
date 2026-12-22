/* Search, theme, copying and the reading guide. Every page is complete
 * without this file: it is all rendered into the HTML by build.py. */
(function () {
  "use strict";
  var html = document.documentElement;
  var root = document.body.dataset.root;
  var calm = matchMedia("(prefers-reduced-motion: reduce)");
  var $ = function (id) { return document.getElementById(id); };

  /* theme: the new one spreads out from the button */
  $("theme").addEventListener("click", function (event) {
    var dark = html.dataset.theme ? html.dataset.theme === "dark"
      : matchMedia("(prefers-color-scheme: dark)").matches;
    var next = dark ? "light" : "dark";
    function apply() {
      html.dataset.theme = next;
      try { localStorage.setItem("zokor-theme", next); } catch (error) {}
    }
    if (!document.startViewTransition || calm.matches) { apply(); return; }
    var box = event.currentTarget.getBoundingClientRect();
    var x = box.left + box.width / 2, y = box.top + box.height / 2;
    var reach = Math.hypot(Math.max(x, innerWidth - x), Math.max(y, innerHeight - y));
    html.classList.add("theming");
    var change = document.startViewTransition(apply);
    change.ready.then(function () {
      html.animate(
        { clipPath: ["circle(0 at " + x + "px " + y + "px)", "circle(" + reach + "px at " + x + "px " + y + "px)"] },
        { duration: 480, easing: "cubic-bezier(.77,0,.175,1)", pseudoElement: "::view-transition-new(root)" });
    }).catch(function () {});
    change.finished.finally(function () { html.classList.remove("theming"); });
  });

  /* the page list: a drawer on small screens, and it keeps its place */
  var side = $("side"), menu = $("menu");
  if (side) {
    var key = "zokor-side:" + side.getAttribute("aria-label");
    var current = side.querySelector("[aria-current]");
    try { side.scrollTop = Number(sessionStorage.getItem(key)) || 0; } catch (error) {}
    if (current) {
      var at = current.offsetTop - side.scrollTop;
      if (at < 40 || at > side.clientHeight - 80) side.scrollTop = current.offsetTop - side.clientHeight / 3;
    }
    addEventListener("pagehide", function () {
      try { sessionStorage.setItem(key, side.scrollTop); } catch (error) {}
    });
    var scrim = document.createElement("div");
    scrim.className = "side-scrim";
    side.after(scrim);
    var drawer = function (open) {
      side.classList.toggle("open", open);
      scrim.classList.toggle("open", open);
      menu.setAttribute("aria-expanded", String(open));
      menu.setAttribute("aria-label", open ? "Close the page list" : "Open the page list");
      if (open) (current || side.querySelector("a")).focus({ preventScroll: true });
    };
    menu.addEventListener("click", function () { drawer(!side.classList.contains("open")); });
    scrim.addEventListener("click", function () { drawer(false); });
    side.addEventListener("click", function (event) { if (event.target.closest("a")) drawer(false); });
    document.addEventListener("keydown", function (event) {
      if (event.key === "Escape" && side.classList.contains("open")) { drawer(false); menu.focus(); }
    });
  }

  /* copying */
  document.addEventListener("click", function (event) {
    var button = event.target.closest(".copy");
    if (button) {
      var code = button.closest(".code").querySelector("code").textContent;
      navigator.clipboard.writeText(code).then(function () {
        button.classList.add("done");
        button.setAttribute("aria-label", "Copied");
        clearTimeout(button.timer);
        button.timer = setTimeout(function () {
          button.classList.remove("done");
          button.setAttribute("aria-label", "Copy code");
        }, 1600);
      });
      return;
    }
    var page = event.target.closest("[data-copy-page]");
    if (page) {
      var label = page.querySelector("span"), was = page.dataset.label || (page.dataset.label = label.textContent);
      fetch(page.dataset.copyPage).then(function (response) {
        if (!response.ok) throw new Error(response.status);
        return response.text();
      }).then(function (text) { return navigator.clipboard.writeText(text); })
        .then(function () { label.textContent = "Copied"; }, function () { label.textContent = "Could not copy"; })
        .then(function () { setTimeout(function () { label.textContent = was; }, 1600); });
    }
  });

  /* "On this page": the digger is wherever you are reading */
  var run = document.querySelector(".toc-run");
  if (run) {
    var links = Array.from(run.querySelectorAll("nav a"));
    var heads = links.map(function (link) { return $(decodeURIComponent(link.hash.slice(1))); });
    var digger = run.querySelector(".toc-digger"), dug = run.querySelector(".toc-tunnel i");
    var waiting = false;
    var read = function () {
      waiting = false;
      var line = 130, here = -1, part = 0;
      heads.forEach(function (head, index) { if (head.getBoundingClientRect().top <= line) here = index; });
      var atEnd = scrollY + innerHeight >= html.scrollHeight - 4;
      if (atEnd) here = links.length - 1;
      else if (here >= 0) {
        var top = heads[here].getBoundingClientRect().top;
        var next = heads[here + 1] ? heads[here + 1].getBoundingClientRect().top : top + 600;
        part = Math.min(1, (line - top) / Math.max(1, next - top));
      }
      links.forEach(function (link, index) { link.classList.toggle("here", index === Math.max(here, 0)); });
      var span = function (index) { return links[index].offsetTop + links[index].offsetHeight / 2; };
      var from = span(Math.max(here, 0));
      var to = links[here + 1] && here >= 0 ? span(here + 1) : from;
      var y = from + (to - from) * part;
      digger.style.transform = "translateY(" + (y - 4) + "px)";
      dug.style.transform = "translateY(" + (y - run.offsetHeight) + "px)";
    };
    var ask = function () { if (!waiting) { waiting = true; requestAnimationFrame(read); } };
    addEventListener("scroll", ask, { passive: true });
    addEventListener("resize", ask);
    read();
  }

  /* API filter */
  var filter = $("api-filter");
  if (filter) {
    var modules = Array.from(document.querySelectorAll(".api-module")).map(function (section) {
      return { el: section, items: Array.from(section.querySelectorAll(".api-item")).map(function (item) {
        return { el: item, text: item.textContent.toLowerCase() };
      }) };
    });
    var narrow = function () {
      var words = filter.value.toLowerCase().split(/\s+/).filter(Boolean), total = 0;
      modules.forEach(function (module) {
        var shown = 0;
        module.items.forEach(function (item) {
          var match = words.every(function (word) { return item.text.indexOf(word) >= 0; });
          item.el.hidden = !match;
          if (match) shown += 1;
        });
        module.el.hidden = !shown;
        total += shown;
      });
      $("api-count").textContent = words.length ? (total ? total + " match" + (total === 1 ? "" : "es") : "Nothing matches") : "";
    };
    filter.addEventListener("input", narrow);
  }

  /* search */
  var dialog = $("search"), input = $("search-input"), list = $("search-results");
  var index, chosen = 0;
  function load() {
    return index || (index = fetch(root + "search.json").then(function (response) {
      if (!response.ok) throw new Error(response.status);
      return response.json();
    }).catch(function (error) { index = null; throw error; }));
  }
  function open() {
    if (dialog.open) return;
    dialog.showModal();
    input.select();
    load().then(show, show);
  }
  function score(entry, words) {
    var title = entry.t.toLowerCase(), page = (entry.p || "").toLowerCase(), text = (entry.x || "").toLowerCase();
    var total = 0;
    for (var i = 0; i < words.length; i++) {
      var word = words[i], points = 0;
      if (title === word) points = 60;
      else if (title.indexOf(word) === 0) points = 40;
      else if (title.indexOf(word) > 0) points = 26;
      else if (page.indexOf(word) >= 0) points = 14;
      else if (text.indexOf(word) >= 0) points = 6;
      if (!points) return 0;
      total += points;
    }
    if (entry.g === "API") total -= 8;
    else if (!entry.p) total += 8;
    return total;
  }
  function marked(parent, text, words) {
    var pattern = words.map(function (word) { return word.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"); }).join("|");
    text.split(pattern ? new RegExp("(" + pattern + ")", "ig") : /$^/).forEach(function (piece, i) {
      if (i % 2) { var mark = document.createElement("mark"); mark.textContent = piece; parent.appendChild(mark); }
      else parent.appendChild(document.createTextNode(piece));
    });
  }
  function snippet(text, words) {
    var low = text.toLowerCase(), at = Math.min.apply(null, words.map(function (word) {
      var i = low.indexOf(word); return i < 0 ? 1e9 : i;
    }));
    return at > 40 && at < 1e9 ? "…" + text.slice(text.indexOf(" ", at - 32) + 1, at + 120) : text.slice(0, 150);
  }
  function note(text) {
    var p = document.createElement("p");
    p.className = "search-note";
    p.textContent = text;
    list.replaceChildren(p);
  }
  function show() {
    var query = input.value.trim(), words = query.toLowerCase().split(/\s+/).filter(Boolean);
    load().then(function (entries) {
      if (query !== input.value.trim()) return;
      var hits = words.length
        ? entries.map(function (entry) { return { e: entry, s: score(entry, words) }; })
            .filter(function (hit) { return hit.s > 0; })
            .sort(function (a, b) { return b.s - a.s; }).slice(0, 14).map(function (hit) { return hit.e; })
        : ["guide/first-service", "guide/routing", "guide/errors", "guide/postgres", "guide/jobs", "guide/settings"]
            .map(function (url) { return entries.find(function (entry) { return entry.u === url; }); }).filter(Boolean);
      if (!hits.length) { note("Nothing found for “" + query + "”. Try one word, such as “cookie” or “deadline”."); return; }
      list.replaceChildren.apply(list, hits.map(function (entry, i) {
        var link = document.createElement("a");
        link.className = "hit";
        link.id = "hit-" + i;
        link.href = root + entry.u;
        link.setAttribute("role", "option");
        link.tabIndex = -1;
        var where = document.createElement("small");
        where.textContent = entry.p || entry.g;
        var title = document.createElement("b");
        marked(title, entry.t, words);
        var text = document.createElement("p");
        marked(text, snippet(entry.x || "", words), words);
        link.append(where, title, text);
        return link;
      }));
      choose(0);
    }, function () { note("Search could not load. Check your connection and try again."); });
  }
  function choose(i) {
    var hits = list.querySelectorAll(".hit");
    if (!hits.length) return;
    chosen = (i + hits.length) % hits.length;
    hits.forEach(function (hit, n) { hit.setAttribute("aria-selected", String(n === chosen)); });
    hits[chosen].scrollIntoView({ block: "nearest" });
    input.setAttribute("aria-activedescendant", hits[chosen].id);
  }
  $("search-open").addEventListener("click", open);
  $("search-open").addEventListener("pointerenter", function () { load().catch(function () {}); }, { once: true });
  document.querySelectorAll("[data-open-search]").forEach(function (button) { button.addEventListener("click", open); });
  input.addEventListener("input", show);
  list.addEventListener("pointermove", function (event) {
    var hit = event.target.closest(".hit");
    if (hit && hit.getAttribute("aria-selected") !== "true") choose(Array.from(list.children).indexOf(hit));
  });
  list.addEventListener("click", function (event) { if (event.target.closest(".hit")) dialog.close(); });
  dialog.addEventListener("click", function (event) { if (event.target === dialog) dialog.close(); });
  dialog.addEventListener("keydown", function (event) {
    if (event.key === "ArrowDown") { event.preventDefault(); choose(chosen + 1); }
    else if (event.key === "ArrowUp") { event.preventDefault(); choose(chosen - 1); }
    else if (event.key === "Enter" && document.activeElement === input) {
      event.preventDefault();
      var hit = list.querySelectorAll(".hit")[chosen];
      if (hit) hit.click();
    }
  });
  document.addEventListener("keydown", function (event) {
    var typing = /^(INPUT|TEXTAREA|SELECT)$/.test(document.activeElement.tagName);
    if ((event.key === "/" && !typing && !event.metaKey && !event.ctrlKey) ||
        (event.key.toLowerCase() === "k" && (event.metaKey || event.ctrlKey))) {
      event.preventDefault();
      open();
    }
  });
})();
