#!/usr/bin/env python3
"""preflight.py: local CI gate that mirrors CI's fast, cross-toolchain, and cross-platform checks.

    Tools/Dev/preflight.py [BASE]           # default gate (validators, builds, 6.4 warnings, WASI, tests)
    Tools/Dev/preflight.py --fast [BASE]    # static validators, SwiftLint, and Tools/ Python tests (a minute or two)
    Tools/Dev/preflight.py --full [BASE]    # default + release build, Span check, DedupCheck, PTY smoke, DocC, Linux
    Tools/Dev/preflight.py --no-tests       # everything in default except the full parallel test suite
    Tools/Dev/preflight.py --linux          # also cross-build for Static Linux
    Tools/Dev/preflight.py --allow-skips    # pass without a toolchain or SDK that isn't installed (see below)

Invoked directly or through `Tools/Dev/quick.py preflight ...` on the development machine before
handing off or pushing commits. Intentionally not wired to a git `pre-push` hook, since pushes may
happen from a separate machine without the local build and toolchain setup.

Persistent scratch directories (`.build-preflight-*`, ignored by `.gitignore`'s `.build-*/`) keep
cross-toolchain and cross-platform builds incremental after the first run. When a Swift 6.4 build
reports warnings, the files they name are recorded in `.build-preflight-64/.warned-files`, whether or
not the build went on to fail, and touched before the next Swift 6.4 check so incremental builds never
silently hide an unresolved warning without disturbing `.build/`'s mtimes on clean runs. The default
build keeps the same record in `.build/.warned-files` (quick.py's `touch_warned`).

A gate this machine can't run, as it has no Swift 6.4 toolchain or no WebAssembly SDK, fails the run, and the last line
names it: "preflight ok" is read as "Swift 6.4 and wasm32 were checked". `--allow-skips`, or
`TUI_PREFLIGHT_ALLOW_SKIPS=1` for a machine that never has them, passes without, and the last line still names them.
"""

import glob
import os
import platform
import re
import shutil
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)

import quick  # noqa: E402

REPO = quick.REPO


def parse_args(argv):
    """Parse CLI flags -> (options dict, base or None), or an error string."""
    opts = {"fast": False, "full": False, "no_tests": False, "linux": False, "allow_skips": False}
    positional = []
    for arg in argv:
        if arg == "--fast":
            opts["fast"] = True
        elif arg == "--full":
            opts["full"] = True
        elif arg == "--no-tests":
            opts["no_tests"] = True
        elif arg == "--linux":
            opts["linux"] = True
        elif arg == "--allow-skips":
            opts["allow_skips"] = True
        elif arg.startswith("-"):
            return f"unknown option {arg!r}; expected --fast, --full, --no-tests, --linux, or --allow-skips"
        else:
            positional.append(arg)
    if opts["fast"] and opts["full"]:
        return "--fast and --full cannot be combined"
    if len(positional) > 1:
        return "expected at most one BASE commit, got: " + " ".join(positional)
    return opts, (positional[0] if positional else None)


def changed_files(base, repo=REPO):
    """Sorted list of tracked-changed and untracked files relative to `repo` since `base`.

    git failing is an error, never an empty list: that would read as "nothing changed" and skip every Swift gate."""
    listed = subprocess.run(["git", "diff", "--name-only", base], cwd=repo, capture_output=True, text=True)
    if listed.returncode != 0:
        raise SystemExit(f"preflight.py: git diff against {base!r} failed: {listed.stderr.strip()[:300]}")
    diff = listed.stdout
    untracked = subprocess.run(
        ["git", "ls-files", "--others", "--exclude-standard"], cwd=repo, capture_output=True, text=True
    ).stdout
    return sorted({f for f in (diff + "\n" + untracked).splitlines() if f.strip()})


