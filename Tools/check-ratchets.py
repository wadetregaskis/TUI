#!/usr/bin/env python3
"""Fail if a count that is meant only to fall has risen.

Each ratchet is a count of matching lines, and the most it may be. Lower the limit
in the commit that lowers the count, so that the count can't come back.

Usage: check-ratchets.py [--self-test]
Exit status: 0 if no count is over its limit, 1 otherwise.
"""

import os
import re
import subprocess
import sys
import tempfile

# The checkout this script is in, whatever the current directory: from Tools/, `git ls-files Sources` lists nothing, so
# every count was 0, and the check passed and advised lowering each limit to 0.
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

RATCHETS = [
    # The exceptions to the SwiftLint rule `concurrency_escape`, each with its reason
    # in a comment. The rule refuses a new one, unless it is disabled on its line.
    # 12 since staging's Windows port (rebased under local work 2026-11-21):
    # ConsoleInput, the console reader's queue, is @unchecked Sendable because its
    # state is guarded by the NSCondition its reader waits on, which no Mutex is.
    # 15 since O-25 (2026-11-21): `Binding`'s `@unchecked Sendable`, SwiftUI's own
    # spelling; `StateBacking`'s, which `State`'s checked conformance (SwiftUI's)
    # needs; and `OffMainCell`, the lock a `@State` read or written off the main
    # actor goes through, holding a value that need not be `Sendable`.
    # The constructs are counted, not the comment that excuses them (hunt TOOLS-9,
    # 2026-11-28): a `disable:next`, a region `disable` or a second rule on the
    # line satisfies SwiftLint too, and a count of `disable:this concurrency_escape`
    # alone would read "at the limit" past every one of those. Counted where the
    # rule looks: code only (not comments or string literals), in `Sources/` less
    # the rule's excluded directories. 15 constructs, each with its comment, when
    # the count changed to them. 16 from 2026-12-20: `SummedTreeNode`, the chunked
    # text model's copy-on-write node, changed only while one tree holds it
    # uniquely, as `Array`'s buffer is; a `Sendable` value over shared mutable
    # nodes needs one such exception, and a Mutex would cost every key.
    {
        "name": "unsafe-concurrency exceptions",
        "pattern": r"@unchecked\s+Sendable|nonisolated\(unsafe\)",
        "code_only": True,
        "paths": ["Sources"],
        "exclude": r"^Sources/TUI(MacrosPlugin|WidthCorpus)/",
        "limit": 16,
        "instead": "try dropping Sendable, a Mutex, an Atomic, @MainActor or sending",
    },
    # The exceptions to the SwiftLint rule `safe_escape`: a type marked `@safe`, which
    # silences strict memory safety for every use of it. Each says why on its line.
    # The attribute is counted, in code only, as above.
    {
        "name": "@safe exceptions",
        "pattern": r"@safe\b",
        "code_only": True,
        "paths": ["Sources", "Tests"],
        "limit": 0,
        "instead": "remove the unsafe storage, or mark the type @unsafe",
    },
    # A test that sleeps is slow, or racy, or both. A thread's sleep is as much
    # one as a task's, so `Thread.sleep`, `usleep` and `nanosleep` count too.
    # 7 since staging's Windows port (rebased under local work 2026-11-21):
    # WindowsSessionEndTests waits twice for what the system's own thread does
    # with the hidden window (its making, and a posted WM_ENDSESSION), which no
    # clock of the test's steps.
    {
        "name": "sleeps in tests",
        "pattern": r"^(?!\s*//).*\b(Task\.sleep|Thread\.sleep|usleep|nanosleep)\b",
        "paths": ["Tests"],
        "limit": 7,
        "instead": "wait for what the test wants, or step a clock of the test's own",
    },
    # Lines that convert to an integer with the TRAPPING initialiser over what reads as
    # a floating-point expression: `Int((x * w).rounded())`, `Int64(seconds * 1e9)`.
    # `Int(_: Double)` traps, in release builds too, on NaN, either infinity and any
    # magnitude past the type's range, and an app's numbers reach every kind (hunt
    # 11-20: thirty crash findings of this one class). Use `Int(clamping:)` or
    # `Int64(clamping:)` (NaN to 0, a magnitude to the nearer bound), `Int(cells:)`
    # (held to +-2^30, for a distance added to a position) or
    # `AnimationClock.deadline` (a wait that may be forever), in
    # TUICore/Extensions/Int+ClampingDouble.swift and AnimatedCellRun.swift.
    #
    # A ratchet, not a SwiftLint rule: a regex cannot tell a `Double` from an `Int`
    # (it misses `Int(seconds)` over a `Double` variable, about 40 of the 265 sites a
    # compiler-checked sweep found) and most of the lines it does match are bounded
    # first (`Int(min(255, max(0, x)))`, a pixel's luminance). A rule would need a
    # disable and a reason on each of those, so the count is held instead.
    {
        "name": "trapping float-to-integer conversions",
        "pattern": (
            r"^(?!\s*//).*?\b(?:U?Int(?:8|16|32|64)?)\("
            r"(?!clamping:|exactly:|truncatingIfNeeded:|bitPattern:|cells:|truncating:)"
            r".*?(?:\.rounded\(|\bDouble\((?!Int)|\bCGFloat\(|\bFloat\(|\.squareRoot\(\)|\bpow\()"
        ),
        "paths": ["Sources"],
        "limit": 0,
        "instead": "convert with Int(clamping:), Int64(clamping:), Int(cells:) or AnimationClock.deadline",
    },
    # Lifetime statistics counted with a TRAPPING add: `stats.hits += 1`,
    # `counts.kept += 1`, `measureMemoTotals.misses += 1`, a row-work field. These
    # are never reset while an app runs, and on wasm32, where `Int` is 32 bits, a
    # screen walked every frame takes the fastest of them past 2^31 in days, or
    # hours on a big page, and the add ends the app (hunt H-52, XPLAT-1). They
    # count with `&+=` and read a frame's share with `&-`: a statistic that wraps
    # once in years is a wrong number in a log, where a trap is a crash. See
    # `RenderCache.Stats` (`RenderCacheStats.swift`).
    {
        "name": "trapping adds to lifetime statistics",
        "pattern": r"^(?!\s*//).*(?:[cC]ounts|stats|Totals|rowWork)\.[A-Za-z_]+ \+= ",
        "paths": ["Sources"],
        "limit": 0,
        "instead": "count a statistic with &+= (it may wrap; it must not trap)",
    },
    # Functions, and constants and variables, at file scope: "What may sit at the top
    # level" in CLAUDE.md. The few that belong there are SwiftUI's own (`withAnimation`,
    # `withTransaction`) and what Swift won't have inside a type. Counted by the column
    # they start in, as swift-format indents whatever is inside a type. The two apps
    # that show TUI off and measure it aren't counted, nor is a script's `main.swift`.
    {
        "name": "functions and globals at the top level",
        "pattern": (
            r"^(?:@\w+(?:\([^)]*\))? )*(?:(?:public|package|internal|private|fileprivate|nonisolated"
            r"(?:\(unsafe\))?|unsafe|weak) )*(?:func|let|var) "
        ),
        "code_only": True,
        "paths": ["Sources"],
        "exclude": r"^Sources/(Example|Stress)/|/main\.swift$",
        "limit": 123,
        "instead": "put it on the type it is about, or in a caseless enum",
    },
    {
        "name": "environment keys at the top level",
        "pattern": r"^(?:\w+ )*(?:struct|enum) \w+(?:<.*>)?: *(?:\w+, *)*EnvironmentKey\b",
        "code_only": True,
        "paths": ["Sources"],
        "limit": 42,
        "instead": "declare the key inside the `extension EnvironmentValues` that has its property",
    },
]


