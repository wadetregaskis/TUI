# A text model for very large documents: design (Q1219-TEXT-BINDING)

*What a key, an undo and a paste cost a `TextEditor` bound to a `String` at
1, 10 and 100 MB, where the time goes, what was fixed without a new model,
and the models that could replace the binding's whole `String` — with what
each would cost an app and TUI. Ids: Q1219-TEXT-BINDING.*

## In short

SwiftUI's `TextEditor(text: Binding<String>)` hands the app a new `String`
for every key. The app's model holds the old one, so the editor can never
edit the text in place: each key copies the document once. Below 16 MB that
copy is lost in the frame (0.17 ms at 10 MB, release). Above it, macOS's
allocator gives each new copy fresh pages, and the copy costs about 66 µs a
MB: 6.6 ms of a key's 8.4 ms at 100 MB, in a release build.

Measuring found three costs that had nothing to do with the model, and
they are fixed (2026-12-20):

- **An attributed editor read every line of its text on every key**
  (`AttributedTextSource.stage`, `Array(layout.lines)`), once the editor's
  lines came to be read from the text as they are asked for: 175 ms a key
  at 10 MB in a debug build, 5 to 8 ms now.
- **An undo or a redo spliced the text three times** — into an array, into
  another, then decoded and checked whole — and the editor then spliced it
  a fourth time to lay it out. It is now made once, as a key's edit is.
- **The app's write and an undo made the spliced text again** to compare it
  with theirs; now it is compared in place (`EditorLayout.isSplice`), and
  their own string becomes the layout's.

After them, an undo at 100 MB takes 12 ms rather than 38 in a release
build, and an attributed key at 12.8 MB 1.8 ms rather than 34. What is
left at 100 MB is the binding's one copy a key. Removing it needs a
text the editor may change in place, which `Binding<String>` cannot be.
**No new model is built:** the one that would remove the copy for good is a
text that is not one contiguous string, and every reader of the editor's
text — the lines, the rows, find, highlighting, marks, the clipboard — reads
a contiguous one. A cheaper step, recycling the copy's buffer, would take a
key at 100 MB from 8.4 to about 3.6 ms for one more copy of the document in
memory; it is the owner's call (below).

## The measurements

`TextEditorLargeTextTimingTests.editsOfEachKind` (`TUI_EDITOR_TIMING=1,10,100
TUI_EDITOR_TIMING_KEYS=7`, `TUI_EDITOR_TIMING_ATTRIBUTED=1` for an
`AttributedString`) types each kind of edit in the middle of Markdown-like
prose, a frame drawn after each, and prints the fastest and the median.
Stress's `bigtext` and `bigtext-undo` sessions at `--scale 32` (102 MB of
JSON records) give release numbers. The machine was shared with other
lanes, so medians move by a third between runs; the minima, and an A/B of
the two builds run alternately, are what the claims rest on.

**Before (main at 15a990e0f), debug, median of 7, ms a key with its frame:**

| Edit | 1 MB | 10 MB | 100 MB |
|---|---|---|---|
| A character | 2.9 | 3.8 | 18.7 |
| Backspace | 2.9 | 3.9 | 18.6 |
| Delete | 3.1 | 4.1 | 21.7 |
| Return | 6.5 | 7.2 | 25.9 |
| A paste of 1 KB | 4.7 | 5.7 | 26.7 |
| Undo | 4.9 | 7.0 | 52.7 |
| Redo | 4.3 | 6.4 | 54.2 |
| A character, attributed | 19.2 | 175.6 | (≈1.8 s) |

**Before, release** (`Stress --bench --scenario session/bigtext[-undo]
--scale 32`, 300 steps): a key 8.4 ms (p50), an undo 32.6 ms, a redo
35.3 ms; a caret move, which edits nothing, 0.7 ms.

**Where a key's time goes at 100 MB** (`sample` of the debug test, 3 s of
typing; release from micro-benchmarks of the same operations,
`swiftc -O`):

| What | Debug, share of a key | Release, ms |
|---|---|---|
| The new text: the bytes copied around the edit (`EditorLayout.splicing`) | 45% (`memmove`) | 6.6 |
| The line starts after the edit moved, in bytes and in characters (`EditorLayout.shift`, two arrays of 2.3 M) | 35% | 0.3 |
| The text two keys back freed (`free_large` → `madvise`) | 7% | in the 6.6 |
| The frame, the caret, the binding | 13% | 0.7 |

