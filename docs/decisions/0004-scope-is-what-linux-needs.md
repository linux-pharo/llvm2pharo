# 0004 The scope is what Linux needs

- Date: 2026-12-31
- Status: Decided
- Decided by: maintainer

## Context

A tool named "llvm2pharo" invites the question whether it translates anything
that compiles to LLVM IR. It could grow in that direction: floating point,
vectors, exception handling, the runtimes of C++ and Rust. Each is a project
of its own, and none of them is needed to boot a kernel.

## Decision

Implement only what the Linux kernel really emits when built without an MMU,
for one CPU, up to a small init: those LLVM instructions, intrinsics and
types, and nothing else.

- Anything else makes the tool stop and report the name of what it met, the
  function it was in, and how often it occurs. It does not guess and does not
  silently skip.
- Not implemented: floating point, vector types, exception handling
  instructions, the C++ and Rust runtimes.
- Nothing is added ahead of need. What to build next is decided by counting:
  once the kernel can be compiled to bitcode, count its instructions,
  intrinsics and types, and implement in order of frequency. Until then, only
  what the first four C test functions need.
- The entry point stays language-neutral: it takes bitcode and never calls a
  compiler. That costs nothing, and other languages work whenever their
  output stays inside the scope.

## Options not taken

- **Full support for LLVM IR.** A general "run LLVM languages on Pharo" tool
  would be worth more to more people, but it would turn a kernel port into a
  compiler project with no end, and the kernel would wait for features it
  does not use.

## Consequences

The value of the tool outside the kernel is whatever falls inside the
kernel's subset: freestanding C, and code in other languages that sticks to
integers, pointers and plain control flow.
