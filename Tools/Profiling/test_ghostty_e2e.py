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
