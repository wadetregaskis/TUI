#!/usr/bin/env python3
"""Compare TUI's public API against SwiftUI's, symbol by symbol.

    Tools/APIParity/api_parity.py            # extract, compare, report
    Tools/APIParity/api_parity.py --check    # same, but exit 1 on new gaps (CI)
    Tools/APIParity/api_parity.py --check --skip-build  # against the modules already built
    Tools/APIParity/api_parity.py --accept   # record today's gaps as the baseline
    Tools/APIParity/api_parity.py --stale    # only audit the curated map
    Tools/APIParity/api_parity.py --deprecated  # SwiftUI's deprecations TUI still has

Everything the comparison rests on is derived, never asserted:

  * Both sides come from `swift symbolgraph-extract`, run with the same flags,
    so any bias in what counts as public applies equally.
  * SwiftUI is TWO frameworks. `View`, `Text`, `Binding` and most modifiers
    live in SwiftUICore, not SwiftUI; extracting only SwiftUI hides most of it.
  * A symbol graph replicates every protocol-extension member onto every
    conforming type — 79,162 of SwiftUI's 83,254 entries on the SDK this was
    written against. Those are one declaration each and are dropped.
  * Deprecated and unavailable symbols are dropped from both sides. Keeping
    them charges TUI with gaps for surface SwiftUI is itself retiring, and
    reports anything either side still has as absent from BOTH. Availability
    is judged on macOS alone: `Slider` is unavailable on tvOS and that says
    nothing about whether a terminal can draw one.

`--deprecated` asks the question that rule hides: which declarations SwiftUI
has deprecated on macOS does TUI still implement? Dropped from both sides,
they read as neither a gap nor a match, and on 2026-10-12 nine of them had gone
unnoticed that way. It lists each with how SwiftUI deprecates it — a version,
unconditionally, or "soft" (`deprecated: 100000.0`, no warning yet) — and
whether a LIVE SwiftUI overload shares its key, in which case only the two
declarations, printed side by side, say which one TUI has. A report: it
fails nothing. Run it against each new SDK.

What is left is a real difference, and every real difference is either
explained by `parity-map.json` or reported. The map is the curated half — a
rename TUI made on purpose, or a capability a character grid cannot carry —
and the tool audits it back: an entry naming a symbol that no longer exists, or
claiming something is unimplemented when it now is, is reported as STALE. A map
that is never wrong is a map nobody is reading.

Two kinds of drift are treated differently, on purpose. A recorded GAP that has
closed FAILS `--check`: it is a claim about TUI's own API, and leaving it
unrecorded is how the baseline goes quietly out of date. A recorded argument-label
DEVIATION that no longer reproduces only WARNS, because those track the SDK rather
than this package.

Requires macOS with Xcode: SwiftUI's symbol graph comes out of the SDK.
"""
import argparse
import fnmatch
import json
import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
MAP_PATH = os.path.join(HERE, "parity-map.json")
BASELINE_PATH = os.path.join(HERE, "baseline.json")

# How many owner groups to print before deferring to --json.
LIST_LIMIT = 30

SWIFTUI_MODULES = ["SwiftUI", "SwiftUICore"]
# Each module's graph holds only what that module declares (an `@_exported`
# re-export is not copied into it), so the umbrella's own graph is empty and
# the public API is the union of the modules it re-exports. TUI's modules are
# therefore every Swift library target under `Sources/`, read from the package
# by `library_modules` rather than kept here by hand: a hand-kept list went
# stale (it missed TUIImage, TUITesting, TUIMacros and TUIFilePanelImages).
# `Tools/Release/api_baseline.py` records the same set.

# The symbol kinds a caller can name. Deliberately excludes the ones that are
# artefacts of how a type is spelled rather than API anyone writes.
# The requirement a conformance implies, for the protocols whose requirements
# the compiler synthesizes and the symbol graph then leaves out (see
# `load_symbols`). Keyed by the protocol's precise identifier.
SYNTHESIZED_REQUIREMENTS = {
    "s:SE": [("encode(to:)", "func")],   # Swift.Encodable
    "s:Se": [("init(from:)", "init")],   # Swift.Decodable
    # An enum with a raw type: the graph carries `init(rawValue:)`, not
    # `rawValue` (`Edge.rawValue` was a gap on `enum Edge: Int8`).
    "s:SY": [("rawValue", "var"), ("init(rawValue:)", "init")],  # Swift.RawRepresentable
}

KINDS = {
    "swift.struct": "struct", "swift.class": "class", "swift.enum": "enum",
    "swift.protocol": "protocol", "swift.actor": "actor",
    "swift.type.method": "static func", "swift.method": "func",
    "swift.type.property": "static var", "swift.property": "var",
    "swift.init": "init", "swift.enum.case": "case",
    "swift.typealias": "typealias", "swift.func": "global func",
    "swift.var": "global var", "swift.subscript": "subscript",
    "swift.type.subscript": "static subscript",
    "swift.associatedtype": "associatedtype",
}


def run(command, **kwargs):
    return subprocess.run(command, capture_output=True, text=True, **kwargs)


