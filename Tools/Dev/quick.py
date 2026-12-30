#!/usr/bin/env python3
"""quick.py: the build, test and lint loop, with only what needs reading printed.

    Tools/Dev/quick.py build                     # build with tests; errors and warnings only
    Tools/Dev/quick.py test SuiteA SuiteB ...    # build, then run those suites; failures only
    Tools/Dev/quick.py test --no-build SuiteA    # run only
    Tools/Dev/quick.py lint [BASE]               # SwiftLint --strict on Swift files changed since BASE
    Tools/Dev/quick.py all [BASE] [--] SuiteA ...  # build, test, lint
    Tools/Dev/quick.py preflight [--fast|--full] [BASE]  # local CI preflight gate (run before pushing)

Each prints one verdict line last: "build ok", "tests ok (N)", "lint ok", or what failed, followed by
"in <checkout> @ <HEAD>": the tree that was built and tested.

A warning fails the build ("build FAILED (N warnings)"; zero is the rule), and tests after a failed build are not run,
which "tests not run" says. A file that warned is remembered (`.build/.warned-files`) and touched before the next
build, so that build compiles it again and warns again, until a build is clean. BASE defaults to where the branch left main; on main itself, to origin/main, so that the
unpushed commits are linted; a lint that had nothing to check says so. With `all`, a first argument that names a commit
is BASE, with or without `--`.

Why it exists (see README.md): the plain commands print thousands of lines that are then filtered by hand, and each
has a trap that cost a whole build-and-run to find:
- Bare `swift test` doesn't set up the environment CI uses, and colour tests fail spuriously (at 256 colours or none).
  This runs `Tools/ParallelTest/parallel_test.py`, which does.
- A run that ran no tests is not a pass: "tests ok (0)" is never printed. A filter matching nothing, or a run whose
  count does not reconcile, is "tests FAILED". Each suite named is a filter of its own, so one that selects no test
  (a typo, a suite since renamed) fails the run by name rather than hiding behind the others.
- It builds and tests the checkout it lives in, so it refuses to run from another one, naming both: main's copy
  run by absolute path from a worktree used to test main and pass.
- SwiftLint crashes ("Loading sourcekitdInProc.framework … failed") when DEVELOPER_DIR names the Command Line Tools.
  This points it at Xcode's when that is installed and nothing else was set.
- A build in the caller's environment re-planned whenever that differed from the last build's (another TUI_* value
  for the tests), and half of those re-plans recompiled every module. The build runs in a fixed environment
  (parallel_test.py's `build_environment`); the tests still get the caller's.
- parallel_test.py runs the tests of the toolchain `$SWIFT` names, when it is set. The build is by that same command
  (its `swift_command`), so the binaries tested are the ones just built.

Set TUI_RUN_WRAPPER to a command to prefix the heavy steps with, e.g. a machine-wide build-slot script. The wrapper
gets the caller's environment, for its own settings, so one that runs the build should give it the fixed one.
"""

import functools
import importlib.util
import os
import re
import shlex
import subprocess
import sys

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
XCODE = "/Applications/Xcode.app/Contents/Developer"
# The files that warned in the last `build`, one a line, relative to REPO (`remember_warned`).
WARNED = os.path.join(REPO, ".build", ".warned-files")


def env():
    environment = dict(os.environ)
    if environment.get("TERM") == "dumb":
        # Match parallel_test.py: a parent environment with TERM=dumb (e.g. an IDE or subshell runner)
        # latches ColorDepth to .noColor instead of the headless default (.truecolor).
        del environment["TERM"]
    if "DEVELOPER_DIR" not in environment and os.path.isdir(XCODE):
        environment["DEVELOPER_DIR"] = XCODE
    if os.name != "nt":
        # Windows's toolchains find their SDK, and parallel_test.py its swift-testing, through SDKROOT.
        environment.pop("SDKROOT", None)
    environment.setdefault("TUI_CONFIG_DIR", os.path.join(REPO, ".tui-test-config"))
    os.makedirs(environment["TUI_CONFIG_DIR"], exist_ok=True)
    return environment


