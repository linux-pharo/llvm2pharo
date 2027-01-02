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
- Translating functions to methods and running them in the same image.
  Sixteen small C functions (`tests/c/basics.c`, `tests/c/control.c`: loops,
  a struct on the C stack, function pointers from a table in data, 64-bit
  arithmetic, a switch, signed and unsigned comparisons, shifts) give the same
  results as a reference run for 1,000 generated inputs each. The reference
  is the same C compiled to WebAssembly and run by node.
- What is implemented is what those functions and the first files of the
  kernel's `lib/` needed, and nothing more: `add sub mul udiv sdiv urem and
  or xor shl lshr ashr`, `sdiv srem`, `icmp`, `zext sext trunc ptrtoint
  inttoptr freeze`, `select`, `phi`, `br`, `switch`, `ret`, `load store
  getelementptr alloca` (of a size known only at run time too), `extractvalue`, direct, indirect and variadic `call`,
  the intrinsics `llvm.lifetime.*`, `va_start va_end va_copy ptrmask smin smax
  umin umax abs bswap fshl fshr stacksave stackrestore ctlz cttz ctpop usub.sat uadd.sat ucmp scmp
  memcpy memmove memset`, the checked additions, subtractions and
  multiplications, `fence atomicrmw cmpxchg` (one CPU: a read and a write),
  `bitreverse`, `unreachable`, inline assembly that is empty or only a
  comment, integers up to 64
  bits, globals initialized with integers, addresses and function pointers.
- Floating point of 32 and 64 bits: `fadd fsub fmul fdiv frem fneg`, every
  predicate of `fcmp`, the conversions to and from integers, `fpext fptrunc`,
  and `llvm.fabs floor ceil sqrt trunc rint nearbyint round roundeven
  copysign fma fmuladd minnum maxnum is.fpclass`. A value is kept as the
  integer its bits make and becomes a Pharo Float only where something is
  computed (`L2PFloatingPoint`). `tests/c/floating.c` is compared bit for bit
  with the same C built for the processor that runs the tests, 10,000 calls a
  function: the special values and every pair of them, then random ones. The
  few results C and LLVM leave open (which of two zeros `fmin` answers, say)
  are given one answer in that file. `llvm.fmuladd` rounds twice, and `llvm.fma`
  once. Where LLVM has no result (`fptosi` of a value that does not fit) there
  is the one aarch64 gives. There are no other rounding modes than to the
  nearest, and no exception flags.
- Thread-local variables: each is at a fixed distance below the machine's
  `threadPointer`. Whoever starts a thread gives it a copy of what lies between
  `__tls_start` and `__tls_end`, two symbols that the translator defines
  (`L2PModuleCompiler`).
- Values share method temporaries: a value has one only while it is alive.
  When more than about 40 are alive at once, the rest go to an array the
  method holds, up to 256 more.
- Real kernel code: nineteen files of the Linux kernel's `lib/` (strings,
  sorting, number parsing, `vsnprintf` and `sscanf`, CRCs, 64-bit division,
  bitmaps; 262 functions) compiled to bitcode, translated, and compared with
  the reference through 17 driver functions, 1,000 inputs each: all equal.
  That check lives in the
  [linux-pharo](https://github.com/linux-pharo/linux-pharo) repository
  (`checks/kernel-lib`), because the kernel is GPL and this tool is MIT.
- A whole kernel as one module: the Linux/Wasm kernel (9,751 functions,
  linked with `llvm-link`) is translated without being run, and every one of
  its functions becomes a method. Globals are placed by section,
  with the symbols at the section borders, from a small text file that
  stands in for the linker script (`L2PModuleCompiler>>layoutFile:`).
  Assembler text and intrinsics that belong to another machine become sends
  the host has to implement (`hostHooks`). `scripts/report.sh` prints the
  numbers, and `scripts/save.sh` saves an image with the translated program
  in it, so that running it again does not translate again.
- Running a program without the translator: `scripts/method-file-write.sh`
  writes a translated program to a method file, and
  `scripts/method-file-image.sh` loads that file into Pharo's minimal image,
  which has no FFI and nothing of LLVM, and saves it. The loader
  (`LLVM2Pharo-Loader`) needs no compiler; it checks the file and names what
  is wrong with one it cannot load. The VM's primitives refuse to store a
  64-bit value beyond the SmallInteger range and Pharo then turns to the
  FFI, so the runtime brings a small backend of its own for images without
  one (`L2PMemoryBackend`). The format is described in the class
  comment of `L2PMethodFileFormat`, and the reasons in the decision
  [The method file](https://github.com/linux-pharo/linux-pharo/blob/main/docs/decisions/0016-the-method-file.md).
- Programs that can be placed (`L2PModuleCompiler>>relativeData:`): the
  methods hold no address of a global. Where a function names one, its
  method adds a base, a variable of the running machine, to the address the
  global was laid out at, and the class lists the words of the initial data
  that hold such addresses. One class then serves every running copy,
  wherever its globals are, and several copies in one memory
  (`L2PMachine class>>newAt:`, `placeDataIn:at:`). Such a program is
  written as a method file of kind 1, which is what an executable for user
  space is. A program that has its memory to itself, like the kernel, is
  translated as before, with its addresses in the methods. The reasons are
  in the decision
  [User programs as method files](https://github.com/linux-pharo/linux-pharo/blob/main/docs/decisions/0021-programs-as-method-files.md).
- Counting what a set of bitcode files needs and what of it is missing
  (`scripts/census.sh`), and comparing any translated program with a
  reference run (`scripts/compare.sh`). The count is how the next thing to
  implement is chosen.
- Refusing the rest by name: one error lists every unsupported thing in the
  module, how often it occurs and in which functions.
- Or going on without it (`L2PModuleCompiler>>stubUnsupported:`, which the
  scripts that translate whole programs use): an instruction that cannot be
  translated becomes a stop in its place that names it, so the function
  works on every path that does not get there. A function that
  cannot be translated as a whole stops when it is called. `scripts/report.sh`
  counts the three kinds apart: translated, translated in part, not
  translated.
- Printing a listing of what was read (`scripts/listing.sh`), numbered like
  the output of `llvm-dis`.
- Choosing which libLLVM to open in one place, and reporting the reader's
  version when a file cannot be read.

**Does not work yet**

- Vectors, loads and stores of 128-bit integers, jumps to the address of a
  label, and floating point of any other width than 32 and 64 bits. For the
  wasm32 triple a `long double` is 128 bits wide; compile with
  `-Xclang -mlong-double-64`, C library included, to make it a `double`.
- Running the Linux/Wasm kernel: its host does not exist, and 316 of its
  methods have more literals than the JIT of a released VM accepts (60).
  The kernel that runs is the one built for `arch/pharo`, in the
  [linux-pharo](https://github.com/linux-pharo/linux-pharo) repository.
- Speed. It is 10 to 100 times slower than the WebAssembly reference on the
  test functions (`scripts/measure.sh`); values beyond 2^60 in either
  direction are the slowest part (64-bit values are kept signed, so small
  negative numbers are not among them). Where
  the time goes and what is planned:
  [performance](https://github.com/linux-pharo/linux-pharo/blob/main/docs/design/performance.md).
- Linking several modules, and laying out a kernel image.
- Code for the instruction sets the project adds to the VM: a method file
  can carry it beside the portable code, but nothing emits it yet.

## Scope

llvm2pharo implements what the Linux kernel needs: the LLVM instructions,
intrinsics and types that a kernel built without an MMU, for one CPU, up to a
small init, really contains. Everything else makes the tool stop and say what
it met, in which function, and how often. Vectors, exception handling
instructions and the C++ and Rust runtimes are not implemented, and nothing is
added ahead of need.

The entry point takes bitcode and nothing else. It does not know which
language or compiler wrote the file, so other languages work when what they
emit happens to stay inside this scope.

See the decision [The scope is what Linux needs](https://github.com/linux-pharo/linux-pharo/blob/main/docs/decisions/0004-scope-is-what-linux-needs.md).

## Requirements

- Pharo 15: the full image, which has the FFI, and a Pharo VM. The exact
  build the project is tested with is named in `scripts/pharo-version`, and
  `scripts/get-image.sh` downloads it. Older Pharo versions are not supported.
- libLLVM as a shared library. The library must be as new as the compiler
  that wrote the bitcode, or newer: LLVM reads bitcode from older releases,
  not from newer ones. The newest `libLLVM.so.<major>.1` found is used; set
  `LLVM2PHARO_LIBLLVM` to a file name or path to choose another.
- clang with the `wasm32` target, `wasm-ld` and node, only to build the test
  inputs and the reference run; the reference for floating point also needs a C
  library for the machine that runs the tests. The tool itself never calls a
  compiler.

Developed on Linux aarch64 with clang 21 and libLLVM 21 and 22.

## Running

```sh
scripts/get-vm.sh                             # a Pharo VM, into build/vm (or set PHARO_VM to yours)
scripts/get-image.sh                          # the pinned Pharo 15 image, into build/image

