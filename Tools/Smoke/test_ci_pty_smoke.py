#!/usr/bin/env python3
"""
Tests for the PTY smoke's walks, against stand-ins for the apps: no build.

    python3 -m unittest discover -s Tools/Smoke -p 'test_*.py'

A walk takes a Down that moved nothing for the end of the menu, so with dead
arrows it visits one page, says "all alive" and passes, unless it is told how
many rows the menu has (`--min-items`). The smoke's two main walks did not say.
"""

import importlib.util
import os
import stat
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
SMOKE = os.path.join(HERE, "ci-pty-smoke.sh")
WALK = os.path.join(HERE, "tui_walk.py")

# A `python3` that takes the place of the interpreter the smoke runs its checks with: it has pyte, records each
# check it is asked to run, passes the walks and fails the first check after them, which ends the smoke there.
RECORDER = """#!/bin/sh
[ "$1" = -c ] && exit 0
echo "$*" >> "$WALKS_LOG"
case "$1" in */tui_walk.py) exit 0 ;; esac
exit 1
"""

# A menu of ROWS rows under a title row, as the walk reads one: Down moves the highlighted row (unless the arrows
# are dead), Return opens that row's page, Escape returns, and Control-Q quits.
MENU_APP = """#!/usr/bin/env python3
import os, tty
ROWS, DEAD_ARROWS = %d, %r
tty.setraw(0)
cursor, page = 0, None
def draw():
    out = "\\x1b[2J\\x1b[Htop\\r\\n" + ("Menu" if page is None else "Page %%d" %% page) + "\\r\\n"
    if page is None:
        for row in range(ROWS):
            out += ("\\x1b[7m" if row == cursor else "") + "row %%d\\x1b[0m\\r\\n" %% row
    os.write(1, out.encode())
draw()
while True:
    key = os.read(0, 64)
    if not key or key == b"\\x11":
        break
    if key == b"\\x1b[B" and page is None and not DEAD_ARROWS:
        cursor = min(ROWS - 1, cursor + 1)
    elif key == b"\\r" and page is None:
        page = cursor
    elif key == b"\\x1b":
        page = None
    draw()
"""


def executable(path, text):
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(text)
    os.chmod(path, os.stat(path).st_mode | stat.S_IXUSR)
    return path


class TestTheSmokesWalksNameTheirFloor(unittest.TestCase):
    """What `ci-pty-smoke.sh` asks `tui_walk.py` for: the rows each menu has, as the fewest a walk may visit."""

    def walks(self, depth):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        tools, build = os.path.join(folder.name, "tools"), os.path.join(folder.name, "build")
        os.makedirs(tools)
        os.makedirs(build)
        executable(os.path.join(tools, "python3"), RECORDER)
        # `--pages` counts the Example's pages, the menu itself among them; Stress's help ends with its ids.
        executable(os.path.join(build, "Example"), "#!/bin/sh\necho 38\n")
        executable(os.path.join(build, "Stress"), "#!/bin/sh\necho usage; echo 'megalist, grid, menus'\n")
        log = os.path.join(folder.name, "walks.log")
        environment = {**os.environ, "PATH": tools + os.pathsep + os.environ.get("PATH", ""), "WALKS_LOG": log,
                       "TMPDIR": folder.name}
        subprocess.run(["bash", SMOKE, depth, build], env=environment, capture_output=True, text=True, timeout=60)
        with open(log, encoding="utf-8") as handle:
            ran = [line.split() for line in handle.read().splitlines()]
        return {os.path.basename(line[1]): line[2:] for line in ran[:2]}

    def test_a_quick_walk_must_reach_every_item_it_asks_for(self):
        walks = self.walks("quick")
        self.assertEqual(walks["Example"], ["12", "--settle", "0.5", "--min-items", "12"])
        self.assertEqual(walks["Stress"], ["6", "--settle", "0.5", "--min-items", "6"])

    def test_a_full_walk_must_reach_every_row_of_the_menu(self):
        walks = self.walks("full")
        # One fewer than the Example's pages: the menu is a page, and not a row of itself.
        self.assertEqual(walks["Example"], ["38", "--settle", "0.5", "--min-items", "37"])
        self.assertEqual(walks["Stress"], ["3", "--settle", "0.5", "--min-items", "3"])


def python_with_pyte():
    """The interpreter the smoke would walk with, or None rather than install one: this one if it has pyte, else
    the smoke's own virtual environment if a run has made it."""
    if importlib.util.find_spec("pyte"):
        return sys.executable
    venv = os.path.join(os.environ.get("TMPDIR", "/tmp"), "tui-smoke-venv", "bin", "python")
    return venv if os.access(venv, os.X_OK) else None


@unittest.skipUnless(python_with_pyte(), "no python with pyte (the smoke installs it in a virtual environment)")
class TestAWalkWithDeadArrows(unittest.TestCase):
    """`tui_walk.py` itself, on a two-row menu, with a floor as the smoke now gives it one. About five seconds:
    the walk waits out its paint deadline at a Down that moved nothing."""

    def walked(self, dead_arrows):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        app = executable(os.path.join(folder.name, "Menu"), MENU_APP % (2, dead_arrows))
        return subprocess.run(
            [python_with_pyte(), WALK, app, "2", "--min-items", "2", "--per-item", "", "--settle", "0.1",
             "--paint-timeout", "0.6"],
            env={**os.environ, "TMPDIR": folder.name}, capture_output=True, text=True, timeout=120)

    def test_a_down_that_moves_nothing_fails_the_walk(self):
        result = self.walked(dead_arrows=True)
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("reached the end of the menu after 1 items", result.stdout)
        self.assertIn("FAIL: walked 1 items, fewer than the 2 expected", result.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
