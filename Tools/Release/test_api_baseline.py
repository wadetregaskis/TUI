#!/usr/bin/env python3
"""
Tests for api_baseline.py's reading of symbol graphs: hand-written graphs, no build, no toolchain.

    python3 -m unittest discover -s Tools/Release -p test_api_baseline.py
"""

import contextlib
import importlib.util
import io
import json
import os
import tempfile
import unittest

_HERE = os.path.dirname(os.path.abspath(__file__))
_SPEC = importlib.util.spec_from_file_location("api_baseline", os.path.join(_HERE, "api_baseline.py"))
baseline = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(baseline)


def symbol(precise, path, declaration, access="public", availability=None):
    entry = {
        "identifier": {"precise": precise, "interfaceLanguage": "swift"},
        "names": {"title": path[-1]},
        "pathComponents": path,
        "declarationFragments": [{"kind": "text", "spelling": declaration}],
        "accessLevel": access,
    }
    if availability:
        entry["availability"] = availability
    return entry


def relation(kind, source, target, fallback=None, constraints=None):
    entry = {"kind": kind, "source": source, "target": target}
    if fallback:
        entry["targetFallback"] = fallback
    if constraints:
        entry["swiftConstraints"] = constraints
    return entry


# A module's own graph: a public struct with a stdlib conformance, an internal
# one, a public protocol it conforms to, an internal protocol it conforms to,
# a conditional conformance, a subclass, and a method with an `@available`.
MODULE = {
    "module": {"name": "TUIX"},
    "symbols": [
        symbol("s:4TUIX5ColorV", ["Color"], "struct Color"),
        symbol("s:4TUIX6HiddenV", ["Hidden"], "struct Hidden", access="internal"),
        symbol("s:4TUIX8CyclableP", ["Cyclable"], "protocol Cyclable"),
        symbol("s:4TUIX7PrivateP", ["Private"], "protocol Private", access="internal"),
        symbol("s:4TUIX3BoxV", ["Box"], "struct Box<Value>"),
        symbol("s:4TUIX4BaseC", ["Base"], "class Base"),
        symbol("s:4TUIX3SubC", ["Sub"], "class Sub"),
        symbol("s:4TUIX5ColorV4fadeyyF", ["Color", "fade()"], "func fade()",
               availability=[{"domain": "macOS", "introduced": {"major": 26, "minor": 0}}]),
    ],
    "relationships": [
        relation("conformsTo", "s:4TUIX5ColorV", "s:SH", "Swift.Hashable"),
        relation("conformsTo", "s:4TUIX5ColorV", "s:s8CopyableP", "Swift.Copyable"),
        relation("conformsTo", "s:4TUIX5ColorV", "s:4TUIX8CyclableP"),
        relation("conformsTo", "s:4TUIX5ColorV", "s:4TUIX7PrivateP"),
        relation("conformsTo", "s:4TUIX6HiddenV", "s:s8SendableP", "Swift.Sendable"),
        relation("conformsTo", "s:4TUIX3BoxV", "s:s8SendableP", "Swift.Sendable",
                 [{"kind": "conformance", "lhs": "Value", "rhs": "Sendable"}]),
        relation("inheritsFrom", "s:4TUIX3SubC", "s:4TUIX4BaseC"),
        relation("memberOf", "s:4TUIX5ColorV4fadeyyF", "s:4TUIX5ColorV"),
    ],
}

# The module's extensions of the standard library's `Int`: a member, and a
# conformance to the module's own protocol.
EXTENSIONS = {
    "module": {"name": "TUIX"},
    "symbols": [symbol("s:Si4TUIXE5cycleSiyF", ["Int", "cycle()"], "func cycle() -> Int")],
    "relationships": [
        relation("memberOf", "s:Si4TUIXE5cycleSiyF", "s:Si", "Swift.Int"),
        relation("conformsTo", "s:Si", "s:4TUIX8CyclableP"),
        # Int's own, which the graph repeats: not this module's to record.
        relation("conformsTo", "s:Si", "s:SQ", "Swift.Equatable"),
    ],
}


def lines_of(module=MODULE, extensions=EXTENSIONS):
    with tempfile.TemporaryDirectory() as directory:
        for name, graph in (("TUIX.symbols.json", module), ("TUIX@Swift.symbols.json", extensions)):
            with open(os.path.join(directory, name), "w") as handle:
                json.dump(graph, handle)
        return baseline.module_lines(baseline.Graphs(directory), "TUIX")


class RelationshipTests(unittest.TestCase):
    def test_each_public_relationship_is_a_line(self):
        lines = lines_of()
        for line in [
            "Color | conforms to Swift.Hashable",
            "Color | conforms to Cyclable",
            "Box | conforms to Swift.Sendable [where Value : Sendable]",
            "Sub | inherits from Base",
            "Int | conforms to Cyclable",
        ]:
            self.assertIn(line, lines)

    def test_a_relationship_to_or_of_what_is_not_public_is_not(self):
        lines = lines_of()
        self.assertFalse([line for line in lines if "Private" in line or line.startswith("Hidden")], lines)

    def test_an_implied_conformance_is_not_a_line(self):
        self.assertNotIn("Color | conforms to Swift.Copyable", lines_of())

    def test_an_extended_type_s_own_conformances_are_not_the_module_s(self):
        self.assertNotIn("Int | conforms to Swift.Equatable", lines_of())

    def test_an_introduction_is_on_the_declaration_s_line(self):
        self.assertIn("Color.fade() | func fade() [introduced: macOS 26.0]", lines_of())

    def test_a_removed_conformance_is_a_minus_line(self):
        recorded = lines_of()
        removed = dict(MODULE, relationships=[
            r for r in MODULE["relationships"] if r.get("targetFallback") != "Swift.Hashable"])
        current = lines_of(module=removed)
        with tempfile.TemporaryDirectory() as directory:
            with open(os.path.join(directory, "TUIX.txt"), "w") as handle:
                handle.write("\n".join(["# stamp; target."] + recorded) + "\n")
            saved, baseline.BASELINE_DIR = baseline.BASELINE_DIR, directory
            output = io.StringIO()
            try:
                with contextlib.redirect_stdout(output):
                    differs = baseline.check({"TUIX": current}, "stamp", "target")
            finally:
                baseline.BASELINE_DIR = saved
        self.assertTrue(differs)
        self.assertIn("- TUIX: Color | conforms to Swift.Hashable", output.getvalue().splitlines())

    def test_a_raised_introduction_is_a_change(self):
        raised = json.loads(json.dumps(MODULE))
        raised["symbols"][-1]["availability"][0]["introduced"] = {"major": 27, "minor": 0}
        self.assertNotEqual(lines_of(), lines_of(module=raised))


if __name__ == "__main__":
    unittest.main()
