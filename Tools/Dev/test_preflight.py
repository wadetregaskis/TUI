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
import re
import shlex
import stat
import sys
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


def options(**given):
    """`parse_args`'s options, all off but the ones named."""
    return {"fast": False, "full": False, "no_tests": False, "linux": False, "allow_skips": False, **given}


class TestParseArgs(unittest.TestCase):
    def test_defaults_and_flags(self):
        self.assertEqual(
            preflight.parse_args([]),
            (options(), None),
        )
        self.assertEqual(
            preflight.parse_args(["--fast", "origin/main"]),
            (options(fast=True), "origin/main"),
        )
        self.assertEqual(
            preflight.parse_args(["--full", "--no-tests", "--linux", "HEAD~2"]),
            (options(full=True, no_tests=True, linux=True), "HEAD~2"),
        )
        self.assertEqual(preflight.parse_args(["--allow-skips"]), (options(allow_skips=True), None))

    def test_rejects_invalid_combinations(self):
        self.assertIsInstance(preflight.parse_args(["--fast", "--full"]), str)
        self.assertIsInstance(preflight.parse_args(["--bogus"]), str)
        self.assertIsInstance(preflight.parse_args(["a", "b"]), str)


class TestBase(unittest.TestCase):
    """A BASE that names no commit is refused, not read as "nothing changed"."""

    def refused(self, *argv):
        out = io.StringIO()
        with contextlib.redirect_stdout(out), mock.patch.object(preflight, "run_gates") as gates, \
                mock.patch.object(preflight.quick.parallel_test(), "wrong_checkout", return_value=None):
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
            # 6.4.10 sorts before 6.4.9 as text, and a snapshot's date after either.
            for name in ("swift-6.4.0-RELEASE.xctoolchain", "swift-6.4.9-RELEASE.xctoolchain",
                         "swift-6.4.10-RELEASE.xctoolchain",
                         "swift-6.4.x-DEVELOPMENT-SNAPSHOT-2026-12-01-a.xctoolchain"):
                bin_dir = os.path.join(root, name, "usr", "bin")
                os.makedirs(bin_dir)
                swift = os.path.join(bin_dir, "swift")
                with open(swift, "w", encoding="utf-8") as handle:
                    handle.write("#!/bin/sh\n")
                os.chmod(swift, os.stat(swift).st_mode | stat.S_IXUSR)
            found = preflight.find_toolchain_swift("swift-6.4", search_roots=[root])
            self.assertTrue(found.endswith("swift-6.4.10-RELEASE.xctoolchain/usr/bin/swift"))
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


