#!/bin/sh
# Where the time goes in translated code (nanoseconds; the minimum of five runs each):
#   - small loops that isolate one operation each: an inlined operation, a send, a memory
#     access, a large-integer operation;
#   - mix_loop of tests/c/basics.c as translated, and rewritten by hand in the shapes the
#     translator could emit instead;
#   - the translated test functions, called without the cost of perform:withArguments:.
# What the numbers mean is in the linux-pharo documentation (docs/design/performance.md).
# Takes about one minute.
set -eu
. "$(dirname "$0")/env.sh"

"$ROOT/scripts/build-fixtures.sh"
run_pharo "$ROOT/scripts/load.st" "$ROOT/scripts/breakdown.st"
