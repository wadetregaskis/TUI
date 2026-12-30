#!/usr/bin/env python3
"""
Unit tests for quick.py's verdicts: what it calls a pass, on output written here.

    python3 -m unittest discover -s Tools/Dev -p 'test_*.py'

No build, no toolchain. Every case is a way quick.py once printed a pass, or
nothing at all, for a run that did not happen (H-56).
"""

import contextlib
import importlib.util
import io
import os
import subprocess
import tempfile
import unittest
from unittest import mock

_HERE = os.path.dirname(os.path.abspath(__file__))
_SPEC = importlib.util.spec_from_file_location("quick", os.path.join(_HERE, "quick.py"))
quick = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(quick)


def run_output(summary, groups=(), problems=()):
    """parallel_test.py's output, from its own line shapes."""
    lines = ["parallel-test: 3 tests in 2 suites, 2 processes", ""]
    lines += ["  group %s: %5d tests    0.50s wall     1.0s cpu  %s" % g for g in groups]
    lines += ["", summary]
    lines += ["  RECONCILIATION: %s" % p for p in problems]
    return "\n".join(lines) + "\n"


class TestVerdict(unittest.TestCase):
    def test_a_passing_run_passes_with_its_count(self):
        out = run_output("parallel-test: 14 tests in 3 suites passed in 1.20s across 2 processes "
                         "(1.50s end to end, 2.0 cpu-s, 1.7x cores) with 0 known issues",
                         [("g0", 7, "ok"), ("g1", 7, "ok")])
        self.assertEqual(quick.test_verdict(0, out), (True, ["tests ok (14)"]))

    def test_one_test_is_counted_too(self):
        # parallel_test says "1 test in 1 suite"; this once read as no summary at all.
        out = run_output("parallel-test: 1 test in 1 suite passed in 0.20s across 1 process "
                         "(0.50s end to end, 0.2 cpu-s, 1.0x cores) with 0 known issues", [("g0", 1, "ok")])
        self.assertEqual(quick.test_verdict(0, out), (True, ["tests ok (1)"]))

    def test_a_group_that_ran_fewer_tests_than_planned_fails(self):
        # Every group printed ok, and the only problems were RECONCILIATION lines: the waiver passed this.
        out = run_output("parallel-test: 10 tests in 2 suites FAILED in 1.20s across 1 process "
                         "(1.50s end to end, 2.0 cpu-s, 1.7x cores) with 0 known issues",
                         [("g0", 10, "ok")],
                         ["group g0 ran 10 tests, the partition predicted 14",
                          "union 10 of 14 expected — 4 missing, 0 extra, 0 duplicated"])
        ok, lines = quick.test_verdict(1, out)
        self.assertFalse(ok)
        self.assertEqual(lines[-1], "tests FAILED (10)")

    def test_a_group_that_ran_more_tests_than_planned_fails(self):
        out = run_output("parallel-test: 3 tests in 1 suite FAILED in 0.20s across 1 process "
                         "(0.50s end to end, 0.2 cpu-s, 1.0x cores) with 0 known issues",
                         [("g0-TUIViewTests", 3, "ok")],
                         ["group g0-TUIViewTests ran 3 tests, the partition predicted 1"])
        self.assertFalse(quick.test_verdict(1, out)[0])

    def test_no_test_run_is_never_a_pass(self):
        out = run_output("parallel-test: 0 tests in 0 suites passed in 0.00s across 1 process "
                         "(0.10s end to end, 0.0 cpu-s, 0.0x cores) with 0 known issues")
        ok, lines = quick.test_verdict(0, out)
        self.assertFalse(ok)
        self.assertEqual(lines[-1], "tests FAILED (0): no test ran")
        self.assertNotIn("tests ok (0)", lines)

    def test_a_filter_matching_nothing_fails(self):
        out = "parallel-test: --filter 'NoSuchSuite' matched no tests\n"
        ok, lines = quick.test_verdict(1, out)
        self.assertFalse(ok)
        self.assertEqual(lines[-1], "tests FAILED (?)")
        self.assertIn("matched no tests", "\n".join(lines))


