#!/bin/bash
# Heap allocations per request, plain slang against zokor: an exact count, so
# it does not need a quiet machine. Each server answers N1 requests, then N2 in
# a fresh process, over one keep-alive connection; the difference divided by
# N2-N1 leaves startup out.
#
#   SLANGC=path/to/slangc bench/vs-slang/allocs.sh
#
# Needs slang 0.4 or later (the counts come from a `--mem-verify` build) and
# python3. With SKIP_BUILD=1, BIN already holds `plain` and `zokor`; that way it
# also takes builds from slang 0.3, which count under SLANG_GC_STAT instead.
set -euo pipefail
cd "$(dirname "$0")/../.."

SLANGC=${SLANGC:-slangc}
BIN=${BIN:-$(mktemp -d)}
PORT=${PORT:-18290}
N1=${N1:-1000}
N2=${N2:-6000}

if [ -z "${SKIP_BUILD:-}" ]; then
    "$SLANGC" bench/vs-slang/plain/main.sl --mem-verify -o "$BIN/plain" >/dev/null
    "$SLANGC" bench/vs-go/zokor-server/main.sl --mem-verify -o "$BIN/zokor" >/dev/null
fi

python3 - "$BIN" "$PORT" "$N1" "$N2" <<'PY'
import os, re, signal, socket, subprocess, sys, time

folder, port, few, many = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4])
BODY = b'{"message":"hi"}'
ROUTES = [("GET /", b"GET / HTTP/1.1\r\nHost: b\r\n\r\n"),
          ("GET /users/42", b"GET /users/42 HTTP/1.1\r\nHost: b\r\n\r\n"),
          ("POST /echo", b"POST /echo HTTP/1.1\r\nHost: b\r\nContent-Type: application/json\r\n"
                         b"Content-Length: %d\r\n\r\n" % len(BODY) + BODY)]


def run(server, minimal, request, count):
    env = dict(os.environ, PORT=str(port), BENCH_ALLOCS="1", SLANG_GC_STAT="1",
               BENCH_MINIMAL="1" if minimal else "")
    process = subprocess.Popen([os.path.join(folder, server)], env=env, text=True,
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    for _ in range(200):
        try:
            link = socket.create_connection(("127.0.0.1", port))
            break
        except OSError:
            time.sleep(0.05)
    else:
        sys.exit("allocs: %s did not start" % server)
    replies = link.makefile("rb")
    for _ in range(count):
        link.sendall(request)
        status = replies.readline()
        if b" 200 " not in status:
            sys.exit("allocs: %s answered %r" % (server, status))
        length = 0
        while (line := replies.readline()) not in (b"\r\n", b""):
            if line.lower().startswith(b"content-length:"):
                length = int(line.split(b":")[1])
        replies.read(length)
    replies.close()
    link.close()
    process.send_signal(signal.SIGTERM)
    output = process.communicate(timeout=60)[0]
    found = re.search(r"\ballocs=(\d+)", output)
    if not found:
        sys.exit("allocs: no counters from %s; is this slang 0.4 or later?\n%s" % (server, output))
    return int(found.group(1))


print("%-15s %8s %8s %10s" % ("allocs/request", "plain", "zokor", "zokor-min"))
for name, request in ROUTES:
    row = [(run(server, minimal, request, many) - run(server, minimal, request, few)) / (many - few)
           for server, minimal in (("plain", False), ("zokor", False), ("zokor", True))]
    print("%-15s %8.2f %8.2f %10.2f" % (name, *row))
PY
