#!/bin/sh
# Build the test inputs under build/c from the C files under tests/c:
#   NAME.bc        LLVM bitcode, what the translator reads
#   NAME.wasm      the same C as WebAssembly, the reference
#   NAME.expected  what the reference answers for generated inputs (needs NAME.cases)
# The translator itself never calls a compiler: it only reads bitcode.
set -eu
. "$(dirname "$0")/env.sh"

NODE=${NODE:-node}
CASES_PER_FUNCTION=${CASES_PER_FUNCTION:-1000}
FLAGS="--target=wasm32-unknown-unknown -O2 -nostdlib"

mkdir -p "$ROOT/build/c"
for source in "$ROOT"/tests/c/*.c; do
	name=$(basename "$source" .c)
	out="$ROOT/build/c/$name"
	"$CLANG" $FLAGS -c -emit-llvm "$source" -o "$out.bc"
	cases="$ROOT/tests/c/$name.cases"
	[ -f "$cases" ] || continue
	"$CLANG" $FLAGS -Wl,--no-entry -Wl,--export-all "$source" -o "$out.wasm"
	"$NODE" "$ROOT/tests/reference/make-expected.mjs" "$out.wasm" "$cases" "$CASES_PER_FUNCTION" > "$out.expected"
done
