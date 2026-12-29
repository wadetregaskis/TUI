#!/usr/bin/env python3
"""
Tests for selfcheck-sharded.sh, against stand-ins for `Stress`: no build.

    python3 -m unittest discover -s Tools/Stress -p 'test_*.py'

A copy of the script runs in a throwaway tree, since it writes its shards'
logs under the tree it is in (`.build/stress-shards`), where a real run's are.
"""

import os
import shutil
import signal
import stat
import subprocess
import tempfile
import time
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))

# `Stress --<check> --shard I/N`: a shard that plays two cases of four, one that found counts lower than recorded, one
# that fails, or one that never ends and writes down its process id (the `exec` keeps it the id the script started).
STAND_IN = """#!/bin/sh
case "$STAND_IN" in
    hangs) echo $$ >> "$SHARD_PIDS"; exec sleep 60 ;;
    fails) echo "${1#--} shard $3 of 4 cases: 2 cases, one wrong"; exit 3 ;;
    improves)
        echo "${1#--} shard $3 of 4 cases: 2 cases, all match X.txt (9 lines; ${3%/*}0 counts improved, re-record to keep them)" ;;
    *) echo "${1#--} shard $3 of 4 cases: 2 cases, all well" ;;
esac
"""


def process_state(pid):
    """The letter Linux gives the state of `pid` (`Z` for a zombie), or `None` where there is no `/proc` to ask."""
    try:
        with open("/proc/%d/stat" % pid, encoding="utf-8", errors="replace") as handle:
            # The name before it is in parentheses, and may hold spaces and parentheses of its own.
            return handle.read().rpartition(")")[2].split()[0]
    except (OSError, IndexError):
        return None


def running(pid):
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    # A shard whose script has gone is the first process's to reap, and a container's may reap nothing: it has
    # ended all the same.
    return process_state(pid) != "Z"


def wait_until(condition, bound=20.0):
    """Polls `condition` until it holds, or `bound` seconds pass: whether it held."""
    deadline = time.monotonic() + bound
    while not condition():
        if time.monotonic() >= deadline:
            return False
        time.sleep(0.02)
    return True


class ShardedCheckTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = os.path.realpath(folder.name)
        os.makedirs(os.path.join(self.root, "Tools", "Stress"))
        self.script = shutil.copy(os.path.join(HERE, "selfcheck-sharded.sh"), os.path.join(self.root, "Tools", "Stress"))
        self.binary = os.path.join(self.root, "Stress")
        with open(self.binary, "w", encoding="utf-8") as handle:
            handle.write(STAND_IN)
        os.chmod(self.binary, os.stat(self.binary).st_mode | stat.S_IXUSR)
        self.pids = os.path.join(self.root, "pids")

    def command(self, check="selfcheck"):
        return ["bash", self.script, "--binary", self.binary, "2", check]

    def environment(self, stand_in):
        return {**os.environ, "STAND_IN": stand_in, "SHARD_PIDS": self.pids}

    def shard_pids(self):
        if not os.path.exists(self.pids):
            return []
        with open(self.pids, encoding="utf-8") as handle:
            return [int(word) for word in handle.read().split()]

    def test_the_shards_cases_add_up_and_it_passes(self):
        done = subprocess.run(self.command(), env=self.environment("passes"), capture_output=True, text=True,
                              timeout=60)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertIn("selfcheck: all 4 cases passed in 2 shards", done.stdout)

    def test_the_counts_the_shards_improved_add_up_on_the_last_line(self):
        def summary(stand_in):
            done = subprocess.run(self.command("check-counts"), env=self.environment(stand_in), capture_output=True,
                                  text=True, timeout=60)
            self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
            return [line for line in done.stdout.splitlines() if line.startswith("check-counts: ")]

        matched = "check-counts: all 4 cases match Sources/Stress/Cases/RecordedCounts.txt in 2 shards"
        self.assertEqual(summary("improves"), [matched + "; 30 counts improved, re-record to keep them"])
        self.assertEqual(summary("passes"), [matched])

    def test_a_shards_own_status_is_what_is_reported(self):
        done = subprocess.run(self.command(), env=self.environment("fails"), capture_output=True, text=True,
                              timeout=60)
        self.assertEqual(done.returncode, 1, done.stdout + done.stderr)
        self.assertIn("selfcheck 1/2: exit 3 in", done.stdout)

    def test_stopping_the_script_stops_its_shards(self):
        # SIGTERM to the script alone, as a job runner or a parent's `kill` sends it: not to its process group.
        script = subprocess.Popen(self.command(), env=self.environment("hangs"), stdout=subprocess.DEVNULL,
                                  stderr=subprocess.DEVNULL)
        self.addCleanup(lambda: [os.kill(pid, signal.SIGKILL) for pid in self.shard_pids() if running(pid)])
        self.addCleanup(script.kill)
        self.assertTrue(wait_until(lambda: len(self.shard_pids()) == 2), "the two shards did not start")
        shards = self.shard_pids()
        script.send_signal(signal.SIGTERM)
        self.assertEqual(script.wait(timeout=20), 130)
        self.assertTrue(wait_until(lambda: not any(running(pid) for pid in shards), bound=10.0),
                        "shards left running: %s" % [(pid, process_state(pid)) for pid in shards if running(pid)])


if __name__ == "__main__":
    unittest.main(verbosity=2)