The copy's cost is the allocator's, not `memcpy`'s: the same splice costs
0.14 ms at 8 MB, 0.91 at 16, 1.83 at 32, 3.95 at 64, 6.6 at 100 and 13.2 at
200 (release, median of 15). Below about 16 MB a freed block is kept and
handed back warm; above it, it goes back to the system and the next one is
faulted in a page at a time. Recycling the buffer two keys back instead
costs 0.27, 0.48, 1.10, 1.85 and 3.45 ms at 16, 32, 64, 100 and 200 MB.

An undo at 100 MB, before: the step's bytes spliced into an array of the
whole text, a second array built and decoded with validation
(`TextEdit.splice`), then the layout's own splice of the same step and a
`memcmp` of the two; and a `memcmp` scan of the text from each end for the
newest step's edit. Five passes over 100 MB and three fresh copies.

## Fixed without a new model

Each in a commit of its own (2026-12-20), with the numbers in its message.

1. **An attributed key stages its edit over the lines it edits.**
   `AttributedTextSource.stage` copied `layout.lines` into an array for every
   edit, though only an edit of several lines at once (Tab over a selection)
   reads it. Once the lines were read from the text as asked for (this
   week), that made every line of the document on every key. It now makes
   its replacements in an `EditedLines`, as the handler does, and places a
   later replacement by the base's character starts
   (`EditedLines.characterOffset(of:baseStarts:)`). 10 MB: 175.6 → 6–8 ms a
   key, debug. `RichTextEditorStagingTests` fails without it (1,999 of 2,001
   lines made for one key).
2. **An undo's text is spliced as a key's is.** `TextEdit.splice` checks the
   expected bytes with a `memcmp` and copies the rest once, as blocks
   (`EditorLayout.splicing`), where the edit starts and ends between scalars
   and its bytes are UTF-8 of their own; an edit inside a scalar (an "é"
   made an "è" changes its last byte) is still spliced as bytes and decoded.
   This serves `TextField`'s undo too.
3. **An undo's, a redo's and the app's text are compared, not made again.**
   `EditorLayout.replacing(_:known:)` checks the splice against the caller's
   text a block at a time and makes that string the edit's, rather than
   making the splice's own and comparing the two. One copy of the document
   less for each, and the layout shares the binding's string.

**After** (release, Stress at `--scale 32` and the attributed
`bigtext-rich` at 1 and 4, the base and the fixes run alternately, p50):

| | Before | After |
|---|---|---|
| A key, `String`, 102 MB | 10.0 / 10.1 ms | 10.1 / 10.2 ms (unchanged: not this path) |
| An undo, 102 MB | 38.4 / 37.5 ms | 12.4 / 12.0 ms |
| A redo, 102 MB | 40.9 / 41.0 ms | 12.6 / 12.9 ms |
| A key, `AttributedString`, 3.2 MB | 10.4 / 10.6 ms | 1.4 / 1.3 ms |
| A key, `AttributedString`, 12.8 MB | 33.7 ms | 1.8 ms (rss-peak 469 → 370 MB) |

The key times here are higher than the 8.4 ms above because the machine
was busier; the base was run beside the fixes for that reason. In a debug
build at 100 MB an undo went from 52.7 to 32.4 ms with fix 2 alone.

## The options for a TUI-only model

The ruling allows an API of TUI's own beside SwiftUI's, never shadowing it.
What each costs per key at 100 MB, for the text itself (release,
micro-benchmarks on this machine):

