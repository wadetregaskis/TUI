#!/usr/bin/env python3
"""preflight.py: local CI gate that mirrors CI's fast, cross-toolchain, and cross-platform checks.

    Tools/Dev/preflight.py [BASE]           # default gate (validators, builds, 6.4 warnings, WASI, tests)
    Tools/Dev/preflight.py --fast [BASE]    # static validators, SwiftLint, and Tools/ Python tests (~15 s)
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
    """Summarise which areas of the repository changed so gates run only when relevant."""
    swift_sources = any(f.startswith("Sources/") or f == "Package.swift" for f in files)
    swift_tests = any(f.startswith("Tests/") for f in files)
    tui_view = any(f.startswith("Sources/TUIView/") for f in files)
    benchmarks = any(f.startswith("Benchmarks/") for f in files)
    docc = any(".docc/" in f or f.endswith(".docc") for f in files)
    parity = swift_sources or any(f.startswith("Tools/APIParity/") for f in files)
    changed_swift = [f for f in files if f.endswith(".swift") and (f.startswith("Sources/") or f.startswith("Tests/"))]
    return {
        "swift_sources": swift_sources,
        "swift_tests": swift_tests,
        "tui_view": tui_view,
        "benchmarks": benchmarks,
        "docc": docc,
        "parity": parity,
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
    """Run a single gate callable `fn() -> (status, detail)`, and return the status:

    - 'ok' and 'fail';
    - 'skip': there was nothing for it to check, which is a decision, and passes;
    - 'absent': this machine lacks what it needs, so what it checks was not checked (`verdict`)."""
    start = time.monotonic()
    status, detail = fn()
    elapsed = time.monotonic() - start
    suffix = f" — {detail}" if detail else ""
    print(f"  [{status:6s}] {label} ({elapsed:.1f}s){suffix}", flush=True)
    return status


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


def build_kept(command, environment, scratch):
    """`command`, a build into `scratch`, which is kept between runs: (exit code, output), as `quick.run` gives.

    SwiftPM's incremental build can miss that a module's callers need compiling again when a signature changes, and
    then the link lacks the old one's symbol: a real change failed the WebAssembly gate for a fault that wasn't in it
    (2026-12-27). So a link that fails for an undefined symbol is tried once more in an emptied folder, where a symbol
    that is really missing is missing again."""
    code, out = quick.run(command, environment)
    if code == 0 or not UNDEFINED_SYMBOL.search(out) or not os.path.isdir(scratch):
        return code, out
    print(f"    undefined symbols at link: {os.path.basename(scratch)} may hold stale objects, so it is emptied and "
          "built once more", flush=True)
    shutil.rmtree(scratch)
    return quick.run(command, environment)


def exec_cmd(command, environment=None, tail_lines=25, scratch=None):
    """Run `command`, and print the end of what it said if it fails. `scratch` is the kept folder it builds into, if
    it does (`build_kept`)."""
    code, out = build_kept(command, environment, scratch) if scratch else quick.run(command, environment)
    if code == 0:
        return "ok", ""
    lines = [quick.relative(l) for l in out.splitlines() if l.strip()]
    # A build goes on with its other files after an error, so the error is often above the end of its output.
    above = dict.fromkeys(l for l in lines[:-tail_lines] if "error:" in l and l not in lines[-tail_lines:])
    for line in [*list(above)[:10], *lines[-tail_lines:]]:
        print("    " + line[:240], flush=True)
    return "fail", f"exit {code}"


def fast_gates(base, full=False):
    """The 14 fast static, lint, and Python tool unit-test gates matching CI's lint/parity jobs."""
    py = sys.executable
    gates = []
    if full:
        swiftlint = "/opt/homebrew/bin/swiftlint" if os.path.exists("/opt/homebrew/bin/swiftlint") else "swiftlint"
        gates.append(("swiftlint --strict (full)", lambda: exec_cmd([swiftlint, "lint", "--strict", "--quiet", "--config", ".swiftlint.yml"])))
    else:
        gates.append((f"quick.py lint {base}", lambda: ("ok", "") if quick.lint(base) else ("fail", "lint violations")))

    gates.extend([
        ("dedup lint rules", lambda: exec_cmd(["Tools/DedupCheck/test-lint-rules.sh"])),
        ("test module boundaries", lambda: exec_cmd(["./Tools/validate-test-boundaries.sh"])),
        ("target imports (self-test + check)", lambda: (
            exec_cmd([py, "Tools/validate-target-imports.py"])
            if exec_cmd([py, "Tools/validate-target-imports.py", "--self-test"])[0] == "ok"
            else ("fail", "self-test failed")
        )),
        ("windows targets (self-test + check)", lambda: (
            exec_cmd([py, "Tools/validate-windows-targets.py"])
            if exec_cmd([py, "Tools/validate-windows-targets.py", "--self-test"])[0] == "ok"
            else ("fail", "self-test failed")
        )),
        ("package manifest (self-test + check)", lambda: (
            exec_cmd(["./Tools/validate-package-manifest.sh"])
            if exec_cmd(["./Tools/validate-package-manifest.sh", "--self-test"])[0] == "ok"
            else ("fail", "self-test failed")
        )),
        ("RowFillValues generated check", lambda: exec_cmd([py, "Tools/RowFillValues/generate.py", "--check"])),
        ("markdown tables (self-test + check)", lambda: (
            exec_cmd([py, "Tools/validate-markdown-tables.py"])
            if exec_cmd([py, "Tools/validate-markdown-tables.py", "--self-test"])[0] == "ok"
            else ("fail", "self-test failed")
        )),
        ("ratchets (self-test + check)", lambda: (
            exec_cmd([py, "Tools/check-ratchets.py"])
            if exec_cmd([py, "Tools/check-ratchets.py", "--self-test"])[0] == "ok"
            else ("fail", "self-test failed")
        )),
        ("windows filenames (self-test + check)", lambda: (
            exec_cmd([py, "Tools/validate-filenames.py"])
            if exec_cmd([py, "Tools/validate-filenames.py", "--self-test"])[0] == "ok"
            else ("fail", "self-test failed")
        )),
        ("markdown links (self-test + check)", lambda: (
            exec_cmd([py, "Tools/validate-markdown-links.py"])
            if exec_cmd([py, "Tools/validate-markdown-links.py", "--self-test"])[0] == "ok"
            else ("fail", "self-test failed")
        )),
        ("doc links (self-test + check)", lambda: (
            exec_cmd([py, "Tools/validate-doc-links.py"])
            if exec_cmd([py, "Tools/validate-doc-links.py", "--self-test"])[0] == "ok"
            else ("fail", "self-test failed")
        )),
        ("doc ids (self-test + check)", lambda: (
            exec_cmd([py, "Tools/validate-doc-ids.py"])
            if exec_cmd([py, "Tools/validate-doc-ids.py", "--self-test"])[0] == "ok"
            else ("fail", "self-test failed")
        )),
    ])

    tool_suites = [
        ([py, "-m", "unittest", "discover", "-q", "-s", "Tools/APIParity"], "Tools/APIParity tests"),
        ([py, "-m", "unittest", "discover", "-q", "-s", "Tools/ModuleMap"], "Tools/ModuleMap tests"),
        ([py, "-m", "unittest", "discover", "-q", "-s", "Tools/BuildDocs", "-p", "test_*.py"], "Tools/BuildDocs tests"),
        ([py, "-m", "unittest", "discover", "-q", "-s", "Tools/TerminalProbes", "-p", "test_*.py"], "Tools/TerminalProbes tests"),
        ([py, "-I", "-m", "unittest", "discover", "-q", "-s", "Tools/TerminalProfiles", "-p", "test_*.py"], "Tools/TerminalProfiles tests"),
        ([py, "-m", "unittest", "discover", "-q", "-s", "Tools/DedupCheck", "-p", "test_*.py"], "Tools/DedupCheck tests"),
        ([py, "-m", "unittest", "discover", "-q", "-s", "Tools/ProductSmoke", "-p", "test_*.py"], "Tools/ProductSmoke tests"),
        ([py, "-m", "unittest", "discover", "-q", "-s", "Tools/Web", "-p", "test_*.py"], "Tools/Web tests"),
        ([py, "-m", "unittest", "discover", "-q", "-s", "Tools", "-p", "test_check_compiler_warnings.py"], "Tools/check-compiler-warnings tests"),
        ([py, "-m", "unittest", "discover", "-q", "-s", "Tools/Release", "-p", "test_*.py"], "Tools/Release tests"),
        ([py, "-m", "unittest", "discover", "-q", "-s", "Tools/Dev", "-p", "test_*.py"], "Tools/Dev tests"),
        ([py, "-m", "unittest", "discover", "-q", "-s", "Tools/Smoke", "-p", "test_*.py"], "Tools/Smoke tests"),
        ([py, "-m", "unittest", "discover", "-q", "-s", "Tools/Stress", "-p", "test_*.py"], "Tools/Stress tests"),
    ]

    def run_tool_tests():
        for cmd, name in tool_suites:
            status, detail = exec_cmd(cmd)
            if status != "ok":
                return "fail", f"{name} ({detail})"
        return "ok", f"{len(tool_suites)} suites"

    gates.append(("Tools/ Python unit tests", run_tool_tests))
    return gates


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
        status, detail = exec_cmd([sys.executable, "Tools/check-compiler-warnings.py", *logs])
        if status != "ok":
            # A warning that names no file (SwiftPM's own, a linker's) leaves the changed files as the best guess.
            unattributed = changes["changed_swift"]
            return "fail", detail
        return "ok", "0 warnings"
    finally:
        warned = quick.warned_files("\n".join(outputs), REPO)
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


