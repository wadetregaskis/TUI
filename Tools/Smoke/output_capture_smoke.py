#!/usr/bin/env python3
"""What an app prints while TUI draws, in a real PTY.

Runs `IdleProbe` in its `output` mode (a button, on `p`, that prints a line to
standard output and one to standard error) and checks:

  1. Captured (the default): pressing the button three times writes none of
     the lines to the terminal while the app runs, and the screen is redrawn
     only by what TUI draws. At ⌃Q every line comes out after the app has
     left the alternate screen, standard output's and standard error's
     interleaved in the order they were printed, and the app ends with status 0.
  2. The sheet: one press's write to standard error puts up a toast, whose
     Show Log button (F6, then Return) opens the Message Log sheet listing the kept
     lines by stream; Done closes it, and the quit still writes them out.
  3. `TUI_CAPTURE_OUTPUT=0`: the same press writes its lines through the
     frame at once, as before capture existed: the control, which shows the
     first check can see such a line at all.

The PTY is both streams, as a terminal is for an app run from a shell, so the
byte stream the harness reads is everything that reached the screen.

Usage:  python3 Tools/Smoke/output_capture_smoke.py [path-to-IdleProbe]
Exits 0 when every case holds. Uses an isolated TUI_CONFIG_DIR and TMPDIR.
"""

import atexit
import os
import pty
import shutil
import struct
import sys
import tempfile
import fcntl
import termios

import pty_harness
import pyte

BINARY = sys.argv[1] if len(sys.argv) > 1 else "./.build/debug/IdleProbe"
EXIT_ALT = b"\x1b[?1049l"
SCRATCH = tempfile.mkdtemp(prefix="tui-output-smoke-")
atexit.register(shutil.rmtree, SCRATCH, ignore_errors=True)

failures = []


def check(condition, label):
    print(("ok   " if condition else "FAIL ") + label, flush=True)
    if not condition:
        failures.append(label)


def launch(extra):
    environment = {
        key: value for key, value in os.environ.items()
        if not key.startswith("TUI_") and key not in ("TERM_PROGRAM", "TMUX")
    }
    environment.update({
        "TERM": "xterm-256color", "IDLE_PROBE_MODE": "output",
        "TUI_CONFIG_DIR": os.path.join(SCRATCH, "config"), "TMPDIR": SCRATCH,
    })
    environment.update(extra)
    pid, fd = pty.fork()
    if pid == 0:
        os.execve(BINARY, [BINARY], environment)
    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 80, 0, 0))
    return pid, fd


def run(extra, presses):
    """Launches, presses `p` `presses` times, waiting for each count, and
    quits: what was read before the quit, what after, the exit status and the
    app's process id."""
    pid, fd = launch(extra)
    seen = bytearray()
    pump = pty_harness.pump_into(fd, seen.extend)
    waited = pty_harness.wait_until(lambda: b"printed" in seen, pump)
    check(bool(waited), f"the first frame is drawn ({waited})")
    for press in range(1, presses + 1):
        # The frame writer redraws only the cells that changed, so a press
        # arrives as one more star after the count.
        before = len(seen)
        os.write(fd, b"p")
        waited = pty_harness.wait_until(lambda: b"*" in seen[before:], pump)
        check(bool(waited), f"press {press} is drawn ({waited})")
        # Lines on the two streams are kept in the order the drain reads the
        # pipes, which within one read of both is standard output's first
        # (the ordering race the capture leaves alone). A pause after each
        # press lets the drain read it before the next.
        pump(0.3)
    running = bytes(seen)
    os.write(fd, b"\x11")  # ⌃Q
    status = pty_harness.reap(pid, fd, pty_harness.BOUND, sink=seen.extend)
    pty_harness.wait_for_close(pump, bound=5)
    os.close(fd)
    if status is None:
        status = pty_harness.end(pid, None)
    return running, bytes(seen[len(running):]), status, pid