def library_modules():
    """Every Swift library target in `Sources/`, with whether it is a product.

    Read from `swift package dump-package`: the library products' targets, and
    the targets that are not products but whose public API reaches clients by
    re-export. A C target has no Swift API, so it is left out."""
    result = run(["swift", "package", "dump-package"], cwd=REPO)
    if result.returncode:
        sys.exit(f"swift package dump-package failed:\n{result.stderr}")
    package = json.loads(result.stdout)
    products = {target for product in package["products"]
                if "library" in product["type"] for target in product["targets"]}
    modules = {}
    for target in package["targets"]:
        if target["type"] != "regular":
            continue
        path = target.get("path") or os.path.join("Sources", target["name"])
        if not path.startswith("Sources"):
            continue
        directory = os.path.join(REPO, path)
        has_swift = any(name.endswith(".swift")
                        for _, _, names in os.walk(directory) for name in names)
        if has_swift:
            modules[target["name"]] = target["name"] in products
    return modules


def sdk_path():
    result = run(["xcrun", "--show-sdk-path"])
    if result.returncode:
        sys.exit("no SDK: this tool needs macOS with Xcode installed")
    return result.stdout.strip()


def toolchain_version():
    """Stamped into the report and the baseline: a symbol graph is only
    reproducible against the toolchain that produced it."""
    result = run(["swift", "--version"])
    return result.stdout.strip().splitlines()[0] if result.stdout else "unknown"


def tui_search_paths(build=True):
    """Builds TUI (unless told not to) and returns the `-I` paths its symbol
    graphs are extracted with: the built modules, then every C target's
    headers. `Tools/Release/api_baseline.py` reads TUI's API the same way."""
    # TUI's modules have to exist before they can be read.
    if build:
        built = run(["swift", "build"], cwd=REPO)
        if built.returncode:
            sys.exit(f"swift build failed:\n{built.stderr}")
    bin_dir = run(["swift", "build", "--show-bin-path"], cwd=REPO).stdout.strip()
    # Where the built `.swiftmodule`s are depends on the build system. SwiftPM's
    # native one (6.2 and 6.3's default) puts them in `<bin>/Modules`; Swift Build
    # (the default from SwiftPM 6.4, so Xcode 27's) puts them straight in
    # `<bin>`, which is `.build/out/Products/Debug`. The parity job on Xcode 27
    # failed on the first (2026-11-09, run 1: "built modules not found").
    candidates = [
        os.path.join(bin_dir, "Modules"),
        bin_dir,
        os.path.join(REPO, ".build", "arm64-apple-macosx", "debug", "Modules"),
    ]
    modules = next(
        (path for path in candidates
         if os.path.isdir(path) and any(entry.endswith(".swiftmodule") for entry in os.listdir(path))),
        None)
    if modules is None:
        sys.exit("built modules not found in any of: " + ", ".join(candidates))

    include_paths = [
        os.path.join(REPO, "Sources", entry, "include")
        for entry in sorted(os.listdir(os.path.join(REPO, "Sources")))
        if os.path.isdir(os.path.join(REPO, "Sources", entry, "include"))
    ]
    return [modules] + include_paths


def extract(modules, out_dir, search_paths, sdk, target, access_level="public"):
    os.makedirs(out_dir, exist_ok=True)
    for module in modules:
        command = [
            "swift", "symbolgraph-extract", "-module-name", module,
            "-target", target, "-sdk", sdk,
            "-output-dir", out_dir, "-minimum-access-level", access_level,
        ]
        for path in search_paths:
            command += ["-I", path]
        result = run(command)
        if result.returncode:
            sys.exit(f"symbolgraph-extract failed for {module}:\n{result.stderr}")


