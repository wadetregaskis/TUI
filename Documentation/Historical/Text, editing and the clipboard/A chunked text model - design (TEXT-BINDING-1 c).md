# A chunked text model: design (TEXT-BINDING-1 (c))

*Stage 1 of the owner's ruling Q1219-TEXT-BINDING-1 (c), 2026-12-20: a text
kept in chunks, behind a TUI-only `TextEditor` initialiser, so that a key typed
into a very large document costs under 1 ms at any size. What the app holds and
binds, the store and why, what of the editor reads the text and how each reader
changes, the stages, and four questions for the owner. Written 2026-12-20
against `textmodel-1220` (891b9b9bf). Nothing here is built; the numbers come
from a throwaway prototype (see "For a future reader"). Ids: B-CHUNK-1 to 8
(decided here), TEXT-BINDING-2 to 5 (for the owner).*

## In short

The app holds a **`TextBuffer`**: a value type of TUI's own, a persistent
B-tree of UTF-8 chunks (a rope), with each node counting its bytes and line
breaks. It binds it as SwiftUI's newest editor binds an `AttributedString`:

```swift
@State private var log = TextBuffer(loadedText)    // from any String

TextEditor(text: $log, selection: $selection)   // TUI's own initialiser
```

An edit of a buffer that others share copies only the path to one leaf, so the
copy that `Binding<String>` forces on every key (6.6 ms of a key's 8.4 ms at
100 MB) becomes about 2 µs, whatever the size. Every reader of the editor's
text that today holds the `String` (the layout, the undo history, the find
bar's matches, the highlighter's session, the marks) holds a snapshot that
costs one retain. The rule Q1219 found hardest, that "in place means unshared",
stops mattering.

Measured in a prototype at 100 MB (release, this machine): an insertion with
the old version held 1.4 µs (typing) to 1.8 µs (scattered), a line's start
found by its number 1.0 µs, two versions a key apart compared in 1.4 µs, the
tree built from a `String` in 26 ms, and 14% more memory than the text. At 512
MB: 2.1 µs, 2.0 µs, 238 ms and 20% more. A piece table in an array was faster
at first (0.17 µs), ten times slower than the rope after 20,000 scattered edits
(15.6 µs), and needs a line index of its own. swift-collections' `BigString`
took 3.8 s to build at 100 MB and, from 1.4 on, needs macOS 26.

`TextEditor(text: Binding<String>)` stays as it is: the editor reads its text
through a narrow internal seam with two backings, the `String` it has today and
the tree. Six lanes, about five weeks, each landable alone and A/B-tested at 1,
16 and 100 MB: the store, the seam, editing a buffer, rows and find at any
size, highlighting and marks, and going public. A seventh, the attributed
editor on the tree, is the owner's call.

## 1. The public API

### What SwiftUI has

SwiftUI's `TextEditor` has three initialisers (the macOS 26.2 SDK's interface):

| Initialiser | Since | The text |
|---|---|---|
| `init(text: Binding<String>)` | macOS 11 | a `String`: the editor writes a new one for each key |
| `init(text: Binding<String>, selection: Binding<TextSelection?>)` | macOS 15 | the same, with a selection of `String.Index` ranges |
| `init(text: Binding<AttributedString>, selection: Binding<AttributedTextSelection>? = nil)` | macOS 26 | an `AttributedString`, which is a rope inside, with a selection type of its own |

TUI has all three (`TextEditor.swift`, `TextEditor+Attributed.swift`). SwiftUI
has no text type for large documents: an app with a big file uses
`TextEditor(text:)` over a `String`, or drops to AppKit's `NSTextView` and its
`NSTextStorage`, a reference type the view edits in place. `AttributedString`
is the efficient model already (a B-tree of chunks, 6 µs an insertion at 10 MB,
Q1219), but Foundation gives no access to its chunks: its `utf8` view arrived
in macOS 26 and is a collection of bytes, not of runs.

The third initialiser shows the pattern SwiftUI chose for a text that isn't a
`String`: a value type bound by a `Binding`, a selection type tied to it, and
the selection optional with a `nil` default. TUI's new initialiser follows it
exactly.

### B-CHUNK-1. The app holds a value: `TextBuffer`

A `struct` with copy-on-write nodes, as `AttributedString` and `Array` are. Its
reasons:

- **The binding idiom works unchanged.** `@State`, an `@Observable` model's
  property, `@Binding` and `.onChange(of:)` all take it as they take a
  `String`. The editor reads `text.wrappedValue` (a retain), edits its copy
  (the path to one leaf copied, since the app still holds the old value), and
  writes it back; the app's old value is freed as the setter replaces it.
- **Snapshots are free.** Every part of the editor that keeps the text keeps a
  value. A highlighter's task can read a version while the main actor edits the
  next, since a value is `Sendable`.
- **`==` is cheap where it is asked most.** The `@Observable` macro compares
  the value written with the one before and notifies no one when they are
  equal. `AttributedString`'s `==` reads both values a character at a time up
  to the edit (98.7% of a key at 3.2 MB, as `TextEditor+Attributed.swift`
  warns). `TextBuffer`'s answers at once when the counts differ (every
  insertion and deletion), and otherwise skips the subtrees the two share: 1.4
  µs at 100 MB for two versions of one length a key apart, 0.25 µs for equal
  ones.

A reference type the app owns (`NSTextStorage`'s shape, Q1219's option 1) was
the other candidate. It is weighed in TEXT-BINDING-2.

### B-CHUNK-2. The name, and what it is not

`TextBuffer` names what it is, in the sense of Emacs's and Vim's buffers.
Neither the macOS 26.2 SDK (SwiftUI, Foundation, AppKit, Observation) nor TUI
has a type of that name. Not `BigString` (swift-collections' type, in
`_RopeModule`), nor `TextDocument` (a document is a file in SwiftUI's
vocabulary: `FileDocument`), nor `TextStorage` (`NSTextStorage`). Renaming is
cheap until it goes public in stage 7.

It is not `ExpressibleByStringLiteral`: a literal binding, `TextEditor(text:
.constant("…"))`, would then have three candidates, and resolving it costs
every such call's type-check. It is not `Hashable`: hashing it reads every
byte, which a `Set` or a dictionary key would do without saying. Both can come
later if asked for.

### B-CHUNK-3. `==` compares bytes

Two buffers are equal when their UTF-8 is, byte for byte: `Data`'s equality,
not `String`'s, which takes canonically equivalent text for equal ("é" as one
scalar or as "e" and a combining accent). The editor needs bytes (the undo
history compares texts by bytes already, `TextEdit.sameBytes`); a canonical
comparison couldn't skip shared subtrees, since equivalence can straddle a
chunk's edge. An app that rewrites a text into an equivalent one is told of the
change, which is harmless. The doc comment says so.

### The proposed signatures

```swift
/// A text kept in pieces, so that a change costs the piece it changes, not the
/// whole text: for documents too large to edit as a `String`.
public struct TextBuffer: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    /// A position in a buffer: always between two Unicode scalars.
    public struct Index: Comparable, Hashable, Sendable {}

    public init()
    public init(_ string: some StringProtocol)

    public var isEmpty: Bool { get }
    public var utf8Count: Int { get }
    public var lineCount: Int { get }              // never fewer than one
    public var startIndex: Index { get }
    public var endIndex: Index { get }

    /// The whole text as one string: a copy, as long as the text.
    public var string: String { get }
    /// The text in `bounds`, copied out.
    public subscript(bounds: some RangeExpression<Index>) -> String { get }
    /// The text's chunks, in order, each a substring of a chunk's own string:
    /// read without copying.
    public var chunks: Chunks { get }
    public func chunks(in bounds: some RangeExpression<Index>) -> Chunks
    public struct Chunks: Sequence { public typealias Element = Substring }

    public func index(atUTF8Offset offset: Int) -> Index   // rounded down to a scalar
    public func utf8Offset(of index: Index) -> Int
    public func index(ofLine line: Int) -> Index           // where the line starts
    public func line(containing index: Index) -> Int
    public func lineRange(_ line: Int) -> Range<Index>     // its break left out

    public mutating func replaceSubrange(
        _ bounds: some RangeExpression<Index>, with replacement: some StringProtocol)
    public mutating func insert(contentsOf string: some StringProtocol, at index: Index)
    public mutating func removeSubrange(_ bounds: some RangeExpression<Index>)
    public mutating func append(contentsOf string: some StringProtocol)
}

/// The selection in a text editor bound to a `TextBuffer`: shaped as
/// `AttributedTextSelection` is for an `AttributedString`.
public struct TextBufferSelection: Equatable, Sendable {
    @frozen public enum Indices: Equatable, Sendable {
        case insertionPoint(TextBuffer.Index)
        case ranges(RangeSet<TextBuffer.Index>)
    }
    public init()                                    // an insertion point at the end
    public init(insertionPoint: TextBuffer.Index)
    public init(range: Range<TextBuffer.Index>)
    public init(ranges: RangeSet<TextBuffer.Index>)
    public func indices(in text: TextBuffer) -> Indices
    public func affinity(in text: TextBuffer) -> TextSelectionAffinity
}

extension TextEditor {
    /// TUI-specific. Creates a text editor over a `TextBuffer`: for a document
    /// too large to edit as a `String`, where a key costs the same at any size.
    public init(text: Binding<TextBuffer>, selection: Binding<TextBufferSelection>? = nil)
}

/// TUI-specific: a mark over a range of a `TextBuffer`, as `TextEditorMark` is
/// over a `String`.
public struct TextBufferMark: Equatable, Sendable {
    public var range: Range<TextBuffer.Index>
    public var attributes: AttributeContainer
    public init(_ range: Range<TextBuffer.Index>, attributes: AttributeContainer)
}

extension View {
    nonisolated public func textEditorMarks(_ marks: [TextBufferMark], in text: TextBuffer) -> some View
}
```

