#!/usr/bin/env python3
"""
Drive a TUI terminal app inside a real pseudo-terminal (PTY): set the
window size, feed it a scripted sequence of keyboard + mouse input, and
continuously drain its ANSI output so the child never blocks on a full
PTY buffer.

A TUI app needs a real TTY — it puts stdin in raw mode (`tcsetattr`)
and asks for the window size with `ioctl(TIOCGWINSZ)`. Pipes don't
satisfy that; a PTY does. This script is the "end-to-end" profiling
driver: it exercises the full input -> dispatch -> render -> diff ->
write loop the way a real user does.

Two modes:
  • drive only   — run a scenario, print I/O stats (sanity check the app)
  • drive+record — pass --trace OUT.trace to attach Instruments' Time
                   Profiler (via xctrace) to the running app for the run

Usage:
    drive.py BIN [--scenario tour|list|table|emoji|scroll|mouse|splitdrag|tabviews|images|idle|menu|still]
                 [--loops N] [--rows R] [--cols C] [--settle S]
                 [--trace OUT.trace] [--time-limit MS] [--dump OUT.ansi] [--answer-fence] [--quiet]

`--dump OUT.ansi` writes the app's output exactly as it arrived, and beside it
`OUT.ansi.steps.json`: where in that stream each scripted step was sent (see
`write_steps`). The stream itself carries no markers, so every byte count taken
from it is still the app's own.

Quits the app cleanly with ⌃Q (TUI's default quit shortcut; a bare `q`
quit until 2026-10-31, and since then types a `q`) from the main menu, falling back to SIGTERM/SIGKILL — and then exiting 2, because an app that
did not quit was not where the scenario thought it was.

The app never sees the user's own settings: it runs with `TUI_CONFIG_DIR`
pointing at a fresh temporary directory, deleted afterwards, unless the caller
set `TUI_CONFIG_DIR` itself (then that directory is used and kept). See
`config_directory`.
"""
import argparse
import atexit
import json
import os
import pty
import re
import select
import shutil
import signal
import struct
import subprocess
import sys
import tempfile
import termios
import fcntl
import time

ESC = b"\x1b"
UP, DOWN, RIGHT, LEFT = ESC + b"[A", ESC + b"[B", ESC + b"[C", ESC + b"[D"
ENTER, TAB = b"\r", b"\t"
PGUP, PGDN = ESC + b"[5~", ESC + b"[6~"

# ContentView page shortcuts (see Sources/Example/ContentView.swift).
PAGE_KEYS = {
    "lists": "-", "tables": "=", "scroll": "s", "emoji": ".", "mouse": "m",
    "text": "1", "colors": "2", "containers": "3", "buttons": "6",
    "radios": "9", "sliders": "[", "steppers": "]", "split": ";",
}


# The status request every TUI startup exchange ends with, and the reply
# every terminal sends (`TerminalQueryReplies.statusFence`). A PTY answers
# nothing, so without `--answer-fence` the identity, graphics and colour
# exchanges each wait out their half-second deadline: the first frame comes
# about 1.5 s after launch, and the keys a scenario sends before then are
# handed back and parsed as one burst once it is up. `scroll` lost all but
# its last dozen steps that way (measured 2026-10-05, debug Example). Off by
# default, so a number taken before the flag existed is still comparable.
STATUS_REQUEST = ESC + b"[5n"
STATUS_REPLY = ESC + b"[0n"


def mouse_sgr(button, col, row, press):
    """SGR (1006) mouse report; button 0=left, 64/65=wheel up/down."""
    return f"{ESC.decode()}[<{button};{col};{row}{'M' if press else 'm'}".encode()


