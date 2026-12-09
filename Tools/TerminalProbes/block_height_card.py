#!/usr/bin/env python3
"""Prints a card of Block Elements, each glyph's ink red on a blue field, so a
screenshot shows where the ink stops within its line; or, given a screenshot of
that card, reads the ink's rows off it.

A cell of one colour, a space on its field, fills its whole line. A block glyph
fills it only where the terminal draws the glyph as a shape of its own; drawn
from the font, the ink spans the font's height, which may be less than the
line's. Where it is, an area chart or a gradient built of quadrants and fields
steps up and down at every glyph cell. What TUI does about it:
`TerminalHost.blockElementsFillTheLine` and `CanvasGrain.inCells(of:)`.

## The measurement

    block_height_card.py [SECONDS]        # print the card, hold the window
    block_height_card.py --read PNG       # read a screenshot of it

Run the card from a `.command` file outside ~/Documents (`open -a Terminal
x.command`), find the window's id (CGWindowListCopyWindowInfo), and capture it
with `screencapture -x -o -l ID card.png`. `--read` finds the card's rows by
their colours and prints, for each glyph, the first and last row of red ink
and of the line (blue or red), in the screenshot's pixels.

Rows: the eighths `▁▂▃▄▅▆▇█`, then the quadrants and halves `▖▗▘▝▄▀▌▐▙▛`, each in
double width (DECDWL) beside a red field cell for the line's own extent.
256 colours, which every host here paints.
"""
import sys
import time

INK = "\x1b[38;5;160m\x1b[48;5;21m"
FIELD = "\x1b[48;5;160m"
RESET = "\x1b[0m"
ROWS = ["▁▂▃▄▅▆▇█", "▖▗▘▝▄▀▌▐▙▛"]


def card():
    out = ["\x1b[2J\x1b[H", "Block heights: red ink on a blue line; a red field cell after each row\r\n"]
    for glyphs in ROWS:
        out.append("\x1b#6" + " ".join(INK + g + RESET for g in glyphs) + " " + FIELD + " " + RESET + "\r\n\r\n")
    return "".join(out)


def read(path):
    from PIL import Image  # only for --read

    image = Image.open(path).convert("RGB")
    width, height = image.size

    def kind(x, y):
        r, g, b = image.getpixel((x, y))
        return "R" if r > 150 and b < 80 else "B" if b > 150 and r < 80 else "."

    # A card row is a band of rows holding the card's colours, a blank line between two; each glyph a run of
    # columns holding them.
    bands, inside = [], False
    for y in range(height):
        # Many cells' worth, so the window's red close button is no band.
        coloured = sum(kind(x, y) != "." for x in range(0, width, 2)) >= 40
        if coloured and not inside:
            bands.append([y, y])
        if coloured:
            bands[-1][1] = y
        inside = coloured
    for (top, bottom), glyphs in zip(bands, ROWS):
        line = (top, bottom)
        cells, x = [], 0
        while x < width:
            if kind(x, (top + bottom) // 2) != "." or kind(x, bottom) != ".":
                start = x
                while x < width and any(kind(x, y) != "." for y in (top, (top + bottom) // 2, bottom)):
                    x += 1
                cells.append((start, x))
            x += 1
        print(f"line rows {line[0]}…{line[1]} ({line[1] - line[0] + 1} px)")
        for glyph, (start, end) in zip(glyphs, cells):
            halves = []
            # The ink down the middle of the cell's left half, and of its right half.
            for column in ((3 * start + end) // 4, (start + 3 * end) // 4):
                spans = []
                for y in range(top - 2, bottom + 3):
                    if kind(column, y) != "R":
                        continue
                    if spans and y == spans[-1][1] + 1:
                        spans[-1][1] = y
                    else:
                        spans.append([y, y])
                halves.append(", ".join(f"{a}…{b}" for a, b in spans) or "none")
            print(f"  {glyph}: ink rows, left {halves[0]}; right {halves[1]}")


if __name__ == "__main__":
    if len(sys.argv) > 2 and sys.argv[1] == "--read":
        read(sys.argv[2])
    else:
        sys.stdout.write(card())
        sys.stdout.flush()
        time.sleep(int(sys.argv[1]) if len(sys.argv) > 1 else 120)
