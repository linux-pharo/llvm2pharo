#!/bin/sh
# Translate a bitcode file and compare its functions with a reference run.
#   scripts/compare.sh PROGRAM.bc PROGRAM.expected
# PROGRAM.expected comes from tests/reference/make-expected.mjs. Set LLVM2PHARO_MEMORY
# to the size of the linear memory in bytes when the program needs more than 1 MiB.
set -eu
. "$(dirname "$0")/env.sh"

[ $# -eq 2 ] || { echo "usage: $0 PROGRAM.bc PROGRAM.expected" >&2; exit 2; }
LLVM2PHARO_BITCODE=$(realpath "$1") LLVM2PHARO_EXPECTED=$(realpath "$2") \
	run_pharo "$ROOT/scripts/load.st" "$ROOT/scripts/compare.st"
