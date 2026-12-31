# 0003 Two images: one for the tool, one to run

- Date: 2026-12-31
- Status: Working plan (the maintainer asked for it to proceed; the file format
  between the two images is not designed yet)

## Context

The translator needs libLLVM, so it needs the FFI, which is part of the full
Pharo image. The translated kernel needs none of that to run. The maintainer
asked whether the standard image is not too heavy.

Measured once on a busy machine (Pharo 14, Linux aarch64), so the numbers are
rough:

| Image | Size | Classes | Start and evaluate one expression | Peak memory |
|---|---|---|---|---|
| Full image | 60 MB (plus 46 MB of sources) | 11,026 | 3.5 to 4.4 s | 96 to 98 MB |
| Minimal image published by Pharo | 8.4 MB | 1,112 | 0.17 to 0.36 s | 22 to 24 MB |

The minimal image has the compiler, the bytecode encoder, Process and
Semaphore, and standard I/O. It has no FFI.

## Decision

Use two images.

- **Tool image**: the full image. Loads libLLVM, reads bitcode, translates.
- **Run image**: the minimal image plus a loader and the runtime. No FFI, no
  LLVM. Saved with the kernel loaded, it is the `vmlinux`.
- Between them: a file written by the tool and read by the loader, holding
  for each function its selector, argument and temporary counts, literals,
  bytecode, and the places to patch (addresses of globals, function numbers).

The same file format is meant to serve as the executable format for user
programs, and as the output of an LLVM backend if one is ever written (0002).

## Options not taken

- **One full image for everything.** Simplest. The running kernel would carry
  the FFI, LLVM bindings and 11,000 classes it never uses, and start ten
  times slower.
- **Load the FFI into the minimal image.** One image, but the run image then
  carries FFI and LLVM. Size after loading was not measured.
- **Write the image file directly from the tool.** Close to how Pharo itself
  is bootstrapped, but the tool would have to lay out the object memory.

## When to turn back

If the file format and loader hold up the translator, develop with one full
image and split when the kernel boots. This repository starts that way: the
first milestone runs translated methods in the tool image.
