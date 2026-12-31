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
  instructions and operands. `getelementptr` indices are already reduced to
  byte offsets, using the data layout of the module.
- Printing a listing of what was read (`scripts/listing.sh`), numbered like
  the output of `llvm-dis`.
- Choosing which libLLVM to open in one place, and reporting the reader's
  version when a file cannot be read.

**Does not work yet**

- Translating anything to methods. Nothing is executable yet.
- The reference run (the same C compiled to WebAssembly and run by node) that
  translated methods will be compared against.
- Placing globals in linear memory, numbering functions for function pointers.
- The file format that carries translated methods from the tool image to the
  image that runs them (see `docs/decisions/0003-two-images.md`).

The first goal is four small C functions (a loop that accumulates, a pointer
to a struct, function pointers, 64-bit multiplication) giving the same results
as the reference run for 1,000 inputs each.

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

See `docs/decisions/0004-scope-is-what-linux-needs.md`.

## Requirements

- A Pharo 14 image (the full image, which has the FFI) and a Pharo VM.
- libLLVM as a shared library. The library must be as new as the compiler
  that wrote the bitcode, or newer: LLVM reads bitcode from older releases,
  not from newer ones. The newest `libLLVM.so.<major>.1` found is used; set
  `LLVM2PHARO_LIBLLVM` to a file name or path to choose another.
- clang with the `wasm32` target, only to build the test inputs. The tool
  itself never calls a compiler.

Developed on Linux aarch64 with clang 21 and libLLVM 21 and 22.

## Running

```sh
export PHARO_VM=/path/to/pharo                # the VM launcher
export PHARO_IMAGE=/path/to/Pharo.image       # default: build/image/Pharo.image

scripts/test.sh                               # build the test inputs, run all tests
scripts/listing.sh build/c/basics.bc          # print what the reader sees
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
```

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
| `src/LLVM2Pharo-Tests` | SUnit tests |
| `tests/c` | C sources the tests are built from |
| `scripts` | One command per task: `test.sh`, `listing.sh`, and `normalize.sh` (rewrite `src/` the way Pharo writes Tonel) |
| `docs/decisions` | Why the project took the paths it took, with the options not taken |
| `docs/log.md` | Dated notes on what was tried, including what failed |

## License

MIT. See `LICENSE`.
