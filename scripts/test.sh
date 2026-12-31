#!/bin/sh
# Build the test inputs and run all tests. Exits with 0 only when every test passed.
set -eu
. "$(dirname "$0")/env.sh"

"$ROOT/scripts/build-fixtures.sh"
run_pharo "$ROOT/scripts/load.st" "$ROOT/scripts/run-tests.st"