def load_symbols(directory, modules, collect_defaults=False, follow_aliases=False):
    """Every public, live, first-party declaration in these modules.

    Keyed by "Owner.name" — a `View` modifier is `View.padding(_:)`, a
    top-level type is just its name. Overloads collapse onto one key on
    purpose: this compares vocabulary, and a signature diff belongs to the
    compile corpus (see the README), not here.

    With `follow_aliases`, a typealias of a type declared here also names that
    type's members (see the end of this function). TUI's graph is read
    this way and SwiftUI's is not: the question is whether TUI offers a
    spelling, and SwiftUI's own aliases (`Body`, the attribute scopes') would
    copy whole type trees into the vocabulary being matched.

    With `collect_defaults`, also returns which parameters of each function
    carry a default value — what ``source_compatible`` needs to tell an added
    optional argument from a changed signature. An overloaded key keeps every
    overload's flags, because they are what distinguishes them here.
    """
    wanted = set(modules)
    symbols = {}
    defaults = {}
    keys_by_id = {}
    conformances = []
    aliases = []
    for entry in sorted(os.listdir(directory)):
        if not entry.endswith(".symbols.json"):
            continue
        # "SwiftUI@SwiftUICore.symbols.json" is SwiftUI's extensions to
        # SwiftUICore types — where a good many View modifiers actually live.
        owner_module = entry.split(".symbols.json")[0].split("@")[0]
        if owner_module not in wanted:
            continue
        with open(os.path.join(directory, entry)) as handle:
            graph = json.load(handle)
        for symbol in graph.get("symbols", []):
            kind = KINDS.get(symbol.get("kind", {}).get("identifier"))
            if not kind:
                continue
            # One declaration replicated onto every conforming type.
            if "::SYNTHESIZED::" in symbol.get("identifier", {}).get("precise", ""):
                continue
            parts = symbol.get("pathComponents") or []
            if not parts or any(part.startswith("_") for part in parts):
                continue
            if unavailable(symbol):
                continue
            key = ".".join(parts)
            symbols.setdefault(key, kind)
            keys_by_id[symbol["identifier"]["precise"]] = key
            if collect_defaults:
                defaults.setdefault(key, []).append(defaulted_parameters(symbol))
            # A property under a wrapper that projects a value has a `$` twin
            # with the property's access, synthesized and so absent from the
            # graph built from source (`ToggleStyleConfiguration.$isOn` read
            # as a gap on `@Binding var isOn`). SwiftUI's interface spells its
            # twins out; adding them again there is a no-op.
            if kind == "var" and projected_wrapper(symbol):
                symbols.setdefault(".".join(parts[:-1] + ["$" + parts[-1]]), kind)
            if follow_aliases and kind == "typealias":
                target = next(
                    (fragment.get("preciseIdentifier")
                     for fragment in symbol.get("declarationFragments", [])
                     if fragment.get("kind") == "typeIdentifier"), None)
                if target:
                    aliases.append((key, target))
        conformances.extend(
            (relation["source"], relation["target"])
            for relation in graph.get("relationships", [])
            if relation.get("kind") == "conformsTo"
            and relation.get("target") in SYNTHESIZED_REQUIREMENTS)
    # A SYNTHESIZED `Codable` conformance emits `init(from:)` into the graph but
    # not `encode(to:)`, so a type that is plainly Encodable read as lacking
    # its one requirement — `Angle.encode(to:)` was a "gap" on a type declared
    # `Codable`. A raw-valued enum loses `rawValue` the same way. The
    # conformance itself is recorded, and it implies the members, so they are
    # added from it. Both frameworks are read this way.
    for source, target in conformances:
        owner = keys_by_id.get(source)
        if owner:
            for member, kind in SYNTHESIZED_REQUIREMENTS[target]:
                symbols.setdefault(f"{owner}.{member}", kind)
    # A typealias names its target's members too: `Text.Case.uppercase` is
    # written against TUI's `Text.Case = TextCase`, whose graph files the
    # member under `TextCase` alone, so the nested spelling read as a gap.
    # Only an alias of a type declared in these modules is followed; one of a
    # standard-library or Foundation type has no members here to copy.
    for alias, target in aliases:
        target_key = keys_by_id.get(target)
        if not target_key or target_key == alias:
            continue
        prefix = target_key + "."
        for key in [key for key in symbols if key.startswith(prefix)]:
            aliased = alias + key[len(target_key):]
            symbols.setdefault(aliased, symbols[key])
            if collect_defaults and key in defaults:
                defaults.setdefault(aliased, defaults[key])
    return (symbols, defaults) if collect_defaults else symbols


# The property wrappers whose `projectedValue` makes `$name` part of a public
# property's API.
PROJECTING_WRAPPERS = {"Binding", "Bindable", "State", "FocusState", "GestureState", "ReferenceFileDocumentObject"}


def projected_wrapper(symbol):
    """Whether this property's declaration opens with a projecting wrapper's
    attribute — `@Binding var isOn: Bool` arrives as fragments `@`, `Binding`,
    ` `, `var`, …"""
    fragments = [fragment.get("spelling", "") for fragment in symbol.get("declarationFragments", [])]
    return len(fragments) > 1 and fragments[0] == "@" and fragments[1] in PROJECTING_WRAPPERS


def defaulted_parameters(symbol):
    """Which of this function's parameters have a default, in order.

    Read off `declarationFragments`, which is where a symbol graph renders
    ` = nil`; the per-parameter fragments omit defaults entirely. The scan
    walks the fragment list rather than the rendered string because a
    parameter list is full of commas, angle brackets and `->` that no amount
    of bracket-counting parses reliably: `externalParam` starts a parameter,
    and an `=` before the next one means that parameter is defaulted. It stops
    when the parameter list closes, so the `==` in a `where` clause cannot be
    mistaken for a default on the last parameter.
    """
    fragments = symbol.get("declarationFragments") or []
    depth, started, closed, defaulted = 0, False, False, []
    for fragment in fragments:
        if closed:
            break
        kind, spelling = fragment.get("kind"), fragment.get("spelling", "")
        if kind == "text":
            # Character by character: a fragment can both carry a default and
            # close the list (`" = 1) -> "`), so this cannot stop at fragment
            # granularity without losing the last parameter's default.
            for character in spelling:
                if character == "(":
                    depth += 1
                    started = True
                elif character == ")":
                    depth -= 1
                    if started and depth <= 0:
                        closed = True
                        break
                elif character == "=" and depth == 1 and defaulted:
                    defaulted[-1] = True
        elif kind == "externalParam" and depth == 1:
            defaulted.append(False)
    return defaulted