def wrapped(command):
    wrapper = os.environ.get("TUI_RUN_WRAPPER")
    return shlex.split(wrapper) + command if wrapper else command


@functools.lru_cache(maxsize=None)
def tool(*path):
    """The script at `path` under Tools/, as a module, loaded once."""
    name = os.path.splitext(path[-1])[0].replace("-", "_")
    spec = importlib.util.spec_from_file_location(name, os.path.join(TOOLS, *path))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def parallel_test():
    """Tools/ParallelTest/parallel_test.py, as a module: which swift builds (`swift_command`) and in what environment
    (`build_environment`), and which checkout this is (`wrong_checkout`, `describe_tree`)."""
    return tool("ParallelTest", "parallel_test.py")


def compiler_warnings():
    """Tools/check-compiler-warnings.py, as a module: its `parse` reads a build's warnings, and their files."""
    return tool("check-compiler-warnings.py")


def workflow():
    """CI's workflow, for what the local checks take from it so as not to drift: SwiftLint's version, the type-check
    caps, and the list of checks."""
    with open(os.path.join(REPO, ".github", "workflows", "ci.yml"), encoding="utf-8") as handle:
        return handle.read()


def swiftlint():
    """The SwiftLint to run: Homebrew's, which a shell with a short PATH misses, or the one on PATH."""
    homebrew = "/opt/homebrew/bin/swiftlint"
    return homebrew if os.path.exists(homebrew) else "swiftlint"


def swiftlint_problem():
    """Why `swiftlint()` can't stand in for CI's, or None: a release's new or changed rules pass here and fail there, or
    the other way."""
    wanted = re.search(r'SWIFTLINT_VERSION: "([^"]+)"', workflow())[1]
    try:
        shown = subprocess.run([swiftlint(), "version"], env=env(), capture_output=True, text=True)
    except OSError:
        return f"no swiftlint installed: CI lints with {wanted}"
    found = shown.stdout.strip()
    return None if found == wanted else (
        f"{swiftlint()} is {found or 'of no known version'}, and CI lints with {wanted} (SWIFTLINT_VERSION in "
        ".github/workflows/ci.yml): install that one, or move CI to yours")


def build_env(environment=None, wrapper=None, swift=("swift",)):
    """The environment the build runs in: parallel_test.py's fixed one, not the caller's, for the `swift` command
    that builds (its directory leads the PATH).

    With the caller's, a build after a run with other TUI_* variables (or from another shell) re-planned, and half of
    all re-plans recompiled every module (parallel_test.py's `build_environment` says why; measured 2026-11-29). The
    tests still run in the caller's. A TUI_RUN_WRAPPER gets the caller's, as its own settings are there; it is then
    the wrapper's to build in the fixed one, as the machine's slot script does.
    """
    environment = env() if environment is None else environment
    wrapper = os.environ.get("TUI_RUN_WRAPPER") if wrapper is None else wrapper
    return environment if wrapper else parallel_test().build_environment(list(swift), environment)


def run(command, environment=None, light=False):
    """(exit code, output) of `command`, through TUI_RUN_WRAPPER unless it is `light`: seconds of one core."""
    process = subprocess.run(command if light else wrapped(command), cwd=REPO, env=env() if environment is None else environment,
                             capture_output=True, encoding="utf-8", errors="replace")
    return process.returncode, process.stdout + process.stderr


def relative(line):
    return line.replace(REPO + os.sep, "").replace(REPO + "/", "")


_TREE = []


def where():
    """' in <checkout> @ <HEAD>', the suffix of every verdict line; asked of git once."""
    if not _TREE:
        _TREE.append(" in " + parallel_test().describe_tree(REPO))
    return _TREE[0]


