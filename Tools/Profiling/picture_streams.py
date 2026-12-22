#!/usr/bin/env python3
"""
Made-up picture streams for `ghostty_e2e.py --replay`: what a terminal pays for
a picture of a given shape, with no app in the way.

    Tools/Profiling/picture_streams.py OUT.bin --picture 160x56 --run 8            # 8 x 4-cell tiles, standing still
    Tools/Profiling/picture_streams.py OUT.bin --picture 160x56 --run 160 --strip 1 --change 56   # every row sent again
    Tools/Profiling/picture_streams.py OUT.bin --picture 160x56 --run 160 --strip 56 --edit 160x8 # an edit in place
    Tools/Profiling/ghostty_e2e.py --replay OUT.bin --cells 193x66 --glass --secs 5

The picture is cut into images `--run` cells wide and `--strip` tall, each
frame sends `--change` of them again under new ids (or edits `--edit` cells of
the first in place, `a=f,r=1`), and one text cell changes every frame, so the
terminal always has a frame to draw. `--one-image` draws every run from one
image instead, its runs out of order: runs without images of their own.
"""
import argparse
import base64
import os
import random
import struct
import sys
import zlib

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "TerminalProbes"))
from placement_probe import cell, foreground  # noqa: E402

BEGIN, END = b"\x1b[?2026h", b"\x1b[?2026l"


def pixels(width, height, seed, channels=3):
    """Pixel art, near enough: 4-pixel squares of a few colours over a ramp, so it deflates as a game's does."""
    chooser = random.Random(seed)
    colours = [bytes(chooser.randrange(256) for _ in range(3)) for _ in range(6)]
    out = bytearray()
    for top in range(0, height, 4):
        ramp = bytes((10, 12 + top * 40 // max(height, 1), 40))
        line = b"".join((ramp if chooser.random() < 0.8 else chooser.choice(colours)) * 4 for _ in range(0, width, 4))
        out += line[:width * 3] * min(4, height - top)
    return bytes(out)


def send(control, data, compress=True):
    if compress:
        data = zlib.compress(data, 6)
        control += ",o=z"
    text = base64.standard_b64encode(data)
    parts = [text[at:at + 4096] for at in range(0, len(text), 4096)] or [b""]
    out = b""
    for index, part in enumerate(parts):
        more = 1 if index < len(parts) - 1 else 0
        head = f"{control},m={more}" if index == 0 else ("a=f," if "a=f" in control else "") + f"q=2,m={more}"
        out += b"\x1b_G" + head.encode() + b";" + part + b"\x1b\\"
    return out


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0].strip())
    parser.add_argument("out")
    parser.add_argument("--picture", default="160x56", help="its size in cells")
    parser.add_argument("--pixels", default="8x17", help="pixels a cell")
    parser.add_argument("--run", type=int, default=8, help="an image's width in cells")
    parser.add_argument("--strip", type=int, default=4, help="an image's height in cells")
    parser.add_argument("--change", type=int, default=0, help="images sent again each frame")
    parser.add_argument("--edit", help="cells of the first image edited in place each frame")
    parser.add_argument("--one-image", action="store_true")
    parser.add_argument("--frames", type=int, default=400)
    parser.add_argument("--fps", type=float, default=40)
    args = parser.parse_args()
    columns, rows = map(int, args.picture.split("x"))
    across, down = map(int, args.pixels.split("x"))
    next_id = 1000
    chunks = []

    def image(width, height, seed):
        nonlocal next_id
        next_id += 1
        body = send(f"a=t,f=24,i={next_id},s={width * across},v={height * down},q=2", pixels(width * across, height * down, seed))
        return next_id, body + f"\x1b_Ga=p,U=1,i={next_id},p=1,c={width},r={height},q=2\x1b\\".encode()

    def cells(at_column, at_row, width, height, image_id, source=(0, 0)):
        out = ""
        for row in range(height):
            out += f"\x1b[{at_row + row + 3};{at_column + 1}H{foreground(image_id)}"
            out += "".join(cell(source[1] + row, source[0] + column, image_id) for column in range(width)) + "\x1b[39m"
        return out.encode()

    boxes = [(left, top, min(args.run, columns - left), min(args.strip, rows - top))
             for top in range(0, rows, args.strip) for left in range(0, columns, args.run)]
    first = b"\x1b[?1049h\x1b[?25l\x1b[2J" + BEGIN
    held = []
    if args.one_image:
        whole, body = image(columns, rows, 1)
        first += body
        shuffled = boxes[:]
        random.Random(2).shuffle(shuffled)
        for (left, top, width, height), (from_left, from_top, *_rest) in zip(boxes, shuffled):
            first += cells(left, top, min(width, columns - from_left), min(height, rows - from_top), whole, (from_left, from_top))
    else:
        for index, (left, top, width, height) in enumerate(boxes):
            made, body = image(width, height, index)
            held.append(made)
            first += body + cells(left, top, width, height, made)
    chunks.append((0.0, first + END))
    turn = 0
    for frame in range(args.frames):
        out = BEGIN + f"\x1b[2;40H frame {frame} ".encode()
        for _ in range(args.change):
            index = turn % len(boxes)
            turn += 1
            left, top, width, height = boxes[index]
            made, body = image(width, height, frame * 7919 + index)
            out += body + cells(left, top, width, height, made) + f"\x1b_Ga=d,d=I,i={held[index]},q=2\x1b\\".encode()
            held[index] = made
        if args.edit:
            width, height = map(int, args.edit.split("x"))
            left = (frame * 2) % max(1, columns - width + 1)
            out += send(f"a=f,r=1,X=1,f=24,i={held[0]},x={left * across},y={(rows - height) // 2 * down},"
                        f"s={width * across},v={height * down},q=2", pixels(width * across, height * down, frame))
        chunks.append((2.0 + frame / args.fps, out + END))
    with open(args.out, "wb") as out:
        for when, data in chunks:
            out.write(struct.pack("<dI", when, len(data)) + data)
    runs = sum(height for *_rest, height in boxes)
    print(f"{args.out}: {len(boxes)} images, {runs} runs of cells, {sum(len(data) for _, data in chunks[1:]) / args.frames / 1024:.1f} KB a frame")


if __name__ == "__main__":
    main()
