# Shared settings for the scripts in this directory. Source it, do not run it.
#
#   PHARO_VM     the Pharo VM launcher             (default: pharo on PATH)
#   PHARO_IMAGE  a Pharo 14 image, never modified  (default: build/image/Pharo.image)
#   CLANG        the compiler for the test inputs  (default: clang)
#   LLVM2PHARO_LIBLLVM  the libLLVM to read bitcode with (default: newest found)

ROOT=$(cd "$(dirname "$0")/.." && pwd)
PHARO_VM=${PHARO_VM:-pharo}
PHARO_IMAGE=${PHARO_IMAGE:-$ROOT/build/image/Pharo.image}
CLANG=${CLANG:-clang}
export LLVM2PHARO_ROOT="$ROOT"

run_pharo() {
	# The image is opened read-only in practice: nothing here saves it.
	"$PHARO_VM" --headless "$PHARO_IMAGE" st "$@"
}
