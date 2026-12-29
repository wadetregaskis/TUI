#!/usr/bin/env python3
"""
Unit tests for Tools/Dev/preflight.py: argument parsing, change classification,
toolchain discovery, mtime touching, explicit skip reporting, and gate execution.

    python3 -m unittest discover -s Tools/Dev -p 'test_*.py'

No builds, no toolchains, under a second.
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
_SPEC = importlib.util.spec_from_file_location("preflight", os.path.join(_HERE, "preflight.py"))
preflight = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(preflight)

_QSPEC = importlib.util.spec_from_file_location("quick", os.path.join(_HERE, "quick.py"))
quick = importlib.util.module_from_spec(_QSPEC)
_QSPEC.loader.exec_module(quick)


class TestParseArgs(unittest.TestCase):
    def test_defaults_and_flags(self):
        self.assertEqual(
            preflight.parse_args([]),
            ({"fast": False, "full": False, "no_tests": False, "linux": False}, None),
        )
        self.assertEqual(
            preflight.parse_args(["--fast", "origin/main"]),
            ({"fast": True, "full": False, "no_tests": False, "linux": False}, "origin/main"),
        )
        self.assertEqual(
            preflight.parse_args(["--full", "--no-tests", "--linux", "HEAD~2"]),
            ({"fast": False, "full": True, "no_tests": True, "linux": True}, "HEAD~2"),
        )

    def test_rejects_invalid_combinations(self):
        self.assertIsInstance(preflight.parse_args(["--fast", "--full"]), str)
        self.assertIsInstance(preflight.parse_args(["--bogus"]), str)
        self.assertIsInstance(preflight.parse_args(["a", "b"]), str)


class TestBase(unittest.TestCase):
    """A BASE that names no commit is refused, not read as "nothing changed"."""

    def refused(self, *argv):
        out = io.StringIO()
        with contextlib.redirect_stdout(out), mock.patch.object(preflight, "run_gates") as gates, \
                mock.patch.object(preflight.quick, "wrong_checkout", return_value=None):
            code = preflight.main(list(argv))
        self.assertEqual(gates.call_count, 0)
        return code, out.getvalue()

    def test_a_forgotten_dash_is_not_a_base(self):
        code, said = self.refused("fast")
        self.assertEqual(code, 2)
        self.assertIn("'fast' is not a commit", said)

    def test_a_mistyped_branch_is_not_a_base(self):
        code, said = self.refused("origin/mian", "--full")
        self.assertEqual(code, 2)
        self.assertIn("'origin/mian' is not a commit", said)

    def test_a_failing_git_diff_is_an_error_not_an_empty_list(self):
        with tempfile.TemporaryDirectory() as empty:
            with self.assertRaises(SystemExit):
                preflight.changed_files("HEAD", repo=empty)
        self.assertIsInstance(preflight.changed_files("HEAD"), list)


class TestClassifyChanges(unittest.TestCase):
    def test_docs_only_change_skips_swift_flags(self):
        changes = preflight.classify_changes(["README.md", "Documentation/README.md"])
        self.assertFalse(changes["swift_sources"])
        self.assertFalse(changes["swift_tests"])
        self.assertFalse(changes["benchmarks"])
        self.assertFalse(changes["docc"])
        self.assertFalse(changes["parity"])
        self.assertEqual(changes["changed_swift"], [])

    def test_sources_tests_docc_and_benchmarks(self):
        changes = preflight.classify_changes([
            "Sources/TUICore/Foo.swift",
            "Tests/TUICoreTests/FooTests.swift",
            "Benchmarks/Bench.swift",
            "Sources/TUI/TUI.docc/Articles/Guide.md",
        ])
        self.assertTrue(changes["swift_sources"])
        self.assertTrue(changes["swift_tests"])
        self.assertTrue(changes["benchmarks"])
        self.assertTrue(changes["docc"])
        self.assertTrue(changes["parity"])
        self.assertEqual(changes["changed_swift"], ["Sources/TUICore/Foo.swift", "Tests/TUICoreTests/FooTests.swift"])


class TestToolchainAndTouch(unittest.TestCase):
    def test_find_toolchain_picks_newest_executable(self):
        with tempfile.TemporaryDirectory() as root:
            for name in ("swift-6.4.0-RELEASE.xctoolchain", "swift-6.4.3-RELEASE.xctoolchain"):
                bin_dir = os.path.join(root, name, "usr", "bin")
                os.makedirs(bin_dir)
                swift = os.path.join(bin_dir, "swift")
                with open(swift, "w", encoding="utf-8") as handle:
                    handle.write("#!/bin/sh\n")
                os.chmod(swift, os.stat(swift).st_mode | stat.S_IXUSR)
            found = preflight.find_toolchain_swift("swift-6.4", search_roots=[root])
            self.assertTrue(found.endswith("swift-6.4.3-RELEASE.xctoolchain/usr/bin/swift"))
            self.assertIsNone(preflight.find_toolchain_swift("swift-9.9", search_roots=[root]))


class TestSwift64GateRemembersWarnings(unittest.TestCase):
    """The Swift 6.4 gate's record of the files that warned: the files the warnings name, kept until it is clean."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.repo = os.path.realpath(folder.name)
        self.marker = os.path.join(self.repo, ".build-preflight-64", ".warned-files")
        self.warned = os.path.join(self.repo, "Sources", "X", "Unchanged.swift")
        os.makedirs(os.path.dirname(self.warned))
        with open(self.warned, "w", encoding="utf-8") as handle:
            handle.write("// a\n")
        os.utime(self.warned, (1_000_000, 1_000_000))
        self.warning = self.warned + ":1:1: warning: expression uses unsafe constructs\n"
        self.changes = {"changed_swift": ["Sources/Y/Changed.swift"], "swift_sources": False, "benchmarks": False}

    def gate(self, build, check="ok"):
        """The gate over a build that returned `build`, the warnings check then saying `check`."""
        with mock.patch.object(preflight, "REPO", self.repo), \
                mock.patch.object(preflight, "find_toolchain_swift", return_value="/fake/swift"), \
                mock.patch.object(preflight.quick, "run", return_value=build), \
                mock.patch.object(preflight, "exec_cmd", return_value=(check, "" if check == "ok" else "exit 1")), \
                contextlib.redirect_stdout(io.StringIO()):
            return preflight.swift64_warnings_gate(self.changes)[0]

    def remembered(self):
        if not os.path.exists(self.marker):
            return None
        with open(self.marker, encoding="utf-8") as handle:
            return handle.read().split()

    def test_a_failed_build_remembers_the_file_that_warned(self):
        # The gate failed on the error and recorded nothing: with the error fixed, the next run did not compile
        # the file that warned, and said "0 warnings".
        failed = self.warning + self.repo + "/Sources/Y/Changed.swift:2:2: error: cannot find 'y' in scope\n"
        self.assertEqual(self.gate((1, failed)), "fail")
        self.assertEqual(self.remembered(), ["Sources/X/Unchanged.swift"])

    def test_the_file_that_warned_is_remembered_not_the_files_that_changed(self):
        self.assertEqual(self.gate((0, self.warning), check="fail"), "fail")
        self.assertEqual(self.remembered(), ["Sources/X/Unchanged.swift"])
        # And is touched before the next build, which a clean one then forgets.
        self.assertEqual(self.gate((0, "Build complete!\n")), "ok")
        self.assertGreater(os.path.getmtime(self.warned), 1_000_000)
        self.assertIsNone(self.remembered())

    def test_a_warning_that_names_no_file_remembers_the_files_that_changed(self):
        self.assertEqual(self.gate((0, "warning: 'tui': found 1 file(s) which are unhandled\n"), check="fail"), "fail")
        self.assertEqual(self.remembered(), ["Sources/Y/Changed.swift"])


