#!/bin/sh
# The programs on the website, compiled and run against this checkout:
#
#   1. every ```slang block marked `runs` in www/content, and the homepage's
#      sample (www/demo/hello/main.sl), must compile;
#   2. the tutorial (first-service.md) is built the way a reader builds it: a
#      fresh `zokor new` project plus the page's own files, whose tests pass;
#   3. www/demo/recorded.json, the answers the homepage shows, is what
#      www/demo/main.sl prints today (`make demo` records it again).
#
# Like docs/check_snippets.sh it points `import "zokor"` at this tree, so it
# needs no network. The parts are independent and run side by side.
set -eu

SLANGC="${SLANGC:-slangc}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STAGE="$ROOT/.site_check"

case "${1:-}" in
    --record)
        cd "$ROOT"
        "$SLANGC" "$ROOT/www/demo/main.sl" --run >"$ROOT/www/demo/recorded.json.new"
        python3 -m json.tool "$ROOT/www/demo/recorded.json.new" >/dev/null
        mv "$ROOT/www/demo/recorded.json.new" "$ROOT/www/demo/recorded.json"
        echo "recorded www/demo/recorded.json"
        exit 0 ;;
    "") ;;
    *) echo "usage: $0 [--record]" >&2; exit 2 ;;
esac

rm -rf "$STAGE"
mkdir -p "$STAGE"
trap 'rm -rf "$STAGE"' EXIT INT TERM
cd "$ROOT"

python3 - "$ROOT" "$STAGE" <<'PY'
import pathlib, re, shutil, sys
root, stage = map(pathlib.Path, sys.argv[1:])
fence = re.compile(r"^```slang([^\n]*)\n(.*?)^```$", re.S | re.M)

def local(code, up):
    return code.replace('import "zokor";', 'import "%szokor" as zokor;' % ("../" * up))

count = 0
for page in sorted((root / "www/content").glob("*.md")):
    for info, code in fence.findall(page.read_text(encoding="utf-8")):
        if "runs" in info.split():
            count += 1
            out = stage / ("runs-%s-%d" % (page.stem, count))
            out.mkdir()
            (out / "main.sl").write_text(local(code, 2), encoding="utf-8")
sample = stage / "runs-homepage"
sample.mkdir()
(sample / "main.sl").write_text(
    local((root / "www/demo/hello/main.sl").read_text(encoding="utf-8"), 2), encoding="utf-8")

# The tutorial, on top of the project `zokor new` writes.
burrow = stage / "burrow"
shutil.copytree(root / "cmd/zokor/templates/project", burrow)
shutil.rmtree(burrow / "src/platform/app")
shutil.rmtree(burrow / "src/platform/auth")
# zokor's own pins (jwt), because here zokor is a folder and not a package.
for name in ("slang.project", "slang.lock"):
    shutil.copy(root / name, burrow / name)
text = (root / "www/content/first-service.md").read_text(encoding="utf-8")
files = {re.search(r"title=(\S+)", info).group(1): code
         for info, code in fence.findall(text) if "title=" in info}
if len(files) != 3:
    sys.exit("site: expected 3 files in first-service.md, found %s" % sorted(files))
for name, code in files.items():
    (burrow / name).parent.mkdir(parents=True, exist_ok=True)
    (burrow / name).write_text(code, encoding="utf-8")
for path in burrow.rglob("*.sl"):
    depth = len(path.relative_to(root).parts) - 1
    path.write_text(local(path.read_text(encoding="utf-8"), depth), encoding="utf-8")
PY

compile() { "$SLANGC" "$1/main.sl" -o "$1/app"; }
tutorial() {
    cd "$STAGE/burrow"
    "$SLANGC" src/main.sl -o app
    "$SLANGC" test src/tunnels
}
recorded() {
    "$SLANGC" "$ROOT/www/demo/main.sl" --run >"$STAGE/recorded.json"
    diff "$ROOT/www/demo/recorded.json" "$STAGE/recorded.json" ||
        { echo "www/demo/recorded.json is stale: run make demo"; return 1; }
}

names=""
start() { # start <name> <command...>
    name="$1"; shift
    names="$names $name"
    ( rc=0; "$@" >"$STAGE/$name.log" 2>&1 </dev/null || rc=$?; echo "$rc" >"$STAGE/$name.rc" ) &
}
for dir in "$STAGE"/runs-*; do start "$(basename "$dir")" compile "$dir"; done
start tutorial tutorial
start recorded recorded
wait

failed=0
for name in $names; do
    if [ "$(cat "$STAGE/$name.rc")" != 0 ]; then
        echo "site: $name FAILED" >&2
        tail -15 "$STAGE/$name.log" >&2
        failed=1
    fi
done
[ "$failed" = 0 ] || exit 1
echo "PASS website programs:$names"
