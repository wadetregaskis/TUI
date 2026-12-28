"""Waiting on an app under a PTY, and ending it, for the smokes beside this file.

Two rules, both learned from `colour_query_smoke.py` (2026-11-28), where each
was a failure that passed on a rerun:

1. **Read the PTY while waiting for the app to end.** An app goes on drawing
   until it exits (its focus breathes), and the last close of its terminal
   waits for the output it left there to be read. Waited on without a read, a
   full PTY holds it in its exit, even after a `SIGKILL`, for as long as the
   wait lasts: a killed Example sat in state `E` for four minutes while the
   smoke sat in `waitpid`. So `reap` reads while it polls, and `end` closes the
   master, which hangs the PTY up and frees such an exit, before it ever
   blocks in `waitpid`.
2. **Wait on edges, not windows.** A fixed window counted from the launch (read
   for three seconds, then judge) was spent, on a loaded machine, before the
   app had written a byte. Wait for the thing the app does, with a bound far
   past any healthy run (`BOUND`, or `CASE_WAIT` in a smoke that stops at its
   first hang), and say what was seen when it runs out:
   `wait_until`. A window is still right for a NEGATIVE (that nothing more
   happens), counted from the edge rather than from the launch.

Standard library and POSIX only (`select` on a descriptor), as every PTY smoke
here is: they run on the Linux and macOS lanes, never on Windows.
"""
import os
import select
import signal
import subprocess
import time

# How long an edge may take before it is called missed, in seconds, in the
# smokes that go on to their next check after a miss (every one that does not
# use `CASE_WAIT` below). A healthy edge comes in well under a second, and the
# wait returns the moment it does, so the number costs a passing run nothing. It
# was 60 s until a53291e33 halved it: a smoke whose app really hangs pays this
# once for every edge it then waits on, and those waits added up. 30 s is still
# shorter than a stall of the whole machine can be (see `CASE_WAIT`), so a smoke
# that runs into one fails here: raise this only together with `stop_at_hang`
# in the smoke that uses it, which is what makes a long wait affordable.
BOUND = 30.0

# How long a smoke that stops at its first hang (`stop_at_hang`) waits for one
# thing its app is to do, in seconds: an exit, a frame, a prompt, a stop. The
# wait returns the moment the thing happens, so a passing run is no slower.
#
# Why so long: on 28 November 2026 every process on the machine stalled while
# a 2.3 GB toolchain package was unpacked, and every case of
# `no_terminal_smoke.py` read "got None, after 9.0 s" for an app that exits in
# 0.0 s alone; `quit_key_smoke.py` failed every timed check of a case the same
# way. A short wait calls such a stall a failure of the change under test.
#
# Why no longer: the waits were then made 600 s, and an app that really hung
# cost one such wait for every case, or every check, that came after: runs sat
# for half an hour and more. a53291e33 cut them to 45 s, which a stall outlasts.
# 120 s with a stop at the first hang is the owner's choice (2026-12-27): a
# real hang costs one wait, not one a case, and says which case it was.
CASE_WAIT = 120.0


class Hung(SystemExit):
    """What `stop_at_hang` raises: a `SystemExit` with status 1, so `finally`
    blocks and `atexit` still run and nothing above it need catch it."""

    def __init__(self, case, seconds):
        super().__init__(1)
        self.case = case
        self.seconds = seconds


def stop_at_hang(case, seconds, say=print):
    """Ends the smoke, failed, at a case whose app did not do what was waited
    for in `seconds` and had to be killed, naming the case. Call it once the
    app is killed, or where a `finally` kills it.

    The cases after it are not run: each would wait as long on an app that
    hangs for the same reason, which is how one hang came to cost half an hour
    (see `CASE_WAIT`). Raises `Hung`."""
    say(f"HUNG {case}: nothing in {seconds:.1f} s, and the app had to be killed. "
        "The smoke stops here, at its first hang: the cases after this one were not run.", flush=True)
    raise Hung(case, seconds)


def run_to_end(argv, case, wait=CASE_WAIT, say=print, **popen):
    """Runs `argv` to its end, with `popen` as `subprocess.Popen`'s arguments.
    Returns its status, what it wrote to a piped stdout and stderr (bytes, or
    None where not piped), and the seconds it took.

    One that has not ended within `wait` seconds is killed, and the smoke stops
    there (`stop_at_hang`), named `case`."""
    started = time.monotonic()
    process = subprocess.Popen(argv, **popen)
    try:
        out, err = process.communicate(timeout=wait)
    except subprocess.TimeoutExpired:
        process.kill()
        process.communicate()
        stop_at_hang(case, time.monotonic() - started, say)
    return process.returncode, out, err, time.monotonic() - started


