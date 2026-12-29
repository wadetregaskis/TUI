#!/usr/bin/env python3
"""Does the app turn the kitty keyboard protocol on where — and ONLY where —
the terminal speaks it, and turn it off again on every way out?

The protocol's "report all keys as escape codes" enhancement makes EVERY key
an escape code, Return and the letters included, so a shell left with the
flags pushed cannot even be typed `reset` at. The pop therefore has to happen
on every exit the process survives (a quit, a suspend) and on the deaths it
does not (a trap, an abort), and the push has to come back on resume.

Runs the real binary under a PTY that plays a terminal: it answers DSR, DA1,
the colour fence and, when the case says the terminal speaks the protocol,
`CSI ? u` with the flags it holds, tracking `CSI > flags u` and `CSI < u` on a
stack as the specification says. Cases:

  1. A terminal that speaks it: the flags are pushed, a key sent as a `CSI u`
     report works (⌃Q quits), and the flags are popped before the alternate
     screen is left.
  2. A terminal that does not: nothing is pushed or popped, and the one
     question rode on the colour exchange rather than costing a round trip.
  3. Ctrl-Z, sent as its report, is the app's undo (the default), and with
     nothing to undo does nothing; SIGTSTP, which suspends as an unbound
     Ctrl-Z does: popped before the stop, pushed again on SIGCONT; the app
     still quits.
  4. SIGABRT after the push: the flags are popped on the way down, and the
     shell's line discipline (echo, canonical input) is put back.
  5. SIGUSR1, which ends the process by default and nothing in TUI handles,
     and SIGHUP and SIGTERM, which the run loop turns into an orderly
     shutdown: each pops the flags and puts the line discipline back. A
     terminal that does not speak the protocol gets its line discipline back
     from SIGHUP too.
  6. The terminal's window closed, and the shell passing on a SIGHUP of its
     own: the app still ends in order.

Usage:  python3 Tools/Smoke/keyboard_protocol_smoke.py [path-to-binary]
Exits 0 when every case holds. Uses an isolated TUI_CONFIG_DIR.
"""

import atexit
import os
import pty
import re
import shutil
import signal
import sys
import tempfile
import termios
import time

import pty_harness

BINARY = sys.argv[1] if len(sys.argv) > 1 else "./.build/debug/Example"

QUERY = b"\x1b[?u"
POP = b"\x1b[<u"
EXIT_ALT = b"\x1b[?1049l"
ENTER_ALT = b"\x1b[?1049h"
GLYPH = "\U0001F5A5".encode()   # 🖥, the Example header's emoji: frame one is up

STRIPPED = (
    "TERM_PROGRAM", "TERM_PROGRAM_VERSION", "LC_TERMINAL", "LC_TERMINAL_VERSION",
    "TMUX", "TMUX_PANE", "TUI_TERM_PROGRAM",
)

failures = []

# Every child's config directory, under one of this run's own that atexit
# removes: it runs on the SystemExit at the end, and on an exception, too. The
# forked child never runs it: it execs, or ends by os._exit if exec fails.
SCRATCH = tempfile.mkdtemp(prefix="tui-kkp-smoke-")
atexit.register(shutil.rmtree, SCRATCH, ignore_errors=True)


def check(condition, label):
    print(("ok   " if condition else "FAIL ") + label)
    if not condition:
        failures.append(label)


