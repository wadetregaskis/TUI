#!/usr/bin/env python3
"""VS-16 on an ASCII base, in context: paint and DSR on ONE screen, in ONE run.

Added 2026-12-14 for the owner's question Q-E ("1\\uFE0F without the keycap mark
is treated as 2 cells wide; what should it do?"). `advance_probe.py --only
vs16_ascii_` measures each cluster alone; this card puts three copies on a row
between bars, as `visual_card.py` does, and also asks DSR where the row ENDED,
so a host whose lone-cluster report and in-row landing disagree is caught in
the act. Each cluster is drawn three ways:

  raw      |c|c|c|X                         what a plain `print` sends
  treated  |ECH(2) c CUF(1)| x3, then X     what TUI sends today on a host whose
                                            model says "advances 1" (Apple
                                            Terminal, iTerm2, GNOME Terminal)
  stored   |c|c|c| then CHA(col 12) Y       whether a LATER absolute write lands
                                            where it was sent (Apple Terminal's
                                            stored width)

The ruler row's X is at column 10 and its Y at 12; a row whose X or Y sits
elsewhere shows how many cells each cluster took. Rows run on the alternate
screen, where TUI apps run. Run INSIDE the terminal under test; writes JSON to
$PROBE_OUT and holds the card for $CARD_HOLD seconds (default 240).

Inside tmux (2026-12-14, TMUX-VS16-OPTION) the DSR columns are tmux's grid and
the card is what the client draws of it; the record then also holds tmux's
`variation-selector-always-wide`, which decides how far tmux advances these.
Run it in a dedicated server (`tmux -L name -f conf`) with the option set in
`conf`, attached from the terminal under test, and capture the window before
and after `tmux -L name refresh-client`.
"""
import json, os, subprocess, sys, termios, time, tty

import probe_stamp

ESC = "\x1b"
CLUSTERS = [
    ("warning_vs16", "\u26A0\uFE0F"),   # the known VS-16 pictograph class
    ("one_vs16", "1\uFE0F"),
    ("hash_vs16", "#\uFE0F"),
    ("letter_vs16", "A\uFE0F"),
    ("one_vs15", "1\uFE0E"),
    ("keycap_one", "1\uFE0F\u20E3"),
    ("copyright_vs16", "\u00A9\uFE0F"),
    # A default-emoji pictograph, the contrast: two cells with no selector.
    ("grinning", "\U0001F600"),
]


def cursor_col(fd):
    os.write(fd, b"\x1b[6n")
    buf = b""
    while not buf.endswith(b"R"):
        buf += os.read(fd, 1)
    return int(buf[buf.rfind(b"\x1b[") + 2:-1].split(b";")[1])


def row_text(form, cluster):
    if form == "raw":
        return f"|{cluster}|{cluster}|{cluster}|X"
    if form == "treated":
        cell = f"{ESC}[2X{cluster}{ESC}[1C"
        return f"|{cell}|{cell}|{cell}|X"
    return f"|{cluster}|{cluster}|{cluster}|{ESC}[12GY"


def main():
    out_path = os.environ.get("PROBE_OUT", "vs16_ascii_card.json")
    hold = int(os.environ.get("CARD_HOLD", "240"))
    fd = sys.stdin.fileno()
    old = termios.tcgetattr(fd)
    rows = {}
    try:
        tty.setraw(fd)
        os.write(1, b"\x1b[?1049h\x1b[2J\x1b[H")
        provenance = probe_stamp.stamp(fd, "vs16_ascii_card.py", True)
        os.write(1, b"\x1b[2J\x1b[H")
        lines = [("ruler", "raw", "|12|12|12|X"), ("ruler", "stored", f"|12|12|12|{ESC}[12GY")]
        lines += [(name, form, row_text(form, cluster))
                  for name, cluster in CLUSTERS for form in ("raw", "treated", "stored")]
        os.write(1, b"0123456789012345678901234567890\r\n")
        for name, form, text in lines:
            os.write(1, text.encode())
            end = cursor_col(fd)
            rows[f"{name}.{form}"] = end
            os.write(1, f"{ESC}[20G{name} {form} end={end}\r\n".encode())
        os.write(1, f"END-OF-CARD (holds {hold}s)".encode())
        time.sleep(hold)
        os.write(1, b"\x1b[?1049l")
    finally:
        termios.tcsetattr(fd, termios.TCSADRAIN, old)
    record = {"stamp": provenance, "row_end_columns": rows}
    if os.environ.get("TMUX"):
        # Inside tmux the advance of a cluster with U+FE0F is this server
        # option's (3.6 and later; see the survey's "tmux and U+FE0F").
        option = subprocess.run(["tmux", "show-options", "-sv", "variation-selector-always-wide"],
                                capture_output=True, text=True)
        record["tmux_variation_selector_always_wide"] = option.stdout.strip() or None
    with open(out_path, "w") as handle:
        json.dump(record, handle, indent=1, sort_keys=True)


if __name__ == "__main__":
    main()
