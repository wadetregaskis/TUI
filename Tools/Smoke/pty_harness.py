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
   past any healthy run (`BOUND`), and say what was seen when it runs out:
   `wait_until`. A window is still right for a NEGATIVE (that nothing more
   happens), counted from the edge rather than from the launch.

Standard library and POSIX only (`select` on a descriptor), as every PTY smoke
here is: they run on the Linux and macOS lanes, never on Windows.
"""
import os
import select
import signal
import time

# How long an edge may take before it is called missed: far past any healthy
# run, which is well under a second, so only a hang or a broken app meets it.
BOUND = 60.0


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