class FakeTerminal:
    """The child under a PTY, and a terminal's answers to what it asks."""

    def __init__(self, speaks_protocol, env=None):
        self.speaks = speaks_protocol
        self.stack = []
        self.out = b""
        self.pending = b""
        config = tempfile.mkdtemp(dir=SCRATCH)
        self.pid, self.fd = pty.fork()
        if self.pid == 0:
            try:
                for sig in (signal.SIGHUP, signal.SIGTERM, signal.SIGUSR1, signal.SIGUSR2, signal.SIGINT):
                    signal.signal(sig, signal.SIG_DFL)
                for key in STRIPPED:
                    os.environ.pop(key, None)
                os.environ["TERM"] = "xterm-256color"
                os.environ["LANG"] = "en_US.UTF-8"
                os.environ["TUI_CONFIG_DIR"] = config
                os.environ.update(env or {})
                os.execv(BINARY, [BINARY])
            except Exception:
                pass
            os._exit(127)  # exec failed: end here, never in this script's code or its cleanup

    def pump(self, seconds):
        """Reads and answers for `seconds`; False once the PTY is closed."""
        until = time.time() + seconds
        while time.time() < until:
            data = pty_harness.read_some(self.fd, min(0.05, max(0.0, until - time.time())))
            if data is None:
                return False
            self.out += data
            self.pending += data
            self.answer()
        return True

    # Edges, not windows (see pty_harness): each waits for what the app does,
    # for at most pty_harness.BOUND, and a check that fails says how long.
    def up(self):
        """Until frame one is drawn: the app has negotiated, and reads keys."""
        return pty_harness.wait_until(lambda: GLYPH in self.out, self.pump)

    def until(self, condition):
        return pty_harness.wait_until(condition, self.pump)

    def closed(self):
        """Until the app has closed the PTY, the last thing an exit does."""
        return pty_harness.wait_for_close(self.pump)

    def answer(self):
        while True:
            match = re.search(rb"\x1b\[[?>=<]?[0-9;]*[$ ]?[a-zA-Z@]", self.pending)
            if not match:
                return
            sequence = match.group(0)
            self.pending = self.pending[match.end():]
            if sequence == b"\x1b[6n":
                os.write(self.fd, b"\x1b[24;80R")
            elif sequence == b"\x1b[5n":
                os.write(self.fd, b"\x1b[0n")
            elif sequence == b"\x1b[c":
                os.write(self.fd, b"\x1b[?62;22c")
            elif self.speaks and sequence == QUERY:
                os.write(self.fd, b"\x1b[?%du" % (self.stack[-1] if self.stack else 0))
            elif self.speaks and re.fullmatch(rb"\x1b\[>[0-9]+u", sequence):
                self.stack.append(int(sequence[3:-1]))
            elif self.speaks and sequence == POP and self.stack:
                self.stack.pop()

    def send(self, data):
        os.write(self.fd, data)

    def finish(self):
        pty_harness.end(self.pid, self.fd)


def quit_report():
    """⌃Q, the quit key, as the protocol reports it."""
    return b"\x1b[113;5u"


def line_discipline_restored(term):
    """Whether the PTY is back in the cooked mode a shell reads lines in:
    echo and canonical input on, which raw mode turns off."""
    try:
        attrs = termios.tcgetattr(term.fd)
    except termios.error:
        return False
    return bool(attrs[3] & termios.ECHO) and bool(attrs[3] & termios.ICANON)


def line_discipline_state(term):
    """The local modes raw mode turns off, which are on, and whether the app
    is still alive: what a failed check of the line discipline prints."""
    try:
        lflag = termios.tcgetattr(term.fd)[3]
        modes = " ".join(
            name + ("+" if lflag & getattr(termios, name) else "-")
            for name in ("ECHO", "ICANON", "ISIG", "IEXTEN"))
    except termios.error as error:
        modes = f"tcgetattr failed: {error}"
    try:
        done, status = os.waitpid(term.pid, os.WNOHANG)
        alive = "still running" if done == 0 else f"ended, wait status {status:#x}"
    except ChildProcessError:
        alive = "reaped already"
    return f"local modes: {modes}; the app: {alive}"


# 1. A terminal that speaks it.
term = FakeTerminal(speaks_protocol=True)
waited = term.up()
check(waited, f"speaks it: frame one drawn ({waited})")
check(b"\x1b[>31u" in term.out, "speaks it: all five enhancements pushed")
check(term.stack == [31], "speaks it: one entry on the stack while running")
term.send(quit_report())
waited = term.closed()
check(waited, f"speaks it: ⌃Q, sent as a key report, ends the app ({waited})")
tail = term.out[term.out.rfind(b"\x1b[>31u"):]
check(POP in tail, "speaks it: ⌃Q, sent as a key report, quits and the flags are popped")
check(POP in tail and EXIT_ALT in tail and tail.index(POP) < tail.index(EXIT_ALT),
      "speaks it: popped before the alternate screen is left")
check(term.stack == [], "speaks it: the stack is back as the shell had it")
term.finish()

# 2. A terminal that does not.
term = FakeTerminal(speaks_protocol=False)
waited = term.up()
check(waited, f"legacy: frame one drawn ({waited})")
check(term.out.count(QUERY) == 1, "legacy: asked once")
check(QUERY + b"\x1b]10;?" in term.out and QUERY + b"\x1b[c" not in term.out,
      "legacy: asked on the colour exchange, with no round trip of its own")
check(re.search(rb"\x1b\[>[0-9]+u", term.out) is None, "legacy: nothing pushed")
term.send(b"\x11")  # ⌃Q
waited = term.closed()
check(waited, f"legacy: ⌃Q ends the app ({waited})")
check(POP not in term.out, "legacy: nothing popped")
term.finish()

# 2b. A terminal that speaks it, with the user's opt-out set.
os.environ["TUI_KEYBOARD_PROTOCOL"] = "0"
term = FakeTerminal(speaks_protocol=True)
del os.environ["TUI_KEYBOARD_PROTOCOL"]
waited = term.up()
check(waited, f"opted out: frame one drawn ({waited})")
check(QUERY not in term.out, "opted out: not even asked")
term.send(b"\x11")  # ⌃Q
term.closed()
term.finish()