`description` is the text (as `print` of a `String` is); `debugDescription` is
a summary ("TextBuffer: 104,857,607 bytes, 1,850,138 lines"), so a debugger
never prints 100 MB. The selection uses UTF-8 positions, not characters, so
placing it costs no walk of the text.

**Nothing here shadows SwiftUI or deviates from it.** The initialiser is an
extra one of TUI's own, beside SwiftUI's three, with a parameter type SwiftUI
doesn't have: no SwiftUI call can resolve to it, and none becomes ambiguous (a
`String` literal binding still prefers `String`, its default type, and
`TextBuffer` takes no literals). Its cost is one more `init(text:selection:)`
candidate for the type-checker at every `TextEditor(text:)` call, which stage 4
measures on the Example's sources. `TextBufferMark` is a type of its own
because `TextEditorMark.range` is a public `Range<String.Index>`, which can't
name a place in a buffer. Every other modifier of `TextEditor`
(`textEditorStyle`, `textEditorWrapsLines`, `findNavigator`,
`textEditorHighlighter`, `textEditorIndentation`) applies unchanged.

**Later, if asked:** `init(contentsOf: URL, encoding: String.Encoding) throws`,
reading a file straight into chunks without a `String` of it first (at 100 MB
the `String` and the tree are both alive for a moment: 215 MB at the peak);
`changedRange(from older: TextBuffer) -> (old: Range<Index>, new:
Range<Index>)?`, found by skipping shared subtrees, for an app's parser
(tree-sitter's `InputEdit`); `utf8` and `unicodeScalars` views. A `characters`
view is the expensive one (see B-CHUNK-5) and is left out.

## 2. The store

### What each model costs, measured

A prototype of each in a scratch package (`swiftc -O`, macOS 15.8, 14 cores
shared with three lanes; text of Markdown-like lines averaging 57 bytes, a few
non-ASCII). "Old held" means the version before each edit is still referenced,
as the app's model, the undo history and the highlighter hold it: it is the
case that matters. Medians of 500 to 2,000 edits; the second figure, where
there is one, is a later run with the machine's load at 19.

| At 100 MB (1,850,138 lines) | `String` (today) | Gap buffer | Piece table, pieces in an array | B-tree of chunks (rope) | `BigString` (swift-collections 1.3) |
|---|---|---|---|---|---|
| A key, old held | 6.3 ms (12.2): a fresh copy | ≈0 in place; each holder's snapshot is a 100 MB copy | 0.17 µs with 3 pieces; 1.2 µs at 2,003; 15.6 µs at 20,002 (the array copied) | 1.4 µs typing, 1.8 µs scattered (2.7, 4.9); Backspace 1.2 µs | 2.9 µs |
| A line's start, by its number | an array read | an array, moved by each edit | 3.1 ms with no line index (`memchr` from the start); 7.9 µs at 20,002 pieces | 1.0 µs (1.4) | no line count kept |
| The line starts after a key | 0.17 ms moved (`EditorLayout.shift`) | the same | a line index of its own to keep | none: counts in the nodes | — |
| A snapshot | a copy, 6.3 ms | a copy | the pieces array: O(pieces) | a retain | a retain |
| Two versions a key apart, `==` | `memcmp`, up to 100 MB | the same | — | 1.4 µs (2,050 bytes compared) | 0.25 µs (lengths differ) |
| Made from a `String` | — | a copy | 0 (the text is the first piece) | 26 ms (58) | 3,775 ms |
| Memory beyond the text | none (a copy two keys back, transiently) | the gap | the add buffer, never shrinking, and a line index (8 bytes a line: 15 MB) | +14% (+117 MB): chunks filled to 3 KB of 4 | not measurable here |
| A `memchr` scan of the whole text | 6.9 ms | the same | the same | 9.4 ms | — |
| The whole text made a `String` | — | — | — | 89 ms (prototype); 19 ms for `BigString` | 19 ms |
| A screen: 50 lines read as `String`s | — | — | — | 72 µs (93) | — |

The rope at other sizes (old held, typing / scattered / a line's start / built
/ memory):

| Size | Key, typing | Key, scattered | Line → start | Built | Memory | `String`'s key | Line starts moved |
|---|---|---|---|---|---|---|---|
| 1 MB | 1.1 µs | 1.4 µs | 0.7 µs | 0.33 ms | +1.2 MB | 0.018 ms | 0.0012 ms |
| 16 MB | 1.5 µs | 1.9 µs | 1.0 µs | 4.9 ms | +19.2 MB (+20%) | 0.29 ms | 0.023 ms |
| 100 MB | 1.4 µs | 1.8 µs | 1.0 µs | 26 ms | +117 MB (+14%) | 6.3 ms | 0.17 ms |
| 512 MB | 2.1 µs | 3.7 µs | 2.0 µs | 238 ms | +615 MB (+20%) | (≈35 ms, from Q1219's 66 µs a MB) | 0.71 ms |

What the numbers say:

- **The gap buffer is out.** It is cheapest when one owner edits at one place,
  which is the rule Q1219's option 1 found the editor can't keep: seven readers
  hold the text. Each would take a copy.
- **A piece table in an array degrades with use**, since every key with an old
  version held copies the array of pieces, and it can't find a line without an
  index of its own. The real form, VS Code's piece tree (a red-black tree of
  pieces, each node counting its bytes and line feeds), is a balanced tree
  whose leaves are spans of two buffers. Made persistent, it is a rope whose
  leaves point into an append-only buffer rather than owning their bytes. What
  it gains, a load that copies nothing (the file can even be mapped), is small
  (26 ms at 100 MB); what it costs is memory that never shrinks (every byte
  ever typed stays in the add buffer) and a line index built by a scan anyway.
- **`BigString` is ruled out as a dependency.** It lives in swift-collections'
  `_RopeModule`, underscored and without a stable API; from 1.4 on it is
  `@available(SwiftStdlib 6.2)`, macOS 26, so it can't run on macOS 15, which
  TUI supports; it would be TUI's first runtime dependency; and it keeps
  grapheme and UTF-16 counts in every 127-byte chunk, which is why it takes 3.8
  s to build at 100 MB, for metrics the editor doesn't need (it reads graphemes
  a line at a time, below).
- **The rope costs the same at every size**, to within the tree's depth: under
  5 µs a key from 1 to 512 MB, against the `String`'s 6.3 ms at 100 MB and the
  line starts' 0.71 ms at 512 MB. The price is reading: a scan 35% slower than
  a contiguous one, a line found in 1 µs rather than a few nanoseconds, and 14
  to 20% more memory, which is less than today's transient copies.

### B-CHUNK-4. A persistent B-tree of UTF-8 chunks