def omittable(wanted, labels, defaulted):
    """Can `wanted` be spelled by omitting only DEFAULTED parameters?

    Swift lets a call skip a defaulted parameter from ANYWHERE in the list, not
    just the tail — `f(a: 1, c: 2)` binds to `f(a:b:c:)` when `b` has one — but
    it does NOT let the remaining arguments be reordered (SE-0060). So the test
    is an order-preserving subsequence, and every parameter the call skips over
    must carry a default.

    The match is greedy from the left, which is what Swift does with unlabelled
    parameters: given `f(_ a: Int = 0, _ b: Int)`, `f(5)` binds 5 to `a` and
    then fails for want of `b` rather than quietly meaning `b: 5`.
    """
    index = 0
    for position, label in enumerate(labels):
        if index < len(wanted) and wanted[index] == label:
            index += 1
        elif not defaulted[position]:
            return False
    return index == len(wanted)


def unavailable(symbol, platform="macOS"):
    """Deprecated, obsoleted or unavailable — the source-compatibility tail.

    Judged on ONE platform, because "unavailable" is per-platform and this
    comparison is not. `Slider`, `Stepper`, `Table` and `Gauge` are all
    unconditionally unavailable on tvOS while being perfectly ordinary macOS
    API, so a rule that dropped a symbol unavailable ANYWHERE deleted them —
    and every member they own — from SwiftUI's side of the diff. That hid
    2,177 live macOS symbols, 180 of them `View` modifiers.

    It is not symmetric, either: TUI annotates no platform unavailability,
    so the rule only ever subtracted from SwiftUI, turning real gaps into
    silence. Deprecation and obsoletion still count from any domain-less
    (`@available(*, deprecated)`) entry, which is how both sides spell it.
    """
    for entry in symbol.get("availability") or []:
        domain = entry.get("domain")
        if domain not in (None, "*", platform):
            continue
        if entry.get("isUnconditionallyUnavailable"):
            return True
        if entry.get("isUnconditionallyDeprecated") or "deprecated" in entry:
            return True
        if "obsoleted" in entry:
            return True
    return False


def deprecation(symbol, platform="macOS"):
    """How SwiftUI deprecates `symbol` on `platform`, or None if it does not.

    "soft" for `deprecated: 100000.0`, Apple's spelling of "will be
    deprecated", which warns nobody yet; "unconditionally" for
    `@available(*, deprecated)`; otherwise the version. An unavailable symbol is
    not deprecated, it is absent: None.
    """
    how = None
    for entry in symbol.get("availability") or []:
        if entry.get("domain") not in (None, "*", platform):
            continue
        if entry.get("isUnconditionallyUnavailable"):
            return None
        if "obsoleted" in entry:
            version = entry["obsoleted"]
            how = f"obsoleted in {platform} {version.get('major')}.{version.get('minor', 0)}"
        elif entry.get("isUnconditionallyDeprecated"):
            how = how or "unconditionally"
        elif "deprecated" in entry:
            version = entry["deprecated"]
            how = how or ("soft" if version.get("major", 0) >= 100000
                          else f"{platform} {version.get('major')}.{version.get('minor', 0)}")
    return how


def load_deprecated(directory, modules):
    """SwiftUI's deprecated declarations: what `load_symbols` drops for being
    deprecated, keyed the same way, each with its kind, how it is deprecated
    (`deprecation`) and its declaration."""
    wanted = set(modules)
    found = {}
    for entry in sorted(os.listdir(directory)):
        if not entry.endswith(".symbols.json") or entry.split(".symbols.json")[0].split("@")[0] not in wanted:
            continue
        with open(os.path.join(directory, entry)) as handle:
            graph = json.load(handle)
        for symbol in graph.get("symbols", []):
            kind = KINDS.get(symbol.get("kind", {}).get("identifier"))
            parts = symbol.get("pathComponents") or []
            if (not kind or "::SYNTHESIZED::" in symbol.get("identifier", {}).get("precise", "")
                    or not parts or any(part.startswith("_") for part in parts)):
                continue
            how = deprecation(symbol)
            if how:
                declaration = " ".join("".join(f.get("spelling", "") for f in symbol.get("declarationFragments", [])).split())
                found.setdefault(".".join(parts), []).append({"kind": kind, "how": how, "decl": declaration})
    return found


def declarations(directory, modules, keys):
    """Each of `keys`' declarations in these modules, with where it is: what a
    report prints beside SwiftUI's."""
    wanted, keys = set(modules), set(keys)
    found = {}
    for entry in sorted(os.listdir(directory)):
        if not entry.endswith(".symbols.json") or entry.split(".symbols.json")[0].split("@")[0] not in wanted:
            continue
        with open(os.path.join(directory, entry)) as handle:
            graph = json.load(handle)
        for symbol in graph.get("symbols", []):
            key = ".".join(symbol.get("pathComponents") or [])
            if key not in keys or "::SYNTHESIZED::" in symbol.get("identifier", {}).get("precise", ""):
                continue
            location = symbol.get("location") or {}
            path = location.get("uri", "").replace("file://", "")
            line = (location.get("position") or {}).get("line")
            where = (f"{os.path.relpath(path, REPO)}:{line + 1}"
                     if path.startswith(REPO) and line is not None else path)
            declaration = " ".join("".join(f.get("spelling", "") for f in symbol.get("declarationFragments", [])).split())
            found.setdefault(key, []).append((declaration, where))
    return found


