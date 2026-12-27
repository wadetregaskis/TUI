# Text fields and the wrapping editor

*How TUI's text controls came to behave as macOS's: a vertical text field, a
newline from the keyboard, line limits, one-range selection, the wrapping
editor's keys and caret, the find bar, Ctrl-U, a drag selection kept to a
bordered container, rich-text editing, and what a key costs in a large
document. Ids: B62 to B65, B62-FULLER, B63-CTRLJ, B63-KITTY, B-D4X-10 to 12,
B-D4X-16, D4X-FULLER, B81, A-TEXT2-1, B-TEXT2-1, B-TEXT2-2, TEXT2-INTERIOR,
A42, A42-Q8, EDITOR-SPLICE, EDITOR-FIRST, EDMEM-1, EDMEM-2.*

## In short

A vertical `TextField` is a field that wraps, not an editor. A newline is
Option-Return where the terminal sends it, Ctrl-O everywhere, LF read as
Ctrl-J, and Ctrl-Return (under the kitty protocol) an app's handler, then a
context menu, then U+2028 in a vertical field or `TextEditor`. The wrapping
editor's vertical keys follow `NSTextView`. Ctrl-U is readline's
`unix-line-discard` in every text control. A drag selection begun inside a
bordered container keeps to its interior, and widens to the pane when it goes
well past it. The find bar opens on Ctrl-F. Rich-text editing (A42) is
decided and not started.

## How it unfolded

1. **2026-10-04, A42:** build rich-text editing (not started; A42-Q8 recorded
   on 2026-10-24: bold, italic and underline through the context menu, chords
   only through `TextFormattingCommands`).
2. **Lanes for B62 to B65 and D4X** shipped the fields and the editor; B81's
   find bar was built on 2026-10-19.
3. **2026-10-23 to 26, the owner on newlines:** LF is Ctrl-J (B63-CTRLJ,
   built 2026-10-26); Ctrl-Return's chain (B63-KITTY, built 2026-10-26).
4. **2026-10-24, lane TEXT2** built the owner's items of 2026-10-23: Ctrl-U,
   the selection kept to a container (A-TEXT2-1's widening built for the owner
   to try, lane SELWIDEN).
5. **2026-10-26, TEXT2-INTERIOR:** the containment's cost (`modifiers` +6.4%,
   `dashboard` +3.7%) is accepted, the default kept, and an attempt to cut it
   asked for. **Not yet made.**

## Where it stands

Shipped as the record says. **Owed:** TEXT2-INTERIOR's optimisation; the
per-caret lean at a wrap (B-D4X-16, settled with D4X-FULLER on 2026-10-18);
B65's several ranges, after A42's first stage; A42 itself.

## For a future reader

- **A key in a large `TextEditor` costs its lines, not the document** (EDITOR-SPLICE, 2026-11-15, below), and its
  lines are held as UTF-8, not as arrays of `Character` (EDMEM-1, 2026-11-22, below), and an ASCII line is wrapped and
  drawn from its bytes, a one-row line's wrapping keeping no arrays (EDMEM-2, below).
- **Every `NSTextContentType` is spelled**, free-text types filter nothing, and a `TextEditor` filters as a field does (B-PARITYMISC-2, below).

## The record

### B62. A vertical `TextField` is a text field that wraps, not an editor with a field's chrome

*`TextField.init(_:text:axis:)`, `TextField.init(_:text:prompt:axis:)`,
`TextField.init(text:prompt:axis:label:)`*

**What shipped.** On `.vertical` the field soft-wraps its text over rows and
grows a row at a time as it is typed. Measured on macOS 15.8: with no line limit
it grows without end; `lineLimit(2)` stops it at two rows;
`lineLimit(3, reservesSpace: true)` keeps three and `2...4` two; an empty field
grows to show its whole prompt; a field on one line ignores the limit. At its
cap the field scrolls to keep the caret's row in view; unfocused it shows its
first rows. The wrap is the macOS text system's: after a run of spaces, which
hangs at the end of the row it breaks (`"aaa bbb ccc "` then `"ddd"`), between
the characters of a word too long for a row, and at every newline. The last
cell of a row is kept for the caret, so text wraps one cell short of the
field's edge.

**Why on the field's machinery.** A vertical `TextField` in SwiftUI is the same
AppKit field editor as one on a single line (measured: the first responder is
`_SystemTextFieldFieldEditor` on either axis). Return and Shift-Return submit
and insert nothing; the Emacs chords are the field's. So it is built on
`TextFieldHandler`, whose caret is a character offset — the natural coordinate
of a wrapped layout — and keeps every key a text field has: Ctrl-V pastes,
Ctrl-U erases, Shift-arrows select, a submit-less field lets Return through to
a dialog's default button, suggestions and content types work. The editor's
handler would have brought the editor's map instead: Return inserting a newline,
Ctrl-V paging, no keyboard selection. What a field on one line had no use for
is added, each measured on macOS 15.8:

| Key | In a vertical field |
|-----|---------------------|
| Up / Down, Ctrl-P / Ctrl-N | a row, keeping the column through short rows; off the first row Up goes to the start, off the last Down to the end |
| Shift-Up / Shift-Down | extend the selection a row |
| Ctrl-A / Ctrl-E | the start / end of the caret's line (Cocoa's paragraph commands); they keep the key from an app's shortcut, since Home and End go to the ends of the text |
| Ctrl-K | to the end of the line; at its end, the newline |

**Where TUI chose, unmeasured.** A combo box's `▾` sits on the first row,
and Down opens the suggestions only from the last row (above it Down moves a
row). Page Up and Page Down only scroll a SwiftUI vertical field, leaving the
caret where it was (measured); TUI's field scrolls only to follow its caret,
so it has nothing for them to page, and leaves them to the view around it.

**The fuller version:**

- **The caret's lean at a wrap, per caret.** Where a row wrapped, one offset is
  both the end of a row and the start of the next. TUI draws the caret by
  `\.textSelectionAffinity`, and `.automatic` at the start of the later row.
  macOS keeps a lean per caret (measured): an arrow key leaves it downstream,
  as TUI draws it, but typing, a click and Ctrl-E leave it upstream, at the
  end of the earlier row. The two draw the same offset in different places, and
  the next character typed goes to the same place either way. About half a day
  to track the lean through each kind of motion, after measuring the motions
  not yet measured (deletion, Up and Down, Home and End). **Built 2026-10-27**
  (D4X-FULLER, below B-D4X-16).
- **A scroll indicator** while the text is taller than the field, as the
  editor draws one. A field on one line shows no indicator for its sideways
  scroll either. Half a day, mostly finding a column for it: the margin cell is
  the caret's.
- ~~**The wheel.**~~ Built 2026-10-19 (lane TEXTEDIT, B62-FULLER): the wheel
  scrolls a capped field's rows, and a `TextEditor`'s text, three rows a tick,
  and leaves the caret where it is, as a Mac text view does. A key or a click
  brings the view back to the caret, and a tick at either end goes on to a
  scroll view around it.
- ~~An Example page section~~ with a vertical field: shipped 2026-10-18 (lane
  PARITYMISC), on the Text Input page.

### B63. A newline from the keyboard: Option-Return where the terminal sends it, Ctrl-O everywhere

*Part of `TextField.init(_:text:axis:)` and the other `axis:` forms*

Measured on macOS 15.8, in a vertical field:

