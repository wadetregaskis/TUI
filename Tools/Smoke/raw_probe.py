#!/usr/bin/env python3
"""Drive a TUI app in a PTY and examine the bytes it ACTUALLY emitted.

`tui_walk.py` and `tui_screens.py` decode the child's output with `pyte` and
ask questions about the resulting screen. That is the right tool for almost
everything and the wrong one for anything involving an emoji-presentation
cluster: **pyte abandons the rest of a write at a U+FE0F**, because VS-16 is
width 0 with combining class 0 and matches none of its draw branches. A row
carrying ⚙️ ⚠️ ✂️ therefore looks truncated in a pyte dump whatever the app
sent, which has cost real time — twice — chasing a bug the harness invented.

**pyte has no APC parser either**, and that one is louder: given the Kitty
graphics protocol's `ESC _ G …; <base64> ESC \\`, it prints the payload into the
screen — so an image page dumped through `tui_walk.py` shows kilobytes of
base64 across the top and bottom rows and the placement command as text. That
is the harness, not the app: every real terminal either consumes the sequence
or (Apple Terminal) is never sent one. The rows BETWEEN are still trustworthy,
which is how the placeholder cells' alignment was checked.

This probe decodes nothing. It records the child's bytes verbatim and counts
patterns in them, which is what the questions below actually need:

  * did this cluster reach the terminal with its cursor compensation?
    (`Documentation/Terminals/Terminal compatibility survey.md` — a cluster whose painted width
    and cursor advance disagree needs ECH before and CUF after on Terminal.app,
    and an emission missing them shifts the rest of the row one cell.)
  * does an IDLE app write anything at all, and how much?
  * what did one animation tick cost, in bytes?

Two phases are timed separately, because the interesting bugs live in the
difference: `settle` covers the render the last keystroke provoked, and
`watch` covers what happens afterwards with no input at all — animation
replay, and nothing else.

Usage:
  raw_probe.py <binary> --keys "down*10,enter,tab*7,down*8,space"
               [--cluster ⚙️] [--settle 0.6] [--watch 2.5] [--out FILE]
               [--term-program Apple_Terminal] [--cols N] [--rows N]
               [--args "--page textInput"] [--blink]

`--term-program` forces the host TUI detects, so a compensation path can be
exercised from any terminal (including CI). `--cluster` turns the byte counts
into a verdict: exit 1 if any emission of it in the watch phase is missing the
compensation the built rows carry, 2 if the phase never carried it at all
(inconclusive — the keys did not reach the row you meant).

`--blink` times the watch phase instead, for a screen whose only motion is a
blinking caret (`Example --page textInput`, with F2 setting Blink): every
write there is the caret turning on or off, so the gaps between writes are the
blink's holds. A check of the formula cannot stand in for this one. The
irregular blink the owner reported (2026-09-12) held 709, 43 and 369 ms in
turn while every unit test of the timer passed: two defects in the live loop,
which only a timeline of what the app wrote showed. It judges the toggles'
REGULARITY against the lattice they are scheduled on, not their length, so a
slow runner cannot fail it, and one late wake does not (`blink_verdict` has
the rules): exit 1 if more than one toggle is off the lattice, a toggle is
dropped or doubled, or the on and off halves differ; 2 if the phase held
under six holds (inconclusive — the caret was not blinking).

The child runs with an isolated TUI_CONFIG_DIR, never the real preferences.
"""
import argparse
import fcntl
import os
import pty
import select
import struct
import sys
import termios
import time

# The same vocabulary `tui_walk.py` accepts, so a key script can be moved
# between the two probes unchanged.
SEQUENCES = {
    "down": "\x1b[B", "up": "\x1b[A", "left": "\x1b[D", "right": "\x1b[C",
    "enter": "\r", "esc": "\x1b", "tab": "\t", "space": " ",
    "ctrl-v": "\x16", "ctrl-r": "\x12",
    "f1": "\x1bOP", "f2": "\x1bOQ", "f3": "\x1bOR",
}

# Erase Character, and Cursor Forward — what `withTerminalAppCursorCompensation`
# puts either side of an under-advancing cluster: erase the cells it claims in
# the current background, draw over the first, step past the last.
ECH = "\x1b[2X".encode()
CUF = "\x1b[1C".encode()


def parse_keys(script):
    """`"down*3,enter"` → the bytes to send, in order, one entry per press."""
    presses = []
    for token in script.split(","):
        token = token.strip()
        if not token:
            continue
        name, _, count = token.partition("*")
        if name not in SEQUENCES:
            raise SystemExit(f"unknown key {name!r}; known: {', '.join(sorted(SEQUENCES))}")
        presses += [SEQUENCES[name].encode()] * int(count or 1)
    return presses


