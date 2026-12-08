#!/usr/bin/env python3
"""The terminals TUI knows only second hand, from a pinned ucs-detect checkout.

Two steps, so that CI needs no checkout:

    python3 -I Tools/TerminalProfiles/second_hand.py --import PATH
        reads PATH, a ucs-detect checkout at PINNED_COMMIT, and writes SNAPSHOT: the few facts
        per terminal this table uses, with the source's commit, date and licence.
    python3 -I Tools/TerminalProfiles/generate.py [--check]
        renders SNAPSHOT (and the probe records) into Swift; `--check` is what CI runs.

What is taken (Documentation/Terminals/Second-hand terminal sources.md, "The trust table";
owner ruling TERM-ONBOARD-1, 2026-12-06): ucs-detect's identification strings, rated
"Identifies", and its DECRQM, kitty keyboard, kitty graphics and Sixel answers, rated
"Informational" and so shown as observations. Nothing settles a capability, and nothing about
widths is read: its width results are DSR cursor reports, which say how far the terminal moved,
not what it painted, and no repair rests on another project's measurement.

A string names a terminal only if it is the terminal's own: not a generic `TERM`, seen in exactly
one of the source's runs (a `TERM` of `xterm-ghostty` in a run of libvterm or Zellij was inherited
from the terminal they ran in), and matching the terminal's name (Tecolot's XTVERSION is
SwiftTerm's, the library it is built on). Terminals TUI models, has measured, or that keep
sessions rather than paint them, are left out: TUI's own record wins there, always.
"""

import json
import os
import re
import subprocess
import sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
SNAPSHOT = os.path.join(ROOT, "Tools", "TerminalProfiles", "ucs-detect.json")
OUTPUT = os.path.join(
    ROOT, "Sources", "TUITerminalHost", "Rendering", "TerminalClient+SecondHandProfiles.generated.swift")

REPOSITORY = "https://github.com/jquast/ucs-detect"
PINNED_COMMIT = "954451e21c496bc17e5b97aeaa6b46285fb14a2a"
LICENCE = "MIT License, Copyright (c) 2020 Jeff Quast"

# Runs left out, by file stem, and why. TUI's own record names these terminals.
EXCLUDED = {
    "terminalapp": "modelled (Apple Terminal)",
    "iterm2": "modelled (iTerm2)",
    "ghostty": "modelled (Ghostty)",
    "warp": "modelled (Warp)",
    "gnometerminal": "modelled (GNOME Terminal)",
    "vscodeterminal": "modelled (xterm.js)",
    "terminalexe": "modelled (Windows Terminal)",
    "tmux": "modelled (tmux)",
    "screen": "a session keeper",
    "zellij": "a session keeper",
    "contour": "measured by TUI",
    "rio": "measured by TUI",
    "tabby": "measured by TUI",
    "wezterm": "measured by TUI",
}

# TERM values that name no one terminal.
GENERIC_TERMS = (
    "xterm", "xterm-256color", "xterm-color", "screen", "screen-256color", "tmux", "tmux-256color",
    "vt100", "vt220", "linux")

# The DEC private modes shown, as generate.py's probed profiles show them.
MODES = [
    (2004, "bracketed paste"), (2026, "synchronized output"), (2027, "grapheme clustering"),
    (2031, "colour-scheme reports"), (2048, "in-band resize"), (1004, "focus reports"),
]
STATES = {0: "not recognised", 1: "set", 2: "reset", 3: "permanently set", 4: "permanently reset"}


# MARK: - Reading a run's YAML

def scalar(text):
    """A YAML scalar as ucs-detect writes them: plain, 'single' or "double" quoted."""
    text = text.strip()
    if text.startswith("'") and text.endswith("'") and len(text) >= 2:
        return text[1:-1].replace("''", "'")
    if text.startswith('"') and text.endswith('"') and len(text) >= 2:
        return json.loads(text.replace("\\e", "\\u001b"))
    if text in ("true", "false"):
        return text == "true"
    if re.fullmatch(r"-?\d+", text):
        return int(text)
    return text


