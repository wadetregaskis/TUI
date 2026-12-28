#!/usr/bin/env python3
"""Job-control smoke probe: suspend / fg resume.

Drives a TUI app (default: the debug Example) in a PTY and verifies the
suspend round trip:

  0. Ctrl-Z (0x1A — raw mode turns ^Z off as a signal character, so it
     arrives as a KEY) is the
     app's undo by default (`UndoCommand.defaultShortcuts`), and with nothing
     to undo it does nothing: the process does not stop.
  1. SIGTSTP — what `kill -TSTP` sends (the suspend key, in an app that
     takes Ctrl-Z out of its undo keys, asks for the same suspend and stops
     the whole process group: job_control_smoke.py) —
     makes the app hand the terminal back FIRST (exit the alternate screen,
     show the cursor, mouse reporting off, focus and palette-change reporting
     off) and then genuinely stop (WUNTRACED).
  2. SIGCONT (what `fg` sends) resumes it: it re-enters the alternate screen,
     re-enables its modes, and repaints the UI.
  3. The app still quits cleanly afterwards.

Usage:  python3 Tools/Smoke/suspend_probe.py [path-to-binary]

Exits 0 on success; prints FAIL lines and exits 1 otherwise. Uses an isolated
TUI_CONFIG_DIR so the probe never touches real preferences.

Every positive check waits for its edge (pty_harness, rule 2), never a window
counted from the launch: this PTY answers none of the app's startup queries,
so the app waits each round of them out, and its first frame comes about two
seconds after the launch on an idle machine. The probe read for exactly two
seconds and called that "the UI never painted" (2026-11-29), while every later
check, which happened to read longer, passed.
"""

import atexit
import faulthandler
import fcntl
import os
import pty
import shutil
import signal
import struct
import sys
import tempfile
import termios

import pty_harness

COLS, ROWS = 90, 30
BINARY = sys.argv[1] if len(sys.argv) > 1 else "./.build/debug/Example"

# How long to wait, in seconds, for something that happens: the first frame, a
# stop, a repaint, an exit. Each wait returns the moment it happens, so a
# passing run is no slower; it is long because a stall of every process on the
# machine outlasts any short window (28 November 2026, as in quit_key_smoke.py
# and job_control_smoke.py). It was 600 s after that and 45 s from a53291e33,
# which a stall outlasts. The probe STOPS at the first wait that runs out,
# naming it, with the app killed (`hung`), since every later check waits on
# that one: a hang costs one wait (pty_harness.CASE_WAIT has the whole
# account). The one window in which something must NOT happen (Ctrl-Z does not
# stop the app) stays short, and is counted from the first frame.
EVENT_WAIT = pty_harness.CASE_WAIT
NO_STOP_WINDOW = 1.5

# Past the worst run: one wait that runs out, and everything before it passing.
faulthandler.dump_traceback_later(EVENT_WAIT + 300, exit=True)

ENTER_ALT = b"\x1b[?1049h"
EXIT_ALT = b"\x1b[?1049l"
SHOW_CURSOR = b"\x1b[?25h"
FOCUS_REPORTS_ON = b"\x1b[?1004h"
FOCUS_REPORTS_OFF = b"\x1b[?1004l"
# DEC mode 2031: the terminal reports its own palette changes (`CSI ?997;Ps n`).
# Turned on and off with focus reporting, and for the same reason — a mode set
# for this app must not be left set for whatever runs after it.
PALETTE_REPORTS_ON = b"\x1b[?2031h"
PALETTE_REPORTS_OFF = b"\x1b[?2031l"
# On every frame of the Example: its menu bar and header name it.
PAINTED = b"TUI"

failures: list[str] = []


def check(condition: bool, label: str) -> bool:
    """Prints and records the check; returns whether it held."""
    print(("ok   " if condition else "FAIL ") + label, flush=True)
    if not condition:
        failures.append(label)
    return condition


def hung(case: str, seconds: float) -> None:
    """Kills the app and ends the probe, failed, saying that `case` hung
    (pty_harness.stop_at_hang)."""
    pty_harness.end(pid, fd, sink=sink)
    pty_harness.stop_at_hang(case, seconds)


def finish() -> None:
    """Ends the app if it is still there (reading the PTY, then closing it),
    and exits with the verdict."""
    pty_harness.end(pid, fd, sink=sink)
    if failures:
        print(f"\n{len(failures)} failure(s)")
        sys.exit(1)
    print("\nall checks passed")
    sys.exit(0)


env = dict(os.environ)
env["TERM"] = "xterm-256color"
env["LANG"] = "en_US.UTF-8"
env["TUI_CONFIG_DIR"] = tempfile.mkdtemp(prefix="tui-suspend-probe-")
# Removed when the probe ends, however it ends; the forked child execs, or ends by os._exit if exec fails, so
# never runs it.
atexit.register(shutil.rmtree, env["TUI_CONFIG_DIR"], ignore_errors=True)

