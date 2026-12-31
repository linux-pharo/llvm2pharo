# llvm2pharo

llvm2pharo reads LLVM bitcode and turns each function into a Pharo method
(Sista V1 bytecode). No CPU emulator sits in between: a C function becomes a
method, a C call becomes a message send, and C memory is one `ByteArray`.

It is the translator of the [linux-pharo](https://github.com/linux-pharo)
project, which adds the Pharo VM to the Linux kernel as an architecture
(`arch/pharo`), so that the kernel boots inside a Pharo image.

## Status

This repository is public from its first day, on purpose. It shows the work
as it happens, including what does not work yet and what was tried and dropped.

**Works**

- Reading a bitcode file from Pharo through libLLVM's C API (FFI) into plain
  Pharo objects: globals with their initializers, functions, basic blocks,
  instructions and operands.
- Translating functions to methods and running them in the same image. Four
  small C functions (`tests/c/basics.c`: a loop that accumulates, a pointer to
  a struct on the C stack, function pointers from a table in data, 64-bit
  multiplication and division) give the same results as a reference run for
  1,000 generated inputs each. The reference is the same C compiled to
  WebAssembly and run by node.
- What that needed, and nothing more: `add sub mul udiv and or xor`, `shl
  lshr ashr` by a constant, `icmp eq`, `zext sext trunc`, `select`, `phi`,
  `br`, `ret`, `load store getelementptr alloca`, direct and indirect `call`,
  the intrinsics `llvm.lifetime.*` and `llvm.smin`, integers up to 64 bits,
  globals initialized with integers, addresses and function pointers.
- Refusing the rest by name: one error lists every unsupported thing in the
  module, how often it occurs and in which functions.
- Printing a listing of what was read (`scripts/listing.sh`), numbered like
  the output of `llvm-dis`.
- Choosing which libLLVM to open in one place, and reporting the reader's
  version when a file cannot be read.

**Does not work yet**

- Most of LLVM IR: the other `icmp` predicates, shifts by a variable amount,
  signed division, `switch`, variable arguments, the memory intrinsics, and
  whatever else the kernel turns out to need. These are added in the order
  of how often the kernel uses them, once it can be compiled to bitcode.
- Functions with more than 63 values (arguments plus instruction results).
  Every value has its own method temporary for now.
- Speed. It is 10 to 100 times slower than the WebAssembly reference on the
  test functions (`scripts/measure.sh`); 64-bit arithmetic is the slowest
  part. See the [log](https://github.com/linux-pharo/linux-pharo/blob/main/docs/log.md).
- Linking several modules, and laying out a kernel image.
- The file format that carries translated methods from the tool image to the
  image that runs them (see the decision
  [Two images](https://github.com/linux-pharo/linux-pharo/blob/main/docs/decisions/0003-two-images.md)). Methods currently run in
  the image that translated them.

## Scope

llvm2pharo implements what the Linux kernel needs: the LLVM instructions,
intrinsics and types that a kernel built without an MMU, for one CPU, up to a
small init, really contains. Everything else makes the tool stop and say what
it met, in which function, and how often. Floating point, vectors, exception
handling instructions and the C++ and Rust runtimes are not implemented, and
nothing is added ahead of need.

The entry point takes bitcode and nothing else. It does not know which
language or compiler wrote the file, so other languages work when what they
emit happens to stay inside this scope.

See the decision [The scope is what Linux needs](https://github.com/linux-pharo/linux-pharo/blob/main/docs/decisions/0004-scope-is-what-linux-needs.md).

## Requirements

- A Pharo 14 image (the full image, which has the FFI) and a Pharo VM.
- libLLVM as a shared library. The library must be as new as the compiler
  that wrote the bitcode, or newer: LLVM reads bitcode from older releases,
  not from newer ones. The newest `libLLVM.so.<major>.1` found is used; set
  `LLVM2PHARO_LIBLLVM` to a file name or path to choose another.
- clang with the `wasm32` target, `wasm-ld` and node, only to build the test
  inputs and the reference run. The tool itself never calls a compiler.

Developed on Linux aarch64 with clang 21 and libLLVM 21 and 22.

## Running

```sh
export PHARO_VM=/path/to/pharo                # the VM launcher
export PHARO_IMAGE=/path/to/Pharo.image       # default: build/image/Pharo.image

scripts/test.sh                               # build the test inputs, run all tests
scripts/listing.sh build/c/basics.bc          # print what the reader sees
scripts/measure.sh                            # time the translated test functions
```

The scripts load the code from `src/` into the image each time and never save
the image.

To load it into your own image:

```smalltalk
Metacello new
	baseline: 'LLVM2Pharo';
	repository: 'tonel:///path/to/llvm2pharo/src';
	load.

(L2PBitcodeReader readFile: '/path/to/file.bc') listing.

machineClass := L2PModuleCompiler compileFile: '/path/to/file.bc'.
machineClass new call: 'mix_loop' withArguments: #( 1 10 ).
```

Arguments and results are unsigned integers: a 32-bit `-1` is `16rFFFFFFFF`.

### Note for Linux aarch64

Pharo 14 asks the VM for UUIDs, which needs VM 10.3.9 or newer, and loading a
package needs a UUID. The newest prebuilt VM for Linux aarch64 is 10.2.1.
`scripts/load.st` installs a fallback (random bytes) in the unsaved image when
the VM cannot answer. With a newer VM the fallback is not installed.

## Layout

| Path | What is there |
|---|---|
| `src/LLVM2Pharo-LLVM` | The binding to libLLVM's C API, and the choice of library |
| `src/LLVM2Pharo-IR` | The module as Pharo objects, and the bitcode reader |
| `src/LLVM2Pharo-Compiler` | Functions to methods; globals and function numbers to a memory image |
| `src/LLVM2Pharo-Runtime` | The class translated methods are installed in; needs no FFI |
| `src/LLVM2Pharo-Tests` | SUnit tests |
| `tests/c` | C sources the tests are built from, and which functions to compare |
| `tests/reference` | The reference run: the WebAssembly build of a test program, driven by node |
| `scripts` | One command per task: `test.sh`, `listing.sh`, `measure.sh`, and `normalize.sh` (rewrite `src/` the way Pharo writes Tonel) |

## Documentation

The project's documentation lives in one place, the
[linux-pharo](https://github.com/linux-pharo/linux-pharo) repository: the
[decisions](https://github.com/linux-pharo/linux-pharo/blob/main/docs/decisions) (why LLVM IR and not WebAssembly, why this scope,
why two images), the [log](https://github.com/linux-pharo/linux-pharo/blob/main/docs/log.md) of what was tried, including what
failed, and the [measurements](https://github.com/linux-pharo/linux-pharo/blob/main/docs/measurements.md).

## License

MIT. See `LICENSE`.
