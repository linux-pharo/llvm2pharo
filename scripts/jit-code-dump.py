#!/usr/bin/env python3
"""Dump the executable anonymous memory of a child process (the code a JIT wrote).

Runs a command, waits until it prints a marker line, then copies every
anonymous executable mapping of that process to a file and looks for byte
patterns in them. The command must stay alive after the marker (let it sleep).
The child is started by this script because Linux (Yama ptrace_scope 1) lets
only an ancestor read /proc/PID/mem.

  jit-code-dump.py --wait-for READY --out DIR [--find HEX]... -- COMMAND [ARG]...

Each mapping is written to DIR/zone-START.bin. For every --find pattern (hex
bytes as they lie in memory) the addresses of the matches are printed, with an
objdump command that disassembles the bytes before a match.

scripts/jit-code.sh runs it on the translated test functions.

Uses the standard library only. --self-test checks the tool against a child
that maps a page with a known pattern.
"""

import argparse
import os
import signal
import subprocess
import sys
import tempfile
import time
import unittest


def executable_anonymous_mappings(pid):
    """(start, end) of the mappings of PID that are executable and not backed by a file."""
    found = []
    with open(f"/proc/{pid}/maps", encoding="ascii") as maps:
        for line in maps:
            fields = line.split()
            if "x" in fields[1] and len(fields) < 6:
                start, end = (int(part, 16) for part in fields[0].split("-"))
                found.append((start, end))
    return found


def read_memory(pid, start, end):
    with open(f"/proc/{pid}/mem", "rb", buffering=0) as memory:
        memory.seek(start)
        return memory.read(end - start)


def matches(data, pattern):
    position = data.find(pattern)
    while position >= 0:
        yield position
        position = data.find(pattern, position + 1)


def wait_for_marker(child, marker, timeout):
    """Echo the child's output until a line contains MARKER. False if it ended or timed out first."""
    deadline = time.monotonic() + timeout
    for raw in child.stdout:
        line = raw.decode(errors="replace")
        sys.stderr.write(line)
        if marker in line:
            return True
        if time.monotonic() > deadline:
            return False
    return False


def dump(command, marker, timeout, out_dir, patterns, machine):
    child = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    try:
        if not wait_for_marker(child, marker, timeout):
            print(f"the marker {marker!r} did not appear", file=sys.stderr)
            return 1
        os.makedirs(out_dir, exist_ok=True)
        for start, end in executable_anonymous_mappings(child.pid):
            data = read_memory(child.pid, start, end)
            path = os.path.join(out_dir, f"zone-{start:x}.bin")
            with open(path, "wb") as out:
                out.write(data)
            print(f"{path}: {len(data)} bytes at {start:#x}")
            for pattern in patterns:
                for position in matches(data, pattern):
                    address = start + position
                    print(
                        f"  {pattern.hex()} at {address:#x}: objdump -D -b binary -m {machine} "
                        f"--adjust-vma={start:#x} --start-address={max(start, address - 4096):#x} "
                        f"--stop-address={address + len(pattern):#x} {path}"
                    )
        return 0
    finally:
        child.send_signal(signal.SIGKILL)
        child.wait()


PATTERN = bytes.fromhex("f9ffffff07000000")
CHILD_WITH_A_KNOWN_PAGE = (
    "import mmap, time\n"
    "zone = mmap.mmap(-1, 4096, flags=mmap.MAP_PRIVATE | mmap.MAP_ANONYMOUS,\n"
    "                 prot=mmap.PROT_READ | mmap.PROT_WRITE | mmap.PROT_EXEC)\n"
    f"zone[100:108] = bytes.fromhex('{PATTERN.hex()}')\n"
    "print('READY', flush=True)\n"
    "time.sleep(30)\n"
)


class DumpTest(unittest.TestCase):
    """A child maps one executable page holding a known pattern; the dump must contain it once."""

    def test_matches_finds_every_position(self):
        self.assertEqual(list(matches(b"abcabc", b"bc")), [1, 4])

    def test_dump_holds_the_pattern_of_the_child(self):
        out = tempfile.TemporaryDirectory()
        self.addCleanup(out.cleanup)
        command = [sys.executable, "-c", CHILD_WITH_A_KNOWN_PAGE]
        self.assertEqual(dump(command, "READY", 20, out.name, [PATTERN], "aarch64"), 0)
        hits = 0
        for name in os.listdir(out.name):
            with open(os.path.join(out.name, name), "rb") as zone:
                hits += sum(1 for _ in matches(zone.read(), PATTERN))
        self.assertEqual(hits, 1)

    def test_missing_marker_is_reported(self):
        out = tempfile.TemporaryDirectory()
        self.addCleanup(out.cleanup)
        self.assertEqual(
            dump(
                [sys.executable, "-c", "print('no')"],
                "READY",
                20,
                out.name,
                [],
                "aarch64",
            ),
            1,
        )


def self_test():
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(DumpTest)
    return 0 if unittest.TextTestRunner().run(suite).wasSuccessful() else 1


def main():
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument(
        "--wait-for",
        metavar="MARKER",
        help="dump when a line of the command's output contains this",
    )
    parser.add_argument(
        "--timeout",
        type=float,
        default=300,
        help="seconds to wait for the marker (default 300)",
    )
    parser.add_argument("--out", metavar="DIR", help="directory for the dumps")
    parser.add_argument(
        "--find",
        metavar="HEX",
        action="append",
        default=[],
        help="byte pattern to look for (repeatable)",
    )
    parser.add_argument(
        "--machine",
        default="aarch64",
        help="objdump -m value for the printed command (default aarch64)",
    )
    parser.add_argument(
        "--self-test",
        action="store_true",
        help="check the tool against a child that maps a known page",
    )
    parser.add_argument("command", nargs=argparse.REMAINDER, help="-- COMMAND [ARG]...")
    arguments = parser.parse_args()
    if arguments.self_test:
        return self_test()
    command = (
        arguments.command[1:] if arguments.command[:1] == ["--"] else arguments.command
    )
    if not (command and arguments.wait_for and arguments.out):
        parser.error("--wait-for, --out and a command are required")
    return dump(
        command,
        arguments.wait_for,
        arguments.timeout,
        arguments.out,
        [bytes.fromhex(pattern) for pattern in arguments.find],
        arguments.machine,
    )


if __name__ == "__main__":
    sys.exit(main())