- **Leaves** are native `String`s of 1 to 4 KB of UTF-8, filled to 3 KB when
  built (the prototype's numbers; stage 2 tunes them). A `String` rather than
  `[UInt8]` so a chunk, and a line within one, is handed out as a `Substring`
  without a copy (`TextBuffer.chunks`, and the editor's
  `TextCharacters(Substring)`), and an insertion needs no validation, the text
  inserted being a `String` already. A leaf is split only between scalars and
  **never between a CR and an LF** (Ropey's rule), so every line break lies
  whole in one leaf.
- **Inner nodes** have up to 16 children and a summary of each: UTF-8 bytes,
  line breaks (an LF, a CRLF, a lone CR, as `EditorLayout.lineBreaks(in:)`
  counts them) and bytes that aren't ASCII (so a run of ASCII is known to be
  one byte a character, as `TextCharacters` and `RowCounts` tell today from the
  whole text).
- **Copy-on-write by node.** An edit walks from the root, copying each node
  that another value shares (`isKnownUniquelyReferenced`) and editing the rest
  in place. Held by the app alone, a buffer is edited in place, as a `String`
  would be; held by others too, the edit copies the path, sixteen child
  pointers and one leaf of at most 4 KB a level. The node class is `@unchecked
  Sendable` on the same reasoning as `Array`'s buffer: it is changed only while
  one value holds it.
- **One generic tree, `SummedTree<Leaf>` (internal), serves three things**: the
  text (leaves: chunks; summary: bytes, breaks, non-ASCII bytes), a document's
  rows at one width (leaves: runs of up to 512 lines' row counts; summary:
  lines, rows; stage 5), and the find bar's matches (leaves: runs of matches as
  offsets from the leaf's start; summary: bytes covered, matches; stage 5).
  Zed's `SumTree` is the same idea. A single implementation of the hard part,
  the balancing and the copy-on-write, tested once.

### B-CHUNK-5. Graphemes are read a line at a time; the tree knows scalars and lines only

A line break is a grapheme boundary of its own (Unicode's rules GB4 and GB5),
so a line's characters depend on its bytes alone. The editor already reads text
a line at a time (`EditorLines` makes each line's `TextCharacters` from its
bytes as it is asked for), and the tree keeps every break whole in a leaf. So a
line is read by copying its bytes out of the one or two leaves it lies in (a
`Substring` of one leaf, when it lies in one, as most do), and its characters
are a `String`'s, as today. Nothing finds a grapheme across a leaf's edge,
which is what spares the tree `BigString`'s grapheme counts and its 3.8 s
build. A character offset, where one is needed (an app's `String` selection;
not this API's), is counted within a line.

A very long line (a 100 MB JSON on one line) is read whole, as today.
TEXT-BINDING-5 asks whether to window it; if so, a window starts at a safe
boundary, which is found from the bytes: there is a grapheme boundary before
every ASCII byte except an LF after a CR and except after a Prepend character
(GB9b, a few dozen scalars, none of them ASCII), so a window backs up to an
ASCII byte, and one scalar further where the one before it is a Prepend.

### B-CHUNK-6. Undo keeps edits, as now; the newest step's text is a snapshot

`TextUndoHistory` is generic over the text (`UndoableText`) and keeps each step
as a `TextEdit` (an offset, the bytes removed, the bytes inserted), except the
newest, whose text it keeps whole until the next step shows where it ended. For
a buffer that text is a snapshot, a retain rather than a copy of the document.
An undo replaces the step's bytes, `O(log n)` plus the step's size. Telling the
app's write from the editor's (`followAppWrite`, `TextEdit.sameBytes`,
`TextEdit(from:to:)`) compares trees: the same root is the same text, and
otherwise the shared prefix and suffix are found by skipping the subtrees the
two share. An app that edits the buffer it was given keeps most of them shared;
one that builds a new buffer from a file costs a comparison of the bytes, as
today.

## 3. What reads the text, and what changes

The editor's readers were made over one contiguous `String` and its line-start
arrays. Stage 3 puts them behind a seam with two backings, so a `String` editor
keeps today's code and costs, and a buffer editor reads the tree.

### B-CHUNK-7. The seam: `EditorStorage`, an enum with two cases

```swift
enum EditorStorage {            // internal
    case string(String)         // today's: contiguous, with [Int] line starts
    case buffer(TextBuffer)     // the tree: line starts from its counts
}
```

An enum, not a generic parameter: the editor's code is compiled once, and a
switch a line read is lost in the line's copy. Generic code over a protocol
would specialise much of `TUITextInput` twice (compile time and binary size,
both measured by the owner's rules). What goes through it: a line's bytes
(`EditorLines.bytes(ofLine:)`, `made(_:)`), the line index (where a line
starts, which line holds an offset, how many lines: arrays for `.string`, the
tree for `.buffer`), a run of chunks from an offset, an edit's splice
(`EditorLayout.splicing` for `.string`, `replaceSubrange` for `.buffer`) and
identity (`TextEdit.sameBytes` or the root). About 25 sites read `layout.text`
or the binding's `String` directly today; each moves onto it.

| Reader | Today | For a buffer | How much |
|---|---|---|---|
| **The layout** (`EditorLayout`, `EditorLines`) | the `String`, `lineStarts` and `characterStarts` (`[Int]`, two entries a line), moved after each edit (`shift`, 0.17 ms each at 100 MB) | lines from the tree; no `characterStarts` (the caret is a line and a column, `TextEditorPosition`, and the selection is in UTF-8); an edit is `replaceSubrange` of the lines' span, which `EditorLayout.replacing` already rounds to whole lines | the core of stage 4: `EditorLayout`'s construction, `replacing` and `laidOut` gain a `.buffer` arm; `LineCache` unchanged |
| **Rows and wrapping** (`RowCounts`, `WrappedRows`, `SoftWrapLayout`) | the first row of each line in an `[Int]`, counted lazily, moved after an edit (`shift`) | the same arrays in stage 4 (0.17 ms at 100 MB, 0.71 at 512); a `SummedTree` of row counts in stage 5, so a key costs `O(log n)` at any size | stage 5; the ASCII fast path reads the non-ASCII count of a line's leaf |
| **Find** (`FindMatchSet`, `FindMatches`) | `memchr` and Foundation's `range(of:)` over the text's bytes, a slice of lines a frame; matches as `[Range<Int>]`, all moved after each edit | the same slices, a leaf's lines searched in place (a `Substring`), a line across two leaves copied out (a few dozen bytes); a query with a line break scanned across leaves with the last `count − 1` bytes of each carried into the next; matches in a `SummedTree`, so an edit moves none of them (today each key copies every match after the edit into a new array, and a query with a line break searches the whole text again; neither measured here) | stage 5 |
| **Regular expressions** | none: the find bar has text, case and word placement (`FindOptions`) | if they come, per line (Swift's `Regex` takes a `String` or `Substring`, which a line is); a pattern that can span lines is matched over the text made whole (89 ms at 100 MB) | nothing now |
| **Highlighting** (`TextEditorHighlightSession`, the SPI `TextEditorText`) | each version a `String` with its own line starts, found incrementally from the last (B-ATTRED-45) or by a scan of the text | a version is the buffer (a retain) and its line index the tree's; `TextEditorText` gains `chunks` and a line's bytes as a `Substring` (a line across two leaves copied); `string` and `withUTF8(_:)` stay, made whole once a version on the highlighter's task, which an adapter should stop asking for | stage 6; tuitree's tree-sitter adapter moves to SwiftTreeSitter's read-callback parse (a chunk at a time), about a day there. The SPI promises nothing (A-ATTRED-10) |
| **Marks** (`EditorMarks`, the app's and a highlighter's) | UTF-8 ranges of a `String` the app states them with, found again by comparing texts | `TextBufferMark` ranges are UTF-8 already; the text is found again by its root | stage 6 |
| **Selection, clipboard, drag** (`TextEditorHandler+Clipboard`, `+TextDrag`) | the selection's text a `String` of the range; a paste spliced in | the range copied out of the tree (`O(selection)`); a paste is an insertion. Select All and Copy of 100 MB still makes 100 MB of text and its OSC 52 Base64, as today | stage 4 |
| **Undo** (`TextUndoHistory`, `TextEdit`) | edits, the newest step's text whole | B-CHUNK-6 | stage 4 |
| **The app's writes** (`TextEditorHandler+AppEdit`, `EditorWrittenText`) | a `memcmp` from each end, 4 KB at a time | shared subtrees skipped first (B-CHUNK-6) | stage 4 |
| **Accessibility** | none: TUI has no accessibility tree, and its accessibility modifiers are unavailable (`View+SwiftUIUnavailable.swift`) | nothing; if one comes, it reads the lines on screen, never the whole text | nothing |
| **`TextField`** | a `String`, short by nature | not in scope: no `TextField(text: Binding<TextBuffer>)`. A field holds a line or a few; a vertical field long enough to need a tree is a `TextEditor`'s job | nothing |
| **The attributed editor** (`AttributedTextSource`) | the `AttributedString` (a rope, edited in place, 6 µs) and a `String` of its characters beside it, spliced each key as a `String` editor's text is (the same 6.6 ms at 100 MB) | the characters could be a `TextBuffer`: then SwiftUI's own `TextEditor(text: Binding<AttributedString>)` costs under 1 ms a key at any size | stage 8, TEXT-BINDING-4. An attributed `TextBuffer` is not proposed: `AttributedString` is that already |

### B-CHUNK-8. Line styles, heights and alignment stay attributed-only

`EditorLineStyles`, line heights and paragraph alignment come from an
`AttributedString`'s attributes, which a `TextBuffer` has none of. A buffer
editor has the highlighter's styles and the marks, as a `String` editor has.

## 4. The stages

Each lane lands alone, with tests that fail with its change reverted, and an
A/B in a release build at 1, 16 and 100 MB (Stress's `bigtext` sessions at
`--scale 1`, `5` and `32`, and the `bigbuffer` sessions stage 4 adds), plus 512
MB where the target says "any size". Stages 2 to 6 are behind
`@_spi(TextBuffer)`, so a half-built editor is never public; stage 7 promotes
them.

| Stage | What | Tests | Target (release, p50) | Lane-days |
|---|---|---|---|---|
| 1 | This design | — | — | 1 |
| 2 | **The store**: `SummedTree`, `TextBuffer` (B-CHUNK-1 to 5), its API under SPI | a differential test against `String` over 2,000 random edits in every kind of line break, CRLF and multi-byte scalars at leaves' edges, versions held and dropped; `==` against `String`'s bytes; `Sendable` across tasks | an edit with the old version held ≤ 5 µs, a line's start ≤ 2 µs, `==` a key apart ≤ 5 µs, at 1 to 512 MB; built ≤ 0.6 ms a MB; memory ≤ 1.2× the text | 4 |
| 3 | **The seam**, a refactor: `EditorStorage` with `.string` alone, every reader through it (B-CHUNK-7) | the existing suite unchanged; `TUI_KEEP_BODIES=all` | the `String` editor within ±3% of before at 1, 16, 100 MB (`bigtext`, `bigtext-undo`, `bigtext-rich`) | 4 |
| 4 | **Editing a buffer**: `.buffer`, the SPI initialiser, edits, the layout, the caret and selection binding, undo and redo, the app's writes, the clipboard, drag; find and highlighting off for a buffer editor until 5 and 6 | the editing suites run over both backings (a parameterised fixture); a test that a key copies no more than a leaf and a path (counted allocations); `bigbuffer`, `bigbuffer-undo` in Stress | a key, Backspace, Return, a paste of 1 KB, an undo, a redo, each with its frame: ≤ 1 ms at 1, 16 and 100 MB; the type-check time of the Example's `TextEditor(text:)` calls within 2% | 5 |
| 5 | **Rows and find at any size**: `RowCounts` and `WrappedRows` on a `SummedTree`, the find bar over chunks, its matches in a `SummedTree` | the row and find differential tests over both backings; a query spanning a leaf's edge; Replace All | a key ≤ 1 ms at 512 MB; a key with the find bar open over 800,000 matches ≤ 1 ms at 100 MB; a find slice as today's | 5 |
| 6 | **Highlighting and marks**: sessions over buffer versions, the SPI's chunks, `TextBufferMark`, `TestHighlightSession` over a buffer | the seam's tests over both backings; tuitree's `SeamTests` against the new SPI | a highlighted key ≤ 1 ms at 100 MB with the JSON styler; a version taken ≤ 10 µs | 4 |
| 7 | **Public**: the SPI dropped, doc comments, a DocC article ("Editing very large texts"), the CHANGELOG, the API baseline, an Example page; Linux and Windows checks (no platform code is expected) | `EnvironmentVariableCoverageTests`, the DocC build, the API baseline | stage 4's and 5's numbers on the final build | 3 |
| 8 | **The attributed editor on the tree** (TEXT-BINDING-4) | the attributed suites | an attributed key ≤ 1 ms at 100 MB, less `AttributedString`'s own edit | 5 |

Stages 2 to 7 are about 25 lane-days, five weeks of one lane; stage 3 can run
beside 2, since it touches the editor and 2 a new file set. What the editor's
key costs after each, at 100 MB (release, with its frame):

| | A key | Where the rest goes |
|---|---|---|
| Today | 8.4 ms | the binding's copy 6.6, the line starts 0.3, the frame, the caret and the binding 0.7 |
| After 4 | under 1 ms | the frame 0.7 (to be profiled: some of it may grow with the document), the rows moved 0.17 |
| After 5 | under 1 ms at any size | the frame |

## 5. Risks

- **Two backings are two ways to be wrong.** Every reader's tests must run over
  both, or the `.buffer` arm rots unseen. The fixture that runs a suite over
  both is part of stage 4, not an afterthought; the `String` path stays the
  reference the differential tests check the tree against.
- **The frame's 0.7 ms at 100 MB is unexplained.** A caret move that edits
  nothing costs it, so something in a frame grows with the document (the scroll
  bar's row count, the lines' lookup, a pass over the marks). Stage 4 profiles
  it with `Tools/Profiling/` before claiming the target; if it is `O(n)`, it is
  a bug on the `String` path too.
- **Reading is slower.** A whole-text scan is 35% slower over chunks and a line
  is found in 1 µs, not nanoseconds. A frame reads a screen of lines (72 µs in
  the naive prototype, which looked each line's start up twice; a cursor
  walking the leaves will be a fraction of that). A first frame of a 100 MB
  buffer counts rows a slice at a time, as today.
- **Making the whole text a `String` costs 20 to 90 ms at 100 MB.** Anything
  that asks for `string` on the main actor (an app's `.onChange` that prints
  it, a highlighter adapter on the old SPI) brings back a cost larger than the
  one removed. The doc comment says so plainly, and the editor never asks for
  it.
- **Memory.** 14 to 20% over the text, plus the paths edits copied while old
  versions are held. Less than today, whose key holds the text two keys back
  and the undo's newest text beside the current one.
- **Load.** 26 ms a 100 MB from a `String`, on the main actor if the app builds
  the buffer there; 238 ms at 512 MB. Building off the main actor is the app's
  to do (the type is `Sendable`); `init(contentsOf:encoding:)` would halve the
  peak memory.
- **The highlighter SPI changes shape**, and tuitree's adapter with it (about a
  day there).

## 6. For the owner

#### TEXT-BINDING-2. What the app holds: a value or a reference?

The app needs a text it can keep in its model and bind to the editor. **(a) ★ A
value, `TextBuffer`, bound as `Binding<TextBuffer>`**, as SwiftUI binds an
`AttributedString` (B-CHUNK-1): `@State`, `@Observable`, `@Binding` and
`.onChange(of:)` work as for any value; snapshots cost a retain; `==` is cheap
where `@Observable` asks it; an app edits it with `replaceSubrange` and writes
it back. **(b) A reference the app owns** (`@Observable final class
TextBuffer`, `TextEditor(text: TextBuffer)` with no binding), as AppKit's
`NSTextStorage`: the app mutates it in place and observes it, but a view
initialiser taking a reference departs from SwiftUI's binding pattern, and the
editor would still keep value snapshots inside. **(c) Both**: (a), and a
reference wrapper over it for apps that want one, about 2 more days. *Until
answered:* stages 2 to 6 go ahead, since the store is a value inside either;
stage 7, which makes the API public, waits.

#### TEXT-BINDING-3. Does a `String` editor change?

A `TextEditor(text: Binding<String>)` copies the document each key because of
its binding, whatever TUI does inside. **(a) ★ It keeps its contiguous
`String`**, behind the seam's `.string` case (B-CHUNK-7): no change in memory
or speed, at the price of two backings, each reader tested over both. **(b)
Every editor reads a tree**, a `String` editor keeping one beside its `String`:
one reading path, but the document held twice (+114 MB at 100 MB), the tree
built at load (26 ms at 100 MB), and the key no faster, since the binding's
copy remains. *Until answered:* (a).

#### TEXT-BINDING-4. The attributed editor on the tree?

The `AttributedString` editor keeps a `String` of its value's characters,
spliced each key as a `String` editor's text is: about 8 ms at 100 MB, though
`AttributedString` itself edits in 6 µs. **(a) ★ After stage 7, put those
characters in a `TextBuffer`** (stage 8, about a week): SwiftUI's own
`TextEditor(text: Binding<AttributedString>, selection:)` then types in under 1
ms at any size, less `AttributedString`'s own edit and an `@Observable` model's
`==`, which its doc comment already shows how to drop. A large rich document
then needs no TUI-only API at all. **(b) Leave it on a `String`**: large
documents use `TextBuffer`, without attributes. *Until answered:* (b); nothing
is built.

#### TEXT-BINDING-5. Very long lines?

The tree makes a key cost its line, not the document. A document that is one
long line (minified JSON, a base64 blob) gains nothing: its one line is read,
segmented and wrapped whole after each key, as today: a key costs time that
grows with its line's length (not measured here). **(a) ★ Out of scope**: say
so in the article. **(b) Windowed lines**, read and wrapped a screen at a time
with graphemes resynchronised at ASCII bytes (B-CHUNK-5): about two weeks more,
after stage 7, touching the wrapping, the caret's column and find. *Until
answered:* (a).

## Stage 2, as built (2026-12-20)

The store, on `textchunks-design-1220`: `SummedTree`, `TextChunk` and
`TextBuffer` in `TUITextInput`, under `@_spi(TextBuffer)`, with a seeded
differential test of 2,400 edits against the same bytes in an array, and
`Stress --text-buffer`, which measures what the prototype measured. Release,
medians of 2,000 operations with the version before each edit held, two runs
at a load of 9 to 11 (the prototype's figure in brackets):

| | 1 MB | 16 MB | 100 MB | 512 MB | Target |
|---|---|---|---|---|---|
| A key, typing | 1.0–1.1 µs | 1.0–2.3 µs | 1.1–1.5 µs (1.4) | 1.5–1.6 µs (2.1) | ≤ 5 µs |
| A key, scattered | 1.0–1.2 µs | 1.4–1.6 µs | 1.8–3.9 µs (1.8) | 3.0–3.1 µs (3.7) | ≤ 5 µs |
| Backspace | 1.0–1.1 µs | 1.1 µs | 1.3–1.6 µs (1.2) | 1.7 µs | ≤ 5 µs |
| A line's start, by its number | 0.4–0.5 µs | 0.5 µs | 0.6–0.8 µs (1.0) | 1.2–1.3 µs (2.0) | ≤ 2 µs |
| The line holding an index | 0.4–0.5 µs | 0.5 µs | 0.6–0.7 µs | 0.8–0.9 µs | |
| `==`, a key apart | 0.4–0.5 µs | 0.5 µs | 0.6–0.7 µs (1.4) | 0.8–0.9 µs | ≤ 5 µs |
| Built from a `String` | 0.24–0.28 ms | 4.8 ms | 31–38 ms (26) | 192–269 ms (238) | ≤ 0.6 ms a MB |
| Made one `String` | 0.05 ms | 0.9 ms | 14 ms (89) | 58–73 ms | |
| Allocated beyond the text | +4% | +5 to 6% | +6 to 7% (+14%) | +7% (+20%) | ≤ 1.2× |
| A `String`'s key, for comparison | 0.08 ms | 1.3–1.4 ms | 8.6–9.1 ms (6.3) | 55–76 ms | |

Every target is met at every size. What building it changed of the design:

- **Chunks are filled to 3,031 bytes, not 3 KB.** A string's storage is its
  header, its terminating NUL and its text, and on macOS 15 Darwin's
  allocator gives 3,031 bytes of text 3,072 bytes and 3,032 bytes 3,584. At
  3 KB a buffer allocated 18 to 22% more than its text; at 3,031, 4 to 7%.
- **A node keeps its children's counts in its own array**, beside the
  children, as Zed's `SumTree` does. Read from each child instead, a search
  touched up to 16 objects a level, about 80 cache misses at 512 MB: a line's
  start took 1.6 µs there, and 0.8 to 1.2 µs after.
- **An edit's edges never part a CR from its LF.** The design says a chunk is
  never cut between them; an edit could still put an LF after a chunk ending
  in a CR, or remove what lay between them. Such an edit takes the CR or the
  LF in, so the chunks it makes keep both together.
- **Two kinds of edit.** One inside a chunk changes it in place, copying it
  and the path where shared, and splits it (and the nodes above, B-tree
  fashion) where it grows past 4 KB. Any other, across chunks or leaving one
  under 1 KB, rebuilds the tree from the subtrees either side, shared, and the
  new text's chunks, joined as xi-editor's rope joins them.
- **The index rules, which the design left open.** An index is a count of
  UTF-8 bytes. A change keeps every index before it; an index that falls
  inside a scalar (another buffer's, or this one's from before a change) is
  rounded down to the scalar's start; one past the end stops the program.
  Resolving a `RangeExpression` of indices needs a collection of them, so the
  buffer has an internal one of its scalars' boundaries.
- **`debugDescription` has no digit grouping** ("TextBuffer: 104857607 bytes,
  1850138 lines"), so it reads the same in every locale.

## Stage 3, as built (2026-12-20)

The seam, on `textchunks-seam-1220`, in two commits: a refactor that puts
every reader of the layout's text behind `EditorStorage` with its `String`
case alone, then the `TextBuffer` case and an arm for it in each reader.

**Its shape.** `EditorStorage` (`Focus/EditorStorage.swift`) is the enum
B-CHUNK-7 proposed, `.string(String)` and `.buffer(TextBuffer)`, and answers
the questions the readers ask of the bytes: the length, one byte, a line's
characters (`characters(in:)`; a line in one chunk is that chunk's substring,
uncopied), a run of bytes copied out, an edit's splice (`splicing`, the old
`EditorLayout.splicing` for a `String`, `replaceSubrange` for a buffer),
whether a known text is that splice (`isSplice`: `memcmp` for a `String`, the
splice made and compared by `==` for a buffer), and whether two texts are the
same (`hasSameBytes`, `isSameText`, each keeping the comparison its `String`
callers made before). The line index is `EditorLines`': `start(ofLine:)`,
`line(containingUTF8Offset:)`, `bytes(ofLine:)` and the count read the
`[Int]` of starts beside a `String`, and the tree's counts for a buffer.
`EditorLayout.lineStarts` is gone, so nothing indexes the array but the
layout's own edit (its splice of the starts) and `RowCounts`' ASCII pass, both
a `String`'s. Through the seam now: the layout's construction, its edit
(`replacing`, `laidOut`), an undo's and an app's byte edit (`lines(after:)`,
`replacing(known:)`), line reading, the caret's UTF-8 positions, row counting,
the find bar's search and its carry through edits, the marks' edits and
lines, the highlighting's edit description, and the clipboard's selected text,
which reads lines.

**A buffer's layout** (`EditorLayout(buffer:)`) keeps no line starts and no
character starts; it learns its kinds of line break from its carriage returns
(`memchr` over the chunks) and the tree's count of breaks, so a text with no
CR costs one `memchr` pass. A key's edit splices the replaced lines' bytes
into the buffer and moves nothing. `EditorStorageSeamTests` drives a test's
editor (`SeamEditor`) over a `String` and a buffer side by side through typing,
Backspace, Delete, caret moves, an undo's splice, the find bar's matches carried
through every edit and rows at two widths, over LF, CRLF and CR texts of
several chunks, each step checked against the other backing and the text laid
out afresh. It found one bug on the way: the find bar's next line start, read
from a buffer, counted from an offset inside a scalar while the chunks were
read from the scalar's start.

**The `String` editor's speed** (release `Stress`, main 1c103f58e against the
seam's tip, `Tools/Profiling/ab_bench.py`, paired and randomised, CPU a frame;
`bigtext` at `--scale` 1, 5 and 32 is 3.2, 16 and 102 MB of JSON):

| Session | Size | Main, µs a frame | Seam, µs a frame | Change (95% CI) |
|---|---|---|---|---|
| `bigtext` (a key, its frame) | 3.2 MB | 854 | 855 | +0.1% (−0.8, +1.3) |
| `bigtext-undo` | 3.2 MB | 890 | 897 | +0.9% (−0.7, +1.6) |
| `bigtext-rich` (attributed) | 3.2 MB | 1,114 | 1,116 | −0.1% (−1.7, +0.9) |
| `bigtext` | 16 MB | 1,157 | 1,161 | +0.0% (−0.1, +1.5) |
| `bigtext-undo` | 16 MB | 1,250 | 1,269 | +0.7% (−0.9, +3.0) |
| `bigtext-rich` | 16 MB | 2,119 | 2,084 | −0.9% (−5.9, +5.1) |
| `bigtext-rich` | 12.8 MB (`--scale 4`) | 1,834 | 1,822 | −2.0% (−2.7, +1.0) |
| `bigtext` | 102 MB | 6,915 | 6,758 | −2.7% (−7.6, +4.5) |
| `bigtext-undo` | 102 MB | 7,378 | 7,379 | −3.1% (−6.0, +6.5) |

Every one is "indistinguishable", ten paired reps each, at a load of about 6.
`Stress` has no 1 MB size (its `--scale` is a whole number of 40,000-record
documents); the debug `TUI_EDITOR_TIMING_KEYS=7` run of main at 1, 16 and
100 MB (a character 2.6, 5.2 and 18.4 ms, an undo 4.2, 7.7 and 25.4 ms, a redo
4.4, 7.8 and 26.5 ms, medians) is the baseline for stage 4's own.

**The idle frame.** The design's 0.7 ms "with nothing edited" is a caret move's frame,
and it does not grow with the document. `Stress --session bigtext --trace`,
release main, 400 steps: a move (one to three arrow keys and their frame)
648 µs at 3.2 MB and 693 µs at 102 MB (p50; minimum 484 and 490), and an app's
jump of the caret 1.33 and 1.27 ms. The debug timing test agrees: an idle
frame 2.6, 1.9 and 2.5 ms at 1, 16 and 100 MB. Every per-frame check of the
text answers from its storage's identity (`TextEdit.sameBytes`, `String ==`),
and the scroll bar reads the row counts' totals. So it is the editor's fixed
cost of drawing a 100 × 40 screen, not `O(n)`, and not in the seam's path;
nothing was changed. A key at 102 MB is still 7.3 ms (p50; 0.88 at 3.2 MB):
the binding's copy, which stage 4 removes for a buffer.

**What stage 4 must know.**

- **The handler still holds a `String`.** About 27 sites read the layout's
  `text` (or an edit's) to compare with `Binding<String>`'s value, to write
  it, or to hand it to the highlighting session's SPI (`TextEditorHandler`,
  `+Writing`, `+AppEdit`, `+Highlighting`, `+Marks`, `TextSelection+Handlers`,
  `TextEditor+FirstLayout`, `EditorHighlightHarness`). For a buffer `text` and
  `Edit.text` make the whole document a `String`: each must become a storage
  comparison or a buffer write before a buffer is bound.
- **Character offsets are a `String`'s.** A buffer's layout has no
  `characterStarts`, so `position(ofCharacter:)`, `characterOffset(of:)`,
  `offset(of:in:)`, `index(atOffset:in:)` and the attributed paths would trap
  on one; the buffer's selection goes through `positions(ofUTF8:)` and
  `utf8Offset(of:)`, which read the tree.
- **Not yet through the seam:** the app's write (`edit(writing:)` takes a
  `String`; a buffer needs B-CHUNK-6's shared-subtree diff), the undo history
  (`EditorUndoText` needs a `.buffer` case), a mixed-break text's joined write
  (`writeJoined` makes a `String`), and the highlighting session's SPI (stage
  6).
- **Slow but correct over a buffer, for stage 5:** rows are counted a line at a
  time from each line's characters (the ASCII pass needs the array of starts),
  and the find bar copies each slice and each edited region out as a `String`.
  `EditorLayout(buffer:)`'s carriage-return pass is `O(n)`; a CR count in
  `TextSummary` would make it `O(1)`.

## Stage 4, as built (2026-12-20)

Editing a buffer, on `textchunks-binding-1220`, in ten commits: three
refactors that make room (`EditorLayout`'s line-break finders moved to a file
of their own; `UndoableText` asked for byte edits rather than a `String`; the
handler's binding read and written as `EditorStorage` through
`EditorTextBinding`, its `String` case alone), the feature, and Stress's two
sessions with the refactor of `bigtext-undo` they share keys through, then
two doc comments corrected, this record, and a fix the solver-scope guard
asked for (`TextBuffer`'s chunk comparison, two nested `withBytes` closures
whose inferred types took the type checker past its threshold; with their
types stated and the comparison a function of its own it passes).

**The API.** Both behind `@_spi(TextBuffer)`:
`TextEditor.init(text: Binding<TextBuffer>, selection: Binding<TextBufferSelection>? = nil)`
(`Views/TextEditor+TextBuffer.swift`), and `TextBufferSelection`
(`TextBuffer/TextBufferSelection.swift`), the shape of `TextSelection`:
`init()`, `init(insertionPoint:)`, `init(range:)`, `init(ranges:)`, an
`Indices` enum of `.insertionPoint` and `.ranges(RangeSet)`, `indices(in:)`
and `affinity(in:)`. An index past the buffer's end reads as a caret at its
end, as a `String` editor reads a stale `TextSelection`. The Example imports
no SPI, so its `TextEditor(text:)` calls never see the new initialiser and
their type-check time cannot move; nothing was measured there.

**How a key reaches the buffer.** `EditorTextBinding` gained `.buffer`;
`write(_:)` hands the binding the buffer the editor spliced
(`EditorStorage.splicing`, `replaceSubrange`), which shares every chunk the
key did not reach with the version before. `TextBufferEditorTests` counts
it at the root: of a 150 KB buffer's children, all but the one the key went
into are the same nodes after the key.

**What tells two buffers apart** is `TextBuffer.sharedEnds(_:_:)`
(`TextBuffer/TextBuffer+Difference.swift`), B-CHUNK-6's walk: two walks
down the trees side by side, from the start and then from the end, passing a
node the two share at the same byte whole and going into nodes of two heights
the taller first; only chunks that differ are compared, by `memcmp` and then
a byte at a time. Two versions a key apart cost a path down each tree.
`sharedScalarEnds` draws the ends in to scalars. Four users:

- **The app's write** (`EditorLayout.edit(writing:)`): the layout's splice of
  a buffer the app edited, as a `String`'s was spliced, so an app's append to
  a 102 MB buffer costs the append.
- **The caret through the app's write** (`AppTextEdit(from:to:)` over
  buffers): the bytes changed, rounded out to characters by reading only the
  lines the change touches (`CharacterEdges(_ buffer:)`), since a buffer
  knows no characters.
- **Undo** (`EditorUndoText.buffer`, `EditorUndoEdit.plain` between buffers):
  a step is a `TextEdit` of bytes, as a `String`'s is; reverting or applying
  it splices the buffer after checking the bytes it expects are there
  (`Focus/TextEdit+TextBuffer.swift`). The newest step's text is a version
  of the buffer, which shares its chunks, so it counts as no bytes kept.
- **Carrying undo through the app's write** (`preservesTextUndo`), by the
  `byteEdit(to:)` and `applying(_:)` the protocol now asks for.

**The selection** is exchanged in UTF-8 offsets: `selectionOffsets` reads
`utf8Offset(of:)` for a buffer and `characterOffset(of:)` for a `String`, and
`exchangedSelection` holds whichever its binding counts in. A find match is
selected by its bytes (`select(utf8:)`), before the editor has drawn too.

**Mixed line breaks.** A text with two kinds of break is written back, as a
`String` editor writes it, with the lines joined by the edit's own ending:
`writeJoined` builds that one `String` and then a buffer of it, once; the
text has one ending after, so later keys splice.

**Off for a buffer until stage 6:** an app's marks (`noteMarks`) and the
highlighter (`textEditorHighlighting`), both stated over a `String`. Find
works, through the seam (stage 5 speeds it). A redacted buffer editor builds
its hidden layout from the whole text, `O(n)`, only while redacted.

**The tests.** `TextBufferEditorTests` plays the same keys, clicks and app
writes into an editor of each kind, each in a harness of its own with its own
clipboard, through real frames, and checks after every step that the texts
are the same bytes, the screens the same rows and the selections the same
bytes: typing, Return, Backspace and Delete over wide characters, a flag and
a tab; Shift selections, a kill and yanks, a click; four undos and three
redos; copy, cut and paste, a CRLF paste among them; the app's writes above,
under and after the caret and a document replaced whole; a text of mixed
breaks; the find bar stepping both ways. With a key's write rebuilding the
buffer, the selection never published, or an undo step unapplied, all eight
tests fail (108 issues). The suite's other 1,071 tests pass unchanged.
There is no counted-allocation test: the root's shared children say the same
more simply.

**A key on a buffer costs the same at any size** (release `Stress` of the
branch's tip, `--session … --steps 1500 --trace`, CPU of each action and its
frame, p50 in µs; a key, Backspace and Return from `bigtext` and
`bigtext-buffer`, an undo and a redo from `bigtext-undo` and
`bigtext-buffer-undo`, the same keys in each pair):

| Action | 3.2 MB `String` | 3.2 MB buffer | 16 MB `String` | 16 MB buffer | 102 MB `String` | 102 MB buffer |
|---|---|---|---|---|---|---|
| A key | 866 | 534 | 1,062 | 562 | 7,870 | 564 |
| Backspace | 864 | 528 | 1,099 | 618 | 8,241 | 586 |
| Return (4 of each) | 1,580 | 981 | 1,854 | 1,070 | 10,529 | 1,322 |
| An undo | 887 | 719 | 1,613 | 609 | 8,694 | 603 |
| A redo | 902 | 708 | 1,162 | 627 | 10,601 | 592 |
| The session's mean frame | 845 | 596 | 1,163 | 643 | 7,696 | 640 |
| Peak memory, MB | 72.5 | 37.1 | 98.8 | 105.1 | 465.8 | 462.0 |

A key, Backspace, an undo and a redo are under the target's 1 ms at every
size, and the buffer's key at 102 MB is 14 times faster than the `String`'s.
**Return is not quite:** 1.07 ms at 16 MB and 1.32 ms at 102 MB, from four
Returns a run (p95 1.43 ms). A Return costs the `String` editor 1.7 times a
key as well, so most of it is the frame's (the rows below the caret move);
the growth from 0.98 ms at 3.2 MB was not profiled, and the row counts stage
5 puts in a tree are the first suspect. A 1 KB paste was not timed (below).

**The `String` editor is unchanged** (release `Stress`, main bd16f99fb against
the branch's tip, `Tools/Profiling/ab_bench.py`, paired and randomised, ten
reps, CPU a frame):

| Session | Size | Main, µs a frame | Branch, µs a frame | Change (95% CI) |
|---|---|---|---|---|
| `bigtext` (a key, its frame) | 3.2 MB | 812.8 | 815.0 | −2.0% (−3.3, +2.4) |
| `bigtext-undo` | 3.2 MB | 891.8 | 883.2 | −0.9% (−2.6, +1.4) |
| `bigtext-rich` (attributed) | 3.2 MB | 1,089.9 | 1,091.3 | +0.2% (−1.3, +2.3) |
| `bigtext` | 16 MB | 1,196.7 | 1,192.2 | −0.3% (−1.0, +0.3) |
| `bigtext-undo` | 16 MB | 1,351.2 | 1,340.6 | −0.6% (−1.4, −0.4), "faster" |
| `bigtext-rich` | 16 MB | 2,353.4 | 2,361.4 | +0.8% (−1.9, +4.0) |
| `bigtext` | 102 MB | 8,546.2 | 8,488.6 | +0.9% (−4.1, +4.2) |
| `bigtext-undo` | 102 MB | 8,182.6 | 8,181.9 | −0.5% (−3.4, +1.0) |

Every one is "indistinguishable" but the 16 MB undo's, a hair faster. The
3.2 MB rows are a second run at a load of about 3; the first, at a load of
34, agreed (−1.7%, +1.5%, −0.3%) with wider intervals (up to +11%).
`bigtext-rich` at 102 MB was left out, as stage 3 left it out: its paired runs
take four minutes a rep, and the run was stopped at 40 minutes.

**What stage 5 must know.**

- **Find over a buffer is correct and slow.** The bar searches through the
  seam a slice at a time, copying each slice out as a `String`, and carries
  its matches through each edit; `bigtext-buffer` with the bar up is not a
  session yet. Stage 5's `bigtext-buffer-find` should be.
- **Rows are still counted a line at a time** from each line's characters
  over a buffer (the ASCII pass reads the `String`'s line starts), so a first
  frame of a 102 MB buffer counts its rows over many frames, as before.
- **`EditorLayout(buffer:)` still scans for carriage returns**, `O(n)`, when
  a layout is made afresh: at a document replaced, not at a key, which
  splices. A CR count in `TextSummary` would make it `O(1)`.
- **The app's `TextBufferSelection` can be left past the end** of a shorter
  document the app wrote, as a `String` editor leaves a `TextSelection`; both
  read it as a caret at the end and write it back only when the caret moves.
  Fixed on `selpastend-1220`: both editors, and `TextField`, write the
  selection they carried through the app's edit back to the binding once the
  frame is drawn (`exchangeSelectionWithApp(context:)`), and one the app writes past the
  end is written back clamped (`ShorterTextSelectionTests`).
- **An app's write reads the lines it touches whole.** The caret is carried
  through it by rounding the change to characters in a copy of each line it
  reaches (`CharacterEdges(_ buffer:)`), so on a document of one 10 MB line
  an app's write costs the line, twice; a key, which the editor makes, does
  not. Rounding within a few scalars of the offset would make it `O(1)`.
- **No 1 KB paste was timed.** A paste is a splice like a key, of 1 KB, so it
  should cost about what Return does; stage 5's sessions could add one.

## Stage 5, as built (2026-12-22)

Rows and find over a buffer, on `textchunks-rows-1222`, in eleven commits.

**The line-break kinds** come from the tree: `TextSummary` counts line feeds
and carriage returns beside the breaks (a CRLF is one break and one of each),
so `lineBreakKinds(of:)` subtracts and `EditorLayout(buffer:)` reads no text.

**Rows are counted from bytes** (`Focus/BufferRowCounter.swift`), a chunk at a
time: `memchr` finds each line's break, a line of ASCII with no tab or feed is
one cell a byte and is told in the chunk, and only one that is not, or that
lies across chunks, is made a string. A chunk whose summary has no non-ASCII
and whose bytes hold no tab or feed says so for all its lines at once.

**The rows' starts are a tree of runs** (`Focus/RowRun.swift`): each run the
row counts, not the starts, of 128 to 512 lines (filled 384), as `UInt32`s;
the summary is lines and rows. A key changes one run and the path to it
(`replaceRows(ofLines:with:)`), and the tree is a value, so an undo's or a
memo's copy shares the rest. `RowCounts` holds the array for a `String` or the
tree for a buffer and answers `start(ofLine:)`, `line(ofRow:)` and
`mapped(_:)` (what `spaced(by:)` makes) over either.

**Find** (`Focus/BufferFind.swift`) searches a query of one line in the chunk
its lines lie in: all of a chunk of ASCII at once, by its bytes, where its
summary says it is one. Only a line that lies across two is copied out. A query
with a line break is searched for in runs of 64 KB of whole lines copied out,
each with as many lines after it as a match has breaks and one more, and a
match past the run left for the next. Both search with what a `String`'s
slices are searched with (`asciiSearch`, `foundationSearch`).

**Matches are a tree of runs** (`Focus/FindMatchList.swift`): 64 to 256
matches a run (filled 192), each match placed from its run's start; the summary
is the bytes the run covers and how many matches it holds, so match `n` and the
first match after an offset are each one walk down. `FindMatchSet.matches` is
a `FindMatchList`, `.array` for a `String` and `.tree` for a buffer, and its
bytes are how far the search has reached.

**A match with a line break is carried too** (`Focus/FindMatchSet+Buffer.swift`),
where a `String` searches its whole text again after each key. The search starts
as many lines above the edit as a match has breaks, and goes on past it, twice
as far each time, until it stands where the search of the text before stood: from
there the texts are the same and so are the matches. In a run of line breaks,
"\n\n" a key shifts every pair to the run's end, and the search reads that far.

**An app's write is rounded in a few scalars**
(`TextBuffer.characters(around:)`): 32 bytes each way, further only where no
certain edge is found. An edge is certain between two scalars that are two
characters on their own, the first neither a joiner nor a mark, after which
what came before it would count. A long run of flags has none, and is read
whole.

**The find bar's options are kept through a key** (`Views/FindOptionsRow.swift`),
for either backing. With the bar up a key cost about three times one without it,
at any size: the options row was measured in both its shapes and drawn for each.
It is `Equatable` by the options it shows, and holds their value and functions
for the live ones. A `Binding` in it would have it measured again after the app's
write of the text, as the memo cannot tell one unchanged; that was tried, and
gained nothing.

### Where it differs from the design

- The leaves hold counts, not starts; the design said "row counts" in one
  place and "first rows" in another. A count never moves.
- A query with a line break is not scanned "with the last `count − 1` bytes of
  each leaf carried": Foundation folds case and marks, so a match's length is
  not the query's. Its line breaks are, so the overlap is counted in lines.
- A frame's slice of a buffer for such a query is a slice, where a `String`'s is
  the whole text.
- Replace All reads every match out of the tree as an array, once, and makes
  each replacement in the tree from the last back.

### The tests

Each compares a buffer with a `String` of the same text, over random texts and
edits, and was seen to fail with the fault it is there for planted:

- `BufferRowCountTests`: every line's rows against its layout's at five widths
  and in every kind of line break, in texts with wide glyphs, tabs, feeds,
  flags and marks, and all-ASCII ones; lines cut at a chunk's edge. (A carried
  line cut short; a chunk's tab ignored.)
- `BufferRowTreeTests`: every question the editor asks of its rows, through
  random edits, part counted and whole; runs never too short or too long; a key
  shares the other runs. (A line's rows within its run dropped; a run left too
  short.)
- `BufferFindTests`: the matches of 15 queries in every option, one line and
  several. (The overlap dropped; a line across chunks dropped.)
- `BufferFindCarryTests`: matches carried through random edits, with the search
  part done and done. (The search not gone on after an edit; begun too late; a
  match reaching past where it begins ignored; a run left too short.) Its first
  form passed with the search not gone on: a line break typed into a run of them
  is told as one put in at the run's end, which moves no pair, so what parts two
  runs has to go, or come, to shift the pairs after it.
- `TextBufferCharactersTests`: the characters about every byte of a text of
  marks, joiners, flags, conjuncts and Hangul, and an app's edit rounded as a
  `String`'s. (A mark taken for a certain edge.)
- `TextBufferEditorTests` plays Replace and Replace All, and an undo, into both
  editors. `FindBarWorkTests` counts the bodies of a key's frame with the bar up.

### The numbers

Release `Stress`, 120 by 40, a frame included. The machine ran about 1.45 times
slower in the afternoon than in the morning (the same binary's key: 493 µs, then
733), so only numbers in one table were measured together, and the base is this
stage's: `dffbb0db7`.

**A key and a Return** (p50; 6,000 steps, 1,500 at 3.2 MB):

| Size | Key, base | Key, now | Return, base | Return, now |
|---|---|---|---|---|
| 3.2 MB | 717 µs | 722 µs | 1,299 µs (4 of them) | 1,205 µs (4) |
| 102 MB, four paired rounds | 713 to 723 | 718 to 730 | 1,116 to 1,532 (13 a round) | 1,122 to 1,311 (13) |
| 512 MB | 731 | 748 | 2,082 (25) | 1,312 (25) |

- **A key is under 1 ms at 512 MB, as it was before this stage**: the arrays of
  rows were moved by a Return, not by a key that keeps its line's rows, and the
  tree costs a key 1 to 2%.
- **A Return no longer grows with the text.** In a session of little else (993
  Returns, the key 614 µs) it is 917 µs at 102 MB and 925 at 3.2 MB: under the
  1 ms asked. Among keys, at the afternoon's speed, it is over it. A sample at 102
  MB puts 79% in the frame (22% in drawing the rows below the caret, 18% in the
  scroll bar, drawn again as the count of rows has changed) and 3% in the
  editor's handling of the key.

**A key with the find bar up over 800,000 matches** (63 MB, three paired rounds):
2,744 to 2,752 µs before the options row was kept, 1,518 to 1,525 after. **That
misses the 1 ms asked**, by the frame: 28% of a sample is the editor's, most of it
tinted rows drawn, and 21% measuring. It is the same at 3.2 MB (1,029 to 1,045 µs
in the morning).

**A find slice** (1 MiB of 100 MB, p50, one run at a load of 24):

| Query | `String` | `TextBuffer` | Matches |
|---|---|---|---|
| "ok" | 0.83 ms | 0.62 ms | 1,280,000 |
| "size" | 0.84 | 0.71 | 1,280,000 |
| "e" | 9.86 | 1.60 | 6,880,454 |
| "the" | 0.55 | 0.61 | 0 |
| "Zq" | 0.25 | 0.31 | 0 |
| "é" | 285 | 185 | 0 |
| "the\nthe" | the whole text at once | 108 | 0 |

A buffer's slice is the slower by 0.06 ms where nothing is found: what the walk
over some 340 chunks costs.

**A paste of 1 KB** at 102 MB: 1.54 ms, its undo 1.32, its redo 1.26; a key's
undo 0.76 and redo 0.75. **Peak memory** at 102 MB is 468 MB, at 512 MB 2.3 GB.

**The `String` editor** (`Tools/Profiling/ab_bench.py`, base against now, `--scale
1`, twelve reps, CPU a frame):

| Session | Base | Now | Change (95% CI) |
|---|---|---|---|
| `bigtext` | 863.2 µs | 863.5 µs | +0.1% (−1.4, +0.6) |
| `bigtext-undo` | 922.9 | 927.5 | +0.3% (+0.2, +1.3) |
| `bigtext-rich` | 1,171.8 | 1,170.5 | −0.6% (−0.9, +0.2) |
| `bigtext-find` | 2,937.6 | 1,668.8 | −42.9% (−43.4, −42.6) |

### What stage 6 must know

- **Marks and the highlighter are still off for a buffer** (`noteMarks`,
  `textEditorHighlighting`), as stage 4 left them. The find bar's tints are
  not marks: they read `FindMatchSet.matches(touching:)`, one walk down the tree
  a line on screen, and marks held in runs placed from their run's start, as
  `FindMatchRun` is, would cost a key no more than the matches do.
- **`SummedTree` has all a run of anything needs:** `leaf(where:)`,
  `modifyLeaf(where:_:)`, `replace(_:with:)` and a cursor. A leaf must be of
  length 1 or more: the builder drops an empty one.
- **A version is cheap to hold and to compare**, and `TextBuffer.sharedEnds`
  tells what changed between two in the paths they do not share, so a session can
  be handed buffers and find each edit itself.
- **A line is read in place where it lies in one chunk.** A highlighter's
  reader should take chunks, and copy a line only across an edge, as
  `BufferFind.searchLines` does.
- **Left slow.** Replace All of 1,280,000 matches in 100 MB makes each
  replacement in the tree: 0.69 s against a `String`'s 0.06 (one run, under load;
  the replacement alone, not the editor's). Building the new tree in one pass,
  from the pieces between the matches, would mend it. Counting a slice of rows
  takes 1.4 times a `String`'s at 40 columns and 2.3 times at 99 (2.7 ms).
- **A query Foundation has to search for** ("é", or one with a line break) holds a
  frame for 100 to 300 ms a slice, over either backing. A slice bounded by time
  rather than bytes would not.

## For a future reader

- **The prototype** was about 600 lines in a scratch package outside the repo
  (not kept): a persistent B-tree of `[UInt8]` chunks (fill 3 KB, at most 4 KB,
  16 children, summaries of bytes and LFs, copy-on-write by
  `isKnownUniquelyReferenced`), a piece table with its pieces in an array and
  the added text in one shared append-only buffer, and swift-collections'
  `BigString`, at tag 1.3.0, the last before its availability moved to macOS 26
  (`@available(SwiftStdlib 6.2)` from 1.4.1; this machine runs macOS 15.8).
  Release build through `slot.py`, run alone, three times: the 100 MB numbers
  moved by up to 2× between a run at a quiet moment and one at a load of 19,
  and the tables give both where they differ. The 512 MB run measured the rope
  and the line starts alone.
- **What it left out:** deletions that empty a leaf (no merging), the
  CR-before-LF rule, the non-ASCII count, and leaves as `String`s; stage 2
  builds those. Its `string` was slow (89 ms against `BigString`'s 19 ms at 100
  MB): it copied chunk by chunk through a closure into a string it then
  validated.
- **Sources.** VS Code's piece tree: "Text Buffer Reimplementation", the VS
  Code blog, 2018-03-23. Ropey's chunking rule: its source, `crlf.rs` (a valid
  split point is a scalar boundary not inside a CRLF pair), 1.6.1. Zed's
  `SumTree`: "Zed Decoded: Rope & SumTree", the Zed blog, 2024-04-23. Unicode's
  grapheme rules: UAX #29, "Grapheme Cluster Boundary Rules" (GB3 to GB9b).
  SwiftUI's initialisers: the macOS 26.2 SDK's `SwiftUI.swiftinterface`.

## The record

### Q1219-TEXT-BINDING-1 (c). A chunked text model behind a TUI-only initialiser: the design (2026-12-20)

*`TextBuffer`, `TextBufferSelection`, `TextEditor(text: Binding<TextBuffer>,
selection:)`, `SummedTree`, `EditorStorage`*

The owner, answering Q1219-TEXT-BINDING-1: (c), build a chunked model behind a
TUI-only initialiser, in stages. Stage 1 is this design: a value-type rope of
UTF-8 chunks bound as SwiftUI binds an `AttributedString` (B-CHUNK-1 to 3), its
store chosen by measurement against a piece table, a gap buffer and `BigString`
(B-CHUNK-4 to 6), the editor's readers behind a seam with a `String` backing
and a tree backing (B-CHUNK-7, 8), seven lanes, and TEXT-BINDING-2 to 5 put to
the owner.
