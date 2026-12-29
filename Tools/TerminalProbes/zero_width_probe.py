#!/usr/bin/env python3
"""What a host does with a character that stands alone and claims no cell: a zero-width space, a byte-order mark, a
bidi mark.

  * How far each moves the cursor, by itself and between two letters.
  * Whether a row as wide as the window, by TUI's count, that holds one wraps: in the middle of the screen, and on the
    last row, where a wrap scrolls everything. With autowrap on, as TUI leaves it on Apple's Terminal, and off.
  * Whether the host reorders right-to-left text, and whether U+200E stops it: read from the window's pixels, so not
    for tmux or GNU screen.

  python3 zero_width_probe.py drive --terminal apple --scratch DIR --out data/x.json
  python3 zero_width_probe.py keeper --keeper tmux --scratch DIR --out data/y.json

The window, the handshake and the keepers are `row_bytes_probe.py`'s.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import row_bytes_probe as rows_probe  # noqa: E402
import scroll_region_probe as shared  # noqa: E402

CHARACTERS = {
    "U+200B zero-width space": "\u200b", "U+FEFF byte-order mark": "\ufeff", "U+200E left-to-right mark": "\u200e",
    "U+200F right-to-left mark": "\u200f", "U+061C Arabic letter mark": "\u061c", "U+2060 word joiner": "\u2060",
    "U+200C non-joiner": "\u200c", "U+200D joiner": "\u200d", "U+2066 isolate": "\u2066", "U+2069 end of isolate": "\u2069",
    "U+180E Mongolian vowel separator": "\u180e",
}
ALEF, BET = "\u05d0", "\u05d1"
MIDDLE = 12
# Rows read as pixels, the letters in the first two cells.
ORDER = {"alef alone": 3, "a pair": 4, "a pair with U+200E after each": 5}


class ZeroWidthCard(shared.Card):
    def run(self):
        cols, rows = os.get_terminal_size()
        out = lambda text: self.out.write(text.encode())  # noqa: E731
        found = {}
        for name, character in CHARACTERS.items():
            advances = []
            for text, claim in ((character, 0), ("a" + character + "b", 2)):
                out(f"\x1b[{MIDDLE};1H\x1b[2K{text}")
                advances.append((self.cursor() or (0, 0))[1] - 1 - claim)
            wraps = {}
            for row, where in ((MIDDLE, "mid-screen"), (rows, "last row")):
                for autowrap in (True, False):
                    ends = []
                    # Beside a row of letters alone, as hosts differ in where they say a full row leaves the cursor.
                    for text in ("a" * cols, f"a{character}{'b' * (cols - 1)}"):
                        out(f"\x1b[?7{'h' if autowrap else 'l'}\x1b[{row};1H\x1b[2K{text}")
                        ends.append(self.cursor())
                    wraps[f"{where}, autowrap {'on' if autowrap else 'off'}"] = \
                        None if None in ends else "stays" if ends[0] == ends[1] else "wraps"
            out("\x1b[?7h")
            found[name] = {"cells beyond the claim, alone": advances[0], "between letters": advances[1], "a full row": wraps}
        grid = shared.baseline_grid(cols, rows)
        for row in range(1, rows - 1):
            grid[row] = ["black"] * cols
        shared.paint(self.out, grid)
        ink = "\x1b[38;5;231;48;5;16m"
        for name, text in {"alef alone": ALEF, "a pair": ALEF + BET,
                           "a pair with U+200E after each": f"{ALEF}\u200e{BET}\u200e"}.items():
            out(f"\x1b[{ORDER[name]};1H{ink}{text}\x1b[0m")
        self.say({"cols": cols, "rows": rows, "cursors": {}, "found": found, "size": [cols, rows],
                  "term_program": os.environ.get("TERM_PROGRAM"), "version": os.environ.get("TERM_PROGRAM_VERSION"),
                  "tty": os.ttyname(self.fd)})


def judge(same, state):
    """The verdicts: `same` compares cells, or is `None` where there are no pixels to read."""
    verdicts = {"characters": state["found"]}
    if same:
        def first_is_alef(name):
            return same(ORDER[name], 1, ORDER["alef alone"], 1, 1)
        verdicts["reorders a right-to-left pair"] = not first_is_alef("a pair")
        verdicts["reorders a pair with U+200E after each"] = not first_is_alef("a pair with U+200E after each")
    return verdicts


if __name__ == "__main__":
    rows_probe.main(card_class=ZeroWidthCard, judging=judge, script=os.path.abspath(__file__), description=__doc__)
