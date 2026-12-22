#!/usr/bin/env python3
"""Build the Zokor documentation site from the repository's own sources.

www/content/ holds the guide, one Markdown file per page, in the order that
www/content/nav.txt lists them. docs/api.txt supplies the signatures
generated from zokor/, examples/ the runnable programs, and
www/demo/recorded.json the answers shown on the homepage. The build uses only
Python's standard library and writes the static site into docs/ without
removing the API and agent-guide files already there.

Usage: python3 www/build.py [--out docs] [--check]
"""

import argparse
import hashlib
import html
import json
import re
import sys
from pathlib import Path
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parent.parent
WWW = ROOT / "www"
CONTENT = WWW / "content"
DEFAULT_OUT = ROOT / "docs"
SITE_URL = "https://zokor.dolphlabs.com/"
GITHUB = "https://github.com/dolphlabs/zokor"
GITHUB_SOURCE = GITHUB + "/blob/main/"
TAGLINE = "A backend framework for slang."

# Pages of the site before the guide was split up, and where each went.
REDIRECTS = {
    "guide/start": "guide/first-service",
    "guide/http": "guide/routing",
    "guide/data": "guide/postgres",
    "guide/operations": "guide/server",
    "guide/realtime": "guide/websockets",
    "guide/architecture": "guide/project-layout",
}

EXAMPLE_PAGES = [
    {"name": "hello", "path": "examples/hello.html", "title": "Hello service",
     "seo_title": "Hello, an example service | zokor",
     "description": (
         "Routes, settings, errors, request bodies and uploads in one file, with a "
         "small client that calls each of them."),
     "command": "make example", "files": ["examples/hello/main.sl"]},
    {"name": "chat", "path": "examples/chat.html", "title": "Chat service",
     "seo_title": "Chat with WebSockets and Socket.IO | zokor",
     "description": (
         "One chat room shared by WebSocket and Socket.IO clients, with names, "
         "joining, leaving and replies."),
     "command": "make example-chat", "files": ["examples/chat/main.sl"]},
    {"name": "ports", "path": "examples/ports.html", "title": "Ports and fakes",
     "seo_title": "Ports and fakes, an example service | zokor",
     "description": (
         "A stock service that keeps its rules apart from its storage, so tests "
         "can swap the database for a fake."),
     "command": "make example-ports", "files": []},
]

ASSETS = {
    "zokor-icon-64.png": (64, 64),
    "zokor-icon-180.png": (180, 180),
    "zokor-card-1200x630.jpg": (1200, 630),
}
FONTS = ["bagel-fat-one.woff2", "figtree.woff2", "jetbrains-mono.woff2",
         "OFL-bagelfatone.txt", "OFL-figtree.txt", "OFL-jetbrainsmono.txt"]

SLANG_KEYWORDS = {
    "let", "fn", "if", "else", "while", "return", "true", "false", "pub",
    "import", "guard", "for", "in", "as", "struct", "gc", "own", "mut",
    "impl", "extern", "link", "spawn", "break", "continue", "unsafe",
    "select", "switch", "case", "default",
}
SLANG_TYPES = {
    "int", "float", "str", "bool", "bytes", "i8", "i16", "i32", "i64",
    "u8", "u16", "u32", "u64", "f32", "map", "opt", "result", "duration",
    "rawptr", "arena", "chan", "join", "wire", "until", "fault", "peer",
    "trip", "mutex", "void", "ptr",
}
SLANG_BUILTINS = {
    "println", "print", "len", "push", "pop", "to_str", "inspect", "to_bytes",
    "some", "none", "ok", "err", "err_of", "exit", "make_chan",
    "chan_send", "chan_recv", "chan_close", "make_mutex", "mutex_lock",
    "mutex_unlock", "mutex_trylock", "join_wait", "spawn", "nullptr",
    "arena_new", "until_of", "until_never", "until_hit", "bytes_ptr",
    "to_le", "to_be", "from_le", "from_be", "has", "del",
}
TOKEN = re.compile(r"""
    (?P<comment>//[^\n]*)
  | (?P<string>"(?:\\.|[^"\\])*")
  | (?P<number>\b\d[\w.]*\b)
  | (?P<word>[A-Za-z_][A-Za-z0-9_]*)
  | (?P<op>[{}()\[\];,.:=+\-*/%<>!&|^~?])
""", re.VERBOSE)

SHELL_TOKEN = re.compile(r"""
    (?P<comment>(?:(?<=\s)|^)\#[^\n]*)
  | (?P<string>"(?:\\.|[^"\\])*"|'[^']*')
  | (?P<keyword>^(?:curl|zokor|slangc|make|cd|cp|git|npm)\b|(?<=\|\ )sh\b)
  | (?P<number>(?<=\s)--?[A-Za-z][\w-]*)
""", re.VERBOSE | re.MULTILINE)
JSON_TOKEN = re.compile(r"""
    (?P<type>"(?:\\.|[^"\\])*"(?=\s*:))
  | (?P<string>"(?:\\.|[^"\\])*")
  | (?P<number>-?\b\d[\d.eE+-]*\b|\b(?:true|false|null)\b)
""", re.VERBOSE)
ENV_TOKEN = re.compile(r"""
    (?P<comment>^\#[^\n]*)
  | (?P<type>^[A-Za-z][\w-]*(?=[=:]))
""", re.VERBOSE | re.MULTILINE)
SQL_TOKEN = re.compile(r"""
    (?P<comment>--[^\n]*)
  | (?P<keyword>\b(?:create|table|update|set|where|select|from|insert|into|values|
        order|by|limit|not|null|unique|primary|key|generated|always|as|identity)\b)
  | (?P<type>\b(?:bigint|text|int|timestamptz)\b)
  | (?P<number>\$?\b\d+\b)
""", re.VERBOSE)
JS_TOKEN = re.compile(r"""
    (?P<comment>//[^\n]*)
  | (?P<string>"(?:\\.|[^"\\])*")
  | (?P<keyword>\b(?:const|let|function|return|new)\b)
""", re.VERBOSE)
LANGUAGES = {"sh": SHELL_TOKEN, "json": JSON_TOKEN, "env": ENV_TOKEN,
             "http": ENV_TOKEN, "sql": SQL_TOKEN, "js": JS_TOKEN}