def sheet():
    """One press: standard error's write puts up the toast; F6 reaches its
    Show Log button and Return opens the Message Log sheet, whose rows name each
    line's stream; Return on Done closes it, and the quit still writes the
    lines out. Read off the screen (pyte): the frame writer skips the blank
    cells it need not write, so a phrase's spaces can arrive as cursor moves."""
    screen = pyte.Screen(80, 24)
    stream = pyte.ByteStream(screen)
    pid, fd = launch({})
    seen = bytearray()

    def sink(data):
        seen.extend(data)
        stream.feed(data)

    def shows(text):
        return any(text in row for row in screen.display)

    pump = pty_harness.pump_into(fd, sink)
    check(bool(pty_harness.wait_until(lambda: shows("printed"), pump)), "sheet: the first frame is drawn")
    os.write(fd, b"p")
    waited = pty_harness.wait_until(lambda: shows("Standard error output (1)"), pump)
    check(bool(waited), f"sheet: standard error's write puts up the toast ({waited})")
    os.write(fd, b"\x1b[17~")  # F6: to the toast's button
    pump(0.3)
    os.write(fd, b"\r")
    waited = pty_harness.wait_until(
        lambda: shows("─ Message Log ─") and shows("out from stdout 1") and shows("err from stderr 1"), pump)
    check(bool(waited), f"sheet: the toast's Show Log opens the Message Log sheet, each line marked ({waited})")
    os.write(fd, b"\r")  # Done, which has the focus
    waited = pty_harness.wait_until(lambda: not shows("─ Message Log ─"), pump)
    check(bool(waited), f"sheet: Done closes it ({waited})")
    running = len(seen)
    os.write(fd, b"\x11")  # ⌃Q
    status = pty_harness.reap(pid, fd, pty_harness.BOUND, sink=seen.extend)
    pty_harness.wait_for_close(pump, bound=5)
    os.close(fd)
    if status is None:
        status = pty_harness.end(pid, None)
    after = bytes(seen[running:])
    tail = after[after.rfind(EXIT_ALT) + len(EXIT_ALT):] if EXIT_ALT in after else b""
    check(b"from stdout 1\r\nfrom stderr 1\r\n" in tail, f"sheet: the quit still writes the lines out ({tail!r})")


def main():
    if not os.access(BINARY, os.X_OK):
        sys.exit(f"no IdleProbe at {BINARY}: swift build --product IdleProbe")

    running, after, status, pid = run({}, 3)
    check(b"from stdout" not in running and b"from stderr" not in running,
          "captured: nothing printed reaches the terminal while the app runs")
    check(status is not None and os.WIFEXITED(status) and os.WEXITSTATUS(status) == 0,
          f"captured: ⌃Q ends the app with status 0 ({status})")
    tail = after[after.rfind(EXIT_ALT) + len(EXIT_ALT):] if EXIT_ALT in after else b""
    expected = b"".join(
        f"from stdout {n}\r\nfrom stderr {n}\r\n".encode() for n in range(1, 4))
    check(expected in tail,
          f"captured: every line comes out after the alternate screen is left, in order ({tail!r})")
    # The spool is in the temporary folder: TMPDIR's on Linux, but on macOS
    # the user's own (`getconf DARWIN_USER_TEMP_DIR`), whatever TMPDIR says,
    # which is the one this script was given.
    spools = [name for folder in (SCRATCH, tempfile.gettempdir())
              for name in os.listdir(folder) if name.startswith(f"tui-output-{pid}-")]
    check(not spools, f"captured: the spool is deleted once replayed ({spools})")

    sheet()

    running, _, status, _ = run({"TUI_CAPTURE_OUTPUT": "0"}, 1)
    check(b"from stdout 1" in running and b"from stderr 1" in running,
          "TUI_CAPTURE_OUTPUT=0: the press's lines are written through the frame at once")

    if failures:
        print(f"{len(failures)} failed", flush=True)
        sys.exit(1)
    print("all ok", flush=True)


if __name__ == "__main__":
    main()