def warned_files(own, repo=REPO):
    """The files of `repo` that the warnings `own`, as `check-compiler-warnings.py`'s `parse` gives them, name,
    relative to it, sorted.

    Its own files only, and ones that exist: not a dependency's (a checkout in a build directory), not one outside
    the tree, and not a warning that names no file (SwiftPM's own, the linker's), which there is nothing to touch
    for."""
    root = os.path.realpath(repo)
    files = set()
    for located in own.values():
        path = os.path.realpath(located["path"]) if located else ""
        if path.startswith(root + os.sep) and os.path.isfile(path):
            files.add(os.path.relpath(path, root).replace(os.sep, "/"))
    return sorted(files)


def touch_files(paths, repo=REPO):
    """Sets the files' modification times to now, so the next build compiles them again; how many there were."""
    touched = 0
    for rel in paths:
        full = os.path.join(repo, rel)
        if os.path.isfile(full):
            os.utime(full, None)
            touched += 1
    return touched


def touch_warned(marker, repo=REPO):
    """Before a build: touches the files `marker` lists, and returns them.

    An incremental build says nothing of a file it does not compile again, so a warning printed by one build was
    gone from the next: a failed `quick.py build` run again, nothing fixed, said "build ok", and the Swift 6.4 gate
    "0 warnings". The files that warned are kept in `marker` (`remember_warned`) and touched here, which makes
    the build compile them, and warn, again. Only those files: the default build's products depend on the tree's
    modification times, so a clean tree is left alone."""
    if not os.path.isfile(marker):
        return []
    with open(marker, encoding="utf-8") as handle:
        remembered = [line.strip() for line in handle if line.strip()]
    touch_files(remembered, repo)
    return remembered


def remember_warned(marker, files, built, before=()):
    """After a build: `marker` lists `files`, the ones that warned, and is removed when there are none.

    A build that failed (`built` false) may have stopped before it reached the files touched for it, `before`, so
    those stay as well: an error in one module hides a warning in another only until it is fixed."""
    files = sorted(set(files) | (set() if built else set(before)))
    if files:
        os.makedirs(os.path.dirname(marker), exist_ok=True)
        with open(marker, "w", encoding="utf-8") as handle:
            handle.write("".join(path + "\n" for path in files))
    elif os.path.isfile(marker):
        os.unlink(marker)


def errors(out):
    """The errors in a build's output, each once: to show, as the exit code says whether it failed."""
    checker = compiler_warnings()
    lines = [checker.COLOUR.sub("", line).strip() for line in out.splitlines()]
    return list(dict.fromkeys(line for line in lines if re.search(r"(^|\s)error: ", line)
                              and not checker.EXCERPT.match(line)))