def read_run(path):
    """The fields this table uses from one run, by indentation; the rest of the file is skipped."""
    run = {"environment": {}, "modes": {}}
    section = subsection = mode = None
    with open(path, encoding="utf-8") as f:
        for line in f:
            stripped = line.rstrip("\n")
            if not stripped.strip() or stripped.lstrip().startswith("- "):
                continue
            indent = len(stripped) - len(stripped.lstrip(" "))
            key, _, value = stripped.strip().partition(":")
            if indent == 0:
                section, subsection = key, None
                if key in ("software_name", "software_version", "datetime"):
                    run[key] = scalar(value)
            elif indent == 2 and section == "environment":
                run["environment"][key] = scalar(value)
            elif indent == 2 and section == "terminal_results":
                subsection = key
                if key in ("software_method", "xtversion_raw", "kitty_graphics", "sixel"):
                    run[key] = scalar(value)
            elif indent == 4 and section == "terminal_results" and subsection == "kitty_keyboard":
                if key == "supported_flags":
                    run["kitty_keyboard_flags"] = scalar(value)
            elif indent == 4 and section == "terminal_results" and subsection == "modes":
                mode = int(key) if key.isdigit() else None
            elif indent == 6 and subsection == "modes" and mode is not None and key == "value":
                run["modes"][str(mode)] = scalar(value)
    return run


def import_checkout(path):
    head = subprocess.run(
        ["git", "-C", path, "rev-parse", "HEAD"], capture_output=True, text=True, check=True).stdout.strip()
    if head != PINNED_COMMIT:
        raise SystemExit(f"{path} is at {head}, not the pinned {PINNED_COMMIT}")
    date = subprocess.run(
        ["git", "-C", path, "log", "-1", "--format=%cs"], capture_output=True, text=True, check=True).stdout.strip()
    data = os.path.join(path, "data")
    runs = []
    for name in sorted(os.listdir(data)):
        if name.endswith(".yaml"):
            run = read_run(os.path.join(data, name))
            run["stem"] = name[: -len(".yaml")]
            runs.append(run)
    return {
        "source": {"repository": REPOSITORY, "commit": head, "date": date, "licence": LICENCE},
        "runs": runs,
    }


# MARK: - Deciding what names a terminal

def normalised(text):
    return re.sub(r"[^a-z0-9]", "", str(text).lower())


def names(candidate, software):
    """Whether `candidate` is the terminal's own name, or holds it, or is held by it."""
    a, b = normalised(candidate), normalised(software)
    return bool(a) and bool(b) and (a in b or b in a)


def version_prefix(reply):
    """XTVERSION's name part, with the separator that ends it (`foot(`, `Konsole `), or None."""
    match = re.match(r"^(.*?[ (])v?\d", reply or "")
    return match.group(1) if match and len(match.group(1)) >= 3 else None


def counts(runs):
    """How many runs carry each TERM, TERM_PROGRAM and XTVERSION prefix."""
    seen = {}
    for run in runs:
        env = run["environment"]
        for value in (
                ("TERM", env.get("TERM")), ("TERM_PROGRAM", env.get("TERM_PROGRAM")),
                ("XTVERSION", version_prefix(run.get("xtversion_raw")))):
            if value[1]:
                seen[value] = seen.get(value, 0) + 1
    return seen


def fingerprint(run, seen):
    """(termPrograms, termTypes, versionPrefixes): only what is this terminal's own."""
    env, software = run["environment"], run.get("software_name", "")

    def own(kind, value):
        return bool(value) and seen.get((kind, value)) == 1 and names(value, software)

    program = env.get("TERM_PROGRAM")
    term = env.get("TERM")
    prefix = version_prefix(run.get("xtversion_raw")) if run.get("software_method") == "XTVERSION" else None
    return (
        [program] if own("TERM_PROGRAM", program) else [],
        [term] if term not in GENERIC_TERMS and own("TERM", term) else [],
        [prefix] if own("XTVERSION", prefix) else [],
    )


