#!/bin/sh
# Translate a program once and save an image that holds it, so that running it again
# does not translate again.
#   scripts/save.sh PROGRAM.bc OUT.image [PROGRAM.sections]
# Then:  $PHARO_VM --headless OUT.image --no-default-preferences eval "(Smalltalk at: #L2PProgram) new ..."
# More settings are at the top of scripts/save.st.
set -eu
. "$(dirname "$0")/env.sh"

[ $# -ge 2 ] || { echo "usage: $0 PROGRAM.bc OUT.image [PROGRAM.sections]" >&2; exit 2; }
layout=""
[ $# -ge 3 ] && layout=$(realpath "$3")
mkdir -p "$(dirname "$2")"
out=$(realpath "$2")
# Work on a copy of the image, and let Pharo save that copy when the scripts are done.
cp "$PHARO_IMAGE" "$out"
cp "${PHARO_IMAGE%.image}.changes" "${out%.image}.changes"
for sources in "$(dirname "$PHARO_IMAGE")"/*.sources; do
	[ -e "$(dirname "$out")/$(basename "$sources")" ] || ln -s "$(realpath "$sources")" "$(dirname "$out")/"
done
LLVM2PHARO_BITCODE=$(realpath "$1") LLVM2PHARO_LAYOUT="${LLVM2PHARO_LAYOUT:-$layout}" \
	"$PHARO_VM" --headless "$out" --no-default-preferences st --save --quit \
	"$ROOT/scripts/load.st" "$ROOT/scripts/save.st"
