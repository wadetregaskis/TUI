#!/usr/bin/env python3
"""
Tests for pty_harness's stop at the first hang, against stand-ins for the app:
no build, and no long wait, since the wait is handed in.

    python3 -m unittest discover -s Tools/Smoke -p 'test_*.py'

A smoke that waits a long time for each case (`pty_harness.CASE_WAIT`) must not
wait that long for every case after one that hangs: it kills the app, says which
case it was, and ends, failed.
"""

import os
import subprocess
import sys
import tempfile
import time
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import pty_harness  # noqa: E402

ENDS = [sys.executable, "-c", "print('done')"]
# Writes its process ID where the test can read it, then hangs.
HANGS = [sys.executable, "-c", "import os, sys, time; open(sys.argv[1], 'w').write(str(os.getpid())); time.sleep(600)"]

# A smoke of three cases, the second of which hangs: what it prints, and its
# status, are the proof. The wait is the script's first argument.
SMOKE = """
import sys
sys.path.insert(0, %r)
import pty_harness
wait = float(sys.argv[1])
for case, code in (("first", "pass"), ("second", "import time; time.sleep(600)"), ("third", "pass")):
    pty_harness.run_to_end([sys.executable, "-c", code], case, wait=wait)
    print("ran " + case, flush=True)
print("all checks passed")
""" % HERE


def alive(pid):
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    return True


class StopAtFirstHang(unittest.TestCase):
    def test_an_app_that_ends_is_not_waited_on(self):
        started = time.monotonic()
        status, out, _, seconds = pty_harness.run_to_end(ENDS, "ends", wait=600, stdout=subprocess.PIPE)
        self.assertEqual(status, 0)
        self.assertEqual(out.strip(), b"done")
        self.assertLess(time.monotonic() - started, 60, "the wait is a bound, not a window")
        self.assertLess(seconds, 60)

    def test_an_app_that_hangs_is_killed_and_the_case_named(self):
        said = []
        with tempfile.TemporaryDirectory() as scratch:
            pid_file = os.path.join(scratch, "pid")
            with self.assertRaises(pty_harness.Hung) as raised:
                pty_harness.run_to_end(
                    HANGS + [pid_file], "the case that hangs", wait=1.0, say=lambda line, **_: said.append(line))
            with open(pid_file) as handle:
                self.assertFalse(alive(int(handle.read())), "the app was left running")
        self.assertEqual(raised.exception.code, 1)
        self.assertEqual(raised.exception.case, "the case that hangs")
        self.assertGreaterEqual(raised.exception.seconds, 1.0)
        self.assertEqual(len(said), 1)
        self.assertIn("HUNG the case that hangs", said[0])

    def test_the_smoke_ends_failed_at_the_first_hang_and_runs_no_case_after_it(self):
        started = time.monotonic()
        result = subprocess.run([sys.executable, "-c", SMOKE, "0.5"], capture_output=True, text=True, timeout=120)
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("ran first", result.stdout)
        self.assertIn("HUNG second", result.stdout)
        self.assertNotIn("ran second", result.stdout)
        self.assertNotIn("third", result.stdout)
        self.assertNotIn("all checks passed", result.stdout)
        self.assertLess(time.monotonic() - started, 60, "one wait, not one a case")

    def test_stop_at_hang_is_an_exit_with_status_1(self):
        with self.assertRaises(SystemExit) as raised:
            pty_harness.stop_at_hang("a case", 3.0, say=lambda *_, **__: None)
        self.assertEqual(raised.exception.code, 1)


if __name__ == "__main__":
    unittest.main()