class Child:
    """A TUI app on the other end of a PTY, and every byte it has sent."""

    def __init__(self, binary, cols, rows, term_program, arguments=()):
        self.all = bytearray()
        # Each read the watch phase took, and when: what `--blink` times.
        self.reads = []
        self.pid, self.fd = pty.fork()
        if self.pid == 0:
            try:
                os.environ["TUI_CONFIG_DIR"] = os.path.join(
                    os.environ.get("TMPDIR", "/tmp"), "tuikit-raw-probe")
                os.environ["TERM"] = "xterm-256color"
                if term_program:
                    os.environ["TERM_PROGRAM"] = term_program
                os.execv(binary, [binary, *arguments])
            except Exception:
                pass
            os._exit(127)  # exec failed: end here, never in this script's code or its cleanup
        fcntl.ioctl(self.fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))

    def drain(self, seconds, timed=False):
        """Everything the child sends in `seconds`, also appended to `all`; with
        `timed`, each read is also noted in `reads` with when it arrived."""
        out = bytearray()
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            ready, _, _ = select.select([self.fd], [], [], 0.005 if timed else 0.05)
            if not ready:
                continue
            try:
                chunk = os.read(self.fd, 65536)
            except OSError:  # the child exited
                break
            if not chunk:  # end of file: the child exited
                break
            out += chunk
            if timed:
                self.reads.append((time.monotonic(), len(chunk)))
        self.all += out
        return bytes(out)

    def press(self, keys, gap):
        for key in keys:
            os.write(self.fd, key)
            self.drain(gap)

    def kill(self):
        try:
            os.kill(self.pid, 9)
        except ProcessLookupError:
            pass


def report(name, blob, cluster):
    counts = ""
    if cluster:
        emitted = blob.count(cluster)
        counts = (f", {emitted:3d} × {cluster.decode()}"
                  f" — {blob.count(cluster + CUF):3d} with CUF after,"
                  f" {blob.count(ECH + cluster):3d} with ECH before")
    print(f"{name:7s} {len(blob):7d} bytes{counts}")
    return blob.count(cluster) if cluster else 0


