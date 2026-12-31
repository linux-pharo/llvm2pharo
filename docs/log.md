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
