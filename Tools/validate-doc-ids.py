#!/usr/bin/env python3
"""Fails on an internal record in the documentation an app author reads: a ruling id, a date, a commit.

Doc comments (`///` and `/** */`) and the DocC catalogue are written for app authors (CLAUDE.md,
"Documentation"). The ids of the project's own rulings and hunts (`A-GUIDE-2`, `H-63`, `O-11`,
`B15`, `SCROLL-FIT`), the dates of its decisions, its commit hashes and the paths into its
internal `Documentation/` and `Tools/` folders mean nothing to that reader. They belong in a `//`
comment beside the declaration, or in `Documentation/`. A sweep moved them there from about 2,700 lines
(DOCS-IDS); this keeps new ones out.

    python3 Tools/validate-doc-ids.py              # every doc comment under Sources/ and every catalogue
    python3 Tools/validate-doc-ids.py FILE ...     # these files only
    python3 Tools/validate-doc-ids.py --self-test  # prove the check bites, on the samples below

What it reads: the `///` and `/** */` comments of every Swift file under `Sources/`, whatever the
declaration's access (a doc comment is a doc comment; an internal one can become public), and every
Markdown file of a DocC catalogue (`Sources/**/*.docc/**/*.md`). Fenced code is skipped. A plain `//`
comment is not read: that is where the record goes.

What it reports:

1. A date: `2026-11-21`, `2026-11`, or a month and day after a word such as "hunt" (`hunt 11-20`).
2. A ruling: `(owner …` (not a parameter label), `owner, …`, "the owner's ruling", "ruling".
3. An id of capitals joined by hyphens: `A-GUIDE-2`, `H-63`, `SCROLL-FIT`, `LAZY-1206`. Standards
   (`UTF-8`, `VS-16`, `ECMA-48`, `ISO-8601`, `BCP-47`, `SE-0423`) are not ids.
4. A short id of one or two capitals and a number, outside inline code: `B15`, `A53`, `O9`, `W11a`.
   Function keys (`F1`), control sets (`C0`, `C1`), terminal names (`VT100`), reports (`DA1`),
   Unicode's break rules (`GB9c`) and the like are not ids.
5. A commit hash: seven to forty hex digits with a letter and a digit among them.
6. A path into the internal folders, `Documentation/` or `Tools/`, or the name of an internal
   Markdown document (`… decisions.md`).
7. A reference into an internal document: a section (`§14.5`), the terminal compatibility survey,
   or an id named by its document ("decisions SPC3", "deviation W7", "hunt LISTS", "lane BUGS13").

A true positive that must stay goes in `Tools/validate-doc-ids-allowlist.txt`, by file and by the
exact text reported, with its reason.
"""
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ALLOWLIST = os.path.join(ROOT, 'Tools', 'validate-doc-ids-allowlist.txt')

DATE = re.compile(r'\b(?:19|20)\d\d-(?:0[1-9]|1[0-2])(?:-(?:0[1-9]|[12]\d|3[01]))?\b'
                  r'|\b(?:hunt|review|session|lane|night|morning|owner)\s+(?:0[1-9]|1[0-2])-(?:0[1-9]|[12]\d|3[01])\b',
                  re.IGNORECASE)
RULING = re.compile(r"\(owner\b(?!:)|\bowner,|\bowner(?:'s)?\s+(?:ruling|rulings|decision|decided|call|choice|"
                    r"question|confirmed|asked|approved|accepted|kept)\b|\bruling\b", re.IGNORECASE)
CAPS_ID = re.compile(r'(?<![\w.+/-])[A-Z][A-Z0-9]*(?:-[A-Z0-9]+)+(?![\w-])')
STANDARD = re.compile(r'UTF-(?:8|16|32)|VS-1[56]|ECMA-\d+|ISO-\d+|BCP-47|SE-\d{4}|RFC-\d+|YYYY-MM-DD|'
                      r'HH-MM(?:-SS)?|ISO\d+-\d+|IEEE-\d+|IEC-\d+|MPEG-\d+|ITU-[RT]|X-\w+|P?F\d+-P?F\d+|'
                      r'(?:LEFT|RIGHT|UP|DOWN|UPWARDS|DOWNWARDS|LEFTWARDS|RIGHTWARDS)-[A-Z]+')
SHORT_ID = re.compile(r'(?<![\w+.#/-])[A-Z]{1,2}\d{1,3}[a-z]?(?![\w-])')
NOT_SHORT_ID = re.compile(r'P?F\d{1,2}|C[01]|DA[123]|SS[23]|X1[01]|VT\d{2,3}|GB\d{1,3}[a-z]?|MP[34]|'
                          r'VS1[56]|IP[46]|H[1-6]|U8|U16|U32|S16|S32|M1|M2|M3|M4|CP\d+|SHA\d+|MD5')
