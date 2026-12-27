#!/usr/bin/env python3
"""Tests for generate.py: the committed table is what the records say, every profile is named
without a model, and nothing a probe measured becomes a width repair.

    python3 -I -m unittest discover -s Tools/TerminalProfiles -p 'test_*.py'
"""

import os
import re
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import generate  # noqa: E402
import second_hand  # noqa: E402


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
        with open(generate.__file__, encoding="utf-8") as fh:
            source = fh.read()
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


class SecondHandTableTests(unittest.TestCase):
    """The ucs-detect table: only a terminal's own strings name it, and nothing becomes a repair."""

    def setUp(self):
        self.snapshot = second_hand.load_snapshot()
        self.text = second_hand.render(self.snapshot, generate.swift_string, generate.swift_list)
        self.profiles = second_hand.profiles(self.snapshot)

    def test_committed_table_is_current_and_pinned(self):
        with open(second_hand.OUTPUT, encoding="utf-8") as f:
            self.assertEqual(f.read(), self.text, "run Tools/TerminalProfiles/generate.py")
        self.assertEqual(self.snapshot["source"]["commit"], second_hand.PINNED_COMMIT)
        self.assertIn(second_hand.PINNED_COMMIT, self.text)
        self.assertIn("MIT License", self.text)

    def test_no_entry_has_a_model_a_fact_or_a_width(self):
        programs = re.findall(r"program: \.(\w+)", self.text)
        self.assertEqual(len(programs), len(self.profiles))
        self.assertEqual(set(programs), {"unidentified"})
        body = self.text.split("package static let secondHand", 1)[1]
        self.assertNotIn("facts:", body)
        self.assertNotIn(".measured(", body)
        for word in ("advance", "width", "wide"):
            self.assertFalse(word in body.lower(), word)
        # The snapshot itself carries no width result to repair by.
        for run in self.snapshot["runs"]:
            self.assertFalse({key for key in run if "width" in key or "test_results" in key})

    def test_terminals_tui_knows_first_hand_are_left_out(self):
        stems = {stem for stem, *_ in self.profiles}
        self.assertFalse(stems & set(second_hand.EXCLUDED))
        first_hand = {"ghostty", "iTerm.app", "Apple_Terminal", "WarpTerminal", "vscode", "tmux", "WezTerm",
                      "Tabby", "contour", "rio", "xterm-ghostty"}
        for _, _, _, _, (programs, terms, prefixes), _ in self.profiles:
            self.assertFalse(set(programs + terms) & first_hand)

    def test_only_a_terminals_own_strings_name_it(self):
        found = {stem: fingerprint for stem, _, _, _, fingerprint, _ in self.profiles}
        self.assertEqual(found["foot"], ([], ["foot"], ["foot("]))
        self.assertEqual(found["kitty"], ([], ["xterm-kitty"], ["kitty("]))
        # Tecolot answers XTVERSION as SwiftTerm, the library it is built on: not its name.
        self.assertEqual(found["tecolot"], (["tecolot"], [], []))
        # VTE's XTVERSION is shared by three terminals; their TERM is generic: nothing names them.
        self.assertNotIn("terminator", found)
        self.assertNotIn("xfce4terminal", found)
        # A TERM inherited from the terminal a run sat in (libvterm's xterm-ghostty) names nothing.
        self.assertEqual(found["libvterm"], ([], [], ["libvterm("]))
        for _, terms, _ in found.values():
            self.assertFalse(set(terms) & set(second_hand.GENERIC_TERMS))

    def test_a_string_that_is_not_its_name_names_nothing(self):
        # A TERM_PROGRAM or TERM inherited from the terminal a run sat in, even one seen once.
        run = {"stem": "inner", "software_name": "Inner", "software_method": "XTVERSION",
               "xtversion_raw": "Inner(1.0)", "environment": {"TERM_PROGRAM": "OuterTerm", "TERM": "outer-256color"},
               "modes": {}}
        seen = second_hand.counts([run])
        self.assertEqual(second_hand.fingerprint(run, seen), ([], [], ["Inner("]))

    def test_a_string_two_runs_share_names_neither(self):
        runs = [{"stem": stem, "software_name": f"Shared {stem}", "environment": {"TERM": "shared"}, "modes": {}}
                for stem in ("alpha", "beta")]
        seen = second_hand.counts(runs)
        self.assertEqual([second_hand.fingerprint(run, seen) for run in runs], [([], [], []), ([], [], [])])

    def test_a_generic_term_names_nothing_even_alone(self):
        run = {"stem": "xterm", "software_name": "XTerm", "environment": {"TERM": "xterm"}, "modes": {}}
        self.assertEqual(second_hand.fingerprint(run, second_hand.counts([run])), ([], [], []))

    def test_prefix_keeps_its_separator(self):
        self.assertEqual(second_hand.version_prefix("XTerm(411)"), "XTerm(")
        self.assertEqual(second_hand.version_prefix("XTerm.NET(3.0.2)"), "XTerm.NET(")
        self.assertEqual(second_hand.version_prefix("Warp(v0.2026.10)"), "Warp(")
        self.assertEqual(second_hand.version_prefix("AbsoluteTelnet/SSH 14.24"), "AbsoluteTelnet/SSH ")
        self.assertIsNone(second_hand.version_prefix("SwiftTerm+28c6d1d95de1:"))

    def test_a_run_is_read_by_indentation(self):
        yaml = (
            "datetime: 2026-11-16 05:48:52 UTC\nenvironment:\n  TERM: foot\n"
            "software_name: foot\nsoftware_version: '1.28'\nterminal_results:\n"
            "  device_attributes:\n    raw: \"\\e[?62c\"\n  kitty_keyboard:\n    supported_flags: 31\n"
            "  modes:\n    2026:\n      enabled: false\n      value: 2\n  sixel: true\n"
            "  software_method: XTVERSION\n  xtversion_raw: foot(1.28.0)\n"
            "test_results:\n  modes:\n    2026:\n      value: 0\n")
        with tempfile.NamedTemporaryFile("w", suffix=".yaml", delete=False) as f:
            f.write(yaml)
        try:
            run = second_hand.read_run(f.name)
        finally:
            os.unlink(f.name)
        self.assertEqual(run["environment"], {"TERM": "foot"})
        self.assertEqual(run["software_version"], "1.28")
        self.assertEqual(run["modes"], {"2026": 2})
        self.assertEqual(run["kitty_keyboard_flags"], 31)
        self.assertTrue(run["sixel"])
        self.assertEqual(run["xtversion_raw"], "foot(1.28.0)")


if __name__ == "__main__":
    unittest.main()