def observations(run):
    out = [("found by", str(run.get("software_method") or "nothing"))]
    if run.get("xtversion_raw"):
        out.append(("XTVERSION", str(run["xtversion_raw"])))
    for number, what in MODES:
        value = run["modes"].get(str(number))
        out.append((f"DECRQM {number} ({what})", STATES.get(value, "not asked") if value is not None else "not asked"))
    flags = run.get("kitty_keyboard_flags")
    out.append(("kitty keyboard (CSI ? u)", f"flags {flags}" if flags is not None else "silent"))
    out.append(("kitty graphics (a=q)", "answered OK" if run.get("kitty_graphics") else "no"))
    out.append(("Sixel (DA1 parameter 4)", "yes" if run.get("sixel") else "no"))
    return out


def profiles(snapshot):
    """(stem, name, version, date, fingerprint, observations) for every run that names a terminal."""
    seen = counts(snapshot["runs"])
    out = []
    for run in snapshot["runs"]:
        stem = run["stem"]
        if stem.startswith("_") or stem in EXCLUDED:
            continue
        found = fingerprint(run, seen)
        if not any(found):
            continue
        date = str(run.get("datetime", ""))[:10] or None
        out.append((stem, str(run["software_name"]), str(run.get("software_version") or ""), date, found,
                    observations(run)))
    return out


# MARK: - Swift

def render(snapshot, swift_string, swift_list):
    source = snapshot["source"]
    entries = profiles(snapshot)
    body = []
    for stem, name, version, date, (programs, terms, prefixes), seen in entries:
        body += [
            "        profiles.append(Self(",
            f"            id: {swift_string(stem)}, name: {swift_string(name)}, program: .unidentified,",
            "            identification: .secondHand(",
            "                TerminalCapabilities.Record(",
            f"                    source: \"ucs-detect\", revision: {swift_string(source['commit'][:12])},",
            f"                    terminal: {swift_string(name)}, terminalVersion: {swift_string(version)},",
            f"                    date: {swift_string(date) if date else 'nil'})),",
            "            fingerprint: TerminalClient.Fingerprint(",
            f"                termPrograms: {swift_list(programs)}, termTypes: {swift_list(terms)},",
            f"                versionPrefixes: {swift_list(prefixes)}),",
            "            observations: [",
        ]
        body += [f"                .init({swift_string(q)}, {swift_string(a)})," for q, a in seen]
        body.append("            ]))")
    left_out = "".join(f"\n//  - {stem}: {why}" for stem, why in sorted(EXCLUDED.items()))
    return f"""//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalClient+SecondHandProfiles.generated.swift
//
//  Generated by Tools/TerminalProfiles/generate.py from
//  Tools/TerminalProfiles/ucs-detect.json, itself imported by second_hand.py
//  from ucs-detect ({source['repository']}) at commit
//  {source['commit']} ({source['date']}).
//  Its data is used under the {source['licence']}.
//  Do not edit by hand: change the generator, or re-import a newer pinned
//  commit, and run it again. Left out, as TUI's own record names them:{left_out}
//
//  Created by Wade Tregaskis
//  License: MIT

extension TerminalClient.Profile {{
    // See `Documentation/Terminals/Second-hand terminal sources.md`.
    /// The terminals TUI knows only from what other projects publish: each
    /// named by strings that are its own alone, and carrying what the source
    /// saw as observations, never as a capability or a width. None is
    /// measured, none has a model, and none is repaired.
    ///
    /// Built one append at a time: as one array literal, Swift 6.4 ran past
    /// CI's type-check budget on it (`-solver-scope-threshold=1500`).
    package static let secondHand: [Self] = {{
        var profiles: [Self] = []
{chr(10).join(body)}
        return profiles
    }}()
}}
"""


def load_snapshot():
    with open(SNAPSHOT, encoding="utf-8") as f:
        return json.load(f)


def main():
    if len(sys.argv) == 3 and sys.argv[1] == "--import":
        snapshot = import_checkout(sys.argv[2])
        with open(SNAPSHOT, "w", encoding="utf-8") as f:
            json.dump(snapshot, f, indent=1, sort_keys=True, ensure_ascii=False)
            f.write("\n")
        print(f"wrote {len(snapshot['runs'])} runs to {os.path.relpath(SNAPSHOT, ROOT)}")
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main())
