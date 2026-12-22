#!/usr/bin/env python3
"""
Tests for the promotion of `staging` to `main`: the script of promote.yml's
"Push the tested commit to main" step, read out of the workflow and run with
bash against a bare repository made here. No GitHub, no network.

    python3 -m unittest discover -s Tools/Release -p 'test_*.py'

The step moved `main` to any commit that passed CI and descends from `main`.
It never asked whether `staging` still held that commit, so one taken back
from `staging` while its run was going (a force-push to a corrected commit, or
back to `main`) reached `main` when the run passed, and the correction then
"did not descend from main".
"""

import os
import subprocess
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
WORKFLOW = os.path.join(HERE, "..", "..", ".github", "workflows", "promote.yml")
STEP = "- name: Push the tested commit to main"


def step_script():
    """The `run: |` block of the step, without its indentation."""
    with open(WORKFLOW, encoding="utf-8") as handle:
        lines = handle.read().splitlines()
    start = next(index for index, line in enumerate(lines) if line.strip() == STEP)
    run = next(index for index in range(start, len(lines)) if lines[index].strip() == "run: |")
    indent = len(lines[run]) - len(lines[run].lstrip()) + 2
    block = []
    for line in lines[run + 1:]:
        if line.strip() and len(line) - len(line.lstrip()) < indent:
            break
        block.append(line[indent:])
    return "\n".join(block) + "\n"


class PromotionTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = os.path.realpath(folder.name)
        self.origin = os.path.join(self.root, "origin.git")
        self.author = os.path.join(self.root, "author")
        self.environment = {
            **os.environ, "GIT_CONFIG_GLOBAL": os.devnull, "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@t", "GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@t",
        }
        self.git(self.root, "init", "-q", "--bare", "-b", "main", self.origin)
        # As GitHub does, the bare repository gives out a commit by its hash, on a branch or not.
        self.git(self.origin, "config", "uploadpack.allowAnySHA1InWant", "true")
        self.git(self.root, "init", "-q", "-b", "main", self.author)
        self.git(self.author, "remote", "add", "origin", self.origin)
        self.main = self.commit("M")
        self.git(self.author, "push", "-q", "origin", "main")

    def git(self, where, *arguments):
        done = subprocess.run(["git", "-C", where, *arguments], env=self.environment, capture_output=True, text=True)
        self.assertEqual(done.returncode, 0, done.stderr)
        return done.stdout.strip()

    def commit(self, subject, onto=None):
        """A new commit on `onto` (or on what is checked out) in the author's checkout: its hash."""
        if onto:
            self.git(self.author, "checkout", "-q", "--detach", onto)
        self.git(self.author, "commit", "-q", "--allow-empty", "-m", subject)
        return self.git(self.author, "rev-parse", "HEAD")

    def push_staging(self, commit):
        self.git(self.author, "push", "-q", "--force", "origin", commit + ":refs/heads/staging")

    def promote(self, sha):
        """Runs the step for a passed run of `sha`, in a fresh clone as the job's checkout is: (exit status,
        what it printed, the `moved` output, where origin's main is afterwards)."""
        checkout = tempfile.mkdtemp(dir=self.root)
        self.git(self.root, "clone", "-q", self.origin, checkout)
        outputs = os.path.join(checkout, ".outputs")
        script = os.path.join(self.root, "step.sh")
        with open(script, "w", encoding="utf-8") as handle:
            handle.write(step_script())
        # `bash -e`, as GitHub runs a step's script.
        done = subprocess.run(["bash", "-e", script], cwd=checkout, capture_output=True, text=True, timeout=120,
                              env={**self.environment, "SHA": sha, "GITHUB_OUTPUT": outputs})
        moved = None
        if os.path.exists(outputs):
            with open(outputs, encoding="utf-8") as handle:
                moved = handle.read().strip()
        return done.returncode, done.stdout + done.stderr, moved, self.git(self.origin, "rev-parse", "main")

    def test_a_passed_commit_on_staging_is_promoted(self):
        tested = self.commit("A")
        self.push_staging(tested)
        self.assertEqual(self.promote(tested)[2:], ("moved=true", tested))

    def test_an_earlier_push_still_in_stagings_history_is_promoted(self):
        tested = self.commit("A")
        self.push_staging(self.commit("B"))
        self.assertEqual(self.promote(tested)[2:], ("moved=true", tested))

    def test_a_commit_main_already_has_changes_nothing(self):
        self.push_staging(self.main)
        status, said, moved, main = self.promote(self.main)
        self.assertEqual((status, moved, main), (0, "moved=false", self.main), said)

    def test_a_commit_replaced_on_staging_is_not_promoted(self):
        withdrawn = self.commit("A")
        self.push_staging(withdrawn)
        self.push_staging(self.commit("A, corrected", onto=self.main))
        status, said, moved, main = self.promote(withdrawn)
        self.assertEqual((status, moved, main), (0, "moved=false", self.main), said)
        self.assertIn("::notice::%s is no longer on staging" % withdrawn, said)

    def test_a_commit_taken_back_to_main_is_not_promoted(self):
        withdrawn = self.commit("A")
        self.push_staging(withdrawn)
        self.push_staging(self.main)
        status, said, moved, main = self.promote(withdrawn)
        self.assertEqual((status, moved, main), (0, "moved=false", self.main), said)

    def test_the_correction_is_promoted_after_the_withdrawn_commits_run(self):
        withdrawn = self.commit("A")
        self.push_staging(withdrawn)
        corrected = self.commit("A, corrected", onto=self.main)
        self.push_staging(corrected)
        self.promote(withdrawn)
        self.assertEqual(self.promote(corrected)[2:], ("moved=true", corrected))

    def test_a_staging_that_is_gone_is_an_error_and_promotes_nothing(self):
        tested = self.commit("A")
        self.push_staging(tested)
        self.git(self.origin, "branch", "-D", "staging")
        status, said, _, main = self.promote(tested)
        self.assertEqual((status, main), (1, self.main), said)
        self.assertIn("::error::", said)


if __name__ == "__main__":
    unittest.main(verbosity=2)