def solver_scope_gate():
    swift = quick.parallel_test().swift_command()
    scratch = os.path.join(REPO, ".build-preflight-scopes")
    return exec_cmd(
        [
            *swift, "build", "--target", "TUI",
            "-j", jobs_count(),
            "--scratch-path", scratch,
            "-Xswiftc", "-Xfrontend", "-Xswiftc", "-solver-scope-threshold=2000",
        ],
        quick.build_env(swift=swift),
    )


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


def stress_counts_gate():
    binary, problem = built_product("Stress")
    if not binary:
        return "fail", problem
    return exec_cmd(["Tools/Stress/selfcheck-sharded.sh", "--binary", binary, "4", "check-counts"], tail_lines=30)


def stress_selfcheck_gate():
    binary, problem = built_product("Stress")
    if not binary:
        return "fail", problem
    env = dict(quick.env())
    env["TUI_VERIFY_RENDER_MEMO"] = "1"
    return exec_cmd(["Tools/Stress/selfcheck-sharded.sh", "--binary", binary, "4", "selfcheck"], env, tail_lines=30)


def release_and_dedup_gate():
    # The scripts after it look for this build with `$SWIFT` too, and would build it again with another swift's.
    swift = quick.parallel_test().swift_command()
    status, detail = exec_cmd([*swift, "build", "-c", "release", "-j", jobs_count()], quick.build_env(swift=swift))
    if platform.system() != "Darwin":
        return status, detail
    if status != "ok":
        return status, f"release build ({detail})"
    status, detail = exec_cmd(["Tools/check-span-compatibility.sh"])
    if status != "ok":
        return status, f"span check ({detail})"
    return exec_cmd(["Tools/DedupCheck/ci-check.sh"], tail_lines=40)