def make_checkouts(test):
    """Two fresh git checkouts, each with a subdirectory, removed after the test."""
    folder = tempfile.TemporaryDirectory()
    test.addCleanup(folder.cleanup)
    trees = []
    for name in ("main", "worktree"):
        path = os.path.realpath(os.path.join(folder.name, name))
        os.makedirs(os.path.join(path, "Tools", "Dev"))
        subprocess.run(["git", "init", "-q", path], check=True)
        trees.append(path)
    return trees


class TestTree(unittest.TestCase):
    """Which checkout this is comes from parallel_test.py, whose tests hold the cases (`TestCheckout`)."""

    def test_the_guard_is_parallel_tests_own(self):
        # Two copies of it once had to agree.
        self.assertFalse(hasattr(quick, "wrong_checkout"))
        with mock.patch.object(quick.parallel_test(), "wrong_checkout", return_value="not this one") as asked, \
                contextlib.redirect_stdout(io.StringIO()) as said:
            self.assertEqual(quick.main(["build"]), 2)
        asked.assert_called_once_with(os.getcwd(), quick.REPO)
        self.assertEqual(said.getvalue(), "quick.py: not this one\n")

    def test_the_verdict_names_the_tree_and_its_head(self):
        main, _ = make_checkouts(self)
        self.assertEqual(quick.parallel_test().describe_tree(main), main)  # no commit yet: git cannot say
        subprocess.run(["git", "-C", main, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q",
                        "--allow-empty", "-m", "x"], check=True)
        head = subprocess.run(["git", "-C", main, "rev-parse", "--short", "HEAD"], capture_output=True,
                              text=True).stdout.strip()
        self.assertEqual(quick.parallel_test().describe_tree(main), "%s @ %s" % (main, head))
        out = run_output("parallel-test: 2 tests in 1 suite passed in 0.20s across 1 process "
                         "(0.50s end to end, 0.2 cpu-s, 1.0x cores) with 0 known issues", [("g0", 2, "ok")])
        self.assertEqual(quick.test_verdict(0, out, " in " + quick.parallel_test().describe_tree(main))[1][-1],
                         "tests ok (2) in %s @ %s" % (main, head))


def commit(repo, message):
    subprocess.run(["git", "-C", repo, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q",
                    "--allow-empty", "-m", message], check=True)
    return subprocess.run(["git", "-C", repo, "rev-parse", "HEAD"], capture_output=True,
                          text=True).stdout.strip()


