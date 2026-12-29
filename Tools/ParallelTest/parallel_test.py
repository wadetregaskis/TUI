#!/usr/bin/env python3
"""
Run the whole test suite in N processes instead of one, and prove it ran.

WHY THIS EXISTS
---------------
`swift test` runs the suite in a single process. swift-testing already runs
suites concurrently *within* that process, but 81% of this package's tests are
in `@MainActor` suites, so they queue on one actor. Sampling a single-process
run shows 77% of the late-regime CPU in `syscall_thread_switch` /
`__workq_kernreturn` / `__ulock_wait2` — eleven cooperative-pool threads
burning CPU taking turns at the main actor. That CPU is contention, not work.

Each process gets its OWN main actor, so splitting the suite across processes
turns that contention back into throughput. Measured on this repo, 12 logical
cores (see CONTRIBUTING.md for the full before/after):

    swift test (one process)   51.6 s suite / 59.7 s wall
    this harness, -j 6         ~15 s

WHERE IT RUNS
-------------
Locally, as an accelerant for anyone running the suite repeatedly, and on
CI's macOS and Linux lanes (`-j 4 --no-build --full-failing-logs`), where one
`swift test` process had grown to 290–650 s a run and once outlasted a test's
600 s sleep. It is not a different *selection* of tests: it runs all of them,
and refuses to report success unless it can prove it.

THE FOUR TRAPS THIS HARNESS IS BUILT AROUND
-------------------------------------------
1. `swift test --filter` CANNOT be used to shard. Concurrent `swift test`
   invocations serialise on the SwiftPM build database lock (4 concurrent
   1.6 s runs took 7.3 s), and worse, a lock-starved process can die with
   "database is locked / no tests found" having run NOTHING. Measured: 1 run
   in 4 silently lost 2,168 tests while being the slowest of the four. So we
   take the build lock exactly once, up front, and then invoke
   `swiftpm-testing-helper` directly (on Linux, the test binary itself, as
   `swift test` does there) — neither touches the build database.

2. The helper SILENTLY IGNORES unknown flags. Passing `--no-such-flag` does
   not error; it runs the entire suite. So a typo or a future toolchain
   renaming `--filter` would make every process run everything — slow, and
   still "passing". Hence `check_selection`: every process must report the
   exact number of tests the partition predicted for it.

3. Nothing may be hard-coded. The groups are derived at runtime from
   `--list-tests`, so a suite added today is partitioned today. Weights come
   from a cache that is advisory only: an unknown test gets the median weight
   and still runs.

4. A test's apparent DURATION is not its cost. swift-testing starts tests with
   unbounded concurrency, so in an ordinary run they nearly all start at once
   and then queue on the main actor: the median test "lasted" 49.05 s of a
   53.1 s run. Both obvious timing sources are really completion timestamps —
   the xunit `time` attribute has the same shape. Weights therefore come only
   from a `--calibrate` run, which is serial, and are written only if the
   event stream proves it stayed serial.

RECONCILIATION IS THE POINT
---------------------------
Speed is worthless if a process quietly runs nothing. Every run is gated on:
  * the union of test IDs equals the enumerated suite exactly (no missing, no
    extra), and no test ran twice;
  * each process ran exactly the count the static proof predicted;
  * every process produced a parseable summary line, and any process that
    reports a failure is accounted for by a named failing test.
Any of those failing is a hard failure, whatever the exit codes said.

Usage:
    [SWIFT="xcrun --toolchain <id> swift"]
    Tools/ParallelTest/parallel_test.py [-j N] [--calibrate] [--plan-only]
                                        [--filter REGEX]... [--no-build]
                                        [--release] [--scratch-path DIR]
                                        [--build-system NAME]
                                        [--expect-known-issues N]
                                        [--full-failing-logs] [--json PATH]

Runs on macOS (swift.org, Xcode and Command Line Tools toolchains), Linux and
Windows, with SwiftPM's native build system or swift-build; see "Toolchains and
platforms" in README.md.
"""

import argparse
import json
import math
import ntpath
import os
import plistlib
import posixpath
import re
import shlex
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import xml.etree.ElementTree as ET
from collections import defaultdict

WINDOWS = os.name == "nt"

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
WORK = os.path.join(REPO, ".build", "parallel-test")
WEIGHTS = os.path.join(WORK, "weights.json")

# One run at a time on a machine, whichever checkout or worktree it comes from.
# A run already fills half the cores with test processes, and on a 16 GiB
# machine two of them (plus their builds) push each other into memory
# compression and swap: each gets slower, and together they are slower than
# the same two in turn. So a second run waits for the first. Deliberately in
# /tmp rather than $TMPDIR, which can differ per sandbox or agent, and a flock
# rather than a pid file: the kernel drops it when its holder exits, however
# that happens, so a crashed run never leaves the next one waiting. Windows has
# no /tmp, and its user's temporary directory is the nearest it has to one.
LOCK_PATH = os.environ.get(
    "TUI_PARALLEL_TEST_LOCK",
    os.path.join(tempfile.gettempdir(), "tui-parallel-test.lock") if WINDOWS
    else "/tmp/tui-parallel-test.lock")
# How long a test process may write nothing, and do next to nothing, before it counts as hung (`kill_stalled`): twice
# the longest silence measured in a full run with `-j 8`, 133 s, while tests share the main actor.
STALL_SECONDS = int(os.environ.get("TUI_PARALLEL_TEST_STALL_SECONDS", "300"))
# And one that writes nothing but is working. On a slow machine every test of a group can be under way at once, each
# waiting its turn on the main actor, and none ends for minutes: CI's Swift 6.2 Linux job lost a group to the limit
# above, 300 s silent after using 539 s of processor time in 466 s. A test that spins for ever looks the same, so there
# is an end to it all the same.
BUSY_STALL_SECONDS = max(
    STALL_SECONDS, int(os.environ.get("TUI_PARALLEL_TEST_BUSY_STALL_SECONDS", "1800")))
# How much of one core counts as working.
BUSY_CORE_SHARE = 0.1

# swift-testing's final line. Everything after "seconds" is one clause built
# from a three-way switch on (any error, any warning, any known issue), and it
# is captured WHOLE rather than matched shape by shape. An earlier version
# enumerated the shapes, knew three of the eight, and so reported "produced no
# summary line" — which reads like a dead or hung process — for a group that
# had simply failed. All eight, transcribed from a probe package run against
# the toolchains themselves (the warning shapes need 6.3: 6.2.4 ships no
# Issue.Severity, so there a run can only take the four without one):
#   passed after 0.001 seconds.
#   passed after 0.001 seconds with 3 known issues.
#   passed after 0.001 seconds with 2 warnings.
#   passed after 0.001 seconds with 2 warnings and 3 known issues.
#   failed after 0.001 seconds with 1 issue.
#   failed after 0.001 seconds with 5 issues (including 3 known issues).
#   failed after 0.001 seconds with 5 issues (including 3 warnings).
#   failed after 0.001 seconds with 9 issues (including 3 warnings and 4 known issues).
# The known count is then read out of that clause BY NAME, so a reworded or
# newly added clause costs the count and not the whole line; --expect-known-
# issues is the cross-check that a silent rewording has not zeroed it. `\n` is
# in the character class because Python's `[^.]` DOES match a newline, and
# without it a summary line that lost its period would swallow the lines after
# it — including, on a killed process, lines that are not a summary at all.
SUMMARY_RE = re.compile(
    r"Test run with (\d+) tests? in (\d+) suites? (passed|failed) after "
    r"([\d.]+) seconds( with [^.\n]*)?\.")
KNOWN_ISSUES_RE = re.compile(r"(\d+) known issues?")

# The event stream spells a test's ID with its declaration site appended:
#   TUIViewTests.BindableTests/projectedValueRoundTrip()/BindableTests.swift:41:6
# The xunit output omits that, and so does `--list-tests`, except for a test whose
# suite and name are also in another module, so strip it from both to join them.
SOURCE_LOC_RE = re.compile(r"/[^/]+\.swift:\d+:\d+$")

# Control characters XML 1.0 forbids outright (tab, LF and CR are legal).
XML_ILLEGAL_RE = re.compile(rb"[\x00-\x08\x0b\x0c\x0e-\x1f]")

# Metacharacters common to Python's `re` and Swift's `Regex`. Test IDs today use
# only [A-Za-z0-9_./():] — `:` and `/` are literal in both engines and are
# deliberately NOT escaped, because Python's own re.escape would emit e.g. `\&`
# for other characters and Swift's engine rejects unknown escapes.
META = set(r".^$*+?()[]{}|\/")


def escape_regex(s):
    """Escape for both Python `re` and Swift `Regex`."""
    return "".join("\\" + c if c in META else c for c in s)


def suite_of(test_id):
    """'Module.Suite/test()' -> 'Module.Suite'. Nested suites keep their dots."""
    return test_id.split("/", 1)[0]


def strip_source_location(event_test_id):
    """Event-stream test ID -> the ID xunit uses."""
    return SOURCE_LOC_RE.sub("", event_test_id)


def listed_ids(text):
    """`--list-tests`' output -> the set of test IDs, as xunit spells them.

    A test whose suite and name are also in another module is listed with its
    declaration site. Left on, it reconciled with nothing: every such test was
    reported once as never run and once as not enumerated."""
    lines = (line.strip() for line in text.splitlines())
    return {strip_source_location(line) for line in lines if "/" in line}


def pattern_for_suite(suite):
    """Every test in a suite, and nothing that merely starts with its name."""
    return "^" + escape_regex(suite) + "/"


def pattern_for_test(test_id):
    """One test. The trailing `(?:/|$)` is what keeps `foo()` from also
    selecting a hypothetical `foo()Extra`, while still matching the
    source-location-suffixed spelling the runtime may hand the matcher."""
    return "^" + escape_regex(test_id) + r"(?:/|$)"


def parse_summary_text(text):
    """The LAST summary line's numbers, or None.

    Last, not first: per-test lines also say "recorded a known issue", and a
    first-match parse reports a handful of known issues for a run whose summary
    says 21.
    """
    ms = SUMMARY_RE.findall(text)
    if not ms:
        return None
    tests, suites, verdict, secs, clause = ms[-1]
    m = KNOWN_ISSUES_RE.search(clause)
    return {
        "tests": int(tests),
        "suites": int(suites),
        "passed": verdict == "passed",
        "seconds": float(secs),
        "known": int(m.group(1)) if m else 0,
    }


