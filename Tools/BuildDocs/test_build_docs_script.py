"""Tests for build-docs.sh's temporary files: `python3 -m unittest discover -s Tools/BuildDocs -p 'test_*.py'`.

The script runs on Linux as well as macOS, and the two `mktemp`s differ: BSD's `-t` takes a prefix and adds the
random part, GNU's takes a template that must hold three X's or more and stops without them ("too few X's in
template"). A `mktemp -t docc-diagnostics` ended the script on Linux, after the minutes the symbol graphs take.
"""

import os
import pathlib
import re
import shlex
import subprocess
import tempfile
import unittest

SCRIPT = pathlib.Path(__file__).resolve().parent / "build-docs.sh"
MKTEMP = re.compile(r"\$\((mktemp\b[^)]*)\)")


class TemporaryFileTests(unittest.TestCase):
    def commands(self):
        commands = MKTEMP.findall(SCRIPT.read_text(encoding="utf-8"))
        self.assertGreaterEqual(len(commands), 5, "the script's mktemp calls were not found")
        return commands

    def test_every_mktemp_is_spelt_as_both_bsd_and_gnu_take_it(self):
        for command in self.commands():
            words = shlex.split(command)[1:]
            self.assertNotIn("-t", words, f"`{command}`: -t means a prefix to BSD and a template to GNU")
            for template in (word for word in words if not word.startswith("-")):
                self.assertRegex(template, r"XXXXXX$", f"`{command}`: a template ends in X's, for both")

    def test_every_mktemp_runs_with_this_platforms(self):
        # On Linux, in CI's lint job, this is GNU's.
        with tempfile.TemporaryDirectory() as folder:
            for command in self.commands():
                made = subprocess.run(["sh", "-c", command], env={**os.environ, "TMPDIR": folder},
                                      capture_output=True, text=True)
                self.assertEqual(made.returncode, 0, f"`{command}`: {made.stderr.strip()}")
                self.assertTrue(os.path.exists(made.stdout.strip()), command)


if __name__ == "__main__":
    unittest.main()
