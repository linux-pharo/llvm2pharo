#!/bin/sh
# Copy the machine code the VM's JIT wrote for the translated test functions to files,
# to read what a translated method really becomes (which operations are sends, which
# are inline). Linux only: it reads the VM's memory through /proc.
#
#   scripts/jit-code.sh OUT_DIR [HEX]...
#
# OUT_DIR receives one file per executable region of the VM. Each HEX is a byte pattern
# to look for, as it lies in memory; for every match the objdump command that
# disassembles the code before it is printed. A method is found by a constant it uses:
# a SmallInteger n is (n << 3) | 1 in 8 bytes, little-endian, so the 32-bit mask
# 16rFFFFFFFF is f9ffffff07000000, and 16r1FFFFFFF, which only mix_loop uses, is
# f9ffffff00000000.
set -eu
. "$(dirname "$0")/env.sh"

[ $# -ge 1 ] || { echo "usage: $0 OUT_DIR [HEX]..." >&2; exit 2; }
out=$1
shift
find=""
for pattern in "$@"; do find="$find --find $pattern"; done

"$ROOT/scripts/build-fixtures.sh"
# shellcheck disable=SC2086
python3 "$ROOT/scripts/jit-code-dump.py" --wait-for L2P-JIT-READY --out "$out" $find -- \
	"$PHARO_VM" --headless "$PHARO_IMAGE" st "$ROOT/scripts/load.st" "$ROOT/scripts/jit-code.st"
