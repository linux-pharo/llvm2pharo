#!/bin/sh
# Call the functions of a program kept in an image (scripts/method-file-image.sh, or
# scripts/save.sh) and compare with a reference run. Nothing is translated or loaded.
#   scripts/method-file-compare.sh PROGRAM.image PROGRAM.expected
# PROGRAM.expected comes from tests/reference/make-expected.mjs.
set -eu
. "$(dirname "$0")/env.sh"
. "$ROOT/scripts/minimal.sh"

[ $# -eq 2 ] || { echo "usage: $0 PROGRAM.image PROGRAM.expected" >&2; exit 2; }
run_with_settings "$(realpath "$1")" "" "$ROOT/scripts/method-file-compare.st" \
	"EXPECTED=$(realpath "$2")" "GLOBAL=${LLVM2PHARO_GLOBAL:-}"
