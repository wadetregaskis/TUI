"""package_manifest.py: TUI's own Package.swift, evaluated, for the validators that read it."""

import importlib.util
import json
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def swift_command():
    """The `swift` to run, as words: `$SWIFT` when it is set, split as parallel_test.py splits it.

    With `str.split`, a quoted path with a space in it came apart, and an empty `SWIFT=` named no command."""
    path = os.path.join(ROOT, "Tools", "ParallelTest", "parallel_test.py")
    spec = importlib.util.spec_from_file_location("parallel_test", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.swift_command()


def dump_package(argv):
    """The package as `swift package dump-package` gives it, or as the file `argv` names holds it. Exits with 2 when the
    manifest can't be read."""
    if argv:
        with open(argv[0], encoding="utf-8") as handle:
            return json.load(handle)
    result = subprocess.run([*swift_command(), "package", "dump-package"], capture_output=True, text=True, cwd=ROOT)
    if result.returncode != 0:
        print(result.stderr, file=sys.stderr)
        sys.exit(2)
    return json.loads(result.stdout)
