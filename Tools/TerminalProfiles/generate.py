#!/usr/bin/env python3
"""Regenerates Sources/TUITerminalHost/Rendering/TerminalClient+ProbedProfiles.generated.swift:
the terminals TUI has measured with its core probe set but has no model of, each named by its
first-hand fingerprint and carrying what its probes saw. And, through second_hand.py,
TerminalClient+SecondHandProfiles.generated.swift: the terminals known only from ucs-detect's
published runs, from the snapshot Tools/TerminalProfiles/ucs-detect.json.

Input: the probe records in Tools/TerminalProbes/data/ (`<terminal>-<version>-<kind>.json`,
written by identity_probe.py, decrqm_probe.py, sync_probe.py, osc_colour_probe.py,
hyperlink_probe.py and title_probe.py). Only the standard library; run it with `-I`, as it
reads files.

What goes in, and what does not (owner ruling TERM-ONBOARD-1, 2026-12-06): every profile's
`program` is `.unidentified`, so naming one of these terminals switches no repair on. Their
cursor-advance records are not read: a DSR cursor report says how far the terminal advanced,
not what it painted, and no width repair rests on one. What a probe could ask, TUI asks the
terminal in front of it at run time, so the answers here are observations to show, not
capabilities to settle.

Usage (from the repository root):
    python3 -I Tools/TerminalProfiles/generate.py           # writes both Swift tables
    python3 -I Tools/TerminalProfiles/generate.py --check   # exits 1 if either is stale
"""

import json
import os
import sys

# `-I` leaves this directory off the path; second_hand.py is this tool's own.
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import second_hand  # noqa: E402
from second_hand import GENERIC_TERMS  # noqa: E402

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
DATA = os.path.join(ROOT, "Tools", "TerminalProbes", "data")
OUTPUT = os.path.join(
    ROOT, "Sources", "TUITerminalHost", "Rendering", "TerminalClient+ProbedProfiles.generated.swift")

# (id, display name, record stem). A terminal is added here once its core records are in data/.
PROBED = [
    ("contour", "Contour", "contour-0.8.0.9335"),
    ("rio", "Rio", "rio-0.5.32"),
    ("tabby", "Tabby", "tabby-1.0.238"),
    ("wezterm", "WezTerm", "wezterm-20240203-110809-5046fc22"),
]

# Variables a terminal sets in its children that name it; read from its identity record's stamp.
OWN_VARIABLES = ("WEZTERM_PANE", "KITTY_WINDOW_ID", "ALACRITTY_WINDOW_ID", "KONSOLE_VERSION")

# The DEC private modes worth showing: the ones TUI sets or asks about.
MODES = [
    (2004, "bracketed paste"), (2026, "synchronized output"), (2027, "grapheme clustering"),
    (2031, "colour-scheme reports"), (2048, "in-band resize"), (1004, "focus reports"),
    (1006, "SGR mouse"), (1016, "SGR pixel mouse"), (1049, "alternate screen"),
]


def load(stem, kind):
    with open(os.path.join(DATA, f"{stem}-{kind}.json"), encoding="utf-8") as f:
        return json.load(f)


def raw(answer):
    """A reply as the exchange saw it, or None for silence."""
    return answer["raw"] or None


def version_text(answer):
    """XTVERSION's text after `>|`, or None."""
    reply = raw(answer)
    if not reply or ">|" not in reply:
        return None
    text = reply.split(">|", 1)[1]
    for terminator in ("\x1b\\", "\x07"):
        if text.endswith(terminator):
            text = text[: -len(terminator)]
    return text


def visible(text):
    """`text` with ESC spelled out, for a person reading an observation."""
    return text.replace("\x1b", "ESC")


def colour_reply(replies):
    """An OSC 10/11 reply as `#rrggbb`, or `silent`."""
    if not replies or replies[0] is None or replies[0].get("rgb8") is None:
        return "silent"
    return "#%02x%02x%02x" % tuple(replies[0]["rgb8"])


def observations(stem, identity):
    """Every query the core probe set asked, and the answer, in a fixed order."""
    out = []
    answers = identity["answers"]
    out.append(("XTVERSION", visible(version_text(answers["XTVERSION"]) or "silent")))
    for key in ("DA1", "DA2"):
        out.append((key, visible(raw(answers[key]) or "silent")))
    da3 = raw(answers["DA3"])  # DCS `!|` unit id ST: the id alone
    out.append(("DA3", da3.split("!|", 1)[1].rstrip("\x1b\\") if da3 and "!|" in da3 else "silent"))
    modes = load(stem, "modes")
    for number, what in MODES:
        entry = modes["modes"].get(str(number))
        out.append((f"DECRQM {number} ({what})", entry["state"] if entry else "not asked"))
    kitty = modes.get("other", {}).get("kitty_keyboard") or ""
    out.append(("kitty keyboard (CSI ? u)", visible(kitty) if kitty else "silent"))
    sync = load(stem, "sync")
    out.append(("mode 2026 set and reset", "nothing printed" if sync["leak"]["clean"] else "printed"))
    colours = load(stem, "colours")
    table = colours["summary"]["table"]
    pair = table["pair/ST/6n"]["replies"]
    out.append(("OSC 10 (foreground)", colour_reply(pair[:1])))
    out.append(("OSC 11 (background)", colour_reply(pair[1:2])))
    summary = colours["summary"]
    out.append(("OSC 4 (palette)", f"{summary['osc4_answered_exchanges']} of {summary['osc4_exchanges']} answered"))
    scheme = table["csi?996n/-/5n"]["replies"]
    scheme_raw = scheme[0].get("raw") if scheme and scheme[0] else None
    out.append(("CSI ? 996 n (colour scheme)", visible(scheme_raw) if scheme_raw else "silent"))
    printed = "printed" if colours["printing_events"] else "nothing printed"
    out.append(("colour queries", printed))
    links = load(stem, "hyperlinks")
    swallowed = all(
        row.get("swallowed", False)
        for screen in links["measurements"].values()
        for name, row in screen.items()
        if name != "control")
    out.append(("OSC 8 (hyperlinks)", "swallowed on both screens; honoured unmeasured" if swallowed else "printed"))
    title = load(stem, "title")
    leaks = all(row.get("swallowed", False) for screen in title["leaks"].values() for row in screen.values())
    verdict = title["verdict"]
    if verdict.get("reports_title"):
        stack = "keeps the stack" if verdict.get("keeps_stack") else "no stack"
        title_answer = f"reports its title; {stack}"
    else:
        title_answer = "reports no title"
    out.append(("window title (OSC 2, XTWINOPS 21-23)", title_answer + ("" if leaks else "; printed")))
    return out


