#!/usr/bin/env python3
"""Whether a host honours three spellings TUI's writer can shorten a row with.

  * **Moving along a row** with `CSI C` and `CSI n C` from where a span ended, where an absolute move would do.
  * **Turning an attribute off** with SGR 22 to 29, where a reset and the colours again would do.
  * **Erasing a line** with a background set (`CSI 2K`), where the padding spelt out would do.

Each is written both ways, in rows or cells beside each other, and the two compared: on a window's own pixels where
the host has a window, and in tmux's own grid (`capture-pane -e`) for tmux, and for GNU screen run inside tmux. The
moves are also read back with DSR (`CSI 6n`).

  python3 row_bytes_probe.py drive --terminal ghostty --scratch DIR --out data/x.json
  python3 row_bytes_probe.py keeper --keeper tmux --out data/y.json        # no window; or --keeper screen

`drive` launches the terminal as `scroll_region_probe.py` does, whose card reading it shares.
"""
import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import termios
import time
import tty

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import scroll_region_probe as shared  # noqa: E402

INK, FIELD = "\x1b[38;5;231m", "\x1b[48;5;18m"
COLOURS = "38;5;231;48;5;18"
# name, on, off, what stays on after it
ATTRIBUTES = [
    ("bold off (22)", "1", "22", ""), ("faint off (22)", "2", "22", ""),
    ("bold and faint, bold kept (22;1)", "1;2", "22;1", "1"), ("bold and faint, faint kept (22;2)", "1;2", "22;2", "2"),
    ("italic off (23)", "3", "23", ""), ("underline off (24)", "4", "24", ""), ("blink off (25)", "5", "25", ""),
    ("reverse off (27)", "7", "27", ""), ("conceal off (28)", "8", "28", ""), ("strike off (29)", "9", "29", ""),
]
FIRST_ATTRIBUTE_ROW = 3
MOVES_ROW = 15  # three pairs of rows from here
ERASE_ROW = 22
# The columns of an attribute's three samples: on, off by its code, and off by a reset.
ON, OFF, RESET = 14, 20, 26
SPANS = {
    "one-cell gaps (CSI C)": [(12, "ab"), (15, "c"), (17, "def"), (21, "g")],
    "many-cell gaps (CSI n C)": [(12, "ab"), (20, "c"), (33, "defg"), (47, "h")],
    "wide clusters and emoji before the move": [(12, "漢字"), (18, "x"), (21, "é"), (24, "🌳"), (30, "end")],
}
WIDTHS = {"漢": 2, "字": 2, "🌳": 2}


def width(text):
    return sum(WIDTHS.get(c, 1) for c in text)


class RowCard(shared.Card):
    def run(self):
        cols, rows = os.get_terminal_size()
        out = self.out.write
        grid = shared.baseline_grid(cols, rows)
        for row in range(2, rows - 1):
            grid[row] = ["black"] * cols
        shared.paint(self.out, grid)
        for index, (_, on, off, kept) in enumerate(ATTRIBUTES):
            row = FIRST_ATTRIBUTE_ROW + index
            kept = (";" + kept) if kept else ""
            out(f"\x1b[{row};{ON}H\x1b[0;{COLOURS};{on}mHg \x1b[{row};{OFF}H\x1b[0;{COLOURS};{on}m\x1b[{off}mHg "
                f"\x1b[{row};{RESET}H\x1b[0;{COLOURS}{kept}mHg \x1b[0m".encode())
        cursors = {}
        for index, (name, spans) in enumerate(SPANS.items()):
            row = MOVES_ROW + 2 * index
            for relative in (False, True):
                at = None
                for column, text in spans:
                    if relative and at is not None:
                        gap = column - at
                        out(("\x1b[C" if gap == 1 else f"\x1b[{gap}C").encode())
                    else:
                        out(f"\x1b[{row + relative};{column}H".encode())
                    out(f"\x1b[0;{COLOURS}m{text}".encode())
                    at = column + width(text)
                out(b"\x1b[0m")
                cursors[f"{name}, {'relative' if relative else 'absolute'}"] = self.cursor()
        # Past the margin: it stops there, on its own row.
        out(f"\x1b[{MOVES_ROW};{cols - 4}H\x1b[99C".encode())
        cursors["past the margin"] = self.cursor()
        out(f"\x1b[{ERASE_ROW};1H\x1b[0m{FIELD}\x1b[2Kab\x1b[0m\x1b[{ERASE_ROW + 1};1H{FIELD}ab{' ' * (cols - 2)}\x1b[0m".encode())
        for row in (MOVES_ROW, ERASE_ROW):
            out(f"\x1b[{row};1H".encode())
        self.say({"cols": cols, "rows": rows, "cursors": cursors, "size": [cols, rows],
                  "term_program": os.environ.get("TERM_PROGRAM"), "version": os.environ.get("TERM_PROGRAM_VERSION"),
                  "tty": os.ttyname(self.fd)})


