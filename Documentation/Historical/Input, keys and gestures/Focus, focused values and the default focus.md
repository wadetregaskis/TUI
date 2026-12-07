# Focus, focused values and the default focus

*When a focused-value reader sees its publisher, what "when no other view has
focus" means, the focused objects declined, and how a focused `.focusable()`
view looks, and a default naming a row a long container has not built. Ids:
B34, B34-FULLER, B35, C9, A-FOCUSABLE-1, DEFAULTFOCUS-FAR.*

## In short

A reader drawn ahead of its publisher catches up a frame later (kept: both
fixes cost every frame). A preferred default focus applies when no other view
has focus, read the way B35 records. `@FocusedObject` and its modifiers are
declined. A focused `.focusable()` view breathes the standard focus tint behind
its cells (A-FOCUSABLE-1). A default naming a row a windowed column has not
built is looked for among its rows, as a `@FocusState` write is
(DEFAULTFOCUS-FAR).

## The record

### B34. A focused-value reader drawn ahead of its publisher catches up a frame later

*`FocusedValue`, `FocusedBinding`, `View.focusedValue(_:_:)`,
`View.focusedSceneValue(_:_:)`*

SwiftUI's readers are mostly `Commands` and toolbar items, which are updated
outside the view graph. A terminal has neither, so TUI's readers are views,
and they usually sit beside the publisher — a detail pane next to a list, a
status line above it — and are drawn before it in the same walk.

**Shipped:** a read answers from this frame's publications where the publisher
has already posted, and from last frame's where it has not. Every table handed
to a reader during a render is kept, and the reading is repeated at the end of
the pass against the frame's final publications and focus; if it differs, the
run loop is asked for one more frame. So a reader shows a value that changed
this frame one frame late (about 17 ms at the default rate), and a value that
did not change at once. A value that cannot be compared — a closure, a
`Binding` — counts as unchanged while the same view publishes it, so a closure
rebuilt every render cannot keep the loop spinning; a `Binding` reads through
to its source wherever it is read, so it is never stale either.

**Amended 2026-11-23 (H-42, from hunt finding FOCUS-4):** the
repeat at the end of the pass reads this walk's publications alone, not last
frame's beneath them as a reader does. Repeated through both, a publisher gone
this frame — taken away by an `if`, or publishing `nil`, which posted nothing —
still answered with its old value, agreed with every reader that had read it,
and no frame was asked for: a command gated on the value stayed enabled until
some other event drew a frame. A modifier publishing `nil` now posts an empty
table, which stands in for its last publication, so a reader drawn after it
reads nothing at once. And a reading is kept from one read to the next until a
publication, a new walk or a different focus (the menu-open focus included)
changes it (FOCUS-10): every read had merged, filtered and sorted every
publication afresh — 120 readings a frame for 30 readers, now 2.

Two smaller readings, both SwiftUI-silent:

- Of several scene values for one key with none on the focus's path, the
  first published in the tree wins.
- A reader on the page beneath a sheet (the dimmed backdrop) reads the live
  tree's publications; the backdrop's own publishers publish nothing, since
  they are a picture of the page.

**The fuller version** removes the late frame: a publisher-only walk before the
real one, or deferring the readers' subtrees to the end of the walk. The first
is a second walk of every page that uses the API (a measure-shaped walk that
renders nothing, which the memos would mostly serve); the second breaks the
one-pass layout. Neither seems worth it for a one-frame delay that only a
reader ahead of a changing publisher sees. **A/B owed:** a reader records an
unkeyed read, so every memo above it declines to store; on a page whose root
holds a reader that is the whole page. Publishers are replayed by the memo, so
they cost nothing on a served frame.

### B35. What "when no other view has focus" means for a preferred default

*`View.prefersDefaultFocus(_:in:)`, `View.focusScope(_:)`, `ResetFocusAction`,
`EnvironmentValues.resetFocus`*

SwiftUI's documentation says the preference "sets the initial focus preference
when no other view has focus", is "limited to the focusable ancestor that
matches the provided namespace", and that a reset reevaluates default focus
"when the currently-focused item is within the provided namespace". Its
examples are tvOS ones. Three readings were needed:

