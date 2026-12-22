#!/usr/bin/env python3
"""Tests for ghostty_e2e.py's bookkeeping, with no Ghostty: `python3 Tools/Profiling/test_ghostty_e2e.py`."""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ghostty_e2e as e2e  # noqa: E402


class FakeProxy(e2e.Proxy):
    """A proxy whose terminal is a list."""

    def __init__(self, **job):
        super().__init__(job)
        self.out = b""

    def write(self, data):
        self.out += bytes(data)
        self.sent += len(data)


class StartedGhosttyTests(unittest.TestCase):
    ROOM = "/tmp/T/ghostty-e2e-abc123"
    LISTING = "\n".join([
        "  1128 /Applications/Ghostty.app/Contents/MacOS/ghostty",
        "  4001 /Applications/Ghostty.app/Contents/MacOS/ghostty --initial-command=direct:/tmp/T/ghostty-e2e-abc123/run.sh "
        "--config-default-files=false",
        "  4002 /Users/me/build/Ghostty.app/Contents/MacOS/ghostty --initial-command=direct:/tmp/T/ghostty-e2e-zzz999/run.sh",
        "  4003 /bin/sh /tmp/T/ghostty-e2e-abc123/run.sh",
        "  4004 grep --initial-command=direct:/tmp/T/ghostty-e2e-abc123/run.sh",
        "  4005 /Applications/Ghostty.app/Contents/MacOS/ghostty --initial-command=direct:/tmp/T/ghostty-e2e-abc123/run.sh2",
    ])

    def test_only_the_ghostty_started_for_the_room(self):
        self.assertEqual(e2e.started_ghostties(self.ROOM, self.LISTING), [4001])

    def test_never_a_ghostty_with_no_command_of_this_tools(self):
        self.assertNotIn(1128, e2e.started_ghostties(self.ROOM, self.LISTING))
        self.assertEqual(e2e.started_ghostties("/tmp/T/ghostty-e2e-none", self.LISTING), [])

    def test_closing_with_none_running_does_nothing(self):
        e2e.close_ghostty("/tmp/T/ghostty-e2e-no-such-room-" + str(os.getpid()))


class ForwardTests(unittest.TestCase):
    def pass_through(self, *reads, **job):
        proxy, tail = FakeProxy(**job), b""
        for read in reads:
            tail = proxy.forward(read, tail)
        return proxy

    def test_asks_after_each_frame(self):
        proxy = self.pass_through(b"a\x1b[?2026lb\x1b[?2026l")
        self.assertEqual(proxy.out, b"a\x1b[?2026l\x1b[5nb\x1b[?2026l\x1b[5n")
        self.assertEqual(proxy.asked, [0, 1])

    def test_an_end_split_across_reads_is_seen_once(self):
        whole = b"abc\x1b[?2026ldef"
        for cut in range(1, len(whole)):
            proxy = self.pass_through(whole[:cut], whole[cut:])
            self.assertEqual(proxy.out, b"abc\x1b[?2026l\x1b[5ndef", cut)
            self.assertEqual(proxy.asked, [0])

    def test_the_apps_own_request_is_told_apart(self):
        proxy = self.pass_through(b"\x1b[5n\x1b[?2026l\x1b[5n")
        self.assertEqual(proxy.asked, [None, 0, None])

    def test_the_number_goes_inside_the_frame(self):
        proxy = self.pass_through(b"\x1b[?2026hx\x1b[?2026l", glass=True)
        self.assertEqual(proxy.out, b"\x1b[?2026hx" + e2e.mark(0) + b"\x1b[?2026l\x1b[5n")


class ScriptTests(unittest.TestCase):
    def test_steps(self):
        self.assertEqual(e2e.script("ab{wait 0.5}{enter}{+right}{-right}"),
                         ["a", "b", 0.5, "\r", "\x1b[1;1:1C", "\x1b[1;1:3C"])


if __name__ == "__main__":
    unittest.main()
