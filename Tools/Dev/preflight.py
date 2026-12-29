#!/usr/bin/env python3
"""preflight.py: local CI gate that mirrors CI's fast, cross-toolchain, and cross-platform checks.

    Tools/Dev/preflight.py [BASE]           # default gate (validators, builds, 6.4 warnings, WASI, tests)
    Tools/Dev/preflight.py --fast [BASE]    # static validators, SwiftLint, and Tools/ Python tests (~15 s)
    Tools/Dev/preflight.py --full [BASE]    # default + release build, Span check, DedupCheck, PTY smoke, DocC, Linux
    Tools/Dev/preflight.py --no-tests       # everything in default except the full parallel test suite
    Tools/Dev/preflight.py --linux          # also cross-build for Static Linux if the SDK is installed

Invoked directly or through `Tools/Dev/quick.py preflight ...` on the development machine before
handing off or pushing commits. Intentionally not wired to a git `pre-push` hook, since pushes may
happen from a separate machine without the local build and toolchain setup.

Persistent scratch directories (`.build-preflight-*`, ignored by `.gitignore`'s `.build-*/`) keep
cross-toolchain and cross-platform builds incremental after the first run. When a Swift 6.4 build
reports warnings, the files they name are recorded in `.build-preflight-64/.warned-files`, whether or
not the build went on to fail, and touched before the next Swift 6.4 check so incremental builds never
silently hide an unresolved warning without disturbing `.build/`'s mtimes on clean runs. The default
build keeps the same record in `.build/.warned-files` (quick.py's `touch_warned`).
"""

import glob
import os
import platform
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
    opts = {"fast": False, "full": False, "no_tests": False, "linux": False}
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
        elif arg.startswith("-"):
            return f"unknown option {arg!r}; expected --fast, --full, --no-tests, or --linux"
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
    return sorted(candidates)[-1] if candidates else None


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


def jobs_count():
    return str(max(1, (os.cpu_count() or 4) // 3))


def run_step(label, fn):
    """Run a single gate callable `fn() -> (status, detail)` where status is 'ok', 'skip', or 'fail'."""
    start = time.monotonic()
    status, detail = fn()
    elapsed = time.monotonic() - start
    suffix = f" — {detail}" if detail else ""
    print(f"  [{status:4s}] {label} ({elapsed:.1f}s){suffix}", flush=True)
    return status


def exec_cmd(command, environment=None, tail_lines=25):
    code, out = quick.run(command, environment)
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
        return "skip", "no swift-6.4*.xctoolchain installed"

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
        code, out = quick.run(
            [swift64, "build", "--build-tests", "-j", jobs_count(), "--scratch-path", scratch, *SLOW_EXPRESSION_FLAGS]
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
    swift63 = find_toolchain_swift("swift-6.3.3") or find_toolchain_swift("swift-6.3")
    if not swift63:
        return "skip", "no swift-6.3*.xctoolchain installed"
    sdks = installed_sdks(swift63)
    if sdks is None:
        return "fail", f"`{swift63} sdk list` failed or timed out"
    if "swift-6.3.3-RELEASE_wasm" not in sdks:
        return "skip", "swift-6.3.3-RELEASE_wasm SDK not installed"
    scratch = os.path.join(REPO, ".build-preflight-wasm")
    return exec_cmd(
        [
            swift63, "build",
            "--swift-sdk", "swift-6.3.3-RELEASE_wasm",
            "--static-swift-stdlib",
            "--build-tests",
            "-j", jobs_count(),
            "--scratch-path", scratch,
            "--toolset", "Tools/Web/wasm-stack-toolset.json",
        ],
        quick.build_env(),
    )


def linux_build_gate():
    """Build everything but the tests for Linux: the static SDK has no Testing module. The WebAssembly gate builds them,
    with the same Foundation as Linux's."""
    swift64 = find_toolchain_swift("swift-6.4")
    if not swift64:
        return "skip", "no swift-6.4*.xctoolchain installed"
    listed = installed_sdks(swift64)
    if listed is None:
        return "fail", f"`{swift64} sdk list` failed or timed out"
    sdks = sorted(s for s in listed if "static-linux" in s)
    if not sdks:
        return "skip", "no static-linux Swift SDK installed"
    scratch = os.path.join(REPO, ".build-preflight-linux")
    return exec_cmd(
        [
            swift64, "build",
            "--swift-sdk", sdks[-1],
            "--triple", "aarch64-swift-linux-musl",  # an SDK for both architectures asks which
            "-j", jobs_count(),
            "--scratch-path", scratch,
        ],
        quick.build_env(),
    )


def solver_scope_gate():
    scratch = os.path.join(REPO, ".build-preflight-scopes")
    return exec_cmd(
        [
            "swift", "build", "--target", "TUI",
            "-j", jobs_count(),
            "--scratch-path", scratch,
            "-Xswiftc", "-Xfrontend", "-Xswiftc", "-solver-scope-threshold=2000",
        ],
        quick.build_env(),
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
    binary = os.path.join(REPO, ".build", "debug", "Stress")
    if not os.path.isfile(binary):
        return "fail", "missing .build/debug/Stress (build first)"
    return exec_cmd(["Tools/Stress/selfcheck-sharded.sh", "--binary", binary, "4", "check-counts"], tail_lines=30)


def stress_selfcheck_gate():
    binary = os.path.join(REPO, ".build", "debug", "Stress")
    if not os.path.isfile(binary):
        return "fail", "missing .build/debug/Stress (build first)"
    env = dict(quick.env())
    env["TUI_VERIFY_RENDER_MEMO"] = "1"
    return exec_cmd(["Tools/Stress/selfcheck-sharded.sh", "--binary", binary, "4", "selfcheck"], env, tail_lines=30)


def release_and_dedup_gate():
    if platform.system() != "Darwin":
        return exec_cmd(["swift", "build", "-c", "release", "-j", jobs_count()], quick.build_env())
    status, detail = exec_cmd(["swift", "build", "-c", "release", "-j", jobs_count()], quick.build_env())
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
    """Execute `gates` in order, stopping on first failure. Returns (ok, summary dict)."""
    counts = {"ok": 0, "skip": 0, "fail": 0}
    for label, fn in gates:
        status = run_step(label, fn)
        counts[status] += 1
        if status == "fail":
            return False, counts
    return True, counts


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
    ok, counts = run_gates(build_plan(opts, base, changes))
    elapsed = time.monotonic() - start
    verdict = "preflight ok" if ok else "preflight FAILED"
    print(
        f"{verdict} ({counts['ok']} ok, {counts['skip']} skipped, {counts['fail']} failed, {elapsed:.1f}s){quick.where()}",
        flush=True,
    )
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