# 3. Suspend and resume. Ctrl-Z is the app's undo by default, so with
# nothing to undo its report does nothing; the suspend comes from SIGTSTP,
# which suspends by the same path as an unbound Ctrl-Z.
term = FakeTerminal(speaks_protocol=True)
waited = term.up()
check(waited, f"suspend: frame one drawn ({waited})")
term.send(b"\x1b[122;5u")  # Ctrl-Z, as its report


def wait_for_stop(term, seconds):
    deadline = time.time() + seconds
    while time.time() < deadline:
        term.pump(0.1)
        done, status = os.waitpid(term.pid, os.WNOHANG | os.WUNTRACED)
        if done == term.pid and os.WIFSTOPPED(status):
            return True
    return False


check(not wait_for_stop(term, 1.5) and term.stack == [31], "Ctrl-Z, sent as a key report, is undo: no stop")
mark = len(term.out)
os.kill(term.pid, signal.SIGTSTP)
check(wait_for_stop(term, pty_harness.BOUND), "suspend: SIGTSTP stops the process")
check(POP in term.out[mark:] and term.stack == [], "suspend: popped before the stop")
mark = len(term.out)
os.kill(term.pid, signal.SIGCONT)
term.until(lambda: b"\x1b[>31u" in term.out[mark:] and GLYPH in term.out[mark:])
check(b"\x1b[>31u" in term.out[mark:] and term.stack == [31], "resume: pushed again")
term.send(quit_report())
waited = term.closed()
check(waited and term.stack == [], f"resume: still quits, popping on the way ({waited})")
term.finish()

# 4. A crash. The Swift runtime's backtracer, which runs after TUI's
# handler, would otherwise go interactive on a terminal — setting raw mode
# itself and waiting half a minute for a key — and the check is of TUI.
term = FakeTerminal(speaks_protocol=True, env={"SWIFT_BACKTRACE": "interactive=no"})
waited = term.up()
check(waited, f"abort: frame one drawn ({waited})")
mark = len(term.out)
os.kill(term.pid, signal.SIGABRT)
# Not the PTY's close: the runtime's backtracer, which runs after TUI's handler,
# keeps the terminal open for as long as it takes (past a minute, measured), so the
# edge is the handler's own work, the pop and the termios back.
waited = term.until(lambda: POP in term.out[mark:] and line_discipline_restored(term))
check(POP in term.out[mark:] and term.stack == [], "abort: popped on the way down")
check(line_discipline_restored(term), f"abort: the shell's line discipline is back ({waited})")
if not line_discipline_restored(term):
    # What was left, so a failure says why (CI run 118 left only the verdict).
    print("     " + line_discipline_state(term))
term.finish()

# 5. The terminations: one nothing in TUI handles, and the orderly ones.
for sig in (signal.SIGHUP, signal.SIGUSR1, signal.SIGTERM):
    name = signal.Signals(sig).name
    term = FakeTerminal(speaks_protocol=True)
    waited = term.up()
    check(waited, f"{name}: frame one drawn ({waited})")
    mark = len(term.out)
    os.kill(term.pid, sig)
    term.closed()
    check(POP in term.out[mark:] and term.stack == [], name + ": popped on the way down")
    check(line_discipline_restored(term), name + ": the shell's line discipline is back")
    status = pty_harness.end(term.pid, term.fd, grace=pty_harness.BOUND)
    ended = os.WIFSIGNALED(status) and os.WTERMSIG(status) == sig if sig == signal.SIGUSR1 else status == 0
    check(ended, f"{name}: {'killed by it' if sig == signal.SIGUSR1 else 'an orderly exit'} (wait status {status:#x})")

# 6. The terminal closing: its window shut, which hangs the app up, and the
# shell passing the hang-up on as well.
for passed_on in (False, True):
    name = "window closed" + (", SIGHUP twice" if passed_on else "")
    term = FakeTerminal(speaks_protocol=True)
    waited = term.up()
    check(waited, f"{name}: frame one drawn ({waited})")
    os.close(term.fd)
    if passed_on:
        os.kill(term.pid, signal.SIGHUP)
    status = pty_harness.end(term.pid, None, grace=pty_harness.BOUND)
    check(status == 0, f"{name}: an orderly exit (wait status {status:#x})")

term = FakeTerminal(speaks_protocol=False)
waited = term.up()
check(waited, f"legacy, SIGHUP: frame one drawn ({waited})")
os.kill(term.pid, signal.SIGHUP)
term.closed()
check(line_discipline_restored(term), "legacy, SIGHUP: the shell's line discipline is back")
term.finish()

sys.exit(1 if failures else 0)