# Back to the main menu from wherever a scenario left the app: TWO Escapes.
#
# One can be spent before the page sees it. The arrows move the focus, and on
# the Sliders page twelve Downs walk it into the track editor's Fill field — a
# combo box, where Down opens the suggestions and Escape closes them. With one
# Escape the `tour` never left that page: the Steppers and Split View
# shortcuts after it, and the closing `q`, were typed into the field, and the
# app saved them as the Fill (see `config_directory` for whose settings that
# was). The second Escape leaves the page; on the menu an Escape does nothing,
# so a page that needed only one pays nothing for it.
#
# The second 150 ms after the first: TUI holds a lone ESC for 50 ms and one
# read more (`Terminal.bareEscWaitNanos`, since 2026-11-22; two loop rounds
# before) to tell the Escape key from the start of a sequence, and a byte that
# arrives inside the hold joins it — ESC ESC is ONE Alt+Escape. Measured on an
# idle menu (debug build) under the two rounds, the hold was under 40 ms: `q`
# sent 0 ms after an Escape quit 0 times in 6 (it was Alt+q), 20 ms after 5 in
# 6, 40 ms and more 6 in 6; under the deadline it is 50 to 75 ms (not
# measured). 150 ms is margin: the tour passed 10 runs of 10 at 50 ms under
# the two rounds, which the deadline no longer allows. It
# costs the tour 0.15 s a page. What follows the pair is spaced the same way:
# the quit's `q` 150 ms later, the tour's next page key 100 ms later, as it
# always has been after its Escape.
BACK_TO_MENU = [(0.05, ESC), (0.15, ESC)]

# ⌃Q, TUI's default quit shortcut. A bare `q` was until 2026-10-31; sent to an
# app built since, it is an ordinary key, the app stays up, and every run ends
# in the "did not quit" error below.
QUIT_KEY = b"\x11"