def blink_verdict(reads):
    """The caret's toggles among the writes `reads` timed, and whether they keep
    to a lattice.

    Reads closer than 30 ms are one write: a frame can arrive in more than one
    read, and no blink holds for 30 ms.

    Judged against the lattice the blink is scheduled on, not hold by hold. The
    caret's clock is a lattice from the focus's zero (`CursorTimer`): a wake
    served late shows the toggle late, and the next back on time. So a late
    toggle is one write off the lattice with the rest on it, where a pacing
    defect moves the lattice, drops or doubles a toggle, or makes the on and off
    halves unequal. CI run 115 (Linux 6.3) held 78 341 272 350 350 …, 6,719 bytes
    in all: the frame F2 asked for (6,121 bytes, and a write of 157 after it, as
    on this Mac, measured 2026-11-28: the frame inside the watch in 8 runs of 8),
    then nine 49-byte toggles, the first 78 ms late and every other on time.
    Judged hold by hold that was "irregular"; it is a loaded runner's late wake,
    and the toggle after it was on time.

    Exit 1 when more than one toggle is off the lattice (by over a fifth of the
    period), when two toggles on it are not one step apart (a toggle dropped or
    doubled: the owner's 709, 43 and 369 ms), or when the on and off halves'
    means differ by over a fifth of the period; 2 when under six holds were
    seen. The key's frame, among the first writes and over twice a toggle's
    size, is not the caret's: it is named and left out.
    """
    writes = []  # [first read's time, last read's time, bytes]
    for when, size in reads:
        if not writes or when - writes[-1][1] > 0.030:
            writes.append([when, when, size])
        else:
            writes[-1][1] = when
            writes[-1][2] += size
    # The caret's toggles are most of the writes, so the median write is one. The
    # key's frames come first, and are bigger: everything up to the last of the
    # first three writes that is over twice a toggle is the key's, not the caret's.
    sizes = sorted(size for _, _, size in writes)
    toggle = sizes[len(sizes) // 2] if sizes else 0
    frames = 1 + max((index for index in range(min(3, len(writes))) if writes[index][2] > 2 * toggle), default=-1)
    times = [first * 1000 for first, _, _ in writes[frames:]]
    holds = [later - earlier for earlier, later in zip(times, times[1:])]
    print(f"blink   {len(writes)} writes (bytes: " + " ".join(str(size) for _, _, size in writes)
          + f"), {len(holds)} holds (ms): " + " ".join(f"{hold:.0f}" for hold in holds))
    if frames:
        print(f"        the first {frames} write(s) the key's frame, not the caret's: left out")
    if len(holds) < 6:
        print("INCONCLUSIVE: under six holds — the caret was not blinking, or something else moved")
        return 2
    period = sorted(holds)[len(holds) // 2]

    def wrapped(offset):
        """`offset` from the lattice's nearest point, in (-period/2, period/2]."""
        return (offset + period / 2) % period - period / 2

    phases = [wrapped(when - times[0]) for when in times]
    centre = sorted(phases)[len(phases) // 2]
    deviations = [wrapped(phase - centre) for phase in phases]
    on_lattice = [abs(deviation) <= period * 0.2 for deviation in deviations]
    off = [index for index, kept in enumerate(on_lattice) if not kept]
    # Each toggle on the lattice is one step after the one before it on the
    # lattice, counting the toggles between them: a missing or an extra toggle
    # is a step too many or too few.
    kept = [index for index, held in enumerate(on_lattice) if held]
    missteps = []
    for earlier, later in zip(kept, kept[1:]):
        steps = round((times[later] - deviations[later] - times[earlier] + deviations[earlier]) / period)
        if steps != later - earlier:
            missteps.append((earlier, later, steps))
    # The halves, from the holds between neighbours both on the lattice.
    halves_of = ([], [])
    for index, hold in enumerate(holds):
        if on_lattice[index] and on_lattice[index + 1]:
            halves_of[index % 2].append(hold)
    halves = (abs(sum(halves_of[0]) / len(halves_of[0]) - sum(halves_of[1]) / len(halves_of[1]))
              if all(halves_of) else 0)
    print(f"        period {period:.0f} ms; off the lattice: "
          + (", ".join(f"toggle {index} by {deviations[index]:+.0f} ms" for index in off) or "none")
          + f"; on/off halves {halves:.0f} ms apart")
    if len(off) > 1 or missteps or halves > period * 0.2:
        reasons = []
        if len(off) > 1:
            reasons.append(f"{len(off)} toggles off the lattice (at most one, a late wake)")
        for earlier, later, steps in missteps:
            reasons.append(f"toggles {earlier} and {later} {steps} step(s) apart, not {later - earlier}")
        if halves > period * 0.2:
            reasons.append(f"halves {halves:.0f} ms apart (at most {period * 0.2:.0f})")
        print("FAIL: irregular blink — " + "; ".join(reasons))
        return 1
    print("PASS: a regular blink" + (" (one toggle late, the next on time)" if off else ""))
    return 0


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("binary")
    parser.add_argument("--keys", default="")
    parser.add_argument("--cluster", default=None,
                        help="a grapheme cluster to check the compensation of, e.g. ⚙️")
    parser.add_argument("--launch", type=float, default=1.5)
    parser.add_argument("--gap", type=float, default=0.15,
                        help="how long to let the app settle between keys")
    parser.add_argument("--settle", type=float, default=0.6)
    parser.add_argument("--watch", type=float, default=2.5)
    parser.add_argument("--cols", type=int, default=100)
    parser.add_argument("--rows", type=int, default=30)
    parser.add_argument("--term-program", default=None)
    parser.add_argument("--out", default=None, help="write the whole capture here")
    parser.add_argument("--args", default="",
                        help="arguments for the binary, split on spaces, e.g. \"--page textInput\"")
    parser.add_argument("--blink", action="store_true",
                        help="judge the watch phase's writes as a caret blink's timeline")
    args = parser.parse_args()

    cluster = args.cluster.encode() if args.cluster else None
    child = Child(args.binary, args.cols, args.rows, args.term_program, args.args.split())
    try:
        child.drain(args.launch)
        child.press(parse_keys(args.keys), args.gap)
        settle = child.drain(args.settle)
        watch = child.drain(args.watch, timed=args.blink)
    finally:
        child.kill()

    if args.out:
        with open(args.out, "wb") as handle:
            handle.write(bytes(child.all))

    report("settle", settle, cluster)
    emitted = report("watch", watch, cluster)
    if args.blink:
        return blink_verdict(child.reads)
    if not cluster:
        return 0
    print()
    if emitted == 0:
        print(f"INCONCLUSIVE: no {args.cluster} was emitted with no input pending; "
              "the keys did not reach the row you meant")
        return 2
    compensated = watch.count(cluster + CUF)
    if compensated == emitted:
        print(f"PASS: all {emitted} compensated")
        return 0
    print(f"FAIL: {emitted - compensated} of {emitted} uncompensated — "
          "the row will sit one cell left of where it belongs")
    return 1


sys.exit(main())