def classify_changes(files):
    """Which gates the changed files call for: the sources a gate checks, and the files it checks them against.

    A gate's own files belong here as much as Swift's: a commit that only explained a parity gap in `parity-map.json`,
    or only tightened `.swiftlint.yml`, once ran none of the gates that read them, and passed."""
    def changed(*prefixes):
        return any(f.startswith(prefixes) for f in files)

    def tool(folder):
        """A change to the tool in `folder` itself, not to its notes or its own tests, which the fast gates run."""
        return any(f.startswith(folder) and not f.endswith(".md") and not os.path.basename(f).startswith("test_")
                   for f in files)

    swift_sources = changed("Sources/") or "Package.swift" in files
    changed_swift = [f for f in files if f.endswith(".swift") and (f.startswith("Sources/") or f.startswith("Tests/"))]
    return {
        "swift_sources": swift_sources,
        "swift_tests": changed("Tests/"),
        "tui_view": changed("Sources/TUIView/"),
        "benchmarks": changed("Benchmarks/"),
        "docc": any(".docc/" in f or f.endswith(".docc") for f in files),
        "lint_config": ".swiftlint.yml" in files,
        "module_map": swift_sources or tool("Tools/ModuleMap/"),
        "api_baseline": swift_sources or tool("Tools/Release/api"),
        "parity": swift_sources or tool("Tools/APIParity/"),
        "test_harness": tool("Tools/ParallelTest/"),
        "stress_harness": tool("Tools/Stress/"),
        # The smoke walks both apps.
        "smoke": tool("Tools/Smoke/") or changed("Sources/Example/", "Sources/Stress/"),
        "changed_swift": changed_swift,
    }


def version_of(path):
    """The numbers of a toolchain's or an SDK's name, in order: 6.4.10 is newer than 6.4.9, which text order denies."""
    return [int(number) for number in re.findall(r"\d+", path)]


def find_toolchain_swift(prefix, search_roots=None):
    """Return the newest installed `<prefix>*.xctoolchain/usr/bin/swift` path, or None."""
    roots = search_roots or [
        os.path.expanduser("~/Library/Developer/Toolchains"),
        "/Library/Developer/Toolchains",
    ]
    candidates = []
    for root in roots:
        pattern = os.path.join(root, f"{prefix}*.xctoolchain", "usr", "bin", "swift")
        for path in glob.glob(pattern):
            if os.path.isfile(path) and os.access(path, os.X_OK):
                candidates.append(path)
    # A release before a snapshot, whose date would read as a newer version.
    return max(candidates, key=lambda path: ("-RELEASE" in path, version_of(toolchain_name(path))), default=None)


def toolchain_name(swift_bin):
    """`swift-6.3.4-RELEASE`, from `…/swift-6.3.4-RELEASE.xctoolchain/usr/bin/swift`."""
    return os.path.basename(swift_bin.split(".xctoolchain")[0])


def installed_sdks(swift_bin):
    """Return the set of Swift SDK IDs known to `swift_bin`, or None when they could not be listed.

    None, not an empty set: a listing that timed out on a loaded machine once read as "SDK not installed",
    and the WebAssembly gate was skipped with an SDK in place (2026-12-19).
    """
    try:
        proc = subprocess.run([swift_bin, "sdk", "list"], cwd=REPO, capture_output=True, text=True, timeout=120)
    except (OSError, subprocess.SubprocessError):
        return None
    if proc.returncode != 0:
        return None
    return {line.strip() for line in proc.stdout.splitlines() if line.strip() and not line.startswith(" ")}


def matching_sdk(swift_bin, sdks, kind):
    """The SDK of `kind` (`wasm`, `static-linux`) in `sdks` that is of the same release as `swift_bin`, or None.

    An SDK works with its own release's compiler only. Named here by a version instead, the gate skipped itself, saying
    "not installed", as soon as the machine had the next patch's toolchain and SDK."""
    named = re.compile(re.escape(f"{toolchain_name(swift_bin)}_{kind}") + r"(-[\d.]+)?")
    found = [sdk for sdk in sdks if named.fullmatch(sdk)]
    return max(found, key=version_of) if found else None


