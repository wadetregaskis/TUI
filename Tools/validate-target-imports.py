#!/usr/bin/env python3
"""validate-target-imports.py: every import of one of this package's own modules is a DIRECT dependency.

Two build-system faults make an undeclared import dangerous:
- macOS's native build with Swift 6.2 puts every module in one directory, so a target builds there even when it
  imports a module it does not depend on at all. Swift 6.4's links and the WebAssembly build do not: on 2026-11-10
  `TUIImage` imported `TUICore` without depending on it, the 6.2 gates passed, and then the 6.4 link of
  `TUIImageTests` lacked TUICore's symbols and the WebAssembly build could not find TUICore's own dependency
  (`CWASIStack`).
- SwiftPM's native build reruns a module's compile only when the swiftmodules of its DECLARED dependencies change,
  not those of the modules it reaches through another's `@_exported import`. TUIEffects imported TUIView while
  depending only on TUIFoundation, which re-exports it: when a change to TUIView left TUIFoundation's swiftmodule
  byte-identical, TUIEffects was not recompiled, and the link failed (`AnimationStore.isAnimating(at:nowNanos:)`
  undefined in TUIEffects and TUINavigation; `KeyEvent.normalizingLegacyShiftedFunctionKeys()` in TUIApp), or,
  with no link error at all, Example and Stress ran stale code (measured 2026-12-13, BUILD-P6).

So a dependency reached through another is not enough: the target must list the module itself. This finds every
miss in seconds, from the manifest, before any build.

What it checks: for every target, each `import M` in its Swift sources (any attributes or access level,
`@_exported`, `@testable`, `@_spi(...)`, `import struct M.T`, inside `#if` or not) where M is a target of this
package must be M itself or one of the target's own `dependencies:` (by name or `.target`). A platform condition
counts as a dependency, so an import that needs the condition is accepted; keep the condition the import's. Modules
from other packages and the SDK are not this check's business. `validate-test-boundaries.sh` is a further rule for
the per-module test targets, and runs beside this.

Usage: Tools/validate-target-imports.py [DUMP.json]  (reads `swift package dump-package` when no file is given)
       Tools/validate-target-imports.py --self-test
Exit status: 0 when every import is declared, 1 when one is not, 2 when the manifest cannot be read.
"""

import json
import os
import re
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

IMPORT = re.compile(
    r"^\s*(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:public|package|internal|fileprivate|private)\s+)?"
    r"import\s+(?:(?:struct|class|enum|protocol|typealias|func|var|let)\s+)?([A-Za-z_][A-Za-z0-9_]*)"
)


def manifest(argv):
    if argv:
        with open(argv[0]) as handle:
            return json.load(handle)
    swift = os.environ.get("SWIFT", "swift").split()
    result = subprocess.run(swift + ["package", "dump-package"], capture_output=True, text=True, cwd=ROOT)
    if result.returncode != 0:
        print(result.stderr, file=sys.stderr)
        sys.exit(2)
    return json.loads(result.stdout)


def names(dependencies):
    """The package-local names a target's `dependencies:` lists (by name or `.target`; not `.product`)."""
    for dependency in dependencies:
        for kind in ("byName", "target"):
            if kind in dependency:
                yield dependency[kind][0]


def undeclared(package, root):
    """Every import of a package module its target does not list directly: (path, line, target, module), sorted."""
    targets = {target["name"]: target for target in package["targets"]}
    found = []
    for name, target in sorted(targets.items()):
        if target["type"] in ("system", "binary", "plugin"):
            continue
        folder = target.get("path") or os.path.join("Tests" if target["type"] == "test" else "Sources", name)
        directory = os.path.join(root, folder)
        if not os.path.isdir(directory):
            continue
        allowed = (set(names(target.get("dependencies", []))) & targets.keys()) | {name}
        for base, _, files in sorted(os.walk(directory)):
            for file in sorted(files):
                if not file.endswith(".swift"):
                    continue
                path = os.path.join(base, file)
                with open(path, encoding="utf-8") as handle:
                    for number, line in enumerate(handle, 1):
                        match = IMPORT.match(line)
                        if match and match.group(1) in targets and match.group(1) not in allowed:
                            found.append((os.path.relpath(path, root), number, name, match.group(1)))
    return found


def self_test():
    def target(name, dependencies=(), kind="regular"):
        return {"name": name, "type": kind, "dependencies": [{"byName": [d, None]} for d in dependencies]}

    sources = {
        # Low reaches Base only through Mid's re-export: the case this check exists for.
        "Sources/Base/Base.swift": "public struct Base {}\n",
        "Sources/Mid/Exports.swift": "@_exported import Base\n",
        "Sources/Low/A.swift": "import Mid\nimport Base\n",
        "Sources/Low/B.swift": "#if os(Linux)\n    @_spi(Internal) public import Base\n#endif\nimport Foundation\n",
        "Sources/Low/C.swift": "import struct Base.Base\n// import Base\nimport Low\n",
        "Sources/Fine/Fine.swift": "@preconcurrency internal import Mid\nimport Base\n",
        "Tests/LowTests/T.swift": "@testable import Low\n@testable import Base\nimport Testing\n",
    }
    package = {"targets": [
        target("Base"), target("Mid", ["Base"]), target("Low", ["Mid"]), target("LowTests", ["Low"], kind="test"),
        {"name": "Fine", "type": "regular",
         "dependencies": [{"byName": ["Mid", None]}, {"target": ["Base", {"platformNames": ["linux"]}]}]},
    ]}
    with tempfile.TemporaryDirectory() as root:
        for path, text in sources.items():
            os.makedirs(os.path.dirname(os.path.join(root, path)), exist_ok=True)
            with open(os.path.join(root, path), "w", encoding="utf-8") as handle:
                handle.write(text)
        got = [(path, line, module) for path, line, _, module in undeclared(package, root)]
    want = [
        ("Sources/Low/A.swift", 2, "Base"), ("Sources/Low/B.swift", 2, "Base"), ("Sources/Low/C.swift", 1, "Base"),
        ("Tests/LowTests/T.swift", 2, "Base"),
    ]
    assert got == want, got
    print("validate-target-imports: self-test passed")
    return 0


def main(argv):
    if "--self-test" in argv:
        return self_test()
    package = manifest(argv)
    found = undeclared(package, ROOT)
    for path, number, name, module in found:
        print(f"✘ {path}:{number} imports {module}, which {name} does not list among its dependencies. Add it to "
              f"{name}'s dependencies in Package.swift (reaching it through another module's re-export is not "
              f"enough), or drop the import.")
    if found:
        pairs = sorted({(name, module) for _, _, name, module in found})
        print(f"\n✘ {len(found)} import(s) of a package module not declared directly, in {len(pairs)} "
              f"target/module pair(s):")
        for name in sorted({name for name, _ in pairs}):
            print(f"  {name}: {', '.join(module for target, module in pairs if target == name)}")
        return 1
    print(f"✓ Every import of this package's modules is a direct dependency ({len(package['targets'])} targets).")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