def read_markdown(path):
    return path.read_text(encoding="utf-8").splitlines()


def read_nav():
    """nav.txt: a `# Group` line, then the slugs of its pages in order."""
    groups = []
    for line in read_markdown(CONTENT / "nav.txt"):
        line = line.strip()
        if line.startswith("# "):
            groups.append((line[2:].strip(), []))
        elif line:
            groups[-1][1].append(line)
    listed = [slug for _, slugs in groups for slug in slugs]
    present = {path.stem for path in CONTENT.glob("*.md")}
    if len(listed) != len(set(listed)) or set(listed) != present:
        raise ValueError("content/nav.txt and content/*.md differ (unlisted: %s; missing: %s)" % (
            ", ".join(sorted(present - set(listed))) or "none",
            ", ".join(sorted(set(listed) - present)) or "none"))
    return groups


def read_page(slug):
    """A content page: `key: value` lines between two `---`, then Markdown."""
    lines = read_markdown(CONTENT / (slug + ".md"))
    if not lines or lines[0] != "---" or "---" not in lines[1:]:
        raise ValueError("content/%s.md has no front matter" % slug)
    end = lines.index("---", 1)
    meta = {}
    for line in lines[1:end]:
        key, _, value = line.partition(":")
        meta[key.strip()] = value.strip()
    for key in ("title", "description"):
        if not meta.get(key):
            raise ValueError("content/%s.md has no %s" % (slug, key))
    meta["slug"] = slug
    meta["path"] = "guide/%s.html" % slug
    meta["lines"] = lines[end + 1:]
    meta["api"] = [name.strip() for name in meta.get("api", "").split(",") if name.strip()]
    return meta


def slugify(text):
    text = re.sub(r"`", "", text).lower()
    return re.sub(r"[^a-z0-9]+", "-", text).strip("-") or "section"


def unique_id(text, used):
    base = slugify(text)
    value = base
    suffix = 2
    while value in used:
        value = "%s-%d" % (base, suffix)
        suffix += 1
    used.add(value)
    return value


def example_anchor(relative_path):
    return "source-" + slugify(relative_path)


def site_href(target, root):
    """Links between content pages are written `page.md#section`, so they also
    work when the file is read on GitHub; `/path` is a path on this site."""
    target = target.strip()
    parsed = urlsplit(target)
    if parsed.scheme or parsed.netloc:
        return target if parsed.scheme in ("http", "https", "mailto") else "#"
    if target.startswith("#"):
        return target
    if target.startswith("/"):
        return root + target[1:]
    path, marker, fragment = target.partition("#")
    if path.endswith(".md") and (CONTENT / path).is_file():
        return root + "guide/" + path[:-3] + marker + fragment
    raise ValueError("link to unknown page: %s" % target)


def inline(markdown, root, current_path):
    codes = []
    links = []

    def hold_code(match):
        codes.append(match.group(1))
        return "\x00C%d\x00" % (len(codes) - 1)

    def hold_link(match):
        label = html.escape(match.group(1))   # its code spans are put back below
        href = site_href(match.group(2), root)
        external = urlsplit(href).scheme in ("http", "https")
        rel = ' rel="noopener"' if external else ""
        links.append('<a href="%s"%s>%s</a>' % (
            html.escape(href, quote=True), rel, label))
        return "\x00L%d\x00" % (len(links) - 1)

    markdown = re.sub(r"`([^`]+)`", hold_code, markdown)
    markdown = re.sub(r"\[([^]]+)\]\(([^)\s]+)\)", hold_link, markdown)
    escaped = html.escape(markdown)
    escaped = re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", escaped)
    escaped = re.sub(r"(?<![\w*])\*([^*\n]+)\*(?![\w*])", r"<em>\1</em>", escaped)
    escaped = re.sub(r"\x00L(\d+)\x00", lambda m: links[int(m.group(1))], escaped)
    escaped = re.sub(r"\x00C(\d+)\x00", lambda m: "<code>%s</code>" %
                     html.escape(codes[int(m.group(1))]), escaped)
    return escaped


def fence_info(info):
    """```slang runs title=main.sl -> ("slang", {"runs": "", "title": "main.sl"})"""
    words = info.split()
    options = {}
    for word in words[1:]:
        key, _, value = word.partition("=")
        options[key] = value
    return (words[0] if words else ""), options