class TestSaysWhatItSkipped(unittest.TestCase):
    """Nothing is skipped or misread silently (H-56, TOOLS-14)."""

    def quietly(self, call):
        out = io.StringIO()
        # No record of warned files but a test's own: the checkout's is a real build's.
        with contextlib.redirect_stdout(out), mock.patch.object(quick, "where", lambda: ""), \
                tempfile.TemporaryDirectory() as nowhere, \
                mock.patch.object(quick, "WARNED", os.path.join(nowhere, ".warned-files")):
            result = call()
        return result, out.getvalue().splitlines()

    def test_a_warning_fails_the_build_and_the_tests_say_they_did_not_run(self):
        built = (0, "/x/Sources/A.swift:1:1: warning: unused\nBuild complete!\n")
        with mock.patch.object(quick, "run", side_effect=[built]) as run:
            ok, lines = self.quietly(lambda: quick.test(["SuiteA"]))
        self.assertFalse(ok)
        self.assertEqual(run.call_count, 1)
        self.assertEqual(lines[-2:], ["build FAILED (1 warning)", "tests not run: the build failed"])

    def test_a_clean_build_is_ok(self):
        with mock.patch.object(quick, "run", return_value=(0, "Build complete!\n")):
            ok, lines = self.quietly(quick.build)
        self.assertEqual((ok, lines), (True, ["build ok"]))

    def test_the_build_gets_the_fixed_environment_and_the_tests_the_callers(self):
        # A build in the caller's environment re-planned whenever that changed, and half of those re-plans
        # recompiled every module (REPLAN, 2026-11-29).
        caller = {"HOME": "/h", "PATH": os.environ.get("PATH", ""), "TUI_REDUCE_MOTION": "1", "TUI_CONFIG_DIR": "/c"}
        passed = (0, "parallel-test: 3 tests in 1 suite passed in 0.10s across 1 process\n")
        with mock.patch.object(quick, "env", return_value=caller), \
                mock.patch.dict(os.environ, {"TUI_RUN_WRAPPER": "", "SWIFT": ""}), \
                mock.patch.object(quick, "run", side_effect=[(0, "Build complete!\n"), passed]) as run:
            ok, _ = self.quietly(lambda: quick.test(["SuiteA"]))
        self.assertTrue(ok)
        (build_command, build_environment), _ = run.call_args_list[0]
        self.assertEqual(build_command[:2], ["swift", "build"])
        self.assertEqual(build_environment, quick.parallel_test().build_environment(["swift"], caller))
        self.assertNotIn("TUI_REDUCE_MOTION", build_environment)
        self.assertEqual(run.call_args_list[1][0][1:], ())  # the test step: env() as it was, the caller's

    def test_the_build_is_by_the_swift_the_tests_will_ask_for_their_binaries(self):
        # parallel_test.py asks `$SWIFT` where the test binaries are. Built with plain `swift` while `$SWIFT`
        # named another toolchain, the suite ran from that one's build directory: an older build, or none.
        named = ["xcrun", "--toolchain", "org.swift.64", "swift"]
        with mock.patch.dict(os.environ, {"TUI_RUN_WRAPPER": "", "SWIFT": " ".join(named)}), \
                mock.patch.object(quick, "run", return_value=(0, "Build complete!\n")) as run:
            ok, _ = self.quietly(quick.build)
        self.assertTrue(ok)
        command, environment = run.call_args[0]
        self.assertEqual(command[:6], named + ["build", "--build-tests"])
        self.assertEqual(environment, quick.parallel_test().build_environment(named, quick.env()))

    def test_each_suite_named_is_a_filter_of_its_own(self):
        # Joined into one `A|B`, a suite that selects nothing (a typo, a suite since renamed) hid behind one that
        # does: parallel_test.py refuses a filter that matches no test, and can only tell them apart if given apart.
        passed = (0, "parallel-test: 3 tests in 1 suite passed in 0.10s across 1 process\n")
        with mock.patch.object(quick, "run", return_value=passed) as run:
            ok, _ = self.quietly(lambda: quick.test(["ButtonTests", "ToggleStyleTests"], build_first=False))
        self.assertTrue(ok)
        command = run.call_args[0][0]
        self.assertEqual(command[-4:], ["--filter", "ButtonTests", "--filter", "ToggleStyleTests"])
        self.assertFalse([word for word in command if "|" in word])

    def test_a_wrapper_gets_the_callers_environment_for_its_own_settings(self):
        caller = {"HOME": "/h", "PATH": "/usr/bin", "TUI_SLOT_PRIORITY": "1"}
        self.assertEqual(quick.build_env(caller, wrapper="slot.py"), caller)
        self.assertNotIn("TUI_SLOT_PRIORITY", quick.build_env(caller, wrapper=""))

    def test_all_reads_a_commit_as_base_with_or_without_the_separator(self):
        is_commit = {"origin/main", "HEAD~2"}.__contains__
        self.assertEqual(quick.parse_all(["origin/main"], is_commit), ("origin/main", []))
        self.assertEqual(quick.parse_all(["HEAD~2", "SuiteA"], is_commit), ("HEAD~2", ["SuiteA"]))
        self.assertEqual(quick.parse_all(["origin/main", "--", "SuiteA"], is_commit), ("origin/main", ["SuiteA"]))
        self.assertEqual(quick.parse_all(["--", "SuiteA"], is_commit), (None, ["SuiteA"]))
        self.assertEqual(quick.parse_all(["SuiteA", "SuiteB"], is_commit), (None, ["SuiteA", "SuiteB"]))
        self.assertIsInstance(quick.parse_all(["a", "b", "--", "SuiteA"], is_commit), str)

    def test_lint_on_main_compares_with_what_is_pushed(self):
        repo, _ = make_checkouts(self)
        subprocess.run(["git", "-C", repo, "checkout", "-q", "-b", "main"], check=True)
        pushed = commit(repo, "pushed")
        self.assertEqual(quick.default_base(repo), ("HEAD", "HEAD"))  # no origin/main: nothing more to say
        subprocess.run(["git", "-C", repo, "update-ref", "refs/remotes/origin/main", pushed], check=True)
        commit(repo, "unpushed")
        self.assertEqual(quick.default_base(repo), (pushed, "origin/main (%s)" % pushed[:9]))
        self.assertTrue(quick.names_commit("origin/main", repo))
        self.assertFalse(quick.names_commit("SuiteA", repo))

    def test_lint_on_a_branch_compares_with_where_it_left_main(self):
        repo, _ = make_checkouts(self)
        subprocess.run(["git", "-C", repo, "checkout", "-q", "-b", "main"], check=True)
        fork = commit(repo, "main")
        subprocess.run(["git", "-C", repo, "checkout", "-q", "-b", "lane"], check=True)
        self.assertEqual(quick.default_base(repo), ("HEAD", "HEAD"))  # nothing committed on the lane yet
        commit(repo, "lane")
        self.assertEqual(quick.default_base(repo), (fork, "main (%s)" % fork[:9]))

    def test_lint_on_a_landed_branch_covers_the_unpushed_commits(self):
        repo, _ = make_checkouts(self)
        subprocess.run(["git", "-C", repo, "checkout", "-q", "-b", "main"], check=True)
        pushed = commit(repo, "pushed")
        subprocess.run(["git", "-C", repo, "update-ref", "refs/remotes/origin/main", pushed], check=True)
        commit(repo, "landed")
        subprocess.run(["git", "-C", repo, "checkout", "-q", "-b", "lane"], check=True)
        self.assertEqual(quick.default_base(repo), (pushed, "origin/main (%s)" % pushed[:9]))

    def test_lint_on_a_detached_head_at_mains_tip_covers_the_unpushed_commits(self):
        # The usual way to check the exact commit about to be pushed: `git worktree add --detach DIR main`.
        repo, _ = make_checkouts(self)
        subprocess.run(["git", "-C", repo, "checkout", "-q", "-b", "main"], check=True)
        pushed = commit(repo, "pushed")
        subprocess.run(["git", "-C", repo, "update-ref", "refs/remotes/origin/main", pushed], check=True)
        commit(repo, "unpushed")
        subprocess.run(["git", "-C", repo, "checkout", "-q", "--detach"], check=True)
        self.assertEqual(quick.default_base(repo), (pushed, "origin/main (%s)" % pushed[:9]))

    def test_lint_refuses_a_swiftlint_that_is_not_cis(self):
        pinned = 'env:\n  SWIFTLINT_VERSION: "0.65.1"\n'
        for shown, problem in (("0.65.1\n", None), ("0.66.0\n", "is 0.66.0, and CI lints with 0.65.1")):
            with mock.patch.object(quick, "workflow", return_value=pinned), \
                    mock.patch.object(quick.subprocess, "run", return_value=mock.Mock(stdout=shown)):
                self.assertIn(problem or "None", str(quick.swiftlint_problem()))
        with mock.patch.object(quick, "workflow", return_value=pinned), \
                mock.patch.object(quick.subprocess, "run", side_effect=FileNotFoundError):
            self.assertIn("no swiftlint installed", quick.swiftlint_problem())
        changed = mock.Mock(returncode=0, stdout="Sources/TUI/Exports.swift\n")
        with mock.patch.object(quick, "swiftlint_problem", return_value="it is another"), \
                mock.patch.object(quick, "not_a_commit", return_value=None), \
                mock.patch.object(quick.subprocess, "run", return_value=changed), \
                mock.patch.object(quick.os.path, "exists", return_value=True), mock.patch.object(quick, "run") as run:
            ok, lines = self.quietly(lambda: quick.lint("HEAD"))
        self.assertEqual((ok, run.call_count, lines[-1]), (False, 0, "lint FAILED: it is another"))

    def test_lint_refuses_a_base_that_is_not_a_commit(self):
        with mock.patch.object(quick, "run") as run:
            ok, lines = self.quietly(lambda: quick.lint("no-such-commit"))
        self.assertFalse(ok)
        self.assertEqual(run.call_count, 0)
        self.assertIn("'no-such-commit' is not a commit", lines[-1])
        self.assertTrue(lines[-1].startswith("lint FAILED"))
        self.assertIsNone(quick.not_a_commit(None))
        self.assertIsNone(quick.not_a_commit("HEAD"))


