#!/usr/bin/env python3
"""validate-windows-targets.py: every library module meant to build on Windows has a Windows step that builds it.

The `windows` job in .github/workflows/ci.yml builds the package one `swift build --target X` step at a time, so that
each step can say for itself whether it binds (CLAUDE.md: a step stays `continue-on-error` until it has passed there).
"Build everything" is advisory, so a module that no `--target` step builds is held to nothing on Windows, and every new
module needs someone to remember to add a step: on 2026-11-20 three had none (TUIFilePanelImages, TUIJSONStyler,
TUIEnvironmentDocs; hunt TOOLS-15).

What it checks: every target of the manifest (`swift package dump-package`) that is a library module of `Sources/`
(not a test target, not one under `Tests/`, not an executable, not a C target, which has no Swift of its own and is
built by the modules that depend on it) and whose dependency closure leaves out `TUIApp`, the console layer, is built
by some `swift build --target` step of the `windows` job: it is that step's target or in that target's closure. A
step counts whether it binds or not: making one bind is the owner's call once it has passed (CLAUDE.md), and this
check is only that the step exists. `EXEMPT` names the modules left out on purpose, each with its reason.

Usage: Tools/validate-windows-targets.py [DUMP.json]  (reads `swift package dump-package` when no file is given)
       Tools/validate-windows-targets.py --self-test
Exit status: 0 when every such module has a step, 1 when one has none, 2 when the manifest or the workflow cannot be
read.
"""

import json
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WORKFLOW = os.path.join(ROOT, ".github", "workflows", "ci.yml")

# The console layer: a module that needs it is built on Windows by TUIApp's own steps, advisory until the port is
# seen green in CI, and its own step is added then.
CONSOLE_LAYER = "TUIApp"

EXEMPT = {
    # All of each is `#if canImport(AppKit)`: on Windows they compile to nothing.
    "TUIAppKit": "Apple-only (AppKit bridges); empty off Apple platforms",
    "TUIFilePanelsAppKit": "Apple-only (the Finder's icons); empty off Apple platforms",
    # A step of its own would build swift-syntax and the macro plugin on Windows, the slowest build there is; the
    # advisory "Build everything" builds it and TUIMacrosTests (passing in CI run 115 on both Windows jobs).
    "TUIMacros": "needs swift-syntax built on Windows; covered by the advisory whole-package build",
}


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


def windows_job(workflow):
    """The `windows` job's text: from its key to the next job's, at two spaces' indent."""
    found = re.search(r"^  windows:\n(.*?)(?=^  [A-Za-z_][\w-]*:\n|\Z)", workflow, re.S | re.M)
    return found.group(1) if found else None


def step_targets(job):
    """The targets the job's `swift build --target X` steps build (not commented out)."""
    lines = [line for line in job.splitlines() if not line.lstrip().startswith("#")]
    return set(re.findall(r"\bswift build --target (\w+)", "\n".join(lines)))


def missing(package, job, exempt=EXEMPT):
    """The library modules meant to build on Windows that no step of `job` builds, sorted."""
    targets = {target["name"]: target for target in package["targets"]}

    def names(dependencies):
        for dependency in dependencies:
            for kind in ("byName", "target"):
                if kind in dependency:
                    yield dependency[kind][0]

    direct = {name: set(names(target.get("dependencies", []))) & targets.keys() for name, target in targets.items()}

    def closure(name):
        seen, stack = set(), [name]
        while stack:
            for dependency in direct.get(stack.pop(), ()):
                if dependency not in seen:
                    seen.add(dependency)
                    stack.append(dependency)
        return seen

    def has_swift(target):
        folder = os.path.join(ROOT, target.get("path") or os.path.join("Sources", target["name"]))
        if not os.path.isdir(folder):
            return True  # a test's hand-written manifest: take its word
        return any(file.endswith(".swift") for _, _, files in os.walk(folder) for file in files)

    # Not through a step of the console layer's (TUIApp's, TUIScenes'): those are advisory for the console layer's
    # own reasons, so a module built only by one would answer to nothing of its own.
    built = set()
    for step in step_targets(job):
        if step != CONSOLE_LAYER and CONSOLE_LAYER not in closure(step):
            built |= closure(step) | {step}
    wanted = {
        name for name, target in targets.items()
        if target["type"] == "regular" and not (target.get("path") or "").startswith("Tests")
        and name != CONSOLE_LAYER and CONSOLE_LAYER not in closure(name) and name not in exempt and has_swift(target)
    }
    return sorted(wanted - built)


def self_test():
    def target(name, dependencies=(), kind="regular", path=None):
        entry = {"name": name, "type": kind, "dependencies": [{"byName": [d, None]} for d in dependencies]}
        if path:
            entry["path"] = path
        return entry

    package = {"targets": [
        target("Low"), target("Mid", ["Low"]), target("Leaf", ["Mid"]), target("Console", ["Low"]),
        target("Above", ["Console", "Under"]), target("Under"), target("Lone"), target("Mac"),
        target("LowTests", ["Low"], kind="test"), target("Support", path="Tests/Support"),
    ]}
    job = "\n".join([
        "    steps:",
        "      - name: \"Build Mid\"",
        "        run: swift build --target Mid",
        "      # run: swift build --target Lone",
        "      - name: \"Build Above\"",
        "        continue-on-error: true",
        "        run: swift build --target Above",
    ])
    global CONSOLE_LAYER
    saved, CONSOLE_LAYER = CONSOLE_LAYER, "Console"
    try:
        # Low through Mid's closure; Console and Above need the console layer, and Under is built only by Above's
        # step; tests and support are not modules; a commented-out step builds nothing.
        assert missing(package, job, exempt={"Mac": ""}) == ["Leaf", "Lone", "Under"], missing(package, job)
        assert missing(package, job, exempt={}) == ["Leaf", "Lone", "Mac", "Under"]
        more = job + "\n        run: swift build --target Leaf\n        run: swift build --target Under"
        assert missing(package, more, exempt={"Mac": ""}) == ["Lone"]
    finally:
        CONSOLE_LAYER = saved
    workflow = "jobs:\n  lint:\n    x\n  windows:\n" + job + "\n  wasm:\n    run: swift build --target Lone\n"
    assert step_targets(windows_job(workflow)) == {"Mid", "Above"}
    print("validate-windows-targets: self-test passed")
    return 0


def main(argv):
    if "--self-test" in argv:
        return self_test()
    try:
        with open(WORKFLOW, encoding="utf-8") as handle:
            job = windows_job(handle.read())
    except OSError as error:
        print(f"error: cannot read {WORKFLOW}: {error}", file=sys.stderr)
        return 2
    if job is None:
        print(f"error: no `windows` job in {WORKFLOW}", file=sys.stderr)
        return 2
    package = manifest(argv)
    unbuilt = missing(package, job)
    if unbuilt:
        for name in unbuilt:
            print(f"error: no step of the `windows` job in .github/workflows/ci.yml builds {name}: add a "
                  f"`swift build --target {name}` step (advisory, `continue-on-error: true`, until it has passed "
                  f"there), or name it in EXEMPT in Tools/validate-windows-targets.py with the reason")
        return 1
    print(f"Every library module meant to build on Windows has a Windows step ({len(EXEMPT)} exempt by name).")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
