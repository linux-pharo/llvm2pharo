#!/bin/sh
# Where the time goes in translated code (nanoseconds; the minimum of five runs each):
#   - small loops that isolate one operation each: an inlined operation, a send, a memory
#     access, a large-integer operation;
#   - mix_loop of tests/c/basics.c as translated, and rewritten by hand in the shapes the
#     translator could emit instead;
#   - the translated test functions, called without the cost of perform:withArguments:;
#   - the same functions in the WebAssembly reference, called from node on the same machine.
# What the numbers mean is in the linux-pharo documentation (docs/design/performance.md).
# Takes about one minute.
set -eu
. "$(dirname "$0")/env.sh"

"$ROOT/scripts/build-fixtures.sh"
run_pharo "$ROOT/scripts/load.st" "$ROOT/scripts/breakdown.st"

echo "== the reference, WebAssembly in node: ns per call, the call from JavaScript included =="
"${NODE:-node}" "$ROOT/tests/reference/time.mjs" "$ROOT/build/c/basics.wasm" \
	'mix_loop 12345 255' 'mix_loop 12345 0' 'struct_ptr 1000 77 513' 'struct_ptr -1000 77 513' \
	'func_ptr 1000 77 6' 'mul64 1000n 77n' 'mul64 18364758544493064720n 1311768467463790327n'