class XunitError(Exception):
    """An xunit file that could not be read even after sanitising."""


def parse_xunit(path):
    """-> (set of 'Module.Suite/test()' ids, set of failed ids, count).

    The sanitising step is not defensive programming, it is required: swift-
    testing writes failure messages verbatim, and this package's expectations
    quote ANSI escape sequences, so a failed comparison puts a raw 0x1b into an
    attribute. That is illegal in XML 1.0 and makes the file unparseable — and
    it happens only on a FAILING run, which is the one file the gate most needs
    to read. Strip the control characters rather than lose it.
    """
    ids, failed, n = set(), set(), 0
    if not os.path.exists(path):
        return ids, failed, n
    with open(path, "rb") as fh:
        raw = XML_ILLEGAL_RE.sub(b"", fh.read())
    try:
        root = ET.fromstring(raw)
    except ET.ParseError as exc:
        raise XunitError("%s is not parseable even sanitised (%s)" % (path, exc))
    for case in root.iter("testcase"):
        tid = "%s/%s" % (case.get("classname"), case.get("name"))
        ids.add(tid)
        n += 1
        if case.find("failure") is not None or case.find("error") is not None:
            failed.add(tid)
    return ids, failed, n


def durations_from_event_stream(path):
    """Per-test wall durations from a swift-testing v0 event stream.

    ONLY MEANINGFUL FROM A `--no-parallel` RUN. swift-testing starts tests with
    unbounded concurrency, so in a normal run nearly every test is "started"
    immediately and then sits queueing on the main actor: measured here, the
    median test "lasted" 49.05 s of a 53.1 s run and the durations summed to
    296,541 s. Those numbers describe the queue, not the test. The same run
    with --no-parallel gives a median of 0.11 ms and a sum that matches the
    reported suite time. `peak_concurrency` is the guard that tells the two
    apart before any of it is believed.

    A test a trait skips (`.disabled`, `.enabled(if:)` false) never starts:
    the stream gives it one `testSkipped` event and no start or end. It is
    measured all the same — it costs nothing — so it is timed at 0 rather than
    left untimed, which would make a calibration refuse to write the table.
    """
    started, ended, skipped = {}, {}, set()
    with open(path, "r", encoding="utf-8", errors="replace") as fh:
        for line in fh:
            line = line.strip()
            if not line:
                continue
            try:
                rec = json.loads(line)
            except ValueError:
                continue
            if rec.get("kind") != "event":
                continue
            p = rec.get("payload", {})
            tid = p.get("testID")
            if not tid or "/" not in tid:  # suites have no '/', and we want tests
                continue
            if p.get("kind") == "testSkipped":  # needs no instant: it is 0
                skipped.add(tid)
                continue
            when = p.get("instant", {}).get("absolute")
            if when is None:
                continue
            if p.get("kind") == "testStarted":
                started[tid] = when
            elif p.get("kind") == "testEnded":
                ended[tid] = when
    durations = {strip_source_location(t): 0.0 for t in skipped}
    durations.update({strip_source_location(t): ended[t] - started[t]
                      for t in ended if t in started})
    return durations


def peak_concurrency(path):
    """The most tests ever in flight at once in an event stream.

    1 means the run really was serial and its durations are costs. Anything
    higher means they are queueing times and must not become weights. This
    exists because the helper SILENTLY IGNORES flags it does not recognise, so
    `--no-parallel` going away in some future toolchain would not raise an
    error — it would quietly poison the weights instead.
    """
    marks = []
    with open(path, "r", encoding="utf-8", errors="replace") as fh:
        for line in fh:
            line = line.strip()
            if not line:
                continue
            try:
                rec = json.loads(line)
            except ValueError:
                continue
            if rec.get("kind") != "event":
                continue
            p = rec.get("payload", {})
            tid, kind = p.get("testID"), p.get("kind")
            if not tid or "/" not in tid or kind not in ("testStarted", "testEnded"):
                continue
            when = p.get("instant", {}).get("absolute")
            if when is not None:
                marks.append((when, 1 if kind == "testStarted" else -1))
    marks.sort()
    live = peak = 0
    for _, delta in marks:
        live += delta
        peak = max(peak, live)
    return peak


def lpt(items, n):
    """Longest-processing-time-first bin packing. items: [(key, weight)].

    Returns at most `n` bins and never an empty one: with fewer items than
    processes (a filter selecting two tests under -j 4) the spare bins are
    dropped, because an empty bin's pattern `^(?:)` selects EVERY test.
    """
    bins = [[] for _ in range(n)]
    loads = [0.0] * n
    for key, weight in sorted(items, key=lambda kv: -kv[1]):
        i = min(range(n), key=lambda b: (loads[b], len(bins[b])))
        bins[i].append(key)
        loads[i] += weight
    kept = [i for i in range(n) if bins[i]]
    return [bins[i] for i in kept], [loads[i] for i in kept]


def build_items(ids, weights, n, enumerated=None):
    """Group tests into packable items, splitting only the suites that need it.

    A suite is kept whole — related tests share fixtures and cache lines — but a
    suite heavier than one bin's fair share would set the critical path all by
    itself, so those are exploded into individual tests. The floor is then the
    single slowest TEST, which nothing can split further.

    `enumerated` is every test the binaries list, filtered or not. A suite's
    pattern selects ALL of that suite's tests, so a suite is kept whole only
    when every one of its enumerated tests is in `ids`; one a `--filter` cut
    into is given as its selected tests. Without `enumerated`, `ids` is taken
    to be the whole enumeration (an unfiltered run).
    """
    by_suite = {}
    for tid in ids:
        by_suite.setdefault(suite_of(tid), []).append(tid)
    in_suite = defaultdict(int)
    for tid in (ids if enumerated is None else enumerated):
        in_suite[suite_of(tid)] += 1
    suite_weight = {s: sum(weights.get(t, 0.0) for t in ts)
                    for s, ts in by_suite.items()}
    total = sum(suite_weight.values())
    fair = total / n if n else total
    items, split = [], []
    for s, ts in by_suite.items():
        heavy = suite_weight[s] > fair and len(ts) > 1
        if heavy or len(ts) < in_suite[s]:
            if heavy:
                split.append(s)
            items += [(("test", t), weights.get(t, 0.0)) for t in ts]
        else:
            items.append((("suite", s), suite_weight[s]))
    return items, split, total


def group_pattern(keys):
    """One `--filter` regex selecting exactly the given suites and tests."""
    bodies = []
    for kind, name in sorted(keys):
        pat = pattern_for_suite(name) if kind == "suite" else pattern_for_test(name)
        bodies.append(pat[1:])  # drop the per-alternative '^'; hoisted below
    return "^(?:" + "|".join(bodies) + ")"


def prove(patterns, ids, enumerated=None):
    """Re-derive what each pattern selects and refuse anything but a partition.

    The proof runs in Python's regex engine while the selection will run in
    Swift's. They agree on this dialect, but 'agree' is an assumption, so the
    runtime `check_selection` gate re-checks the counts against these numbers
    from the processes' own output.

    Each pattern is matched against `enumerated`, every test the binaries
    hold, because that is what the binary will match it against: proved over
    the filtered `ids` alone, a suite's pattern looked exact while it ran the
    suite's unselected tests too. A test outside `ids` that a pattern selects
    is `extra`.
    """
    ids = set(ids)
    universe = ids if enumerated is None else ids | set(enumerated)
    seen, dupes, counts = set(), set(), []
    for pat in patterns:
        rx = re.compile(pat)
        sel = {i for i in universe if rx.search(i)}
        dupes |= seen & sel
        seen |= sel
        counts.append(len(sel))
    return {
        "counts": counts,
        "union": len(seen),
        "missing": sorted(ids - seen),
        "extra": sorted(seen - ids),
        "dupes": sorted(dupes),
        "exact": seen == ids and not dupes,
    }


def partition(ids, enumerated, weights, jobs):
    """-> (bins, loads, patterns, proof, split, total): the groups a run makes of the
    selected `ids` out of every `enumerated` test, and the proof that each
    group's pattern selects exactly its own tests out of all of them."""
    items, split, total = build_items(ids, weights, jobs, enumerated)
    bins, loads = lpt(items, jobs)
    patterns = [group_pattern(b) for b in bins]
    return bins, loads, patterns, prove(patterns, ids, enumerated), split, total


# ---------------------------------------------------------------- environment
#
# Everything below mirrors how `swift test` itself launches swift-testing, so
# that a run here is the same program in the same environment as a run there,
# on every toolchain CI uses. The references are SwiftPM's own sources —
# `SwiftTestCommand.swift` (`TestRunner.args(forTestAt:)`),
# `Utilities/TestingSupport.swift` (`constructTestEnvironment`),
# `UserToolchain.deriveSwiftTestingPath` and `SwiftSDK.sdkPlatformPaths` — read
# at the `release/6.2`, `release/6.3` and `swift-6.4.0-RELEASE` tags. Where
# they differ, the note says which one is followed.

# What a RELEASE build of the tests needs beyond `-c release` (`--release`):
#
# - `-enable-testing`: `@testable import` needs a module built for testing,
#   and SwiftPM gives only debug builds that.
# - `-DTUI_TEST_SUPPORT`: the test-support targets define it for debug only, so
#   that a plain release build compiles them empty (Package.swift says why).
# - `-DDEBUG` and `-assert-config Debug`: the invariant checks ON, which is the
#   point of the run. `assert` and `assertionFailure` are kept in `-O` code,
#   and the `#if DEBUG` checks (`FrameBuffer`'s line widths, a view's own
#   environment resolution, a soft trap stopping the run) are compiled in. So
#   is `#if DEBUG`'s one other effect, the heavier-subtree line in
#   `PlainViewMemo`, which tests that mean to cross it set themselves.
#
# Everything else is release: `-O`, whole-module, release inlining and
# specialisation, and the exclusivity checks `-O` leaves on. What differs under
# `-O` is what this run is for.
RELEASE_TEST_FLAGS = [
    "-Xswiftc", "-enable-testing",
    "-Xswiftc", "-DTUI_TEST_SUPPORT",
    "-Xswiftc", "-DDEBUG",
    "-Xswiftc", "-assert-config", "-Xswiftc", "Debug",
]

