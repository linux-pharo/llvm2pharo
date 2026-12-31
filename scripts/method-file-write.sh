#!/bin/sh
# Translate a program and write it to a method file, the form in which it travels to an
# image that only runs it (scripts/method-file-image.sh).
#   scripts/method-file-write.sh PROGRAM.bc OUT.lpmf [PROGRAM.sections]
# More settings are at the top of scripts/method-file-write.st.
set -eu
. "$(dirname "$0")/env.sh"

[ $# -ge 2 ] || { echo "usage: $0 PROGRAM.bc OUT.lpmf [PROGRAM.sections]" >&2; exit 2; }
layout=""
[ $# -ge 3 ] && layout=$(realpath "$3")
mkdir -p "$(dirname "$2")"
LLVM2PHARO_BITCODE=$(realpath "$1") LLVM2PHARO_METHOD_FILE=$(realpath "$2") \
	LLVM2PHARO_LAYOUT="${LLVM2PHARO_LAYOUT:-$layout}" \
	run_pharo "$ROOT/scripts/load.st" "$ROOT/scripts/method-file-write.st"