def deprecated_hits(deprecated, live, tui, tui_defaults):
    """The deprecated SwiftUI keys TUI spells: exactly, or by a call that
    compiles against a TUI overload with more, defaulted, parameters (the
    `source_compatible` rule). Each with the TUI key it reached, and whether
    a live SwiftUI overload shares the deprecated key."""
    compatible = source_compatible({key: entries[0]["kind"] for key, entries in deprecated.items()},
                                   tui, tui_defaults)
    hits = []
    for key in sorted(deprecated):
        reached = key if key in tui else compatible.get(key)
        if reached:
            hits.append({"key": key, "tui": reached, "shared": key in live,
                         "swiftui": deprecated[key]})
    return hits


def deprecated_report(hits, tui_declarations):
    print(f"SwiftUI declarations deprecated on macOS that TUI still has: {len(hits)}")
    print("A key collapses overloads: where a live SwiftUI overload shares one, compare the")
    print("declarations to see which TUI implements.")
    for hit in hits:
        ways = sorted({entry["how"] for entry in hit["swiftui"]})
        shared = "  (a live SwiftUI overload shares the key)" if hit["shared"] else ""
        reached = "" if hit["tui"] == hit["key"] else f" — reached through {hit['tui']}"
        print(f"\n  [{', '.join(ways)}] {hit['key']}{reached}{shared}")
        for entry in hit["swiftui"]:
            print(f"      SwiftUI  {entry['decl']}   ({entry['how']})")
        for declaration, where in tui_declarations.get(hit["tui"], []):
            print(f"      TUI   {declaration}   {where}")


def load_map():
    with open(MAP_PATH) as handle:
        return json.load(handle)


def explain(key, parity_map):
    """Why this SwiftUI symbol is absent, or None if nothing explains it.

    An explanation is inherited by everything inside it. `AccessibilityRotor`
    being deliberately absent explains `AccessibilityRotor.Body` too — listing
    the members of a type nobody implements would bury the map in entries that
    all say the same thing, and would demand a new one every time Apple adds a
    property to a type this framework was never going to have.
    """
    parts = key.split(".")
    for depth in range(len(parts), 0, -1):
        prefix = ".".join(parts[:depth])
        entry = parity_map["renamed"].get(prefix)
        if entry:
            return ("renamed", entry, prefix)
        entry = parity_map["differentShape"].get(prefix)
        if entry:
            return ("different-shape", entry, prefix)
        entry = parity_map["notImplemented"].get(prefix)
        if entry:
            return ("not-implemented", entry, prefix)
        for rule in parity_map["families"]:
            if any(fnmatch.fnmatch(prefix, pattern) for pattern in rule["match"]):
                return ("family", rule, prefix)
    return None


def signature(key):
    """("View.border", ("_", "color")) — the name, and its argument labels."""
    if "(" not in key:
        return key, None
    base, rest = key.split("(", 1)
    return base, tuple(label for label in rest.rstrip(")").split(":") if label)


def label_deviations(swiftui, tui, compatible=None, declined=None):
    """Absent SwiftUI symbols whose name AND arity TUI has, spelled
    differently.

    A different label is worse than an absence: the capability is there, so
    nobody notices it is unreachable until SwiftUI source fails to compile
    against it. Argument labels are the API — types may legitimately differ
    (a terminal counts cells where SwiftUI counts points), labels may not,
    unless the behaviour genuinely differs too.

    Arity has to match for this to mean anything; without it every missing
    overload would look like a misspelling.

    A TUI declaration that is itself SwiftUI API is never a candidate. It
    matches SwiftUI exactly, so it cannot be a misspelling of a DIFFERENT
    SwiftUI declaration: `View.toolbar(removing:)` is not
    `View.toolbar(content:)` spelt wrong, it is `toolbar(removing:)`.
    Without this rule, implementing one overload of a family makes it look
    like a misspelling of every same-arity sibling TUI has not got.

    Nor is a SwiftUI call that already COMPILES (`compatible`, from
    `source_compatible`). `border(_:width:)` binds to `border(_:style:width:)`
    by skipping the defaulted `style:`, and was also listed here against the
    same-arity `border(style:width:)` — a misspelling report for a call that
    works, contradicting the compatible section a few lines above it.

    Nor is a SwiftUI declaration the parity map explains (`declined`, the
    `explained` of `compare`): TUI lacks it on purpose, so a TUI addition
    sharing its name and arity is not a misspelling of it. TUI's own
    `Image(pixels:scale:)` is not `Image(systemName:variableValue:)` spelt
    wrong; that one is declined with the rest of the variable-value symbols.
    """
    compatible = compatible or {}
    declined = declined or {}
    by_name = {}
    for key in tui:
        if key in swiftui:
            continue
        name, labels = signature(key)
        if labels is not None:
            by_name.setdefault(name, []).append((labels, key))
    found = {}
    for key in swiftui:
        if key in tui or key in compatible or key in declined:
            continue
        name, labels = signature(key)
        if labels is None or name not in by_name:
            continue
        same_arity = [
            other for other_labels, other in by_name[name]
            if len(other_labels) == len(labels) and other_labels != labels
        ]
        if same_arity:
            found[key] = sorted(same_arity)
    return found


