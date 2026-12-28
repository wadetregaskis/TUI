#!/usr/bin/env python3
"""The suspend key, ⌃⌥Z, where the app is not a job-control shell's own job, in a real PTY.

Runs `IdleProbe` (its `text` mode) and checks the two places a stop of the app's
process alone stranded the terminal (H-59, APPRUN-2), and a stop of the app's
process after `bg`:

  1. Under a wrapper that waits for the app without seeing stops, as `sh -c`,
     `make run` and `git` running `$EDITOR` do, itself a job of a job-control
     shell (`bash -i`): the key stops the whole foreground process group, as
     the terminal's ⌃Z would, so the shell sees its job stop and prints its
     prompt; `fg` continues the job, and the app takes the terminal back and
     draws again. Stopping the app alone left the shell waiting on the wrapper,
     with no prompt, until a second ⌃Z.
  2. The app as the terminal's session leader, as `xterm -e app` or
     `ssh -t host app` start it: its process group is orphaned, nothing could
     continue it, and the kernel discards the key's stop there. The app takes
     the terminal back at once and runs on. A stop by `SIGSTOP`, which that
     rule does not cover, stopped it for good.
  3. The app as a job-control shell's own job, suspended by the key and sent on
     by `bg`: it may not touch the terminal, so it stops again, and `fg` brings
     it back. A `kill -STOP` and `fg` after that, in the same run, brings it
     back too. An app that took that later `SIGCONT` for the first `fg`'s would
     run on with what the shell printed on its screen, in the shell's terminal
     modes: it once noted that the next one was its own, which held only where
     the source watching for it was armed in time.

Each run ends with ⌃Q, which quits with status 0.

Usage:  python3 Tools/Smoke/job_control_smoke.py [path-to-IdleProbe]
Exits 0 when every case holds. Uses an isolated TUI_CONFIG_DIR, and no core
files (RLIMIT_CORE 0 in the child).
"""

import atexit
import faulthandler
import fcntl
import os
import re
import resource
import select
import shutil
import signal
import struct
import subprocess
import sys
import tempfile
import termios
import time

import pty_harness

BINARY = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else "./.build/debug/IdleProbe")

ENTER_ALT = b"\x1b[?1049h"
EXIT_ALT = b"\x1b[?1049l"
SUSPEND_KEY = b"\x1b\x1a"  # ⌃⌥Z: ⌃Z is the app's undo
PROMPT = b"OUTER-PROMPT$ "

STRIPPED = (
    "TERM_PROGRAM", "TERM_PROGRAM_VERSION", "LC_TERMINAL", "LC_TERMINAL_VERSION",
    "TMUX", "TMUX_PANE", "TUI_TERM_PROGRAM",
)

failures = []

SCRATCH = tempfile.mkdtemp(prefix="tui-job-control-smoke-")
atexit.register(shutil.rmtree, SCRATCH, ignore_errors=True)

# How long to wait, in seconds, for something that happens: a prompt, a frame,
# the terminal handed back or taken back, an exit. Each wait returns the moment
# it happens, so a passing run is no slower. It is long because a stall of every
# process on the machine outlasts any short window (28 November 2026, as in
# quit_key_smoke.py and no_terminal_smoke.py); it was 600 s after that, which a
# real hang cost once for every wait it reached, and 45 s from a53291e33, which
# a stall outlasts. At 120 s the smoke STOPS at the first wait that runs out,
# naming it, with the app killed: every later check waits on that one, and the
# next case would wait as long on an app that hangs for the same reason
# (pty_harness.CASE_WAIT has the whole account). The only window in which
# something must NOT happen ("and is not stopped") stays short.
EVENT_WAIT = pty_harness.CASE_WAIT

# Past the worst run: one wait that runs out, and everything before it passing.
faulthandler.dump_traceback_later(EVENT_WAIT + 300, exit=True)


def check(condition, label):
    """Prints and records the check; returns whether it held, so that a case
    can end at a failed wait."""
    print(("ok   " if condition else "FAIL ") + label, flush=True)
    if not condition:
        failures.append(label)
    return condition


def stopped(pid):
    """Whether `pid` is stopped (`T`): from /proc on Linux, from `ps` elsewhere."""
    if os.path.isdir("/proc/self"):
        try:
            with open("/proc/%d/stat" % pid) as handle:
                return handle.read().rsplit(")", 1)[1].split()[0] == "T"
        except (OSError, IndexError):
            return False
    result = subprocess.run(["ps", "-o", "stat=", "-p", str(pid)], capture_output=True, text=True, timeout=10)
    return result.stdout.strip().startswith("T")