pid, fd = pty.fork()
if pid == 0:
    try:
        os.execve(BINARY, [BINARY], env)
    except Exception:
        pass
    os._exit(127)  # exec failed: end here, never in this script's code or its cleanup

fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", ROWS, COLS, 0, 0))

captured = b""


def sink(data: bytes) -> None:
    global captured
    captured += data


pump = pty_harness.pump_into(fd, sink)


def wait_for(marker: int, *needles: bytes) -> pty_harness.Waited:
    """Reads until every one of `needles` is in the output since `marker`."""
    return pty_harness.wait_until(lambda: all(needle in captured[marker:] for needle in needles), pump, EVENT_WAIT)


def drain() -> None:
    """Reads what a stopped (or ended) app left in the PTY: it writes nothing
    more, so this ends as soon as a read finds nothing waiting."""
    while True:
        data = pty_harness.read_some(fd, 0.2)
        if not data:
            return
        sink(data)


# 1. The app starts up onto the alternate screen.
waited = wait_for(0, ENTER_ALT, PAINTED, FOCUS_REPORTS_ON, PALETTE_REPORTS_ON)
check(ENTER_ALT in captured, "startup enters the alternate screen")
check(PAINTED in captured, f"the UI painted ({waited})")
check(FOCUS_REPORTS_ON in captured, "startup turns focus reporting on")
check(PALETTE_REPORTS_ON in captured, "startup turns palette-change reporting on")
if not waited:
    # Out of time, and so hung; or the app went, which the checks above have said.
    if waited.seconds >= EVENT_WAIT:
        hung("startup: the first frame", waited.seconds)
    finish()

# 2. Ctrl-Z is undo, with nothing to undo: no stop (and no exit) in a short
# window from the first frame, when the app's raw mode is surely on.
os.write(fd, b"\x1a")
status = pty_harness.reap(pid, fd, NO_STOP_WINDOW, options=os.WUNTRACED, sink=sink)
check(status is None, "Ctrl-Z, the app's undo by default, does not stop it")
if status is not None:
    if os.WIFSTOPPED(status):
        os.kill(pid, signal.SIGCONT)
    finish()

# 3. SIGTSTP: the app must restore the terminal, then stop.
marker = len(captured)
os.kill(pid, signal.SIGTSTP)
status = pty_harness.reap(pid, fd, EVENT_WAIT, options=os.WUNTRACED, sink=sink)
if not check(status is not None and os.WIFSTOPPED(status), "SIGTSTP genuinely stops the process (WUNTRACED)"):
    if status is None:
        hung("SIGTSTP stops the process", EVENT_WAIT)
    finish()
drain()
suspended_output = captured[marker:]
check(EXIT_ALT in suspended_output, "the alternate screen was exited BEFORE stopping")
check(SHOW_CURSOR in suspended_output, "the cursor was shown before stopping")
check(FOCUS_REPORTS_OFF in suspended_output, "focus reporting was turned off before stopping")
check(
    PALETTE_REPORTS_OFF in suspended_output,
    "palette-change reporting was turned off before stopping")

# 4. SIGCONT (fg): re-init + repaint.
marker = len(captured)
os.kill(pid, signal.SIGCONT)
waited = wait_for(marker, ENTER_ALT, PAINTED, FOCUS_REPORTS_ON, PALETTE_REPORTS_ON)
resumed_output = captured[marker:]
check(ENTER_ALT in resumed_output, "resume re-enters the alternate screen")
check(PAINTED in resumed_output, f"resume repaints the UI ({waited})")
check(FOCUS_REPORTS_ON in resumed_output, "resume turns focus reporting back on")
check(PALETTE_REPORTS_ON in resumed_output, "resume turns palette-change reporting back on")
if not waited:
    # Out of time, and so hung; or the app went, which the checks above have said.
    if waited.seconds >= EVENT_WAIT:
        hung("resume: the repaint", waited.seconds)
    finish()

# 5. Still alive and quits cleanly.
marker = len(captured)
os.write(fd, b"\x11")  # ⌃Q
status = pty_harness.reap(pid, fd, EVENT_WAIT, sink=sink)
if status is None:
    check(False, "the app quits cleanly after the round trip")
    hung("the app quits after the round trip", EVENT_WAIT)
check(os.WIFEXITED(status) and os.WEXITSTATUS(status) == 0, "the app quits cleanly after the round trip")
drain()
final_output = captured[marker:]
check(EXIT_ALT in final_output, "quitting leaves the alternate screen")
check(FOCUS_REPORTS_OFF in final_output, "quitting turns focus reporting off")
check(PALETTE_REPORTS_OFF in final_output, "quitting turns palette-change reporting off")

finish()