# A string literal on one line, `"…"` with its escapes: its contents are not code.
STRING_LITERAL = re.compile(r'"(?:[^"\\\n]|\\.)*"')


def code_of(lines):
    """Each of `lines` with its comments and one-line string literals blanked: what a compiler reads.

    A `//` comment runs to the end of its line, a `/* … */` one may span lines. Strings
    are blanked first, so a `//` inside one (a URL) does not end the line's code. A
    multi-line string's middle lines are read as code: none of these patterns is in
    one today, and the miscount would be on the strict side.
    """
    in_block = False
    for line in lines:
        text = line
        if in_block:
            if "*/" not in text:
                yield ""
                continue
            text = text.split("*/", 1)[1]
            in_block = False
        text = STRING_LITERAL.sub('""', text).split("//", 1)[0]
        while "/*" in text:
            before, after = text.split("/*", 1)
            if "*/" in after:
                text = before + " " + after.split("*/", 1)[1]
            else:
                text, in_block = before, True
        yield text


def count(pattern, lines, code_only=False):
    """How many of `lines` match `pattern`; with `code_only`, in their code alone."""
    compiled = re.compile(pattern)
    return sum(1 for line in (code_of(lines) if code_only else lines) if compiled.search(line))


def tracked_lines(paths, exclude=None):
    """Every line of the Swift files git tracks under `paths`, less files whose path matches `exclude`."""
    listed = subprocess.run(
        ["git", "-C", ROOT, "ls-files", "-z", "--"] + paths, capture_output=True, text=True, check=True
    ).stdout
    swift = [path for path in listed.split("\0") if path.endswith(".swift")]
    for folder in paths:
        if not any(path.startswith(folder + "/") for path in swift):
            sys.exit(f"error: git tracks no Swift file in {folder}, so there is nothing to count.")
    lines = []
    for path in swift:
        if not (exclude and re.search(exclude, path)):
            with open(os.path.join(ROOT, path), encoding="utf-8", errors="replace") as source:
                lines.extend(source)
    return lines