def source_compatible(swiftui, tui, tui_defaults):
    """Absent SwiftUI symbols that a SwiftUI call site nonetheless compiles to.

    TUI is aiming at SOURCE compatibility, not identical declarations, so a
    TUI function may add optional parameters of its own:
    `alert(_:isPresented:actions:message:)` is spelled
    `alert(_:isPresented:actions:message:borderStyle:borderColor:titleColor:)`
    here, and `border(_:width:)` is `border(_:style:width:)`. The SwiftUI call
    compiles verbatim in both cases. Comparing argument labels alone cannot see
    that, so those read as gaps — the report claiming TUI has no `.alert`,
    which is false, and a report that cries wolf is one nobody reads.

    The extras need not be trailing: `omittable` implements Swift's actual rule
    — skip any DEFAULTED parameter, from anywhere, but never reorder what is
    left. Requiring a prefix instead (the first version of this) was sound but
    incomplete, and missed `border(_:width:)` and `ScrollView(_:content:)`
    precisely because the added parameter sits in the middle.

    What it proves is that the call COMPILES, not that it MEANS the same
    thing: `fixedSize()` reaches `fixedSize(horizontal:vertical:)` whatever
    those defaults are, and it is only right because TUI defaults both to
    `true` as SwiftUI does. Flipping such a default would turn a match here
    into a silent behaviour difference, which is why every one of these is
    printed rather than quietly folded into the explained count — and why each
    also appears in `CompileCorpus.swift`, where the compiler has the last word.
    """
    by_name = {}
    for key in tui:
        name, labels = signature(key)
        if labels is not None:
            by_name.setdefault(name, []).append((labels, key))
    # The value recorded is A satisfying overload, not necessarily the one
    # Swift's overload resolution would pick, and not a promise that exactly
    # one qualifies — two equally-good candidates would make the call
    # ambiguous and so uncompilable. `CompileCorpus.swift` is what rules that
    # out; this can only ever say "something here accepts those labels".
    satisfied = {}
    for key in sorted(swiftui):
        if key in tui:
            continue
        name, labels = signature(key)
        if labels is None or name not in by_name:
            continue
        for other_labels, other in sorted(by_name[name]):
            if len(other_labels) <= len(labels):
                continue
            # One entry per overload sharing the key; any of them satisfying
            # the call is enough, and only the one whose arity matches its own
            # flag list can be judged at all.
            for defaulted in tui_defaults.get(other, []):
                if len(defaulted) != len(other_labels):
                    continue
                if omittable(labels, other_labels, defaulted):
                    satisfied[key] = other
                    break
            if key in satisfied:
                break
    return satisfied


def compare(swiftui, tui, parity_map, compatible=None):
    absent = {key: kind for key, kind in swiftui.items() if key not in tui}
    compatible = compatible or {}
    gaps, explained = {}, {}
    for key, kind in sorted(absent.items()):
        if key in compatible:
            # Not absent in any sense a call site can tell — see
            # `source_compatible`. Counted with the explained, since that is
            # what "accounted for" means here.
            explained[key] = (kind, {"why": f"added optional arguments: `{compatible[key]}`"})
            continue
        reason = explain(key, parity_map)
        (explained if reason else gaps)[key] = (kind, reason)
    return gaps, explained


def audit_map(swiftui, tui, parity_map):
    """The map, checked against reality. Three ways an entry rots."""
    stale = []
    for key, entry in sorted(parity_map["renamed"].items()):
        if key not in swiftui:
            stale.append((key, "renamed", "SwiftUI no longer has this symbol"))
        elif entry["tui"] not in tui:
            stale.append(
                (key, "renamed",
                 f"TUI no longer has the replacement `{entry['tui']}`"))
    for section in ("notImplemented", "differentShape"):
        for key in sorted(parity_map[section]):
            if key not in swiftui:
                stale.append((key, section, "SwiftUI no longer has this symbol"))
            elif key in tui:
                stale.append((key, section,
                              "TUI has this symbol now — delete the entry"))
    # A family pattern that matches nothing absent is either obsolete or was
    # always wrong. Checked one PATTERN at a time, not one rule at a time: a
    # rule is a list of spellings for the same reason, and a live sibling hides
    # a dead one indefinitely. `View.gesture` sat dead in the gesture family for
    # as long as `*Gesture` next to it kept matching, and the nine symbols it
    # was written for were reported as unexplained gaps the whole time.
    absent = {key for key in swiftui if key not in tui}
    for rule in parity_map["families"]:
        for pattern in rule["match"]:
            if not any(fnmatch.fnmatch(key, pattern) for key in absent):
                stale.append((pattern, "family", "matches nothing absent"))
    return stale