def highlight(code, language):
    if language in LANGUAGES:
        out, position = [], 0
        for match in LANGUAGES[language].finditer(code):
            out.append(html.escape(code[position:match.start()]))
            out.append('<span class="tok-%s">%s</span>' % (
                match.lastgroup, html.escape(match.group(0))))
            position = match.end()
        out.append(html.escape(code[position:]))
        return "".join(out)
    if language not in ("slang", "sl"):
        return html.escape(code)
    out = []
    position = 0
    for match in TOKEN.finditer(code):
        out.append(html.escape(code[position:match.start()]))
        position = match.end()
        token = match.group(0)
        kind = match.lastgroup
        cls = None
        if kind == "comment":
            cls = "tok-comment"
        elif kind == "string":
            cls = "tok-string"
        elif kind == "number":
            cls = "tok-number"
        elif kind == "word":
            if token in SLANG_KEYWORDS:
                cls = "tok-keyword"
            elif token in SLANG_TYPES:
                cls = "tok-type"
            elif token in SLANG_BUILTINS:
                cls = "tok-builtin"
            elif code[match.end():match.end() + 1] == "(":
                cls = "tok-function"
        escaped = html.escape(token)
        out.append('<span class="%s">%s</span>' % (cls, escaped) if cls else escaped)
    out.append(html.escape(code[position:]))
    return "".join(out)



COPY_BUTTON = (
    '<button class="copy" type="button" aria-label="Copy code">'
    '<svg viewBox="0 0 20 20" aria-hidden="true"><path class="copy-sheet" '
    'd="M7 6.5h7.5a1 1 0 0 1 1 1V16a1 1 0 0 1-1 1H7a1 1 0 0 1-1-1V7.5a1 1 0 0 1 1-1Z'
    'M4 13V4a1 1 0 0 1 1-1h7"/><path class="copy-tick" d="m4.5 10.5 4 4 7.5-8.5"/></svg></button>')


def code_block(code, language, label=""):
    names = {"sh": "Terminal", "json": "JSON", "env": ".env", "sql": "SQL",
             "js": "In the browser", "http": "Response headers"}
    label = label or names.get(language, "")
    return (
        '<figure class="code%s"><figcaption class="code-head"><span>%s</span>%s</figcaption>'
        '<pre tabindex="0"><code class="language-%s">%s</code></pre></figure>' %
        ("" if label else " plain", html.escape(label), COPY_BUTTON,
         html.escape(language or "text"), highlight(code, language)))


LIST_MARKER = re.compile(r"^(\s*)([-*]|\d+\.)\s+(.*)$")


def md_to_html(lines, root, current_path, ids=None, toc=None):
    out = []
    ids = ids if ids is not None else set()
    i = 0
    while i < len(lines):
        line = lines[i]
        stripped = line.lstrip()

        if stripped.startswith("```"):
            indent = len(line) - len(stripped)
            language, options = fence_info(stripped[3:].strip())
            body = []
            i += 1
            while i < len(lines) and not lines[i].lstrip().startswith("```"):
                body.append(lines[i][indent:] if lines[i].startswith(" " * indent)
                            else lines[i])
                i += 1
            i += 1
            out.append(code_block("\n".join(body), language, options.get("title", "")))
            continue

        heading = re.match(r"^(#{1,6})\s+(.*)$", line)
        if heading:
            level = len(heading.group(1))
            title = heading.group(2).strip()
            anchor = unique_id(title, ids)
            if toc is not None and level in (2, 3):
                toc.append((level, anchor, html_text(inline(title, root, current_path))))
            out.append('<h%d id="%s">%s<a class="anchor" href="#%s" '
                       'aria-label="Link to this section">#</a></h%d>' %
                       (level, anchor, inline(title, root, current_path), anchor, level))
            i += 1
            continue

        if line.startswith("|") and i + 1 < len(lines) and re.match(
                r"^\|[\s:|-]+\|$", lines[i + 1]):
            headers = [cell.strip() for cell in line.strip("|").split("|")]
            i += 2
            rows = []
            while i < len(lines) and lines[i].startswith("|"):
                rows.append([cell.strip() for cell in lines[i].strip("|").split("|")])
                i += 1
            out.append('<div class="table-wrap"><table><thead><tr>%s</tr></thead>'
                       '<tbody>%s</tbody></table></div>' % (
                           "".join("<th>%s</th>" % inline(cell, root, current_path)
                                   for cell in headers),
                           "".join("<tr>%s</tr>" % "".join(
                               "<td>%s</td>" % inline(cell, root, current_path)
                               for cell in row) for row in rows)))
            continue

        marker = LIST_MARKER.match(line)
        if marker:
            base_indent = len(marker.group(1))
            ordered = marker.group(2).endswith(".")
            items = []
            while i < len(lines):
                current = LIST_MARKER.match(lines[i])
                if not current or len(current.group(1)) < base_indent:
                    break
                if len(current.group(1)) > base_indent:
                    break
                item_text = inline(current.group(3), root, current_path)
                i += 1
                nested = []
                while i < len(lines):
                    candidate = lines[i]
                    nested_marker = LIST_MARKER.match(candidate)
                    if candidate.strip() == "":
                        if (i + 1 < len(lines) and
                                ((LIST_MARKER.match(lines[i + 1]) and
                                  len(LIST_MARKER.match(lines[i + 1]).group(1)) > base_indent)
                                 or (lines[i + 1].startswith(" " * (base_indent + 2)) and
                                     lines[i + 1].strip()))):
                            nested.append("")
                            i += 1
                            continue
                        break
                    if nested_marker and len(nested_marker.group(1)) <= base_indent:
                        break
                    if len(candidate) - len(candidate.lstrip()) > base_indent:
                        nested.append(candidate[base_indent + 2:])
                        i += 1
                        continue
                    break
                nested_html = md_to_html(nested, root, current_path, ids) if nested else ""
                items.append("<li>%s%s</li>" % (item_text, nested_html))
                if i < len(lines) and lines[i].strip() == "":
                    following = i + 1
                    next_marker = LIST_MARKER.match(lines[following]) if following < len(lines) else None
                    if next_marker and len(next_marker.group(1)) == base_indent:
                        i += 1
                        continue
                    break
                if i >= len(lines) or not LIST_MARKER.match(lines[i]):
                    break
            tag = "ol" if ordered else "ul"
            out.append("<%s>%s</%s>" % (tag, "".join(items), tag))
            continue

        if stripped.startswith(">"):
            quote_lines = []
            while i < len(lines) and lines[i].lstrip().startswith(">"):
                quote_lines.append(lines[i].lstrip()[1:].lstrip())
                i += 1
            callout = re.match(r"^\[!(NOTE|TIP|WARNING)\]$", quote_lines[0])
            if callout:
                kind = callout.group(1).lower()
                out.append('<div class="callout %s"><p class="callout-title">%s</p>%s</div>' % (
                    kind, {"note": "Good to know", "tip": "Tip", "warning": "Watch out"}[kind],
                    md_to_html(quote_lines[1:], root, current_path, ids)))
                continue
            out.append("<blockquote>%s</blockquote>" %
                       md_to_html(quote_lines, root, current_path, ids))
            continue

        if stripped in ("---", "***", "___"):
            out.append("<hr>")
            i += 1
            continue

        if not stripped:
            i += 1
            continue

        paragraph = []
        while i < len(lines):
            candidate = lines[i]
            candidate_stripped = candidate.lstrip()
            if not candidate_stripped:
                break
            if (candidate_stripped.startswith(("```", "#", "|", ">")) or
                    LIST_MARKER.match(candidate)):
                break
            paragraph.append(candidate.strip())
            i += 1
        if paragraph:
            out.append("<p>%s</p>" % inline(" ".join(paragraph), root, current_path))
        else:
            i += 1
    return "\n".join(out)