def build_plan(opts, base, changes):
    """Return ordered list of (label, callable) gates for this preflight run."""
    gates = list(fast_gates(base, full=opts["full"]))
    if opts["fast"]:
        return gates

    needs_swift = opts["full"] or changes["swift_sources"] or changes["swift_tests"] or changes["benchmarks"]
    if needs_swift:
        gates.append(("default build (0 warnings)", lambda: ("ok", "") if quick.build() else ("fail", "build failed")))
        if platform.system() == "Darwin" and (opts["full"] or changes["swift_sources"]):
            gates.append(("Module map (modulemap.py check)", lambda: exec_cmd([sys.executable, "Tools/ModuleMap/modulemap.py", "check"])))
            gates.append(("Public API baseline", lambda: exec_cmd([sys.executable, "Tools/Release/api_baseline.py", "--check", "--skip-build"])))
            gates.append(("SwiftUI compile corpora", lambda: exec_cmd(["Tools/APIParity/compile_corpus.sh"])))
        gates.append(("Swift 6.4 strict-safety & benchmarks warnings", lambda: swift64_warnings_gate(changes)))
        gates.append(("WebAssembly (wasm32) --build-tests", wasm_build_gate))
        if opts["full"] or opts["linux"]:
            gates.append(("Static Linux build (no tests)", linux_build_gate))
        if opts["full"] or changes["swift_sources"]:
            gates.append(("solver-scope budget (6.2 @ 2000)", solver_scope_gate))
        if platform.system() == "Darwin" and (opts["full"] or changes["parity"]):
            gates.append(("SwiftUI API parity", lambda: exec_cmd([sys.executable, "Tools/APIParity/api_parity.py", "--check"])))
        if not opts["no_tests"]:
            gates.append(("full parallel test suite", parallel_tests_gate))
            if opts["full"] or changes["tui_view"]:
                gates.append(("BodyKeep suites (TUI_KEEP_BODIES=all)", kept_body_tests_gate))
            if opts["full"] and platform.system() == "Darwin":
                gates.append(("full suite on one task thread", one_thread_tests_gate))
            gates.append(("Stress --check-counts", stress_counts_gate))
    else:
        gates.append(("Swift builds & tests", lambda: ("skip", f"no Swift files changed since {base}")))

    if platform.system() == "Darwin" and (opts["full"] or changes["docc"]):
        gates.append((
            "DocC strict build",
            lambda: exec_cmd(["./Tools/BuildDocs/build-docs.sh", "--output", ".build-preflight-docc", "--static-hosting", "--strict"]),
        ))

    if opts["full"]:
        gates.append(("Stress --selfcheck (render memo verified)", stress_selfcheck_gate))
        if platform.system() == "Darwin":
            gates.append(("library product smoke", lambda: exec_cmd(["Tools/ProductSmoke/verify-products.sh"], tail_lines=30)))
        gates.append(("release + Span + DedupCheck + PTY smoke", release_and_dedup_gate))

    return gates


