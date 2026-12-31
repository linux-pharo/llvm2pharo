# 0005 Borrow the wasm32 triple

- Date: 2026-12-31
- Status: Working plan (to be confirmed when the kernel is first compiled)

## Context

clang needs a target triple to emit IR: it fixes the size of pointers and
`long`, struct layout, calling convention details and which inline assembly
is accepted. There is no Pharo triple (see 0002).

## Decision

Compile with `--target=wasm32-unknown-unknown` and read the resulting IR.

- Pointers and `long` are 32 bits, so every address and most values fit in a
  SmallInteger.
- The reference run used for checking (the same C as wasm, run by node) has
  exactly the same type sizes and layout.
- The Linux/Wasm port shows that the kernel can be compiled for this triple.
- The triple accepts no machine-code inline assembly, which forces
  `arch/pharo` to be written in C and asm-generic.

## Options not taken

- **Another 32-bit triple (for example riscv32 or i386).** Would bring
  machine-code inline assembly and no matching reference run.

## Open

Whether an unmodified clang can compile the whole kernel to bitcode for this
triple has not been tried. Linux/Wasm patches the wasm linker and assembler,
which this route does not use, but the kernel may still need its tree.
