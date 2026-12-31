# Log

Dated notes on what was tried, newest last. Failures stay in.

## 2026-12-31

- First code: the binding to libLLVM and the bitcode reader. LLVM references
  are passed over the FFI as plain integers, not as `ExternalAddress`
  objects. They are opaque anyway, and integers are cheap dictionary keys.
- The diagnostic handler of the LLVM context is an FFI callback. It works on
  Linux aarch64, and gives the reason when a file cannot be read ("Invalid
  bitcode signature") instead of a line on stderr.
- **Loading failed at first** on Linux aarch64: Pharo 14 needs VM 10.3.9 for
  UUIDs, the newest prebuilt VM for this platform is 10.2.1, and Monticello
  creates a UUID for every package it loads from Tonel. `scripts/load.st`
  now installs a fallback in the unsaved image. This goes away with a newer VM.
- Bitcode from a newer producer: rustc 1.99.1 (LLVM 23.1.1) output for a
  two-instruction function was refused by `llvm-dis` 21 and 22 ("Invalid
  summary version 14"), but libLLVM 21.1 and 22.1 read it through
  `LLVMParseBitcodeInContext2`, which does not parse the summary. Larger
  files from a newer producer can still fail on unknown attribute kinds, so
  the rule stays: read with a libLLVM as new as the writer.
- Loading the three packages and reading the test bitcode takes under two
  seconds on this machine; the FFI walk is not a bottleneck at this size.
- The first translation works: the four functions of `tests/c/basics.c` give
  the reference's results for 1,000 inputs each. It worked on the first run
  of the comparison, which says more about the size of the functions than
  about the translator; the instruction set it covers is tiny.
- Built with `OCIRBuilder`. Two things were not as planned:
  - Its jump labels are single-use: `jumpAheadTarget:` resolves one pending
    jump and `jumpBackTo:` consumes one announced target. A block entered by
    several branches needs the target announced once per branch. That is
    enough for arbitrary control flow, including loops with two entries.
  - `pushLiteral:` puts every integer except a few special ones in the
    literal frame. The plan was to push constants with the push-integer
    bytecode and keep literals for selectors, because the JIT does not
    compile methods with more than 60 literals. A function with many
    distinct constants will hit that limit until the tool emits those
    bytecodes itself.
- One measurement, one run, on a shared machine (`scripts/measure.sh`; the
  reference is node calling the WebAssembly export in a loop):

  | Case | Pharo method | WebAssembly in node |
  |---|---|---|
  | `mix_loop`, 255 rounds | 6,150 ns | 342 ns |
  | `mix_loop`, 0 rounds | 66 ns | |
  | `struct_ptr` | 2,790 ns | 30 ns |
  | `func_ptr` | 143 ns | 16 ns |
  | `mul64`, small values | 588 ns | |
  | `mul64`, large values | 2,430 ns | 17 ns |

  32-bit code is about 20 times slower than the reference. 64-bit code is
  about 100 times slower even when the values are small: the wrap-around is
  `bitAnd: 16rFFFFFFFFFFFFFFFF`, that mask is a LargePositiveInteger, and
  `bitAnd:` with a large integer argument leaves the fast path whatever the
  receiver is. `struct_ptr` is slow for the same reason, not because of its
  memory accesses.
