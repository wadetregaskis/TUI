#!/usr/bin/env python3
"""
Tests for faded_palette_sweep.py's verdict, against stand-ins for `Example`: no build.

    python3 -m unittest discover -s Tools/Smoke -p 'test_*.py'

The sweep's whole verdict was three trap messages in stderr, so an app that
ended any other way (a segfault, `exit(1)`, a library missing at launch) was
"ok" on every page, and the run ended "all N pages survived".
"""

import contextlib
import importlib.util
import io
import os
import stat
import tempfile
import unittest
from unittest import mock

_HERE = os.path.dirname(os.path.abspath(__file__))
_SPEC = importlib.util.spec_from_file_location("faded_palette_sweep", os.path.join(_HERE, "faded_palette_sweep.py"))
sweep = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(sweep)

# Every wait of a visit, shortened: the stand-ins answer at once.
PACE = 0.02
PAGES = 'if [ "$1" = --pages ]; then echo 2; exit 0; fi\n'


class TestVerdict(unittest.TestCase):
    def stand_in(self, body):
        """A build directory whose `Example` is a shell script: two pages, then `body`."""
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        binary = os.path.join(folder.name, "Example")
        with open(binary, "w", encoding="utf-8") as handle:
            handle.write("#!/bin/sh\n" + PAGES + body + "\n")
        os.chmod(binary, os.stat(binary).st_mode | stat.S_IXUSR)
        return folder.name

    def swept(self, body):
        folder = self.stand_in(body)
        out = io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(out), \
                mock.patch.dict(os.environ, {"TMPDIR": folder}):
            code = sweep.main([folder, "0.5"], pace=PACE)
        return code, out.getvalue()

    def test_an_app_that_exits_by_itself_fails_every_page(self):
        code, said = self.swept("echo 'dyld: Library not loaded' >&2; exit 1")
        self.assertEqual(code, 1, said)
        self.assertIn("DIED  page 0: the app exited with status 1", said)
        self.assertIn("DIED  page 1: the app exited with status 1", said)
        self.assertIn("dyld: Library not loaded", said)
        self.assertIn("2 of 2 pages trapped or died", said)
        self.assertNotIn("survived", said)

    def test_an_app_that_dies_at_a_key_fails(self):
        # Alive through the menu, gone at the Return that opens the page.
        code, said = self.swept("printf menu; read key; exit 3")
        self.assertEqual(code, 1, said)
        self.assertIn("DIED  page 0: the app exited with status 3 before the visit was over", said)

    def test_an_app_killed_by_a_signal_fails_and_names_the_signal(self):
        code, said = self.swept("printf menu; kill -SEGV $$")
        self.assertEqual(code, 1, said)
        self.assertIn("DIED  page 0: the app was killed by SIGSEGV", said)
        self.assertNotIn("ok    page", said)

    def test_an_app_that_draws_nothing_fails(self):
        code, said = self.swept("exec cat >/dev/null")
        self.assertEqual(code, 1, said)
        self.assertIn("DIED  page 0: the app drew nothing", said)

    def test_a_trap_is_still_reported_by_its_message(self):
        code, said = self.swept("printf menu; echo 'Example/X.swift:3: Assertion failed: translucent' >&2; kill -TRAP $$")
        self.assertEqual(code, 1, said)
        self.assertIn("TRAP  page 0: Assertion failed: translucent", said)

    def test_an_app_that_runs_until_the_hang_up_survives(self):
        # Ending on the hang-up, or having to be killed after it, is the healthy case.
        code, said = self.swept("printf menu; exec cat >/dev/null")
        self.assertEqual(code, 0, said)
        self.assertIn("ok    page 0", said)
        self.assertIn("all 2 pages survived", said)


if __name__ == "__main__":
    unittest.main(verbosity=2)