# And on Windows, capture propagation off, for a compiler bug (Swift 6.2.4,
# 6.3.3 and 6.4.2, 2026-11-21): at `-O` it specialises the thunk that starts a
# module's async `main` on that module's `async_Main`, under a name made from
# that name alone, the same in every module, which the linker takes for one.
# The test binary links the Example app's objects, which come first, so its
# runner's `main` started the Example instead ("standard input and output are
# not a terminal") and `--list-tests` listed nothing. Off in the app's module
# alone is enough, but a flag here reaches every module.
WINDOWS_RELEASE_TEST_FLAGS = [
    "-Xswiftc", "-Xllvm", "-Xswiftc", "-sil-disable-pass=capture-prop",
]


def build_configuration_args(release, scratch_path=None, build_system=None, windows=WINDOWS):
    """What `swift build` takes to build, or to name, the configuration run.

    `scratch_path` is the build directory when it is not `.build`, as when
    each toolchain builds into its own (`swift build --scratch-path`), and
    `build_system` SwiftPM's `--build-system` when not its default: on a
    Windows machine with two toolchains installed, 6.4's default stops before
    building, and only `native` builds.
    """
    chosen = (["--scratch-path", scratch_path] if scratch_path else []) + \
        (["--build-system", build_system] if build_system else [])
    if not release:
        return chosen
    return chosen + ["-c", "release"] + RELEASE_TEST_FLAGS + (WINDOWS_RELEASE_TEST_FLAGS if windows else [])


def build_command(configuration, build_jobs=None):
    """The arguments to `swift` that build the tests in `configuration`.

    `build_jobs` caps the compiles run at once, which SwiftPM otherwise sets
    to one a core: built optimised with Swift 6.4.2, the largest test module
    takes 5.9 GB to compile (TUIAppTests, Windows, 2026-11-22), and at one a
    core a 16 GB machine ran out, the compiler crashing somewhere new each
    time. `--build-jobs 2` built them all.
    """
    return ["build", "--build-tests"] + (["-j", str(build_jobs)] if build_jobs else []) + configuration


def swift_command(environ=None, windows=None):
    """The `swift` to drive, as an argv prefix.

    `$SWIFT` when it is set, which is how CI's macOS lanes name their toolchain:
    `xcrun --toolchain <bundle id> swift` for a swift.org one, plain `swift`
    under Xcode. Otherwise `swift` from PATH — swiftly's default, locally.
    Every build, `--show-bin-path` and `-print-target-info` goes through it, so
    the toolchain that runs the tests is the one that built them.

    On Windows, where a backslash separates a path and is no escape, it is
    split as cmd.exe splits it: a quoted path keeps its spaces, and its
    backslashes.
    """
    environ = os.environ if environ is None else environ
    text = environ.get("SWIFT") or "swift"
    if windows is None:
        windows = WINDOWS
    if not windows:
        return shlex.split(text)
    return [w[1:-1] if len(w) > 1 and w[0] == w[-1] == '"' else w
            for w in shlex.split(text, posix=False)]


# What a build keeps of the caller's environment (`build_environment`): what
# picks the toolchain, the SDK and the package graph (TUI_BENCHMARKS, which
# Package.swift reads: a new `Context.environment` read there belongs here
# too), and the few a process expects. The same list as
# Tools/Profiling/record.sh's, so one tool's build after another's finds the
# same environment.
BUILD_ENVIRONMENT = ("HOME", "TMPDIR", "USER", "LOGNAME", "DEVELOPER_DIR", "TOOLCHAINS",
                     "SDKROOT", "TUI_BENCHMARKS", "SWIFTLY_HOME_DIR", "SWIFTLY_BIN_DIR",
                     "SWIFTLY_TOOLCHAINS_DIR")
SYSTEM_PATH = "/usr/bin:/bin:/usr/sbin:/sbin"


def build_environment(swift, environ=None, windows=None, which=shutil.which):
    """The environment `swift build` runs in: a fixed one, not the caller's.

    SwiftPM plans a build afresh ("Planning build") whenever its environment
    differs from the last plan's, and with Swift 6.2 and 6.3 a fresh plan
    writes the default traits' defines (`-DDeadStripUnusedAPI
    -DUnexportTUISymbols`) in a Set's order, which differs from process to
    process. When the pair swaps, every Swift module's command line changes
    and all 35 recompile, to byte-identical outputs: about half of all
    re-plans (measured 2026-11-29; 6.4.3 keeps one order). The caller's
    environment does change between builds (a test's TUI_* variables, the
    shell's), so the build gets only BUILD_ENVIRONMENT and a PATH of the
    swift's own directory and the system's. The tests still run in the
    caller's environment. Windows keeps the caller's: its toolchains need more
    of it (SDKROOT, Path's DLL directories), and it is not measured there.

    A fixed environment still re-plans now and then: the second build into a
    new build directory does, and so does the first after a build from another
    tool. So SwiftPM also hashes deterministically
    (`SWIFT_DETERMINISTIC_HASHING`): its Sets then iterate in one order in
    every process, the defines keep their order, and a re-plan recompiles
    nothing (measured: 8 forced re-plans in a row, about 9 s each, none
    compiling). The variable reaches the compilers too, which are mostly C++;
    a clean build with it has not been timed.
    """
    environ = os.environ if environ is None else environ
    if WINDOWS if windows is None else windows:
        return dict(environ)
    env = {name: environ[name] for name in BUILD_ENVIRONMENT if environ.get(name)}
    env["SWIFT_DETERMINISTIC_HASHING"] = "1"
    found = which(swift[0], path=environ.get("PATH", os.defpath))
    env["PATH"] = os.path.dirname(found) + ":" + SYSTEM_PATH if found else SYSTEM_PATH
    return env


class Toolchain(object):
    """How to launch a test binary: through `helper` (macOS), or directly
    (`helper` None: Linux and Windows), with `env` merged over the parent's
    environment. `where` says where its swift-testing comes from."""

    def __init__(self, helper, env, darwin, where):
        self.helper, self.env, self.darwin, self.where = helper, env, darwin, where


def append_path(env, environ, key, value, sep=":"):
    """SwiftPM's `Environment.appendPath`: after whatever is already there —
    the user's own setting wins — separated by `sep` (`:`, or Windows's `;`)."""
    old = env.get(key, environ.get(key, ""))
    env[key] = old + sep + value if old else value


def prepend_path(env, environ, key, value, sep=":"):
    """SwiftPM's `Environment.prependPath`: before whatever is already there."""
    old = env.get(key, environ.get(key, ""))
    env[key] = value + sep + old if old else value


def compiler_version(info):
    """(major, minor) of the compiler `-print-target-info` describes, or None.

    SwiftPM ships in the same toolchain as the compiler, so this is also the
    version of the `swift test` being mirrored. Spellings seen: "Apple Swift
    version 6.2.4 (swift-6.2.4-RELEASE)" (swift.org, macOS), "Apple Swift
    version 6.2.3 (swiftlang-6.2.3.3.21 …)" (Xcode), "Swift version 6.4
    (swift-6.4-RELEASE)" (Linux), "Swift version 6.5-dev (…)" (trunk)."""
    m = re.search(r"Swift version (\d+)\.(\d+)", info.get("compilerVersion", ""))
    return (int(m.group(1)), int(m.group(2))) if m else None


def product_library_dirs(version, bin_dir):
    """The directories `swift test` puts on the library path for the products.

    From 6.4, `constructTestEnvironment` appends each test product's parent
    directory to `.libraryPath` — DYLD_LIBRARY_PATH on macOS, LD_LIBRARY_PATH
    on Linux — "so that test runner executables are able to find the
    corresponding test libraries, even if local rpaths were disabled in the
    build" (TestingSupport.swift:279-284 at swift-6.4.0-RELEASE and on main;
    absent from release/6.3). That is the swift-build `<name>-test-runner`
    finding the `<name>.so` beside it. Every product here is in `bin_dir`, so
    it is `[bin_dir]` — once: SwiftPM appends it per product, six copies of
    one directory, which search no differently from one. 6.2 and 6.3 add
    nothing. An unreadable version is taken to be a new one.
    """
    return [bin_dir] if version is None or version >= (6, 4) else []


def sdk_platform_path(environ, run=subprocess.run):
    """`SwiftSDK.sdkPlatformPaths(for: .macOS)`'s platform directory, or None.

    SwiftPM asks `/usr/bin/xcrun --sdk macosx --show-sdk-platform-path` unless
    `SWIFTPM_PLATFORM_PATH_macosx` names it, and carries on without it when
    xcrun fails — which it does under the Command Line Tools, which have no
    platform directory (the local swiftly setup here)."""
    given = environ.get("SWIFTPM_PLATFORM_PATH_macosx")
    if given:
        return given
    try:
        out = run(["/usr/bin/xcrun", "--sdk", "macosx", "--show-sdk-platform-path"],
                  capture_output=True, text=True, env=dict(environ))
    except OSError:
        return None
    path = out.stdout.strip()
    return path if out.returncode == 0 and path else None


