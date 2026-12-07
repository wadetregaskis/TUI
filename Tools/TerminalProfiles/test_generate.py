#!/usr/bin/env python3
"""Tests for generate.py: the committed table is what the records say, every profile is named
without a model, and nothing a probe measured becomes a width repair.

    python3 -I -m unittest discover -s Tools/TerminalProfiles -p 'test_*.py'
"""

import os
import re
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import generate  # noqa: E402


class GeneratedTableTests(unittest.TestCase):
    def setUp(self):
        self.text = generate.render()

    def test_committed_table_is_current(self):
        with open(generate.OUTPUT, encoding="utf-8") as f:
            self.assertEqual(f.read(), self.text, "run Tools/TerminalProfiles/generate.py")

    def test_every_record_parses_into_a_profile(self):
        for identifier, _, stem in generate.PROBED:
            with self.subTest(identifier):
                identity = generate.load(stem, "identity")
                self.assertTrue(generate.observations(stem, identity))
                self.assertIn(f'id: "{identifier}"', self.text)

    def test_no_profile_has_a_model(self):
        programs = re.findall(r"program: \.(\w+)", self.text)
        self.assertEqual(len(programs), len(generate.PROBED))
        self.assertEqual(set(programs), {"unidentified"})

    def test_advance_records_are_not_read(self):
        # A DSR cursor report is not paint: no advance or width reaches the table.
        self.assertNotIn("advance", self.text.lower().split("extension", 1)[1])
        source = open(generate.__file__, encoding="utf-8").read()
        self.assertNotIn('"advance")', source)
        self.assertNotIn('"alternate")', source)

    def test_fingerprints_are_first_hand(self):
        identity = generate.load("wezterm-20240203-110809-5046fc22", "identity")
        programs, terms, variables, prefixes, pairs = generate.fingerprint(identity)
        self.assertEqual(programs, ["WezTerm"])
        self.assertEqual(terms, [], "xterm-256color names nobody")
        self.assertEqual(variables, ["WEZTERM_PANE"])
        self.assertEqual(prefixes, ["WezTerm "])
        self.assertEqual(pairs, [("\x1b[?65;4;6;18;22c", "\x1b[>1;277;0c")])

    def test_silence_is_recorded_as_silence(self):
        identity = generate.load("tabby-1.0.238", "identity")
        observed = dict(generate.observations("tabby-1.0.238", identity))
        self.assertEqual(observed["XTVERSION"], "silent")
        self.assertEqual(observed["kitty keyboard (CSI ? u)"], "silent")
        self.assertEqual(observed["DECRQM 2026 (synchronized output)"], "not recognised")


if __name__ == "__main__":
    unittest.main()
