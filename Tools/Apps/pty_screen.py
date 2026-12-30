#!/usr/bin/env python3
"""Run a TUI app in a pseudo-terminal, send it keys, and print what the screen shows.

Consolidated PTY screen driver shared by TUI's sibling apps. Apps invoke this
via a thin shim in `Scripts/pty_screen.py`.

    Tools/Apps/pty_screen.py [--package PATH] [--binary PATH] [--size COLSxROWS]
                             [--wait SECONDS] [--settle SECONDS] [--until TEXT]
                             [--keys KEYS ...] [--idle SECONDS] [--arg ARG ...]
                             [--env NAME=VALUE ...] [--styles]

Each KEYS argument is sent after the previous screen settles: plain text is typed,
and `<name>` sends a key (`<down>`, `<up>`, `<left>`, `<right>`, `<alt-left>`,
`<alt-right>`, `<pgdn>`, `<pgup>`, `<home>`, `<end>`, `<enter>`, `<esc>`, `<tab>`,
`<backtab>`, `<space>`, `<bs>`, `<f1>`, `<f5>`, `<f6>`, `<f9>`, `<f10>`,
`<shift-f10>`, `<ctrl-a>`..`<ctrl-z>`, `<sleepN>`).
"""

from __future__ import annotations

import argparse
import os
import pty
import re
import select
import signal
import subprocess
import sys
import time

KEYS: dict[str, str] = {
    "down": "\x1b[B",
    "up": "\x1b[A",
    "right": "\x1b[C",
    "left": "\x1b[D",
    "pgdn": "\x1b[6~",
    "pgup": "\x1b[5~",
    "home": "\x1b[H",
    "end": "\x1b[F",
    "enter": "\r",
    "esc": "\x1b",
    "tab": "\t",
    "backtab": "\x1b[Z",
    "space": " ",
    "f1": "\x1bOP",
    "f5": "\x1b[15~",
    "f6": "\x1b[17~",
    "f9": "\x1b[20~",
    "f10": "\x1b[21~",
    "shift-f10": "\x1b[21;2~",
    "bs": "\x7f",
    "alt-right": "\x1b[1;3C",
    "alt-left": "\x1b[1;3D",
}
KEYS.update({f"ctrl-{chr(c)}": chr(c - 96) for c in range(ord("a"), ord("z") + 1)})

_TOKEN_RE = re.compile(r"(<[a-z0-9.-]+>)")


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Drive a TUI app in a PTY and print its screen.")
    parser.add_argument("--package", default=".", help="Swift package root (default: current directory)")
    parser.add_argument("--binary", default=None, help="Path to the app executable (default: .build/debug/<pkg>)")
    parser.add_argument("--size", default="120x40", help="Terminal dimensions COLSxROWS (default: 120x40)")
    parser.add_argument("--wait", type=float, default=3.0, help="Seconds to wait before the first screen")
    parser.add_argument("--settle", type=float, default=1.0, help="Seconds to wait after each key group")
    parser.add_argument("--until", default=None, help="Wait up to --wait seconds until the screen shows TEXT")
    parser.add_argument("--keys", nargs="*", default=[], help="Key groups to send in sequence")
    parser.add_argument("--idle", type=float, default=0.0, help="Measure idle CPU and bytes over SECONDS")
    parser.add_argument("--arg", action="append", default=[], help="Command-line argument for the app")
    parser.add_argument("--env", action="append", default=[], help="NAME=VALUE for the app's environment")
    parser.add_argument("--styles", action="store_true", help="Print each row's inks and underlines under it")
    return parser.parse_args(argv)


def resolve_binary(package_dir: str, binary: str | None) -> str:
    """Resolve the executable path, defaulting to `.build/debug/<package-basename>`."""
    if binary:
        return binary
    pkg_abs = os.path.abspath(package_dir)
    name = os.path.basename(pkg_abs)
    return os.path.join(pkg_abs, ".build", "debug", name)


def tokenize_keys(text: str) -> list[tuple[str, str | float]]:
    """Split a key script into `('sleep', seconds)` or `('bytes', payload)` actions."""
    actions: list[tuple[str, str | float]] = []
    for token in _TOKEN_RE.split(text):
        if not token:
            continue
        match = re.fullmatch(r"<([a-z0-9.-]+)>", token)
        if match:
            name = match.group(1)
            if name.startswith("sleep"):
                duration = float(name[5:] or "1")
                actions.append(("sleep", duration))
            elif name in KEYS:
                actions.append(("bytes", KEYS[name]))
            else:
                actions.append(("bytes", token))
        else:
            actions.append(("bytes", token))
    return actions