HASH = re.compile(r'(?<![\w#+.:/-])[0-9a-f]{7,40}(?![\w-])')
PATH = re.compile(r'(?<![\w.])(?:Documentation|Tools)/|(?<![\w.-])(?!(?:CONTRIBUTING|README|CLAUDE|LICENSE)\.md)'
                  r'[\w-]+\.md\b')
# A pointer into an internal document by section, or by name and id: `§14.5`, "decisions SPC3", "hunt LISTS".
REFERENCE = re.compile(r'(?<!RFC \d{4} )(?<!RFC \d{3} )§\s?\d|\b[Cc]ompatibility survey\b|'
                       r'\b[Dd]ecisions(?:-\w+)?\s+[A-Z][A-Z0-9]|\b[Dd]eviations?\s+[A-Z]{1,2}\d|'
                       r'\b[Ll]anes?\s+[A-Z]{2,}\b|\b[Hh]unt\s+[A-Z]{2,}\b')
FENCE = re.compile(r'^\s*(`{3,}|~{3,})')
CODE_SPAN = re.compile(r'`[^`]*`')
# Names with a short id's shape: a colour space and the phosphors the terminal palettes are named after.
NAMES = re.compile(r'\bDisplay P3\b|\bP\d+ phosphor')


def findings(text):
    """(kind, token) for each record in one line of documentation text."""
    found = []
    found += [('date', m.group(0)) for m in DATE.finditer(text)]
    found += [('ruling', m.group(0)) for m in RULING.finditer(text)]
    found += [('id', m.group(0)) for m in CAPS_ID.finditer(text) if not STANDARD.fullmatch(m.group(0))]
    prose = NAMES.sub(lambda m: ' ' * len(m.group(0)), CODE_SPAN.sub(lambda m: ' ' * len(m.group(0)), text))
    found += [('id', m.group(0)) for m in SHORT_ID.finditer(prose) if not NOT_SHORT_ID.fullmatch(m.group(0))]
    found += [('commit', m.group(0)) for m in HASH.finditer(text)
              if re.search(r'[a-f]', m.group(0)) and re.search(r'\d', m.group(0))]
    found += [('path', m.group(0).strip()) for m in PATH.finditer(text)]
    found += [('reference', m.group(0)) for m in REFERENCE.finditer(text)]
    return found


def doc_lines(path, text):
    """(line number, text) of each line of documentation in a file."""
    lines = text.split('\n')
    out = []
    if path.endswith('.md'):
        fenced = False
        for number, line in enumerate(lines, 1):
            if FENCE.match(line):
                fenced = not fenced
                continue
            if not fenced:
                out.append((number, line))
        return out
    in_block = fenced = False
    for number, line in enumerate(lines, 1):
        stripped = line.strip()
        if in_block:
            body = stripped
            if '*/' in body:
                in_block = False
                body = body[:body.index('*/')]
        elif stripped.startswith('///'):
            body = stripped[3:]
        elif stripped.startswith('/**') and not stripped.startswith('/**/'):
            body = stripped[3:]
            if '*/' in body:
                body = body[:body.index('*/')]
            else:
                in_block = True
        else:
            fenced = False
            continue
        if FENCE.match(body):
            fenced = not fenced
            continue
        if not fenced:
            out.append((number, body))
    return out


def read_allowlist():
    """{(path, token)}: each line is `path | token | reason`."""
    allowed = set()
    if not os.path.exists(ALLOWLIST):
        return allowed
    with open(ALLOWLIST, encoding='utf-8') as handle:
        for raw in handle:
            line = raw.strip()
            if not line or line.startswith('#'):
                continue
            parts = [part.strip() for part in line.split('|')]
            if len(parts) < 3 or not parts[2]:
                sys.exit(f'{ALLOWLIST}: every entry is `path | token | reason`: {line}')
            allowed.add((parts[0], parts[1]))
    return allowed


def documented(path):
    return path.startswith('Sources/') and (
        path.endswith('.swift') or (path.endswith('.md') and '.docc/' in path))