| Model | A key's text at 100 MB | Undo | Find, lines, rows |
|---|---|---|---|
| `Binding<String>` (SwiftUI's, today) | 6.6 ms: a fresh copy | edits (`TextEdit`), one copy each way | contiguous bytes: `memchr`, offsets |
| The same, the buffer two keys back recycled | 1.85 ms | the same | the same |
| A reference the app owns, a `String` edited in place | 0.9 ms: the tail moved | must not hold the text | the same, if nothing else holds the string |
| A gap buffer | ≈0 (the gap at the caret; 1 KB moved: ≈0) | edits | two runs of bytes either side of the gap |
| A piece table | ≈0 (a piece split; the add buffer appended) | the pieces themselves, or edits | chunks: every reader walks pieces |
| A rope (`AttributedString` is one) | 6 µs for an insertion into a 10 MB `AttributedString` the app also holds | the old value, shared structurally | chunks; Foundation's views are slow to walk (below) |

**1. A reference-typed storage the app owns** (`NSTextStorage`'s shape):

```swift
@Observable final class TextDocument {
    private(set) var string: String
    func replace(_ range: Range<String.Index>, with: some StringProtocol)
}
TextEditor(document: document, selection: $selection)   // TUI's own initialiser
```

The editor edits `string` in place and the app observes the document. In
place means unshared: at the moment of the edit nothing but the document may
hold the string. Today the layout (`EditorLines.text`), the undo history
(the text the control wrote, the newest step's text and the typing run's),
the find bar's matches, the highlighter's session, the marks, a hidden
layout and the selection's text each hold it, deliberately: identity is how
a frame knows nothing changed, and how the history tells the app's write
from the control's. All of them would have to read through the document and
give the string up before every edit, and the history would have to keep
edits only. Even then an insertion moves the tail of the text: 0.9 ms at
100 MB, a half of it on average. The gain over recycling the buffer is
under 1 ms a key, for a rewrite of the handler's ownership.

**2. SwiftUI's `TextEditor(text: Binding<AttributedString>, selection:)`**
(2025). TUI has it (`TextEditor+Attributed.swift`). `AttributedString` is a
B-tree of chunks: an edit of a value the app also holds copies the path to
one leaf, 6 µs at 10 MB, so the API SwiftUI chose for rich text is already
the efficient model, at SwiftUI's own signature. TUI's editor keeps a
`String` of its characters beside it, laid out as a `String` editor's is, so
it pays the `String` binding's copy as well as the value's edit — and paid
175 ms a key at 10 MB until fix 1. To profit from the rope, the editor would
read its lines from the value's chunks. Foundation gives no access to them:
`String(value.characters)` took 1.35 s for 10 MB, and the slice copy TUI
uses today about 0.2 ns a character (2 ms a MB), so reading the rope a line
at a time is plausible and unmeasured.

**3. A piece table** (or a gap buffer): an edit is a constant amount of work
whatever the size, and undo is the pieces. But no reader of the text may
then assume one run of bytes: `EditorLines` reads a line by its offsets in
one string, `RowCounts` counts rows from the text's bytes, find searches
them with `memchr`, the highlighter's session takes a snapshot of the
string, the marks and the clipboard take ranges of it. Each would read
chunks, a line split across two pieces copied out. And the line index must
not move every start after the edit (the 0.3 ms of `shift`, 35% of a
debug key): Scintilla's partitioning, a pending shift applied lazily from
the last edit's line, makes consecutive edits near one place cost their
distance. Weeks of work across `TUITextInput`, every edit path's tests
rerun against the new storage, for a key at 100 MB from about 3.6 ms
(recycled) or 8.4 ms (today) to under 1 ms.

## What an app would gain and pay

| | Today | Recycling | A new model |
|---|---|---|---|
| A key at 100 MB, release | 8.4 ms | ≈3.6 ms | <1 ms |
| A key at 10 MB | ≈1 ms | the same | the same |
| Memory beyond the text, while typing | the newest undo step's text | one more copy, for texts over 16 MB | none |
| API | SwiftUI's | SwiftUI's | TUI's own initialiser and document type |
| Cost to TUI | — | a buffer kept beside the layout | every reader of the text rewritten |

A key at 100 MB is already inside a 60 Hz frame (16.7 ms) and a 30 Hz one
by a wide margin. The documents edited in a terminal that size are logs and
data dumps, mostly read, sometimes searched, rarely typed into.

## For the owner

**Q1219-TEXT-BINDING-1: recycle the binding's buffer for texts over 16 MB?**
(a) Yes: a key at 100 MB from 8.4 to about 3.6 ms in a release build, an
undo likewise less a copy; the editor keeps the text two keys back (one
more copy of the document while it lives, 100 MB at 100 MB) and writes the
next key's text into it. (b) No: leave it; 8.4 ms is inside a frame.
(c) Build a chunked model (a piece table, or the editor reading an
`AttributedString`'s rope) behind a TUI-only initialiser: under 1 ms at any
size, weeks of work. The lane's recommendation is (b), or (a) if a large-log
app needs it; (c) only if editing documents of hundreds of MB becomes a goal.

## The record

### Q1219-TEXT-BINDING. A more efficient model than a `String` binding for a large `TextEditor` (2026-12-19, 2026-12-20)

*`TextEditorHandler`, `EditorLayout`, `TextEdit`, `AttributedTextSource`*

The owner: "Explore options for a more efficient approach (permitted to be
TUI-only)." Explored as above; three fixes landed, no model built, one
question put. Numbers after the fixes are below.

The commits: the timing test (`editsOfEachKind`), fix 1 (the attributed
staging), `TextEdit` moved to a file of its own, fix 2 (the undo's splice),
fix 3 (the compared splice); each message has its numbers.