class TestKeptBuildFolder(unittest.TestCase):
    """A kept folder's stale objects fail a link for a symbol the change removed; a clean build tells which it is."""

    STALE = "wasm-ld: error: MenusPage.swift.o: undefined symbol: $s8TUIMenus4MenuV5labelACyxq_Gq_yXE_tcfC\n"

    def wasm_gate(self, *builds):
        """The WebAssembly gate over `builds`, each (exit code, output): (status, builds run, whether each found the
        objects of the run before, what it printed)."""
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        stale = os.path.join(folder.name, ".build-preflight-wasm", "MenusPage.swift.o")
        os.makedirs(os.path.dirname(stale))
        with open(stale, "w", encoding="utf-8"):
            pass
        found, answers = [], list(builds)

        def run(command, environment=None, light=False):
            found.append(os.path.exists(stale))
            return answers.pop(0)

        said = io.StringIO()
        with mock.patch.object(preflight, "REPO", folder.name), \
                mock.patch.object(preflight, "find_toolchain_swift", return_value="/T/swift-6.3.3-RELEASE.xctoolchain/usr/bin/swift"), \
                mock.patch.object(preflight, "installed_sdks", return_value={"swift-6.3.3-RELEASE_wasm"}), \
                mock.patch.object(preflight.quick, "run", run), contextlib.redirect_stdout(said):
            status, _ = preflight.wasm_build_gate()
        return status, found, said.getvalue()

    def test_an_undefined_symbol_at_link_is_built_again_from_nothing(self):
        status, found, said = self.wasm_gate((1, self.STALE), (0, "Build complete!\n"))
        self.assertEqual((status, found), ("ok", [True, False]))
        self.assertIn(".build-preflight-wasm may hold stale objects", said)

    def test_a_symbol_missing_from_a_clean_build_fails(self):
        status, found, said = self.wasm_gate((1, self.STALE), (1, self.STALE))
        self.assertEqual((status, found), ("fail", [True, False]))
        self.assertIn("    " + self.STALE.strip(), said)

    def test_any_other_failure_is_reported_at_once_and_keeps_the_folder(self):
        status, found, _ = self.wasm_gate((1, "A.swift:1:2: error: cannot find 'y' in scope\n"))
        self.assertEqual((status, found), ("fail", [True]))

    def test_every_linkers_wording_is_known(self):
        for line in ("Undefined symbols for architecture arm64:", "ld.lld: error: undefined symbol: main",
                     "a.o: in function `f': undefined reference to `g'"):
            self.assertTrue(preflight.UNDEFINED_SYMBOL.search(line), line)

    def release_gate(self, *builds, bin_path=None):
        """`release_and_dedup_gate` over `builds`, each (exit code, output): (result, builds seen, debug kept, text)."""
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        release_dir = os.path.join(folder.name, ".build", "arm64-apple-macosx", "release")
        stale = os.path.join(release_dir, "Foo.swift.o")
        debug_kept = os.path.join(folder.name, ".build", "arm64-apple-macosx", "debug", "Keep.swift.o")
        os.makedirs(release_dir)
        os.makedirs(os.path.dirname(debug_kept))
        for path in (stale, debug_kept):
            with open(path, "w", encoding="utf-8"):
                pass
        found, answers = [], list(builds)
        shown = mock.Mock(returncode=0, stdout=(bin_path(folder.name) if bin_path else release_dir) + "\n", stderr="")

        def run(command, environment=None, light=False):
            if "build" in command:
                found.append(os.path.exists(stale))
                return answers.pop(0)
            return 0, ""

        said = io.StringIO()
        with mock.patch.object(preflight, "REPO", folder.name), \
                mock.patch.object(preflight.platform, "system", return_value="Darwin"), \
                mock.patch.object(preflight.subprocess, "run", return_value=shown), \
                mock.patch.object(preflight.quick, "run", run), contextlib.redirect_stdout(said):
            result = preflight.release_and_dedup_gate()
        return result, found, os.path.exists(debug_kept), said.getvalue()

    def test_release_undefined_symbol_wipes_release_dir_and_retries_once(self):
        undefined = "Undefined symbols for architecture arm64:\n  \"_old\", referenced from:\n"
        (status, _), found, debug_kept, said = self.release_gate((1, undefined), (0, "Build complete!\n"))
        self.assertEqual((status, found, debug_kept), ("ok", [True, False], True))
        self.assertIn(".build/arm64-apple-macosx/release may hold stale objects", said)

    def test_release_undefined_symbol_still_fails_if_clean_rebuild_fails(self):
        undefined = "Undefined symbols for architecture arm64:\n  \"_missing\", referenced from:\n"
        (status, detail), found, debug_kept, said = self.release_gate((1, undefined), (1, undefined))
        self.assertEqual((status, found, debug_kept), ("fail", [True, False], True))
        self.assertIn("release build", detail)
        self.assertIn("    Undefined symbols for architecture arm64:", said)

    def test_release_other_failure_keeps_release_dir(self):
        (status, _), found, debug_kept, _ = self.release_gate((1, "A.swift:1:2: error: cannot find 'y' in scope\n"))
        self.assertEqual((status, found, debug_kept), ("fail", [True], True))

    def test_release_bin_dir_refuses_path_outside_build_folder(self):
        undefined = "Undefined symbols for architecture arm64:\n  \"_missing\", referenced from:\n"
        (status, _), found, debug_kept, _ = self.release_gate(
            (1, undefined),
            bin_path=lambda root: os.path.join(root, "Sources"),
        )
        self.assertEqual((status, found, debug_kept), ("fail", [True], True))


