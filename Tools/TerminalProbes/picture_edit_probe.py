#!/usr/bin/env python3
"""Does this terminal SHOW a picture edited where it stands, or only say it did?

TUI can change part of a picture the terminal holds (`a=f,r=1,X=1` with a box), so a
tile that changes needn't be sent again whole, nor its cells rewritten. An edit that
is acknowledged and not drawn is a picture that is wrong and stays so, and no reply
tells: so this asks, and then draws a card to be looked at.

Numbers, written to $PROBE_OUT: `added`, the reply to a second frame; `edited`, the
reply to an edit of the first; `moved`, whether an edit moved the cursor.

The card, on a blue field that a clear pixel shows, is four pairs of pictures drawn by
placeholders. The LEFT one of each is sent as it was, shown for $PROBE_BEFORE seconds
(default 1.5), and then edited; the RIGHT one is sent as the left should end up. After
that, **each pair must look the same**, and the word EDITED is on the last row:

  A  a small box of a picture with no alpha, deflated: a white square appears
  B  a box of clear pixels: a hole that the blue shows through, not a red one
  C  every pixel, in several chunks: the ramp turns from green to red
  D  a bar moved in 24 edits, 40 ms apart, each in a synchronized update, and nothing
     else written: the bar ends at the right, and nothing of it is left behind

    python3 Tools/TerminalProbes/picture_edit_probe.py

Holds the card for $PROBE_HOLD seconds (default 30) on the alternate screen, then
leaves, deleting what it sent. Screenshot before the edits and after.
"""
import base64
import json
import os
import random
import sys
import termios
import time
import tty
import zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import probe_stamp  # noqa: E402
from placement_probe import ask, cursor, placeholder_rows  # noqa: E402

COLUMNS, ROWS = 16, 4
WIDTH, HEIGHT = 128, 64
LEFT, RIGHT = 5, 25
FIRST_ID = 3600
QUERY_ID = 3699
RED, GREEN, WHITE = (200, 40, 40), (40, 160, 60), (255, 255, 255)
BAR = 8


def send(keys, pixels, quiet=2, chunk=4096):
    """`keys` and deflated `pixels` in chunks; each chunk of an `a=f` says so again."""
    encoded = base64.standard_b64encode(zlib.compress(pixels, 6)).decode()
    parts = [encoded[at:at + chunk] for at in range(0, len(encoded), chunk)]
    again = "a=f," if "a=f" in keys else ""
    out = ""
    for index, part in enumerate(parts):
        more = int(index < len(parts) - 1)
        head = f"{keys},t=d,o=z,q={quiet},m={more}" if index == 0 else f"{again}q={quiet},m={more}"
        out += f"\x1b_G{head};{part}\x1b\\"
    return out


def image(image_id, pixels, channels):
    return send(f"a=t,f={channels * 8},s={WIDTH},v={HEIGHT},i={image_id}", pixels)


def edit(image_id, x, y, width, height, pixels, channels, quiet=2):
    return send(f"a=f,r=1,X=1,x={x},y={y},f={channels * 8},s={width},v={height},i={image_id}", pixels, quiet)


def solid(colour, width=WIDTH, height=HEIGHT):
    return bytes(colour) * (width * height)


def over(pixels, box, colour, channels):
    """`pixels` with a `box` of `colour`: what an edit of that box should leave."""
    out = bytearray(pixels)
    left, top, width, height = box
    for y in range(top, top + height):
        at = (y * WIDTH + left) * channels
        out[at:at + width * channels] = bytes(colour) * width
    return bytes(out)


def ramp(channel):
    """Noise over a ramp, so it deflates badly and takes several chunks."""
    noise = random.Random(3)
    out = bytearray()
    for y in range(HEIGHT):
        for x in range(WIDTH):
            pixel = [noise.randrange(60)] * 3
            pixel[channel] = 60 + x + y
            out += bytes(pixel)
    return bytes(out)


