#!/usr/bin/env python3
"""Finds doc-comment sentences copied word for word from Apple's SwiftUI documentation.

Apple's documentation prose is not under an open licence, and TUI's LICENSE claims TUI's docs as
MIT, so TUI writes its docs in its own words (owner, 2026-12-06). API signatures may match
SwiftUI's; prose may not, except as an explicit, attributed and linked quote. Those quotes go in
the allow-list, `Tools/Docs/apple_prose_allowed.txt`.

    python3 Tools/Docs/apple_prose_check.py                  # every module; exit 1 on a match
    python3 Tools/Docs/apple_prose_check.py --module TUICore # one module's matches
    python3 Tools/Docs/apple_prose_check.py --counts         # per-module counts only
    python3 Tools/Docs/apple_prose_check.py --min-words 15   # a longer threshold

Method (the 1.0 licences audit's, 2026-12-06):

- Apple's side: `strings -n 20` over the `arm64e-apple-macos.swiftdoc` of `SwiftUI.framework` and
  `SwiftUICore.framework` in the macOS SDK of the selected Xcode (`DEVELOPER_DIR`, else
  `xcode-select -p`). `strings` drops a line shorter than 20 characters, so a sentence whose
  middle line is short is joined to its neighbour and cannot match; the count is a floor.
- TUI's side: every `///` block in the tracked `Sources/**/*.swift` (not `Sources/Example`) and
  every tracked DocC article (`Sources/**/*.docc/**/*.md`). Fenced code is skipped.
- Both are split into sentences (a bullet or a blank line also ends one), normalised (case,
  whitespace, backticks, asterisks, a list item's `- Parameter name:` / `- Returns:` label) and
  matched exactly. Only sentences of `--min-words` (8) words or more count.

Without Xcode (Linux, Windows, or a Mac with only the command-line tools) there is no Apple side to
compare with: the script says so and exits 0.

Allow-list format: one entry per line, `sentence || reason`. The sentence is compared after the
same normalisation, so case and backticks need not match. A line starting with `#` is a comment.
"""

from __future__ import annotations

import argparse
import collections
import glob
import os
import re
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ALLOW_LIST = os.path.join(ROOT, "Tools", "Docs", "apple_prose_allowed.txt")
FRAMEWORKS = ("SwiftUI", "SwiftUICore")
SWIFTDOC = "arm64e-apple-macos.swiftdoc"

# A sentence ends at . ! or ? (optionally followed by a closing quote or bracket) and whitespace.
SENTENCE_END = re.compile(r"(?<=[.!?])[\"')\]]*\s+")
# A list item's label: `- Parameter x:`, `- Parameters:`, `- Returns:`, `- x:` (inside Parameters).
LIST_LABEL = re.compile(
    r"^\s*[-*+]\s+(?:(?:parameter\s+[\w$`]+|parameters|returns|throws|note|important|warning"
    r"|tip|precondition|postcondition|seealso|see also|experiment)\s*:|[\w$`]+\s*:)?\s*",
    re.IGNORECASE,
)
BULLET = re.compile(r"^\s*(?:[-*+]|\d+\.)\s+")
FENCE = re.compile(r"^\s*(```|~~~)")


def normalise(sentence: str) -> str:
    text = sentence.replace("`", "").replace("*", "")
    return re.sub(r"\s+", " ", text).strip().lower()


def word_count(normalised: str) -> int:
    return len(normalised.split(" ")) if normalised else 0


def split_paragraphs(lines, fences: bool = True):
    """Yields (first line number, sentence text) from (line number, text) lines.

    A blank line, a fence or a bullet starts a new paragraph; sentences never cross one. With
    `fences`, fenced code is skipped. Apple's side passes False: `strings -n 20` drops most fence
    lines (` /// ``` ` is short), so the ones left would pair up wrongly and hide whole docs.
    """
    para: list[tuple[int, str]] = []
    in_fence = False

    def flush():
        if not para:
            return
        # Join, remembering where each line starts, so a sentence maps back to its line.
        text, starts = "", []
        for number, line in para:
            starts.append((len(text), number))
            text += line + " "
        offset = 0
        for piece in SENTENCE_END.split(text):
            begin = text.find(piece, offset)
            if begin < 0:
                begin = offset
            offset = begin + len(piece)
            number = para[0][0]
            for start, n in starts:
                if start <= begin:
                    number = n
            yield number, piece
        para.clear()

    for number, line in lines:
        if fences and FENCE.match(line):
            yield from flush()
            in_fence = not in_fence
            continue
        if in_fence:
            continue
        if not line.strip():
            yield from flush()
            continue
        if BULLET.match(line):
            yield from flush()
            line = LIST_LABEL.sub("", line, count=1)
            line = BULLET.sub("", line, count=1)
        para.append((number, line.strip()))
    yield from flush()


