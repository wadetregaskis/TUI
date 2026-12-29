#!/usr/bin/env python3
"""Whether a picture sent to a Sixel host as strips, each an image of its own, looks like the same picture sent whole.

TUI would send only the strips a change is in. That is right only where strips meet with no gap, overlap or change of
colour, and where one drawn again over the last leaves its neighbours alone. Each strip numbers its colours from 0, as
TUI's do, so the same register means another colour in the next one.

The card draws, each beside the picture whole:

  * the strips from the top down, and from the bottom up;
  * a strip in the middle drawn again, changed, beside the changed picture whole;
  * all of it for a picture of few colours, and for one with as many colours a strip as TUI may send.

It also asks the host for its colour registers (XTSMGRAPHICS), its device attributes and its cell in pixels.

  python3 sixel_strip_probe.py drive --terminal wezterm --scratch DIR --out data/x.json

The window, the handshake and the record are `row_bytes_probe.py`'s.
"""
import fcntl
import os
import re
import struct
import sys
import termios

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import row_bytes_probe as rows_probe  # noqa: E402
import scroll_region_probe as shared  # noqa: E402

COLUMNS, ROWS, STRIP_ROWS = 12, 8, 4
LEFT = [2, 16, 30, 44, 58]
TOP = {"few colours": 4, "256 colours a strip": 13}
PLACES = ["whole", "top down", "bottom up", "changed, whole", "changed strip drawn again"]


def few(x, y, width, height, changed):
    """A slope of 40 colours that runs on over the strips' edge, with a line of ink along it."""
    if (x + y) % 17 == 0:
        return (248, 248, 248)
    step = (x * 5 // width) + 5 * (y * 8 // height)
    return (step * 6, 80 if not changed else 200, 248 - step * 6)


def many(x, y, width, height, changed):
    """256 colours a strip, each on the grid of 32 a channel that TUI's encoder keeps exact."""
    colour = (x * 16 // width) + 16 * ((y * 32 // height) % 16)
    return ((colour % 32) * 8, (colour // 32) * 32, 40 if not changed else 200)


def sixel(picture, width, height, first, last, changed):
    """Rows `first..<last` of pixels as TUI's encoder writes them: P2 is 1, colours from register 0, runs counted."""
    registers, bands = {}, []
    for top in range(first, last, 6):
        bits = {}
        for y in range(top, min(top + 6, last)):
            for x in range(width):
                register = registers.setdefault(picture(x, y, width, height, changed), len(registers))
                bits.setdefault(register, [0] * width)[x] |= 1 << (y - top)
        runs = []
        for register in sorted(bits):
            text, row, x = f"#{register}", bits[register], 0
            while x < width:
                end = x
                while end < width and row[end] == row[x]:
                    end += 1
                glyph = chr(63 + row[x])
                text += f"!{end - x}{glyph}" if end - x > 3 else glyph * (end - x)
                x = end
            runs.append(text)
        bands.append("$".join(runs))
    percent = lambda value: (value * 100 + 127) // 255  # noqa: E731
    colours = "".join(f"#{r};2;{percent(c[0])};{percent(c[1])};{percent(c[2])}" for c, r in registers.items())
    return f"\x1bP0;1;0q\"1;1;{width};{last - first}{colours}{'-'.join(bands)}\x1b\\", len(registers)


class StripCard(shared.Card):
    def run(self):
        cols, rows = os.get_terminal_size()
        out = lambda text: self.out.write(text.encode())  # noqa: E731
        attributes = self.ask("\x1b[c", rb"\x1b\[\?[\d;]*c", 1.5)
        registers = self.ask("\x1b[?1;1;0S", rb"\x1b\[\?1;[\d;]*S", 1.0)
        cell = self.ask("\x1b[16t", rb"\x1b\[6;\d+;\d+t", 1.0)
        found = re.search(rb"6;(\d+);(\d+)t", cell or b"")
        size = struct.unpack("HHHH", fcntl.ioctl(self.fd, termios.TIOCGWINSZ, b"\0" * 8))
        high, wide = (int(found.group(1)), int(found.group(2))) if found else (size[3] // rows, size[2] // cols)
        grid = shared.baseline_grid(cols, rows)
        for row in range(2, rows - 1):
            grid[row] = ["black"] * cols
        shared.paint(self.out, grid)
        width, height, strip = COLUMNS * wide, ROWS * high, STRIP_ROWS * high
        most = {}
        for name, picture in (("few colours", few), ("256 colours a strip", many)):
            whole = [sixel(picture, width, height, 0, height, changed) for changed in (False, True)]
            parts = [[sixel(picture, width, height, first, first + strip, changed) for first in range(0, height, strip)]
                     for changed in (False, True)]
            most[name] = {"whole": whole[0][1], "a strip": max(count for _, count in parts[0])}

            def draw(place, index, data):
                out(f"\x1b[{TOP[name] + index * STRIP_ROWS};{LEFT[PLACES.index(place)]}H{data[0]}")

            draw("whole", 0, whole[0])
            draw("changed, whole", 0, whole[1])
            order = list(range(len(parts[0])))
            for index in order:
                draw("top down", index, parts[0][index])
                draw("changed strip drawn again", index, parts[1][index] if index else parts[0][index])
            draw("changed strip drawn again", 0, parts[1][0])
            for index in reversed(order):
                draw("bottom up", index, parts[0][index])
        text = lambda reply: reply.decode(errors="replace").replace("\x1b", "ESC") if reply else None  # noqa: E731
        self.say({"cols": cols, "rows": rows, "cursors": {}, "size": [cols, rows], "cell pixels": [wide, high],
                  "asked": {"device attributes": text(attributes), "colour registers": text(registers), "cell": text(cell),
                            "window pixels": size[2:]}, "colours": most,
                  "term_program": os.environ.get("TERM_PROGRAM"), "version": os.environ.get("TERM_PROGRAM_VERSION"),
                  "tty": os.ttyname(self.fd)})


def judge(same, state):
    """How each picture differs from the one it should match: in how many pixels, and by how much at most."""
    left, top, cell_w, cell_h = same.box

    def shot(name, place):
        x, y = left + (LEFT[PLACES.index(place)] - 1) * cell_w, top + (TOP[name] - 1) * cell_h
        # A cell of field all round, to see anything drawn outside.
        return same.image.crop((round(x - cell_w), round(y - cell_h / 2), round(x + (COLUMNS + 1) * cell_w),
                                round(y + (ROWS + 0.5) * cell_h)))

    from PIL import ImageChops
    verdicts = {"asked": state["asked"], "cell pixels": state["cell pixels"], "colours": state["colours"]}
    for name in TOP:
        pairs = {"top down": "whole", "bottom up": "whole", "changed strip drawn again": "changed, whole"}
        for place, against in pairs.items():
            a, b = shot(name, place), shot(name, against)
            difference = ImageChops.difference(a, b.resize(a.size) if a.size != b.size else b).convert("L")
            rows = sorted({i // a.size[0] for i, value in enumerate(difference.getdata()) if value > 2})
            verdicts[f"{name}: {place}"] = {
                "pixels that differ": sum(1 for value in difference.getdata() if value > 2),
                "at most by": difference.getextrema()[1], "rows of pixels": [rows[0], rows[-1]] if rows else None}
        seen = shot(name, "whole").getcolors(1 << 24)
        verdicts[f"{name}: colours seen in the whole one"] = len(seen)
    return verdicts


if __name__ == "__main__":
    rows_probe.main(card_class=StripCard, judging=judge, script=os.path.abspath(__file__), description=__doc__)
