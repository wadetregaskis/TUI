#!/usr/bin/env python3
"""
Unit tests for Tools/package_manifest.py, which the target validators read Package.swift with, and the self-test of
validate-test-boundaries.sh, whose CI step runs the check alone.

    python3 -m unittest discover -s Tools/Dev -p 'test_*.py'

Here, as Tools/ itself has no suite of its own that CI runs. No toolchain.
"""

import importlib.util
import json
import os
import subprocess
import tempfile
import unittest
from unittest import mock

_TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
_SPEC = importlib.util.spec_from_file_location("package_manifest", os.path.join(_TOOLS, "package_manifest.py"))
package_manifest = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(package_manifest)


class TestDumpPackage(unittest.TestCase):
    def asked(self, swift):
        """The command that evaluates the manifest with `$SWIFT` set to `swift`."""
        answer = mock.Mock(returncode=0, stdout='{"targets": []}', stderr="")
        with mock.patch.dict(os.environ, {"SWIFT": swift}), \
                mock.patch.object(package_manifest.subprocess, "run", return_value=answer) as ran:
            self.assertEqual(package_manifest.dump_package([]), {"targets": []})
        return ran.call_args[0][0]

    def test_swift_is_split_as_a_command_line(self):
        dump = ["package", "dump-package"]
        self.assertEqual(self.asked("xcrun --toolchain org.swift.64 swift"),
                         ["xcrun", "--toolchain", "org.swift.64", "swift", *dump])
        self.assertEqual(self.asked("'/My Tools/swift'"), ["/My Tools/swift", *dump])
        self.assertEqual(self.asked(""), ["swift", *dump])

    def test_a_dump_in_a_file_is_read_in_place_of_the_manifest(self):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "dump.json")
            with open(path, "w", encoding="utf-8") as handle:
                json.dump({"targets": [1]}, handle)
            self.assertEqual(package_manifest.dump_package([path]), {"targets": [1]})

    def test_a_manifest_that_cannot_be_read_exits_with_2(self):
        failed = mock.Mock(returncode=1, stdout="", stderr="error")
        with mock.patch.object(package_manifest.subprocess, "run", return_value=failed), \
                mock.patch.object(package_manifest.sys, "stderr"), self.assertRaises(SystemExit) as stopped:
            package_manifest.dump_package([])
        self.assertEqual(stopped.exception.code, 2)


@unittest.skipIf(os.name == "nt", "a shell script")
class TestBoundaries(unittest.TestCase):
    def test_the_boundary_check_finds_each_break_it_looks_for(self):
        script = os.path.join(_TOOLS, "validate-test-boundaries.sh")
        ran = subprocess.run([script, "--self-test"], capture_output=True, text=True)
        self.assertEqual((ran.returncode, ran.stdout), (0, "validate-test-boundaries: self-test passed\n"), ran.stderr)


if __name__ == "__main__":
    unittest.main()