scripts/test.sh                               # build the test inputs, run all tests
scripts/listing.sh build/c/basics.bc          # print what the reader sees
scripts/measure.sh                            # time the translated test functions
scripts/breakdown.sh                          # where the time goes: one operation per loop, mix_loop by hand
scripts/jit-code.sh /tmp/zone f9ffffff07000000 # copy the JIT's machine code to files (Linux), to disassemble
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

### Other VMs

`scripts/get-vm.sh` downloads a VM built from the project's own branch of the
Pharo VM. With another VM, two things can differ. Pharo 15 asks the VM for
UUIDs, which needs VM 10.3.9 or newer, and loading a package needs one; the
newest VM that Pharo publishes for Linux aarch64 is 10.2.1. `scripts/load.st`
installs a fallback (random bytes) in the unsaved image when the VM cannot
answer. And on that VM the primitive that reads 64 bits signed from a
`ByteArray` is wrong outside the small-integer range, which is why the
translator reads 64 bits as two halves.

## Layout

| Path | What is there |
|---|---|
| `src/LLVM2Pharo-LLVM` | The binding to libLLVM's C API, and the choice of library |
| `src/LLVM2Pharo-IR` | The module as Pharo objects, and the bitcode reader |
| `src/LLVM2Pharo-Compiler` | Functions to methods; globals and function numbers to a memory image |
| `src/LLVM2Pharo-Runtime` | The class translated methods are installed in; needs no FFI |
| `src/LLVM2Pharo-Loader` | The method file's format and its loader; needs the runtime only, and runs in a minimal image |
| `src/LLVM2Pharo-MethodFile` | The writer of method files |
| `src/LLVM2Pharo-Tests` | SUnit tests |
| `tests/c` | C sources the tests are built from, and which functions to compare |
| `tests/reference` | The reference runs: the WebAssembly build of a test program, driven by node, and for floating point the build for the processor that runs the tests |
| `scripts` | One command per task: `get-vm.sh`, `get-image.sh`, `test.sh`, `listing.sh`, `census.sh` (count what bitcode files need), `compare.sh` (translate a program and compare it with a reference run), `report.sh` (translate a whole program without running it and print the numbers), `save.sh` (translate once and save an image that holds the program), `method-file-write.sh` (translate and write a method file), `get-minimal-image.sh` and `method-file-image.sh` (make an image that only runs the program in a method file), `method-file-compare.sh` (compare a program kept in an image with a reference run), `measure.sh`, `breakdown.sh` (what single operations cost), `jit-code.sh` (the machine code the JIT wrote), and `normalize.sh` (rewrite `src/` the way Pharo writes Tonel) |

## Documentation

The project's documentation lives in one place, the
[linux-pharo](https://github.com/linux-pharo/linux-pharo) repository: the
[decisions](https://github.com/linux-pharo/linux-pharo/blob/main/docs/decisions) (why LLVM IR and not WebAssembly, why this scope,
why two images), the [log](https://github.com/linux-pharo/linux-pharo/blob/main/docs/log.md) of what was tried, including what
failed, and the [measurements](https://github.com/linux-pharo/linux-pharo/blob/main/docs/measurements.md).

## License

MIT. See `LICENSE`.