def report(swiftui, tui, gaps, explained, stale, deviations, baseline, compatible=None,
           tui_modules=()):
    print(f"toolchain:  {toolchain_version()}")
    recorded = baseline.get("toolchain")
    if recorded and recorded != toolchain_version():
        print(f"  BASELINE RECORDED AGAINST: {recorded}")
    print(f"SwiftUI:    {len(swiftui):>5} live public symbols "
          f"({'+'.join(SWIFTUI_MODULES)})")
    print(f"TUI:     {len(tui):>5} live public symbols "
          f"({', '.join(tui_modules)})")
    shared = len(set(swiftui) & set(tui))
    print(f"shared:     {shared:>5} symbols by name")
    if compatible:
        print(f"compatible: {len(compatible):>5} spelled with extra OPTIONAL arguments "
              f"(SwiftUI source still compiles)")
    print(f"explained:  {len(explained):>5} absent but accounted for "
          f"(renamed or deliberately not implemented)")
    print(f"gaps:       {len(gaps):>5} absent and unexplained")

    known = set(baseline.get("gaps", []))
    new = sorted(set(gaps) - known)
    fixed = sorted(known - set(gaps))

    if gaps:
        print("\nUnexplained differences — SwiftUI has these, TUI does not.")
        print("Grouped by the type they belong to; a bare name is a top-level type.")
        by_owner = {}
        for key in gaps:
            owner = key.split(".")[0] if "." in key else "(top level)"
            by_owner.setdefault(owner, []).append(key)
        shown = 0
        for owner in sorted(by_owner, key=lambda o: (-len(by_owner[o]), o)):
            members = sorted(by_owner[owner])
            if shown >= LIST_LIMIT:
                print(f"  … and {len(by_owner) - shown} more owners "
                      f"(use --json for the full list)")
                break
            names = [m.split(".", 1)[1] if "." in m else m for m in members]
            head = ", ".join(names[:8])
            more = f" … +{len(names) - 8}" if len(names) > 8 else ""
            print(f"  {owner} ({len(names)}): {head}{more}")
            shown += 1

    if compatible:
        print("\nSpelled with extra OPTIONAL arguments — SwiftUI's call site compiles "
              "verbatim.\nListed in full: the rule proves SOME overload accepts those "
              "labels, not what the\ncall means nor which overload wins "
              "(see `source_compatible` and CompileCorpus.swift).")
        for key in sorted(compatible):
            print(f"  {key}\n      <- {compatible[key]}")

    if deviations:
        accepted = set(baseline.get("labelDeviations", []))
        fresh = sorted(set(deviations) - accepted)
        print(f"\nARGUMENT-LABEL deviations ({len(deviations)}, {len(fresh)} new) — "
              f"same name and arity, different spelling.")
        print("A label difference is not a rename: SwiftUI source will not compile.")
        for key in (fresh or sorted(deviations))[:LIST_LIMIT]:
            mark = "NEW " if key in set(fresh) else "    "
            print(f"  {mark}SwiftUI {key}")
            for candidate in deviations[key][:2]:
                print(f"       TUI  {candidate}")
        if len(fresh or deviations) > LIST_LIMIT:
            print(f"  … and {len(fresh or deviations) - LIST_LIMIT} more")

    # A recorded deviation that no longer reproduces WARNS; it does not fail.
    # The asymmetry with `fixed` below is deliberate: a closed GAP is a claim
    # about TUI's own API and leaving it unrecorded is how the baseline goes
    # quietly out of date, whereas a label deviation tracks the SDK, which moves
    # under us — failing on one would turn every toolchain bump into a red build
    # with nothing for anyone to fix. Computed outside the `if deviations:`
    # block above because the interesting case is deviations going to zero.
    gone = sorted(set(baseline.get("labelDeviations", [])) - set(deviations))
    if gone:
        print(f"\nWARNING: {len(gone)} recorded label deviation(s) no longer "
              f"reproduce — run --accept to tidy the baseline. This does not "
              f"fail the check.")
        for key in gone[:LIST_LIMIT]:
            print(f"  ~ {key}")
        if len(gone) > LIST_LIMIT:
            print(f"  … and {len(gone) - LIST_LIMIT} more")

    if stale:
        print(f"\nSTALE map entries ({len(stale)}) — the map disagrees with reality:")
        for key, section, why in stale:
            print(f"  [{section}] {key}: {why}")

    if new:
        print(f"\n{len(new)} NEW gap(s) since the baseline:")
        for key in new[:LIST_LIMIT]:
            print(f"  + {key}")
        if len(new) > LIST_LIMIT:
            print(f"  … and {len(new) - LIST_LIMIT} more")
    if fixed:
        print(f"\n{len(fixed)} baseline gap(s) no longer missing "
              f"(run --accept to record):")
        for key in fixed[:LIST_LIMIT]:
            print(f"  - {key}")
        if len(fixed) > LIST_LIMIT:
            print(f"  … and {len(fixed) - LIST_LIMIT} more")
    return new, fixed


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true",
                        help="exit 1 if there are new gaps or stale map entries (CI)")
    parser.add_argument("--accept", action="store_true",
                        help="record the current gaps as the baseline")
    parser.add_argument("--stale", action="store_true",
                        help="only audit the curated map")
    parser.add_argument("--deprecated", action="store_true",
                        help="list SwiftUI's macOS deprecations that TUI still implements (a report)")
    parser.add_argument("--json", metavar="PATH", help="also write the full result as JSON")
    parser.add_argument("--work-dir", help="keep the symbol graphs here (they are large)")
    parser.add_argument("--target", default="arm64-apple-macosx26.0")
    # A `swift build` of its own builds with no job count and in the caller's
    # environment, so in a `.build` last built with other flags or another
    # environment it rebuilds every module, and the next build rebuilds them
    # back. Build first, then pass this, as with api_baseline.py.
    parser.add_argument("--skip-build", action="store_true",
                        help="use the modules already built instead of running `swift build`")
    args = parser.parse_args()

    sdk = sdk_path()
    work = args.work_dir or tempfile.mkdtemp(prefix="api-parity-")
    keep = bool(args.work_dir)
    try:
        swiftui_dir = os.path.join(work, "swiftui")
        tui_dir = os.path.join(work, "tui")

        extract(SWIFTUI_MODULES, swiftui_dir, [], sdk, args.target)
        tui_modules = sorted(library_modules())
        extract(tui_modules, tui_dir, tui_search_paths(build=not args.skip_build), sdk,
                args.target)

        swiftui = load_symbols(swiftui_dir, SWIFTUI_MODULES)
        tui, tui_defaults = load_symbols(
            tui_dir, tui_modules, collect_defaults=True, follow_aliases=True)
        if args.deprecated:
            hits = deprecated_hits(load_deprecated(swiftui_dir, SWIFTUI_MODULES), swiftui, tui,
                                   tui_defaults)
            deprecated_report(hits, declarations(tui_dir, tui_modules, {hit["tui"] for hit in hits}))
            if args.json:
                with open(args.json, "w") as handle:
                    json.dump({"toolchain": toolchain_version(), "deprecated": hits}, handle, indent=1)
            return 0
        compatible = source_compatible(swiftui, tui, tui_defaults)
        parity_map = load_map()

        stale = audit_map(swiftui, tui, parity_map)
        if args.stale:
            for key, section, why in stale:
                print(f"[{section}] {key}: {why}")
            print(f"{len(stale)} stale entries")
            return 1 if (stale and args.check) else 0

        gaps, explained = compare(swiftui, tui, parity_map, compatible)
        baseline = {}
        if os.path.exists(BASELINE_PATH):
            with open(BASELINE_PATH) as handle:
                baseline = json.load(handle)
        deviations = label_deviations(swiftui, tui, compatible, explained)
        new, fixed = report(
            swiftui, tui, gaps, explained, stale, deviations, baseline,
            compatible, tui_modules)
        new_deviations = sorted(
            set(deviations) - set(baseline.get("labelDeviations", [])))

        if args.json:
            with open(args.json, "w") as handle:
                json.dump({
                    "toolchain": toolchain_version(),
                    "counts": {"swiftui": len(swiftui), "tui": len(tui),
                               "gaps": len(gaps), "explained": len(explained)},
                    "gaps": sorted(gaps),
                    "labelDeviations": {k: v for k, v in sorted(deviations.items())},
                    "stale": [{"key": k, "section": s, "why": w} for k, s, w in stale],
                }, handle, indent=1)

        if args.accept:
            with open(BASELINE_PATH, "w") as handle:
                json.dump({
                    "comment": "Gaps accepted as known. Re-record with --accept "
                               "when one is closed or a new one is agreed.",
                    "toolchain": toolchain_version(),
                    "gaps": sorted(gaps),
                    "labelDeviations": sorted(deviations),
                }, handle, indent=1)
            print(f"\nbaseline recorded: {len(gaps)} gaps")
            return 0

        # `fixed` counts too. A closed gap left unrecorded is how the baseline
        # goes quietly out of date, and an out-of-date baseline is the one thing
        # that makes every other number here untrustworthy: `new` is measured
        # against it. The remedy is the same one command either way.
        if args.check and (new or fixed or stale or new_deviations):
            print("\nFAIL: the recorded baseline no longer describes reality.")
            print("Either implement the API, add it to parity-map.json with a "
                  "reason, or run --accept to record gaps you are accepting "
                  "and gaps you have closed.")
            recorded = baseline.get("toolchain")
            if recorded and recorded != toolchain_version():
                print("Note: the baseline was recorded against a DIFFERENT "
                      "toolchain, which is enough on its own to move these "
                      "numbers. Compare against a matching one before reading "
                      "the differences as real.")
            return 1
        return 0
    finally:
        if not keep:
            shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