class TestReadsWarningsAsCIDoes(unittest.TestCase):
    """`quick.py build`, preflight's Swift 6.4 gate and CI's "No compiler warnings" count one log alike."""

    UNSAFE = "\x1b[1;33mwarning: \x1b[1;39mexpression uses unsafe constructs"

    def verdict(self, out, code=0):
        said = io.StringIO()
        with contextlib.redirect_stdout(said), mock.patch.object(quick, "where", lambda: ""), \
                tempfile.TemporaryDirectory() as nowhere, \
                mock.patch.object(quick, "WARNED", os.path.join(nowhere, ".warned-files")), \
                mock.patch.object(quick, "run", return_value=(code, out)):
            quick.build()
        return said.getvalue().splitlines()

    def test_each_kind_of_warning_counts_as_the_checker_counts_it(self):
        for out in (
            "ld: warning: ignoring duplicate libraries: '-lc++'\n",
            # The excerpt under a warning repeats it, and was a second one.
            "/w/A.swift:3:2: warning: unused\n 3 | let x = 1\n   |  `- warning: unused\n",
            f"/w/A.swift:3:2: {self.UNSAFE}\x1b[0;0m\n",
            f"\x1b[1;39mmacro expansion #expect:1:157: {self.UNSAFE}\x1b[0;0m\n"
            "`- /w/A.swift:58:17: note: expanded code originates here\n",
        ):
            self.assertEqual(len(quick.compiler_warnings().parse(out.splitlines())[0]), 1, out)
            self.assertEqual(self.verdict(out)[-1], "build FAILED (1 warning)", out)

    def test_a_dependencys_warning_is_shown_and_passes(self):
        theirs = quick.REPO + "/.build/checkouts/dep/Sources/D.swift:1:1: warning: theirs\n"
        self.assertEqual(self.verdict(theirs), [
            "(a dependency's, not counted) .build/checkouts/dep/Sources/D.swift:1:1: warning: theirs", "build ok"])

    def test_a_failed_build_shows_each_error_once_before_the_warnings(self):
        out = ("/w/A.swift:1:1: warning: unused\n/w/B.swift:2:2: \x1b[1;31merror: \x1b[1;39mno such thing\x1b[0;0m\n"
               "   |  `- error: no such thing\nerror: fatalError\n")
        self.assertEqual(self.verdict(out, code=1), [
            "/w/B.swift:2:2: error: no such thing", "error: fatalError", "/w/A.swift:1:1: warning: unused",
            "build FAILED"])


