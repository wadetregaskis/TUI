#!/usr/bin/env python3
"""
Tests for release.sh's push, in a throwaway checkout whose `origin` is a bare
repository beside it, with stand-ins for `gh` and the versioned consumer: no
network, no GitHub, no build.

    python3 -m unittest discover -s Tools/Release -p 'test_*.py'

The release commit goes to `staging` and its tag with it. `staging` takes the
commit only as a fast-forward, and a tag is always new, so when `staging` held
a commit the release did not contain, the branch was refused and the tag was
published all the same: a public version on no branch, with no release.
"""

import os
import shutil
import stat
import subprocess
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))

GH = """#!/bin/sh
echo "$*" >> "$GH_LOG"
case "$1 $2" in "repo view") echo owner/repository ;; esac
exit 0
"""

# The versioned consumer's stand-in: says what release.sh looks for, after doing whatever `$DURING_THE_CHECK`
# says, which is how a test has someone else push while the release is being checked.
CONSUMER = """#!/bin/sh
[ -z "${DURING_THE_CHECK:-}" ] || sh -c "$DURING_THE_CHECK" >/dev/null 2>&1 || exit 9
echo "versioned consumer OK — TUI $(cat Sources/TUIStrings/VERSION), with its translations"
"""


def executable(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(text)
    os.chmod(path, os.stat(path).st_mode | stat.S_IXUSR)


class ReleasePushTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = os.path.realpath(folder.name)
        self.origin = os.path.join(self.root, "origin.git")
        self.work = os.path.join(self.root, "work")
        self.other = os.path.join(self.root, "other")
        self.gh_log = os.path.join(self.root, "gh.log")
        executable(os.path.join(self.root, "tools", "gh"), GH)
        self.environment = {
            **os.environ,
            "PATH": os.path.join(self.root, "tools") + os.pathsep + os.environ.get("PATH", ""),
            "GH_LOG": self.gh_log, "TMPDIR": self.root,
            # Nothing of the person's own git: no signing, no hooks, no push defaults.
            "GIT_CONFIG_GLOBAL": os.devnull, "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@t", "GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@t",
        }
        self.git(self.root, "init", "-q", "--bare", "-b", "main", self.origin)
        self.git(self.root, "init", "-q", "-b", "main", self.work)
        shutil.copy(os.path.join(HERE, "release.sh"), self.path("Tools", "Release", "release.sh", make=True))
        executable(self.path("Tools", "verify-versioned-consumer.sh"), CONSUMER)
        with open(self.path("Sources", "TUIStrings", "VERSION", make=True), "w", encoding="utf-8") as handle:
            handle.write("0.9.0\n")
        with open(self.path("CHANGELOG.md"), "w", encoding="utf-8") as handle:
            handle.write("# Changelog\n\n## Unreleased\n\n- A change.\n")
        self.git(self.work, "add", ".")
        self.git(self.work, "commit", "-q", "-m", "Start")
        self.git(self.work, "remote", "add", "origin", self.origin)
        self.git(self.work, "push", "-q", "origin", "main", "main:staging")
        self.git(self.root, "clone", "-q", self.origin, self.other)

    def path(self, *parts, make=False):
        path = os.path.join(self.work, *parts)
        if make:
            os.makedirs(os.path.dirname(path), exist_ok=True)
        return path

    def git(self, where, *arguments):
        done = subprocess.run(["git", "-C", where, *arguments], env=self.environment, capture_output=True, text=True)
        self.assertEqual(done.returncode, 0, done.stderr)
        return done.stdout.strip()

    def someone_pushes_to_staging(self):
        """What another person's push does, as a shell command: `staging` gains a commit `main` lacks."""
        return ("git -C '%s' commit -q --allow-empty -m 'Waiting for CI' && git -C '%s' push -q origin HEAD:staging"
                % (self.other, self.other))

    def release(self, during_the_check=""):
        """Runs the checkout's copy of release.sh for 1.0.0, answering yes at the question."""
        return subprocess.run(
            ["bash", self.path("Tools", "Release", "release.sh"), "--version", "1.0.0", "--skip-clips"],
            env={**self.environment, "DURING_THE_CHECK": during_the_check}, input="y\n", capture_output=True,
            text=True, timeout=120)

    def published(self):
        """What `origin` holds: (its tags, staging's subject, main's subject)."""
        return (self.git(self.origin, "tag", "--list"),
                self.git(self.origin, "log", "-1", "--format=%s", "staging"),
                self.git(self.origin, "log", "-1", "--format=%s", "main"))

    def gh_calls(self):
        if not os.path.exists(self.gh_log):
            return ""
        with open(self.gh_log, encoding="utf-8") as handle:
            return handle.read()

    def test_a_release_goes_to_staging_with_its_tag(self):
        done = self.release()
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertEqual(self.published(), ("v1.0.0", "Release 1.0.0", "Start"))
        self.assertIn("release create v1.0.0", self.gh_calls())

    def test_a_first_release_makes_staging(self):
        self.git(self.origin, "branch", "-D", "staging")
        done = self.release()
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertEqual(self.published(), ("v1.0.0", "Release 1.0.0", "Start"))

    def test_commits_waiting_on_staging_stop_the_release_before_anything_is_made(self):
        subprocess.run(self.someone_pushes_to_staging(), shell=True, check=True, env=self.environment)
        done = self.release()
        self.assertEqual(done.returncode, 1, done.stdout + done.stderr)
        self.assertIn("origin/staging holds commits", done.stderr)
        self.assertEqual(self.published(), ("", "Waiting for CI", "Start"))
        self.assertEqual(self.git(self.work, "tag", "--list"), "")
        self.assertEqual(self.git(self.work, "log", "-1", "--format=%s"), "Start")
        self.assertNotIn("release create", self.gh_calls())

    def test_a_refused_branch_leaves_the_tag_unpublished(self):
        # `staging` moves after the checks and before the push: a race the checks cannot see.
        done = self.release(during_the_check=self.someone_pushes_to_staging())
        self.assertEqual(done.returncode, 1, done.stdout + done.stderr)
        self.assertEqual(self.published(), ("", "Waiting for CI", "Start"))
        self.assertIn("Nothing was published", done.stderr)
        self.assertIn("git tag -d v1.0.0", done.stderr)
        self.assertNotIn("release create", self.gh_calls())


if __name__ == "__main__":
    unittest.main(verbosity=2)