def read_some(fd, timeout):
    """One read of `fd`, if it is readable within `timeout`: the bytes, `b""`
    if nothing came, or None at end of file (EIO on Linux, once the app has
    closed its side)."""
    readable, _, _ = select.select([fd], [], [], timeout)
    if not readable:
        return b""
    try:
        data = os.read(fd, 65536)
    except OSError:
        return None
    return data or None


def pump_into(fd, sink):
    """A `pump` for `wait_until`: reads `fd` once, waiting up to the seconds it
    is given, and hands what it read to `sink`; False once the PTY is closed."""
    def pump(seconds):
        data = read_some(fd, seconds)
        if data is None:
            return False
        if data:
            sink(data)
        return True
    return pump


class Waited:
    """What `wait_until` saw: true if the condition held, and how long it took
    (or how long it had waited when it gave up)."""

    def __init__(self, held, seconds):
        self.held = held
        self.seconds = seconds

    def __bool__(self):
        return self.held

    def __str__(self):
        return f"{'after' if self.held else 'gave up after'} {self.seconds:.1f} s"


def wait_until(condition, pump, bound=BOUND, step=0.05):
    """Calls `pump(seconds)`, which reads the PTY for up to that long, until
    `condition()` holds, `bound` seconds pass, or `pump` returns False (the PTY
    is closed, so nothing more will come). Returns a `Waited`."""
    started = time.monotonic()
    deadline = started + bound
    while not condition():
        now = time.monotonic()
        if now >= deadline:
            return Waited(False, now - started)
        if pump(min(step, deadline - now)) is False:
            return Waited(condition(), time.monotonic() - started)
    return Waited(True, time.monotonic() - started)


def wait_for_close(pump, bound=BOUND, step=0.05):
    """Calls `pump(seconds)` until it returns False: the app has closed its
    side of the PTY, which an exiting app does after the last thing it writes
    (a clean shutdown's resets). Returns a `Waited`."""
    closed = []

    def pump_noting(seconds):
        if pump(seconds) is False:
            closed.append(True)
            return False
        return True

    return wait_until(lambda: bool(closed), pump_noting, bound, step)


def reap(pid, fd, seconds, options=0, sink=None):
    """The wait status of `pid` once it has ended (or, with `os.WUNTRACED` in
    `options`, stopped), or None if it has not within `seconds`, reading the
    PTY `fd` meanwhile (rule 1). Each read is handed to `sink`, when there is
    one, and dropped otherwise. `fd` may be None, for an app with no PTY of
    this script's to read. Raises `ChildProcessError` if `pid` was reaped
    already."""
    drained = fd is None
    until = time.monotonic() + seconds
    while True:
        waited, status = os.waitpid(pid, os.WNOHANG | options)
        if waited == pid:
            return status
        if time.monotonic() >= until:
            return None
        if drained:
            time.sleep(0.02)
            continue
        data = read_some(fd, 0.02)
        if data is None:
            drained = True
        elif data and sink is not None:
            sink(data)


def end(pid, fd, grace=0.0, group=False, bound=10.0, sink=None):
    """Ends `pid`: gives it `grace` seconds to exit by itself (after a quit key,
    say), then `SIGKILL`s it (its process group as well, with `group`), reaps
    it reading the PTY `fd` throughout, and closes `fd`, before any blocking
    wait (rule 1). Returns the wait status, or None if `pid` had been reaped
    already. `fd` may be None, for an app with no PTY of this script's."""
    status = None
    try:
        status = reap(pid, fd, grace, sink=sink)
        if status is not None:
            return status
        if group:
            try:
                os.killpg(pid, signal.SIGKILL)
            except OSError:
                pass
        try:
            os.kill(pid, signal.SIGKILL)
        except OSError:
            pass
        status = reap(pid, fd, bound, sink=sink)
        if status is None:
            # Closing the master hangs the PTY up, which frees an exit stuck
            # draining its output; only then can a blocking wait end.
            if fd is not None:
                os.close(fd)
                fd = None
            status = os.waitpid(pid, 0)[1]
    except ChildProcessError:
        pass
    finally:
        if fd is not None:
            try:
                os.close(fd)
            except OSError:
                pass
    return status