def card(args, card_class):
    fd = sys.stdin.fileno()
    saved = termios.tcgetattr(fd)
    tty.setraw(fd)
    sys.stdout.buffer.write(b"\x1b[?1049h\x1b[?25l")
    sys.stdout.buffer.flush()
    try:
        card_class(args.handshake).run()
    finally:
        sys.stdout.buffer.write(b"\x1b[0m\x1b[?25h\x1b[?1049l")
        sys.stdout.buffer.flush()
        termios.tcsetattr(fd, termios.TCSADRAIN, saved)


def judge(same, state):
    """The verdicts, from `same(row, column, row, column, cells)`: whether two runs of cells look the same."""
    verdicts, cursors, cols = {}, state["cursors"], state["cols"]
    for index, (name, *_) in enumerate(ATTRIBUTES):
        row = FIRST_ATTRIBUTE_ROW + index
        off_is_reset = same(row, OFF, row, RESET, 3)
        shows = not same(row, ON, row, RESET, 3)
        verdicts[name] = ("honoured" if shows else "same as a reset, but the attribute doesn't show here") \
            if off_is_reset else "NOT honoured"
    for index, name in enumerate(SPANS):
        row = MOVES_ROW + 2 * index
        absolute, relative = (cursors.get(f"{name}, {kind}") for kind in ("absolute", "relative"))
        lands = bool(absolute and relative and absolute[1] == relative[1] and relative[0] == row + 1)
        verdicts[f"moves: {name}"] = {"cells the same": same(row, 11, row + 1, 11, 45), "cursor the same": lands}
    margin = cursors.get("past the margin")
    verdicts["moves: past the margin"] = bool(margin) and tuple(margin) == (MOVES_ROW, cols)
    verdicts["erase with a background (CSI 2K)"] = same(ERASE_ROW, 1, ERASE_ROW + 1, 1, cols)
    return verdicts


def wait_for_card(hand, timeout):
    path = os.path.join(hand, "state.json")
    deadline = time.monotonic() + timeout
    while not os.path.exists(path):
        if time.monotonic() > deadline:
            sys.exit("the card never drew: " + open(os.path.join(hand, "stderr.txt")).read())
        time.sleep(0.05)
    with open(path) as handle:
        return json.load(handle)


def report(record, out):
    print(json.dumps(record, indent=1, ensure_ascii=False))
    if out:
        with open(out, "w") as handle:
            json.dump(record, handle, indent=1, ensure_ascii=False)
            handle.write("\n")


def fresh(scratch, name):
    hand = os.path.join(scratch, name)
    shutil.rmtree(hand, ignore_errors=True)
    os.makedirs(hand)
    return hand


def drive(args, judging, script):
    from PIL import Image, ImageChops, ImageStat
    hand = fresh(args.scratch, f"hand-{args.terminal}")
    # Copied out, as a sandboxed host may not read the checkout.
    here = os.path.dirname(os.path.abspath(__file__))
    for name in {os.path.basename(script), "row_bytes_probe.py", "scroll_region_probe.py", "probe_stamp.py"}:
        shutil.copy(os.path.join(here, name), args.scratch)
    probe = os.path.join(args.scratch, os.path.basename(script))
    shared.launch(args.terminal, args.scratch, f"exec /usr/bin/python3 {probe} card --handshake {hand} 2> {hand}/stderr.txt")
    state = wait_for_card(hand, args.timeout)
    shot = os.path.join(hand, "shot.png")
    time.sleep(0.5)
    shared.capture(shot)
    open(os.path.join(hand, "ack-0"), "w").close()
    image = Image.open(shot).convert("RGB")
    box = shared.locate(image, state["cols"], state["rows"])
    if not box:
        sys.exit(f"the card isn't on screen: {shot}")
    left, top, cell_w, cell_h = box

    def cells(row, column, count):
        x, y = left + (column - 1) * cell_w, top + (row - 1) * cell_h
        return image.crop((round(x), round(y) + 1, round(x + count * cell_w), round(y + cell_h) - 1))

    def same(row_a, column_a, row_b, column_b, count):
        a, b = cells(row_a, column_a, count), cells(row_b, column_b, count)
        if a.size != b.size:
            b = b.resize(a.size)
        return max(ImageStat.Stat(ImageChops.difference(a, b)).mean) < 0.5

    same.image, same.box = image, box  # for a card that compares pictures

    report({"terminal": args.terminal, "program": state["term_program"], "version": state["version"],
            "date": time.strftime("%Y-%m-%d"), "size": state["size"], "cell": [cell_w, cell_h],
            "verdicts": judging(same, state), "cursors": state["cursors"]},
           args.out)


