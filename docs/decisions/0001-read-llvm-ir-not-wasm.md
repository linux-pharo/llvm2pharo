# 0001 Read LLVM IR; do not go through WebAssembly

- Date: 2026-12-31
- Status: Decided
- Decided by: maintainer

## Context

The goal is to run the Linux kernel on the Pharo VM as an architecture of its
own: every C function of the kernel becomes a Pharo method. Something has to
turn C into Sista V1 bytecode.

A port of Linux to WebAssembly already boots (Linux/Wasm). The first proposal
was therefore to compile the kernel to wasm with the existing toolchain and
translate wasm functions to Pharo methods. It was the fastest and safest way
to something that runs: only the translator and `arch/pharo` would be new.

## Decision

Go through LLVM instead. Read the LLVM IR that clang emits (as bitcode) and
translate it to Pharo methods directly.

The proposal above was judged on speed and safety alone. The maintainer asked
to also count how interesting the route is and what the result is worth to
others, and on those the LLVM route is better:

- Nothing sits between C and Pharo. With wasm in the middle, the project
  would translate another machine's code; with LLVM IR it translates the
  program.
- The translator is useful beyond the kernel: anything that compiles to LLVM
  IR within the supported subset can become Pharo methods.
- Types and debug information survive in the IR, which leaves a path to
  stepping through C lines in the Pharo debugger.

## Options not taken

- **Through WebAssembly as the main line.** Fastest to a first boot, because
  the kernel-to-wasm half exists. Not taken for the reasons above. Kept in two
  smaller roles: the same C compiled to wasm and run by node is the reference
  that translated methods are compared against, and wasm-ld is the fallback
  for kernel layout (below).
- **Translate RISC-V machine code.** That is emulating a CPU with extra steps:
  privilege state and indirect jumps would all have to be imitated.
- **Translate C source to Smalltalk source.** Needs a GNU C front end of our
  own, and Smalltalk source has no goto.

## What this costs, and when to turn back

The translator must also do a linker's work for the kernel: lay out sections,
create the start and end symbols of the initcall and exception tables, fill
in addresses. That is the riskiest part.

If the layout does not match within two weeks of starting on it, hand only
the layout to wasm-ld. If that still fails, translate the kernel from wasm
and keep this tool for small programs. What was built stays useful either
way: the bitcode reader, the part that turns blocks and values into Sista V1,
and the measurements.
