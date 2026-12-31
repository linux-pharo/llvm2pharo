# 0002 An LLVM backend comes later, if at all

- Date: 2026-12-31
- Status: Working plan (the order was recommended and is being followed; whether
  to add a backend at all is decided after the kernel runs)

## Context

There are two ways to go through LLVM:

1. Read LLVM IR from Pharo and translate it there (this repository).
2. Add a Pharo target to LLVM and clang, so that `clang --target=pharo`
   emits something the image loads.

## Decision

Do the first now. Decide about the second once the kernel runs.

- Reading IR shows a working function within days; a backend needs weeks
  before the first function runs, most of it spent wiring a target into LLVM.
- A backend means carrying a fork of LLVM for as long as the project lives.
- A backend can later be added as a thin layer on top: it would emit the same
  method file format that this tool will write (see 0003), and the loader and
  runtime would be shared.

## Options not taken

- **Start with the backend.** The most visible result ("Pharo is a
  compilation target"), but the slowest path to anything running, and its
  contents would be close to a copy of the WebAssembly backend, which makes
  upstreaming unlikely.

## What this costs

Until a backend exists, this project cannot be called a compiler that targets
Pharo. It is a translator that runs after the compiler.
