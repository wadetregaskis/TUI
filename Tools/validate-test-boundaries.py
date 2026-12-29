#!/usr/bin/env python3
"""validate-test-boundaries.py: each test target stays within its layer, and support code within its guard.

TUI's tests are split into a target a module (see Package.swift): each links only the modules its tests need, so an
edit to a module rebuilds only the tests that can see it. In seconds, before any build, this checks that:

- every import of a TUI module in a test or support target is one of the target's own `dependencies:`. So a stray
  `import TUI` (the umbrella) in a module's test fails here. The rule and its reading of an import are
  validate-target-imports.py's, which holds every target to it, sources included;
- the low modules' own unit tests (`LOW`) depend on their module and what it depends on, and on nothing above, whatever
  Package.swift says: otherwise adding the dependency beside the import would pass both;
- every folder of tests is a target, or its tests are never run;
- every file of a support target (Tests/*TestSupport), a plain target, is wrapped in its guard. `swift build -c release`
  builds that target without testability, so a file outside the guard builds in debug and fails CI's release builds
  (Package.swift says why).

Run through validate-test-boundaries.sh, the name CI and the documentation have for it.

Usage: Tools/validate-test-boundaries.sh [DUMP.json]  (reads `swift package dump-package` when no file is given)
       Tools/validate-test-boundaries.sh --self-test
Exit status: 0 when all of it holds, 1 when something doesn't, 2 when the manifest cannot be read.
"""

import glob
import importlib.util
import os
import sys
import tempfile

from package_manifest import dump_package

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

_SPEC = importlib.util.spec_from_file_location(
    "validate_target_imports", os.path.join(ROOT, "Tools", "validate-target-imports.py"))
target_imports = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(target_imports)

# What each low module's tests may depend on: the module, what it depends on, and what every test may have.
# TUITestProcess pins the process's colour depth, and holds the folder the tests' files go in. TUIWidthCorpus is data
# with no dependencies. A copy of the library targets' `dependencies:` in Package.swift, to be edited with them.
LOW = {
    "TUICoreTests": {"TUICore", "TUITestProcess", "TUIWidthCorpus"},
    "TUIStylingTests": {"TUIStyling", "TUITestProcess"},
    "TUIViewTests": {"TUIView", "TUICore", "TUIStyling", "TUITestProcess"},
    "TUIImageTests": {"TUIImage", "TUIStyling", "TUITestProcess"},
}

GUARD = "#if TUI_TEST_SUPPORT && canImport(Testing)"
# C, with no testability to lack.
UNGUARDED = {"CTestSupport"}


def outside_layer(package):
    """What each low module's test target depends on beyond `LOW`: (target, module), sorted."""
    targets = {target["name"]: target for target in package["targets"]}
    return sorted((name, module) for name, allowed in LOW.items() if name in targets
                  for module in set(target_imports.names(targets[name].get("dependencies", []))) - allowed)


def folders(root, *patterns):
    """The names of the folders of Tests/ that match, sorted."""
    return sorted({os.path.basename(path) for pattern in patterns
                   for path in glob.glob(os.path.join(root, "Tests", pattern)) if os.path.isdir(path)})


def unlisted(package, root):
    """The folders of tests and support code that are no target of the package."""
    targets = {target["name"] for target in package["targets"]}
    return [name for name in folders(root, "*Tests", "*TestSupport") if name not in targets]


def is_guarded(text):
    """Whether the guard opens the file's code, after its header comment and the comment above the guard, and the
    file's last line is its `#endif`."""
    lines = [line.rstrip() for line in text.splitlines() if line.strip()]
    first = next((line for line in lines if not line.lstrip().startswith("//")), None)
    return first == GUARD and lines[-1] == "#endif"


def unguarded(root):
    """The support files that aren't wrapped in their guard, but for a snapshot's (`__Snapshots__`), which no target
    compiles."""
    found = []
    for name in folders(root, "*TestSupport"):
        if name in UNGUARDED:
            continue
        for base, inside, files in os.walk(os.path.join(root, "Tests", name)):
            inside[:] = sorted(folder for folder in inside if not folder.startswith("__"))
            for file in sorted(files):
                path = os.path.join(base, file)
                if file.endswith(".swift") and not file.startswith("__"):
                    with open(path, encoding="utf-8") as handle:
                        if not is_guarded(handle.read()):
                            found.append(os.path.relpath(path, root))
    return found


