#!/usr/bin/env python3
"""Unit tests for Tools/Apps/run_tests.py and Tools/Apps/pty_screen.py."""

from __future__ import annotations

import contextlib
import io
import os
import signal
import sys
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(__file__))

import pty_screen  # noqa: E402
import run_tests  # noqa: E402


class TestRunTestsArgs(unittest.TestCase):
    def test_defaults(self) -> None:
        args, forwarded = run_tests.parse_args([])
        self.assertEqual(args.package, ".")
        self.assertEqual(args.jobs, 2)
        self.assertFalse(args.skip_build)
        self.assertFalse(args.no_parallel)
        self.assertEqual(args.shards, 1)
        self.assertEqual(forwarded, [])

    def test_flags_and_forwarded_args(self) -> None:
        args, forwarded = run_tests.parse_args(
            ["--package", "/tmp/pkg", "--stall-timeout", "12.5", "-j", "4",
             "--skip-build", "--no-parallel", "--shards", "3", "--filter", "MySuite"]
        )
        self.assertEqual(args.package, "/tmp/pkg")
        self.assertEqual(args.stall_timeout, 12.5)
        self.assertEqual(args.jobs, 4)
        self.assertTrue(args.skip_build)
        self.assertTrue(args.no_parallel)
        self.assertEqual(args.shards, 3)
        self.assertEqual(forwarded, ["--filter", "MySuite"])

    def test_rejects_non_positive_timeout(self) -> None:
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
            run_tests.parse_args(["--stall-timeout", "0"])

    def test_rejects_non_positive_shards(self) -> None:
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
            run_tests.parse_args(["--shards", "0"])


class TestRunTestsHelpers(unittest.TestCase):
    def test_parse_started_test(self) -> None:
        self.assertEqual(run_tests.parse_started_test('Test "fooBar()" started.'), "fooBar()")
        self.assertEqual(run_tests.parse_started_test("◇ Test myTest() started."), "myTest()")
        self.assertEqual(run_tests.parse_started_test("Test Case '-[A testB]' started."), "-[A testB]")
        self.assertIsNone(run_tests.parse_started_test("✔ Test fooBar() passed after 0.001 seconds."))

    def test_parse_ps_tree_includes_detached_pgid(self) -> None:
        fake_ps = "\n".join([
            "  100    1  100",
            "  101  100  100",
            "  102  101  999",  # PGID-detached swiftpm-testing-helper
            "  103  102  999",  # grandchild under detached helper
            "  200    1  200",  # unrelated process
        ])
        pids, pgids = run_tests.parse_ps_tree(fake_ps, 100)
        self.assertEqual(pids, [100, 101, 102, 103])
        self.assertEqual(pgids, {100, 999})

    def test_kill_process_tree_kills_leaves_first_and_pgids(self) -> None:
        killed_pids: list[tuple[int, int]] = []
        killed_pgids: list[tuple[int, int]] = []
        with (
            mock.patch.object(run_tests, "collect_descendants", return_value=([100, 101, 102], {100, 999})),
            mock.patch.object(os, "kill", side_effect=lambda p, s: killed_pids.append((p, s))),
            mock.patch.object(os, "killpg", side_effect=lambda g, s: killed_pgids.append((g, s))),
        ):
            run_tests.kill_process_tree(100)
        self.assertEqual(killed_pids, [(102, signal.SIGKILL), (101, signal.SIGKILL), (100, signal.SIGKILL)])
        self.assertEqual(set(killed_pgids), {(100, signal.SIGKILL), (999, signal.SIGKILL)})

    def test_build_test_command(self) -> None:
        self.assertEqual(
            run_tests.build_test_command(2, no_parallel=False, forwarded=["--filter", "A"]),
            ["swift", "test", "--skip-build", "-j", "2", "--filter", "A"],
        )
        self.assertEqual(
            run_tests.build_test_command(2, no_parallel=True, forwarded=[]),
            ["swift", "test", "--skip-build", "-j", "2", "--no-parallel"],
        )
        # Does not duplicate --no-parallel if already forwarded.
        self.assertEqual(
            run_tests.build_test_command(2, no_parallel=True, forwarded=["--no-parallel"]),
            ["swift", "test", "--skip-build", "-j", "2", "--no-parallel"],
        )

    def test_partition_suites(self) -> None:
        self.assertEqual(run_tests.partition_suites(["A", "B", "C", "D", "E"], 2), [["A", "C", "E"], ["B", "D"]])
        self.assertEqual(run_tests.partition_suites(["A", "B"], 4), [["A"], ["B"]])
        self.assertEqual(run_tests.partition_suites([], 4), [])


class TestPtyScreenHelpers(unittest.TestCase):
    def test_tokenize_keys(self) -> None:
        tokens = pty_screen.tokenize_keys("hi<enter><ctrl-q><sleep0.5><alt-right><unknown>")
        self.assertEqual(
            tokens,
            [
                ("bytes", "hi"),
                ("bytes", "\r"),
                ("bytes", "\x11"),
                ("sleep", 0.5),
                ("bytes", "\x1b[1;3C"),
                ("bytes", "<unknown>"),
            ],
        )

    def test_parse_cpu_seconds(self) -> None:
        self.assertAlmostEqual(pty_screen.parse_cpu_seconds("0:01.25") or 0.0, 1.25)
        self.assertAlmostEqual(pty_screen.parse_cpu_seconds("2:05.50") or 0.0, 125.5)
        self.assertAlmostEqual(pty_screen.parse_cpu_seconds("1:02:03") or 0.0, 3723.0)
        self.assertIsNone(pty_screen.parse_cpu_seconds("   "))

    def test_resolve_binary(self) -> None:
        self.assertEqual(pty_screen.resolve_binary("/tmp/myrepo", "/custom/bin"), "/custom/bin")
        self.assertEqual(
            pty_screen.resolve_binary("/tmp/myrepo", None),
            os.path.join("/tmp/myrepo", ".build", "debug", "myrepo"),
        )


if __name__ == "__main__":
    unittest.main()
