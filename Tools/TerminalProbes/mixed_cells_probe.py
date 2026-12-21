#!/usr/bin/env python3
"""Can one picture's cells name cells of several images, wherever they are?

TUI draws a picture that scrolls, or a sprite moving over a still scene, from
the cells the terminal already holds: each placeholder cell names, in its
foreground and its marks, a cell of whichever image already has its pixels,
and only the cells found nowhere are sent, side by side in one image a row
tall (`TerminalImageStore+TileCells.swift`). That rests on a reading of the
protocol no probe has checked: a cell may name any cell of any image, out of
order, beside cells of another image.

Three panels of 12 x 4 cells:

  A. a hue ramp, drawn whole: the picture a frame ago
  B. the ramp scrolled a cell left, drawn from A's image (its columns 1 to
     11) and, for the column it reveals, a second image of four cells side by
     side, one grey a row, each cell naming its own cell of it
  C. the same scrolled picture sent as one image: the reference

Read: is B the same as C? A tear, a gap or a stripe of the wrong hue in B is
a host that reads cells by run or by position, not by what each one names.

    python3 Tools/TerminalProbes/mixed_cells_probe.py

Needs a terminal that draws Kitty Unicode placeholders (Ghostty, kitty,
iTerm2). Holds the screen for 30 seconds. Not yet run on any host.
"""
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from placement_probe import cell, foreground, placeholder_rows, ramp_image, transmit  # noqa: E402

COLUMNS, ROWS = 12, 4
CELL_W, CELL_H = 10, 20
RAMP, NEW, SCROLLED = 2951, 2952, 2953


def place(image_id, columns, rows):
    """A virtual placement, quietly: no reply to echo onto the card."""
    return f"\x1b_Ga=p,U=1,i={image_id},p=1,c={columns},r={rows},q=2\x1b\\"


def grey(row):
    return 60 + 50 * row


def new_column():
    """The revealed column's four cells, side by side: one grey a row."""
    out = bytearray()
    for _ in range(CELL_H):
        for row in range(ROWS):
            out += bytes([grey(row)] * 3) * CELL_W
    return bytes(out)


def scrolled(ramp):
    """The ramp a cell to the left, the new column at its right: C's pixels."""
    width = COLUMNS * CELL_W
    out = bytearray()
    for y in range(ROWS * CELL_H):
        line = ramp[y * width * 3:(y + 1) * width * 3]
        out += line[CELL_W * 3:] + bytes([grey(y // CELL_H)] * 3) * CELL_W
    return bytes(out)


def main():
    width, height = COLUMNS * CELL_W, ROWS * CELL_H
    ramp = ramp_image(width, height)
    out = ["\x1b[2J\x1b[H"]
    out.append(transmit(ramp, RAMP, width, height).replace("q=0", "q=2"))
    out.append(transmit(new_column(), NEW, ROWS * CELL_W, CELL_H).replace("q=0", "q=2"))
    out.append(transmit(scrolled(ramp), SCROLLED, width, height).replace("q=0", "q=2"))
    out += [place(RAMP, COLUMNS, ROWS), place(NEW, ROWS, 1), place(SCROLLED, COLUMNS, ROWS)]
    out.append("\x1b[1;1HA: the ramp   B: scrolled a cell, from A's cells and a new column's   C: scrolled, whole")
    whole = placeholder_rows(RAMP, COLUMNS, ROWS)
    reference = placeholder_rows(SCROLLED, COLUMNS, ROWS)
    for row in range(ROWS):
        mixed = foreground(RAMP) + "".join(cell(row, column + 1, RAMP) for column in range(COLUMNS - 1))
        mixed += foreground(NEW) + cell(0, row, NEW) + "\x1b[39m"
        out.append(f"\x1b[{row + 3};1H{whole[row]}\x1b[{row + 3};20H{mixed}\x1b[{row + 3};40H{reference[row]}")
    out.append(f"\x1b[{ROWS + 4};1H")
    sys.stdout.write("".join(out))
    sys.stdout.flush()
    time.sleep(30)
    sys.stdout.write("".join(f"\x1b_Ga=d,d=I,i={image_id},q=2\x1b\\" for image_id in (RAMP, NEW, SCROLLED)))
    sys.stdout.flush()


if __name__ == "__main__":
    main()