def read_api(path):
    modules = []
    current_module = None
    current_item = None
    for line in read_markdown(path):
        if line.startswith("## "):
            filename, separator, description = line[3:].partition(" -- ")
            current_module = {"file": filename.strip(),
                              "description": description.strip() if separator else "",
                              "items": []}
            modules.append(current_module)
            current_item = None
        elif current_module and line.startswith("    ") and current_item:
            description = line.strip()
            if current_item["description"]:
                current_item["description"] += " " + description
            else:
                current_item["description"] = description
        elif current_module and line.strip() and not line.startswith("#"):
            current_item = {"signature": line.strip(), "description": ""}
            current_module["items"].append(current_item)
    if not modules:
        raise ValueError("docs/api.txt has no API modules; run make api first")
    return modules


def api_slug(module, signature, used):
    name = re.sub(r"\([^)]*", "", signature).split()[0]
    return unique_id(module + "-" + name, used)


def api_name(signature):
    """`gc struct App { .. }` -> App; `Router.get(p: str) -> int` -> Router.get"""
    declared = re.match(r"(?:gc )?(?:struct|enum) (\w+)", signature)
    return declared.group(1) if declared else re.match(r"[\w.]+", signature).group(0)


def api_ids(modules):
    """The element id of every API entry, and of the first entry by each name."""
    used, by_name = set(), {}
    for module in modules:
        module["id"] = unique_id(module["file"], used)
        for item in module["items"]:
            item["name"] = api_name(item["signature"])
            item["id"] = unique_id(module["file"] + "-" + item["name"], used)
            by_name.setdefault(item["name"], item["id"])
    return by_name


def render_api(modules, root, current_path):
    output, search = [], []
    count = sum(len(module["items"]) for module in modules)
    output.append(
        '<div class="api-filter"><label for="api-filter">Filter %d entries</label>'
        '<input id="api-filter" type="search" placeholder="router, cookie, Ctx.param…" '
        'autocomplete="off" spellcheck="false"><p id="api-count" role="status"></p></div>' % count)
    for module in modules:
        output.append('<section class="api-module"><h2 id="%s">%s'
                      '<a class="anchor" href="#%s" aria-label="Link to this section">#</a></h2>' % (
                          module["id"], html.escape(module["file"].removesuffix(".sl")), module["id"]))
        if module["description"]:
            output.append('<p class="api-module-description">%s</p>' %
                          inline(module["description"], root, current_path))
        for item in module["items"]:
            output.append('<div class="api-item" id="%s"><pre tabindex="0"><code>%s</code></pre>%s</div>' % (
                item["id"], highlight(item["signature"], "slang"),
                '<p>%s</p>' % inline(item["description"], root, current_path)
                if item["description"] else ""))
            search.append({"t": item["name"], "g": "API", "u": "api/#" + item["id"],
                           "x": item["description"] or module["description"]})
        output.append("</section>")
    return "\n".join(output), search


def example_files(example):
    if example["files"]:
        return [ROOT / path for path in example["files"]]
    base = ROOT / "examples" / "ports" / "src"
    return sorted(path for path in base.rglob("*.sl")
                  if not path.name.endswith("_test.sl"))