class Session:
    """A PTY whose session leader is `argv`, the terminal's own command."""

    def __init__(self, argv, extra_env, rows=24, columns=80):
        self.master, slave = os.openpty()
        fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", rows, columns, 0, 0))
        self.rows = rows
        self.out = b""
        self.pending = b""
        env = {k: v for k, v in os.environ.items() if k not in STRIPPED}
        env.update({
            "TERM": "xterm-256color",
            "LANG": "en_US.UTF-8",
            "TUI_CONFIG_DIR": tempfile.mkdtemp(dir=SCRATCH),
            "IDLE_PROBE_MODE": "text",
        })
        env.update(extra_env)
        self.pid = os.fork()
        if self.pid == 0:
            try:
                os.close(self.master)
                os.setsid()
                fcntl.ioctl(slave, termios.TIOCSCTTY, 0)
                resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
                for fd in (0, 1, 2):
                    os.dup2(slave, fd)
                if slave > 2:
                    os.close(slave)
                os.execve(argv[0], argv, env)
            except Exception:
                pass
            os._exit(127)
        os.close(slave)
        self.status = None

    def pump(self, seconds):
        until = time.time() + seconds
        while time.time() < until:
            readable, _, _ = select.select([self.master], [], [], 0.05)
            if not readable:
                continue
            try:
                data = os.read(self.master, 65536)
            except OSError:
                return
            if not data:
                return
            self.out += data
            self.pending += data
            self.answer()

    def answer(self):
        """A terminal's answers to the app's startup exchange."""
        while True:
            match = re.search(rb"\x1b\[[?>=<]?[0-9;]*[$ ]?[a-zA-Z@]", self.pending)
            if not match:
                return
            sequence = match.group(0)
            self.pending = self.pending[match.end():]
            if sequence == b"\x1b[6n":
                os.write(self.master, b"\x1b[%d;80R" % self.rows)
            elif sequence == b"\x1b[5n":
                os.write(self.master, b"\x1b[0n")
            elif sequence == b"\x1b[c":
                os.write(self.master, b"\x1b[?62;22c")

    def wait_for(self, needle, seconds, since=0):
        deadline = time.time() + seconds
        while time.time() < deadline:
            if needle in self.out[since:]:
                return True
            self.pump(0.05)
        return needle in self.out[since:]

    def expect(self, needle, label, since=0):
        """Checks that `needle` comes, after `since`, within EVENT_WAIT. If it
        does not, the smoke ends here, saying that `label` hung
        (pty_harness.stop_at_hang); the case's `finally` kills the session."""
        if not check(self.wait_for(needle, EVENT_WAIT, since), label):
            pty_harness.stop_at_hang(label, EVENT_WAIT)

    def running(self):
        done, status = os.waitpid(self.pid, os.WNOHANG)
        if done == self.pid:
            self.status = status
            return False
        return True

    def close(self):
        """Kills whatever is left in the session, the stopped included. Where
        there is no `pkill` (a container without procps), killing the leader
        leaves a stopped job's group orphaned, which the kernel sends SIGHUP
        and SIGCONT."""
        try:
            subprocess.run(["pkill", "-KILL", "-s", str(self.pid)], capture_output=True, timeout=10)
        except (OSError, subprocess.TimeoutExpired):
            pass
        # Close the master BEFORE blocking in waitpid: a full PTY can hold an
        # exiting child even after SIGKILL (pty_harness rule 1).
        try:
            os.close(self.master)
        except OSError:
            pass
        if self.status is None:
            try:
                os.kill(self.pid, signal.SIGKILL)
                os.waitpid(self.pid, 0)
            except OSError:
                pass


def under_a_wrapper():
    print("── 1. under a wrapper, itself a job-control shell's job ──", flush=True)
    bash = shutil.which("bash")
    if bash is None:
        check(False, "bash is installed, to be the job-control shell")
        return
    shell = Session([bash, "--norc", "--noprofile", "-i"],
                    {"PS1": PROMPT.decode(), "HISTFILE": "/dev/null"})
    try:
        shell.expect(PROMPT, "the shell prints its prompt")
        mark = len(shell.out)
        os.write(shell.master, b"sh -c '%s; true'\r" % BINARY.encode())
        shell.expect(b"idle probe", "the app draws its first frame", mark)
        shell.pump(0.5)

        mark = len(shell.out)
        os.write(shell.master, SUSPEND_KEY)
        shell.expect(EXIT_ALT, "the key hands the terminal back", mark)
        handed = shell.out.find(EXIT_ALT, mark)
        shell.expect(PROMPT, "the shell sees its job stop and prints its prompt, after the one key", handed)

        mark = len(shell.out)
        os.write(shell.master, b"fg\r")
        shell.expect(ENTER_ALT, "fg: the app takes the terminal back", mark)
        back = shell.out.find(ENTER_ALT, mark)
        shell.expect(b"idle probe", "and draws again", back)
        shell.pump(0.5)

        mark = len(shell.out)
        os.write(shell.master, b"\x11")
        shell.expect(PROMPT, "⌃Q quits, the wrapper ends, and the shell prompts again", mark)
        os.write(shell.master, b"exit\r")
        deadline = time.time() + 5.0
        while time.time() < deadline and shell.running():
            shell.pump(0.05)
    finally:
        shell.close()