def build():
    """Build with tests; print what is wrong and a verdict; whether the build passed.

    What a warning is, and whose, is `check-compiler-warnings.py`'s to say, as it is in CI and in preflight's Swift 6.4
    gate. A pattern of this script's own passed a linker's warning that CI fails, failed a dependency's that CI lets
    by, and counted one warning twice, by the source excerpt under it."""
    remembered = touch_warned(WARNED, REPO)
    # The swift parallel_test.py will ask where the test binaries are: `$SWIFT` when that is set, as CI's macOS lanes
    # set it. Built with plain `swift` instead, the tests ran from the other toolchain's build directory, where the
    # two differ: an older build without the change just made, and "tests ok".
    swift = parallel_test().swift_command()
    code, out = run(swift + ["build", "--build-tests", "-j", str(max(1, (os.cpu_count() or 4) // 3))],
                    build_env(swift=swift))
    own, dependencies = compiler_warnings().parse(out.splitlines())
    remember_warned(WARNED, warned_files(own, REPO), code == 0, remembered)
    failures = errors(out)
    problems = [*failures, *sorted(own)]
    for line in problems[:40]:
        print(relative(line)[:240])
    if len(problems) > 40:
        print(f"… {len(problems) - 40} more")
    for line in sorted(dependencies)[:10]:
        print("(a dependency's, not counted) " + relative(line)[:240])
    if code != 0 or failures:
        print("build FAILED" + where())
        return False
    if own:
        # Zero warnings is the rule, so this fails; it once printed "build ok (N warnings)" and exited 1.
        print(f"build FAILED ({len(own)} warning{'' if len(own) == 1 else 's'})" + where())
        return False
    print("build ok" + where())
    return True


def test(suites, build_first=True):
    if build_first and not build():
        print("tests not run: the build failed")
        return False
    if not suites:
        print("tests: no suites named")
        return False
    # A `--filter` each, not one `A|B`: parallel_test.py refuses a filter that selects no test, and joined, a
    # mistyped suite ran nothing while "tests ok (N)" counted the others.
    command = [sys.executable, "Tools/ParallelTest/parallel_test.py", "-j", "4", "--no-build"]
    for suite in suites:
        command += ["--filter", suite]
    code, out = run(command)
    ok, lines = test_verdict(code, out, where())
    for line in lines:
        print(line)
    return ok


def test_verdict(code, out, tree=""):
    """parallel_test.py's exit code and output -> (passed, the lines to print, the verdict last).

    A pass is parallel_test's own: exit 0 and a summary that says "passed", which it gives only when every group
    ran exactly the tests the partition proved it selects. Nothing here overrides a FAILED. An earlier version
    passed a FAILED whose only problems were RECONCILIATION lines, to excuse a filter narrower than a suite
    running the whole suite; that also passed a group that ran FEWER tests than planned, or none (H-56). The
    partition selects exactly the filtered tests now, so there is nothing left to excuse. `tree` ends the verdict.
    """
    issues, lines = [], []
    for line in out.splitlines():
        if "recorded an issue" in line or re.search(r"\bFatal error\b|\bcrashed\b|signal \d+", line):
            issue = re.sub(r"^\s*\S*\s*Test ", "Test ", line.strip())
            issue = re.sub(r" with \d+ arguments?", "", issue)
            if issue not in issues:
                issues.append(issue)
    # "1 test in 1 suite" as well as "14 tests in 3 suites".
    summary_re = re.compile(r"^parallel-test: (\d+) tests? in \d+ suites? (passed|FAILED) in ")
    summary = next((m for m in map(summary_re.match, reversed(out.splitlines())) if m), None)
    for issue in issues[:30]:
        lines.append(issue[:240])
    if len(issues) > 30:
        lines.append(f"… {len(issues) - 30} more")
    n = int(summary.group(1)) if summary else None
    if code == 0 and summary and summary.group(2) == "passed" and n:
        lines.append(f"tests ok ({n})" + tree)
        return True, lines
    if not issues:
        tail = [l for l in out.splitlines() if l.strip()][-12:]
        lines.extend(relative(l)[:240] for l in tail)
    lines.append(f"tests FAILED ({'?' if n is None else n})" + (": no test ran" if n == 0 else "") + tree)
    return False, lines


def git(*args, repo=REPO):
    """git's output, stripped; "" when it fails."""
    process = subprocess.run(["git", *args], cwd=repo, capture_output=True, text=True)
    return process.stdout.strip() if process.returncode == 0 else ""


def default_base(repo=REPO):
    """-> (commit, what it is): what `lint` compares with when no BASE is named.

    Where the branch left main. On main itself that is HEAD, which left only the uncommitted files to lint, and on a
    main-only workflow nothing (H-56, TOOLS-14); there it is where main left origin/main, so the unpushed commits are
    linted. So it is on a branch main has caught up with, landed and not yet pushed: preflight there saw no change,
    skipped the builds and the tests, and passed (2026-12-22). HEAD when neither says more.
    """
    head = git("rev-parse", "HEAD", repo=repo)
    fork = git("merge-base", "HEAD", "main", repo=repo)
    if fork and fork != head:
        return fork, "main (" + fork[:9] + ")"
    pushed = git("merge-base", "HEAD", "origin/main", repo=repo)
    if fork and pushed and pushed != head:
        return pushed, "origin/main (" + pushed[:9] + ")"
    return "HEAD", "HEAD"


def names_commit(argument, repo=REPO):
    return bool(git("rev-parse", "--verify", "-q", argument + "^{commit}", repo=repo))


def not_a_commit(base, repo=REPO):
    """What to say of a BASE that names no commit, or None. A mistyped one (`fast` for `--fast`, `origin/mian`)
    made git fail, and its failure read as "nothing changed": lint and preflight passed having checked no Swift."""
    if base is None or names_commit(base, repo):
        return None
    return f"{base!r} is not a commit: name the BASE to compare with (a branch, a tag, a hash), or none"


def lint(base=None):
    described = base
    if base is None:
        base, described = default_base()
    elif not_a_commit(base):
        print("lint FAILED: " + not_a_commit(base) + where())
        return False
    changed = subprocess.run(["git", "diff", "--name-only", base], cwd=REPO, capture_output=True, text=True).stdout
    untracked = subprocess.run(["git", "ls-files", "--others", "--exclude-standard"], cwd=REPO,
                               capture_output=True, text=True).stdout
    files = sorted({f for f in (changed + untracked).split()
                    if f.endswith(".swift") and re.match(r"(Sources|Tests)/", f) and "CompileCorpus" not in f
                    and os.path.exists(os.path.join(REPO, f))})
    if not files:
        print(f"lint ok (no Swift files changed since {described}, so nothing checked)" + where())
        return True
    problem = swiftlint_problem()
    if problem:
        print("lint FAILED: " + problem + where())
        return False
    code, out = run([swiftlint(), "lint", "--strict", "--quiet", "--config", ".swiftlint.yml", *files], light=True)
    problems = [relative(l)[:240] for l in out.splitlines() if l.strip()]
    for line in problems:
        print(line)
    print((f"lint ok ({len(files)} files changed since {described})" if code == 0
           else f"lint FAILED ({len(problems)} lines, {len(files)} files)") + where())
    return code == 0


def parse_all(rest, names_commit):
    """`all`'s arguments -> (BASE or None, suites), or what is wrong with them.

    `all BASE` once read BASE as a suite to test, matching nothing (H-56, TOOLS-14). A first argument that names a
    commit is BASE, with or without `--`; after it, or after `--`, come suites.
    """
    if "--" in rest:
        split = rest.index("--")
        if split > 1:
            return "all takes at most one BASE before --, not %s" % " ".join(rest[:split])
        return (rest[0] if split == 1 else None), rest[split + 1:]
    if rest and names_commit(rest[0]):
        return rest[0], rest[1:]
    return None, rest


def main(argv):
    if not argv or argv[0] in ("-h", "--help"):
        print(__doc__)
        return 0
    verb, rest = argv[0], argv[1:]
    wrong = parallel_test().wrong_checkout(os.getcwd(), REPO)
    if wrong:
        print("quick.py: " + wrong)
        return 2
    if verb == "build":
        return 0 if build() else 1
    if verb == "test":
        no_build = "--no-build" in rest
        return 0 if test([s for s in rest if s != "--no-build"], build_first=not no_build) else 1
    if verb == "lint":
        return 0 if lint(rest[0] if rest else None) else 1
    if verb == "all":
        parsed = parse_all(rest, names_commit)
        if isinstance(parsed, str):
            print("quick.py: " + parsed)
            return 2
        base, suites = parsed
        ok = test(suites) if suites else build()
        return 0 if lint(base) and ok else 1
    if verb == "preflight":
        path = os.path.join(REPO, "Tools", "Dev", "preflight.py")
        spec = importlib.util.spec_from_file_location("preflight", path)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        return module.main(rest)
    print(f"unknown verb {verb!r}; see --help")
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