def render_example(example, root, current_path):
    files = example_files(example)
    toc = []
    output = [code_block(example["command"] + "      # from the repository's root", "sh", "Run it")]
    markdown = ["Run it from the repository's root: `%s`." % example["command"], ""]
    for source in files:
        relative = source.relative_to(ROOT).as_posix()
        code = source.read_text(encoding="utf-8").rstrip("\n")
        anchor = example_anchor(relative)
        toc.append((2, anchor, source.name if len(files) > 1 else "The source"))
        output.append('<section class="example-file"><h2 id="%s">%s'
                      '<a class="anchor" href="#%s" aria-label="Link to this file">#</a>'
                      '</h2>%s</section>' % (
                          anchor, html.escape(source.name), anchor,
                          code_block(code, "slang", relative)))
        markdown.extend(["## `%s`" % relative, "", "```slang", code, "```", ""])
    return "\n".join(output), "\n".join(markdown), toc


def html_text(markup):
    return re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", " ", markup))).strip()


def relative_root(path):
    return "../" * (len(Path(path).parts) - 1)


def public_path(path):
    path, marker, fragment = path.partition("#")
    path = Path(path).as_posix()
    if path == "index.html":
        path = ""
    elif path.endswith("/index.html"):
        path = path[:-len("index.html")]
    elif path.endswith(".html"):
        path = path[:-len(".html")]
    return path + ("#" + fragment if marker else "")


def art(name):
    """An SVG from www/art/, inlined so that the page can animate its parts."""
    return (WWW / "art" / (name + ".svg")).read_text(encoding="utf-8").strip()


def decorative(svg):
    return re.sub(r' role="img" aria-label="[^"]*"', ' aria-hidden="true"', svg, count=1)


def theme(name):
    return (WWW / "theme" / name).read_text(encoding="utf-8")


def shell(*, title, description, path, main, body_class, home="", structured_data=None,
          root=None, extra_head="", scripts=("app.js",), index=True):
    root = root if root is not None else (relative_root(path) or "./")
    canonical = SITE_URL + public_path(path)
    if structured_data:
        json_ld = json.dumps(structured_data, ensure_ascii=False, separators=(",", ":"))
        json_ld = json_ld.replace("&", "\\u0026").replace("<", "\\u003c").replace(">", "\\u003e")
        extra_head += '<script type="application/ld+json">%s</script>\n' % json_ld
    if index:
        extra_head += (
            '<link rel="canonical" href="%s">\n'
            '<link rel="alternate" type="text/markdown" href="%s" title="Markdown">\n' % (
                html.escape(canonical, quote=True), root + Path(path).with_suffix(".md").as_posix()))
    else:
        extra_head += '<meta name="robots" content="noindex">\n'
    sections = [("Docs", "guide/what-is-zokor", path.startswith("guide/")),
                ("Examples", "examples/", path.startswith("examples/")),
                ("API", "api/", path.startswith("api/"))]
    nav = "".join('<a href="%s%s"%s>%s</a>' % (
        root, target, ' aria-current="true"' if active else "", label)
        for label, target, active in sections)
    values = {
        "SEO_TITLE": html.escape(title), "DESCRIPTION": html.escape(description),
        "CANONICAL_URL": html.escape(canonical, quote=True), "SITE_URL": SITE_URL,
        "EXTRA_HEAD": extra_head, "BODY_CLASS": body_class, "NAV": nav,
        "MARK": decorative(art("mark")), "MAIN": main, "ROOT": root,
        "SCRIPTS": "\n".join('<script src="%s%s" defer></script>' % (root, name) for name in scripts),
    }
    return re.sub(r"\{\{(\w+)\}\}", lambda match: values[match.group(1)], theme("base.html"))


def render_sidebar(groups, pages, current, root):
    out = []
    for name, slugs in groups:
        out.append('<div class="side-group"><p>%s</p><ul>%s</ul></div>' % (
            html.escape(name), "".join(
                '<li><a href="%sguide/%s"%s>%s</a></li>' % (
                    root, slug, ' aria-current="page"' if pages[slug]["path"] == current else "",
                    html.escape(pages[slug]["title"])) for slug in slugs)))
    return "".join(out)


def render_toc(toc):
    if len(toc) < 2:
        return ""
    return ('<aside class="toc" aria-label="On this page"><p>On this page</p><div class="toc-run">'
            '<span class="toc-tunnel" aria-hidden="true"><i></i></span><nav>%s</nav>'
            '<span class="toc-digger" aria-hidden="true">%s</span></div></aside>' % (
                "".join('<a href="#%s"%s>%s</a>' % (
                    anchor, ' class="h3"' if level == 3 else "", html.escape(text))
                    for level, anchor, text in toc), decorative(art("digger")).replace("zd-c", "zd-t")))


def docs_main(*, sidebar, side_label, kicker, title, description, body, toc, root, md_path,
              related="", pager="", wide=False):
    return (
        '<div class="docs{wide}">'
        '<nav class="side" id="side" aria-label="{side_label}">{sidebar}</nav>'
        '<main id="main" class="doc" tabindex="-1"><article>'
        '<header class="doc-head"><p class="kicker">{kicker}</p><h1>{title}</h1>'
        '<p class="lede">{description}</p>'
        '<div class="doc-tools"><button type="button" class="tool" data-copy-page="{md}">'
        '<span>Copy page as Markdown</span></button>'
        '<a class="tool" href="{md}">View Markdown</a></div></header>'
        '<div class="prose">{body}</div>{related}</article>{pager}</main>{toc}</div>').format(
            wide=" docs-wide" if wide else "", side_label=html.escape(side_label), sidebar=sidebar,
            kicker=html.escape(kicker), title=html.escape(title), description=html.escape(description),
            md=root + md_path, body=body, related=related, pager=pager, toc=render_toc(toc))


def markdown_twin(title, tagline, body):
    return "# %s\n\n> %s\n\n%s\n" % (title, tagline, body.strip())