def styled_rows(line):
    """The rows of what `capture-pane -e` prints, which carries a style on from one to the next: each cell its text and
    its style, as a set of what is on."""
    rows, cells, on, ink, field, index = [], [], set(), None, None, 0
    pairs = {22: (1, 2), 23: (3,), 24: (4,), 25: (5,), 27: (7,), 28: (8,), 29: (9,)}
    while index < len(line):
        found = re.match(r"\x1b\[([0-9;:]*)m", line[index:])
        if found:
            codes = [int(c or 0) for c in found.group(1).replace(":", ";").split(";")]
            while codes:
                code = codes.pop(0)
                if code == 0:
                    on, ink, field = set(), None, None
                elif code in (38, 48):
                    count = 2 if codes[0] == 5 else 4
                    colour, codes = tuple(codes[:count]), codes[count:]
                    if code == 38:
                        ink = colour
                    else:
                        field = colour
                elif code in (39, 49):
                    ink, field = (None, field) if code == 39 else (ink, None)
                elif code in pairs:
                    on = on - set(pairs[code])
                elif code < 10:
                    on = on | {code}
                elif 30 <= code < 38 or 90 <= code < 98:
                    ink = (code,)
                elif 40 <= code < 48 or 100 <= code < 108:
                    field = (code,)
            index += found.end()
            continue
        found = re.match(r"\x1b[()][A-Z0-9]|\x0e|\x0f|\x1b\][^\x07\x1b]*(\x07|\x1b\\)", line[index:])
        if found:
            index += found.end()
            continue
        if line[index] == "\n":
            rows, cells, index = rows + [cells], [], index + 1
            continue
        cell = (line[index], frozenset(on), ink, field)
        cells += [cell] * WIDTHS.get(line[index], 1)
        index += 1
    return rows + [cells]


def keeper(args, judging, script):
    """tmux's own grid, and GNU screen's as it draws it into tmux: no window."""
    hand = fresh(args.scratch, f"hand-{args.keeper}")
    socket = f"row-bytes-{os.getpid()}"
    environment = {k: v for k, v in os.environ.items() if not k.startswith("TMUX")}

    def tmux(*command):
        return subprocess.run([args.tmux, "-L", socket, "-f", "/dev/null", *command], env=environment, check=True,
                              capture_output=True, text=True).stdout

    inner = f"exec {sys.executable} {script} card --handshake {hand} 2> {hand}/stderr.txt"
    if args.keeper == "screen":
        rc = os.path.join(hand, "screenrc")
        with open(rc, "w") as handle:
            handle.write("startup_message off\ndefutf8 on\naltscreen on\nterm screen-256color\n" + args.screenrc)
        inner = f"TERM=tmux-256color exec {args.screen} -U -c {rc} -m sh -c '{inner}'"
    try:
        tmux("new-session", "-d", "-x", "100", "-y", "30", "sh", "-c", inner)
        state = wait_for_card(hand, args.timeout)
        time.sleep(0.5)
        lines = styled_rows(tmux("capture-pane", "-p", "-e", "-N"))
        blank = (" ", frozenset(), None, None)

        def same(row_a, column_a, row_b, column_b, count):
            def run(row, column):
                line = lines[row - 1] + [blank] * 100
                # What a cell looks like: an attribute that needs ink says nothing of a space.
                return [(text, style if text != " " else style & {4, 7, 9}, ink if text != " " else None, field)
                        for text, style, ink, field in line[column - 1:column - 1 + count]]
            return run(row_a, column_a) == run(row_b, column_b)

        verdicts = judging(same if judging is judge else None, state)
        open(os.path.join(hand, "ack-0"), "w").close()
    finally:
        subprocess.run([args.tmux, "-L", socket, "kill-server"], env=environment, capture_output=True)
    binary = args.tmux if args.keeper == "tmux" else args.screen
    version = subprocess.run([binary, "-V" if args.keeper == "tmux" else "-v"], capture_output=True, text=True).stdout.strip()
    report({"terminal": args.keeper, "version": version, "settings": args.screenrc or None, "date": time.strftime("%Y-%m-%d"),
            "size": state["size"], "verdicts": verdicts, "cursors": state["cursors"]}, args.out)


def main(card_class=RowCard, judging=judge, script=os.path.abspath(__file__), description=__doc__):
    parser = argparse.ArgumentParser(description=description, formatter_class=argparse.RawDescriptionHelpFormatter)
    modes = parser.add_subparsers(dest="mode", required=True)
    c = modes.add_parser("card")
    c.add_argument("--handshake", required=True)
    d = modes.add_parser("drive")
    d.add_argument("--terminal", required=True, choices=sorted(shared.APPS))
    k = modes.add_parser("keeper")
    k.add_argument("--keeper", required=True, choices=["tmux", "screen"])
    k.add_argument("--tmux", default="tmux")
    k.add_argument("--screen", default="/usr/bin/screen")
    k.add_argument("--screenrc", default="", help="more lines for screen's settings, such as 'defbce on'")
    for mode in (d, k):
        mode.add_argument("--scratch", required=True)
        mode.add_argument("--out")
        mode.add_argument("--timeout", type=float, default=30)
    args = parser.parse_args()
    if args.mode == "card":
        card(args, card_class)
    else:
        {"drive": drive, "keeper": keeper}[args.mode](args, judging, script)


if __name__ == "__main__":
    main()