def darwin_test_env(resource_dir, environ, platform_path, exists=os.path.exists,
                    product_dirs=()):
    """The DYLD_* variables `swift test` gives swift-testing on macOS.

    First `product_dirs` (`product_library_dirs`: the build directory from
    6.4, nothing before) on DYLD_LIBRARY_PATH, as `constructTestEnvironment`
    appends them before any toolchain path. Then the testing library. Three
    layouts put the testing library in three places, and SwiftPM finds
    each in turn:

    * Command Line Tools: `Testing.framework` in `<toolchain>/Library/
      Developer/Frameworks` (the toolchain root being `usr/..`). That path goes
      on DYLD_FRAMEWORK_PATH, and — 6.4 onward — `<toolchain>/Library/
      Developer/usr/lib` (lib_TestingInterop) on DYLD_LIBRARY_PATH. 6.2 omits
      the second; it is followed here because a missing directory on a search
      path is inert.
    * swift.org toolchains: `usr/lib/swift/macosx/testing` on DYLD_LIBRARY_PATH.
    * Xcode: neither. Its Testing.framework lives in the PLATFORM, which the
      next step adds for every toolchain alike.

    Then the macOS platform, when there is one: `<platform>/Developer/Library/
    {Frameworks,PrivateFrameworks}` on DYLD_FRAMEWORK_PATH and `<platform>/
    Developer/usr/lib` on DYLD_LIBRARY_PATH — appended AFTER the toolchain's
    own, so a swift.org toolchain run with Xcode selected (CI's swift.org
    lanes) still loads its own swift-testing.

    Not mirrored: `NO_COLOR` (see `toolchain`), `SWIFT_TESTING_XCTEST_INTEROP_MODE`,
    which 6.4 sets only for packages whose tools version is 6.4 or later (this
    one's is 6.2), and the sanitizer / code-coverage variables, which `swift
    test` sets only when asked.

    -> (env dict, [where the testing library was found]).
    """
    env, found = {}, []
    for d in product_dirs:
        append_path(env, environ, "DYLD_LIBRARY_PATH", d)
    usr = posixpath.dirname(posixpath.dirname(resource_dir))
    root = posixpath.dirname(usr)
    frameworks = posixpath.join(root, "Library", "Developer", "Frameworks")
    testing_lib = posixpath.join(resource_dir, "macosx", "testing")
    if exists(posixpath.join(frameworks, "Testing.framework")):
        append_path(env, environ, "DYLD_FRAMEWORK_PATH", frameworks)
        append_path(env, environ, "DYLD_LIBRARY_PATH",
                    posixpath.join(root, "Library", "Developer", "usr", "lib"))
        found.append(frameworks)
    elif exists(testing_lib):
        append_path(env, environ, "DYLD_LIBRARY_PATH", testing_lib)
        found.append(testing_lib)
    if platform_path:
        dev = posixpath.join(platform_path, "Developer")
        platform_frameworks = posixpath.join(dev, "Library", "Frameworks")
        append_path(env, environ, "DYLD_FRAMEWORK_PATH", platform_frameworks)
        append_path(env, environ, "DYLD_FRAMEWORK_PATH",
                    posixpath.join(dev, "Library", "PrivateFrameworks"))
        append_path(env, environ, "DYLD_LIBRARY_PATH", posixpath.join(dev, "usr", "lib"))
        if exists(posixpath.join(platform_frameworks, "Testing.framework")):
            found.append(platform_frameworks)
    return env, found


def linux_test_env(environ, product_dirs):
    """The variables `swift test` gives a Linux test executable: only
    `product_dirs` on LD_LIBRARY_PATH (6.4 on; none before), after the
    user's own."""
    env = {}
    for d in product_dirs:
        append_path(env, environ, "LD_LIBRARY_PATH", d)
    return env


# The directory under a Windows platform library's `usr` that holds the DLLs
# for an architecture, as SwiftPM's `UserToolchain` names it.
WINDOWS_BIN_DIRS = {"x86_64": "bin64", "aarch64": "bin64a", "i686": "bin32", "armv7": "bin32a"}


def read_plist(path):
    """The property list at `path`, or None when there is none to read."""
    try:
        with open(path, "rb") as fh:
            return plistlib.load(fh)
    except (OSError, plistlib.InvalidFileException):
        return None


def windows_test_env(environ, triple, product_dirs, exists=os.path.exists, plist=read_plist):
    """The PATH `swift test` gives a Windows test executable.

    A Windows toolchain installs swift-testing and XCTest as DLLs in the
    platform, `<platform>\\Developer\\Library\\Testing-<version>\\usr\\<bin>`
    and `XCTest-<version>`, where `<bin>` is the architecture's
    (`WINDOWS_BIN_DIRS`) and the versions are the platform's `Info.plist`
    `SWIFT_TESTING_VERSION` and `XCTEST_VERSION` ("development" without
    one). Neither is on PATH after an install, so `constructTestEnvironment`
    puts both before it, and from 6.4 `product_dirs` after it (Windows's
    library path is PATH). The platform is the one SDKROOT names,
    `<platform>\\Developer\\SDKs\\Windows.sdk`, as for the build, so the
    tests load the swift-testing of the SDK they were built against.

    -> (env dict, [where the testing library was found]).
    """
    env, found = {}, []
    sdk = (environ.get("SDKROOT") or "").rstrip("\\/")
    arch = WINDOWS_BIN_DIRS.get(triple.split("-")[0])
    if not sdk or not arch:
        return env, found
    platform = ntpath.dirname(ntpath.dirname(ntpath.dirname(sdk)))
    defaults = (plist(ntpath.join(platform, "Info.plist")) or {}).get("DefaultProperties", {})
    library = ntpath.join(platform, "Developer", "Library")
    testing = ntpath.join(library, "Testing-%s" % defaults.get("SWIFT_TESTING_VERSION", "development"),
                           "usr", arch)
    xctest = ntpath.join(library, "XCTest-%s" % defaults.get("XCTEST_VERSION", "development"),
                          "usr", arch)
    if exists(xctest):
        prepend_path(env, environ, "PATH", xctest, sep=";")
    if exists(testing):
        prepend_path(env, environ, "PATH", testing, sep=";")
        found.append(testing)
    for d in product_dirs:
        append_path(env, environ, "PATH", d, sep=";")
    return env, found


def toolchain(swift, bin_dir):
    """Locate the helper (macOS) and the environment the tests need.

    Derived from the toolchain `swift` names rather than assumed, so swiftly's
    default, an Xcode toolchain and a CI one each resolve to their own helper
    and their own swift-testing. `bin_dir` is where the test products are
    (`swift build --show-bin-path`), for `product_library_dirs`.

    Not mirrored anywhere: `NO_COLOR=1`, which every `swift test` here (6.2
    to 6.4, macOS and Linux) sets when its own stdout or stderr is not a
    terminal — so always on CI. Nothing in this suite reads it, the children
    write to log files, which carry no colour escapes without it, and the
    issue lines `failure_excerpt` picks out of those logs keep the spelling
    they were checked in.
    """
    info = json.loads(subprocess.run(
        swift + ["-print-target-info"], capture_output=True, text=True,
        check=True).stdout)
    triple = info.get("target", {}).get("triple", "")
    res = os.path.realpath(info.get("paths", info)["runtimeResourcePath"])  # <usr>/lib/swift
    darwin = "-apple-" in triple if triple else sys.platform == "darwin"
    product_dirs = product_library_dirs(compiler_version(info), bin_dir)
    if "-windows" in triple or (not triple and WINDOWS):
        # No helper, as on Linux, but the testing library is not on PATH.
        env, found = windows_test_env(os.environ, triple, product_dirs)
        if not found:
            sys.exit("parallel-test: no swift-testing library for %s (looked under the "
                     "platform SDKROOT names, %r, for Developer\\Library\\Testing-<version>)"
                     % (triple, os.environ.get("SDKROOT")))
        return Toolchain(None, env, False, found[0])
    if not darwin:
        # Linux: no helper. The test product is an executable, and `swift
        # test` runs it directly. `constructTestEnvironment` adds NO_COLOR
        # (not mirrored, above) and, from 6.4, the products' directory on
        # LD_LIBRARY_PATH, then returns before the macOS-only testing-library
        # paths.
        return Toolchain(None, linux_test_env(os.environ, product_dirs), False,
                         "the test binaries (%s)" % (triple or sys.platform))
    usr = os.path.dirname(os.path.dirname(res))               # <usr>
    helper = os.path.join(usr, "libexec", "swift", "pm", "swiftpm-testing-helper")
    if not os.path.exists(helper):
        sys.exit("parallel-test: no swiftpm-testing-helper at %s" % helper)
    env, found = darwin_test_env(res, os.environ, sdk_platform_path(os.environ),
                                 product_dirs=product_dirs)
    if not found:
        sys.exit("parallel-test: no swift-testing library for the toolchain at %s "
                 "(looked for Library/Developer/Frameworks/Testing.framework, "
                 "usr/lib/swift/macosx/testing, and the macOS platform's "
                 "Testing.framework)" % os.path.dirname(usr))
    return Toolchain(helper, env, True, ", ".join(found))


def test_binaries(bin_dir, darwin, isfile=os.path.isfile, isdir=os.path.isdir,
                  listdir=os.listdir):
    """Every test binary the build produced, as {name: path}.

    ONE with SwiftPM's native build system — `<Package>PackageTests.xctest` —
    and ONE PER TEST TARGET with swift-build, which is the default from 6.4
    (`swift build --help`: "default: swiftbuild"), so CI's 6.4 lanes and
    trunk get six. Per platform (`BuildParameters.binaryRelativePath` /
    `testBinaryRelativePath`):

    * macOS, either system: `<name>.xctest/Contents/MacOS/<name>` — the Mach-O
      INSIDE the bundle, not the bundle, which the helper accepts and then
      fails to dlopen.
    * Linux, native: `<name>.xctest`, an executable FILE.
    * Linux, swift-build: `<name>-test-runner`, a launcher that loads the
      `<name>.so` beside it. If any exist they are the test binaries; an
      `.xctest` beside them would be a stale native build.
    * Windows: as Linux, the launcher spelt `<name>-test-runner.exe`. The
      native build's `<name>.xctest` is an executable without `.exe`, which
      CreateProcess runs as it is.
    """
    names = sorted(listdir(bin_dir)) if isdir(bin_dir) else []
    found = {}
    if darwin:
        for n in names:
            if n.endswith(".xctest") and isdir(os.path.join(bin_dir, n)):
                name = n[: -len(".xctest")]
                inner = os.path.join(bin_dir, n, "Contents", "MacOS", name)
                found[name] = inner if isfile(inner) else os.path.join(bin_dir, n, name)
    else:
        for n in names:
            stem = n[: -len(".exe")] if n.lower().endswith(".exe") else n
            if stem.endswith("-test-runner") and isfile(os.path.join(bin_dir, n)):
                found[stem[: -len("-test-runner")]] = os.path.join(bin_dir, n)
        if not found:
            for n in names:
                if n.endswith(".xctest") and isfile(os.path.join(bin_dir, n)):
                    found[n[: -len(".xctest")]] = os.path.join(bin_dir, n)
    if not found:
        sys.exit("parallel-test: no test binary in %s (built with --build-tests?)"
                 % bin_dir)
    return found