def self_test():
    here = os.getcwd()
    with tempfile.TemporaryDirectory() as elsewhere:
        os.chdir(elsewhere)
        try:
            assert tracked_lines(["Sources"])
        finally:
            os.chdir(here)
    try:
        tracked_lines(["Sources", "NoSuchFolder"])
        raise AssertionError("a folder with nothing in it counted as 0")
    except SystemExit as refused:
        assert "NoSuchFolder" in str(refused)
    sleeps = next(ratchet for ratchet in RATCHETS if "sleep" in ratchet["name"])
    assert count(sleeps["pattern"], ["try await Task.sleep(for: .seconds(1))"]) == 1
    assert count(sleeps["pattern"], ["    // Task.sleep here would race"]) == 0
    assert count(sleeps["pattern"], ["clock.sleep(for: .seconds(1))"]) == 0
    assert count(sleeps["pattern"], ["        Thread.sleep(forTimeInterval: 0.8)"]) == 1
    assert count(sleeps["pattern"], ["            usleep(100_000)"]) == 1
    assert count(sleeps["pattern"], ["    /// `usleep` and another sampling"]) == 0
    floats = next(ratchet for ratchet in RATCHETS if "float-to-integer" in ratchet["name"])
    assert count(floats["pattern"], ["        let x = Int((anchor.x * Double(width)).rounded(.down))"]) == 1
    assert count(floats["pattern"], ["    expiry = start &+ Int64(max(0, seconds) * 1e9.rounded())"]) == 1
    assert count(floats["pattern"], ["        let x = Int(clamping: (anchor.x * Double(width)).rounded(.down))"]) == 0
    assert count(floats["pattern"], ["        let x = Int(cells: (anchor.x * Double(width)).rounded(.down))"]) == 0
    assert count(floats["pattern"], ["        let level = UInt8(clamping: Int(clamping: (tone * 255).rounded()))"]) == 0
    assert count(floats["pattern"], ["    // Int((x).rounded()) trapped here"]) == 0
    assert count(floats["pattern"], ["        let sum = Double(Int(r)) * 0.299"]) == 0
    stats = next(ratchet for ratchet in RATCHETS if "lifetime statistics" in ratchet["name"])
    assert count(stats["pattern"], ["            stats.misses += 1"]) == 1
    assert count(stats["pattern"], ["        unsafe state.counts.computations += 1"]) == 1
    assert count(stats["pattern"], ["            measureMemoTotals.hits += 1"]) == 1
    assert count(stats["pattern"], ["            compositionCounts.served += 1"]) == 1
    assert count(stats["pattern"], ["        context.renderCache?.rowWork.listed += 1"]) == 1
    assert count(stats["pattern"], ["            stats.misses &+= 1"]) == 0
    assert count(stats["pattern"], ["        holders.counts[holder, default: 0] += 1"]) == 0
    assert count(stats["pattern"], ["        counts += privateEntryCounts"]) == 0
    assert count(stats["pattern"], ["    // stats.hits += 1 trapped here"]) == 0
    escapes = next(ratchet for ratchet in RATCHETS if "unsafe-concurrency" in ratchet["name"])
    assert escapes["code_only"]
    for spelled in [
        ["    nonisolated(unsafe) var x = 0  // swiftlint:disable:this concurrency_escape"],
        ["    // swiftlint:disable:next concurrency_escape", "    nonisolated(unsafe) var x = 0"],
        ["// swiftlint:disable concurrency_escape", "final class C: @unchecked Sendable {}"],
        ["final class C: @unchecked  Sendable {}  // swiftlint:disable:this force_cast concurrency_escape"],
        ["final class C: Hashable, @unchecked Sendable {}"],
    ]:
        assert count(escapes["pattern"], spelled, code_only=True) == 1, spelled
    for unspelled in [
        ["    // swiftlint:disable:next concurrency_escape"],
        ["    /// `@unchecked Sendable` turns the checks off"],
        ["    // nonisolated(unsafe) was here"],
        ['    let rule = "nonisolated(unsafe)"'],
        ["    /* a note:", "       nonisolated(unsafe) would race", "    */"],
        ['    let url = "https://x.test//"  // nonisolated(unsafe)'],
    ]:
        assert count(escapes["pattern"], unspelled, code_only=True) == 0, unspelled
    assert re.search(escapes["exclude"], "Sources/TUIMacrosPlugin/EntryMacro.swift")
    assert not re.search(escapes["exclude"], "Sources/TUIView/State/State.swift")
    safes = next(ratchet for ratchet in RATCHETS if "@safe" in ratchet["name"])
    assert safes["code_only"]
    assert count(safes["pattern"], ["@safe struct Buffer {"], code_only=True) == 1
    assert count(safes["pattern"], ["// swiftlint:disable:next safe_escape", "@safe struct B {"], code_only=True) == 1
    assert count(safes["pattern"], ["/// Not `@safe`: see above", "@safety struct S {}"], code_only=True) == 0
    globals_ = next(ratchet for ratchet in RATCHETS if "functions and globals" in ratchet["name"])
    for spelled in ["func mix(_ a: Int) -> Int {", "@MainActor package func resolveTag() {", "private let gutter = 2",
                    "nonisolated(unsafe) private var slot = 0", "@inline(__always) func f() {"]:
        assert count(globals_["pattern"], [spelled], code_only=True) == 1, spelled
    for unspelled in ["    func body() {", "// func gone() {", "struct S { let x = 1 }", "extension Int { func f() {} }"]:
        assert count(globals_["pattern"], [unspelled], code_only=True) == 0, unspelled
    keys = next(ratchet for ratchet in RATCHETS if "environment keys" in ratchet["name"])
    assert count(keys["pattern"], ["private struct StyleKey: EnvironmentKey {"], code_only=True) == 1
    assert count(keys["pattern"], ["nonisolated private enum StyleKey: Sendable, EnvironmentKey {"], code_only=True) == 1
    assert count(keys["pattern"], ["    private struct StyleKey: EnvironmentKey {"], code_only=True) == 0
    print("check-ratchets: self-test passed")
    return 0


def main():
    if "--self-test" in sys.argv[1:]:
        return self_test()
    failed = False
    for ratchet in RATCHETS:
        lines = tracked_lines(ratchet["paths"], ratchet.get("exclude"))
        found = count(ratchet["pattern"], lines, ratchet.get("code_only", False))
        limit = ratchet["limit"]
        if found > limit:
            failed = True
            print(f"error: {found} {ratchet['name']}, and the limit is {limit}: {ratchet['instead']}.")
        elif found < limit:
            print(f"{found} {ratchet['name']}, under the limit of {limit}: lower it in Tools/check-ratchets.py.")
        else:
            print(f"{found} {ratchet['name']}, at the limit.")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