- **Who has focus.** TUI focuses the first control of a screen or a newly
  presented sheet by itself, mid-render. That choice is not counted as a view
  having the focus, so the preferred control takes it from there; a focus the
  user, an app's `@FocusState` write or a `.defaultFocus` put somewhere is
  left alone. While an unapplied scope or preference is on screen the
  automatic choice waits for the end of the pass, so the first control inside
  a scope does not flicker through the focus; one before the scope can (it has
  registered before the scope was seen).
- **Once.** The initial preference is applied on the frame it first appears,
  then spent until its scope leaves the screen — the rule `.defaultFocus`'s
  `.automatic` priority already follows here.
- **No scope.** A preference whose namespace has no `.focusScope` applies to
  the whole screen, and a reset in that namespace moves the focus from
  anywhere.

**The alternative readings** are each a line to change: count the automatic
choice as holding the focus (then a preference only ever acts on a reset), or
make a scope-less preference inert. Neither has an obvious use. Not probed on
a SwiftUI build: focus needs a key window, which an offscreen hosting view does
not have.

**Decided 2026-10-12: an explicit focus overrides the default focus, and the
automatic choice must not count as held.** The first holds today: a focus the
user, an `@FocusState` write, a pending request or `.defaultFocus` put
somewhere is left alone (`FocusScopeTests`, `initialFocus` and
`initialFocusInsideScope`). The second holds only on the render pass that
makes the choice: each pass clears the mark (`FocusScopeRegistry.beginPass`), so a
scope that appears on a later frame, while the focus is still the automatic
pick, does not take it (`doesNotSteal`). So "who has focus" above is true for
one pass only. **Lane owed, one commit** (shipped 2026-10-13, below): keep the mark across frames until a
real focus event (a user's move, a click, an app's write or `.defaultFocus`),
and end it on any input delivered to the automatically focused control, so
focus never moves from under someone typing; a new test for a scope that
appears while the focus is still the automatic pick.

**Shipped 2026-10-13 (BITEMS1):** the mark lasts across frames. It ends when
the focus moves off the chosen control by any path, when anything focuses
that control explicitly (a click on it), and when a key is offered to it —
taken or not, or taken by an `onKeyPress` on its way there — or a press or a
wheel over it is taken (`wheelEndsTheAutomaticChoice`). The first-control
fallback at the end of a pass is the manager's choice too, as is the
neighbour an untouched choice falls back to when it leaves, at a pass's end
or unregistered by the app (`unregisterKeepsTheChoiceAutomatic`); a
`.focusHandoff` target (the app named it) and a page's focus restored when a
sheet closes are not. Tests: `takesTheUntouchedAutomaticFocus` (a scope
three frames on takes it), `doesNotSteal` (Return pressed it first) and
`declinedKeyEndsTheAutomaticChoice` (a key the button ignores).

### C9. `@FocusedObject`, `focusedObject(_:)`, `focusedSceneObject(_:)`

*`FocusedObject` (and its `Wrapper`, `init()`, `wrappedValue`,
`projectedValue`), `View.focusedObject(_:)`, `View.focusedSceneObject(_:)`*

All three take an `ObservableObject`, the Combine-based family §2.3 of the
compatibility doc declines for the whole framework. The `@Observable` forms
SwiftUI offers beside them ship — `@FocusedValue(Model.self)`,
`.focusedValue(model)`, `.focusedSceneValue(model)` — so the map entries are
`differentShape`, naming those.

### A-FOCUSABLE-1. How a focused `.focusable()` view looks

*`View.focusable(_:)`, `View.focusable(_:interactions:)`,
`View.focusEffectDisabled(_:)`*

SwiftUI on macOS draws a focus ring round a focused custom `.focusable()` view.
TUI drew nothing: the view took Tab and the keys and never said so, and an app
had to draw its own look from `\.isFocused` (tuidisk's treemap tinted its own
caption). Put to the owner on 2026-11-20 with three options: (a) keep that and
document it, (b) a breathing focus tint behind the view's cells in the standard
focus colour, off under `.focusEffectDisabled()`, (c) a real ring, which needs
a cell on every side of the view and so changes its layout.

**Decided 2026-11-20: (b).** A focused `.focusable()` view draws the standard
breathing focus tint behind its cells, in the standard focus colour;
`.focusEffectDisabled()` turns it off. It does not show on cells that set their
own background, such as a filled `Canvas`, which is accepted and documented.
The owner asked for the way to customise the look to be made clear and easy to
find.