def child_env(tc, slot):
    """Per-process isolation.

    Each process gets its own config directory and TMPDIR: the persistence
    tests write real files under TUI_CONFIG_DIR, and N processes sharing one
    would race. Everything else the suite touches that is process-global
    (signal handlers, TERM, fd 2, the colour report) is per-process already,
    which is the whole point of using processes.

    The DYLD_* variables must be set HERE, by this unprotected Python parent:
    SIP strips DYLD_* across a protected binary, so wrapping the helper in
    /usr/bin/time or /usr/bin/env silently breaks the dlopen.
    """
    env = dict(os.environ)
    env.update(tc.env)
    if env.get("TERM") == "dumb":
        # A parent environment with TERM=dumb (e.g. IDE or subshell runner)
        # would latch ColorDepth to .noColor, disabling ANSI escapes in tests
        # that assert on rendered colours.
        del env["TERM"]
    # Windows's temporary directory is TMP's, then TEMP's (GetTempPath2W), not TMPDIR's.
    keys = [("TUI_CONFIG_DIR", "config"), ("TMPDIR", "tmp")]
    if WINDOWS:
        keys += [("TMP", "tmp"), ("TEMP", "tmp")]
    for key, sub in keys:
        d = os.path.join(WORK, "slot%d" % slot, sub)
        os.makedirs(d, exist_ok=True)
        env[key] = d
    return env


def test_cmd(tc, binary, filt, xunit=None, events=None, serial=False, extra=()):
    """One swift-testing invocation, spelt as `swift test` spells it.

    macOS: `swiftpm-testing-helper --test-bundle-path <bin> <bin> …`. Linux:
    `<bin> … --testing-library swift-testing` — the flag is what tells the
    product's entry point to run swift-testing rather than XCTest, and SwiftPM
    puts it last there. The macOS order predates this and is kept as it was.
    """
    args = list(extra)
    if filt:
        args += ["--filter", filt]
    if xunit:
        args += ["--xunit-output", xunit]
    if events:
        args += ["--event-stream-output-path", events, "--event-stream-version", "0"]
    if serial:
        args += ["--no-parallel"]
    if tc.helper:
        return [tc.helper, "--test-bundle-path", binary, binary,
                "--testing-library", "swift-testing"] + args
    return [binary] + args + ["--testing-library", "swift-testing"]


def select_ids(ids, pattern):
    """Apply a user `--filter` here rather than at the helper.

    `--list-tests` IGNORES `--filter`: asking it to list `^TUIViewTests\\.`
    returns all 7,573 tests, so a filtered run built from its output would
    quietly run the whole suite. Selecting in Python also keeps the partition
    proof authoritative — the groups are derived from exactly the set of IDs
    the reconciliation gate will demand back.
    """
    if not pattern:
        return list(ids)
    rx = re.compile(pattern)
    return [i for i in ids if rx.search(i)]


def select_filtered(ids, filters):
    """-> (the ids any of `filters` selects, in `ids`' order; the filters that
    select none of them).

    `--filter` may be given more than once, and then EACH must select a test.
    One regex of alternatives (`SuiteA|SuiteB`) selects a test as long as one
    alternative does, so a suite mistyped, or since renamed, ran nothing and
    the run passed on the others: `quick.py test A B` and preflight's
    kept-body gate were both that regex. A caller that names several things
    now gives each as a filter of its own, and one that matches nothing is
    refused by name. A single regex means what it always did, alternatives
    and all: only the whole of it must select something.
    """
    filters = [f for f in filters or [] if f]
    if not filters:
        return list(ids), []
    chosen, missed = set(), []
    for pattern in filters:
        selected = select_ids(ids, pattern)
        if not selected:
            missed.append(pattern)
        chosen.update(selected)
    return [i for i in ids if i in chosen], missed


def list_tests(tc, binaries):
    """-> {test id: name of the binary that holds it}, over every binary.

    Each test target is its own module and a test ID starts with its module,
    so no ID can be in two binaries; if one ever is, the partition could not
    say which process runs it, so that is refused rather than guessed."""
    owner = {}
    for name, binary in sorted(binaries.items()):
        cmd = test_cmd(tc, binary, None, extra=["--list-tests"])
        out = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8",
                             errors="replace", cwd=REPO, env=child_env(tc, 0))
        ids = listed_ids(out.stdout)
        # EX_UNAVAILABLE is swift-testing's "no tests": a target whose tests all
        # compile out here, as TUIFilePanelsAppKitTests' do on Linux, where
        # swift-build makes it a binary of its own. Nothing to run, not a failure.
        if not ids and out.returncode == SWIFT_TESTING_NO_TESTS:
            continue
        if not ids:
            sys.exit("parallel-test: --list-tests returned nothing from %s (exit %d)\n%s"
                     % (binary, out.returncode, (out.stderr or out.stdout)[:2000]))
        for i in ids:
            if i in owner:
                sys.exit("parallel-test: %s is listed by both %s and %s"
                         % (i, owner[i], name))
            owner[i] = name
    return owner


def plan_invocations(patterns, owner, binaries):
    """Each group's work, per binary: [{group, binary, pattern, selected}].

    With one binary this is one invocation per group, exactly as before. With
    several (swift-build), a group whose tests span K binaries becomes K
    invocations that its slot runs ONE AFTER ANOTHER, so there are still never
    more than `-j` processes at once. An invocation that would select nothing
    is not made: swift-testing treats a filter matching nothing as its own
    outcome, and there is nothing to run.
    """
    by_binary = defaultdict(list)
    for tid, name in owner.items():
        by_binary[name].append(tid)
    plan = []
    for gi, pat in enumerate(patterns):
        rx = re.compile(pat)
        for name in sorted(binaries):
            n = sum(1 for t in by_binary.get(name, ()) if rx.search(t))
            if n:
                tag = "g%d" % gi if len(binaries) == 1 else "g%d-%s" % (gi, name)
                plan.append({"group": gi, "binary": name, "path": binaries[name],
                             "pattern": pat, "selected": n, "tag": tag})
    return plan


def reap(running):
    """One child of `running` ({pid: (slot, invocation)}) that has exited, as
    (pid, exit code, cpu seconds, peak memory in bytes), or None while none has.

    POSIX: `wait4`, which reaps in exit order and says what the child cost.
    Windows has no `wait4`, so each child is polled, and its cost read from its
    process handle (`windows_usage`).

    This is the ONE place a child is reaped. On POSIX nothing else may call
    `Popen.poll`, `wait` or `kill` (which polls first, since Python 3.9) on a
    running child: any of them can reap it, and then `wait4` never returns its
    pid, the run never empties `running`, and with no children left `wait4`
    raises `ChildProcessError` (H-56, TOOLS-18). Should that happen anyway, the
    lost child is reported with the exit code its `Popen` recorded rather than
    as a traceback.
    """
    if not hasattr(os, "wait4"):
        for pid, (_, r) in running.items():
            rc = r["p"].poll()
            if rc is not None:
                return (pid, rc) + windows_usage(r["p"])
        return None
    while True:
        try:
            pid, status, ru = os.wait4(-1, os.WNOHANG)
        except ChildProcessError:
            pid, (_, r) = next(iter(running.items()))
            rc = r["p"].returncode
            print("parallel-test: %s was reaped outside `reap`" % r["tag"], flush=True)
            return (pid, 1 if rc is None else rc, 0.0, 0)
        if pid == 0:
            return None
        if pid in running:
            # ru_maxrss is bytes on macOS and KiB on Linux; report bytes.
            return (pid, os.waitstatus_to_exitcode(status), ru.ru_utime + ru.ru_stime,
                    ru.ru_maxrss * (1 if sys.platform == "darwin" else 1024))


def windows_usage(process):
    """(cpu seconds, peak working set in bytes) of an exited Windows child,
    from `GetProcessTimes` and `K32GetProcessMemoryInfo` on the handle its
    `Popen` holds until it is collected; (0.0, 0) where either is refused."""
    import ctypes
    from ctypes import wintypes

    class Counters(ctypes.Structure):  # PROCESS_MEMORY_COUNTERS
        _fields_ = [("cb", wintypes.DWORD), ("PageFaultCount", wintypes.DWORD)] + [
            (n, ctypes.c_size_t) for n in (
                "PeakWorkingSetSize", "WorkingSetSize", "QuotaPeakPagedPoolUsage",
                "QuotaPagedPoolUsage", "QuotaPeakNonPagedPoolUsage", "QuotaNonPagedPoolUsage",
                "PagefileUsage", "PeakPagefileUsage")]

    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.GetProcessTimes.argtypes = [wintypes.HANDLE] + [ctypes.POINTER(wintypes.FILETIME)] * 4
    kernel.K32GetProcessMemoryInfo.argtypes = [
        wintypes.HANDLE, ctypes.POINTER(Counters), wintypes.DWORD]
    handle = wintypes.HANDLE(int(process._handle))
    times = [wintypes.FILETIME() for _ in range(4)]  # creation, exit, kernel, user
    cpu = 0.0
    if kernel.GetProcessTimes(handle, *[ctypes.byref(t) for t in times]):
        cpu = sum(((t.dwHighDateTime << 32) | t.dwLowDateTime) / 1e7 for t in times[2:])
    counters = Counters(cb=ctypes.sizeof(Counters))
    peak = 0
    if kernel.K32GetProcessMemoryInfo(handle, ctypes.byref(counters), counters.cb):
        peak = counters.PeakWorkingSetSize
    return cpu, peak


def run_processes(invocations, tc, slot_of):
    """Run every slot at once, each slot's invocations in turn; reap in EXIT order.

    `invocations` carry "cmd" and "tag"; `slot_of(inv)` names the slot. Each
    child writes to its own FILE. Never a pipe the parent drains in order:
    with N children and a 64 KiB pipe buffer, the parent blocks on the first
    child while the others block writing, and the run fabricates a perfect
    serialisation staircase that looks like a real finding.
    """
    queues = defaultdict(list)
    for inv in invocations:
        queues[slot_of(inv)].append(inv)
    running = {}
    t0 = time.time()

    def start(slot):
        r = queues[slot].pop(0)
        r["log"] = os.path.join(WORK, "out", r["tag"] + ".log")
        os.makedirs(os.path.dirname(r["log"]), exist_ok=True)
        r["fh"] = open(r["log"], "wb")
        r["t0"] = time.time()
        # cwd MUST be the repo root: the localization-parity tests resolve
        # Sources/Example/Localization/Generated/ relative to it.
        r["p"] = subprocess.Popen(r["cmd"], stdout=r["fh"], stderr=subprocess.STDOUT,
                                  cwd=REPO, env=child_env(tc, slot))
        running[r["p"].pid] = (slot, r)

    for slot in sorted(queues):
        start(slot)
    done = []
    while running:
        exited = reap(running)
        if exited is None:
            kill_stalled(running)
            time.sleep(0.05)
            continue
        slot, r = running.pop(exited[0])
        r["wall"] = time.time() - r["t0"]
        r["rc"], r["cpu"], r["maxrss"] = exited[1:]
        r["fh"].close()
        r["p"].returncode = r["rc"]
        done.append(r)
        if queues[slot]:
            start(slot)
    return done, time.time() - t0


