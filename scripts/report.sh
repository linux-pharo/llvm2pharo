#!/bin/sh
# Translate a whole program without running it and report how it went.
#   scripts/report.sh PROGRAM.bc [PROGRAM.sections]
set -eu
. "$(dirname "$0")/env.sh"

[ $# -ge 1 ] || { echo "usage: $0 PROGRAM.bc [PROGRAM.sections]" >&2; exit 2; }
layout=""
[ $# -ge 2 ] && layout=$(realpath "$2")
LLVM2PHARO_BITCODE=$(realpath "$1") LLVM2PHARO_LAYOUT="$layout" \
	run_pharo "$ROOT/scripts/load.st" "$ROOT/scripts/report.st"