def fingerprint(identity):
    env = identity["stamp"]["env"]
    answers = identity["answers"]
    programs = [env["TERM_PROGRAM"]] if env.get("TERM_PROGRAM") else []
    term = env.get("TERM")
    terms = [term] if term and term not in GENERIC_TERMS else []
    variables = [name for name in OWN_VARIABLES if env.get(name)]
    version = version_text(answers["XTVERSION"])
    prefixes = [version.split(" ")[0] + " "] if version and " " in version else ([version] if version else [])
    da1, da2 = raw(answers["DA1"]), raw(answers["DA2"])
    pairs = [(da1, da2)] if da1 and da2 else []
    return programs, terms, variables, prefixes, pairs


def swift_string(text):
    out = []
    for ch in text:
        if ch == "\\":
            out.append("\\\\")
        elif ch == '"':
            out.append('\\"')
        elif ord(ch) < 0x20 or ord(ch) == 0x7F:
            out.append("\\u{%X}" % ord(ch))
        else:
            out.append(ch)
    return '"' + "".join(out) + '"'


def swift_list(values):
    return "[" + ", ".join(swift_string(v) for v in values) + "]"


def profile(identifier, name, stem):
    identity = load(stem, "identity")
    version = stem[len(identifier) + 1:]
    date = identity["stamp"]["measured"][:10]
    programs, terms, variables, prefixes, pairs = fingerprint(identity)
    lines = [
        "        profiles.append(Self(",
        f"            id: {swift_string(identifier)}, name: {swift_string(name)}, program: .unidentified,",
        "            identification: .measured(",
        "                TerminalCapabilities.Record(",
        f"                    source: \"Tools/TerminalProbes core probe set\", terminal: {swift_string(name)},",
        f"                    terminalVersion: {swift_string(version)}, date: {swift_string(date)})),",
        "            fingerprint: TerminalClient.Fingerprint(",
        f"                termPrograms: {swift_list(programs)}, termTypes: {swift_list(terms)},",
        f"                variables: {swift_list(variables)}, versionPrefixes: {swift_list(prefixes)},",
        "                deviceAttributes: [",
    ]
    for da1, da2 in pairs:
        lines.append(
            f"                    .init(primary: {swift_string(da1)}, secondary: {swift_string(da2)}),")
    lines.append("                ]),")
    lines.append("            observations: [")
    for query, answer in observations(stem, identity):
        lines.append(f"                .init({swift_string(query)}, {swift_string(answer)}),")
    lines.append("            ]))")
    return "\n".join(lines)


def render():
    sources = "".join(f"\n//  - {stem}" for _, _, stem in PROBED)
    body = "\n".join(profile(*entry) for entry in PROBED)
    return f"""//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalClient+ProbedProfiles.generated.swift
//
//  Generated by Tools/TerminalProfiles/generate.py from the probe records in
//  Tools/TerminalProbes/data/. Do not edit by hand: change the records or the
//  generator, and run it again. Records:{sources}
//
//  Created by Wade Tregaskis
//  License: MIT

extension TerminalClient.Profile {{
    /// The terminals TUI has measured with its core probe set but has no model
    /// of: each named by what it answered, and repaired nowhere, as its
    /// ``program`` is ``TerminalClient/Program/unidentified``
    /// (`Documentation/Terminals/Terminal compatibility survey.md`, "Measured,
    /// not modelled").
    ///
    /// Built one append at a time, as the second-hand table is, so neither
    /// table is one array literal for the type checker to solve whole.
    package static let probed: [Self] = {{
        var profiles: [Self] = []
{body}
        return profiles
    }}()
}}
"""


def outputs():
    """Each generated file, and what it should hold."""
    return [
        (OUTPUT, render()),
        (second_hand.OUTPUT, second_hand.render(second_hand.load_snapshot(), swift_string, swift_list)),
    ]


def main():
    if "--check" in sys.argv[1:]:
        stale = False
        for path, text in outputs():
            with open(path, encoding="utf-8") as f:
                if f.read() != text:
                    print(f"stale: {os.path.relpath(path, ROOT)}; run Tools/TerminalProfiles/generate.py")
                    stale = True
        if not stale:
            print("up to date")
        return 1 if stale else 0
    for path, text in outputs():
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)
        print(f"wrote {os.path.relpath(path, ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