def find_sdk_frameworks() -> list[str] | None:
    developer = os.environ.get("DEVELOPER_DIR")
    if not developer and shutil.which("xcode-select"):
        try:
            developer = subprocess.run(
                ["xcode-select", "-p"], capture_output=True, text=True, check=True
            ).stdout.strip()
        except (OSError, subprocess.CalledProcessError):
            developer = None
    if not developer:
        return None
    # Accept DEVELOPER_DIR pointing at Xcode.app itself, as xcrun does.
    if os.path.isdir(os.path.join(developer, "Contents", "Developer")):
        developer = os.path.join(developer, "Contents", "Developer")
    sdks = sorted(glob.glob(os.path.join(developer, "Platforms", "MacOSX.platform", "Developer", "SDKs", "MacOSX*.sdk")))
    for sdk in reversed(sdks):
        found = []
        for name in FRAMEWORKS:
            path = os.path.join(
                sdk, "System", "Library", "Frameworks", f"{name}.framework", "Versions", "A",
                "Modules", f"{name}.swiftmodule", SWIFTDOC,
            )
            if os.path.isfile(path):
                found.append(path)
        if len(found) == len(FRAMEWORKS):
            return found
    return None


def apple_sentences(paths: list[str], min_words: int) -> set[str]:
    result: set[str] = set()
    for path in paths:
        output = subprocess.run(
            ["strings", "-n", "20", path], capture_output=True, text=True, errors="replace", check=True
        ).stdout
        lines = []
        for number, raw in enumerate(output.splitlines()):
            if raw.startswith("s:") or raw.startswith("$s"):  # a mangled name: a new declaration
                lines.append((number, ""))
                continue
            text = raw[3:] if raw.startswith("///") else raw
            lines.append((number, text.rstrip()))
            if not raw.startswith("///"):  # a summary line on its own: end it there
                lines.append((number, ""))
        for _, sentence in split_paragraphs(lines, fences=False):
            key = normalise(sentence)
            if word_count(key) >= min_words:
                result.add(key)
    return result


def tracked_files() -> list[str]:
    output = subprocess.run(
        ["git", "-C", ROOT, "ls-files", "Sources/*.swift", "Sources/*.md"],
        capture_output=True, text=True, check=True,
    ).stdout
    files = []
    for path in output.splitlines():
        if path.startswith("Sources/Example/"):
            continue
        if path.endswith(".md") and ".docc/" not in path:
            continue
        files.append(path)
    return files


def doc_lines(path: str):
    """Yields (line number, text) for a file's doc text, with "" between separate doc blocks."""
    with open(os.path.join(ROOT, path), encoding="utf-8", errors="replace") as handle:
        lines = handle.read().splitlines()
    if path.endswith(".md"):
        for number, line in enumerate(lines, 1):
            if re.match(r"^\s*#", line):  # a heading is its own paragraph
                yield number, ""
                yield number, line.lstrip("# ")
                yield number, ""
            else:
                yield number, line
        return
    previous_was_doc = False
    for number, line in enumerate(lines, 1):
        stripped = line.lstrip()
        if stripped.startswith("///"):
            text = stripped[3:]
            yield number, text[1:] if text.startswith(" ") else text
            previous_was_doc = True
        elif previous_was_doc:
            yield number, ""
            previous_was_doc = False


def module_of(path: str) -> str:
    return path.split("/")[1]


def load_allow_list() -> set[str]:
    allowed: set[str] = set()
    if not os.path.isfile(ALLOW_LIST):
        return allowed
    with open(ALLOW_LIST, encoding="utf-8") as handle:
        for number, line in enumerate(handle, 1):
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            sentence, sep, reason = line.partition("||")
            if not sep or not reason.strip():
                sys.exit(f"{ALLOW_LIST}:{number}: an entry needs `sentence || reason`")
            allowed.add(normalise(sentence))
    return allowed


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--module", action="append", help="only report these modules")
    parser.add_argument("--counts", action="store_true", help="print the per-module counts only")
    parser.add_argument("--min-words", type=int, default=8, help="shortest sentence that counts (8)")
    args = parser.parse_args()

    frameworks = find_sdk_frameworks()
    if frameworks is None:
        print("apple_prose_check: no Xcode macOS SDK with SwiftUI's .swiftdoc found "
              "(set DEVELOPER_DIR, or run on a Mac with Xcode); nothing to compare with, skipping.")
        return 0
    if not shutil.which("strings"):
        print("apple_prose_check: `strings` not found; skipping.")
        return 0

    apple = apple_sentences(frameworks, args.min_words)
    allowed = load_allow_list()

    scanned = 0
    matches = []
    allowed_hits = 0
    for path in tracked_files():
        module = module_of(path)
        if args.module and module not in args.module:
            continue
        for number, sentence in split_paragraphs(doc_lines(path)):
            key = normalise(sentence)
            if word_count(key) < args.min_words:
                continue
            scanned += 1
            if key in apple:
                if key in allowed:
                    allowed_hits += 1
                else:
                    matches.append((path, number, module, sentence.strip()))

    per_module = collections.Counter(m[2] for m in matches)
    files = {m[0] for m in matches}
    if not args.counts:
        for path, number, _, sentence in matches:
            print(f"{path}:{number}: {sentence}")
        if matches:
            print()
    for module, count in sorted(per_module.items(), key=lambda item: (-item[1], item[0])):
        print(f"{count:6d}  {module}")
    print(f"{len(matches)} sentence(s) of {args.min_words}+ words copied from SwiftUI's docs, in "
          f"{len(files)} file(s); {scanned} TUI sentences scanned against {len(apple)} of Apple's"
          + (f"; {allowed_hits} allowed as attributed quotes" if allowed_hits else "") + ".")
    if matches:
        print("Write these in TUI's own words; an attributed, linked quote goes in "
              "Tools/Docs/apple_prose_allowed.txt with its reason.")
    return 1 if matches else 0


if __name__ == "__main__":
    sys.exit(main())