class TestSwiftNamed(unittest.TestCase):
    """What the default build's swift built is what the gates after it check, `$SWIFT` or not."""

    NAMED = ["xcrun", "--toolchain", "org.swift.640", "swift"]

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.bin = os.path.join(folder.name, "out", "Products", "Debug")
        self.shown = mock.Mock(returncode=0, stdout=self.bin + "\n", stderr="")

    def commands(self, gate):
        """What `gate` runs, with `$SWIFT` naming a toolchain whose products are in `self.bin`."""
        ran = []

        def run(command, environment=None, light=False):
            ran.append(command)
            return 0, ""

        with mock.patch.dict(os.environ, {"SWIFT": " ".join(self.NAMED), "TUI_RUN_WRAPPER": ""}), \
                mock.patch.object(preflight.quick, "run", run), \
                mock.patch.object(preflight.subprocess, "run", return_value=self.shown) as asked:
            result = gate()
        self.asked = [call[0][0] for call in asked.call_args_list]
        return result, ran

    def test_stress_is_the_one_that_swift_built(self):
        for gate in (preflight.stress_counts_gate, preflight.stress_selfcheck_gate):
            (status, detail), ran = self.commands(gate)
            self.assertEqual((status, ran), ("fail", []))  # not another build's, when this one made none
            self.assertIn("(build first)", detail)
        os.makedirs(self.bin)
        stress = os.path.join(self.bin, "Stress")
        with open(stress, "w", encoding="utf-8"):
            pass
        for gate in (preflight.stress_counts_gate, preflight.stress_selfcheck_gate):
            (status, _), ran = self.commands(gate)
            self.assertEqual(status, "ok")
            self.assertEqual(self.asked, [self.NAMED + ["build", "--show-bin-path"]])
            self.assertEqual(ran[0][ran[0].index("--binary") + 1], stress)

    def test_a_swift_that_cannot_say_where_fails_the_gate(self):
        self.shown = mock.Mock(returncode=1, stdout="", stderr="error: no such toolchain\n")
        (status, detail), _ = self.commands(preflight.stress_counts_gate)
        self.assertEqual(status, "fail")
        self.assertIn("no such toolchain", detail)

    def test_the_builds_of_later_gates_are_by_that_swift(self):
        self.shown.stdout = "Apple Swift version 6.2.4 (swift-6.2.4-RELEASE)\n"
        for gate in (preflight.release_and_dedup_gate, lambda: preflight.solver_scope_gate(2000)):
            _, ran = self.commands(gate)
            builds = [command for command in ran if "build" in command]
            self.assertTrue(builds)
            for command in builds:
                self.assertEqual(command[:5], self.NAMED + ["build"])


class TestSolverScopes(unittest.TestCase):
    def test_the_caps_are_cis(self):
        lanes = """
          - name: "macOS 15"
            swift: ""
            solver_scopes: 1900
          - name: "macOS 26"
            swift: ""
          - name: "macOS 27"
            swift: "6.4"
            # A note.
            solver_scopes: 1600
"""
        with mock.patch.object(preflight.quick, "workflow", return_value=lanes):
            self.assertEqual(preflight.solver_scope_caps(), {"6.2": 1900, "6.4": 1600})
        self.assertEqual(set(preflight.solver_scope_caps()), {"6.2", "6.4"})

    def test_six_fours_cap_is_checked_with_six_four(self):
        swift = "/T/swift-6.4.4-RELEASE.xctoolchain/usr/bin/swift"
        with mock.patch.object(preflight, "find_toolchain_swift", return_value=swift), \
                mock.patch.object(preflight.quick, "run", return_value=(0, "")) as ran:
            self.assertEqual(preflight.solver_scope_gate_64(1500)[0], "ok")
        command = ran.call_args[0][0]
        self.assertEqual((command[0], command[-1]), (swift, "-solver-scope-threshold=1500"))

    def test_six_twos_cap_is_not_checked_with_six_four(self):
        # It bounds almost nothing there, under a label that said 6.2.
        def gate(version):
            shown = mock.Mock(stdout=f"Apple Swift version {version} (swift-{version}-RELEASE)\n")
            with mock.patch.object(preflight.subprocess, "run", return_value=shown), \
                    mock.patch.object(preflight.quick, "run", return_value=(0, "")) as ran:
                return preflight.solver_scope_gate(2000)[0], ran.called

        self.assertEqual(gate("6.4.4"), ("skip", False))
        self.assertEqual(gate("6.2.4"), ("ok", True))