def section_search(page_title, group, url, body):
    """One search entry for the page, and one for each heading on it."""
    entries = []
    parts = re.split(r'<h([23]) id="([^"]+)">(.*?)<a class="anchor".*?</h\1>', body)
    entries.append({"t": page_title, "g": group, "u": url, "x": html_text(parts[0])})
    for index in range(1, len(parts), 4):
        entries.append({"t": html_text(parts[index + 2]), "p": page_title, "g": group,
                        "u": url + "#" + parts[index + 1], "x": html_text(parts[index + 3])})
    return entries


def image_dimensions(data, name):
    if data.startswith(b"\x89PNG\r\n\x1a\n") and len(data) >= 24:
        return int.from_bytes(data[16:20], "big"), int.from_bytes(data[20:24], "big")
    if data.startswith(b"\xff\xd8"):
        index = 2
        while index + 4 <= len(data):
            if data[index] != 0xFF:
                index += 1
                continue
            while index < len(data) and data[index] == 0xFF:
                index += 1
            if index >= len(data):
                break
            marker = data[index]
            index += 1
            if marker in (0xD8, 0xD9) or 0xD0 <= marker <= 0xD7:
                continue
            if index + 2 > len(data):
                break
            length = int.from_bytes(data[index:index + 2], "big")
            if marker in (0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7,
                          0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF):
                if index + 7 <= len(data):
                    height = int.from_bytes(data[index + 3:index + 5], "big")
                    width = int.from_bytes(data[index + 5:index + 7], "big")
                    return width, height
                break
            index += length
    raise ValueError("cannot read dimensions for %s" % name)


# The homepage's first example, which `make snippets` compiles.
HOME_SAMPLE = (WWW / "demo" / "hello" / "main.sl").read_text(encoding="utf-8").strip()
HOME_START = "zokor new burrow\ncd burrow && slangc get\ncp .env.example .env\nzokor watch"


def demo_code():
    source = (WWW / "demo" / "main.sl").read_text(encoding="utf-8")
    return source.split("// <service>\n", 1)[1].split("// </service>", 1)[0].strip()


def render_home():
    recorded = json.loads((WWW / "demo" / "recorded.json").read_text(encoding="utf-8"))
    data = json.dumps(recorded, ensure_ascii=False, separators=(",", ":")).replace("<", "\\u003c")
    main = theme("home.html")
    main = re.sub(r"\{\{art:([\w-]+)\}\}", lambda match: decorative(art(match.group(1))), main)
    main = re.sub(r"\{\{icon:([\w-]+)\}\}", lambda match: decorative(art("icons/" + match.group(1))), main)
    lines = highlight(HOME_SAMPLE, "slang").split("\n")
    sample = "".join('<span class="ln">%s\n</span>' % line for line in lines)
    main = main.replace("{{SAMPLE}}", sample).replace("{{COPY}}", COPY_BUTTON).replace(
        "{{START}}", highlight(HOME_START, "sh"))
    # What the demos show before home.js runs, and all they show without it.
    good = next(entry for entry in recorded["requests"] if entry["name"] == "good")
    report = [line for line in recorded["config"].split("\n")
              if not line.startswith("  ") or line.split()[0] in ("PORT", "DATABASE_URL")]
    main = main.replace("{{SENT}}", html.escape("POST %s  %s" % (good["path"], good["sent"]))).replace(
        "{{ANSWER}}", highlight(json.dumps(json.loads(good["body"]), indent=2), "json")).replace(
        "{{REPORT}}", html.escape("\n".join(report)))
    return main.replace("{{DEMO_CODE}}", code_block(demo_code(), "slang", "orders.sl")).replace(
        "{{RECORDED}}", data)


# Browsers keep these for hours (the live host says so), and would otherwise
# draw a new page with the last release's styles. X and others keep the social
# card's picture for as long as its address stays the same.
VERSIONED = re.compile(
    r'((?:href|src)="|<meta [^>]*content="%s)((?:\./|\.\./|/)*)'
    r'([\w./-]+\.(?:css|js|svg|png|jpg))"' % re.escape(SITE_URL))


def add_versions(files):
    """Put a hash of each style, script and picture in the links to it."""
    def versioned(match):
        content = files.get(match.group(3))
        if content is None:
            return match.group(0)
        if isinstance(content, str):
            content = content.encode("utf-8")
        return '%s%s%s?v=%s"' % (match.group(1), match.group(2), match.group(3),
                                 hashlib.sha256(content).hexdigest()[:10])
    for path in files:
        if path.endswith(".html"):
            files[path] = VERSIONED.sub(versioned, files[path])


