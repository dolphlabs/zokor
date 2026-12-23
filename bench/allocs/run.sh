#!/bin/bash
# Prints heap allocations and bytes per operation for bench/allocs/main.sl.
# Usage: bench/allocs/run.sh [path/to/slangc]   (slang 0.4 or later)
set -euo pipefail
cd "$(dirname "$0")"
SLANGC=${1:-slangc}
trap 'rm -f allocs_probe allocs_probe.gen.c' EXIT
"$SLANGC" main.sl --mem-verify -o allocs_probe >/dev/null
N=100000
base_a=0; base_b=0
for op in noop strip_query id_via_bytes id_via_slice builder_new user_json json_encode_user \
          message_json json_decode_echo snake_keys snake_keys_camel; do
    out=$(OP=$op ./allocs_probe | grep -m1 ' allocs=') || {
        echo "allocs: no counters from $op; is this slang 0.4 or later?" >&2; exit 1; }
    a=$(echo "$out" | sed 's/.* allocs=\([0-9]*\).*/\1/')
    b=$(echo "$out" | sed 's/.* bytes=\([0-9]*\).*/\1/')
    if [ "$op" = noop ]; then base_a=$a; base_b=$b; continue; fi
    awk -v op="$op" -v a="$a" -v b="$b" -v ba="$base_a" -v bb="$base_b" -v n="$N" \
        'BEGIN { printf "%-18s %7.1f allocs  %8.0f bytes\n", op, (a-ba)/n, (b-bb)/n }'
done
