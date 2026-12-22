"""Tests for Tools/stage-versioned-package.sh, which verify-products.sh stages the tree with: what it copies.

`python3 -m unittest discover -s Tools/ProductSmoke -p 'test_*.py'`

A throwaway checkout holding a copy of the script: no toolchain, no build.
"""

import os
import pathlib
import shutil
import subprocess
import tempfile
import unittest

SCRIPT = pathlib.Path(__file__).resolve().parent.parent / "stage-versioned-package.sh"


class StagedTreeTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = pathlib.Path(folder.name).resolve()
        self.tree, self.staged = self.root / "tree", self.root / "staged"
        self.environment = {
            **os.environ, "GIT_CONFIG_GLOBAL": os.devnull, "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@t", "GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@t",
        }
        for path, text in {
            ".gitignore": ".build\n.build-*/\n.claude/*\n",
            "Package.swift": "// manifest\n",
            "Sources/A.swift": "// committed\n",
            "Sources/Gone.swift": "// deleted here, not yet committed\n",
            "Documentation/A note.md": "a name with a space\n",
        }.items():
            self.write(path, text)
        (self.tree / "Tools").mkdir()
        shutil.copy(SCRIPT, self.tree / "Tools" / "stage-versioned-package.sh")

    def write(self, path, text):
        (self.tree / path).parent.mkdir(parents=True, exist_ok=True)
        (self.tree / path).write_text(text, encoding="utf-8")

    def git(self, where, *arguments):
        done = subprocess.run(["git", "-C", str(where), *arguments], env=self.environment, capture_output=True,
                              text=True)
        self.assertEqual(done.returncode, 0, done.stderr)
        return done.stdout.strip()

    def stage(self):
        done = subprocess.run(["bash", str(self.tree / "Tools" / "stage-versioned-package.sh"), str(self.staged),
                               "1.0.0"], env=self.environment, capture_output=True, text=True, timeout=60)
        self.assertEqual(done.returncode, 0, done.stderr)

    def scratch_builds_and_worktrees(self):
        """What a checkout gathers that git ignores: scratch builds beside `.build`, and agents' worktrees."""
        self.write(".build/debug/Example", "the host's build\n")
        self.write(".build-preflight-64/debug/big", "another toolchain's build\n")
        self.write(".claude/worktrees/lane/Sources/A.swift", "another checkout\n")

    def test_a_checkout_is_staged_as_git_sees_it(self):
        self.git(self.root, "init", "-q", "-b", "main", str(self.tree))
        self.git(self.tree, "add", ".")
        self.git(self.tree, "commit", "-q", "-m", "Start")
        self.scratch_builds_and_worktrees()
        self.write("Sources/A.swift", "// changed, not committed\n")
        self.write("Sources/New.swift", "// new, not committed\n")
        (self.tree / "Sources" / "Gone.swift").unlink()
        self.stage()
        self.assertFalse((self.staged / ".build-preflight-64").exists(), "a scratch build was copied")
        self.assertFalse((self.staged / ".build").exists())
        self.assertFalse((self.staged / ".claude").exists(), "a worktree was copied")
        # The tree under test, with what is not committed yet.
        self.assertEqual((self.staged / "Sources" / "A.swift").read_text(), "// changed, not committed\n")
        self.assertTrue((self.staged / "Sources" / "New.swift").exists())
        self.assertFalse((self.staged / "Sources" / "Gone.swift").exists())
        self.assertTrue((self.staged / "Documentation" / "A note.md").exists())
        self.assertEqual(self.git(self.staged, "tag", "--list"), "1.0.0")
        self.assertEqual(self.git(self.staged, "status", "--porcelain"), "")

    def test_a_tree_with_no_git_is_staged_without_its_scratch_builds(self):
        self.scratch_builds_and_worktrees()
        self.stage()
        self.assertFalse((self.staged / ".build-preflight-64").exists(), "a scratch build was copied")
        self.assertFalse((self.staged / ".build").exists())
        self.assertTrue((self.staged / "Sources" / "A.swift").exists())
        self.assertEqual(self.git(self.staged, "tag", "--list"), "1.0.0")


if __name__ == "__main__":
    unittest.main()