class TestRunGatesAndPlan(unittest.TestCase):
    def test_run_gates_stops_on_first_failure_and_reports_skips(self):
        called = []

        def make(name, status, detail=""):
            def _fn():
                called.append(name)
                return status, detail
            return _fn

        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            ok, counts = preflight.run_gates([
                ("first", make("first", "ok")),
                ("second", make("second", "skip", "not installed")),
                ("third", make("third", "fail", "exit 1")),
                ("fourth", make("fourth", "ok")),
            ])
        self.assertFalse(ok)
        self.assertEqual(counts, {"ok": 1, "skip": 1, "fail": 1})
        self.assertEqual(called, ["first", "second", "third"])
        text = out.getvalue()
        self.assertIn("[skip] second", text)
        self.assertIn("not installed", text)
        self.assertIn("[fail] third", text)

    def test_fast_mode_omits_swift_build_and_tests(self):
        opts = {"fast": True, "full": False, "no_tests": False, "linux": False}
        changes = preflight.classify_changes(["Sources/TUICore/A.swift"])
        labels = [label for label, _ in preflight.build_plan(opts, "origin/main", changes)]
        self.assertNotIn("default build (0 warnings)", labels)
        self.assertNotIn("full parallel test suite", labels)

    def test_default_mode_includes_64_wasm_and_tests_for_swift_changes(self):
        opts = {"fast": False, "full": False, "no_tests": False, "linux": False}
        changes = preflight.classify_changes(["Sources/TUICore/A.swift"])
        labels = [label for label, _ in preflight.build_plan(opts, "origin/main", changes)]
        self.assertIn("default build (0 warnings)", labels)
        if preflight.platform.system() == "Darwin":
            self.assertIn("Module map (modulemap.py check)", labels)
            self.assertIn("Public API baseline", labels)
            self.assertIn("SwiftUI compile corpora", labels)
        self.assertIn("Swift 6.4 strict-safety & benchmarks warnings", labels)
        self.assertIn("WebAssembly (wasm32) --build-tests", labels)
        self.assertIn("solver-scope budget (6.2 @ 2000)", labels)
        self.assertIn("full parallel test suite", labels)
        self.assertIn("Stress --check-counts", labels)
        self.assertNotIn("release + Span + DedupCheck + PTY smoke", labels)
        self.assertNotIn("full suite on one task thread", labels)

    def test_full_mode_adds_release_selfcheck_and_linux(self):
        opts = {"fast": False, "full": True, "no_tests": False, "linux": False}
        changes = preflight.classify_changes(["README.md"])
        labels = [label for label, _ in preflight.build_plan(opts, "origin/main", changes)]
        self.assertIn("Static Linux build (no tests)", labels)
        self.assertIn("BodyKeep suites (TUI_KEEP_BODIES=all)", labels)
        self.assertEqual("full suite on one task thread" in labels, preflight.platform.system() == "Darwin")
        self.assertIn("Stress --selfcheck (render memo verified)", labels)
        self.assertIn("release + Span + DedupCheck + PTY smoke", labels)

    def test_tui_view_changes_enable_kept_body_gate(self):
        opts = {"fast": False, "full": False, "no_tests": False, "linux": False}
        core_changes = preflight.classify_changes(["Sources/TUICore/A.swift"])
        self.assertFalse(core_changes["tui_view"])
        self.assertNotIn(
            "BodyKeep suites (TUI_KEEP_BODIES=all)",
            [label for label, _ in preflight.build_plan(opts, "origin/main", core_changes)],
        )
        view_changes = preflight.classify_changes(["Sources/TUIView/Rendering/Renderable.swift"])
        self.assertTrue(view_changes["tui_view"])
        self.assertIn(
            "BodyKeep suites (TUI_KEEP_BODIES=all)",
            [label for label, _ in preflight.build_plan(opts, "origin/main", view_changes)],
        )

    def test_the_kept_body_gate_names_each_suite_as_a_filter_of_its_own(self):
        # As one `A|B|C`, a suite renamed away left the gate passing on the other two.
        with mock.patch.object(preflight, "exec_cmd", return_value=("ok", "")) as ran:
            preflight.kept_body_tests_gate()
        command = ran.call_args[0][0]
        filters = [command[index + 1] for index, word in enumerate(command) if word == "--filter"]
        self.assertEqual(filters, ["StateKeptValueTests", "KeptBodyEnvironmentBoxTests", "BodyKeepTests"])

    def test_a_failed_command_shows_an_error_above_the_end_of_its_output(self):
        # A WebAssembly build's one error stood hundreds of lines above the 25 shown: said twice here, shown once.
        error = "A.swift:1:2: error: no such member"
        output = "\n".join(["first", error, error, *(f"Compiling {n}" for n in range(60)), "error: at the end"])
        with mock.patch.object(preflight.quick, "run", return_value=(1, output)), \
                contextlib.redirect_stdout(io.StringIO()) as shown:
            self.assertEqual(preflight.exec_cmd(["build"]), ("fail", "exit 1"))
        lines = shown.getvalue().splitlines()
        self.assertEqual(lines[0], "    " + error)
        self.assertEqual(len(lines), 26)
        self.assertEqual(lines[-1], "    error: at the end")

    def test_missing_swift64_reports_explicit_skip(self):
        with mock.patch.object(preflight, "find_toolchain_swift", return_value=None):
            status, detail = preflight.swift64_warnings_gate({"changed_swift": [], "swift_sources": True, "benchmarks": False})
        self.assertEqual(status, "skip")
        self.assertIn("swift-6.4", detail)

    def test_unlistable_sdks_fail_rather_than_skip(self):
        # A listing that failed or timed out is not "no SDK installed".
        with mock.patch.object(preflight, "find_toolchain_swift", return_value="/fake/swift"), \
                mock.patch.object(preflight, "installed_sdks", return_value=None):
            for gate in (preflight.wasm_build_gate, preflight.linux_build_gate):
                status, detail = gate()
                self.assertEqual(status, "fail", gate.__name__)
                self.assertIn("sdk list", detail)

    def test_installed_sdks_reports_a_timeout_as_none(self):
        with mock.patch.object(preflight.subprocess, "run", side_effect=preflight.subprocess.TimeoutExpired("swift", 120)):
            self.assertIsNone(preflight.installed_sdks("/fake/swift"))


if __name__ == "__main__":
    unittest.main(verbosity=2)
