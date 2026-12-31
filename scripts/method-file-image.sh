#!/bin/sh
# Make an image that runs a translated program and nothing else: the minimal Pharo image,
# the loader, and the program from a method file.
#   scripts/method-file-image.sh PROGRAM.lpmf OUT.image
# Then:  $PHARO_VM --headless OUT.image --no-default-preferences eval "(Smalltalk at: #L2PProgram) new ..."
# The minimal image is build/minimal-image/Pharo.image (scripts/get-minimal-image.sh), or
# the one named by PHARO_MINIMAL_IMAGE. LLVM2PHARO_PRELOAD, LLVM2PHARO_SUPERCLASS,
# LLVM2PHARO_GLOBAL and LLVM2PHARO_LENIENT are explained at the top of
# scripts/method-file-image.st.
set -eu
. "$(dirname "$0")/env.sh"
. "$ROOT/scripts/minimal.sh"

[ $# -eq 2 ] || { echo "usage: $0 PROGRAM.lpmf OUT.image" >&2; exit 2; }
minimal=${PHARO_MINIMAL_IMAGE:-$ROOT/build/minimal-image/Pharo.image}
[ -e "$minimal" ] || { echo "$minimal is missing; run scripts/get-minimal-image.sh" >&2; exit 2; }
mkdir -p "$(dirname "$2")"
out=$(realpath "$2")
# Work on a copy of the image, and let Pharo save that copy when the scripts are done.
cp "$minimal" "$out"
cp "${minimal%.image}.changes" "${out%.image}.changes"
# A minimal image comes without a sources file; link one only when it is there.
for sources in "$(dirname "$minimal")"/*.sources; do
	[ -e "$sources" ] || continue
	[ -e "$(dirname "$out")/$(basename "$sources")" ] || ln -s "$(realpath "$sources")" "$(dirname "$out")/"
done
run_with_settings "$out" "--save --quit" "$ROOT/scripts/method-file-image.st" \
	"ROOT=$ROOT" "METHOD_FILE=$(realpath "$1")" \
	"PRELOAD=${LLVM2PHARO_PRELOAD:-}" "SUPERCLASS=${LLVM2PHARO_SUPERCLASS:-}" "GLOBAL=${LLVM2PHARO_GLOBAL:-}" \
	"LENIENT=${LLVM2PHARO_LENIENT:-}"
echo "image       $(stat -c %s "$out") bytes"