class TestSameChecksAsCI(unittest.TestCase):
    """What CI's `lint` job checks, preflight's fast gates check, and the other way: a commit that passed here once
    failed there, or the other way, for a check only one of them had."""

    # Preflight's alone, each until CI has a step for it.
    LOCAL_ONLY = {
        ("tests", "Tools/Apps"),
        ("tests", "Tools/SwiftTUIComparison"),
        ("Tools/validate-test-boundaries.sh", "--self-test"),  # Tools/Dev's tests run it in CI
    }

    @staticmethod
    def check(words):
        """A command as what it checks: ("tests", folder), or the script and its arguments."""
        words = [word for word in words if word not in ("python3", sys.executable, "-q", "-I")]
        if words[:3] == ["-m", "unittest", "discover"]:
            return "tests", words[words.index("-s") + 1]
        if os.path.basename(words[0]) == "swiftlint":
            return ("swiftlint",)
        return (words[0].removeprefix("./"), *words[1:])

    def cis(self, text):
        """The checks in `text`, some of ci.yml: its commands that run a tool of TUI's, or SwiftLint."""
        commands = re.findall(r"(?m)^ +(?:(?:- )?run: )?((?:python3 (?:-I )?(?:-m unittest|Tools/)|(?:\./)?Tools/|swiftlint ).*)$",
                              text)
        return {self.check(shlex.split(command)) for command in commands
                if not command.startswith("Tools/ci-apt-install.sh")}

    def preflights(self):
        ran = []

        def run(command, environment=None, light=False):
            ran.append(command)
            return 0, ""

        with mock.patch.object(preflight.quick, "run", run), \
                mock.patch.object(preflight.quick, "swiftlint_problem", return_value=None), \
                mock.patch.object(preflight.platform, "system", return_value="Darwin"):
            for _, gate in preflight.fast_gates("HEAD", full=True):
                gate()
        return {self.check(command) for command in ran}

    def test_each_has_the_others_checks(self):
        workflow, mine = preflight.quick.workflow(), self.preflights()
        lint = self.cis(re.search(r"(?ms)^  lint:\n(.*?)^  \w+:\n", workflow)[1])
        self.assertGreater(len(lint), 20)
        self.assertEqual(lint - mine, set(), "in CI's lint job, and not in preflight's fast_gates")
        self.assertEqual(mine - self.cis(workflow) - self.LOCAL_ONLY, set(),
                         "in preflight's fast_gates, and in no step of ci.yml")

    def test_every_suite_under_tools_is_run(self):
        run = self.preflights()
        for folder in ("Tools", "Tools/Apps", "Tools/Dev", "Tools/ParallelTest", "Tools/Profiling", "Tools/SwiftTUIComparison"):
            self.assertIn(("tests", folder), run)

    def test_the_suites_run_as_cis_do(self):
        # Tools/Profiling's drive of a built Example is skipped in CI, being timed; here it failed on a busy machine.
        with mock.patch.object(preflight.quick, "run", return_value=(0, "")) as ran:
            self.assertEqual(preflight.python_tests_gate()[0], "ok")
        self.assertEqual({call[0][1].get("CI") for call in ran.call_args_list}, {"true"})

    def test_none_waits_for_a_turn_to_build(self):
        # A check of 1.3 s once waited nine minutes for a slot of a machine-wide TUI_RUN_WRAPPER.
        waited = []

        def run(command, environment=None, light=False):
            if not light:
                waited.append(command)
            return 0, ""

        with mock.patch.object(preflight.quick, "run", run), \
                mock.patch.object(preflight.quick, "swiftlint_problem", return_value=None), \
                mock.patch.object(preflight.platform, "system", return_value="Darwin"):
            for full in (True, False):
                for _, gate in preflight.fast_gates("HEAD", full):
                    gate()
        self.assertEqual(waited, [])

    def test_no_xcode_to_compare_the_prose_with_is_an_absence(self):
        said = "apple_prose_check: no Xcode macOS SDK with SwiftUI's .swiftdoc found; nothing to compare with, skipping."
        with mock.patch.object(preflight.quick, "run", return_value=(0, said)):
            self.assertEqual(preflight.apple_prose_gate(), ("absent", said))


class TestGermanGate(unittest.TestCase):
    def test_it_runs_in_german_and_a_failure_is_only_a_note(self):
        for answer, expected in (((0, ""), "ok"), ((1, "a suite failed"), "note")):
            with mock.patch.object(preflight.quick, "run", return_value=answer) as ran, \
                    contextlib.redirect_stdout(io.StringIO()):
                status, detail = preflight.german_tests_gate()
            self.assertEqual(status, expected)
            environment = ran.call_args[0][1]
            self.assertEqual((environment["LANGUAGE"], environment["LC_ALL"]), ("de", "de_DE.UTF-8"))
        self.assertIn(".rendersEnglishUI", detail)