def check(arguments):
    if arguments:
        paths = [os.path.relpath(os.path.abspath(a), ROOT) for a in arguments]
    else:
        listed = subprocess.run(['git', 'ls-files', '-z', 'Sources'], cwd=ROOT, capture_output=True,
                                text=True, check=True).stdout
        paths = [p for p in listed.split('\0') if p]
    allowed = read_allowlist()
    total = 0
    for path in sorted(p for p in paths if documented(p)):
        with open(os.path.join(ROOT, path), encoding='utf-8') as handle:
            text = handle.read()
        for number, line in doc_lines(path, text):
            for kind, token in findings(line):
                if (path, token) in allowed:
                    continue
                total += 1
                print(f'{path}:{number}: {kind} {token!r}: {line.strip()}')
    if total:
        print(f'{total} internal record(s) in documentation for app authors: move each to a `//` comment '
              'above the doc comment (or, in a catalogue article, to Documentation/), and say the sentence '
              'without it', file=sys.stderr)
        return 1
    print('validate-doc-ids: no internal ids, dates, commits or paths in the documentation')
    return 0


# (line of documentation, the tokens the check must report).
SAMPLES = [
    ('A tab stops at the edge (decisions B-GUIDE-2).', ['B-GUIDE-2']),
    ('Measured on macOS 15.8 (owner, 2026-11-21).', ['2026-11-21', '(owner']),
    ('The owner\'s ruling H76-UNSIZED (a) keeps it.', ["owner's ruling", 'H76-UNSIZED']),
    ('As the hunt 11-20 found (SCROLL-FIT, design P4).', ['hunt 11-20', 'SCROLL-FIT', 'P4']),
    ('Since `d1c54212`, the area keeps its size.', ['d1c54212']),
    ('See `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md`, V12.',
     ['V12', 'Documentation/', 'SwiftUI.md']),
    ('Probed in `Tools/SwiftUIProbes/Transitions/tr5.out`.', ['Tools/']),
    ('Refusal review O9 and deviation W11a, since 2026-10.', ['O9', 'W11a', 'deviation W1', '2026-10']),
    ('Text is UTF-8 or UTF-16; a VS-16 cell is two wide (ECMA-48, ISO-8601, BCP-47, SE-0423).', []),
    ('Press F1 to F12, or PF1; C0 and C1 controls; a VT100 answers DA1 and DA2; SS3 P.', []),
    ('Unicode\'s GB9c and GB999; `E2 80` is a lead byte; U+E000; the `A01` button.', []),
    ('`0.30000000000000004`, `1234567`, 0x7fffffff and #ff00ff80 are numbers.', []),
    ('A Display P3 colour; the green palette (P1 phosphor).', []),
    ('As graphics notes §14.5 say (decisions SPC3; see the Terminal compatibility survey).',
     ['§1', 'decisions SP', 'compatibility survey']),
    ('The lane of the control; the CI lane only builds; RFC 4254 §6.2 names it.', []),
    ('``arm(owner:)`` draws a ruled header; ITU-R BT.601; a RIGHT-POINTING TRIANGLE.', []),
    ('A `YYYY-MM-DD` field; mode 2026 synchronises output; the focus owner.', []),
    ('See <doc:DifferencesFromSwiftUI> and ``View/padding(_:_:)``.', []),
]


def self_test():
    failures = 0
    for text, expected in SAMPLES:
        got = [token for _, token in findings(text)]
        if sorted(got) != sorted(expected):
            failures += 1
            print(f'FAIL {text!r}: reported {got}, expected {expected}')
    swift = '\n'.join([
        '// decisions B15, 2026-11-21: a plain comment carries the record.',
        '/// A doc comment does not (B15).',
        '/**',
        ' A block comment does not either (2026-11-21).',
        ' */',
        '/// ```',
        '/// let day = "2026-11-21"   // code in a doc comment is an example',
        '/// ```',
        'let x = 1  /// trailing',
    ])
    got = [(number, token) for number, line in doc_lines('Sources/X/Y.swift', swift)
           for _, token in findings(line)]
    if got != [(2, 'B15'), (4, '2026-11-21')]:
        failures += 1
        print(f'FAIL a Swift file: reported {got}, expected [(2, \'B15\'), (4, \'2026-11-21\')]')
    article = 'A page (H-63).\n```\nlet a = "2026-11-21"\n```\nDone.'
    got = [(number, token) for number, line in doc_lines('Sources/X.docc/A.md', article)
           for _, token in findings(line)]
    if got != [(1, 'H-63')]:
        failures += 1
        print(f'FAIL an article: reported {got}, expected [(1, \'H-63\')]')
    if failures:
        print(f'{failures} self-test failure(s)', file=sys.stderr)
        return 1
    print(f'self-test passed: {len(SAMPLES) + 2} samples, each reported exactly where it should be')
    return 0


if __name__ == '__main__':
    args = sys.argv[1:]
    if args == ['--self-test']:
        sys.exit(self_test())
    sys.exit(check(args))