def run_gates(gates):
    """Execute `gates` in order, stopping on first failure. Returns (ok, summary dict, labels not checked).

    An absent toolchain doesn't stop the run: the gates after it have as much to say."""
    counts = {"ok": 0, "skip": 0, "absent": 0, "fail": 0}
    unchecked = []
    for label, fn in gates:
        status = run_step(label, fn)
        counts[status] += 1
        if status == "absent":
            unchecked.append(label)
        if status == "fail":
            return False, counts, unchecked
    return True, counts, unchecked


def verdict(ok, unchecked, allow_skips):
    """-> (whether the run passed, how its last line starts).

    The last line is the one that is read and quoted, so it names every gate this machine could not run."""
    passed = ok and (allow_skips or not unchecked)
    said = "preflight ok" if passed else "preflight FAILED"
    if unchecked:
        said += ", NOT CHECKED: " + ", ".join(unchecked)
        if ok and not passed:
            said += " (install what each needs, or pass --allow-skips)"
    return passed, said


def main(argv):
    if "-h" in argv or "--help" in argv:
        print(__doc__)
        return 0
    wrong = quick.wrong_checkout(os.getcwd(), REPO)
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
    ok, counts, unchecked = run_gates(build_plan(opts, base, changes))
    elapsed = time.monotonic() - start
    allow_skips = opts["allow_skips"] or os.environ.get("TUI_PREFLIGHT_ALLOW_SKIPS") == "1"
    passed, said = verdict(ok, unchecked, allow_skips)
    print(
        f"{said} ({counts['ok']} ok, {counts['skip']} skipped, {counts['absent']} not installed, "
        f"{counts['fail']} failed, {elapsed:.1f}s){quick.where()}",
        flush=True,
    )
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