class TestRemembersWarnings(unittest.TestCase):
    """A file that warned is compiled again by the next build, until a build is clean.

    An incremental build says nothing of a file it does not compile again, so a warning printed once was gone
    from the next run: "build FAILED (1 warning)", then "build ok" with nothing fixed."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.repo = os.path.realpath(folder.name)
        self.marker = os.path.join(self.repo, ".build", ".warned-files")
        self.warned = os.path.join(self.repo, "Sources", "X", "A.swift")
        os.makedirs(os.path.dirname(self.warned))
        with open(self.warned, "w", encoding="utf-8") as handle:
            handle.write("// a\n")
        os.utime(self.warned, (1_000_000, 1_000_000))
        self.warning = self.warned + ":1:1: warning: variable 'x' was never used\n"

    def build(self, code, out):
        """`quick.build()` in the throwaway tree, the build itself stood in for: (passed, what it printed, the
        warned file's modification time as the build saw it)."""
        seen = []

        def run(command, environment=None):
            seen.append(os.path.getmtime(self.warned))
            return code, out

        said = io.StringIO()
        with contextlib.redirect_stdout(said), mock.patch.object(quick, "where", lambda: ""), \
                mock.patch.object(quick, "REPO", self.repo), mock.patch.object(quick, "WARNED", self.marker), \
                mock.patch.object(quick, "build_env", return_value={}), mock.patch.object(quick, "run", run):
            passed = quick.build()
        return passed, said.getvalue().splitlines(), seen[0]

    def remembered(self):
        if not os.path.exists(self.marker):
            return None
        with open(self.marker, encoding="utf-8") as handle:
            return handle.read().split()

    def test_a_failed_build_remembers_the_file_that_warned(self):
        failed = self.warning + self.repo + "/Sources/Y/B.swift:2:2: error: cannot find 'y' in scope\n"
        passed, _, _ = self.build(1, failed)
        self.assertFalse(passed)
        self.assertEqual(self.remembered(), ["Sources/X/A.swift"])

    def test_the_next_build_compiles_a_remembered_file_again(self):
        passed, lines, _ = self.build(0, self.warning + "Build complete!\n")
        self.assertEqual((passed, lines[-1]), (False, "build FAILED (1 warning)"))
        self.assertEqual(self.remembered(), ["Sources/X/A.swift"])
        # Touched before the build runs, so the build has it to compile, and warns again.
        _, lines, seen = self.build(0, self.warning + "Build complete!\n")
        self.assertGreater(seen, 1_000_000)
        self.assertEqual(lines[-1], "build FAILED (1 warning)")

    def test_a_clean_build_forgets(self):
        self.build(0, self.warning + "Build complete!\n")
        passed, _, _ = self.build(0, "Build complete!\n")
        self.assertTrue(passed)
        self.assertIsNone(self.remembered())

    def test_a_build_that_fails_elsewhere_keeps_what_it_remembered(self):
        # It stopped at an error before it reached the file again, so the warning is neither repeated nor gone.
        self.build(0, self.warning + "Build complete!\n")
        self.build(1, self.repo + "/Sources/Y/B.swift:2:2: error: cannot find 'y' in scope\n")
        self.assertEqual(self.remembered(), ["Sources/X/A.swift"])

    def test_only_this_trees_own_files_are_remembered(self):
        elsewhere = ("/elsewhere/Sources/A.swift:1:1: warning: unused\n"
                     + self.repo + "/.build/checkouts/dep/Sources/D.swift:1:1: warning: theirs\n"
                     + self.repo + "/Sources/X/Gone.swift:1:1: warning: no such file\n"
                     + "warning: 'tui': found 1 file(s) which are unhandled\n")
        def files(out):
            return quick.warned_files(quick.compiler_warnings().parse(out.splitlines())[0], self.repo)

        self.assertEqual(files(elsewhere), [])
        self.assertEqual(files(self.warning), ["Sources/X/A.swift"])

    def test_touching_skips_a_file_that_is_gone(self):
        self.assertEqual(quick.touch_files(["Sources/X/A.swift", "Sources/X/Deleted.swift"], repo=self.repo), 1)
        self.assertGreater(os.path.getmtime(self.warned), 1_000_000)


class TestEnv(unittest.TestCase):
    def test_strips_dumb_term_and_keeps_real_term(self):
        with mock.patch.dict(os.environ, {"TERM": "dumb"}, clear=False):
            self.assertNotIn("TERM", quick.env())
        with mock.patch.dict(os.environ, {"TERM": "xterm-256color"}, clear=False):
            self.assertEqual(quick.env().get("TERM"), "xterm-256color")


if __name__ == "__main__":
    unittest.main(verbosity=2)
