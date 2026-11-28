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
"""

import atexit
import fcntl
import os
import pty
import select
import shutil
import signal
import struct
import sys
import tempfile
import termios
import time

COLS, ROWS = 90, 30
BINARY = sys.argv[1] if len(sys.argv) > 1 else "./.build/debug/Example"

ENTER_ALT = "\x1b[?1049h"
EXIT_ALT = "\x1b[?1049l"
SHOW_CURSOR = "\x1b[?25h"
FOCUS_REPORTS_ON = "\x1b[?1004h"
FOCUS_REPORTS_OFF = "\x1b[?1004l"
# DEC mode 2031: the terminal reports its own palette changes (`CSI ?997;Ps n`).
# Turned on and off with focus reporting, and for the same reason — a mode set
# for this app must not be left set for whatever runs after it.
PALETTE_REPORTS_ON = "\x1b[?2031h"
PALETTE_REPORTS_OFF = "\x1b[?2031l"

failures: list[str] = []


def check(condition: bool, label: str) -> None:
    print(("ok   " if condition else "FAIL ") + label)
    if not condition:
        failures.append(label)


env = dict(os.environ)
env["TERM"] = "xterm-256color"
env["LANG"] = "en_US.UTF-8"
env["TUI_CONFIG_DIR"] = tempfile.mkdtemp(prefix="tuikit-suspend-probe-")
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

captured = ""


def pump(seconds: float) -> None:
    global captured
    end = time.time() + seconds
    while time.time() < end:
        ready, _, _ = select.select([fd], [], [], 0.05)
        if ready:
            try:
                data = os.read(fd, 65536)
            except OSError:
                return
            if not data:
                return
            captured += data.decode("utf-8", "replace")


# 1. The app starts up onto the alternate screen.
pump(2.0)
check(ENTER_ALT in captured, "startup enters the alternate screen")
check("TUI" in captured, "the UI painted")
check(FOCUS_REPORTS_ON in captured, "startup turns focus reporting on")
check(PALETTE_REPORTS_ON in captured, "startup turns palette-change reporting on")

def wait_for_stop(seconds: float) -> bool:
    deadline = time.time() + seconds
    while time.time() < deadline:
        pump(0.1)
        done, status = os.waitpid(pid, os.WNOHANG | os.WUNTRACED)
        if done == pid and os.WIFSTOPPED(status):
            return True
    return False


# 2. Ctrl-Z is undo, with nothing to undo: no stop.
os.write(fd, b"\x1a")
check(not wait_for_stop(1.5), "Ctrl-Z, the app's undo by default, does not stop it")

# 3. SIGTSTP: the app must restore the terminal, then stop.
marker = len(captured)
os.kill(pid, signal.SIGTSTP)
check(wait_for_stop(5.0), "SIGTSTP genuinely stops the process (WUNTRACED)")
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
pump(2.0)
resumed_output = captured[marker:]
check(ENTER_ALT in resumed_output, "resume re-enters the alternate screen")
check("TUI" in resumed_output, "resume repaints the UI")
check(FOCUS_REPORTS_ON in resumed_output, "resume turns focus reporting back on")
check(PALETTE_REPORTS_ON in resumed_output, "resume turns palette-change reporting back on")

# 5. Still alive and quits cleanly.
os.write(fd, b"\x11")  # ⌃Q
deadline = time.time() + 5.0
exited = False
while time.time() < deadline:
    pump(0.1)
    done, status = os.waitpid(pid, os.WNOHANG)
    if done == pid and os.WIFEXITED(status):
        exited = True
        break
check(exited, "the app quits cleanly after the round trip")
final_output = captured[len(captured) - 4096 :]
check(EXIT_ALT in final_output, "quitting leaves the alternate screen")
check(FOCUS_REPORTS_OFF in final_output, "quitting turns focus reporting off")
check(PALETTE_REPORTS_OFF in final_output, "quitting turns palette-change reporting off")

try:
    os.close(fd)
except OSError:
    pass

if failures:
    print(f"\n{len(failures)} failure(s)")
    sys.exit(1)
print("\nall checks passed")