def parse_cpu_seconds(ps_time: str) -> float | None:
    """Parse `ps -o time=` output (`MM:SS.cc` or `HH:MM:SS`) into seconds."""
    out = ps_time.strip()
    if not out:
        return None
    parts = out.split(":")
    seconds = float(parts[-1])
    if len(parts) >= 2:
        seconds += 60 * int(parts[-2])
    if len(parts) >= 3:
        seconds += 3600 * int(parts[-3])
    return seconds


def cpu_seconds(pid: int) -> float | None:
    out = subprocess.run(["ps", "-o", "time=", "-p", str(pid)], capture_output=True, text=True).stdout
    return parse_cpu_seconds(out)


def main(argv: list[str] | None = None) -> int:
    import fcntl
    import struct
    import termios
    import pyte

    args = parse_args(argv)
    cols, rows = (int(x) for x in args.size.split("x"))
    binary = resolve_binary(args.package, args.binary)

    screen = pyte.Screen(cols, rows)
    stream = pyte.ByteStream(screen)

    # pyte has no scrolling regions worth the name: have TUI redraw changed lines instead of scrolling them.
    env = dict(os.environ, TERM="xterm-256color", COLUMNS=str(cols), LINES=str(rows), TUI_SCROLL_OUTPUT="0")
    for item in args.env:
        name, _, value = item.partition("=")
        env[name] = value

    pid, fd = pty.fork()
    if pid == 0:
        fcntl.ioctl(0, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))
        os.execve(binary, [binary] + args.arg, env)
    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))

    total_bytes = 0

    def pump(seconds: float) -> None:
        nonlocal total_bytes
        deadline = time.time() + seconds
        while True:
            remaining = deadline - time.time()
            if remaining <= 0:
                return
            ready, _, _ = select.select([fd], [], [], remaining)
            if fd in ready:
                try:
                    data = os.read(fd, 65536)
                except OSError:
                    return
                if not data:
                    return
                total_bytes += len(data)
                stream.feed(data)

    inks: dict[str, str] = {}

    def mark(cell: object) -> str:
        if getattr(cell, "underscore", False):
            return "~"
        fg = getattr(cell, "fg", "default")
        data = getattr(cell, "data", "")
        if fg == "default" or not data.strip():
            return " "
        return inks.setdefault(fg, chr(ord("a") + len(inks) % 26))

    def show(label: str) -> None:
        print(f"----- {label} -----")
        for y, line in enumerate(screen.display):
            print(line.rstrip())
            if args.styles:
                marks = "".join(mark(screen.buffer[y][x]) for x in range(cols)).rstrip()
                if marks:
                    print(marks)

    def send(text: str) -> None:
        for kind, value in tokenize_keys(text):
            if kind == "sleep":
                pump(float(value))
            else:
                os.write(fd, str(value).encode())
                pump(0.15)

    if args.until:
        started = time.time()
        while time.time() - started < args.wait:
            pump(0.05)
            if any(args.until in line for line in screen.display):
                break
        seen = any(args.until in line for line in screen.display)
        print(f"UNTIL: '{args.until}' {'seen' if seen else 'NOT seen'} after {time.time() - started:.2f} s")
    else:
        pump(args.wait)

    show("start")
    for keys in args.keys:
        send(keys)
        pump(args.settle)
        show(keys)

    if args.idle:
        pump(2)
        before, bytes_before, t0 = cpu_seconds(pid), total_bytes, time.time()
        pump(args.idle)
        after, elapsed = cpu_seconds(pid), time.time() - t0
        if before is not None and after is not None and elapsed > 0:
            pct = 100.0 * (after - before) / elapsed
            print(
                f"IDLE: {after - before:.2f} s CPU over {elapsed:.1f} s = {pct:.2f}% "
                f"of one core; {total_bytes - bytes_before} bytes written"
            )

    if args.styles:
        print("STYLES: " + "  ".join(f"{letter}={ink}" for ink, letter in inks.items()))

    os.write(fd, KEYS["ctrl-q"].encode())
    pump(1)
    if os.waitpid(pid, os.WNOHANG)[0]:
        return 0
    show("after ⌃Q")
    for attempt, sig in enumerate([None, signal.SIGTERM, signal.SIGKILL]):
        if sig is not None:
            print(f"(still running after {'⌃Q' if attempt == 1 else 'SIGTERM'}: sending {sig.name})")
            try:
                os.kill(pid, sig)
            except ProcessLookupError:
                pass
        deadline = time.time() + 3
        while time.time() < deadline:
            done, _ = os.waitpid(pid, os.WNOHANG)
            if done:
                return 0
            pump(0.1)
    os.waitpid(pid, 0)
    return 0


if __name__ == "__main__":
    sys.exit(main())