**Shipped 2026-11-20.** The tint is the neutral focus wash a list's cursor row
breathes on a row that is not selected (`Palette.focusWashEmphasis(appearsActive:)`),
painted behind the finished content by the painter a menu's focused row uses
(`FrameBuffer.onHighlight`), so it is in the palette, breathes on the shared
clock, reverses without colour (breathing by weight where the host draws bold),
holds still in the plain wash in an inactive window, and drops the content's own
runs while it breathes, as a cursor row does. Under Differentiate Without Color
it is a still reversal over the colours, as a focused button's is. It is
gated on `RenderContext.indicatesFocus(_:)`, so `.focusEffectDisabled()` above
the modifier removes it. Nesting needed no rule of its own: the tint follows
the focusable's OWN stop, and a control inside it registers a stop of its own,
so at most one of them holds the focus and draws it. The customising path is
`FocusSystem.md`'s "Your own focus look": `.focusEffectDisabled()`, then
`@FocusState` with `.focused(_:)` in the view that owns the state, or
`\.isFocused` read below the modifier. Not a deviation from SwiftUI's API: it
is a terminal rendering of SwiftUI's ring. Tests: `FocusableFocusTintTests`,
and `.focusable()` in `FocusEffectDisabledTests`' sweep.

### DEFAULTFOCUS-FAR. A default naming a row a long container has not built

*`View.defaultFocus(_:_:priority:)` in a grouped `Form` or a `GroupBox` past 256
rows in scroll content*

Past 256 rows, TUI builds only the rows on screen of a grouped form and of a
`GroupBox` in scroll content, where SwiftUI builds every row (A-SCROLLFIT-1 in
the deviations record). WINDOWED-FIX (2026-12-06) made a `@FocusState` set to a
row not built find it: while the value waits for its control, the column draws
its rows against a scratch focus manager until one binds the value, and draws
that row for the ring, so its control registers and the value focuses it
(`StackBoundFocusSeek.swift`). It left `.defaultFocus` out, as a separate
registry (`FocusManager.setDefaultFocusValue`) whose SwiftUI behaviour was not
measured. So `.defaultFocus($focus, 300)` on a 400-row grouped form focused the
first row, where the same form drawn whole focused row 300 and scrolled to it.

**Measured** (`Tools/SwiftUIProbes/Default focus on rows off screen`, macOS
15.8.3): SwiftUI on macOS applies no default when its window opens, for text
fields, even three of them; the earlier probes had not seen one either, though
they also ran unactivated. Where it does apply one, on a `@FocusState` write
into the region carrying it (as H-70 saw), the default reaches row 300 of 400 in
a grouped form (scrolled in), a `GroupBox` and an eager stack (not scrolled),
and not in a lazy stack, which has not made the row: exactly where a
`@FocusState` write reaches one. TUI applies a default when its scope appears,
since something always has the keyboard in a terminal, and that is unchanged.

**Decided 2026-12-06, as the owner's WINDOWED-FIX item 4 decided for
`@FocusState`: match the container drawn whole.** A default not yet applied is looked for as a waiting
`@FocusState` value is, by the same walk, so there is one seek for both
registries (`boundFocusToSeek` takes the waiting values of both;
`FocusManager.unresolvedDefaultFocusValues`). A default has one shot, on the
pass it is declared, so the walk runs on that pass (and the frame's rewalks)
and not after: a default naming no row walks the rows once and is spent, and
the first control takes the focus. The first control does not take the focus
by itself while a default waits (`register` holds it off), so nothing is
focused on the way, and the first frame written has the focus on the row. A
column looks when a control bound to the same store has drawn in it, and not
when the default's control has drawn outside it; on the pass a default is
declared its store often has no control registered at all yet (a column's
rows on screen register after it decides which rows to draw), and then every
column that seeks looks, once. That one walk is the price of a default in a
scope holding a long windowed column of other rows. An app's `LazyVStack`
does not look, as SwiftUI's lazy stack does not make the row. Tests:
`WindowedDefaultFocusSeekTests`; plant-checked (the seek ignoring defaults,
a default never spent, the first control taking the focus while a default
waits, a lazy stack that seeks: each fails its test).