def scenario_pages(page_keys, scroll=12):
    """Generic: jump to each page, scroll down then up, return to menu."""
    steps = []
    for p in page_keys:
        steps.append((0.10, p.encode()))
        for _ in range(scroll):
            steps.append((0.02, DOWN))
        for _ in range(scroll // 2):
            steps.append((0.02, UP))
        steps.extend(BACK_TO_MENU)
    return steps


def scenario_scroll(page_key, n=40, focus=b""):
    """Open a page, then the arrows and page keys down and back up.

    `focus` is sent after the page key, before the first arrow: what puts the
    focus where the arrows are meant to go, when the page's first focusable
    view is not it.
    """
    steps = [(0.20, page_key.encode())]
    if focus:
        steps.append((0.10, focus))
    for _ in range(n):
        steps.append((0.015, DOWN))
    for _ in range(n):
        steps.append((0.015, UP))
    for _ in range(6):
        steps.append((0.05, PGDN))
    for _ in range(6):
        steps.append((0.05, PGUP))
    return steps


def scenario_mouse(rows, cols):
    steps = [(0.20, PAGE_KEYS["mouse"].encode())]
    cx, cy = cols // 2, rows // 2
    for dx in range(-10, 11, 5):
        steps.append((0.03, mouse_sgr(0, cx + dx, cy, True)))
        steps.append((0.03, mouse_sgr(0, cx + dx, cy, False)))
    for _ in range(20):
        steps.append((0.02, mouse_sgr(65, cx, cy, True)))   # wheel down
    for _ in range(20):
        steps.append((0.02, mouse_sgr(64, cx, cy, True)))   # wheel up
    return steps


def scenario_split_drag(rows, cols, sweeps=6):
    """Drag a NavigationSplitView divider back and forth.

    The gesture that motivated intra-line diffing: it disturbs most of the
    screen a little, every frame, for as long as the button is held — which is
    the opposite shape from the scrolls above (a few rows changing a lot) and
    exercises the write path rather than the measure pass.

    The grab point has to be the divider itself, not the sidebar's right border
    one column left of it — press the border and the gesture does nothing while
    still looking plausible, which cost a round of measurements that were
    measuring nothing. The Balanced style puts the divider at 30% of the width
    plus the one-column page gutter (column 43 of 140, 49 of 160, measured).

    The `+ 1` is that gutter, and it is why this constant is checked rather
    than trusted: when the gutter landed, this scenario went from pressing the
    divider to pressing the sidebar beside it, and carried on printing a byte
    total as if nothing were wrong. Re-measured after: col 42 gives 17,662
    bytes, col 43 gives 97,054, col 44 gives 17,733. So `run_splitdrag` below
    asserts the magnitude — a miss is now an error rather than a plausible
    number. Coordinates are 1-based, as SGR reports them.
    """
    col = max(2, int(cols * 0.30) + 1)
    row = max(2, rows // 2)
    steps = [(0.40, PAGE_KEYS["split"].encode()), (0.20, b"")]
    steps.append((0.05, mouse_sgr(0, col, row, True)))          # press
    for sweep in range(sweeps):
        span = range(1, 13) if sweep % 2 == 0 else range(12, 0, -1)
        for offset in span:
            # 32 = motion with the left button held.
            steps.append((0.02, mouse_sgr(32, col + offset, row, True)))
    steps.append((0.05, mouse_sgr(0, col, row, False)))          # release
    return steps


# The keys a `keys` scenario names: these by name, anything else typed as it is.
NAMED_KEYS = {
    "up": UP, "down": DOWN, "right": RIGHT, "left": LEFT,
    "enter": ENTER, "tab": TAB, "esc": ESC, "space": b" ",
}


def key_bytes(word):
    return NAMED_KEYS.get(word, word.encode())


def build_scenario(name, rows, cols):
    if name == "tour":
        return scenario_pages(list(PAGE_KEYS.values()))
    if name == "list":
        # One Tab first: the Lists page opens with the focus in its search
        # field (`.searchable`, the page's first section since 2026-07-20),
        # and a single-line field takes Down and Up as End and Home, as a
        # macOS one does, so every arrow went to the field and none to a list:
        # the "latency" measured was the next frame of the focus ring's
        # breathing, 50 ms apart (54.7 ms p50, 2026-11-08). The Tab moves the
        # focus to the fruit list under the field: ten rows in four, so the
        # arrows scroll it, and its cursor wraps at either end, so every one
        # of the 40 moves it.
        return scenario_scroll(PAGE_KEYS["lists"], focus=TAB)
    if name == "table":
        return scenario_scroll(PAGE_KEYS["tables"])
    if name == "emoji":
        return scenario_scroll(PAGE_KEYS["emoji"])
    if name == "scroll":
        return scenario_scroll(PAGE_KEYS["scroll"])
    if name == "mouse":
        return scenario_mouse(rows, cols)
    if name == "splitdrag":
        return scenario_split_drag(rows, cols)
    if name == "menu":
        # Sit on the MAIN MENU with no input at all. It is the screen an app
        # opens on, so its steady-state cost is the first thing a user feels —
        # and it is structurally unlike the demo pages: ~32 inline menu rows
        # plus the feature boxes, one of them focused and breathing.
        return [(0.30, b"")] + [(0.10, b"")] * 120
    if name == "still":
        # Sit on whatever the app opens on, with no input at all: `menu`'s
        # script under a name that does not say Example, for an app booted
        # straight into a page — `Stress` under `TUI_STRESS_SCENARIO`, a game
        # whose loop draws every frame (`app-shapes/game-loop`).
        return [(0.30, b"")] + [(0.10, b"")] * 120
    if name == "keys":
        # The keys PROFILE_KEYS names, a step apart, and then `still`: what an
        # app outside this package costs once it has been walked to a screen
        # (record.sh's PROFILE_BINARY). Each word is a key's name or a
        # character to type: `right enter` opens a launcher's second tile.
        steps = [(0.30, key_bytes(word)) for word in os.environ.get("PROFILE_KEYS", "").split()]
        return [(0.30, b"")] + steps + [(0.10, b"")] * 120
    if name == "idle":
        # Sit on the emoji page (a heavy page) and let the pulse/cursor
        # timers re-render. Measures steady-state per-frame cost.
        return [(0.30, PAGE_KEYS["emoji"].encode())] + [(0.10, b"")] * 80
    if name == "progress":
        # Sit on the ProgressView page (key `) and let its many determinate +
        # indeterminate bars self-drive re-renders. Steady-state per-frame cost.
        return [(0.30, b"`")] + [(0.10, b"")] * 120
    if name == "tabviews":
        # Open the Tab Views page and sit on it: its mascot tabs draw each
        # bundled picture a few cells wide, which is what its peak RSS is
        # for (each picture decoded is held while it is drawn). Not in
        # PAGE_KEYS, so the `tour` is unchanged.
        return [(0.30, b"v")] + [(0.10, b"")] * 30
    if name == "images":
        # Open the Images page (key ') and step through its bundled pictures
        # with `p`, each drawn as large as the page has room for: what a
        # picture costs to load, convert and hold at full size. Not in
        # PAGE_KEYS, so the `tour` is unchanged.
        return [(0.30, b"'")] + [(0.40, b"p")] * 6 + [(0.10, b"")] * 20
    if name == "spinners":
        # Sit on the Spinners page (key 0) and let its spinners self-drive
        # re-renders. The cheap-render / fast-timer case the animation scheduler
        # most helps (the old per-spinner task over-fired regardless of rate).
        return [(0.30, b"0")] + [(0.10, b"")] * 120
    raise SystemExit(f"unknown scenario: {name}")


def config_directory():
    """Where the driven app keeps its `@AppStorage` for this run.

    Never where it keeps it for the user. With `TUI_CONFIG_DIR` unset, a
    TUI app on macOS stores its settings in the real preferences domain
    (`~/Library/Preferences/Example.plist`) — and UserDefaults ignores a
    `$HOME` override, so the variable is the only thing that isolates it. This
    driver used to pass its own environment straight through, so every
    profiling run read and wrote the developer's settings: the `tour` typed
    page shortcuts into a text field on the Sliders page, and they were still
    there, as that field's saved value, the next time the owner opened it.

    Fresh per run rather than one fixed directory, for the profile's sake as
    much as the user's: what one run leaves behind — a page's toggle, a
    field's text, the language — would otherwise be part of what the next
    run measures. A directory the caller names is used as given and left in
    place: that caller wants the state kept.
    """
    chosen = os.environ.get("TUI_CONFIG_DIR")
    if chosen:
        return chosen
    fresh = tempfile.mkdtemp(prefix="tui-drive-")
    # atexit, not a `finally` around `main`: it also runs on the SystemExit
    # the splitdrag check raises. The forked child never runs it — it either
    # execs or leaves through `os._exit`.
    atexit.register(shutil.rmtree, fresh, ignore_errors=True)
    return fresh


def steps_path(dump):
    """Where the step markers for the stream dumped to `dump` go."""
    return dump + ".steps.json"


def describe_input(payload):
    """A step's input as readable text: `ESC` for the escape byte, `\\r` and
    `\\t` spelt out, other control bytes as `\\xNN`. Only for a reader of the
    markers file; nothing parses it back."""
    out = []
    for byte in payload:
        if byte == 0x1B:
            out.append("ESC")
        elif byte == 0x0D:
            out.append("\\r")
        elif byte == 0x09:
            out.append("\\t")
        elif 0x20 <= byte < 0x7F:
            out.append(chr(byte))
        else:
            out.append(f"\\x{byte:02x}")
    return "".join(out)


def write_steps(path, scenario, rows, cols, loops, markers, total):
    """Write the step markers for a dumped stream.

    One marker per scripted step, plus a first one at offset 0 for startup:
    `offset` is how many bytes of the dump had arrived when the step's input
    was written, so the bytes from one marker's offset to the next are what
    the app wrote in answer to that step, as far as a PTY can tell. A slow
    frame can spill past the next marker; nothing in the stream says where a
    frame ends until synchronized output (mode 2026) brackets each one.

    A sidecar rather than markers in the stream, so `analyze_stream.py`'s
    totals, and anything else that replays the dump, see only the app's bytes.
    `rows` and `cols` are here because a replay through a screen model needs
    the size the app drew at.
    """
    with open(path, "w") as handle:
        json.dump({
            "format": 1,
            "scenario": scenario,
            "rows": rows,
            "cols": cols,
            "loops": loops,
            "total": total,
            "steps": markers,
        }, handle, indent=1)
        handle.write("\n")


def cell_pixels():
    """The cell's size in pixels that PROFILE_CELL_PIXELS names (`16x34`), or
    `(0, 0)`: none, as a bare PTY reports.

    A PTY reports no pixels, and with none a TUI app knows no cell size, so a
    `Canvas` the terminal would draw in its own pixels (Kitty graphics, forced
    by `TUI_GRAPHICS=1`) sends no picture and measures nothing of what that
    terminal pays. Ghostty 1.3 reports 16 x 34 device pixels a cell (the
    terminal compatibility survey's cell-size table).
    """
    named = os.environ.get("PROFILE_CELL_PIXELS", "")
    match = re.fullmatch(r"(\d+)x(\d+)", named)
    if named and not match:
        raise SystemExit(f"[drive] PROFILE_CELL_PIXELS is not WIDTHxHEIGHT: {named!r}")
    return (int(match.group(1)), int(match.group(2))) if match else (0, 0)


def set_winsize(fd, rows, cols):
    width, height = cell_pixels()
    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, cols * width, rows * height))


