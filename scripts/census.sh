#!/bin/sh
# Count the instructions and intrinsics in bitcode files, and what is not supported yet.
#   scripts/census.sh FILE.bc...
set -eu
. "$(dirname "$0")/env.sh"

[ $# -ge 1 ] || { echo "usage: $0 FILE.bc..." >&2; exit 2; }
inputs=""
for file in "$@"; do inputs="$inputs $(realpath "$file")"; done
LLVM2PHARO_INPUTS="$inputs" run_pharo "$ROOT/scripts/load.st" "$ROOT/scripts/census.st" | grep -v '^MetacelloNotification'