def jobs_count():
    return str(max(1, (os.cpu_count() or 4) // 3))


def run_step(label, fn):
    """Run a single gate callable `fn() -> (status, detail)`, and return the two. A status is one of:

    - 'ok' and 'fail';
    - 'note': it passed, and leaves the author something to do, which the last line repeats;
    - 'skip': there was nothing for it to check, which is a decision, and passes;
    - 'absent': this machine lacks what it needs, so what it checks was not checked (`verdict`)."""
    start = time.monotonic()
    status, detail = fn()
    elapsed = time.monotonic() - start
    suffix = f" — {detail}" if detail else ""
    print(f"  [{status:6s}] {label} ({elapsed:.1f}s){suffix}", flush=True)
    return status, detail


def built_product(name):
    """-> (the path of the product `name` of the default build, None), or (None, why there is none).

    Asked of the swift that built it, as parallel_test.py asks for the test binaries: `.build/debug` is only where the
    native build system puts them, so with `$SWIFT` naming another toolchain the gate played an older build's Stress."""
    parallel_test = quick.parallel_test()
    command = [*parallel_test.swift_command(), "build", "--show-bin-path"]
    try:
        shown = subprocess.run(command, cwd=REPO, env=parallel_test.build_environment(command, quick.env()),
                               capture_output=True, text=True)
    except OSError as error:
        return None, f"`{' '.join(command)}` failed: {error}"
    if shown.returncode != 0:
        return None, f"`{' '.join(command)}` failed: {shown.stderr.strip()[:200]}"
    path = os.path.join(shown.stdout.strip(), name)
    return (path, None) if os.path.isfile(path) else (None, f"missing {quick.relative(path)} (build first)")


# What a linker says of a symbol no object defines: wasm-ld and lld, Apple's ld, and gold or bfd.
UNDEFINED_SYMBOL = re.compile(r"\bundefined symbols?\b|\bundefined reference to\b", re.IGNORECASE)


def release_bin_dir(swift, environment):
    """The release output folder `swift` builds into, if it exists inside `REPO/.build`, or None."""
    try:
        shown = subprocess.run(
            [*swift, "build", "-c", "release", "--show-bin-path"],
            cwd=REPO, env=environment, capture_output=True, text=True,
        )
    except OSError:
        return None
    if shown.returncode != 0:
        return None
    path = shown.stdout.strip()
    if not path:
        return None
    real = os.path.realpath(path)
    build_root = os.path.realpath(os.path.join(REPO, ".build"))
    return real if real.startswith(build_root + os.sep) and os.path.isdir(real) else None


def build_kept(command, environment, scratch):
    """`command`, a build into `scratch`, which is kept between runs: (exit code, output), as `quick.run` gives.

    SwiftPM's incremental build can miss that a module's callers need compiling again when a signature changes, and
    then the link lacks the old one's symbol: a real change failed the WebAssembly gate for a fault that wasn't in it
    (2026-12-27), and the same stale-object failure can hit the incremental release link. So a link that fails for an
    undefined symbol is tried once more after emptying `scratch`, where a symbol that is really missing is missing
    again. `scratch` may be a path, or a callable that resolves one only when a link fails that way."""
    code, out = quick.run(command, environment)
    if code == 0 or not UNDEFINED_SYMBOL.search(out):
        return code, out
    folder = scratch() if callable(scratch) else scratch
    if not folder or not os.path.isdir(folder):
        return code, out
    real_folder, real_repo = os.path.realpath(folder), os.path.realpath(REPO)
    shown = (os.path.relpath(real_folder, real_repo)
             if real_folder.startswith(real_repo + os.sep) else os.path.basename(folder))
    print(f"    undefined symbols at link: {shown} may hold stale objects, so it is emptied and "
          "built once more", flush=True)
    shutil.rmtree(folder)
    return quick.run(command, environment)


def exec_cmd(command, environment=None, tail_lines=25, scratch=None, light=False):
    """Run `command`, and print the end of what it said if it fails. `scratch` is the kept folder it builds into, if
    it does (`build_kept`). `light` is for a check that neither builds nor runs the tests: it doesn't go through
    TUI_RUN_WRAPPER, where one of 1.3 s once waited nine minutes for its turn to build."""
    code, out = build_kept(command, environment, scratch) if scratch else quick.run(command, environment, light)
    return judged(code, out, tail_lines)


def judged(code, out, tail_lines=25):
    """A gate's (status, detail) for a command that said `out`, the end of which is printed if it failed."""
    if code == 0:
        return "ok", ""
    lines = [quick.relative(l) for l in out.splitlines() if l.strip()]
    # A build goes on with its other files after an error, so the error is often above the end of its output.
    above = dict.fromkeys(l for l in lines[:-tail_lines] if "error:" in l and l not in lines[-tail_lines:])
    for line in [*list(above)[:10], *lines[-tail_lines:]]:
        print("    " + line[:240], flush=True)
    return "fail", f"exit {code}"


def checked(script):
    """The gate that runs `script`'s `--self-test`, which proves it still finds what it looks for, and then `script`."""
    command = [sys.executable, script] if script.endswith(".py") else ["./" + script]

    def gate():
        if exec_cmd([*command, "--self-test"], light=True)[0] != "ok":
            return "fail", "self-test failed"
        return exec_cmd(command, light=True)

    return gate


def ratchets_gate():
    """The ratchets, and any limit that can come down: slack left in one is room for the next thing it should stop."""
    if exec_cmd([sys.executable, "Tools/check-ratchets.py", "--self-test"], light=True)[0] != "ok":
        return "fail", "self-test failed"
    code, out = quick.run([sys.executable, "Tools/check-ratchets.py"], light=True)
    status, detail = judged(code, out)
    slack = re.findall(r"(?m)^(\d+ .*), under the limit of (\d+): lower it", out)
    if status == "ok" and slack:
        return "note", "lower the limit in Tools/check-ratchets.py: " + ", ".join(
            f"{found} (limit {limit})" for found, limit in slack)
    return status, detail


def python_suites():
    """The folders under Tools/ with Python tests of their own. Found, not listed: from a list, the test runner's own
    suite and two more had been left out."""
    return sorted({os.path.relpath(os.path.dirname(path), REPO).replace(os.sep, "/")
                   for path in glob.glob(os.path.join(REPO, "Tools", "**", "test_*.py"), recursive=True)})


# A folder whose tests run without the current directory on Python's path (`-I`), as the tool itself does.
ISOLATED_SUITES = {"Tools/TerminalProfiles"}


def python_tests_gate():
    # As CI runs them: with CI unset, Tools/Profiling adds a drive of the last build's Example, whose key timings a
    # busy machine misses.
    environment = {**quick.env(), "CI": "true"}
    suites = python_suites()
    for folder in suites:
        isolated = ["-I"] if folder in ISOLATED_SUITES else []
        status, detail = exec_cmd(
            [sys.executable, *isolated, "-m", "unittest", "discover", "-q", "-s", folder, "-p", "test_*.py"],
            environment, light=True)
        if status != "ok":
            return "fail", f"{folder} tests ({detail})"
    return "ok", f"{len(suites)} suites"


def whole_tree_lint_gate():
    problem = quick.swiftlint_problem()
    if problem:
        return "fail", problem
    return exec_cmd([quick.swiftlint(), "lint", "--strict", "--quiet", "--config", ".swiftlint.yml"], light=True)


def apple_prose_gate():
    """No doc comment copies Apple's. The check passes where there is no Xcode to read Apple's from, having checked
    nothing: that is an absence here."""
    code, out = quick.run([sys.executable, "Tools/Docs/apple_prose_check.py"], light=True)
    if code == 0 and "skipping" in out:
        return "absent", out.strip().splitlines()[-1][:240]
    for line in out.splitlines() if code != 0 else []:
        print("    " + line[:240], flush=True)
    return ("ok", "") if code == 0 else ("fail", f"exit {code}")


def fast_gates(base, full=False):
    """The static checks, the lint and the tools' own tests: CI's `lint` job, and what its macOS jobs run without a
    build. test_preflight.py holds the two lists together (`TestSameChecksAsCI`): add a check to both."""
    py = sys.executable
    lint = (("swiftlint --strict (full)", whole_tree_lint_gate) if full else
            (f"quick.py lint {base}", lambda: ("ok", "") if quick.lint(base) else ("fail", "lint violations")))
    prose = [("no doc comment copies Apple's", apple_prose_gate)] if platform.system() == "Darwin" else []
    return [
        lint,
        ("dedup lint rules", lambda: exec_cmd(["Tools/DedupCheck/test-lint-rules.sh"], light=True)),
        ("test module boundaries (self-test + check)", checked("Tools/validate-test-boundaries.sh")),
        ("target imports (self-test + check)", checked("Tools/validate-target-imports.py")),
        ("windows targets (self-test + check)", checked("Tools/validate-windows-targets.py")),
        ("package manifest (self-test + check)", checked("Tools/validate-package-manifest.sh")),
        ("RowFillValues generated check", lambda: exec_cmd([py, "Tools/RowFillValues/generate.py", "--check"], light=True)),
        ("markdown tables (self-test + check)", checked("Tools/validate-markdown-tables.py")),
        ("ratchets (self-test + check)", ratchets_gate),
        ("windows filenames (self-test + check)", checked("Tools/validate-filenames.py")),
        ("markdown links (self-test + check)", checked("Tools/validate-markdown-links.py")),
        ("doc links (self-test + check)", checked("Tools/validate-doc-links.py")),
        ("doc ids (self-test + check)", checked("Tools/validate-doc-ids.py")),
        *prose,
        ("Tools/ Python unit tests", python_tests_gate),
    ]


# A warning, so a failure here, for an expression that takes over five seconds to type-check. The solver-scope
# budget can't cover the tests (`#expect`'s expansions go over it), and one in a test once took 43 s unseen.
SLOW_EXPRESSION_FLAGS = [
    "-Xswiftc", "-Xfrontend", "-Xswiftc", "-warn-long-expression-type-checking=5000",
]


def swift64_warnings_gate(changes):
    """Build with Swift 6.4 into `.build-preflight-64` and verify zero TUI compiler warnings."""
    swift64 = find_toolchain_swift("swift-6.4")
    if not swift64:
        return "absent", "no swift-6.4*.xctoolchain installed"

    scratch = os.path.join(REPO, ".build-preflight-64")
    warned_marker = os.path.join(scratch, ".warned-files")
    remembered = quick.touch_warned(warned_marker, REPO)

    # What to remember for the next run, however this one ends: the files the warnings name. A build that failed
    # used to record nothing, so the warning beside its error was not compiled again once the error was fixed;
    # and a check that failed recorded the files that had changed, which need not be the ones that warned.
    logs, outputs, built, unattributed = [], [], False, []
    try:
        with tempfile.NamedTemporaryFile(prefix="tui-preflight-64-", suffix=".log", delete=False) as tf:
            build_log = tf.name
        logs.append(build_log)
        code, out = build_kept(
            [swift64, "build", "--build-tests", "-j", jobs_count(), "--scratch-path", scratch, *SLOW_EXPRESSION_FLAGS],
            None,
            scratch,
        )
        outputs.append(out)
        with open(build_log, "w", encoding="utf-8") as handle:
            handle.write(out)
        if code != 0:
            for line in [quick.relative(l) for l in out.splitlines() if l.strip()][-30:]:
                print("    " + line[:240], flush=True)
            return "fail", f"swift-6.4 build exited {code}"

        if changes["swift_sources"] or changes["benchmarks"]:
            with tempfile.NamedTemporaryFile(prefix="tui-preflight-bench-", suffix=".log", delete=False) as tf:
                bench_log = tf.name
            logs.append(bench_log)
            bench_env = dict(quick.env())
            bench_env["TUI_BENCHMARKS"] = "1"
            bcode, bout = quick.run(
                [
                    swift64, "build", "--target", "TUIBenchmarks",
                    "-j", jobs_count(),
                    "--scratch-path", scratch,
                    *SLOW_EXPRESSION_FLAGS,
                ],
                bench_env,
            )
            outputs.append(bout)
            with open(bench_log, "w", encoding="utf-8") as handle:
                handle.write(bout)
            if bcode != 0:
                for line in [quick.relative(l) for l in bout.splitlines() if l.strip()][-30:]:
                    print("    " + line[:240], flush=True)
                return "fail", f"TUIBenchmarks build exited {bcode}"

        built = True
        status, detail = exec_cmd([sys.executable, "Tools/check-compiler-warnings.py", *logs], light=True)
        if status != "ok":
            # A warning that names no file (SwiftPM's own, a linker's) leaves the changed files as the best guess.
            unattributed = changes["changed_swift"]
            return "fail", detail
        return "ok", "0 warnings"
    finally:
        own, _ = quick.compiler_warnings().parse("\n".join(outputs).splitlines())
        warned = quick.warned_files(own, REPO)
        quick.remember_warned(warned_marker, warned or unattributed, built, remembered)
        for path in logs:
            if os.path.exists(path):
                os.unlink(path)


def wasm_build_gate():
    swift63 = find_toolchain_swift("swift-6.3")
    if not swift63:
        return "absent", "no swift-6.3*.xctoolchain installed"
    sdks = installed_sdks(swift63)
    if sdks is None:
        return "fail", f"`{swift63} sdk list` failed or timed out"
    sdk = matching_sdk(swift63, sdks, "wasm")
    if not sdk:
        return "absent", f"no {toolchain_name(swift63)}_wasm SDK installed for the toolchain {toolchain_name(swift63)}"
    scratch = os.path.join(REPO, ".build-preflight-wasm")
    return exec_cmd(
        [
            swift63, "build",
            "--swift-sdk", sdk,
            "--static-swift-stdlib",
            "--build-tests",
            "-j", jobs_count(),
            "--scratch-path", scratch,
            "--toolset", "Tools/Web/wasm-stack-toolset.json",
        ],
        quick.build_env(),
        scratch=scratch,
    )


def linux_build_gate():
    """Build everything but the tests for Linux: the static SDK has no Testing module. The WebAssembly gate builds them,
    with the same Foundation as Linux's."""
    swift64 = find_toolchain_swift("swift-6.4")
    if not swift64:
        return "absent", "no swift-6.4*.xctoolchain installed"
    listed = installed_sdks(swift64)
    if listed is None:
        return "fail", f"`{swift64} sdk list` failed or timed out"
    sdk = matching_sdk(swift64, listed, "static-linux")
    if not sdk:
        return "absent", f"no {toolchain_name(swift64)}_static-linux SDK installed for the toolchain {toolchain_name(swift64)}"
    scratch = os.path.join(REPO, ".build-preflight-linux")
    return exec_cmd(
        [
            swift64, "build",
            "--swift-sdk", sdk,
            "--triple", "aarch64-swift-linux-musl",  # an SDK for both architectures asks which
            "-j", jobs_count(),
            "--scratch-path", scratch,
        ],
        quick.build_env(),
        scratch=scratch,
    )


def solver_scope_caps():
    """CI's cap on the type checker's work for one expression, by Swift: from ci.yml's matrix, whose macOS lanes each
    give their own. The lane on Xcode's Swift, not a swift.org one, is "6.2"."""
    caps = {}
    for lane in re.split(r"(?m)^ +- name: ", quick.workflow())[1:]:
        cap = re.search(r"(?m)^ +solver_scopes: (\d+)", lane)
        if cap:
            caps[re.search(r'(?m)^ +swift: "([^"]*)"', lane)[1] or "6.2"] = int(cap[1])
    return caps


def solver_scope_build(swift, cap, scratch):
    return exec_cmd(
        [
            *swift, "build", "--target", "TUI",
            "-j", jobs_count(),
            "--scratch-path", os.path.join(REPO, scratch),
            "-Xswiftc", "-Xfrontend", "-Xswiftc", f"-solver-scope-threshold={cap}",
        ],
        quick.build_env(swift=swift),
    )


def solver_scope_gate_64(cap):
    """The cap that binds: 6.4 counts most code lower than 6.2 does, but the generated tables the same, so a table that
    grew past 6.4's cap passed 6.2's here and failed in CI."""
    swift64 = find_toolchain_swift("swift-6.4")
    if not swift64:
        return "absent", "no swift-6.4*.xctoolchain installed"
    # A folder of its own: these flags in the 6.4 build's would compile everything again, there and back, each run.
    return solver_scope_build([swift64], cap, ".build-preflight-scopes-64")


def solver_scope_gate(cap):
    """6.2's cap, with the swift that builds, where that counts as 6.2 does. On 6.4 it would hold almost nothing."""
    swift = quick.parallel_test().swift_command()
    try:
        shown = subprocess.run([*swift, "--version"], capture_output=True, text=True, cwd=REPO,
                               env=quick.parallel_test().build_environment(swift, quick.env()))
    except OSError as error:
        return "fail", f"`{' '.join(swift)} --version` failed: {error}"
    version = re.search(r"Swift version (\d+)\.(\d+)", shown.stdout)
    if not version:
        return "fail", f"`{' '.join(swift)} --version` gave no version"
    if (int(version[1]), int(version[2])) >= (6, 4):
        return "skip", f"`{' '.join(swift)}` is {version[1]}.{version[2]}, which 6.4's cap holds"
    return solver_scope_build(swift, cap, ".build-preflight-scopes")


def parallel_tests_gate():
    cmd = [sys.executable, "Tools/ParallelTest/parallel_test.py", "-j", "8", "--no-build"]
    return exec_cmd(cmd, tail_lines=40)


def kept_body_tests_gate():
    """Run kept-body/state suites with `TUI_KEEP_BODIES=all` so BodyKeep bugs surface on idle hosts."""
    env = dict(quick.env())
    env["TUI_KEEP_BODIES"] = "all"
    cmd = [
        sys.executable,
        "Tools/ParallelTest/parallel_test.py",
        "-j", "4",
        "--no-build",
        # One each: a suite renamed away then fails the gate by name, where one regex of the three passed on two.
        "--filter", "StateKeptValueTests",
        "--filter", "KeptBodyEnvironmentBoxTests",
        "--filter", "BodyKeepTests",
    ]
    return exec_cmd(cmd, env, tail_lines=40)


def one_thread_tests_gate():
    """The suite with one thread for all of Swift's tasks, where a task that blocks its thread stops everything.

    The pool has a thread a core, so a test server waiting in `accept` in a task went unseen on fourteen cores and hung
    CI's three (2026-12-28). A real deadlock, not a slow test: `parallel_test.py` samples and names whatever is stuck.
    """
    env = dict(quick.env())
    env["LIBDISPATCH_COOPERATIVE_POOL_STRICT"] = "1"
    return exec_cmd([sys.executable, "Tools/ParallelTest/parallel_test.py", "-j", "8", "--no-build"], env, tail_lines=40)


def german_tests_gate():
    """The suite on a machine set to German, for the suites that read TUI's own English words and don't say so.

    A suite that does names `.rendersEnglishUI`; one that forgot passes here, and fails for a developer whose computer
    speaks another language. Advisory, so a failure is a note and not this gate's verdict (owner, 2026-12-27)."""
    env = {**quick.env(), "LANGUAGE": "de", "LC_ALL": "de_DE.UTF-8"}
    status, detail = exec_cmd(
        [sys.executable, "Tools/ParallelTest/parallel_test.py", "-j", "8", "--no-build"], env, tail_lines=40)
    if status == "fail":
        return "note", "the suite fails in German: name .rendersEnglishUI on each suite that reads TUI's own words"
    return status, detail


def stress_counts_gate():
    binary, problem = built_product("Stress")
    if not binary:
        return "fail", problem
    code, out = quick.run(["Tools/Stress/selfcheck-sharded.sh", "--binary", binary, "4", "check-counts"])
    status, detail = judged(code, out, tail_lines=30)
    better = re.search(r"(?m)^check-counts: .*; (\d+) counts improved", out)
    if status == "ok" and better:
        # A fall passes, and a later rise can spend it unless RecordedCounts.txt is re-recorded.
        return "note", f"{better[1]} Stress counts improved: re-record RecordedCounts.txt, with the reasons"
    return status, detail


def stress_selfcheck_gate():
    binary, problem = built_product("Stress")
    if not binary:
        return "fail", problem
    env = dict(quick.env())
    env["TUI_VERIFY_RENDER_MEMO"] = "1"
    return exec_cmd(["Tools/Stress/selfcheck-sharded.sh", "--binary", binary, "4", "selfcheck"], env, tail_lines=30)


def pty_smoke_gate():
    """A shallow walk of Example and Stress in a PTY, as CI's lanes make it."""
    binary, problem = built_product("Example")
    if not binary:
        return "fail", problem
    return exec_cmd(["./Tools/Smoke/ci-pty-smoke.sh", "quick", os.path.dirname(binary)], tail_lines=40)


def release_and_dedup_gate():
    # The scripts after it look for this build with `$SWIFT` too, and would build it again with another swift's.
    swift = quick.parallel_test().swift_command()
    show_env = quick.parallel_test().build_environment(swift, quick.env())
    status, detail = exec_cmd(
        [*swift, "build", "-c", "release", "-j", jobs_count()],
        quick.build_env(swift=swift),
        scratch=lambda: release_bin_dir(swift, show_env),
    )
    if platform.system() != "Darwin":
        return status, detail
    if status != "ok":
        return status, f"release build ({detail})"
    status, detail = exec_cmd(["Tools/check-span-compatibility.sh"])
    if status != "ok":
        return status, f"span check ({detail})"
    return exec_cmd(["Tools/DedupCheck/ci-check.sh"], tail_lines=40)


def build_plan(opts, base, changes):
    """Return ordered list of (label, callable) gates for this preflight run.

    The gates the change doesn't call for (`classify_changes`) are named on a skip line, so that "ok" isn't read as
    their verdict. Those that only `--full` or `--linux` runs aren't: that is the mode's choice, not the change's."""
    full, tests = opts["full"], not opts["no_tests"]
    fast = list(fast_gates(base, full=full or changes["lint_config"]))
    if opts["fast"]:
        return fast

    mac, windows = platform.system() == "Darwin", platform.system() == "Windows"
    py = sys.executable
    swift = changes["swift_sources"] or changes["swift_tests"] or changes["benchmarks"]
    sources = changes["swift_sources"]
    caps = solver_scope_caps()
    # (label, gate, whether this mode on this machine runs it, whether the change calls for it), in order.
    after_build = [
        ("Module map (modulemap.py check)", lambda: exec_cmd([py, "Tools/ModuleMap/modulemap.py", "check"], light=True),
         mac, changes["module_map"]),
        ("Public API baseline", lambda: exec_cmd([py, "Tools/Release/api_baseline.py", "--check", "--skip-build"]),
         mac, changes["api_baseline"]),
        ("SwiftUI compile corpora", lambda: exec_cmd(["Tools/APIParity/compile_corpus.sh"]), mac, changes["parity"]),
        ("Swift 6.4 strict-safety & benchmarks warnings", lambda: swift64_warnings_gate(changes), True, swift),
        ("WebAssembly (wasm32) --build-tests", wasm_build_gate, True, swift),
        ("Static Linux build (no tests)", linux_build_gate, full or opts["linux"], swift),
        (f"solver-scope budget (6.4 @ {caps['6.4']})", lambda: solver_scope_gate_64(caps["6.4"]), True, sources),
        (f"solver-scope budget (6.2 @ {caps['6.2']})", lambda: solver_scope_gate(caps["6.2"]), True, sources),
        ("SwiftUI API parity", lambda: exec_cmd([py, "Tools/APIParity/api_parity.py", "--check"]),
         mac, changes["parity"]),
        ("full parallel test suite", parallel_tests_gate, tests, swift or changes["test_harness"]),
        ("BodyKeep suites (TUI_KEEP_BODIES=all)", kept_body_tests_gate, tests, changes["tui_view"]),
        ("full suite on one task thread", one_thread_tests_gate, tests and full and mac, swift),
        ("full suite in German", german_tests_gate, tests and full and not windows, swift),
        ("Stress --check-counts", stress_counts_gate, tests, swift or changes["stress_harness"]),
        # With --full, the last gate walks the apps, all their pages.
        ("PTY smoke (quick)", pty_smoke_gate, tests and not full and not windows, changes["smoke"]),
    ]
    wanted = [(label, gate) for label, gate, runs, called_for in after_build if runs and (called_for or full)]
    build = ("default build (0 warnings)", lambda: ("ok", "") if quick.build() else ("fail", "build failed"))
    gates = fast + ([build, *wanted] if wanted else [])
    left_out = [label for label, _, runs, called_for in after_build if runs and not (called_for or full)]
    if left_out:
        detail = f"nothing they check changed since {base}: " + ", ".join(left_out if wanted else [build[0], *left_out])
        gates.append(("gates not called for", lambda: ("skip", detail)))

    if mac and (full or changes["docc"]):
        gates.append((
            "DocC strict build",
            lambda: exec_cmd(["./Tools/BuildDocs/build-docs.sh", "--output", ".build-preflight-docc", "--static-hosting", "--strict"]),
        ))

    if full:
        gates.append(("Stress --selfcheck (render memo verified)", stress_selfcheck_gate))
        if mac:
            gates.append(("library product smoke", lambda: exec_cmd(["Tools/ProductSmoke/verify-products.sh"], tail_lines=30)))
        gates.append(("release + Span + DedupCheck + PTY smoke", release_and_dedup_gate))

    return gates


def run_gates(gates):
    """Execute `gates` in order, stopping on first failure. Returns (ok, summary dict, labels not checked, notes).

    An absent toolchain doesn't stop the run: the gates after it have as much to say."""
    counts = {"ok": 0, "skip": 0, "absent": 0, "fail": 0}
    unchecked, notes = [], []
    for label, fn in gates:
        status, detail = run_step(label, fn)
        counts["ok" if status == "note" else status] += 1
        if status == "note":
            notes.append(detail)
        if status == "absent":
            unchecked.append(label)
        if status == "fail":
            return False, counts, unchecked, notes
    return True, counts, unchecked, notes


def verdict(ok, unchecked, notes, allow_skips):
    """-> (whether the run passed, how its last line starts).

    The last line is the one that is read and quoted, so it names every gate this machine could not run."""
    passed = ok and (allow_skips or not unchecked)
    said = "preflight ok" if passed else "preflight FAILED"
    if unchecked:
        said += ", NOT CHECKED: " + ", ".join(unchecked)
        if ok and not passed:
            said += " (install what each needs, or pass --allow-skips)"
    if notes:
        said += "; " + "; ".join(notes)
    return passed, said


def main(argv):
    if "-h" in argv or "--help" in argv:
        print(__doc__)
        return 0
    wrong = quick.parallel_test().wrong_checkout(os.getcwd(), REPO)
    if wrong:
        print("preflight.py: " + wrong)
        return 2
    parsed = parse_args(argv)
    if isinstance(parsed, str):
        print("preflight.py: " + parsed)
        return 2
    opts, base = parsed
    if quick.not_a_commit(base):
        print("preflight.py: " + quick.not_a_commit(base))
        return 2
    if base is None:
        base, described = quick.default_base()
    else:
        described = base

    files = changed_files(base)
    changes = classify_changes(files)
    mode = "full" if opts["full"] else ("fast" if opts["fast"] else "default")
    print(f"preflight ({mode}) against {described}: {len(files)} changed file(s){quick.where()}", flush=True)

    start = time.monotonic()
    ok, counts, unchecked, notes = run_gates(build_plan(opts, base, changes))
    elapsed = time.monotonic() - start
    allow_skips = opts["allow_skips"] or os.environ.get("TUI_PREFLIGHT_ALLOW_SKIPS") == "1"
    passed, said = verdict(ok, unchecked, notes, allow_skips)
    print(
        f"{said} ({counts['ok']} ok, {counts['skip']} skipped, {counts['absent']} not installed, "
        f"{counts['fail']} failed, {elapsed:.1f}s){quick.where()}",
        flush=True,
    )
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