class TestCheckedGate(unittest.TestCase):
    def test_the_check_runs_only_after_its_self_test_passes(self):
        def gate(*answers):
            with mock.patch.object(preflight, "exec_cmd", side_effect=answers) as ran:
                return preflight.checked("Tools/check-x.py")(), [call[0][0][1:] for call in ran.call_args_list]

        self.assertEqual(gate(("ok", ""), ("ok", "")),
                         (("ok", ""), [["Tools/check-x.py", "--self-test"], ["Tools/check-x.py"]]))
        self.assertEqual(gate(("fail", "exit 1")), (("fail", "self-test failed"), [["Tools/check-x.py", "--self-test"]]))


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
            ok, counts, unchecked, _ = preflight.run_gates([
                ("first", make("first", "ok")),
                ("second", make("second", "skip", "nothing changed")),
                ("third", make("third", "fail", "exit 1")),
                ("fourth", make("fourth", "ok")),
            ])
        self.assertFalse(ok)
        self.assertEqual(counts, {"ok": 1, "skip": 1, "absent": 0, "fail": 1})
        self.assertEqual(unchecked, [])
        self.assertEqual(called, ["first", "second", "third"])
        text = out.getvalue()
        self.assertIn("[skip  ] second", text)
        self.assertIn("nothing changed", text)
        self.assertIn("[fail  ] third", text)

    def test_fast_mode_omits_swift_build_and_tests(self):
        opts = options(fast=True)
        changes = preflight.classify_changes(["Sources/TUICore/A.swift"])
        labels = [label for label, _ in preflight.build_plan(opts, "origin/main", changes)]
        self.assertNotIn("default build (0 warnings)", labels)
        self.assertNotIn("full parallel test suite", labels)

    def test_default_mode_includes_64_wasm_and_tests_for_swift_changes(self):
        opts = options()
        changes = preflight.classify_changes(["Sources/TUICore/A.swift"])
        labels = [label for label, _ in preflight.build_plan(opts, "origin/main", changes)]
        self.assertIn("default build (0 warnings)", labels)
        if preflight.platform.system() == "Darwin":
            self.assertIn("Module map (modulemap.py check)", labels)
            self.assertIn("Public API baseline", labels)
            self.assertIn("SwiftUI compile corpora", labels)
        self.assertIn("Swift 6.4 strict-safety & benchmarks warnings", labels)
        self.assertIn("WebAssembly (wasm32) --build-tests", labels)
        self.assertEqual([label for label in labels if label.startswith("solver-scope")],
                         ["solver-scope budget (6.4 @ 1500)", "solver-scope budget (6.2 @ 2000)"])
        self.assertIn("full parallel test suite", labels)
        self.assertIn("Stress --check-counts", labels)
        self.assertNotIn("release + Span + DedupCheck + PTY smoke", labels)
        self.assertNotIn("full suite on one task thread", labels)

    def labels(self, *files, **opts):
        """The labels of the plan for a change of `files` alone, on a Mac."""
        with mock.patch.object(preflight.platform, "system", return_value="Darwin"):
            plan = preflight.build_plan(options(**opts), "origin/main", preflight.classify_changes(list(files)))
        return [label for label, _ in plan], dict(plan)

    def test_a_change_to_what_a_gate_reads_runs_that_gate(self):
        # Each of these alone once ran the fast gates and "no Swift files changed".
        for path, called_for in {
            "Tools/APIParity/parity-map.json": ["SwiftUI API parity", "SwiftUI compile corpora"],
            "Tools/APIParity/baseline.json": ["SwiftUI API parity"],
            "Tools/APIParity/CompileCorpus.swift": ["SwiftUI compile corpora"],
            "Tools/Release/api-baseline/TUICore.txt": ["Public API baseline"],
            "Tools/ModuleMap/rules.json": ["Module map (modulemap.py check)"],
            "Tools/ParallelTest/parallel_test.py": ["full parallel test suite"],
            "Tools/Stress/selfcheck-sharded.sh": ["Stress --check-counts"],
            "Tools/Smoke/pty_harness.py": ["PTY smoke (quick)"],
            "Sources/Example/ContentView.swift": ["PTY smoke (quick)", "full parallel test suite"],
        }.items():
            labels, plan = self.labels(path)
            for label in called_for:
                self.assertIn(label, labels, path)
                self.assertLess(labels.index("default build (0 warnings)"), labels.index(label), path)
                self.assertNotIn(label, plan.get("gates not called for", lambda: ("", ""))()[1], path)

    def test_a_tools_notes_and_tests_call_for_no_build(self):
        for path in ("Tools/ModuleMap/README.md", "Tools/ParallelTest/test_parallel_test.py", "README.md"):
            self.assertNotIn("default build (0 warnings)", self.labels(path)[0], path)

    def test_a_changed_lint_rule_lints_the_whole_tree(self):
        # The files a new rule flags are the ones that did not change.
        for opts in ({}, {"fast": True}):
            self.assertIn("swiftlint --strict (full)", self.labels(".swiftlint.yml", **opts)[0])
            self.assertNotIn("swiftlint --strict (full)", self.labels("README.md", **opts)[0])

    def test_the_skip_line_names_the_gates_left_out(self):
        labels, plan = self.labels("README.md")
        status, detail = plan["gates not called for"]()
        self.assertEqual(status, "skip")
        for label in ("default build (0 warnings)", "WebAssembly (wasm32) --build-tests", "full parallel test suite"):
            self.assertIn(label, detail)
            self.assertNotIn(label, labels)
        # What only --full runs is the mode's to leave out, and --full leaves nothing out.
        self.assertNotIn("full suite on one task thread", detail)
        self.assertNotIn("gates not called for", self.labels("README.md", full=True)[0])

    def test_full_mode_adds_release_selfcheck_and_linux(self):
        opts = options(full=True)
        changes = preflight.classify_changes(["README.md"])
        labels = [label for label, _ in preflight.build_plan(opts, "origin/main", changes)]
        self.assertIn("Static Linux build (no tests)", labels)
        self.assertIn("BodyKeep suites (TUI_KEEP_BODIES=all)", labels)
        self.assertEqual("full suite on one task thread" in labels, preflight.platform.system() == "Darwin")
        self.assertEqual("full suite in German" in labels, preflight.platform.system() != "Windows")
        self.assertIn("Stress --selfcheck (render memo verified)", labels)
        self.assertIn("release + Span + DedupCheck + PTY smoke", labels)

    def test_tui_view_changes_enable_kept_body_gate(self):
        opts = options()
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

    def test_a_missing_toolchain_is_absent_not_a_skip(self):
        with mock.patch.object(preflight, "find_toolchain_swift", return_value=None):
            status, detail = preflight.swift64_warnings_gate({"changed_swift": [], "swift_sources": True, "benchmarks": False})
            self.assertEqual(preflight.wasm_build_gate()[0], "absent")
            self.assertEqual(preflight.linux_build_gate()[0], "absent")
        self.assertEqual(status, "absent")
        self.assertIn("swift-6.4", detail)

    def test_each_sdk_is_the_toolchains_own(self):
        # The gate asked for 6.3.3's SDK by name, so with 6.3.4 installed it skipped itself: "not installed".
        def sdk_built_with(gate, release, listed):
            swift = f"/T/swift-{release}-RELEASE.xctoolchain/usr/bin/swift"
            with mock.patch.object(preflight, "find_toolchain_swift", return_value=swift), \
                    mock.patch.object(preflight, "installed_sdks", return_value=listed), \
                    mock.patch.object(preflight.quick, "run", return_value=(0, "")) as ran:
                status, detail = gate()
            if not ran.called:
                return status, detail
            command = ran.call_args[0][0]
            return status, command[command.index("--swift-sdk") + 1]

        wasm = {"swift-6.3.4-RELEASE_wasm", "swift-6.3.4-RELEASE_wasm-embedded", "swift-6.4.4-RELEASE_wasm"}
        self.assertEqual(sdk_built_with(preflight.wasm_build_gate, "6.3.4", wasm), ("ok", "swift-6.3.4-RELEASE_wasm"))
        status, detail = sdk_built_with(preflight.wasm_build_gate, "6.3.5", wasm)
        self.assertEqual(status, "absent")
        self.assertIn("swift-6.3.5-RELEASE_wasm", detail)
        linux = {"swift-6.4.4-RELEASE_static-linux-0.1.0", "swift-6.5.0-RELEASE_static-linux-0.1.0"}
        self.assertEqual(sdk_built_with(preflight.linux_build_gate, "6.4.4", linux),
                         ("ok", "swift-6.4.4-RELEASE_static-linux-0.1.0"))
        self.assertEqual(sdk_built_with(preflight.linux_build_gate, "6.4.3", linux)[0], "absent")

    def run_main(self, gates, *argv, environ=None):
        """`main` over `gates` in place of the plan: (exit code, its last line)."""
        said = io.StringIO()
        with contextlib.redirect_stdout(said), mock.patch.object(preflight, "build_plan", return_value=gates), \
                mock.patch.object(preflight.quick.parallel_test(), "wrong_checkout", return_value=None), \
                mock.patch.dict(os.environ, {"TUI_PREFLIGHT_ALLOW_SKIPS": "", **(environ or {})}):
            code = preflight.main([*argv, "HEAD"])
        return code, said.getvalue().splitlines()[-1]

    def test_what_could_not_be_checked_fails_and_is_named_on_the_last_line(self):
        # "preflight ok (22 ok, 2 skipped, …)" was read as "Swift 6.4 and wasm32 checked".
        ran = []
        gates = [
            ("Swift 6.4 warnings", lambda: ("absent", "no swift-6.4*.xctoolchain installed")),
            ("the one after", lambda: (ran.append(1), ("ok", ""))[1]),
        ]
        code, last = self.run_main(gates)
        self.assertEqual((code, ran), (1, [1]))
        self.assertTrue(last.startswith("preflight FAILED, NOT CHECKED: Swift 6.4 warnings (install"), last)
        self.assertIn("--allow-skips", last)
        for argv, environ in ((["--allow-skips"], {}), ([], {"TUI_PREFLIGHT_ALLOW_SKIPS": "1"})):
            code, last = self.run_main(gates, *argv, environ=environ)
            self.assertEqual(code, 0)
            self.assertTrue(last.startswith("preflight ok, NOT CHECKED: Swift 6.4 warnings (1 ok"), last)

    def test_counts_that_improved_are_told_on_the_last_line(self):
        # Stress printed them, and a passing gate's output is thrown away: four commits' gains went unrecorded.
        def gate(summary, code=0):
            with mock.patch.object(preflight, "built_product", return_value=("/b/Stress", None)), \
                    mock.patch.object(preflight.quick, "run", return_value=(code, summary + "\n9 s for check-counts\n")):
                return self.run_main([("Stress --check-counts", preflight.stress_counts_gate)])

        matched = "check-counts: all 300 cases match X.txt in 4 shards"
        code, last = gate(matched + "; 12 counts improved, re-record to keep them")
        self.assertEqual(code, 0)
        self.assertTrue(last.startswith("preflight ok; 12 Stress counts improved: re-record RecordedCounts.txt"), last)
        self.assertTrue(gate(matched)[1].startswith("preflight ok (1 ok"))
        self.assertEqual(gate("check-counts: FAILED", code=1)[0], 1)

    def test_slack_in_a_ratchet_is_told_on_the_last_line(self):
        def gate(said, code=0):
            with mock.patch.object(preflight.quick, "run", side_effect=[(0, ""), (code, said)]):
                return self.run_main([("ratchets (self-test + check)", preflight.ratchets_gate)])

        code, last = gate("0 @safe exceptions, at the limit.\n"
                          "6 sleeps in tests, under the limit of 7: lower it in Tools/check-ratchets.py.\n")
        self.assertEqual(code, 0)
        self.assertIn("lower the limit in Tools/check-ratchets.py: 6 sleeps in tests (limit 7)", last)
        self.assertTrue(gate("7 sleeps in tests, at the limit.\n")[1].startswith("preflight ok (1 ok"))
        self.assertEqual(gate("error: 8 sleeps in tests, and the limit is 7: wait.\n", code=1)[0], 1)

    def test_nothing_to_check_still_passes(self):
        code, last = self.run_main([("Swift builds & tests", lambda: ("skip", "no Swift files changed"))])
        self.assertEqual(code, 0)
        self.assertTrue(last.startswith("preflight ok (0 ok, 1 skipped, 0 not installed"), last)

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