def pairs():
    """Each pair: its name, bytes a pixel, how it starts, how it should end, and its edits."""
    square, hole = (40, 16, 48, 32), (32, 16, 64, 32)
    red, solid_red = solid(RED), solid(RED + (255,))
    bars = []
    for step in range(1, 25):
        left = step * (WIDTH - BAR) // 24
        before = (step - 1) * (WIDTH - BAR) // 24
        # The box both bars are in, as TUI finds it.
        width = left + BAR - before
        row = bytes(GREEN) * (left - before) + bytes(WHITE) * BAR
        bars.append((before, 0, width, HEIGHT, row * HEIGHT))
    green = solid(GREEN)
    return [
        ("A", 3, red, over(red, square, WHITE, 3), [(*square, solid(WHITE, *square[2:]))]),
        ("B", 4, solid_red, over(solid_red, hole, (0, 0, 0, 0), 4), [(*hole, solid((0, 0, 0, 0), *hole[2:]))]),
        ("C", 3, ramp(1), ramp(0), [(0, 0, WIDTH, HEIGHT, ramp(0))]),
        ("D", 3, over(green, (0, 0, BAR, HEIGHT), WHITE, 3),
         over(green, (WIDTH - BAR, 0, BAR, HEIGHT), WHITE, 3), bars),
    ]


def replies(fd):
    before = cursor(fd)
    os.write(fd, image(QUERY_ID, solid(RED + (255,)), 4).encode())
    pixel = base64.standard_b64encode(bytes(4)).decode()
    result = {
        "added": repr(ask(fd, f"\x1b_Ga=f,q=0,f=32,t=d,s=1,v=1,z=40,i={QUERY_ID};{pixel}\x1b\\".encode())),
        "edited": repr(ask(fd, edit(QUERY_ID, 3, 5, 2, 2, bytes(16), 4, quiet=0).encode())),
    }
    os.write(fd, f"\x1b_Ga=d,d=I,i={QUERY_ID},q=2\x1b\\".encode())
    result["moved"] = cursor(fd) != before
    return result


def card(fd):
    out = ["\x1b[48;5;21m\x1b[2J\x1b[1;1Hedited", f"\x1b[1;{RIGHT}Hsent so"]
    drawn = list(enumerate(pairs()))
    for index, (name, channels, starts, ends, _edits) in drawn:
        row = 2 + index * (ROWS + 1)
        out.append(f"\x1b[{row};2H{name}")
        for image_id, pixels, column in ((FIRST_ID + index * 2, starts, LEFT), (FIRST_ID + index * 2 + 1, ends, RIGHT)):
            out.append(image(image_id, pixels, channels))
            out.append(f"\x1b_Ga=p,U=1,i={image_id},p=1,c={COLUMNS},r={ROWS},q=2\x1b\\")
            for offset, line in enumerate(placeholder_rows(image_id, COLUMNS, ROWS)):
                out.append(f"\x1b[{row + offset};{column}H{line}\x1b[39m\x1b[48;5;21m")
    os.write(fd, "".join(out).encode())
    time.sleep(float(os.environ.get("PROBE_BEFORE", "1.5")))
    for index, (_name, channels, _starts, _ends, edits) in drawn:
        for box in edits:
            os.write(fd, ("\x1b[?2026h" + edit(FIRST_ID + index * 2, *box, channels) + "\x1b[?2026l").encode())
            if len(edits) > 1:
                time.sleep(0.04)
    # Later, so an edit alone has to be enough for the terminal to draw.
    time.sleep(1)
    os.write(fd, f"\x1b[{2 + len(drawn) * (ROWS + 1)};2HEDITED".encode())


def main():
    fd = sys.stdin.fileno()
    if not os.isatty(fd):
        sys.exit("picture_edit_probe: run this IN the terminal under test")
    old = termios.tcgetattr(fd)
    tty.setraw(fd)
    os.write(fd, b"\x1b[?1049h\x1b[?25l\x1b[H")
    try:
        result = {"stamp": probe_stamp.stamp(fd, "picture_edit_probe", use_alt=True)}
        result.update(replies(fd))
        card(fd)
        with open(os.environ.get("PROBE_OUT", "picture_edit_probe.json"), "w") as out:
            json.dump(result, out, indent=2, default=str)
        time.sleep(float(os.environ.get("PROBE_HOLD", "30")))
    finally:
        deletes = "".join(f"\x1b_Ga=d,d=I,i={FIRST_ID + index},q=2\x1b\\" for index in range(8))
        os.write(fd, (deletes + "\x1b[0m\x1b[?25h\x1b[?1049l").encode())
        termios.tcsetattr(fd, termios.TCSADRAIN, old)


if __name__ == "__main__":
    main()
