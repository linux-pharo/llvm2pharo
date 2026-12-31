#!/bin/sh
# Print what the reader sees in a bitcode file: functions, blocks, instructions.
#   scripts/listing.sh build/c/basics.bc
set -eu
. "$(dirname "$0")/env.sh"

[ $# -eq 1 ] || { echo "usage: $0 FILE.bc" >&2; exit 2; }
LLVM2PHARO_INPUT=$(realpath "$1") run_pharo "$ROOT/scripts/load.st" "$ROOT/scripts/listing.st"
