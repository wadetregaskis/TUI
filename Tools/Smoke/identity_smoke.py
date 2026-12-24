#!/usr/bin/env python3
"""Drive a TUI app under a PTY that impersonates a known terminal, and check
that the app identifies it — or correctly declines to.

Why a PTY and not a unit test: the unit tests cover the parse
(`TerminalIdentityQueryTests`) and the verdict (`TerminalHostAnswerTests`), but
not the WIRING, and the wiring is the fragile part. `FrameDiffWriter` reads the
host as its init default and keeps it — which means the startup query has to run
before the render loop is constructed. Nothing in the type system enforces that
ordering. This does: it runs the real binary with no `TERM_PROGRAM` (the ssh
case), or with another terminal's (one started from its shell), answers as a
chosen terminal would, and looks at the bytes that come out.

The check is the cursor compensation around 🖥️ (U+1F5A5 U+FE0F), which Apple
Terminal paints two cells wide while advancing one: the row must carry a CUF
(`ESC[1C`) after the glyph on Apple Terminal and must NOT on anything else —
absent explicit evidence a terminal is assumed to render correctly, so a
compensation applied to an unidentified host is a bug, not a safe default.

Usage:
  identity_smoke.py <binary> [--host apple|apple-key|apple-tmux|ghostty|ghostty-apple|kitty-apple|silent|silent-apple|all] [--bound 60]

Each run reads until frame one is up (the header glyph and the bytes after
it), at most --bound seconds, then quits the app, reading until it is gone.

Exit 0 if every host behaves as expected, 1 otherwise.
"""
import argparse
import os
import pty
import re
import sys

import pty_harness

# What each impersonated terminal answers, whether TUI should then compensate,
# and the variables it inherited. Apple Terminal's replies are measured (455.1 / macOS 15.7, through
# ssh, identity_probe.py); Ghostty's DA strings were read from its shipped
# binary and its XTVERSION from Documentation/Terminals/Terminal compatibility survey.md.
HOSTS = {
    "apple": (
        {b"\x1b[c": b"\x1b[?1;2c", b"\x1b[>c": b"\x1b[>1;95;0c"},
        True,
        {},
    ),
    "ghostty": (
        {
            b"\x1b[c": b"\x1b[?62;22c",
            b"\x1b[>c": b"\x1b[>1;10;0c",
            b"\x1b[>0q": b"\x1bP>|ghostty 1.3.1\x1b\\",
        },
        False,
        {},
    ),
    # Started from another terminal's shell, whose variables it inherited: the
    # answer beats them.
    "ghostty-apple": (
        {
            b"\x1b[c": b"\x1b[?62;22c",
            b"\x1b[>c": b"\x1b[>1;10;0c",
            b"\x1b[>0q": b"\x1bP>|ghostty 1.3.1\x1b\\",
        },
        False,
        {"TERM_PROGRAM": "Apple_Terminal"},
    ),
    "kitty-apple": (
        {
            b"\x1b[c": b"\x1b[?62;52;c",
            b"\x1b[>c": b"\x1b[>1;4000;49c",
            b"\x1b[>0q": b"\x1bP>|kitty(0.49.1)\x1b\\",
        },
        False,
        {"TERM_PROGRAM": "Apple_Terminal", "TERM": "xterm-kitty", "KITTY_WINDOW_ID": "1"},
    ),
    "apple-tmux": (
        {b"\x1b[c": b"\x1b[?1;2c", b"\x1b[>c": b"\x1b[>1;95;0c"},
        True,
        {"TERM_PROGRAM": "Apple_Terminal", "TMUX": "/nonexistent/tui-identity-smoke,1,0", "TMUX_PANE": "%0"},
    ),
    # Apple Terminal with Shift-F3 pressed during the exchange. xterm spells
    # a modified F3 `CSI 1;2 R`, the same shape as a cursor-position report,
    # so while the exchange was fenced by `CSI 6n` this key ended the read
    # before DA2 arrived: the terminal went unidentified and uncompensated,
    # and the key was lost. Fenced by `CSI 5n` (answered `CSI 0 n`, which no
    # key sends), the read passes over it.
    "apple-key": (
        {b"\x1b[c": b"\x1b[?1;2c\x1b[1;2R", b"\x1b[>c": b"\x1b[>1;95;0c"},
        True,
        {},
    ),
    # Answers the DSR fence and nothing else: a terminal we cannot name, which
    # must be left alone.
    "silent": ({}, False, {}),
    # And in a terminal its variable names, which nothing contradicts.
    "silent-apple": ({}, True, {"TERM_PROGRAM": "Apple_Terminal"}),
}