def last_log_line(path, tail_bytes=4096):
    """Best-effort last non-empty line of a child's log, or "" if none."""
    try:
        with open(path, "rb") as fh:
            fh.seek(0, os.SEEK_END)
            size = fh.tell()
            fh.seek(max(0, size - tail_bytes))
            chunk = fh.read().decode("utf-8", errors="replace")
    except OSError:
        return ""
    for line in reversed(chunk.splitlines()):
        stripped = line.strip()
        if stripped:
            return stripped
    return ""


def cpu_seconds(process):
    """The processor time a running child has used, or None where it can't be read."""
    if WINDOWS:
        import ctypes
        from ctypes import wintypes
        times = [wintypes.FILETIME() for _ in range(4)]  # created, exited, kernel, user
        if not ctypes.windll.kernel32.GetProcessTimes(
                wintypes.HANDLE(int(process._handle)), *(ctypes.byref(each) for each in times)):
            return None
        return sum((each.dwHighDateTime << 32) + each.dwLowDateTime for each in times[2:]) / 1e7
    try:
        with open("/proc/%d/stat" % process.pid) as fh:  # Linux; a Swift container has no `ps`
            # The fields after the command's name, which is in parentheses and can hold spaces: utime and stime are
            # the 14th and 15th of them all.
            fields = fh.read().rpartition(")")[2].split()
        return (int(fields[11]) + int(fields[12])) / os.sysconf("SC_CLK_TCK")
    except (OSError, ValueError, IndexError):
        pass
    try:
        text = subprocess.run(["ps", "-o", "time=", "-p", str(process.pid)], capture_output=True, text=True).stdout
        return parse_cpu_time(text)
    except (OSError, ValueError):
        return None


def parse_cpu_time(text):
    """`ps`'s TIME in seconds: `12:34.56`, `1:02:03` or `4-01:02:03`."""
    days, _, clock = text.strip().rpartition("-")
    seconds = 0.0
    for part in clock.split(":"):
        seconds = seconds * 60 + float(part)
    return seconds + 86400 * int(days or 0)


# Where `sample` is, on a Mac.
SAMPLE = "/usr/bin/sample"


def thread_stacks(report, depth=14):
    """What `sample`'s report says each thread was at: the innermost `depth` calls, outermost first, one list a kind of
    stack, with how many threads were there. Threads with the same stack are one entry, so that a server's ten waiting
    threads don't hide the one that matters."""
    start, end = report.find("Call graph:"), report.find("Total number in stack")
    if start < 0:
        return []
    counts = {}
    for thread in re.split(r"\n {4}(?=\d+ Thread_)", report[start:end if end > 0 else None])[1:]:
        calls = []
        for line in thread.splitlines()[1:]:
            call = re.match(r"[ +!:|]*\d+ (.*?)  \(in ([^)]*)\)", line)
            if call:
                calls.append("%s [%s]" % call.groups())
        if calls:
            counts[tuple(calls[-depth:])] = counts.get(tuple(calls[-depth:]), 0) + 1
    return [(count, list(calls)) for calls, count in counts.items()]


def say_where_it_stands(pid, tag, tool=SAMPLE):
    """Prints what each thread of a stuck child is waiting in, before it is killed and nobody can say.

    A deadlock's log ends at some test that has nothing to do with it: one of 2026-12-28, tests that held every thread
    of the pool in `accept`, took two runs of CI to place, and one look at the threads named it. A Mac only.
    """
    if not os.path.exists(tool):
        return
    try:
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "sample.txt")
            subprocess.run([tool, str(pid), "1", "-file", path], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                           timeout=30, check=False)
            with open(path, encoding="utf-8", errors="replace") as handle:
                stacks = thread_stacks(handle.read())
    except (OSError, subprocess.SubprocessError) as error:
        print("parallel-test: %s could not be sampled: %s" % (tag, error), flush=True)
        return
    for count, calls in stacks:
        print("parallel-test: %s, %d thread%s in:" % (tag, count, "" if count == 1 else "s"))
        for call in calls:
            print("    " + call)
    sys.stdout.flush()


def kill_stalled(running, now=time.time, limit=None, busy_limit=None, cpu=cpu_seconds):
    """Kills any child whose log has not grown for the stall limit, or for the longer one if it is working.

    A test that spins for ever holds this run's machine-wide lock and its caller's
    build slot, so every other run on the machine waits behind it: one did for over
    three hours on 2026-11-01. A killed group's tests never finish, so the run fails
    and says which ones. Long enough for any real test, as the log grows with every
    test that starts or ends in the group.

    Whether it is working is asked of the second half of its silence, so that what it did before it fell silent says
    nothing for it. One whose processor time can't be read gets the longer limit.
    """
    limit = STALL_SECONDS if limit is None else limit
    busy_limit = max(limit, BUSY_STALL_SECONDS if busy_limit is None else busy_limit)

    def is_working(r):
        asked = r.pop("probe", None)
        if asked is None:
            return False
        at, before = asked
        used = cpu(r["p"])
        r["probe"] = (now(), used)
        return used is None or before is None or used - before >= BUSY_CORE_SHARE * (now() - at)

    for slot, r in running.values():
        size = os.path.getsize(r["log"])
        events_path = r.get("events")
        if events_path and os.path.exists(events_path):
            size += os.path.getsize(events_path)
        if size != r.get("logged"):
            r["logged"] = size
            r["grew"] = now()
            r["allowed"] = limit
            r.pop("probe", None)
        elif r.get("killed"):
            continue
        elif "probe" not in r and limit / 2 < now() - r["grew"] <= limit:
            r["probe"] = (now(), cpu(r["p"]))
        elif now() - r["grew"] > r["allowed"]:
            # Asked again after another half of the limit, so a group that stops working later is still found.
            if now() - r["grew"] < busy_limit and is_working(r):
                r["allowed"] = min(busy_limit, now() - r["grew"] + limit / 2)
                continue
            # Killed once, and announced once. And never through `Popen.poll`
            # or `Popen.kill`, which can reap the child out from under `reap`
            # (see there): its pid is still in `running`, so nothing has reaped
            # it and it cannot have been reused, and a signal to a child that
            # has already exited is harmless.
            r["killed"] = True
            last = last_log_line(r["log"])
            silent = r["allowed"]
            if last:
                print("parallel-test: %s wrote nothing for %d s (last: %s): killing it"
                      % (r["tag"], silent, last), flush=True)
            else:
                print("parallel-test: %s wrote nothing for %d s: killing it"
                      % (r["tag"], silent), flush=True)
            say_where_it_stands(r["p"].pid, r["tag"])
            if WINDOWS:
                r["p"].kill()  # TerminateProcess; Windows' `reap` is `poll` itself
            else:
                os.kill(r["p"].pid, signal.SIGKILL)


# The lines of a group's log that explain a failure, for the job log. An issue
# line is followed by its details — `↳ …` or indented on Linux, `<symbol>  …`
# and indented on macOS — until the next event line, which is a symbol and then
# `Test`/`Suite`/`Test run`. Known issues are expected and are left out.
# What a swift-testing binary exits with when it has no tests to run: EX_UNAVAILABLE,
# and on Windows ERROR_NOT_FOUND (0x490, as TUIFilePanelsAppKitTests' empty run exits there).
SWIFT_TESTING_NO_TESTS = 1168 if WINDOWS else 69

ISSUE_RE = re.compile(r" recorded an issue\b")
EVENT_LINE_RE = re.compile("^(?![↳\U00100135])\\S+\\s+(Test|Suite)\\b")


def failure_excerpt(text, max_lines_per_issue=40, max_issues=20):
    """-> the issue blocks in a swift-testing console log, or [] if none."""
    lines = text.splitlines()
    out, issues, i = [], 0, 0
    while i < len(lines) and issues < max_issues:
        if ISSUE_RE.search(lines[i]):
            issues += 1
            block = [lines[i]]
            i += 1
            while i < len(lines) and not EVENT_LINE_RE.match(lines[i]) \
                    and len(block) < max_lines_per_issue:
                block.append(lines[i])
                i += 1
            out += block
        else:
            i += 1
    return out


# ------------------------------------------------------------------- weights

def load_weights():
    if not os.path.exists(WEIGHTS):
        return {}, None
    try:
        with open(WEIGHTS, encoding="utf-8") as fh:
            doc = json.load(fh)
        return doc.get("weights", {}), doc.get("generated")
    except (ValueError, OSError):
        return {}, None


def save_weights(weights, source):
    os.makedirs(WORK, exist_ok=True)
    with open(WEIGHTS, "w", encoding="utf-8") as fh:
        json.dump({"version": 1, "source": source,
                   "generated": time.strftime("%Y-%m-%dT%H:%M:%S"),
                   "weights": weights}, fh)