def build_files():
    groups = read_nav()
    pages = {slug: read_page(slug) for _, slugs in groups for slug in slugs}
    modules = read_api(ROOT / "docs" / "api.txt")
    api_by_name = api_ids(modules)
    files, sitemap_paths, search, twins, index = {}, [], [], [], []

    home_description = (
        "Routing, sign-in, validation, Postgres, background jobs and WebSockets for slang "
        "services, ready-made and already working together.")
    files["index.html"] = shell(
        title="zokor: the backend framework for slang", description=home_description,
        path="index.html", main=render_home(), body_class="home",
        scripts=("app.js", "home.js"),
        extra_head='<link rel="stylesheet" href="./home.css">\n',
        structured_data={"@context": "https://schema.org", "@graph": [
            {"@type": "WebSite", "@id": SITE_URL + "#website", "url": SITE_URL,
             "name": "Zokor", "inLanguage": "en"},
            {"@type": "SoftwareSourceCode", "@id": SITE_URL + "#software", "url": SITE_URL,
             "name": "Zokor", "description": home_description, "codeRepository": GITHUB,
             "programmingLanguage": "Slang",
             "maintainer": {"@type": "Organization", "name": "Dolphlabs",
                            "url": "https://dolphlabs.com/"}}]})
    files["index.md"] = markdown_twin("zokor", TAGLINE, "\n\n".join(
        [home_description] + ["## %s\n\n%s" % (name, "\n".join(
            "- [%s](guide/%s.md): %s" % (pages[slug]["title"], slug, pages[slug]["description"])
            for slug in slugs)) for name, slugs in groups]))
    sitemap_paths.append("index.html")
    index.append(("zokor", "index.md", TAGLINE))
    twins.append(files["index.md"])

    order = [(name, pages[slug]) for name, slugs in groups for slug in slugs]
    for position, (group, page) in enumerate(order):
        root, toc = "../", []
        body = md_to_html(page["lines"], root, page["path"], set(), toc)
        related = ""
        if page["api"]:
            unknown = [name for name in page["api"] if name not in api_by_name]
            if unknown:
                raise ValueError("content/%s.md names unknown API entries: %s" % (
                    page["slug"], ", ".join(unknown)))
            related = '<section class="related"><h2>In the API reference</h2><p>%s</p></section>' % "".join(
                '<a href="../api/#%s"><code>%s</code></a>' % (api_by_name[name], html.escape(name))
                for name in page["api"])
        links = []
        for step, label, rel in ((-1, "Before this", "prev"), (1, "Next", "next")):
            if 0 <= position + step < len(order):
                other = order[position + step][1]
                links.append('<a class="%s" rel="%s" href="%s"><small>%s</small><span>%s</span></a>' % (
                    rel, rel, other["slug"], label, html.escape(other["title"])))
        pager = '<nav class="pager" aria-label="Previous and next page">%s</nav>' % "".join(links)
        md_path = "guide/%s.md" % page["slug"]
        files[page["path"]] = shell(
            title="%s | zokor docs" % page["title"], description=page["description"],
            path=page["path"], body_class="docs-page", main=docs_main(
                sidebar=render_sidebar(groups, pages, page["path"], root), side_label="Documentation",
                kicker=group, title=page["title"], description=page["description"], body=body,
                toc=toc, root=root, md_path=md_path, related=related, pager=pager))
        files[md_path] = markdown_twin(page["title"], page["description"], "\n".join(page["lines"]))
        sitemap_paths.append(page["path"])
        index.append((page["title"], md_path, page["description"]))
        search.extend(section_search(page["title"], group, "guide/" + page["slug"], body))
        twins.append(files[md_path])

    summary = ("Every public type, function and method in zokor, with its signature and one "
               "line about it, generated from the source code.")
    api_body, api_search = render_api(modules, "../", "api/index.html")
    api_side = '<div class="side-group"><p>Source files</p><ul>%s</ul></div>' % "".join(
        '<li><a href="#%s">%s</a></li>' % (module["id"], html.escape(module["file"].removesuffix(".sl")))
        for module in modules)
    files["api/index.html"] = shell(
        title="API reference | zokor", description=summary, path="api/index.html",
        body_class="docs-page api-page", main=docs_main(
            sidebar=api_side, side_label="API source files", kicker="Reference",
            title="API reference", description=summary, body=api_body, toc=[], root="../",
            md_path="api/index.md", wide=True))
    files["api/index.md"] = (ROOT / "docs" / "api.txt").read_text(encoding="utf-8")
    sitemap_paths.append("api/index.html")
    index.append(("API reference", "api/index.md", summary))
    twins.append(files["api/index.md"])

    def example_side(current):
        return '<div class="side-group"><p>Examples</p><ul>%s</ul></div>' % "".join(
            '<li><a href="../%s"%s>%s</a></li>' % (
                public_path(path), ' aria-current="page"' if path == current else "", html.escape(title))
            for path, title in [("examples/index.html", "All examples")] +
            [(example["path"], example["title"]) for example in EXAMPLE_PAGES])

    summary = ("Complete zokor services to read and run: a first HTTP service, a chat room, "
               "and one that keeps its rules apart from its storage.")
    cards = "".join('<a class="card" href="../examples/%s"><strong>%s</strong><span>%s</span>'
                    '<code>%s</code></a>' % (example["name"], html.escape(example["title"]),
                                             html.escape(example["description"]), example["command"])
                    for example in EXAMPLE_PAGES)
    files["examples/index.html"] = shell(
        title="Example services | zokor", description=summary, path="examples/index.html",
        body_class="docs-page", main=docs_main(
            sidebar=example_side("examples/index.html"), side_label="Examples", kicker="Examples",
            title="Examples", description=summary, body='<div class="cards">%s</div>' % cards,
            toc=[], root="../", md_path="examples/index.md"))
    files["examples/index.md"] = markdown_twin("Examples", summary, "\n".join(
        "- [%s](%s.md): %s Run `%s`." % (example["title"], example["name"], example["description"],
                                        example["command"]) for example in EXAMPLE_PAGES))
    sitemap_paths.append("examples/index.html")
    index.append(("Examples", "examples/index.md", summary))
    twins.append(files["examples/index.md"])
    for example in EXAMPLE_PAGES:
        body, markdown, toc = render_example(example, "../", example["path"])
        md_path = "examples/%s.md" % example["name"]
        files[example["path"]] = shell(
            title=example["seo_title"], description=example["description"], path=example["path"],
            body_class="docs-page", main=docs_main(
                sidebar=example_side(example["path"]), side_label="Examples", kicker="Examples",
                title=example["title"], description=example["description"], body=body, toc=toc,
                root="../", md_path=md_path))
        files[md_path] = markdown_twin(example["title"], example["description"], markdown)
        sitemap_paths.append(example["path"])
        index.append((example["title"], md_path, example["description"]))
        search.append({"t": example["title"], "g": "Examples", "u": "examples/" + example["name"],
                       "x": example["description"]})
        twins.append(files[md_path])
    search.extend(api_search)

    files["404.html"] = shell(
        title="Page not found | zokor", root="/", index=False, path="404.html",
        description="There is no page at this address. Search the documentation or start again from the beginning.",
        body_class="lost", main=theme("404.html").replace("{{art}}", decorative(art("zokor-lost"))))

    files["sitemap.xml"] = "\n".join(
        ['<?xml version="1.0" encoding="UTF-8"?>',
         '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">'] +
        ["  <url>\n    <loc>%s</loc>\n  </url>" % html.escape(SITE_URL + public_path(path), quote=False)
         for path in sitemap_paths] + ["</urlset>", ""])
    for name in ("style.css", "app.js", "home.css", "home.js"):
        files[name] = theme(name)
    files["assets/zokor.svg"] = art("icon") + "\n"
    for name, expected in ASSETS.items():
        data = (WWW / "assets" / name).read_bytes()
        if image_dimensions(data, name) != expected:
            raise ValueError("%s is %sx%s; expected %sx%s" % (
                (name,) + image_dimensions(data, name) + expected))
        files["assets/" + name] = data
    for name in FONTS:
        files["assets/fonts/" + name] = (WWW / "assets" / "fonts" / name).read_bytes()

    files["llms.txt"] = "\n".join(
        ["# Zokor", "", "> %s" % TAGLINE, "",
         "Writing zokor code? Read llms-small.txt first, and look names up in api.txt.", "",
         "## Pages", ""] + ["- [%s](%s): %s" % entry for entry in index] +
        ["", "## Source", "", "The guide is www/content/ in the zokor repository. API entries come "
         "from docs/api.txt, generated and checked from zokor/. Examples are read directly from "
         "examples/.", ""])
    files["llms-full.txt"] = "\n\n".join(twins)
    files["search.json"] = json.dumps(search, ensure_ascii=False, separators=(",", ":"))
    files["api.json"] = json.dumps({
        "package": "zokor", "source": "docs/api.txt", "modules": [
            {"file": module["file"], "description": module["description"], "items": [
                {"signature": item["signature"], "description": item["description"]}
                for item in module["items"]]} for module in modules]}, ensure_ascii=False, indent=2)
    files[".nojekyll"] = ""
    files["robots.txt"] = "User-agent: *\nAllow: /\n\nSitemap: %ssitemap.xml\n" % SITE_URL
    files["_redirects"] = "".join(
        "/%s /%s 301\n" % (old + suffix, new + suffix)
        for old, new in REDIRECTS.items() for suffix in ("", ".md"))
    files["_headers"] = """/*.md
  Content-Type: text/plain; charset=utf-8
  Access-Control-Allow-Origin: *
  X-Robots-Tag: noindex

/*.txt
  Content-Type: text/plain; charset=utf-8
  Access-Control-Allow-Origin: *
  X-Robots-Tag: noindex

/*.json
  Content-Type: application/json; charset=utf-8
  Access-Control-Allow-Origin: *
  X-Robots-Tag: noindex

/assets/fonts/*
  Cache-Control: public, max-age=31536000, immutable

/*
  X-Content-Type-Options: nosniff
  Referrer-Policy: strict-origin-when-cross-origin
"""
    add_versions(files)
    return files