def problems(package, root):
    """What breaks a rule, a message each."""
    out = []
    for path, number, name, module in target_imports.undeclared(package, root):
        if path.split(os.sep)[0] == "Tests":
            out.append(f"{path}:{number} imports '{module}', which {name} does not depend on. Move this test to the "
                       "target of the highest module it needs (CONTRIBUTING.md says which), or drop the import.")
    for name, module in outside_layer(package):
        out.append(f"Package.swift gives {name} the dependency '{module}', which is outside its layer: it tests its "
                   "own module and what that depends on (LOW, in Tools/validate-test-boundaries.py).")
    for name in unlisted(package, root):
        out.append(f"Tests/{name} is no target of Package.swift, so nothing in it is built or run.")
    for path in unguarded(root):
        out.append(f"{path} is not wrapped in '{GUARD}' ... '#endif'. A release build compiles a support target "
                   "without testability. Copy the guard, and the comment above it, from another file there.")
    return out


def self_test():
    def target(name, dependencies=(), kind="test"):
        return {"name": name, "type": kind, "dependencies": [{"byName": [d, None]} for d in dependencies]}

    guarded = f"//  A header.\n\n// Why the guard.\n{GUARD}\nimport Testing\n#endif\n\n"
    fine = {
        "Sources/TUI/TUI.swift": "",
        "Tests/TUICoreTests/A.swift": "@testable import TUICore\nimport Testing\n",
        "Tests/TUIListsTests/A.swift": "import TUILists\n",
        "Tests/AppTestSupport/A.swift": guarded,
        "Tests/AppTestSupport/__Snapshots__/A.swift": "let unguarded = 1\n",
        "Tests/CTestSupport/include/a.h": "",
    }
    package = {"targets": [
        target("TUI", kind="regular"), target("TUICore", kind="regular"), target("TUILists", kind="regular"),
        target("TUICoreTests", ["TUICore", "TUITestProcess"]), target("TUIListsTests", ["TUILists"]),
        target("AppTestSupport", ["TUI"], kind="regular"), target("CTestSupport", kind="regular"),
    ]}

    def found(changed=None, manifest=package):
        with tempfile.TemporaryDirectory() as root:
            for path, text in {**fine, **(changed or {})}.items():
                os.makedirs(os.path.dirname(os.path.join(root, path)), exist_ok=True)
                with open(os.path.join(root, path), "w", encoding="utf-8") as handle:
                    handle.write(text)
            return problems(manifest, root)

    def one(said, *arguments):
        got = found(*arguments)
        assert len(got) == 1 and said in got[0], got

    assert found() == [], found()
    one("Tests/TUIListsTests/A.swift:2 imports 'TUI'",
        {"Tests/TUIListsTests/A.swift": "import TUILists\n@preconcurrency import TUI\n"})
    # Declared beside its import, a module above the layer is still above it.
    reaching = [target("TUICoreTests", ["TUICore", "TUILists"]) if t["name"] == "TUICoreTests" else t
                for t in package["targets"]]
    one("gives TUICoreTests the dependency 'TUILists'",
        {"Tests/TUICoreTests/A.swift": "import TUICore\nimport TUILists\n"}, {"targets": reaching})
    one("Tests/NewTests is no target", {"Tests/NewTests/A.swift": "import Testing\n"})
    support = "Tests/AppTestSupport/A.swift"
    for broken in (
        guarded.replace(GUARD, "#if DEBUG"),
        guarded.replace("#endif\n", ""),
        "import Foundation\n" + guarded,
        guarded + "let after = 1\n",
        "",
    ):
        one(support + " is not wrapped", {support: broken})
    print("validate-test-boundaries: self-test passed")
    return 0


def main(argv):
    if "--self-test" in argv:
        return self_test()
    found = problems(dump_package(argv), ROOT)
    for problem in found:
        print("✘ " + problem)
    if found:
        print(f"\n✘ {len(found)} test-boundary violation(s).")
        return 1
    print("✓ Test module boundaries intact: every test target imports only what it depends on, and every "
          "support-target file is guarded.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
