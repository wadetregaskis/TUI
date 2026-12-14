#!/usr/bin/env python3
"""Whether a foreground colour reaches a VS-16 cluster: one card, read by eye.

Added 2026-12-14 (Q-E follow-up 2). `Character.isEmojiPresented` decides which
characters a toast's fade leaves blank, because a fade works by colour and an
emoji drawn from a colour font takes none. A digit, `#` or `*` with U+FE0F and
no keycap mark is a valid emoji presentation sequence that no host draws as a
keycap, so whether its glyph takes the text's colour is the question. Each row
is the same clusters in one foreground colour, between plain digits and letters
in that colour as the reference (+FE0F: with U+FE0F after it):

  1  #  *  1+FE0F  #+FE0F  *+FE0F  keycap  (c)  (c)+FE0F  warning+FE0F  A+FE0F

drawn in red, in green, and in a dark grey (a fade's far end). A cluster whose
glyph keeps its own colours in every row is drawn from an emoji font. Rows run
on the alternate screen, where TUI apps run; the card holds for $CARD_HOLD
seconds (default 120). No record: the answer is the picture.
"""
import os, sys, termios, time, tty

ESC = "\x1b"
CLUSTERS = ["1", "#", "*", "1\uFE0F", "#\uFE0F", "*\uFE0F", "1\uFE0F\u20E3",
            "\u00A9", "\u00A9\uFE0F", "\u26A0\uFE0F", "A\uFE0F"]
# 256-colour indices, not 24-bit: Apple Terminal 455 reads `38;2;r;g;b` as
# unknown parameters, and a `40` among them as a black background.
COLOURS = [("red", "38;5;196"), ("green", "38;5;46"), ("grey", "38;5;240")]


def main():
    hold = int(os.environ.get("CARD_HOLD", "120"))
    fd = sys.stdin.fileno()
    old = termios.tcgetattr(fd)
    try:
        tty.setraw(fd)
        os.write(1, b"\x1b[?1049h\x1b[2J\x1b[H")
        os.write(1, b"1 # * 1\xef\xb8\x8f #\xef\xb8\x8f *\xef\xb8\x8f keycap (c) (c)VS16 warn A+VS16\r\n\r\n")
        for name, sgr in COLOURS:
            # A space after each cluster: two cells for every claim, so a host
            # that advances one cell does not overprint its neighbour.
            row = "".join(f"{cluster}   " for cluster in CLUSTERS)
            os.write(1, f"{ESC}[{sgr}m{row}{ESC}[0m  {name}\r\n\r\n".encode())
        # Twice as tall, for the pixels: DECDHL top and bottom halves.
        for name, sgr in COLOURS[:1]:
            row = "".join(f"{cluster}  " for cluster in CLUSTERS)
            for half in (b"\x1b#3", b"\x1b#4"):
                os.write(1, half + f"{ESC}[{sgr}m{row}{ESC}[0m\r\n".encode())
        os.write(1, f"\r\nEND-OF-CARD (holds {hold}s)".encode())
        time.sleep(hold)
        os.write(1, b"\x1b[?1049l")
    finally:
        termios.tcsetattr(fd, termios.TCSADRAIN, old)


if __name__ == "__main__":
    main()