def as_session_leader():
    print("── 2. the app as the terminal's session leader ──", flush=True)
    app = Session([BINARY], {})
    try:
        app.expect(b"idle probe", "the app draws its first frame")
        app.pump(0.5)
        mark = len(app.out)
        os.write(app.master, SUSPEND_KEY)
        app.expect(EXIT_ALT, "the key hands the terminal back", mark)
        handed = app.out.find(EXIT_ALT, mark)
        app.expect(ENTER_ALT, "nothing could continue a stop: the app takes the terminal back at once", handed)
        app.pump(0.5)
        check(not stopped(app.pid), "and is not stopped")
        os.write(app.master, b"\x11")
        deadline = time.time() + EVENT_WAIT
        while time.time() < deadline and app.running():
            app.pump(0.05)
        if app.status is None:
            check(False, "⌃Q quits with status 0")
            pty_harness.stop_at_hang("⌃Q quits with status 0", EVENT_WAIT)
        check(os.WIFEXITED(app.status) and os.WEXITSTATUS(app.status) == 0, "⌃Q quits with status 0")
    finally:
        app.close()


def after_the_background():
    print("── 3. sent on by bg, brought back, then stopped by SIGSTOP ──", flush=True)
    bash = shutil.which("bash")
    if bash is None:
        check(False, "bash is installed, to be the job-control shell")
        return
    shell = Session([bash, "--norc", "--noprofile", "-i"],
                    {"PS1": PROMPT.decode(), "HISTFILE": "/dev/null"})
    pid_file = os.path.join(SCRATCH, "job")

    def brought_back():
        mark = len(shell.out)
        os.write(shell.master, b"fg\r")
        shell.expect(ENTER_ALT, "fg: the app takes the terminal back", mark)
        back = shell.out.find(ENTER_ALT, mark)
        shell.expect(b"idle probe", "and draws again", back)
        shell.pump(0.5)

    try:
        shell.expect(PROMPT, "the shell prints its prompt")
        mark = len(shell.out)
        os.write(shell.master, BINARY.encode() + b"\r")
        shell.expect(b"idle probe", "the app draws its first frame", mark)
        shell.pump(0.5)

        mark = len(shell.out)
        os.write(shell.master, SUSPEND_KEY)
        shell.expect(EXIT_ALT, "the key hands the terminal back", mark)
        handed = shell.out.find(EXIT_ALT, mark)
        shell.expect(PROMPT, "the shell sees its job stop", handed)
        # The shell's one job: the only process signalled below.
        mark = len(shell.out)
        os.write(shell.master, b"jobs -p > '%s'\r" % pid_file.encode())
        shell.expect(PROMPT, "the shell names its job", mark)
        with open(pid_file) as handle:
            job = int(handle.read())

        # Stopped before and after, so the shell is asked: it says a job
        # stopped anew before a prompt.
        mark = len(shell.out)
        os.write(shell.master, b"bg\r")
        deadline = time.time() + EVENT_WAIT
        while time.time() < deadline and b"Stopped" not in shell.out[mark:]:
            shell.pump(0.2)
            os.write(shell.master, b"\r")
        if not check(b"Stopped" in shell.out[mark:], "bg: the app stops again rather than draw over the shell"):
            pty_harness.stop_at_hang("bg: the app stops again rather than draw over the shell", EVENT_WAIT)
        shell.pump(0.5)
        if not check(ENTER_ALT not in shell.out[mark:], "and has written nothing to the terminal"):
            return
        brought_back()

        mark = len(shell.out)
        os.kill(job, signal.SIGSTOP)
        shell.expect(PROMPT, "kill -STOP: the shell sees its job stop", mark)
        brought_back()

        mark = len(shell.out)
        os.write(shell.master, b"\x11")
        shell.expect(PROMPT, "⌃Q quits, and the shell prompts again", mark)
        os.write(shell.master, b"exit\r")
        deadline = time.time() + 5.0
        while time.time() < deadline and shell.running():
            shell.pump(0.05)
    finally:
        shell.close()


def main():
    if not os.path.exists(BINARY):
        print("no binary at %s" % BINARY)
        sys.exit(2)
    under_a_wrapper()
    as_session_leader()
    after_the_background()
    if failures:
        print("\n%d check(s) failed" % len(failures))
        sys.exit(1)
    print("\nall checks passed")


if __name__ == "__main__":
    main()