def login_tty_compat(fd):
    """Make `fd` the child's controlling terminal and its stdin/stdout/stderr.

    `os.login_tty` only exists on Python 3.11+; on older interpreters (this VM
    has 3.9) do the equivalent by hand: detach from the old session, claim the
    slave pty as the controlling terminal, and redirect the standard streams.
    """
    if hasattr(os, "login_tty"):
        os.login_tty(fd)
        return
    os.setsid()
    fcntl.ioctl(fd, termios.TIOCSCTTY, 0)
    for target in (0, 1, 2):
        os.dup2(fd, target)
    if fd > 2:
        os.close(fd)


def leftover_ktraces():
    """The raw `instruments*.ktrace` recordings in the user's temp directory."""
    try:
        temp = subprocess.run(["getconf", "DARWIN_USER_TEMP_DIR"], capture_output=True,
                              text=True).stdout.strip() or tempfile.gettempdir()
        return {os.path.join(temp, name) for name in os.listdir(temp)
                if name.startswith("instruments") and name.endswith(".ktrace")}
    except OSError:
        return set()


def trace_problem(trace, returncode):
    """Why `trace` is not a recorded trace, or `None` when it is.

    A `.trace` is a bundle (a directory); one with no bytes in it holds no
    recording. xctrace's exit status is reported too, though its 0 alone
    proves nothing.
    """
    if not os.path.exists(trace):
        return f"the bundle does not exist (xctrace exited {returncode})"
    if os.path.isdir(trace):
        size = sum(os.path.getsize(os.path.join(root, name))
                   for root, _, names in os.walk(trace) for name in names)
    else:
        size = os.path.getsize(trace)
    if size == 0:
        return f"the bundle is empty (xctrace exited {returncode})"
    if returncode != 0:
        return f"xctrace exited {returncode}"
    return None


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("binary")
    ap.add_argument("--scenario", default="tour",
                    choices=["tour", "list", "table", "emoji", "scroll", "mouse", "splitdrag", "tabviews", "images",
                             "idle", "menu", "progress", "spinners", "still", "keys"])
    ap.add_argument("--loops", type=int, default=1)
    ap.add_argument("--rows", type=int, default=50)
    ap.add_argument("--cols", type=int, default=160)
    ap.add_argument("--settle", type=float, default=0.6,
                    help="how long to wait for the app's first output before driving. "
                         "A deadline, not a pause: the wait ends once a first burst has "
                         "been read, as it always has, so byte counts stay comparable")
    ap.add_argument("--trace", default=None,
                    help="if set, attach Instruments Time Profiler and write this .trace")
    ap.add_argument("--time-limit", type=int, default=15000,
                    help="xctrace recording limit in ms (only with --trace)")
    ap.add_argument("--dump", default=None,
                    help="write the app's raw output stream to this file, for "
                         "byte attribution (see analyze_stream.py), and where "
                         "each step was sent to FILE.steps.json")
    ap.add_argument("--answer-fence", action="store_true",
                    help="answer the app's startup status requests (CSI 5n) as every "
                         "terminal does, so its exchanges end at once instead of after "
                         "their half-second deadlines; see STATUS_REQUEST")
    ap.add_argument("--quiet", action="store_true")
    args = ap.parse_args()

    config_dir = config_directory()
    # Snapshot existing ktraces before launching the child (and only when
    # --trace is set), so `getconf DARWIN_USER_TEMP_DIR` + listing $TMPDIR
    # cannot stall the PTY read loop right after the child's first burst.
    ktraces_before = leftover_ktraces() if args.trace else set()
    master, slave = pty.openpty()
    set_winsize(slave, args.rows, args.cols)

    pid = os.fork()
    if pid == 0:  # child
        try:
            os.close(master)
            login_tty_compat(slave)  # setsid + TIOCSCTTY + dup2(0,1,2) + close
            env = dict(os.environ)
            env.update(TERM="xterm-256color", COLUMNS=str(args.cols), LINES=str(args.rows),
                       TUI_CONFIG_DIR=config_dir)
            os.execve(args.binary, [args.binary], env)
        except Exception:
            pass
        os._exit(127)  # exec failed: end here, never in this script's code or its cleanup

    os.close(slave)
    total = 0
    dump = open(args.dump, "wb") if args.dump else None
    # Off for the way out: going back to the menu and quitting redraws the menu,
    # which is not the scenario, and counting it would move every total.
    counting = True

    # The last bytes of the previous read, so a status request split across
    # two reads is still answered (see `--answer-fence`).
    carry = b""

    def drain(timeout):
        nonlocal total, carry
        while True:
            r, _, _ = select.select([master], [], [], timeout)
            if not r:
                return 0
            try:
                data = os.read(master, 65536)
            except OSError:
                return -1
            if not data:
                return -1
            if args.answer_fence:
                seen = carry + data
                for _ in range(seen.count(STATUS_REQUEST)):
                    os.write(master, STATUS_REPLY)
                carry = seen[-(len(STATUS_REQUEST) - 1):]
            if counting:
                total += len(data)
                if dump:
                    dump.write(data)
            timeout = 0.0

    def drain_for(seconds):
        """Drain for all of `seconds`, however the output arrives: `drain`
        returns once a burst has been read, and this keeps reading until the
        time is up. Returns -1 once the child is gone, else 0."""
        end = time.time() + seconds
        while time.time() < end:
            if drain(min(0.01, max(0.0, end - time.time()))) < 0:
                return -1
        return 0

    # The app's first output. NOT a settle of `--settle` seconds: `drain`
    # returns once a burst has been read, and the startup exchanges are still
    # running then. Kept as it is so that the moment the scenario starts, and
    # with it every byte count, matches the numbers taken before.
    #
    # That first output is also the driver's only sign that the app has
    # claimed the terminal: TUI writes its alternate-screen switch a few
    # syscalls before it puts stdin in raw mode (`App.swift`, before
    # `enableRawMode`), and every scenario's first step drains at least 0.1 s
    # before it writes, so by then the line discipline is the app's. If the
    # deadline passes with nothing read, the keys may still meet the PTY's
    # cooked defaults — echoed into the stream, ⌃Q taken as XON, and what is
    # queued thrown away by raw mode's TCSAFLUSH — so say so rather than
    # print numbers for a run that may not have been the scenario.
    drain(args.settle)
    if total == 0:
        print(f"[drive] WARNING: the app wrote nothing within --settle {args.settle} s; "
              "keys sent before it enters raw mode are echoed or lost. "
              "A longer --settle costs nothing: the wait ends at the first output.",
              file=sys.stderr)

    xctrace = None
    if args.trace:
        xctrace = subprocess.Popen(
            ["xcrun", "xctrace", "record", "--template", "Time Profiler",
             "--attach", str(pid), "--time-limit", f"{args.time_limit}ms",
             "--output", args.trace],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        # Let xctrace begin sampling before we drive — draining meanwhile, not
        # sleeping. The settle above returns at the app's first burst, and
        # the app is then still in its startup exchanges: a request it sends
        # during these two seconds is answered only if it is read, which is
        # what `--answer-fence` promises, and the output keeps flowing.
        drain_for(2.0)

    # Where each step was sent, in dump offsets: see `write_steps`. Startup is
    # the first "step", at offset 0.
    started = time.time()
    markers = [{"index": 0, "offset": 0, "at": 0.0, "input": "startup"}]

    def play(steps, mark=False):
        """Send each `(delay, payload)`: wait `delay` draining, then write.

        With `mark`, note where in the dump each step's input went, after the
        delay's drain and before the write, so a step's bytes start at its own
        marker. A step with no payload (a pause) is marked too: on an idle
        scenario the pauses are all there is.

        Stops at the first write the child can no longer receive.
        """
        for delay, payload in steps:
            if delay:
                drain_for(delay)
            if mark:
                markers.append({
                    "index": len(markers), "offset": total,
                    "at": round(time.time() - started, 4),
                    "input": describe_input(payload)})
            if payload:
                try:
                    os.write(master, payload)
                except OSError:
                    return

    script = []
    for _ in range(args.loops):
        script.extend(build_scenario(args.scenario, args.rows, args.cols))

    play(script, mark=True)

    end = time.time() + 0.4
    while time.time() < end:
        if drain(0.05) < 0:
            break

    trace_failure = None
    if xctrace:
        try:
            out, _ = xctrace.communicate(timeout=180)
        except subprocess.TimeoutExpired:
            xctrace.kill()
            out, _ = xctrace.communicate()
            trace_failure = "xctrace did not finish within 180 s of its time limit and was killed"
        tail = "\n".join("[xctrace] " + l for l in (out or "").strip().splitlines()[-6:])
        if trace_failure is None:
            trace_failure = trace_problem(args.trace, xctrace.returncode)
        if not args.quiet or trace_failure:
            print(tail, file=sys.stderr if trace_failure else sys.stdout)
        # xctrace leaves its raw recording (`instruments*.ktrace`, often hundreds of MB) in the
        # user's temp directory once the .trace is written; on 2026-11-15 a day's recordings held
        # ~3.2 GB of a disk that filled. Remove the ones this recording made.
        for path in leftover_ktraces() - ktraces_before:
            try:
                os.remove(path)
            except OSError:
                pass

    # The child's memory footprint where the scenario left it, before the way
    # out: macOS's `footprint` (dirty memory, what the system charges the
    # process), which `ru_maxrss` below is not — that is the peak of resident
    # pages, clean ones included. `None` where there is no `footprint`.
    footprint_text = None
    if sys.platform == "darwin" and os.path.exists("/usr/bin/footprint"):
        try:
            report = subprocess.run(["/usr/bin/footprint", "-p", str(pid)], capture_output=True, text=True,
                                    timeout=20).stdout
            match = re.search(r"Footprint: ([0-9.]+ [KMG]?B)", report)
            footprint_text = match.group(1) if match else None
        except (OSError, subprocess.SubprocessError):
            pass

    # ⌃Q quits from any page — unless something takes the key first, and a
    # focused text field does (InputHandler: the quit shortcut is the layer
    # after the focused view's). So go back to the menu first, wherever the
    # scenario ended, where nothing can. The bytes of the way out are not
    # counted or dumped: the menu's redraw is not the scenario.
    counting = False
    play(BACK_TO_MENU + [(0.15, QUIT_KEY)])
    quit_on_q = True
    usage = None
    deadline = time.time() + 1.5
    while time.time() < deadline:
        if drain(0.1) < 0:
            break
        reaped, _, usage = os.wait4(pid, os.WNOHANG)
        if reaped:
            break
    else:
        quit_on_q = False
        try:
            os.kill(pid, signal.SIGTERM); time.sleep(0.2); os.kill(pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
    try:
        _, _, usage = os.wait4(pid, 0)
    except ChildProcessError:
        pass
    # The child's peak resident set and CPU time over the whole run, startup
    # and the way out included: `ru_maxrss`, `ru_utime` and `ru_stime` from
    # the `wait4` that reaped it. macOS counts `ru_maxrss` in bytes, Linux in
    # kilobytes.
    peak_rss_mb = (usage.ru_maxrss / (1 << 20) if sys.platform == "darwin"
                   else usage.ru_maxrss / 1024) if usage else None
    cpu_seconds = usage.ru_utime + usage.ru_stime if usage else None

    if dump:
        dump.close()
        write_steps(steps_path(args.dump), args.scenario, args.rows, args.cols,
                    args.loops, markers, total)

    if trace_failure:
        # Checked after the app is gone, so a failed recording leaves no child
        # behind. xctrace exits 0 or not with nothing written (no Xcode under
        # `xcrun`, an attach the system denied, a template it does not know),
        # and "trace written" said so regardless.
        hint = ""
        if not os.environ.get("DEVELOPER_DIR"):
            hint = ("; is DEVELOPER_DIR an Xcode? `xcode-select -p` may name the Command Line "
                    "Tools, which have no xctrace (record.sh picks an Xcode itself)")
        print(f"[drive] ERROR: no trace recorded at {args.trace}: {trace_failure}{hint}",
              file=sys.stderr)
        raise SystemExit(3)

    if not quit_on_q:
        # An app still running after Escape, Escape, `q` is not on the menu, so
        # the script lost track of where its keys were going — as the `tour`
        # did on the Sliders page, and went on typing into a field for the
        # rest of the run. Whatever that measured was not the scenario, and a
        # byte total alone never said so.
        print(
            f"[drive] ERROR: {args.scenario}: the app did not quit on ⌃Q from the menu "
            "and had to be killed; the scenario's keys went somewhere it did not intend",
            file=sys.stderr)
        raise SystemExit(2)

    if not args.quiet:
        print(f"[drive] scenario={args.scenario} loops={args.loops} "
              f"size={args.cols}x{args.rows} output={total:,} bytes"
              + (f" peak-rss={peak_rss_mb:.1f}MB cpu={cpu_seconds:.3f}s" if usage else "")
              + (f" footprint={footprint_text.replace(' ', '')}" if footprint_text else ""))
        if args.scenario == "splitdrag" and total < 50_000:
            # A press one column wide of the divider starts nothing, and the
            # run still completes and still prints a total. Anything near an
            # idle page's output means the grab point has drifted — see
            # `scenario_split_drag`.
            print(
                f"[drive] ERROR: splitdrag emitted only {total:,} bytes — "
                "the press missed the divider and this measured nothing",
                file=sys.stderr)
            raise SystemExit(2)
        if args.trace:
            print(f"[drive] trace written: {args.trace}")


if __name__ == "__main__":
    main()
