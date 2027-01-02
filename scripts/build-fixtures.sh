#!/bin/sh
# Build the test inputs under build/c from the C files under tests/c:
#   NAME.bc        LLVM bitcode, what the translator reads
#   NAME.wasm      the same C as WebAssembly, the reference
#   NAME.expected  what the reference answers for generated inputs (needs NAME.cases,
#                  or NAME.native-cases for a reference built for this machine)
# The translator itself never calls a compiler: it only reads bitcode.
set -eu
. "$(dirname "$0")/env.sh"

NODE=${NODE:-node}
CASES_PER_FUNCTION=${CASES_PER_FUNCTION:-1000}
# Floating point is compared with the processor of this machine, on more inputs: the
# special values and every pair of them come first (tests/reference/make-native.mjs).
NATIVE_CASES_PER_FUNCTION=${NATIVE_CASES_PER_FUNCTION:-10000}
# The kernel is built with these three -f flags. Without -fno-strict-overflow,
# signed overflow is undefined and two correct compilers may answer differently.
FLAGS="--target=wasm32-unknown-unknown -O2 -nostdlib \
	-fno-strict-overflow -fno-strict-aliasing -fno-delete-null-pointer-checks"

mkdir -p "$ROOT/build/c"
for source in "$ROOT"/tests/c/*.c; do
	name=$(basename "$source" .c)
	out="$ROOT/build/c/$name"
	"$CLANG" $FLAGS -c -emit-llvm "$source" -o "$out.bc"
	native="$ROOT/tests/c/$name.native-cases"
	if [ -f "$native" ]; then
		mkdir -p "$out.native"
		CLANG="$CLANG" "$NODE" "$ROOT/tests/reference/make-native.mjs" "$source" "$native" "$NATIVE_CASES_PER_FUNCTION" "$out.native" > "$out.expected"
		continue
	fi
	cases="$ROOT/tests/c/$name.cases"
	[ -f "$cases" ] || continue
	"$CLANG" $FLAGS -Wl,--no-entry -Wl,--export-all "$source" -o "$out.wasm"
	"$NODE" "$ROOT/tests/reference/make-expected.mjs" "$out.wasm" "$cases" "$CASES_PER_FUNCTION" > "$out.expected"
done