# NOT covered here, deliberately: Ghostty identified by TERM=xterm-ghostty.
#
# This harness's oracle is "did a CUF appear after the header glyph", and
# Example's first screen contains nothing Ghostty compensates — checked by
# scanning that screen for any character whose ghosttyCursorAdvance differs
# from its terminalWidth, and finding none. Its header emoji is a VS-16
# cluster, which Ghostty advances correctly, so an identified Ghostty and an
# unidentified terminal emit byte-identical output there and a case for it
# would pass whether or not the signal worked.
#
# The termtype path is covered by TerminalHostIdentificationTests (resolver and
# detectors) and was verified end-to-end in a real Ghostty with the environment
# scrubbed to what an ssh hop leaves. It also does not need this harness's
# specific guarantee: what makes the DA path fragile is ordering — the query
# must run before RenderLoop is built — and TERM is read from the environment at
# the same moment as TERM_PROGRAM, with no query involved.

STRIPPED = (
    "TERM_PROGRAM", "TERM_PROGRAM_VERSION", "LC_TERMINAL", "LC_TERMINAL_VERSION",
    "TMUX", "TMUX_PANE", "TUI_TERM_PROGRAM",
)

GLYPH = "\U0001F5A5"          # 🖥 — the Example header's emoji, VS-16 in the app
CUF = "\x1b[1C"
GLYPH_BYTES = GLYPH.encode()


def run(binary, replies, inherited, bound, config_dir):
    """Run `binary` with the variables `inherited`, under a PTY answering
    `replies`, until frame one is up, for at most `bound` seconds; return
    everything it wrote, and the wait."""
    pid, fd = pty.fork()
    if pid == 0:
        try:
            for key in STRIPPED:
                os.environ.pop(key, None)
            os.environ["TERM"] = "xterm-256color"
            os.environ.update(inherited)
            # Never the real preferences.
            os.environ["TUI_CONFIG_DIR"] = config_dir
            os.execv(binary, [binary])
        except Exception:
            pass
        os._exit(127)  # exec failed: end here, never in this script's code or its cleanup

    out = b""
    pending = b""

    def pump(seconds):
        """Reads and answers for up to `seconds`; False once the PTY is closed."""
        nonlocal out, pending
        data = pty_harness.read_some(fd, seconds)
        if data is None:
            return False
        out += data
        pending += data
        while True:
            match = re.search(rb"\x1b\[[?>=]?[0-9;]*[a-zA-Z@]", pending)
            if not match:
                break
            sequence = match.group(0)
            pending = pending[match.end():]
            if sequence in replies:
                os.write(fd, replies[sequence])
            elif sequence == b"\x1b[5n":
                os.write(fd, b"\x1b[0n")       # the fence every terminal answers
            elif sequence == b"\x1b[6n":
                os.write(fd, b"\x1b[2;3R")     # a cursor report, off row 1 (a key's shape there): a narrow ambiguous-width answer
        return True

    # The edge: the header glyph, and the bytes after it that say whether it
    # was compensated. Not a window from the launch, which a loaded machine
    # spent before frame one (see pty_harness).
    def drawn():
        at = out.find(GLYPH_BYTES)
        return at >= 0 and len(out) - at >= len(GLYPH_BYTES) + 16

    waited = pty_harness.wait_until(drawn, pump, bound)
    os.write(fd, b"\x11")  # ⌃Q
    pty_harness.end(pid, fd, grace=2.0)
    return out.decode("utf8", "replace"), waited


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("binary")
    parser.add_argument("--host", default="all", choices=[*HOSTS, "all"])
    # How long frame one may take before the run is called inconclusive.
    parser.add_argument("--bound", type=float, default=pty_harness.BOUND)
    args = parser.parse_args()

    config_dir = os.path.join(os.environ.get("TMPDIR", "/tmp"), "tui-identity-smoke")
    hosts = list(HOSTS) if args.host == "all" else [args.host]
    failures = 0
    for host in hosts:
        replies, should_compensate, inherited = HOSTS[host]
        text, waited = run(args.binary, replies, inherited, args.bound, config_dir)
        at = text.find(GLYPH)
        if at < 0:
            print(f"{host:<13} INCONCLUSIVE — the app never drew {GLYPH} ({waited}, {len(text)} characters read)")
            failures += 1
            continue
        compensated = CUF in text[at:at + 12]
        ok = compensated == should_compensate
        failures += not ok
        print(
            f"{host:<13} {'ok  ' if ok else 'FAIL'} "
            f"compensation {'present' if compensated else 'absent'}, "
            f"expected {'present' if should_compensate else 'absent'}")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
