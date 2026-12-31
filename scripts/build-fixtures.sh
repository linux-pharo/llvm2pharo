#!/bin/sh
# Compile the C files under tests/c to LLVM bitcode under build/c.
# The translator itself never calls a compiler: it only reads bitcode.
set -eu
. "$(dirname "$0")/env.sh"

mkdir -p "$ROOT/build/c"
for source in "$ROOT"/tests/c/*.c; do
	name=$(basename "$source" .c)
	"$CLANG" --target=wasm32-unknown-unknown -O2 -nostdlib -c -emit-llvm \
		"$source" -o "$ROOT/build/c/$name.bc"
done