# The generator owns every file in these folders, so one it no longer writes is
# left over from a page that moved.
OWNED = ("api", "assets", "examples", "guide")


def write_files(files, out, check):
    encoded = {path: value.encode("utf-8") if isinstance(value, str) else value
               for path, value in files.items()}
    leftover = sorted(
        path.relative_to(out).as_posix() for folder in OWNED
        for path in (out / folder).rglob("*")
        if path.is_file() and path.name != ".DS_Store"
        and path.relative_to(out).as_posix() not in encoded)
    if check:
        stale = [path for path, content in encoded.items()
                 if not (out / path).is_file()
                 or (out / path).read_bytes() != content]
        for path in stale:
            print("docs site: %s is missing or stale" % path, file=sys.stderr)
        for path in leftover:
            print("docs site: %s has no source any more" % path, file=sys.stderr)
        if stale or leftover:
            print("run: python3 www/build.py", file=sys.stderr)
            return False
        print("docs site is up to date (%d files)" % len(encoded))
        return True
    for path, content in encoded.items():
        target = out / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(content)
    if out == DEFAULT_OUT:
        for path in leftover:
            (out / path).unlink()
    print("built %d site files -> %s" % (len(encoded), out))
    return True


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT,
                        help="output directory (default: docs)")
    parser.add_argument("--check", action="store_true",
                        help="fail if generated files differ from the output")
    args = parser.parse_args()
    try:
        files = build_files()
    except (OSError, ValueError) as error:
        print("docs site: %s" % error, file=sys.stderr)
        return 1
    return 0 if write_files(files, args.out, args.check) else 1


if __name__ == "__main__":
    raise SystemExit(main())