def fill_weights(ids, weights):
    """Unknown tests get the work their suite has lost, or the median.

    A test the cache has never measured is usually one of two things: a test
    added to a new suite, which is as likely as any to be quick, so the median
    serves; or one of several tests a slow test was SPLIT into, which is the
    fix "Where the limit is" recommends. The median treated those pieces as
    near-free, so the partition dealt all of them to one process — ten pieces
    of a 48 s test made one group 67 s long, the very tail the split was meant
    to remove. So where a suite's recorded weights include tests that no
    longer exist, the work they recorded is shared among the suite's unknown
    tests, never below the median; the next --calibrate replaces the guess."""
    known = [weights[t] for t in ids if t in weights]
    median = sorted(known)[len(known) // 2] if known else 1.0
    current = set(ids)
    lost = defaultdict(float)
    for t, w in weights.items():
        if t not in current:
            lost[suite_of(t)] += w
    unknown_in = defaultdict(int)
    for t in ids:
        if t not in weights:
            unknown_in[suite_of(t)] += 1
    filled = {}
    for t in ids:
        if t in weights:
            filled[t] = weights[t]
        else:
            s = suite_of(t)
            filled[t] = max(median, lost[s] / unknown_in[s])
    return filled, len(ids) - len(known)


# --------------------------------------------------------------------- report

# Where the Windows lock's byte is: far past the holder's text, which a waiting
# run reads, as a Windows lock also keeps out reads of what it covers.
WINDOWS_LOCK_OFFSET = 1 << 20


def try_lock(fh, wait=False):
    """Takes the exclusive lock on `fh`'s file: True once held, False if
    another open file holds it (with `wait`, after waiting a while for it).

    POSIX: `flock`, which belongs to the open file and so contends between two
    opens in one process as between two runs. Windows: `msvcrt.locking` on one
    byte (`LockFile`), which belongs to the handle in the same way, and which
    Windows also drops when its holder exits; its blocking form gives up after
    ten one-second tries, so a caller that waits loops."""
    if WINDOWS:
        import msvcrt
        os.lseek(fh.fileno(), WINDOWS_LOCK_OFFSET, os.SEEK_SET)
        try:
            msvcrt.locking(fh.fileno(), msvcrt.LK_LOCK if wait else msvcrt.LK_NBLCK, 1)
            return True
        except OSError:
            return False
    import fcntl
    try:
        fcntl.flock(fh, fcntl.LOCK_EX | (0 if wait else fcntl.LOCK_NB))
        return True
    except BlockingIOError:
        return False


def machine_lock(path=LOCK_PATH, out=sys.stdout):
    """Takes the machine-wide run lock (`LOCK_PATH`), waiting for it if another
    run holds it, and returns the open file that holds it — keep it alive
    until the run ends."""
    fh = open(path, "a+", encoding="utf-8")
    if not try_lock(fh):
        fh.seek(0)
        holder = fh.read().strip() or "another run"
        print("parallel-test: waiting for %s (one run at a time on this machine)"
              % holder, file=out, flush=True)
        waited = time.time()
        while not try_lock(fh, wait=True):
            pass
        print("parallel-test: waited %.0fs" % (time.time() - waited), file=out, flush=True)
    fh.seek(0)
    fh.truncate()
    fh.write("pid %d in %s" % (os.getpid(), REPO))
    fh.flush()
    return fh


def checkout_of(path):
    """The top of the git checkout `path` is in, spelt for comparison, or None outside one (or with no git)."""
    try:
        out = subprocess.run(["git", "rev-parse", "--show-toplevel"], cwd=path, capture_output=True, text=True)
    except OSError:
        return None
    top = out.stdout.strip()
    return os.path.normcase(os.path.realpath(top)) if out.returncode == 0 and top else None


def wrong_checkout(cwd, repo):
    """None when `cwd` is in the checkout `repo` (this script's); otherwise why not, naming both.

    The script builds and tests the checkout it lives in, whatever the current directory, so main's copy run by
    absolute path from a worktree tested main and passed while the worktree's change sat untested (H-56). Outside
    any checkout (an export with no git) the current directory must be inside `repo`.
    """
    here, mine = checkout_of(cwd), checkout_of(repo) or os.path.normcase(os.path.realpath(repo))
    if here is None:
        inside = os.path.normcase(os.path.realpath(cwd))
        if inside == mine or inside.startswith(mine.rstrip(os.sep) + os.sep):
            return None
        here = inside
    if here == mine:
        return None
    return ("this script is in %s, but the current directory is in %s, and it tests the checkout it is in. "
            "Run %s's copy, or run this one from %s." % (repo, here, here, repo))


def describe_tree(repo):
    """'<repo> @ <short HEAD>', for a verdict line; just the path when git cannot say."""
    try:
        out = subprocess.run(["git", "rev-parse", "--short", "HEAD"], cwd=repo, capture_output=True, text=True)
    except OSError:
        return repo
    head = out.stdout.strip()
    return "%s @ %s" % (repo, head) if out.returncode == 0 and head else repo


def plural(n, word):
    return "%d %s%s" % (n, word, "" if n == 1 else "s")




def on_github_actions(environ=None):
    environ = os.environ if environ is None else environ
    return environ.get("GITHUB_ACTIONS") == "true"


def gh_annotation_message(text):
    """`text` as a workflow command's message: GitHub reads `%25`, `%0D` and
    `%0A` there as `%`, CR and LF (actions/toolkit `escapeData`), so a bare
    `%` in a test ID or a problem would be read as the start of an escape,
    and a newline would end the command early."""
    return text.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")


def describe_exit(rc):
    """How a child ended: a POSIX signal is a negative code; a Windows crash is
    an NTSTATUS, such as 0xC0000005, which reads in hexadecimal."""
    if rc < 0:
        return "killed by signal %d" % -rc
    return "exit 0x%08X" % rc if rc > 0xFFFF else "exit %d" % rc


def report_failing_logs(procs, failed_by_tag, full_logs, out=None):
    """Put what failed INTO the output, not only a path under .build.

    On CI the path is useless: `.build` is gone with the runner. So each
    invocation that failed, crashed or could not be reconciled gets its issue
    blocks printed here; one with no issue lines to show (a crash, a process
    killed by a signal, one that ran nothing) gets its last lines instead.
    `full_logs` also prints the whole log, folded into a collapsible group on
    GitHub Actions."""
    out = sys.stdout if out is None else out
    gh = on_github_actions()
    for r in procs:
        s = r["summary"]
        bad = (r["rc"] != 0 or s is None or not s["passed"]
               or failed_by_tag.get(r["tag"]) or r.get("problem"))
        if not bad:
            continue
        with open(r["log"], encoding="utf-8", errors="replace") as fh:
            text = fh.read()
        how = describe_exit(r["rc"])
        print("", file=out)
        print("── %s (%s, %s) ──" % (r["tag"], r["binary"], how), file=out)
        excerpt = failure_excerpt(text)
        if excerpt:
            for line in excerpt:
                print("  " + line, file=out)
        else:
            tail = text.splitlines()[-40:]
            print("  no issue lines; the log's last %d lines:" % len(tail), file=out)
            for line in tail:
                print("  " + line, file=out)
        if full_logs:
            print(("::group::full log of %s" if gh else "── full log of %s ──")
                  % r["tag"], file=out)
            print(text, file=out)
            if gh:
                print("::endgroup::", file=out)
    out.flush()


def main():
    ap = argparse.ArgumentParser(
        description="Run the test suite across N processes, with reconciliation.")
    ap.add_argument("-j", "--jobs", type=int, default=0,
                    help="processes (default: 6, or half the cores if fewer)")
    ap.add_argument("--filter", action="append", default=None, metavar="REGEX",
                    help="regex; restrict the run to matching tests. Given more than "
                         "once, a test that any of them matches is run, and each must "
                         "match at least one")
    ap.add_argument("--calibrate", action="store_true",
                    help="one single-process run that re-measures the weights")
    ap.add_argument("--plan-only", action="store_true",
                    help="print the partition and its proof, run nothing")
    ap.add_argument("--no-build", action="store_true",
                    help="skip `swift build --build-tests`")
    ap.add_argument("--release", action="store_true",
                    help="build and run the tests in release, with the invariant checks "
                         "on (RELEASE_TEST_FLAGS); with --no-build, run a release build "
                         "made with those flags")
    ap.add_argument("--scratch-path", default=None,
                    help="the build directory, when it is not .build (as `swift build` takes it)")
    ap.add_argument("--build-system", default=None,
                    help="SwiftPM's build system (native, swiftbuild), when not its default")
    ap.add_argument("--build-jobs", type=int, default=None,
                    help="how many compiles the build runs at once (`swift build -j`), when not "
                         "one a core: a release build of the tests on Windows with 6.4 takes "
                         "up to 6 GB a compile")
    ap.add_argument("--expect-known-issues", type=int, default=None,
                    help="fail unless the known-issue total equals this")
    ap.add_argument("--full-failing-logs", action="store_true",
                    help="also print the whole log of every failing process "
                         "(CI: the logs under .build do not outlive the runner)")
    ap.add_argument("--json", default=None, help="write the full result as JSON")
    args = ap.parse_args()

    wrong = wrong_checkout(os.getcwd(), REPO)
    if wrong:
        print("parallel-test: " + wrong)
        return 2

    # A pipe (CI's log) would otherwise hold this output back in a block
    # buffer, behind the build's.
    # On Windows a pipe also gets the ANSI code page, which cannot spell the ✘
    # of a failing log's lines, so those are written as the logs are, UTF-8.
    try:
        if WINDOWS:
            sys.stdout.reconfigure(line_buffering=True, encoding="utf-8", errors="replace")
        else:
            sys.stdout.reconfigure(line_buffering=True)
    except AttributeError:
        pass

    # Before the build, which is half of what two runs at once would fight over.
    lock = None if args.plan_only else machine_lock()  # noqa: F841 — held until exit
    started = time.time()
    cores = os.cpu_count() or 4
    jobs = args.jobs or max(1, min(6, cores // 2))
    if args.calibrate:
        jobs = 1

    swift = swift_command()
    # Before the build (it only names the directory), because the test
    # environment needs it and the toolchain is checked before a long build.
    configuration = build_configuration_args(args.release, args.scratch_path, args.build_system)
    try:
        shown = subprocess.run(swift + ["build", "--show-bin-path"] + configuration, cwd=REPO,
                               capture_output=True, text=True)
    except FileNotFoundError:
        print("parallel-test: no `%s` to run; put a toolchain on PATH, or name one in $SWIFT"
              % swift[0])
        return 2
    if shown.returncode != 0:
        # What swift said is the whole diagnosis; a traceback would hide it.
        sys.stderr.write(shown.stderr)
        print("parallel-test: `%s` failed (%s)"
              % (" ".join(swift + ["build", "--show-bin-path"] + configuration),
                 describe_exit(shown.returncode)))
        return 2
    bin_dir = shown.stdout.strip()
    tc = toolchain(swift, bin_dir)

    if not args.no_build:
        # The ONLY place the SwiftPM build database is touched. Everything
        # after this is the helper, which never opens it. In a fixed
        # environment, so that an unchanged tree builds nothing
        # (`build_environment`).
        rc = subprocess.run(swift + build_command(configuration, args.build_jobs), cwd=REPO,
                            env=build_environment(swift)).returncode
        if rc != 0:
            return 2
    binaries = test_binaries(bin_dir, tc.darwin)
    if len(binaries) > 1 or os.environ.get("SWIFT") or not tc.darwin:
        print("parallel-test: `%s`, %d test binar%s, swift-testing from %s"
              % (" ".join(swift), len(binaries), "y" if len(binaries) == 1 else "ies",
                 tc.where))

    # Every test, filtered or not: a group's pattern is matched against all of
    # them by the binary, so the partition and its proof must see all of them.
    owner = list_tests(tc, binaries)
    ids, missed = select_filtered(sorted(owner), args.filter)
    if missed:
        sys.exit("parallel-test: --filter %s matched no tests"
                 % " and --filter ".join(repr(f) for f in missed))
    if not ids:
        sys.exit("parallel-test: the test binaries list no tests")
    # A process per test at most: more would only be empty groups.
    jobs = max(1, min(jobs, len(ids)))
    print("parallel-test: %s in %s, %d process%s"
          % (plural(len(ids), "test"),
             plural(len({suite_of(i) for i in ids}), "suite"),
             jobs, "" if jobs == 1 else "es"))

    raw_weights, generated = load_weights()
    weights, unweighted = fill_weights(ids, raw_weights)
    if raw_weights:
        print("parallel-test: weights from %s (%d test%s unweighted)"
              % (generated, unweighted, "" if unweighted == 1 else "s"))
    else:
        print("parallel-test: no weight cache — splitting by test count. "
              "Run --calibrate once to measure them.")

    bins, loads, patterns, proof, split, total = partition(ids, sorted(owner), weights, jobs)
    jobs = len(bins)  # fewer when there are fewer items (a suite kept whole) than processes

    if not proof["exact"]:
        print("parallel-test: PARTITION PROOF FAILED — refusing to run")
        print("  union %d of %d; %d missing, %d extra, %d duplicated"
              % (proof["union"], len(ids), len(proof["missing"]),
                 len(proof["extra"]), len(proof["dupes"])))
        for label in ("missing", "extra", "dupes"):
            for t in proof[label][:5]:
                print("    %s: %s" % (label, t))
        return 2

    print("parallel-test: partition proved — %d of %d selected exactly once%s"
          % (proof["union"], len(ids),
             (", %d heavy suite%s split by test"
              % (len(split), "" if len(split) == 1 else "s")) if split else ""))
    for i, (b, load) in enumerate(zip(bins, loads)):
        print("  group %d: %5d tests  %4d item%s  predicted %6.2fs"
              % (i, proof["counts"][i], len(b), " " if len(b) == 1 else "s", load))

    # Where more processes stop paying. A single test cannot be split, so the
    # critical path can never fall below the slowest one; past that point a
    # larger -j only adds processes that finish early and wait.
    if raw_weights and weights:
        slowest = max(weights, key=weights.get)
        heaviest = weights[slowest]
        useful = int(math.ceil(total / heaviest)) if heaviest > 0 else jobs
        print("  floor: %s alone takes %.2fs, so -j beyond %d cannot help"
              % (slowest, heaviest, max(1, useful)))

    if args.plan_only:
        return 0

    shutil.rmtree(os.path.join(WORK, "out"), ignore_errors=True)
    os.makedirs(os.path.join(WORK, "out"), exist_ok=True)
    plan = plan_invocations(patterns, owner, binaries)
    for inv in plan:
        inv["events"] = os.path.join(WORK, "out", "%s.jsonl" % inv["tag"])
        inv["cmd"] = test_cmd(tc, inv["path"], inv["pattern"],
                              xunit=os.path.join(WORK, "out", "%s.xml" % inv["tag"]),
                              events=inv["events"],
                              serial=args.calibrate)
    procs, wall = run_processes(plan, tc, lambda inv: inv["group"])
    procs.sort(key=lambda r: (r["group"], r["binary"]))

    # ------------------------------------------------------------ reconcile
    union, failed, counted, known = set(), set(), 0, 0
    failed_by_tag = {}
    problems = []
    for r in procs:
        xml = os.path.join(WORK, "out", "%s.xml" % r["tag"])
        try:
            gids, gfailed, n = parse_xunit(xml)
        except XunitError as exc:
            gids, gfailed, n = set(), set(), 0
            problems.append("group %s: %s" % (r["tag"], exc))
            r["problem"] = True
        with open(r["log"], encoding="utf-8", errors="replace") as fh:
            summary = parse_summary_text(fh.read())
        r["summary"], r["ran"] = summary, n
        counted += n
        union |= gids
        failed |= gfailed
        failed_by_tag[r["tag"]] = gfailed
        if summary is None:
            problems.append("group %s produced no summary line (see %s)"
                            % (r["tag"], r["log"]))
        else:
            known += summary["known"]
            # The helper ignores flags it does not recognise and then runs
            # EVERYTHING, so a count that disagrees with the proof is the only
            # way to catch a filter that silently stopped filtering.
            if summary["tests"] != r["selected"]:
                problems.append(
                    "group %s ran %d tests, the partition predicted %d"
                    % (r["tag"], summary["tests"], r["selected"]))
                r["problem"] = True
        # A group can report a failure that xunit never names. An issue
        # recorded with no test in the task-local context is attributed to
        # «unknown» and produces no <failure> element, so `gfailed` is empty
        # for a run that genuinely failed. Measured here with a probe that
        # records from a detached Task: rc 1, zero <failure> elements, and
        # `failed after 0.001 seconds with 1 issue.` — the summary shape that
        # until now did not parse, which is how this case used to be caught,
        # by accident, as a missing summary line. The exit code covers every
        # failing shape reproduced so far; the parsed verdict is read as well
        # so the gate does not rest on the helper always exiting non-zero.
        if not gfailed and (r["rc"] != 0
                            or (summary is not None and not summary["passed"])):
            problems.append("group %s reported a failure (%s) that no test "
                            "accounts for (see %s)" % (r["tag"], describe_exit(r["rc"]), r["log"]))

    missing, extra = sorted(set(ids) - union), sorted(union - set(ids))
    if missing or extra or counted != len(union):
        problems.append("union %d of %d expected — %d missing, %d extra, %d duplicated"
                        % (len(union), len(ids), len(missing), len(extra),
                           counted - len(union)))
    if args.expect_known_issues is not None and known != args.expect_known_issues:
        problems.append("known issues %d, expected %d"
                        % (known, args.expect_known_issues))

    suites = {suite_of(t) for t in union}
    cpu = sum(r["cpu"] for r in procs)
    ok = not problems and not failed
    if not ok:
        report_failing_logs(procs, failed_by_tag, args.full_failing_logs)

    print()
    for r in procs:
        s = r["summary"]
        print("  group %s: %5d tests  %6.2fs wall  %6.1fs cpu  %s"
              % (r["tag"], r["ran"], r["wall"], r["cpu"],
                 "ok" if s and s["passed"] else "FAILED"))
    print()

    # The tree is named last, so the lines' other readers (gate scripts grep
    # "passed in") still match.
    print("parallel-test: %s in %s %s in %.2fs across %d process%s "
          "(%.2fs end to end, %.1f cpu-s, %.1fx cores) with %s, in %s"
          % (plural(len(union), "test"), plural(len(suites), "suite"),
             "passed" if ok else "FAILED", wall, jobs, "" if jobs == 1 else "es",
             time.time() - started, cpu, cpu / wall if wall else 0,
             plural(known, "known issue"), describe_tree(REPO)))

    # On GitHub Actions each failure is also an annotation, so it is on the
    # run's summary page and not only somewhere in a long job log.
    gh = on_github_actions()
    for t in sorted(failed):
        print("  FAILED: %s" % t)
        if gh:
            print("::error title=Test failed::%s" % gh_annotation_message(t))
    for p in problems:
        print("  RECONCILIATION: %s" % p)
        if gh:
            print("::error title=parallel-test reconciliation::%s" % gh_annotation_message(p))
    for t in missing[:10]:
        print("    never ran: %s" % t)
    for t in extra[:10]:
        print("    not enumerated: %s" % t)

    # Weights come only from --calibrate, and only if the stream proves the run
    # stayed serial. An ordinary parallel run's durations are queueing times;
    # writing those back would let the partition chase its own tail.
    #
    # A calibration is a MEASUREMENT, not a gate, so it writes the table even
    # when tests failed: a failure does not make a duration wrong. It matters
    # here because running this suite serially currently fails a handful of
    # tests outright — they depend on the interleaving a parallel run happens
    # to give them. What a calibration will not do is trust a run that was not
    # really serial, or one that failed to time every test. With several test
    # binaries the one slot ran them one after another, so every stream must
    # be serial on its own and together they must time every test.
    if args.calibrate and not args.filter:
        measured, peak = {}, 0
        for r in procs:
            ev = os.path.join(WORK, "out", "%s.jsonl" % r["tag"])
            if os.path.exists(ev):
                peak = max(peak, peak_concurrency(ev))
                measured.update(durations_from_event_stream(ev))
        if peak != 1:
            print("parallel-test: NOT writing weights — the calibration ran %d "
                  "tests at once, so its durations are queueing times, not "
                  "costs (is --no-parallel still honoured?)" % peak)
            return 2
        if len(measured) != len(ids):
            print("parallel-test: NOT writing weights — timed %d of %d tests"
                  % (len(measured), len(ids)))
            return 2
        save_weights(measured, "calibrate")
        print("parallel-test: wrote weights for %d tests (serial run confirmed, "
              "%.1fs of measured work)" % (len(measured), sum(measured.values())))

    if args.json:
        with open(args.json, "w", encoding="utf-8") as fh:
            json.dump({"wall": wall, "cpu": cpu, "jobs": jobs, "ok": ok,
                       "tests": len(union), "suites": len(suites),
                       "known": known, "failed": sorted(failed),
                       "problems": problems,
                       "groups": [{"tag": r["tag"], "binary": r["binary"],
                                   "wall": r["wall"], "cpu": r["cpu"],
                                   "ran": r["ran"], "predicted": r["selected"],
                                   "maxrss": r["maxrss"]} for r in procs]}, fh, indent=1)

    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
