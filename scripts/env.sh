# Shared settings for the scripts in this directory. Source it, do not run it.
#
#   PHARO_VM     the Pharo VM launcher             (default: build/vm/pharo, which
#                scripts/get-vm.sh downloads, or else pharo on PATH)
#   PHARO_IMAGE  the Pharo image, never modified   (default: build/image/Pharo.image,
#                which scripts/get-image.sh downloads; the build is named in scripts/pharo-version)
#   CLANG        the compiler for the test inputs  (default: clang)
#   LLVM2PHARO_LIBLLVM  the libLLVM to read bitcode with (default: newest found)

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/scripts/pharo-version"
if [ -z "${PHARO_VM:-}" ]; then
	if [ -x "$ROOT/build/vm/pharo" ]; then PHARO_VM="$ROOT/build/vm/pharo"; else PHARO_VM=pharo; fi
fi
PHARO_IMAGE=${PHARO_IMAGE:-$ROOT/build/image/Pharo.image}
CLANG=${CLANG:-clang}
export LLVM2PHARO_ROOT="$ROOT"
export LLVM2PHARO_PHARO_BUILD="$PHARO_BUILD"

run_pharo() {
	# The image is opened read-only in practice: nothing here saves it.
	# --no-default-preferences: without it Pharo looks for its settings in the home
	# directory at startup and, finding none, wants a UUID for this computer, which
	# a VM older than 10.3.9 cannot give.
	"$PHARO_VM" --headless "$PHARO_IMAGE" --no-default-preferences st "$@"
}
