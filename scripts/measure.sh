#!/bin/sh
# Time the translated test functions (nanoseconds per call).
set -eu
. "$(dirname "$0")/env.sh"

"$ROOT/scripts/build-fixtures.sh"
run_pharo "$ROOT/scripts/load.st" "$ROOT/scripts/measure.st" | grep -v '^MetacelloNotification'