| Key | SwiftUI |
|-----|---------|
| Return, Shift-Return, keypad Enter | submit (`onSubmit`), insert nothing, select all |
| Option-Return | inserts a newline, caret after it (`insertNewlineIgnoringFieldEditor:`) |
| Ctrl-Return | inserts U+2028 LINE SEPARATOR (`insertLineBreak:`) |
| Ctrl-O | inserts a newline, caret before it (Cocoa's open line) |
| Ctrl-J, Ctrl-M | nothing |

What a terminal delivers decides what TUI can honour:

- **Option-Return** arrives as ESC CR where the terminal sends Option as Meta
  (Terminal.app with "Use Option as Meta Key", iTerm2 with Option as Esc+, and
  the terminals whose own setting does the same). TUI inserts a newline
  for it. Without Meta it is a plain CR, indistinguishable from Return, and
  submits.
- **Ctrl-O** is byte 0x0F from every terminal. TUI opens a line, as macOS
  does. This is the route that is always there: Ctrl-O, then Ctrl-F (or Right)
  past the newline.
- **A paste** keeps its line breaks, each as one newline whatever the
  clipboard used.
- **Ctrl-Return and Shift-Return** arrive as a plain CR from every terminal
  that does not speak an extended keyboard protocol, so they submit. Ctrl-Return
  would be U+2028 in SwiftUI.

**Shipped since (owner ruling B63-CTRLJ, 2026-10-26): Ctrl-J is a newline in
a vertical field on every terminal.** The parser reads LF as Ctrl-J and CR as
Return; a field on one line lets the chord through, and a Ctrl-J that nothing
takes goes round the chain again as Return, so it submits there as it always
did. Automation that means Return sends CR, as the repository's own PTY
harnesses do. Test: `VerticalTextFieldTests.controlJ`.

**The fuller version, as it was written:**

1. **Ctrl-J as newline-and-advance on every terminal.** LF (0x0A) is Ctrl-J,
   and only Ctrl-J sends it in raw mode, where the Return key sends CR. Today
   the input parser reads LF and CR alike as `.enter`. Reading LF as its own
   key would make Ctrl-J deliverable everywhere — it is the newline key of many
   terminal chat and prompt tools. About half a day with the tests. The risk
   is any path that delivers LF for Return (none known with `ICRNL` off, but a
   multiplexer or a serial line would need checking), where every Return would
   insert a newline instead of submitting. It also bears on the kitty keyboard
   protocol (A4, shipped 2026-10-05), which frees Ctrl-J among other chords.
2. **Shift-Return and Ctrl-Return** wherever the kitty keyboard protocol is
   negotiated, where they arrive as themselves. Possible now that the
   protocol has shipped (A4, 2026-10-05).

**Ctrl-Return, shipped since (owner ruling B63-KITTY, 2026-10-26).** Where the
terminal sends it as itself (the kitty keyboard protocol; every legacy encoding
sends a plain CR, which stays Return), it goes as macOS layers it: to the app's
handlers and shortcuts first (an app's ⌘↩ is Ctrl-Return under
`.commandKey(.control)`); then to a context menu, as macOS's Control-Return
"Show contextual menu" — an app's `.contextMenu` answers it, and with no text
input focused it goes round as Shift-F10 so a list's or a tab's row menu opens,
but a text control's own editing menu does not answer it; then to a vertical
`TextField` as a line separator (U+2028, the text system's `insertLineBreak:`);
and otherwise as Return. A `TextEditor` puts in a newline for it, not U+2028:
the editor keeps its text as lines joined by newlines, where a separator would
neither break the row nor survive the next write. On macOS the terminal itself
may keep the chord for its own menu; nothing relies on it alone. Tests:
`ControlReturnTests`.

### B64. `lineLimit`'s range forms ship, reversing their omission

*`View.lineLimit(_:)` with `ClosedRange<Int>`, `PartialRangeFrom<Int>`,
`PartialRangeThrough<Int>`*

The compatibility doc omitted the three range forms because no terminal text
control grew to be sized by them. The vertical field does, and SwiftUI documents
them for a `Text` as well: the lower bound is a floor and the upper a cap, as
`reservesSpace:` and the limit are. `Text("one").lineLimit(2...4)` keeps two
rows and long prose stops at four; `lineLimit(...2)` is `lineLimit(2)`. Listed
because it reverses a recorded omission. (The parity tool counts a function's
overloads under one name, so these were never in its gap list.)

They are stored without widening every `Text`: a range that reserves nothing,
or exactly its cap, is the existing `.lines` case, and the rest a new
`LineLimit.range` whose bounds are 32-bit, so `LineLimit` stays nine bytes.

### B65. A text field's selection is one range

*`TextField.init(_:text:selection:prompt:axis:)`,
`TextField.init(text:selection:prompt:axis:label:)`*

Wired as `TextEditor(text:selection:)` is: the field writes its caret and
selection to the binding after every key and pointer event, and a selection the
app writes moves them at the next frame. A field selects one range, so an app's
multiple selection selects its first range, as the editor's does.

**The fuller version:** draw and edit several ranges. A terminal has no gesture
that makes a second range (macOS's is Command-drag), so only an app could ask
for one. Painting every range is cheap; what typing over several ranges does
needs measuring on an `NSTextView` first.

### B-D4X-10. The wrapping editor's vertical keys follow `NSTextView`; its page keys do not

*A43*

**Shipped:** measured on macOS 15.8 with a SwiftUI `TextEditor` (an
`NSTextView`): Up, Down, Ctrl-P and Ctrl-N move by rows keeping the column
through short rows; Up from the first row goes to the start and Down from the
last to the end; Ctrl-A and Ctrl-E keep the paragraph; a tab's stop is counted
from its row's start. TUI's wrapping editor does all of these. Page Up and
Page Down only scroll an `NSTextView`, and Home and End scroll to the ends;
TUI's editor moves the caret for them, by a screen of rows and to the
document's ends, as it already did. With `textEditorWrapsLines(false)` the
editor is exactly as before, Up and Down stopping at the first and last line.

**The fuller version:** page and Home/End keys that only scroll, leaving the
caret, as macOS's do. Half a day; it would make the caret leave the screen,
which a terminal editor rarely does.

### B-D4X-11. A caret in a run of spaces hanging past the margin

**Shipped:** the caret further into a hanging run is drawn on the last cell,
as `SoftWrapLayout` already holds it (macOS clamps it the same way). Where a
tab straddles the margin, nothing starts on that cell and the caret is not
drawn until it moves. Rare: a tab at the very end of a full row.

**The fuller version:** draw the caret on the margin cell whatever covers it.
An hour, in the row renderer both editors share.

### B-D4X-12. No wrap toggle on the Example's Text Input page

**Shipped:** the modifier, the docs and the tests; the Example's editor wraps
by default.

**The fuller version:** a toggle beside the editor, with its label in the
Example's seven languages. Shipped 2026-10-18 (lane PARITYMISC): the Text
Input page's editor section has a "Wrap long lines" toggle that both its
editors read.

### B-D4X-16. Upstream, a caret moved onto a wrapped row lands after its first character

**Shipped:** under `.textSelectionAffinity(.upstream)` the start of a wrapped
row is drawn at the end of the row before it, so Up, Down and a click put a
caret on a wrapped row at its first upstream position, after its first
character, in a vertical `TextField` and a wrapping `TextEditor` alike. A
selection's ends are not carets: a drag that starts or ends on a wrapped
row's first cell, and a Shift-click there, take that character in ("aaaa
bbbb cccc" at width 6, dragged across "bbbb" from its first cell, selects
"bbbb"; review 2 found it selecting "bbb" once the caret rule fed the drag).
A head put there is on the row the pointer put it on, though the same offset
is the end of the row before to an upstream caret: the editor and a
`lineLimit` field follow it without scrolling, and Down goes from it to the
next row — in a vertical field Shift+Down extends the selection there; the
editor, which has no keyboard selection, drops it and moves the caret — until
a key moves it off (the follow-ups' review found it read on the row before:
a drag back onto the top row's first cell scrolled the view up a row each
time, and Down kept to the head's own row; its second, that this entry said
the editor's Shift+Down extended the selection, which it drops).
A head that ends no selection is a caret: a drag or a Shift-click that comes
back onto its own anchor there leaves the caret where a click puts it, after
the row's first character, and a key that ends the selection without moving
the head (Backspace deleting a backward selection) leaves a caret read as any
other at that offset (the follow-ups' second review found both still drawn at
the row's first cell, where no upstream caret is).
The affinity is the view's, one for every caret.

**The fuller version:** an affinity per caret, as the macOS text system keeps
— a caret an arrow key moved to a row's start leans downstream and is drawn
there, one typed or clicked to the end of a row leans upstream — with the
view's affinity as the default. Half a day in `SoftWrapLayout` and the two
handlers. Downstream, the mirror case is unchanged from before the rule: a
drag ending on a wrapped row's trailing margin stops before its hanging
space, which a drag onto the next row takes.

**Fuller version shipped (lane LEAN, 2026-10-27; D4X-FULLER, settled
2026-10-18).** Under `.automatic` the vertical field and the wrapping editor
each keep a lean per caret (`caretLean`), set by the rule in `CaretLean`.
The motions B62 left unmeasured were probed first, on macOS 15.8
(`Tools/SwiftUIProbes/Vertical TextField keys, caret and size (wave
6b)/affinity-motions.swift` and `.out`):

| Leaves the caret | Motions |
|---|---|
| upstream, at the end of the earlier row | typing; Backspace and Forward Delete, from either lean; a paste; ⌘→ and Ctrl-E, the end of a line; a selection set from outside the text view |
| downstream, at the start of the later row | Left, Right, Up and Down; Option's word moves; ⌘← and Ctrl-A, the start of a line |

A key that neither edits nor moves the caret leaves the lean as it was. A
click puts the caret on the row clicked, which, at the offsets a click can
reach, is downstream. Under an explicit `.upstream` or `.downstream` every
caret is drawn by that, as before. The tests are
`VerticalTextFieldTests.caretLeanPerCaret` and
`TextEditorWrapTests.caretLeanPerCaret`.

### B81. The find bar: Ctrl-F opens it, Ctrl-G finds the next match, and its options are a row

*`View.findNavigator(isPresented:)`, `View.findDisabled(_:)`, `View.replaceDisabled(_:)`,
`FindContext`, `\.findContext`*

**Shipped** for `TextEditor` (refusal review P17): a bar above the text with a
search field, the match count, previous and next, Done, and a replacement row
unless replace is disabled. Matching ignores case. Return finds the next match,
Escape closes the bar, and the bar writes `false` back to the binding when it
closes.

**What differs, and what a fuller version would cost:**

- **The key.** macOS opens find with Cmd-F, which a terminal keeps for itself.
  Ctrl-F is the editor's "forward a character" (macOS's standard key binding),
  so the bar opens with Ctrl-G. A different key is a one-line change.
- **Only the current match is marked**, by selecting it in the editor, which
  scrolls to it. macOS also highlights every other match. Drawing them all is
  about half a day: the editor's rows would take a list of ranges to tint, as
  they take the selection.
- **No options menu.** macOS's find bar offers "Contains", "Starts with",
  "Full word" and case matching. The bar searches for the literal text,
  ignoring case; the options would be a menu and a day.
- **No Find Next from the editor.** With the bar closed, Cmd-G and Shift-Cmd-G
  move between matches on macOS. A terminal binding for them is the same
  question as the key above.

**Built 2026-10-19** (lane TEXTEDIT; all three, settled by the owner's rulings
on keys — Emacs chords are a bonus, Ctrl-F find is common, and N6's Ctrl-V
precedent): Ctrl-F, ⌘F's Control chord, presents the bar, the editor giving
up Emacs "forward a character" where it has one (Right arrow does the same; a
field keeps it); Ctrl-G finds the next match with the bar up or closed, and
Shift-Ctrl-G the previous where the kitty protocol tells Shift apart; every
match is tinted, the selection's colour a third of the way over the well, the
current one selected over it; and macOS's options, which it keeps in a menu
under the magnifier, are a row under the search field: an Ignore Case toggle
and a button that steps through Contains, Starts With and Full Word
(`FindNavigatorTests`). A menu and a picker would have made the text editor's
module depend on TUIMenus and TUIPickers, which the module split keeps
it free of. An app's own shortcut on ⌘F or ⌘G takes the key from the bar, as
the editor's other chords give way to one; `TextEditingCommands`' Edit ▸
Find… and Find Next press the two keys.

**The current match is the one selected** (2026-12-06, HUNT-EDITOR-WRITES). The
bar kept the index of the match it last stepped to, and an edit that put a
match above it — the app's write, which carries the editor's selection down
with its match, or the person's own typing — left that index naming the match
before: Return and Ctrl-G selected the match already shown again, the count
named the one before it, and Replace replaced a match the person had not been
shown. Where the editor's selection is a match, that match is now the current
one, for the count, the steps and Replace (`TextEditor.selectedMatch(in:)`,
`FindCurrentMatchTests`); where it is none (the caret moved away), the index
last stepped to still stands.

### A-TEXT2-1. A gesture that widens a container's selection to the pane

*#10's opt-out, from the mouse*

You asked for suggestions for getting past a container's interior from the
mouse; Option (a rectangle), Shift (a rectangle's moving corner, and many
terminals' own bypass) and Control (the secondary click) are taken.

What already works, at no cost: **start the drag on the container's border,
or outside it.** The border is not the interior, so a press there is the
pane's, and the drag crosses the container as it always did. The same goes for
a press in the page's blank cells beside the box.

Options for a gesture from inside:

1. **None beyond the border (shipped).** *Price:* nothing. A drag from the
   middle of a card's text cannot reach the page.
2. **A drag that leaves the container by more than N cells widens to the
   pane.** *Price:* small to build (`HeldPress` keeps the outer pane and
   re-clips the selection once), but ambiguous: a drag down to "the end of the
   card" overshoots the bottom border by a row or three as a matter of course,
   since a stream dragged past the clip's bottom already runs to the end of
   the last row. Whatever N is, a fast drag crosses it by accident, and the
   selection then jumps out to the page mid-gesture; and an N large enough to
   be safe is often more rows than there are below a card near the screen's
   foot.
3. **A double-press-and-drag on the border itself selects the whole box and
   extends from there.** *Price:* small; a new rule to learn.

**Recommendation:** 1. The border is a visible, unambiguous handle, and
`.textSelectionScope(.pane)` covers an app that wants the old reach
everywhere. I did not build 2 because of the overshoot.

**Ruling (owner, 2026-10-24): 2, as an experiment.** "I think (2) has
potential — let's try that first, and see how it feels." Built on lane
SELWIDEN for the owner to try; the border handle and
`.textSelectionScope(.pane)` work as before.


**Accepted (owner, 2026-11-15):** "that's working and accepted", after using it since it was built. The
rule below is final; 3 and 6 stay as they are.
- **What widens.** A drag kept to a bordered container's interior that goes
  more than **3 rows** above or below it, or more than **6 columns** beside
  it, widens to the scope the container sits in, and the selection re-clips
  to it at once. The distance is counted in cells outside the interior, the
  border's own row or column being 1, separately per axis; either one past
  its limit widens. One constant pair, `HeldPress.wideningRows` and
  `wideningColumns`, in `TUIFoundation/App/HeldPress+Widening.swift`,
  which holds the whole rule.
- **Why 3 and 6.** The border and two rows beyond it stay inside, because a
  drag to "the end of a card" overshoots the bottom border by a row or two as
  a matter of course, and a stream dragged past the clip already runs to the
  end of the last row, so that overshoot loses nothing. The third row beyond
  the border is a drag that meant to leave, and still few enough rows to be
  there below a card near the screen's foot. Sideways it is twice that,
  because a cell is about half as wide as it is tall, so 6 columns are about
  the same distance on the screen as 3 rows, and a drag to a line's end
  overshoots sideways as freely as one to a card's end does downward.
- **One way.** Once widened, the selection stays widened until the release:
  a pointer that comes back inside the card does not narrow it again, so it
  cannot flicker between the two mid-gesture. Leaving is all that counts. The
  drag need not also be moving away, since the overshoot that should not
  widen is itself outward, and only its distance tells the two apart.
- **One scope at a time.** The next scope out is the next bordered
  container's interior around this one, an enabled `textSelection` around it
  (the widening stops there, since that scope is the app's own), or else the
  pane (a scroll view, a split view's column, the content area), which is
  always the limit. A card inside a card widens to the outer card's interior
  first. Leaving that by the same distance widens to the pane. The steps are
  measured from the rectangle in force, so one long jump can take two steps
  in one event, as it would in two shorter ones. A scope no wider than the
  last (an interior that fills its scroll view) is skipped.
- **Unchanged.** A drag begun on the border or outside the container, a
  drag kept to a list's or table's row, a cell's own `.textSelection(.enabled)`,
  and a Control-press, which selects nothing. TUI has no keyboard
  extension of the screen selection (no Shift-arrows), so there is nothing
  for the rule to apply to there.
- **Cost.** The check runs on each drag event of a gesture begun inside an
  interior. The rungs are built once at the press, from the hit regions it
  already walks. Nothing is added per frame or per region.

What to feel for: whether 3 rows is enough slack for a quick drag to a
card's end, and whether the jump to the page, when it comes, reads as
deliberate or as a surprise.

### B-TEXT2-1. Ctrl-U is readline's `unix-line-discard` in every text control

*#15. `TextField`, `SecureField`, a vertical `TextField`, `.searchable`'s field,
`TextEditor`*

The report was "Ctrl-U doesn't work". Measured in the live Example under a
PTY (legacy bytes, 0x15): every field erased its whole text wherever the
caret was, and kept nothing for Ctrl-Y; `TextEditor` passed the key on and
did nothing (it declined it on purpose: "one chord erasing a whole document is
a different thing"). Nothing earlier in the input chain took the key.

Now Ctrl-U kills from the caret to the start of the caret's line: in a field
on one line the whole text before the caret, in a vertical field and in the
editor the caret's logical line (its wrapped rows and all). One undoable edit,
kept in the kill ring for Ctrl-Y as Ctrl-K's kill is; a `SecureField` deletes
and keeps nothing, as for Ctrl-K. A selection goes first, as for Ctrl-K. At a
line's start it kills nothing and never takes the line break before it.
Ctrl-U still keeps the key from an app's ⌘U (which arrives as Ctrl-U): it is
the terminal's own line kill, not an Emacs bonus. Cocoa binds no Ctrl-U; ⌘⌫
is its delete to the start of the line (deviations T7).

**The fuller version:** readline's append rule, where consecutive kills
(Ctrl-K, Ctrl-U, the word deletions) join into one kill ring entry, and a
real ring with Option-Y to cycle. *Price:* half a day for the append rule in
both handlers; the ring is a larger design (the macOS text system keeps one
slot, which is what TUI follows today).

### B-TEXT2-2. A bordered container keeps a drag selection begun inside it to its interior

*#10. `.border()`, `Box`, `Card`, `Panel`, `GroupBox`, `Dialog`, `Alert` —
every bordered `ContainerView` around content; not a `List`'s, a `Table`'s
or a menu's own box*

Each bordered box files its interior (inside the border lines, title row and
bottom line excluded) as a selection scope, as `textSelection(_:)` files its
content. The innermost scope under the press is what a selection keeps to,
the existing rule; an interior says nothing about *whether* text selects, so a
box inside `.textSelection(.disabled)` still selects nothing, and a box does
not turn on a list's row text as `.enabled` does. A drag begun on the border
or outside the box crosses it. The Example's Contact card is fixed by this
default: dragging from "Contact" down past the card selects the card's four
interior rows and nothing else (measured in the live Example under a PTY,
before and after). Since A-TEXT2-1's experiment, a drag that goes more than
3 rows or 6 columns outside the interior widens to the scope around the box.

The opt-out is a TUI-only modifier, `.textSelectionScope(_:)` with
`TextSelectionScope.container` (the default) and `.pane`: on the root view it
restores the old reach everywhere, on one box it frees that box, and
`.container` inside puts the rule back. Named for the scope it sets, as the
brief suggested; `.pane` rather than `.page`, since a selection already keeps
to its pane (a scroll view, a split view's column), never to the page.

**Cost, measured 2026-10-24.** As first shipped, each bordered box registered
a hover observer and journalled its scope, which a memoized row replayed every
frame: release A/B against the commit before the lane, warm, `modifiers`
+28.7%, `dashboard` +7.4%, `anyview` +3.8%. Since b8acc3898 the interior is a
region under the reserved `HitTestRegion.HandlerID.selectionInterior`, which
registers and journals nothing (`modifiers` −16.8% against that first form).
What remains is the region itself: a box that carried no regions now makes
every ancestor carry one, measured by switching the interior off — `modifiers`
+6.4% and `dashboard` +3.7% warm for having it, `modifiers` +1.3% cold. Under
the owner's ~10% line and accepted as the cost of the behaviour; making the
interior opt-in would remove it, and is the owner's call.

A list's, a table's and a menu's own box files none
(`ContainerConfig.keepsSelectionInside`): their presses are the control's,
and a list's or table's rows keep a selection to themselves already, so an
interior there would cost a region a frame for nothing — and it came in front
of a table's own region at its header gaps, which a test pins.

**The fuller version:** a scope on any surface that reads as a container
without a border (a `.background` panel, a `GroupBox` styled borderless).
*Price:* a rule for what counts, per view; not attempted.

### A42. Rich-text editing, now that P8 has shipped

*`AttributedTextSelection` and its members, `AttributedTextValueConstraint`,
`AttributedString.replaceSelection(_:with:)` and `(_:withCharacters:)`,
`AttributedString.subscript(_:)` (by selection),
`AttributedString.transform(updating:body:)`,
`AttributedString.transformAttributes(in:body:)`,
`AttributedString.init(transferable:in:)`,
`View.attributedTextFormattingDefinition(_:)`, `Optional.Scope` (an optional formatting definition's scope)*

SwiftUI's rich-text editing: a `TextEditor` over an `AttributedString`, its
selection carrying typing attributes, and constraints on which attributes an
edit may set. It presupposed `Text(AttributedString)` (P8 of the refusal
review), which has shipped with lane 17t (B84–B88): bold, italic, underline,
strikethrough, colours and links draw in cells. An attributed editor is now
the plain editor with styled runs, about two days; the selection type itself
is a day on top of `TextSelection`, which has shipped. **Recommendation:**
build it after the batch, with the formatting-definition constraints, if
rich text in a terminal editor is wanted; otherwise decline the family.

**Decided 2026-10-04: yes, build it.** Lane owed: about three days (the
attributed editor two, the selection type one), with the
formatting-definition constraints; the design is §7 of
[`Text selection and editing design study, A13, A42 and A43 (2026-10-04).md`](<../SwiftUI parity process/Design studies/Text selection and editing design study, A13, A42 and A43 (2026-10-04).md>).

**Formatting keys ruled (owner, 2026-10-23, A42-Q8: "the recommendation"):
menu now, chords through `TextFormattingCommands`.** A rich-text editor has
no formatting chords of its own: Bold, Italic, Underline and Strikethrough
are in its context menu (Shift-F10, a right-click, the Menu key), beside Cut
and Copy, so the Emacs chords Ctrl-B (back a character) and Ctrl-U (erase to
the start of the line) stay the editor's. An app that declares SwiftUI's
`TextFormattingCommands` in the menu bar gets their key equivalents as an
app's shortcuts: ⌘B and ⌘U, Ctrl-B and Ctrl-U under the default
`.commandKey(.control)`, which take the key from the Emacs chords (the
owner's 2026-09-23 rule, `TextEditingCommand.givesWayToKeyboardShortcuts`).
⌘I's Ctrl-I is Tab's byte in a legacy encoding, so Italic is the menu's
there; it fires where the kitty keyboard protocol sends Ctrl-I as itself
(B-D1K-3), and on a real ⌘I where the app asks for one
(`.keyboardShortcutsMatchCommand()`, B-D1K-1). Recorded by lane KEYS
(2026-10-24); built with A42, which has not started, and with
`TextFormattingCommands` (C-O13-3).

*Wave 6b's entries (A43, B62–B65): SwiftUI's behaviour was measured on macOS 15.8 (SDK 26.2) by driving a SwiftUI `TextField` in an `NSWindow` with key events; the probes are in `Tools/SwiftUIProbes/Vertical TextField keys, caret and size (wave 6b)/`.*

*Wave 10b's entries (B66–B71; A44 shipped, and A45 on 2026-10-07: a `List` pins its section headers under every style but `.sidebar`), pinned section headers and footers.* What SwiftUI does was measured on macOS 15.8, with offscreen `NSHostingView`s
in scroll views scrolled through their `NSScrollView`, reading the pixels down
a column (probes in [`Tools/SwiftUIProbes/Pinned section headers and footers`](<../../../Tools/SwiftUIProbes/Pinned section headers and footers>)):

- A header pins to the viewport's top while its section's **content** is under
  it. The content's last row pushes it up and away — the footer's top when the
  footer scrolls, the next header's top when there is none — so a header never
  sits over its own footer, and a header taller than what is left of its
  section rides up with it.
- A footer pins to the bottom, never above its section's first content row:
  with only a sliver of the content showing, it sits on that sliver, clipped by
  the viewport's edge.
- Pinned views draw over the content with no background of their own: rows
  show through wherever the header draws nothing.
- Only the stack's own sections pin — a `ForEach` of them, or ones written in
  its content, with any modifiers (a `.padding` on a section is applied to each
  of its parts, and its header still pins). A section in a row's `VStack` does
  not. Outside a scroll view nothing pins.
- A pinned stack below other content in the scroll view (a title above it)
  pins exactly as one at the top.
- Grids: a header and a footer span every column and pin the same way.
  Horizontal stacks and grids pin to the leading and trailing edges.
- `scrollTo(_:anchor: .top)` puts the row at the viewport's top edge, under a
  pinned header: nothing allows for it.
- `List`: `.plain` and `.inset` (and the macOS default) keep the first
  section's header at the top as the list scrolls; `.sidebar` does not. Read
  from the header's reported frame, which a floating table row may not update,
  so weaker evidence than the pixels above.

*Wave 8b's entries (A46–A51, B72–B80, C11): SwiftUI's behaviour was measured on macOS 15.8 (SDK 26.2) with an offscreen `NSHostingView`; the probes are in `Tools/SwiftUIProbes/Tab badges, sections and customization (wave 8b)/`. macOS 26 APIs could not be probed.*

### B-PARITYMISC-2. Every NSTextContentType is spelled, free-text types filter nothing, and a TextEditor filters as a field does

*`TextContentType` (every `NSTextContentType` member), `View.textContentType(_:)`*

TUI had 8 of the SDK's 43 content types (macOS 15), and spelled
SwiftUI's `.URL` as `.url`, so most `.textContentType(_:)` calls failed to
compile. A content type is a filter here (T8, owner 2026-10-13: keep the
filter, ring the bell, and admit every character a valid value holds).

**Shipped:** all 43 under their Swift names (`.url` became `.URL`, no alias),
beside TUI's own `.integer` and `.decimal`. A type gets a character set
only where its values are drawn from a closed alphabet: digits for a card's
security code, its expiration month and year and a birth date's day and
year; digits, space and `-` for a card number; digits and `/-. ` for an
expiration date; letters, digits, space and `-` for a postal code, a
tracking number and a flight number; letters, digits and `.` for a birth
month (`3`, `March`, `Sept.`). Every other type — a password, a name and its
parts, a job title, an organisation, a location, the address parts, a
country, the name on a card, a card's type, a date and time, a full birth
date — is free text: any character can be in a valid value, so it filters
nothing.

`TextEditor` filters too, typing, pastes (the terminal's and Ctrl-V's) and
Ctrl-O alike, with the same bell, where it ignored the content type: a
modifier on a container that reached its fields but not its editor was a
silent no-op. A line break is filtered as any character is, as a vertical
`TextField` already filtered it, so an editor typed as an email address
takes none.

**The fuller version** would be per-type validation of structure rather than
of characters — a card number's Luhn check, a postal code's pattern per
country, an expiry month of 1–12. Each is a rule about a whole value, not a
character, so it belongs to submission rather than typing; about a day for
the numeric ones, and a locale table for postal codes. Not recommended
without an app asking.

### EDITOR-SPLICE. A key in a large `TextEditor` costs the lines it changes (2026-11-15)

*`EditorLayout`, `WrappedRows`, `TextEditorHandler.writeLines(_:)`, `TextCharacterOffsets`*

tuitree's source pane holds a 3.2 MB JSON file, and a key there took 89 to
271 ms in a release build (its M4 feedback, item 3). Measured with Stress's
`bigtext` session (forty thousand lines, typed into in the middle, through
`TextEditor(text:selection:)`), Time Profiler attached to `--bench --scenario
session/bigtext`: 228.6 ms a key, and of the CPU, `WrappedRows.init` 75.5%
inclusive (the whole document wrapped again, by the key's own caret motion and
by the frame after it), `_stringCompareWithSmolCheck` 9.2% self, and the
selection binding's walk of the text's characters to the caret
(`String.UnicodeScalarView.distance` 8.6%,
`_StringGuts.validateInclusiveScalarIndex` 6.8%), on every key and every frame.
Every edit also joined every line back into a new string.

**Shipped:**

- `EditorLayout` knows where each line starts, in bytes and in characters,
  and whether the text has one kind of line break. An edit's lines are
  compared with the layout's from each end — by their storage, which the
  lines an edit left alone share, else byte for byte — and only the lines
  between are spliced into the text's bytes (`replacing(lines:)`): the text
  written is byte for byte the lines joined, as before. A text that mixes
  kinds of line break is still joined afresh, which writes every break as the
  one the text uses most (CRLF, else CR, else LF), as it did.
- The new layout takes the old one's wrappings, with the replaced lines
  wrapped again and the rows after them moved (`adoptWrappings(of:for:)`,
  `WrappedRows.replaceLines`), in place.
- The selection binding converts between `String.Index` and character offsets
  through the layout (`TextCharacterOffsets`): the line by a binary search of
  its starts, then a walk of that line alone. A field, whose text is a line,
  walks it (`WalkedCharacterOffsets`).

After: 2.6 ms a key on the same session, rss-peak 292 MB to 200 MB. What a
key still costs is proportional to the document in three places, each a copy
and not a walk of characters: the text's bytes copied into the new string
(about 0.4 ms at 3 MB), the editor's array of lines copied before it is
changed (a retain for each of forty thousand lines), and the starts of the
lines after the edit moved. An undo step's first edit also scans the text
from both ends for where it changed (`TextEdit`).

**Then the widths** (the next commit, the same day): each wrapping kept every
character's width in cells as an `Int`, 8 bytes a character for each width
an editor keeps (two or three a frame: its own, a cell narrower for the
scroll bar, and a container's measure). `SoftWrapLayout` keeps them a byte
each now, 255 standing for a width kept apart in a dictionary, which only a
tab to a stop that far out reaches (`cellWidth(at:)`). The `bigtext`
session's rss-peak went from 195 and 186 MB to 155 and 142 MB in two pairs of
runs, the time a key the same.

**Then the characters an edit joins** (2026-11-17): the layout an edit made
kept the edit's lines as the handler built them, and an edit that takes
characters out or joins two lines can leave the halves of one character apart
in them — Backspace joining "e" to a line that began with a combining acute,
a character taken out from between two regional indicators — while the text
holds one. The caret then sat between the halves, and the next character
typed went in there. `replacing(lines:)` now lays each line it replaced out as
its string's characters (`EditorLayout.segmented(_:)`), copying the line only
where that changes it; the insertion no longer merges the whole line itself,
only the part before the caret, which places the caret, so a typed key walks
the line's characters as often as it did.

**Left open:** the text is still held as lines of `Character`s, 16 bytes a
character, beside the string (held as UTF-8 since EDMEM-1, below); an editor keeping its text as the string's
UTF-8 and its lines as offsets would take that to the line starts alone, and
the lines' array copy with it. That is a redesign of every edit in
`TextEditorHandler`, which index lines of `Character`s throughout, and is not
done here.

### EDITOR-FIRST. A new `TextEditor` lays its text out once in its first frame (2026-11-15)

*`_TextEditorCore.firstLayout(of:hidingWith:context:)`, `adoptFirstLayout(into:context:)`, `FirstEditorLayout`*

tuitree's M5 feedback, item 1: opening a 3.2 MB JSON file into its source
pane took 786 ms, 658 ms of it `EditorLayout.init(text:)`. The handler keeps
the layout (EDITOR-SPLICE above), but the handler is made by the editor's
first RENDER, and a measure may not create state; so in the frame an editor
first appears every measure laid the whole text out afresh, and the render
once more: five layouts for an editor under a heading beside a tree (an
`HStack` and a `VStack` measuring it), six for a redacted one.

**Shipped:** a measure with no handler to ask keeps the layout it made as a
tracked value at the editor's identity (reserved index -240), not a box, so it
creates no state; the frame's other measures take it while the binding hands
back the same text, and the render that makes the handler hands it over and
drops it. A frame that measured the editor and did not draw it leaves it to
the pass's prune, as any tracked value at an undrawn identity. Counted by
`EditorLayoutFirstFrameTests` (`EditorLayout.buildReporter`, a task-local
seam): one layout in the first frame, wrapping or not, none in the next; a
redacted editor two (the hidden text it draws, and the text its caret is
placed in), down from six.

Measured with Stress's `bigtext-open` session (bigtext's document opened
into a new editor every step, in that pane's shape): 1057 ms of CPU an
opening before, of which `EditorLayout.init(text:)` was 45.5% inclusive and
`WrappedRows.init` 46.1% (each measure's new layout wrapped afresh, though a
layout keeps the rows it wraps); 324.5 ms after, where the one layout is
31.9% and wrapping at each width the stacks measure at 62.5%. A paired A/B:
`bigtext-open` -70.3% (95% CI -70.6% to -69.6%), rss-peak 292 to 261 MB;
`bigtext` -0.6%, its own first frame cheaper; `editor` and `textwall`
indistinguishable.

**Left open:** the one layout still splits the text on `Character`
comparisons and copies every line into a `[Character]`; building the lines
from the line starts `lineBreaks(in:)` already finds, decoding each line's
bytes once, would make it cheaper (the feedback's second suggestion). Done
with EDMEM-1 (below): the lines are cut from the text's bytes at those starts.

### EDMEM-1. An editor's lines are UTF-8, not arrays of `Character` (2026-11-22)

*`TextCharacters`, `EditorLayout.lines`, `EditedLines`, `TextEditorReplacement`, `SoftWrapLayout`, `TabLayout`*

A 10 MB JSON document of 353 thousand lines cost its `TextEditor` about 240 MB
of heap, 680 bytes a line, and 491 of them were the line held as a
`[Character]`: 16 bytes a character, in an array of its own, beside the
`String` the binding holds. The owner (2026-11-22): text content is never held
as a collection of `Character`; a few characters (a shortcut, a mnemonic) may
be.

**The design.** A line is a `TextCharacters`: its UTF-8 in one native
`String` (no allocation of its own up to 15 bytes, the string's own storage
past that), and, only where some character is more than one byte, a `UInt32`
a character saying where each starts. An ASCII line is indexed by its bytes,
O(1); any other by its table, O(1) too. It conforms to
`RandomAccessCollection`, `MutableCollection` and `RangeReplaceableCollection`
with `Int` indices and `Character` elements, so the editor's code, which
indexes lines by character throughout, reads it as it read the array.

- **It is the array, not the string.** The table is a partition of the bytes
  into the characters the line was made of, not the string's own grapheme
  breaks: "e" with a combining acute appended stays two characters, as two
  array elements did, until `segmented()` (what `EditorLayout.segmented(_:)`
  calls) splits the bytes as the string does. So every edit leaves exactly
  the characters, the counts and the caret columns the arrays left, and the
  joined-character fix of 2026-11-17 keeps working as it did.
- **The table is built when the line is made**, not on first use: the
  editor indexes a line as soon as it draws or moves through it, a lazy table
  would need a class box or a mutating read, and a line of ASCII, the common
  case, is told by one pass of its bytes and keeps none.
- **Strings are taken from the bytes, not rebuilt from characters**: a line's
  text, a span's (the kill ring, a copy, a row of a vertical field), and a
  column's UTF-8 offset (`utf8Offset(of:)`, which an index into the text and a
  find match's column need) are a slice of the storage.
- **A new layout cuts its lines from the text's bytes** at the starts
  `lineBreaks(in:)` finds, a byte at a time, where it split the text on
  `Character` comparisons, walking every character of it.
- **The vertical `TextField`** lays its text out from a `TextCharacters` too,
  in place of the `[Character]` it made for every measure, render and key.
  The helpers both controls share (`WordBoundary`, transpose, word rubout)
  take any random-access collection of characters indexed from 0.

**Measured** with `TextEditorMemoryTests` (`TUI_EDITOR_MEMORY=1,10`, a debug
build, the heap malloc's zones hold after each), the JSON-like document of
about 30 bytes a line; "lines" is the first commit (the lines as
`TextCharacters`), "all" with the byte split and the in-place append too:

| Held, per line | 1 MB before | lines | all | 10 MB before | lines | all |
|---|---|---|---|---|---|---|
| `EditorLayout(text:)` | 450.9 B | 97.8 B | 93.6 B | 518.1 B | 108.1 B | 79.1 B |
| `TextEditor`, first frame | 506.4 B | 344.9 B | 282.9 B | 665.5 B | 290.5 B | 278.9 B |
| `TextEditor` highlighted, first publish | 700.6 B | 201.1 B | 295.9 B | 713.9 B | 266.7 B | 304.0 B |

The editor's 10 MB document went from about 224 MB to about 94 MB. Each
figure is one run of a heap that frees and reuses as it goes, so they move a
few tens of bytes from run to run; the layout's 410 to 440 bytes a line saved
is the size the design predicted. What a first frame holds now is mostly its
wrapping (`WrappedRows`, 183.5 bytes a line at 79 cells: a `SoftWrapLayout`
a line, its rows and its widths in arrays of their own), unchanged here.

**A/B** (`ab_bench.py`, cpu-per-frame, paired reps, base 0c27c1151), first
at e69bf08d2 over every editor and field scenario Stress has and
`kitchensink` (10 reps): faster on `bigtext-open` -12.6% (95% CI -13.2% to
-11.7%), `bigtext-replace-all` -7.3%, `case:editor-tiny` -9.0%,
`app-shapes/text-editor-typing` -9.3% and `case:editor-mid-typing` -2.4%;
the other fourteen indistinguishable, `bigtext-find` among them at +7.1%
with a wide interval. Peak RSS fell in every large-text session:
`bigtext-open` 259.6 to 97.6 MB, `bigtext` 182.9 to 125.9 MB,
`bigtext-replace-all` 173.3 to 85.3 MB, `app-shapes/text-editor-typing`
101.5 to 36.7 MB.

`bigtext-find` alone, 24 reps on a quiet machine, was a real +6.5% (+5.9% to
+7.1%), with a profile whose shares were the base's to a tenth of a per
cent. The bench's table by action found it: its one `focus` step, the click
after which the editor wraps the whole document again, took 95.5 ms at the
base and 174.7 ms at the tip, the typing steps within 1%. `SoftWrapLayout`
reads every character two or three times, and each read through a
`TextCharacters` subscript was the string's index arithmetic and a new
`Character` (`Character(Unicode.Scalar(byte))` makes a string). Two commits
followed: a table of the 128 ASCII characters for the subscript, and a drawn
row passed as a slice of its line rather than copied (no change to the
regression alone, +7.4%); then an ASCII line wrapped through an array of its
bytes (`asciiBytes`). At b1792a207, 16 reps: `bigtext-find` +2.1% (+0.6% to
+2.8%), its `focus` step 100.9 to 119.3 ms; `bigtext` +1.4% (+1.0% to
+2.0%); `bigtext-open` -40.9% (-41.8% to -39.8%);
`app-shapes/text-editor-typing` -33.1%; `case:editor-tiny` -15.3%;
`kitchensink` indistinguishable.

**Left:** those two small costs, both in reading a line's characters one at a
time (the 18 ms of the click is the whole document wrapped through the byte
arrays, each line's bytes copied into one); and the wrapping itself, now most
of what a large editor holds. Both are EDMEM-2's (below).

### EDMEM-2. An ASCII line is wrapped and drawn from its bytes, and a one-row line keeps no arrays (2026-11-22)

*`SoftWrapLayout`, `TextCharacters`, `TabLayout`, `_TextEditorCore.styledRow`*

EDMEM-1 left `bigtext-find` +2.1% and `bigtext` +1.4% against 0c27c1151, both
in reading a line's characters one at a time.

**Profiled** with `Tools/Profiling` (the Time Profiler attached to Stress by
pid: `xctrace --launch` hangs on this machine). A whole-document wrap, forced
by `--session bigtext --resize-every 2`, was 91% of the samples at the base
and at EDMEM-1's tip alike, and nearly all of it was the characters: the
walk's comparisons of each with a space, a tab and the newlines
(`_stringCompareWithSmolCheck`, 10%), `Character.terminalWidth` and the string
machinery it reads through (`UnicodeScalarView.distance`,
`validateInclusiveScalarIndex`, `_decodeScalar`, `Unicode.Scalar.Properties`,
`Collection.first`: about 35%), and the bridge objects' retains and releases
(12%). Drawing a row was the same story: `_swift_stdlib_getGeneralCategory`,
`displayCharacter`'s test for a control character, was 7.8% of `bigtext` on
its own. Both had been as slow over the arrays; EDMEM-1 added the subscript's
index arithmetic and a copy of each line's bytes on top.

**The change.** An ASCII character's rules are its byte's: a tab advances to
its stop and every other ASCII character is one cell
(`TabLayout.advance(from:overASCII:tabWidth:)`), a C0 control or DEL is drawn
as U+FFFD (`TextFieldHandler.displayCharacter(ascii:)`), and LF, VT, FF and CR
are the newlines. `SoftWrapLayout`'s walk is generic over what it reads (a
`SoftWrapMeasure`: characters, or the bytes ASCII characters are) and an
editor's ASCII line is walked over its bytes, borrowed from its storage
(`TextCharacters.withASCIIBytes`) where EDMEM-1 copied them into an array, its
widths written straight into their bytes where they went through an `Int` a
character. A drawn row asks each character for its byte first
(`asciiByte(at:)`), so a line with some non-ASCII in it still draws its ASCII
from the bytes. `ASCIIFastPathTests` checks every byte's rules against its
character's, and the byte walks against the character walk over random lines
of spaces, tabs, lone CRs, controls and long words.

**Measured.** `bigtext-find`'s `focus` step, its one whole-document wrap
(400-step runs): 102.3 ms at the base, 115.8 at EDMEM-1's tip, 23.6 here. A/B
(`ab_bench.py`, cpu-per-frame, 16 reps) against EDMEM-1's tip f3cbe1a00:
`bigtext` -19.8% (95% CI -20.0% to -19.3%), `bigtext-find` -11.2% (-12.4% to
-10.7%), `bigtext-open` -69.1%, `bigtext-replace-all` -16.5%, `bigtext-rich`
-15.3%, `bigtext-highlighted` -13.9%, `bigtext-find-query` -0.3%. That puts
the two scenarios EDMEM-1 left slower well under 0c27c1151's times as well,
since they were 2.1% and 1.4% over them.

**A one-row line keeps no arrays.** After EDMEM-1 most of what a large
editor's first frame held was its wrapping: a `SoftWrapLayout` a line, 32
bytes, with an array of its rows and an array of its characters' widths, 184
of the 282 bytes a line. Most lines of most documents fit their row and are of
one-cell characters, and for those both arrays say nothing the character count
does not: one row, `0..<count`, every width 1. Such a layout now keeps both
arrays empty, which allocates nothing, and its count in 32 bits beside its
width, in the word the width had alone, so a layout is still 32 bytes
(`SoftWrapOneRowTests` checks the size). Every question asked of it — its
rows, a character's width, the cells before an offset, the offset at a column
— is answered in O(1). Every layout that is one row of one-cell characters is
kept so, whichever walk made it, so equal layouts stay `==`; an ASCII line
with no tab and no newline that fits its row is not walked at all. An enum of
the two forms was tried first: Darwin's arrays and dictionaries leave its tag
no spare bits, so it took a byte more and a layout 40 bytes. A width of more
than two billion cells is kept as that many, which no line reaches.

`TextEditorMemoryTests` (`TUI_EDITOR_MEMORY=1,10`, a debug build), per line,
before and after this change:

| Held, per line | 1 MB before | after | 10 MB before | after |
|---|---|---|---|---|
| `WrappedRows` at 79 cells | 168.3 B | 40.4 B | 183.6 B | 55.6 B |
| `TextEditor`, first frame | 252.4 B | 134.0 B | 281.8 B | 129.4 B |
| `TextEditor` highlighted, first publish | 278.5 B | 76.5 B | 292.2 B | 165.4 B |

The 10 MB editor's first frame went from about 95 MB of heap to about 44 MB.
One run each, of a heap that frees and reuses as it goes, so the figures move
by tens of bytes from run to run, the 1 MB ones most.

**A/B** (`ab_bench.py`, cpu-per-frame; the `bigtext` sessions 16 reps, the
rest 10) of the two changes together, against 0c27c1151, against EDMEM-1's
tip f3cbe1a00, and against the first change alone (95% intervals in brackets;
"none" where the interval holds no change):

| Scenario | against 0c27c1151 | against f3cbe1a00 | against the first change |
|---|---|---|---|
| `session/bigtext` | -18.5% [-18.9%, -18.1%] | -20.3% [-21.2%, -19.1%] | -0.4%, none |
| `session/bigtext-open` | -91.7% [-91.7%, -91.6%] | -85.8% [-86.0%, -85.5%] | -55.1% [-55.5%, -54.6%] |
| `session/bigtext-rich` | -14.6% [-14.8%, -14.3%] | -14.3% [-15.2%, -12.1%] | -1.6%, none |
| `session/bigtext-highlighted` | -13.2% [-13.6%, -12.9%] | -13.0% [-17.6%, -6.7%] | -0.3% [-0.8%, -0.0%] |
| `session/bigtext-find` | -11.9% [-12.4%, -11.5%] | -12.9% [-15.3%, -9.6%] | -2.5% [-6.4%, -1.9%] |
| `session/bigtext-find-query` | -0.4%, none | -0.7% [-4.3%, -0.2%] | -0.1%, none |
| `session/bigtext-replace-all` | -33.3% [-33.8%, -32.6%] | -20.7% [-21.2%, -19.9%] | -4.4% [-5.6%, -3.0%] |
| `session/case:editor-typing` | -24.4% [-24.8%, -24.2%] | -25.5% [-25.9%, -25.1%] | -1.2%, none |
| `session/case:editor-mid-typing` | -23.0% [-23.9%, -22.2%] | -20.5% [-21.7%, -20.0%] | +0.1%, none |
| `session/case:editor-sheet-typing` | -11.6% [-15.0%, -10.5%] | -12.6% [-14.5%, -11.8%] | -0.8%, none |
| `session/case:editor-rich-typing` | -13.4% [-17.8%, -11.1%] | -15.1% [-16.9%, -14.0%] | -0.1%, none |
| `session/case:editor-tiny` | -26.8% [-28.2%, -25.4%] | -13.8% [-15.0%, -9.3%] | -0.1%, none |
| `app-shapes/text-editor` | +0.6%, none | +0.6%, none | +1.7%, none |
| `app-shapes/text-editor-typing` | -66.2% [-66.6%, -66.0%] | -51.5% [-52.4%, -50.4%] | +0.7%, none |
| `app-shapes/text-editor-unwrapped` | -1.7%, none | +1.5%, none | +0.6%, none |
| `app-shapes/text-editor-beside` | +0.0%, none | -1.1%, none | +0.0%, none |
| `app-shapes/titled-editor` | -27.8% [-29.3%, -26.8%] | -32.7% [-33.7%, -32.3%] | -0.3%, none |
| `app-shapes/settings-form` | +1.3%, none | -1.3%, none | +0.1%, none |
| `controls/fields` | -0.0%, none | -3.0%, none | +0.1%, none |
| `session/chat` | -0.2%, none | -1.5%, none | +0.1%, none |
| `session/notes` | +0.5%, none | +1.8%, none | -0.1%, none |
| `kitchensink` | -0.3%, none | +0.8%, none | +0.0%, none |

The one-row form costs nothing anywhere and is faster wherever a document is
wrapped whole: `bigtext-open` by more than half again, and the `focus` step of
`bigtext-find` from 23.6 ms to 3.6 ms (0c27c1151: 102.3 ms). Peak RSS fell in
every large-text session against the base (`bigtext` 166.0 to 95.5 MB,
`bigtext-open` 243.6 to 79.5 MB, `bigtext-find` 160.2 to 94.7 MB) and against
the first change (`bigtext-find` 133.9 to 111.8 MB, `bigtext-open` 110.7 to
88.3 MB). The run, its script and the binaries' per-step tables are in the
session notes' `perf/results/edmem2`.

**Left:** a line that wraps, or holds a tab or a wide character, keeps both
arrays; `WrappedRows` keeps a row start an `Int` a line beside its layouts.

### EDITOR-REWRAP. A text the app writes is spliced into the layout, not laid out again (2026-12-05)

*`EditorLayout.edit(writing:)`, `TextEditorHandler.laidOut(writing:)`*

EDITOR-SPLICE made the editor's own edits cost the lines they change, and
H-87 an undo's. A text the APP wrote was still laid out afresh: a binding
that hands back a new string for each key (as SwiftUI's own `TextEditor`
lets an app do, and Stress's `app-shapes/text-editor-typing` does every
tick) had its whole document split into lines and wrapped again each time.
PROFILE-ROUND-3 put that at 22% of `text-editor-typing`'s frame; a sample of
the base's release bench found `WrappedRows.init` at 39.4% of the main
thread, nearly all of it `SoftWrapLayout.init`.

**Shipped:** the handler's layout of a text it has not seen
(`TextEditorHandler.layout(of:)`) is made from the layout it keeps where it
can. The two texts are compared from each end by `memcmp`
(`TextEdit.sharedEnds`), never as `Character`s; the bytes between are the
change, which is spliced in as an undo step's is (`lines(after:)`,
`replacing(_:)`, `laidOut(_:reusingStorage:)`): the lines it reached made
again from their bytes and wrapped, every other line and its rows kept. The
splice is checked against the written text byte for byte, and a text with
mixed line breaks, a change that leaves them mixed, and a change of more than
half the text (a text replaced whole, cheaper laid out afresh) are laid out
afresh as before. The layout takes the binding's own string, so the next
frame's check of the text answers from its storage. What else a new text
resets — the line styles kept, the line heights' gaps, the marks and the find
bar's matches, which are keyed by the layout — is reset as it was.

`EditorAppWriteLayoutTests` checks the spliced layout against the text laid
out afresh (its bytes, lines, starts and rows at two widths) for typing,
deleting, line breaks of each kind, pastes and deletions across lines,
combining marks, half a flag, a joiner, emoji and wide characters, tabs, a
very long line, CRLF and CR texts, and 4 × 7 runs of 120 random writes each
made from the last one's layout; planted faults (a misplaced change, rows of
the later lines not moved) fail it.

**After:** `text-editor-typing` 7132 to 4448 µs a frame (-38.0%, 95% CI
-38.6% to -37.3%, 20 reps), its RSS 61.5 to 46.8 MB; `bigtext-open`,
`notes`, `mail-client`, `churn`, `kitchensink` and `megalist`
indistinguishable. In the tip's sample the editor's whole share of the
frame is 8.2%, the splice 2.3% (`edit(writing:)` 0.9%, `laidOut` 1.4%), no
line wrapped but the one typed; 86.6% is the scenario's own `typed`,
which splits and joins the 2,000-line document on every tick.

**Left:** a hidden (redacted) editor's drawn layout is still made afresh for
a text the app wrote (`displayLayout(of:)`), as is the first layout of a new
editor's measure; the scenario's own string building now dominates its frame.

**The hidden layout too** (2026-12-06, HUNT-EDITOR-WRITES). A redacted editor
went on laying the whole hidden text out at each write of the app's, and
hiding it a `Character` at a time: five writes into 10,000 lines laid out five
documents. The splice now carries the hidden layout through the same edit, as
a key's does (TEXTIN-18's `carryDisplayLayout(through:from:)`, called from
`laidOut(writing:)`), and `displayLayout(of:)` makes the text's own layout
first where its hidden one is of another text, so a measure, which asks for
the hidden one, splices too. `EditorAppWriteLayoutTests` checks both layouts
against the texts laid out afresh, and that nothing is laid out whole.

**The scroll through an app's write** (2026-12-06, HUNT-EDITOR-WRITES,
measured: `Tools/SwiftUIProbes/Editor scroll through an app write
(HUNT-EDITOR-WRITES)/`). `NSTextView`, and SwiftUI's `TextEditor` over it, keep
the scroll where it was when the app edits the text: lines put in above push
what is on screen down, and a caret the edit carries off the screen is not
followed. TUI's editor keeps its top line through an app's write too, so the
first matches; it follows a caret carried off the screen, as it follows the
caret after anything but the wheel, which `NSTextView` does not. Put to the
owner as a question (follow it, as now, which keeps a log's tail on screen
when its caret is at the end; or leave the scroll be, as `NSTextView` does):
**EDITOR-FOLLOW (a), 2026-12-06**, keep following it, recorded as deviation
T17.

**Undo through an app's write** (2026-12-06, EDITOR-UNDO, measured:
`Tools/SwiftUIProbes/Editor undo through an app write (EDITOR-UNDO)/`). Until
this, any write of the app's to the text forgot the editor's (and a field's)
whole history, so an editor whose `onChange` upper-cased what was typed had
nothing to undo (hunt finding HUNT-EDITOR-WRITES). SwiftUI's `TextEditor`
keeps its `NSTextView`'s steps, in the window's undo manager, the one
`\.undoManager` is; the app's write is no step of its own. An `onChange` that
upper-cases the typing leaves one step for the run, its undo taking the
upper-cased letters back and its redo putting them back. But the steps keep
their places in UTF-16 units: after an edit above them an undo took back the
app's text instead of the typing, after one between them the older step's
undo raised (`NSRangeException`, the app ended), and after a text replaced
whole the undo cut its first three letters away. SwiftUI's `TextField` is no
model: its field editor's steps are in an undo manager of their own, not the
window's; the app's write is a step there; its undo changes the field and
never the bound text, even after the field ends editing; and the focus
leaving takes every step away.

**The owner's model** (ruling EDITOR-UNDO, 2026-12-06). The lane first
carried every step through any write of the app's, moved by it (as SwiftUI's
editor keeps them, but in bytes, so the undo took back the right text), and
put the field to the owner. The owner ruled instead that undo steps back
through time: it never ends the app, never brings back a text that never was
(but where the app asks, case 4), and the field and the editor behave the
same. The app's write to the bound text is one of four things
(`TextUndoHistory.followAppWrite(to:drawnInPass:preserving:in:caret:)`):

1. **Folded** — a write drawn in the frame that first drew the control's own
   write (`StateStorage.currentPass`): an `onChange` of the text, which runs
   once the frame's walk is done and is walked again in the same pass. The
   newest step, the person's, keeps the text before it whole, so its undo
   gives that back whatever the app made of the typing, and a run of typing
   goes on through the write, as SwiftUI's does.
2. **A barrier** — any other write: a document loaded, a sync, an append, a
   reformat, the same upper-casing a frame later. The history forgets every
   step, undo and redo, and takes them out of the app's undo manager, as the
   controls did with every write before this. Two editors on one binding are
   each an app to the other, so one's undo never takes the other's edit back.
3. **A step of the app's own** — a write drawn in the frame of the person's
   edit when the app registered a step with `\.undoManager` in that frame
   (an autocorrection's): the manager's newest step is then no longer the
   control's (`TextUndoBridge.isNewestStep(_:on:)`). A running app's run loop
   makes the frame's registrations a step of their own, apart from the key's
   (as `HeadlessApp` does after each frame). The history keeps an entry for
   it above the person's step (`Entry.isAppStep`), its mark in no manager; a
   later write that takes the text exactly one such step back or forward is
   that step's undo or redo by the app (`followAppStep(to:)`), and moves the
   entry to redo or back. So the steps interleave in the manager's one
   timeline: undo takes back the correction, then the typing; redo brings
   back the typing, then the correction.
4. **Moved around** — a write made under `Transaction.preservesTextUndo`, a
   new public property set with SwiftUI's custom-transaction-value pattern
   (a private `TransactionKey`). The frame the write is drawn in carries the
   transaction (`\.transaction`), where the control reads it. Each step's
   undo and the app's edit are moved past each other, newest first, as two
   edits of one text: a step the edit is wholly before or after is kept,
   moved by it, its caret with it; redo the same; a step whose text the edit
   changed goes, with every one before it, and a redo it reaches with every
   one after it. The history's carets are bytes of their texts, the editor's
   converted through its layout and the field's through its text, so they
   move with the steps.

An editor bound to an `AttributedString` follows 1 to 3, which need no edit
of its text; its steps keep the value whole and cannot be moved, so it takes
4 as a barrier. A write in the same burst of input as an undo, before any
frame has drawn it, is followed from inside the undo without its transaction,
so case 4 is a barrier there. No per-view modifier: the owner was wary of the
feature creep, and keeping the steps is asked for at the write. The deviation
is T18. `TextUndoAppWriteTests` checks each case against the history, and
`TextUndoAppWriteControlTests` each through real frames, in a field and an
editor; `TextUndoReplacementTests` that a replacement still leaves nothing to
undo.
