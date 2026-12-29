# Scroll anchoring

**Status:** specified (by the project owner, 2026-07-17) and **shipped** —
every row of §2 reads Shipped or Resolved, and the work is on `main` (the
`locating-without-drawing` branch it grew on was fast-forwarded). This is a
feature in its own right — related to, but
conceptually distinct from, [Locating things without drawing them](<Locating things without drawing them.md>), whose
anchor machinery is the natural substrate for it. This document records the
spec so no interim decision forecloses it, maps what exists today onto it,
and holds the open recommendations.

---

## 1. The specification

### 1.1 Anchor modes (code-settable)

| Mode | Meaning |
|---|---|
| **Top** | The view stays at the top, irrespective of rows being added, removed, or moved. |
| **Bottom** | The view stays at the bottom, irrespective of row changes (follow-the-log). |
| **Row** | A specific row stays in the same place on screen wherever possible, as other rows change around it. If a scroll is *forced* (rows above it removed, screen space must fill), the row pins to the nearest achievable position — and the anchor setting itself is unchanged. |
| **Window** (default) | Technically *no anchor*: what is on screen stays where it is unless an explicit action moves it (user scrolling, focus-driven reveal) or it must move to avoid rendering gaps (rows removed off the bottom → scroll up so no erroneous blank lines, observing the over/underscroll settings). *Revised by the owner on 2026-10-12 (§5):* by default the row at the top keeps its line as rows are inserted, removed or resized above it, as SwiftUI's lazy stacks keep theirs; `.scrollWindowHold(.offset)` keeps the scroll position **in line coordinates** instead, which is what this row said until then. |

### 1.2 User adjustability (code-settable, default on)

Whether the end-user may adjust the scroll position at all. When disabled,
scrollbars and other scroll chrome still render, in a disabled state.

When enabled, user actions move a **shadow** anchor mode — the code-set mode
is always preserved underneath:

- Selecting a row → shadow-switches Top/Bottom modes to **Row** (the
  selected row).
- Scrolling → shadow-switches to **Window**.

### 1.3 User-side restore of the code-set mode

- **Home** restores an anchor-to-top default; **End** restores
  anchor-to-bottom.
- **Sticky edges**: deliberately pushing *past* the top or bottom — arrow
  keys, wheel, trackpad, scrollbar — re-engages the corresponding edge
  anchor. Merely *grazing* the edge (a scroll that happens to land exactly
  there, no further) does not stick.
- **Re-selection is the Row restore** (owner decision, 2026-07-31): picking a
  row is how a user takes row-anchoring back, whether or not a scroll released
  it first. Window needs no gesture — it *is* the released state. See §3.1.

### 1.4 Code-side restore

Programmatic re-assertion of the code-set mode, so apps can wire explicit
"Return to top" / "Follow latest" buttons. Mechanism: see §3.2 below.

```mermaid
stateDiagram-v2
    [*] --> Declared : "initial frame (.defaultScrollAnchor)"

    state "Code-set / Declared" as Declared {
        Top
        Bottom
        Window
    }

    Top --> Row : "User selects row\n(shadow-switch)"
    Bottom --> Row : "User selects row\n(shadow-switch)"
    Top --> Window : "User scrolls away\n(shadow-switch, binding = .window)"
    Bottom --> Window : "User scrolls away\n(shadow-switch, binding = .window)"
    Row --> Window : "User scrolls away\n(shadow-switch, binding = .window)"

    Window --> Top : "Home or sticky push past top\n(when declared = Top)"
    Window --> Bottom : "End or sticky push past bottom\n(when declared = Bottom)"
    Row --> Top : "Home or sticky push past top"
    Row --> Bottom : "End or sticky push past bottom"
    Window --> Row : "User re-selects row\n(when declared is Top/Bottom)"

    Window --> Declared : "Code writes anchor = nil\n(restore default)"
    Row --> Declared : "Code writes anchor = nil\n(restore default)"
    Declared --> Row : "Code writes anchor = .row(id)"
```

### 1.5 Overscroll / underscroll

Settings for whether — and by how much — the scroll position may exceed the
content, at both ends, specifiable as **absolute** rows (`5`) and
**relative** expressions (`height − 1`).

A push into an allowance stays where it was pushed. The one exception is
SwiftUI's bounce: under `.scrollBounceBehavior(.always)` an end given no
allowance springs back once the scroll goes idle (§3.3, 2026-10-13).

---

## 2. What exists today, mapped honestly

| Spec item | State (all on `main`) |
|---|---|
| Bottom mode | **Shipped**, on every scrollable (`db848b03`, `2d9931e3`). Starts at the tail and follows appends; scrolling up releases it and scrolling back re-engages, because engagement is POSITIONAL (being at the tail *is* the follow — no stored flag to fall out of step). Available from the declaration *and* from a bound `.anchorPosition`, whose write jumps to the edge (§3.2's `anchor(to:)`). **End re-engages** it explicitly. "At the tail" means the tail **as last drawn** — content AND viewport from the frame the user is looking at (`ScrollViewHandler.tailAsLastDrawn`, the `ScrollView` twin of `ItemListHandler.bottomFollowBound`): judged against this frame's viewport, a terminal that shrank released the follow (`df0bd527`). A glued frame whose tail is an estimate re-glues until the tail holds still (at most four passes): once was not enough for a burst of wrapping lines, and the log let go of its end (`a489def4`). A glued frame renders at the tail as last drawn and moves to the new tail AFTER the render, so a tail that moved further than the band's one row of margin — a terminal that shrank (fewer lines, or narrower so the rows wrap taller), or several rows arriving at once — needs the band drawn again there (`coverSnappedViewport`). The full walk under 256 rows returned no slice, so nothing could see that it had drawn only the rows around the old offset: the frame showed blank lines where the newest rows belong, and the follow held, so the next frame drew them — whenever something next changed. It now reports the lines it drew (`ScrollContentReply.drawnLines`), which `coverSnappedViewport` checks as it checks a slice (2026-09-23; found by the Stress `chat` session under `--resize-every 25`). |
| Top mode | **Shipped** (`28ef33e6`), and smaller than it looks. Top asks only that the view stay at the start, and a scroll offset of 0 is not moved by *any* data change — so once the edge modes stopped hijacking the row-identity re-bind (below), Top needed no offset logic at all. Writing `.top` into the binding jumps there; after that it is positional like Bottom. It is deliberately indistinguishable from Window once the user has scrolled away — snapping back unconditionally would nail a `.defaultScrollAnchor(.top)` view to the top and make it unscrollable, which is worse than useless. |
| Window mode (default) | **Revised 2026-10-12 (§5):** the default holds the row at the top again — on every scrollable that can, away from the top edge, as a policy the scroll view decides each frame — and what the rest of this row describes, the position kept in line coordinates, is `.scrollWindowHold(.offset)`. **Resolved (slice 1).** Was divergent: the uniform-extent path behaved as Window, but the anchored (variable-height) path re-bound its anchor to the row's identity every frame (§5f ladder), so an insert-above *held the row* — Row semantics, silently, as the default. Policy is now explicit: `ScrollAnchorMode` (Top/Bottom/Row/Window) is resolved from the environment and passed to `rebindAnchor(mode:)`, which **skips the key re-bind in Window mode**, keeping the ordinal and therefore the position in line coordinates. The ladder machinery is untouched — it now runs only for the row-holding modes, exactly the one branch this row predicted. `AnchorLadderTests` asserts the new default (prepending shifts the view); the test that asserted the placeholder row-holding default was retargeted, not deleted. Note the trade-off the original entry recorded: identity-binding also stabilised against extent-estimate error, so Window leans harder on the estimate — watch for drift on very large variable-height data. |
| Row mode | **Shipped.** `.anchorPosition(_:)` designates a row, and every scrollable holds it — the three stack render paths, `List`, and `Table` (`017683fa`; Table had never been wired to the anchor at all). See §3.4. The one remaining restriction is that a raw stack must be LAZY. |
| Gap avoidance | **Resolved.** Clamping (`maxOffset`) prevents scrolling past the end, and content shrinkage pulls the view up; the caveat this row used to carry — "no over/underscroll allowance to observe" — predates §1.5 shipping. It now observes one, and §1.1's "observing the over/underscroll settings" is satisfied in the way that reads backwards at first: after a shrink the offset clamps to the new `maxOffset` while a **legal excursion survives**, so the content can still sit off its edge. That is the allowance being honoured, not a gap — blank space the app permitted is not erroneous. In particular a view whose content shrinks until it FITS may still hold its excursion, which §3.3 records as an owner decision ("a view whose content already fits may still overscroll") and `ScrollStickyEdgeTests.fittingContentStillOverscrolls` pins. Do not "fix" it: measured 2026-07-31, and it looks like a bug precisely until you find those two. |
| User adjustability toggle | **Shipped** (`bc3c829d`) as `.scrollDisabled(_:)`, SwiftUI's own name. Gates gestures only — wheel, scrollbar, scroll keys, drag auto-scroll — while `scrollTo`, anchors and reveal-on-focus keep working, and a List still follows its selection. Chrome renders in a disabled state, and a blocked wheel tick chains to the parent rather than being swallowed. See below. |
| Selection → Row shadow-switch | **Shipped** (`04b3034c`), and widened into the §3.1 restore. Selecting a row — by key or click — turns a Top/Bottom anchor into Row on that row, via `ItemListHandler.anchorOnSelection(at:)`, whether the view is undeparted or has been released to `.window` by a scroll. One negative survives and is tested: a **declared Window** never starts holding a row, because its app asked for no anchoring. |
| Sticky edges | **Shipped.** Home/End engage their edge (§1.3's first bullet), and the push-past half now works on every scrollable: a step the content cannot absorb — wheel, arrow, or scrollbar arrow — engages that edge. The spec's "grazing must not stick" caveat holds **structurally**, with no timing or gesture heuristics: `userScrollFine(by:)` tries ordinary movement first, so the step that merely reaches an edge is spent getting there and only the next one reaches the sticky branch. A view whose content FITS is excluded — it sits at its top and bottom at once, so "past the bottom" names nothing there. |
| Code-side restore | **Shipped** as §3.2 designed it: writing into the bound `.anchorPosition` IS the restore. `.top`/`.bottom` jump to that edge (`anchor(to:)`), `.row(id)` pins that row (`anchor(toRow:)`), `nil` returns to the declaration (`restoreDefaultAnchor()`). No proxy extensions were needed. `ScrollViewReader` / `ScrollViewProxy.scrollTo(_:anchor:)` remains for one-shot SwiftUI-parity seeks. |
| Over/underscroll | **Shipped** on every scrollable (`dbd0fa1f` ScrollView, `b0661dfd` List/Table) as `.scrollOverscroll(top:bottom:)`. The "additive parameter" hope in this row was wrong and §3.3 records the measurement: widening `scrollOffset`'s range TRAPS. The excursion is a separate signed rendering quantity instead, which left the offset's domain — and therefore every data-indexing consumer and both "N more" counts — untouched. |

### 1.6 SwiftUI's anchor ROLES (added 2026-08-17)

`defaultScrollAnchor(_:for:)` splits the unlabelled modifier's two questions:
**`.initialOffset`** (where the view opens) and **`.sizeChanges`** (what it
holds as content grows). Nothing above changes — the split is expressed as one
sentence, *the opening frame consults the opening anchor and every frame after
it the standing one*, which for a view using the unlabelled form substitutes a
value for itself.

It has to be that way round rather than an extra opening seek, because §1.1's
opening placement **is not a separate step**: the follow rule glues on frame one,
and that is what lands a `.bottom` view at the tail. A `.bottom` stated for
`.sizeChanges` alone therefore needs the opening frame to consult something that
is *not* `.bottom`.

The opening frame is glued **by definition** — `!hasOpened` — and no longer by
the numbers. It used to follow from them: a view with no content yet is at its
own bottom (`offset 0 == maxOffset 0`). That stopped being true in every app on
2026-08-07 (`69e36229`), when the first frame's header-sizing walk became a
measure: the walk records the real content height before the first render, and
a `.bottom` view opened at its TOP until `6bcbbfbe`. The glued opening frame
also moves the offset to that recorded tail BEFORE the content renders, as End
does (`5130e4b0`): a lazy stack under 256 rows draws only the rows around the
offset it is given, so a frame rendered at 0 and re-glued afterwards opened on
blank lines. Tests that render a view directly run no such walk, which is why
none saw either; `HeadlessApp` drives the real loop.

The handlers' captured opening mode carries a third state ("nobody stated an
opening role") which defers to the standing one — that is what keeps every test
that sets `declaredAnchorMode` by hand behaving exactly as before. The
environment needs none since 2026-10-05: it keeps the unlabelled anchor and the
role anchors apart, and a role's anchor, where one is stated, wins over the
unlabelled one wherever either is written — SwiftUI's precedence, measured. A
`nil` role anchor states nothing and defers to the unlabelled one, again as
SwiftUI's does. (Before, the unlabelled modifier wrote every role's anchor
itself, so the call nearer the view won.) Row mode and the bound
`.anchorPosition` remain TUI-specific, for the reasons recorded in
`SwiftUI compatibility guide.md`.

### 1.7 The alignment role, and the two growing-content idioms (2026-10-05)

SwiftUI's third role, **`.alignment`**, says where content SHORTER than the
viewport sits, and its unlabelled `.defaultScrollAnchor(.bottom)` states it too:
three rows of a chat sit at the bottom of the view (measured). TUI's
`ScrollView` now does the same (decisions A8), at the anchor's `y` of the room
left over, rounded down to a line. It is a placement, not a policy, so it is not
quantised to the edges as the other two roles are, and it changes nothing about
§1.1: content that fits has an offset of 0 and a maximum of 0 whatever the
alignment, the drawn viewport is slid down by the room (`alignmentShift`,
through the overscroll slide), and the slide carries the hit regions with the
lines. `List` and `Table` ignore the role, as macOS's do.

That gives the two growing-content idioms one spelling each, and both are
tested (`ScrollAnchorAlignmentTests`):

| Want | Spelling | Short | Once it fills the view |
|---|---|---|---|
| A chat: starts at the bottom, grows upwards | `.defaultScrollAnchor(.bottom)` | at the bottom | follows the tail |
| A log: starts at the top, grows downwards | `.defaultScrollAnchor(.bottom, for: .initialOffset)` `.defaultScrollAnchor(.bottom, for: .sizeChanges)` | at the top | follows the tail |

The second is what the unlabelled `.bottom` did before 2026-10-05. Both follow
by the same positional rule: content that fits is at its own tail (offset 0 is
its maximum), so the frame that first overflows is glued and lands at the new
tail. (`.bottom, for: .sizeChanges` alone does the same for content that starts
short; the `.initialOffset` half is what opens a log that is already long at
its end.) One SwiftUI quirk is not copied: bottom-aligned content that outgrows
its room by more than one step at once lands SwiftUI's view at the top
(measured); here it stays at the tail, as SwiftUI's does a row at a time.

---

**Substrate compatibility:** the locating work *enables* rather than
obstructs this feature. All four modes are policies over the same
persisted triple the anchored path already keeps — (row key, ordinal,
offset-within) — plus the glue rule; the shadow/code split is one extra
stored mode enum; nothing in the sliced pipeline, the reply channel, or
the seek ladder assumes a particular policy.

---

## 3. Recommendations (open for owner review)

### 3.1 User-side restore of Row / Window defaults

**Owner decision (2026-07-17): Home and End keep their literal, well-known
meanings — scroll to top and bottom respectively — everywhere, always.**
Redefining Home as "restore the code-set anchor" was considered and
rejected: it would make Home behave inconsistently across Lists / Tables /
ScrollViews depending on each one's configured default.

**SETTLED (owner decision, 2026-07-31): re-selection is the Row restore. No
new keybinding.**

Selecting a row is the gesture. Window needs none — it is the released state,
and scrolling is how you reach it. The rejected alternative was a modified Home
(Option-Home) meaning "restore the code-set anchor": it generalises to all four
modes, but it spends a chord on a demand nobody has demonstrated, and modifier
forwarding on Home/End is *unmeasured* across terminals (Terminal.app strips
modifiers from Up/Down while keeping them on Left/Right, so this is a live risk
rather than a theoretical one). If it is ever revisited, probe per
`Documentation/Terminals/Terminal compatibility survey.md` first.

**What the decision required in code.** The gesture did not previously work as
a *restore*: `anchorOnSelection(at:)` also demanded the view be undeparted
(`binding.wrappedValue == nil`), so once a scroll had released it to `.window`,
selecting a row did nothing — there was no way back to row-anchoring at all,
which is precisely the situation a restore is for. That guard is gone. The
scoping that remains is the one the spec actually states: the declared anchor
must name an edge, so a declared Window (an app that asked for no anchoring)
still never starts holding a row on a mere selection. A code-set `.top`/
`.bottom` is overwritten too — an app that re-asserted "follow the log" and a
user who then picks a row want the same thing.

`ScrollAnchorPositionTests.selectionLeavesReleasedViewAlone` asserted the old
behaviour and was **retargeted, not deleted**
(`selectionRestoresRowAfterRelease`), alongside a new case for the code-set
edge. Verified live in the Example's "Selection becomes the anchor" section:
click a row → `holding row 25`; wheel → `released (.window)`; click a row again
→ `holding row 19`, with the viewport unmoved by the re-anchor.

**Caveat worth keeping.** This decision is comfortable partly because Row is
not a *declarable* default: `ScrollAnchorMode.resolved(defaultScrollAnchor:)`
maps a `UnitPoint` and can only yield Top, Bottom or Window, so "restore to the
Row the code designated" names something that cannot yet exist. Row is reachable
only through the binding. If a declarative Row designator is ever added, revisit
— the "unearned keybinding" argument weakens once an app can declare a specific
row as its default.

### 3.2 Code-side restore — SUPERSEDED (owner decision, 2026-07-21)

~~Proxy extensions `restoreDefaultAnchor()` / `anchor(to:)` / `anchor(toRow:)`.~~

**Replaced by a single bound anchor**, which subsumes all three:

```swift
public enum ScrollAnchor<ID: Hashable> { case top, bottom, row(ID), window }

List { … }
    .defaultScrollAnchor(.bottom)     // the DECLARED anchor (SwiftUI parity)
    .anchorPosition($anchor)          // Binding<ScrollAnchor<ID>?> — live
```

**A non-nil binding overrides the declaration; `nil` means "no departure from
it".** Because a declarative modifier is re-asserted every render, the declared
anchor is always recoverable — so the framework needs no hidden shadow state,
and writing `nil` *is* `restoreDefaultAnchor()`. Writing `.row(id)` is
`anchor(toRow:)`; writing `.top`/`.bottom` is `anchor(to:)`. All three proxy
methods, and the `ScrollViewReader` wrapper they required, disappear.

**`nil` and `.window` are deliberately distinct.** `.window` is an *explicit
release* (the user scrolled away); `nil` is *never left*. Without that split
the binding could not answer "am I still following the log?" — with it, that
question is `anchor == nil`. An earlier `Binding<ID?>` sketch could not express
it: `nil` would have had to mean both "restore the declaration" (app-written)
and "released from it" (framework-written), which are opposites.

`.top`/`.bottom` are **positional**, `.row` is **identity**, and they are not
interchangeable — encoding the edges as sentinel row ids would collapse exactly
the divergence they exist to express (`.bottom` re-targets to the new last row
on append; `.row(lastID)` pins to the old one). See `ScrollAnchor`'s doc
comment.

Note the framework currently writes back only the id-free cases (`.window` on
user scroll); `.row` write-back needs the selection↔anchor wiring of §1.2 and
lands with it.

*Not yet reconsidered:* whether an app also wants a read-only *effective* mode
when the binding is `nil` (it reports "following the declaration", not which
edge). Deferred until a real use asks.

### 3.3 Over/underscroll API — SETTLED (owner decision, 2026-07-26)

```swift
public enum ScrollOverscroll {
    case none
    case rows(Int)              // e.g. 5 rows past the edge
    case viewport(minus: Int)   // the viewport height in LINES, less n — `minus: 0` is a full viewport
}
.scrollOverscroll(top: .rows(5), bottom: .viewport(minus: 1))
```

Chosen over the earlier `.absolute` / `.viewportRelative(-1)` sketch because
the call site reads as prose and the relative case says what it means; per-end
(`top:` / `bottom:`) rather than one value, since §1.5 specifies both ends
independently.

`.rows(n)` counts ROWS; `.viewport(minus: n)` counts LINES — the content area
less the "N more" indicator's line where one is drawn. The two units coincide
for single-line rows and diverge by the row height for multi-line ones, which
is exactly where the `Table` got it wrong: its multi-line path resolved the
allowance against a visible-ROW count, so `.viewport(minus: 8)` meant "rows
visible − 8" lines there while the `List` twin meant "viewport lines − 8".
Both now go through `ItemListHandler.resolveOverscroll(environment:
contentHeight:reservesIndicatorLine:)`, which takes the content area in lines
so the unit cannot drift again.

**A view whose content already fits may still overscroll** (owner decision).
The allowance is not gated on overflow: a short view can be pushed its full
allowance past the edge and stops there. Note this deliberately *diverges* from
`scroll(by:)`'s existing `maxOffset > 0` guard, so the excursion
cannot simply ride on that path — the guard governs the offset, and the
excursion is a separate quantity (below).

Interacts with: clamp maths, the "N more" indicators (which must not count
overscroll as content), sticky-edge detection (pushing into overscroll is
the definitive "deliberate" signal — a nice synergy: the overscroll region
makes edge-stickiness discoverable and grazing-safe by construction).

**Implementation constraint, measured 2026-07-21 — overscroll must NOT be
expressed as an out-of-range `scrollOffset`.** §2's note that the allowance
is "an additive parameter, not a rework" is too optimistic: widening
`clampScrollOffset`'s bounds so the offset itself may go negative (or past
`maxOffset`) reaches consumers that assume the offset is in `[0, maxOffset]`
and **traps**, not merely misdraws —

- `_ListCore.swift` `(0..<handler.scrollOffset)` — a negative offset is a
  fatal range (`lowerBound <= upperBound`); an over-max offset indexes
  `source.row(at:)` past the data.
- `ScrollView.swift` `full.lines.dropFirst(scrollOffset)` — `dropFirst`
  traps on a negative count.
- `ScrollableOffsetState.hasContentAbove` / `rowsAbove` (`scrollOffset > 0`
  / `= scrollOffset`) report nonsense either side, which is the same
  "indicators must not count overscroll as content" problem seen from the
  other end.

This is the negative-size crash class (see the terminal-compatibility notes
on clamping chrome subtractions at source AND sink) applied to the scroll
axis. **Recommended shape:** keep `scrollOffset` in its current valid domain
and carry the excursion as a separate signed *rendering* quantity (blank
lines drawn past the edge) that the clamp permits, the renderer honours, and
the indicators ignore. Data-indexing consumers then need no audit at all,
and the sticky-edge detector reads the excursion directly — which is a
cleaner "deliberate push" signal than inferring it from a clamped offset.

**A sprung bounce under `.always` (2026-10-13, decisions B31).** The
allowance above stays where it was pushed, because a deliberate push is the
signal. SwiftUI's bounce springs back, and the owner ruled that `.always`
gets one: an end with no allowance of its own may be pushed two lines (one in
a content area under eight lines, B-SCROLLB-2), the push held while the
user's steps keep coming, and once they have been quiet for 250 ms — B27's
quiet, timed from the frame that drew the last step, so within a frame of when
an observed phase goes idle — the excursion steps back a line a 50 ms
frame. A step is any user scroll step past the end, as for any allowance
(§1.3's push): the wheel's, a scroll view's arrow and page keys', the
scrollbar's arrows' (a focused `List`'s or `Table`'s arrow and page keys move
its cursor instead, and push nothing); SwiftUI's keyboard scrolling does
not rubber-band (unmeasured; B-SCROLLB-3). It rides the same excursion, so everything above holds: the offset never
leaves its range, the indicators ignore it, and a step past the edge still
engages it. A step marks the push at event time (`notePush`, no clock there);
the render that resolves the allowance stamps it with its frame's time and asks
for the frames the spring needs (`ScrollableOffsetState.settleOverscroll`, one
call for `ScrollView`, `List` and `Table`). `.automatic` (the default) and
`.basedOnSize` keep the allowance as it was, and an end the app gave an
allowance keeps its push under `.always` too.

---

## 3.4 Which scrollables honour a designated row

**Measured 2026-07-21; the size/uniformity restriction below was fixed the same
day (`f1ce2ed6`).**

`.anchorPosition(.row(id))` originally held a row's screen position **only on
the *anchored* render path** — which needs both >256 rows AND variable row
heights. On everything else (so: most real lists) the designation was *silently
inert*: the API accepted it, reported it back through the binding, and did
nothing. That was a spec violation, since §1.1 scopes the modes by *policy*,
never by list size or row uniformity.

All three render paths now honour a designation:

| Path | Rows | How it holds the row |
|------|------|----------------------|
| Anchored walk | >256, variable heights | Structural — rows are laid out RELATIVE to the anchor |
| Uniform arithmetic | any count, equal heights | Corrects the offset; row y is `ordinal * pitch` |
| Exact full walk | ≤256, variable heights | Corrects the offset; row y comes from the walked slot |

The two offset-correcting paths share one adoption rule
(`StackDesignatedAnchor.swift`) and report the corrected offset up the Stage-6
reply channel as `seekResolvedOffset` — a designation is, in effect, a seek
re-issued every frame.

### Still restricted (for a raw stack): it must be LAZY

Anchoring is a property of the **windowed** render paths. A plain `VStack`
inside a `ScrollView` draws its whole canvas and lets the ScrollView clip it —
there is no window, so there is no anchor to hold, and `.anchorPosition` is
silently inert exactly as it used to be everywhere else. Use `LazyVStack`
(or `List`/`Table`).

This was found by running the Example, not by the tests: every unit test used
`LazyVStack`, so the whole suite passed while the demo did nothing.

### List / Table hold too (`8ebace6a`, `017683fa`)

`List` and `Table` do not use a windowed lazy stack for their rows — they scroll
through `ItemListHandler`'s own row-based offset — so the LazyVStack hold above
does not reach them. They had wired the anchor STATE (the §1.2 selection
shadow-switch set the bound anchor onto the picked row, and a wheel scroll
released it) but never adjusted the offset, so the row jumped while the read-out
said "holding row N".

`ItemListHandler.applyAnchorHold` (`ItemListHandler+Anchor.swift`) closes that
gap: it is the row-offset counterpart of `offsetHoldingDesignatedRow` — resolve
the bound `.row(id)` to its ordinal, set `scrollOffset` to keep the row on its
screen row, adopt on change, sticky re-anchor at the edges, reserve both
indicator lines. Gated on a bound `.row` anchor, so every list that doesn't use
`.anchorPosition` is byte-for-byte unaffected. So selecting a List row now both
flips the read-out AND pins the row as data changes around it.

> **Correction (`017683fa`).** This section originally said "List / Table hold
> too" on the strength of Table sharing `ItemListHandler`. That was wrong, and
> wrong for a reason worth keeping: **sharing a handler TYPE is not sharing
> behaviour when each view wires its own per-frame inputs.** Neither of Table's
> two handler-resolution paths captured `environment.anchorPosition`, so the
> binding never reached the handler and *every* anchor behaviour was dead there
> — the row hold, the wheel release, the selection shadow-switch — while its
> twin `List` had them all. `TableRowAnchorHoldTests` now mirrors
> `ListRowAnchorHoldTests` case for case so the two cannot drift apart again —
> and every one of its cases runs against BOTH of Table's row composers, single
> line and multi-line, because the wiring this correction is about is written
> out once in each (see "Table configures its handler from TWO independent
> places", under §1.5's overscroll section). Until they were doubled the whole
> suite stayed green with the multi-line capture and its `applyAnchorHold()`
> both deleted: the same defect, one path down.

### The edge modes are POSITIONAL (`28ef33e6`)

`ScrollAnchorMode.holdsRowIdentity` used to read `self != .window`, so `.top`
and `.bottom` re-bound the persisted anchor to a row key exactly as Row mode
does. On the anchored walk that had teeth: under `.top`, a prepend re-bound to
the row that HAD been at the top and the view followed it *down*, away from the
top — Top silently behaving as Row. Only `.row` re-binds now. Bottom is
unaffected in fact as well as in principle: its follow is offset-driven (glue to
`maxOffset`), never key-driven.

### The bound anchor drives the edges too (`db848b03`, `2d9931e3`)

`isGluedToBottom` read `defaultScrollAnchor` alone, so three of the four edge
cases were wrong: a bound `.bottom` was inert, and a bound `.window` or `.top`
did not override a declared `.bottom` — meaning `.window`, the explicit release
that exists precisely to be distinguishable from `nil`, was a read-out with no
behaviour behind it. Both now resolve through
`ScrollAnchorMode.effective(boundAnchor:...)`, and a *newly written* edge jumps
there (§3.2's `anchor(to:)`) — on the change only, since holding an edge every
frame would make the view unscrollable.

Two things worth remembering from wiring the List/Table side:

- **The focus cursor comes along — when the tail advances.** A follow that
  moved the offset alone was undone within the same frame: focus registration
  calls `ensureFocusedItemVisible()`, which drags the viewport back to the
  cursor (row 0 by default), and row 0 is not visible from the tail. That
  reveal is the shipped "selection must stay visible" invariant, so the follow
  carries the cursor to the last row instead — which is what following a log
  means anyway. The carry is scoped to frames where the tail actually advanced
  (the opening placement, an append, a re-engagement — detected by item count,
  not offset, since a list shorter than its viewport appends at offset 0
  forever). Carrying on *every* glued frame made the arrow keys dead: Up moved
  the cursor to a row that was already visible, no offset moved, and the next
  render snapped the cursor straight back — so the positional release
  ("arrowing up moves the offset off the tail") could never engage.
- **`maxOffset` needs reading twice.** It early-outs to a cheap floor while the
  offset is far from the tail (so a huge list needn't materialise tail row
  heights every frame). That floor is a lower bound, so one assignment lands
  short; the assignment itself brings the offset within reach of the exact walk,
  so a second read converges. By construction, not a loop.

Home and End engage their edge rather than releasing to `.window` (§1.3), and
`engageEdgeAnchor` writes **`nil`** when the view's own declaration already names
that edge — so pressing End on a `.defaultScrollAnchor(.bottom)` log leaves the
app's "am I still following?" test (`anchor == nil`) answering yes.

### Adoption is now consistent across all three paths (`7a338d0d`)

Every path adopts a designated row by **holding the screen line it already
occupies** (and revealing an off-screen one by minimal movement). This was the
last inconsistency: the anchored walk used to slam the row to the viewport
**top**, so identical app code jumped or didn't depending purely on row count,
and the §1.2 selection shadow-switch inherited that jump on every first
arrow-key press.

The fix generalised the anchor's `within` (`ScrollContentAnchor`, then the stack's
`anchorOffsetWithin`) to **signed** — negative meaning the
anchor sits that many lines *below* the viewport top, which is exactly the
"anchor below the top" the invariant `anchorY = offset - within`
could not previously express. Adoption walks real pitches from the old anchor to
find the row's current line (bounded — a visible row is at most a viewport of
rows away; farther is off-screen and revealed at the top edge — or, let go by a
change made under "no adjustment", at the edge nearest it), and `fill` walks
upward from the anchor to draw the now-visible rows above it (collapsing to the
old single-margin-row behaviour when the anchor is at/above the top). A
sticky-top clamp (`clampDesignatedHold`) rides the row up if the rows above it
are deleted past its held line, so it never leaves a blank strip — and, every
row above it measured then, scrolls the view to the top with it, as the other
two paths clamp such a row: riding up at the offset it had, the first row was
drawn at that offset, under "N more lines above" with nothing above it. The
top is the content's: a section's header above the stack is room to hold the
row lower than its rows reach, so once they run out the offset is the one that
holds the row on its line, as on the other two paths, and the row rides up
only past the header's first line. Ridden up by the header's lines on screen
at the offset it had instead, a row held under a header of two lines or more
would be drawn off its line, with the header gone, when a row is inserted above
it or the header grows, and a scroll that takes a header line off screen would
move the row where the other two paths undo the scroll. The clamp's other half
moves the offset down when the rows that fill the held line would start above
the stack's top, where `fill` places none, and reports it as the other two
paths report a hold's offset: without it, a row revealed from near the top
under the "more above" line, a row taller than one line above it, was drawn a
line or more above its line — on line 0, then under the indicator once the view
scrolled. A sticky bottom (`sinkDesignatedHold`) is the same rule at the other
end: within a screen of the end of the data the rows below a held row (and a
section's footer below them) cannot fill the viewport under its line, so the
row rides down until the content's last line meets the viewport's, where the
other two paths' clamp to the scrollable range puts it, and is re-anchored
there. Held on its line, the band ended above the viewport's bottom, the scroll
view pulled the offset back and drew the band from its first line: row 399 of
400, designated from the top, sat on line 3 over blank lines.

A designation naming a row the data does not hold — a position restored before
its data loads — holds nothing until the row arrives, on every path, as a
`scrollTo` of the id moves nothing: the view is drawn as with no designation,
and the row is adopted on the frame it appears. The anchored walk used to adopt
it at once, standing the row at its anchor in for it at the viewport's top, and
since a designated row owns that anchor, the offset stopped moving the rows: a
`.scrollPosition` scroll moved the scrollbar and nothing else. Drawn as with no
designation means re-bound as with none too: by the declared mode, not by the
top row's key, which held that row through an insert above it where with no
designation the rows move down. And the designation before it is forgotten, as
a frame with no designation forgets it, so re-designating that row later adopts
it where it sits; the uniform window and the exact walk remembered it, and
snapped the row back to the line it had before the view scrolled. Once
adopted, a designated row that leaves the data is still held by its nearest
neighbour on the anchored walk (the §5f ladder), and keeps its line for its
return on every path.

### Overscroll shipped on every scrollable (§1.5)

`.scrollOverscroll(top:bottom:)` is live on `ScrollView`. The constrained design
of §3.3 held up: `scrollOffset` never leaves `[0, maxOffset]`, and the excursion
is a separate signed quantity on `ScrollOverscrollState`. Consequences that fell
out rather than being built:

- **The indicators needed no work at all.** They read the offset, so "N more
  below" stays 0 while the view is pushed past the bottom — pushing past an edge
  does not invent content.
- **No data-indexing consumer needed auditing**, which was the whole point of
  not widening the offset's range.
- **§1.3's graze-versus-push distinction is free.** `userScrollFine(by:)` tries
  ordinary movement *before* the allowance, so the step that reaches an edge is
  spent getting there and only the next one pushes. A scroll that happens to
  land on the edge therefore never sticks.

Rendering is a post-hoc slide of the finished viewport buffer
(`_ScrollViewCore.applyOverscroll`), applied to the content *before* the chrome
so the scrollbar and indicators stay put — and via `replacingLines`, so hit
regions and overlays travel with the content and a control pushed down the
screen is still clickable where it is drawn. `replacingLines` translates without
clipping, so the slide then clips what it moved to the viewport by the window's
own rules (`windowedBuffer`'s region clip, and `viewportOverlay` for layers).
Until it did, a push past the top left the regions and fade claims of the rows it
pushed off sitting on the lines below the scroll view, where a click on a sibling
pressed a Button no longer drawn and the sibling came out faded (fixed
2026-09-12). `List` and `Table` had it right from the start, through
`ScrollOverscrollState.slidRange`.

Verified live: with `top: .rows(2)`, a wheel tick at the top opens exactly two
blank rows above `Line 1`, and a second tick adds nothing.

**A reveal answers for the slide.** The slide is drawn after reveal-on-focus has
chosen its offset, so an excursion left standing moved the control the reveal had
just placed: a push past the top hides the viewport's last rows, which is exactly
where a scroll-down reveal aims, and a Tab after a push drew the focused control
below the viewport (fixed 2026-09-12). The ScrollView reveal now drops the
excursion when it moves the offset, or when the rows the slide pushes off include
the control it is revealing, and otherwise keeps it: a resize, or a Tab to a
control the push leaves on screen, is no reason to cancel a push the user still
holds. `List` and `Table` drop it on every cursor move in
`ensureFocusedItemVisible`, where the cursor move is itself the signal.

**So do `scrollTo` and `.scrollPosition`.** A seek, an edge request and an offset
request each aim at an exact line, and each left the excursion under it, landing
short by exactly the push (fixed 2026-09-12). They now write their offset through
`ScrollViewHandler.jumpProgrammatically(to:)`, which drops it. A written
`.anchorPosition` edge still keeps it, deliberately: a push past an edge writes
that same binding itself (`engageEdgeAnchor`), so adopting the write would cancel
the push that made it.

**`List` and `Table` now covered too.** They could not reuse the `ScrollView`
technique: that one slides the finished viewport buffer, which works only
because the bar is appended as a whole column afterwards. `_ListCore` and
`Table` merge a bar cell into each line as they build it
(`lines.append(fitted + pad + barCell(at: lines.count))`) and stitch the "N more"
indicators in at top and bottom, so sliding the finished lines would carry the
chrome with the content.

All five composition sites (List: bar / bar-less; Table: bar / single-line /
multi-line) now collect **content-only row lines**, slide those, and assemble the
chrome around them afterwards — the bar re-paired by absolute line index so it
cannot move. `_ListCore`'s `VisibleRowRange`s take the same slide (clipped, not
translated, so a partly-visible row stays clickable over the part that is drawn),
or clicks would land on the wrong row.

That held for the click that picks a row, which reads the ranges alone. It did not
hold for a row's OWN payload — its buttons' hit regions, its overlays, its opacity
claims — which `_ListCore` carries up by pairing each range with the row it was
drawn from, by position. A push past the bottom slides the top rows out and drops
their ranges, and the rows stayed: every row after them was paired with a range
further down, and a click on a row's button pressed the button of the row as many
rows above it as the push had slid out (fixed 2026-09-10). A reorder hold's
overrun, clipped from the front, did the same. The rows are now put back in step
with the ranges before anything pairs them, and a row that drew nothing still hands
up its centred dialogs — which a row slid off the BOTTOM had been losing, since the
positional pairing stopped short of it.

> **Table configures its handler from TWO independent places** — `resolveHandler`
> for single-line rows, and an inline block in `buildMultiLineContent` for
> multi-line ones. Anything captured in only one is silently dead on the other
> path. This is `017683fa` recurring, and it caught a **real shipped bug**:
> `bc3c829d` put `handler.isScrollEnabled` in the multi-line block only, so
> `.scrollDisabled` never reached a single-line Table. Fixed alongside; both
> captures now live in `resolveHandler` as well.

### User adjustability shipped as `.scrollDisabled(_:)` (§1.2, first half)

The "whether the end-user may adjust the scroll position at all" half of §1.2
is done. It needed no new vocabulary: SwiftUI already names it, so the modifier
is `scrollDisabled(_ disabled: Bool)` exactly, over an internal
`\.isScrollEnabled` environment value that each scrollable captures onto its
handler each render (event-time code cannot reach the environment).

The line it draws is **user input versus everything else**:

| Stops | Keeps working |
|---|---|
| Wheel / trackpad | `ScrollViewProxy.scrollTo(_:)` |
| Scrollbar arrows, track, thumb (and any auto-repeat mid-hold) | Anchors — the hold, the edge follow, `.anchorPosition` |
| Arrows / Page / Home / End on a focused `ScrollView` | Reveal-on-focus, and a List/Table following its selection |
| Drag auto-scroll (the zone is not registered at all) | The clamp after data shrinks |

Three consequences worth keeping:

- **A blocked wheel tick is not consumed**, so it chains to the enclosing
  scroller — the same rule as a tick at a scroller's own edge. A pinned inner
  pane must not trap the wheel over the page behind it. Confirmed live: pinning
  the Example's configurable demo leaves it on line 1 while the wheel over it
  scrolls the page.
- **Selection is not scrolling.** A `List` still moves its cursor under the
  arrow keys and still reveals it. Gating that too would let the cursor leave
  the viewport for good, which is unusable — and moving a cursor was never
  "adjusting the scroll position".
- **A pinned `ScrollView` leaves the focus ring** (`canBeFocused` gains
  `isScrollEnabled`), for the same reason a non-overflowing one does: with no
  scroll command left, the Tab stop is only an obstacle.

The chrome requirement is met literally — `ScrollbarColors.focusIndicating`
gains a disabled branch one step quieter than the resting bar (tertiary thumb,
quaternary arrows), so the bar keeps its arrows and thumb and simply reads as
inert. It must not vanish, or the view reads as having run out of content.

The second half of §1.2 — the shadow/code-set split — is separate and already
largely landed (selection → Row, scroll → Window; see above).

---

## 4. Interim guardrails (in force now)

While the feature is pending, work on the branch observes:

1. ~~No API is added that hard-codes a two-mode (top/bottom) worldview; the
   `UnitPoint`-based `defaultScrollAnchor` is forward-compatible (Row mode
   will arrive via a separate designator, as in SwiftUI).~~ **Discharged:**
   the designator shipped as `.anchorPosition(_:)`, taking a
   `Binding<ScrollAnchor<ID>?>` rather than a `UnitPoint`.
2. ~~The anchored path's row-holding default is understood to be a
   *placeholder policy*, not the final default.~~ **Discharged (slice 1):**
   the default is now explicitly Window. The surviving half of the rule
   still holds — anything depending on hold-the-row semantics goes through
   one decision per family of scrollables, so the policy switch stays one
   branch: since 2026-10-12 (§5) that is the scroll view's
   (`_ScrollViewCore.topRowHold`, handed to its stack as
   `ScrollContentWindow.topRowHold`) and `ItemListHandler.holdTopRow`'s, and
   `rebindAnchor(holdsRow:)` is told, not asked.
3. Scroll-clamping changes keep the allowance parameter in mind (no new
   call sites that assume `[0, maxOffset]` is closed forever).

---

## 5. The top-row hold (2026-10-12)

**Owner ruling (decisions B30, 2026-10-12):** follow SwiftUI — with no anchor
declared, rows inserted above the top row keep the reader's place — and make it
configurable either way.

### What SwiftUI does

Measured on macOS 15.8, a 300×200 window with rows 20 points tall
(`Tools/SwiftUIProbes/Scroll anchoring/hold.swift`, its output beside it):

- A `LazyVStack` in a `ScrollView`, scrolled to row 10, keeps row 10 at the top
  when five rows are inserted above it: the origin moves 200 → 300. Part way
  into the row it keeps the part too (210 → 310).
- **At the top it holds nothing:** at origin 0 the five new rows show, and the
  origin stays 0.
- A removal above is not held: the origin stays 200 and row 15 comes to the
  top. Nor is the top row itself: removed, the row after it takes its place.
- **Nor is a reorder:** reversing the rows, moving the top row to the end,
  swapping it with the row after it, even moving a row from below the screen
  to the start — the origin stays 200 every time
  (`Tools/SwiftUIProbes/Scroll anchoring/reorder.swift`).
- `Transaction.scrollContentOffsetAdjustmentBehavior = .disabled` stops the
  hold in every case.
- `defaultScrollAnchor` changes nothing here, unlabelled or for `.sizeChanges`,
  at `.top`, `.center` or `.bottom`: scrolled away from its edge, every one
  holds the row alike. So no SwiftUI spelling expresses the opt-out.
- An eager `VStack` holds nothing, and neither does macOS's `List` (its origin
  stays, its rows move).

### What TUI does

With nothing else holding it, a scroll view keeps the row at the top of its
viewport on its line as rows are inserted, removed or resized above it, and the
rows on screen with it. Nothing else holds it in Window mode — no anchor
declared, or released from one by a scroll (a bound `.anchorPosition` reading
`.window`) — or when an edge mode is away from its edge: a `.bottom` view
scrolled up from its tail, a `.top` one scrolled down, as SwiftUI's are held.

It holds nothing:

- **at the top**, where rows inserted above show, as in SwiftUI. This is the
  top edge's positional engagement, as being at the tail is the bottom's, and
  why a prepend under `.top` still shows the new rows (§3.4, "The edge modes
  are POSITIONAL") — the re-bind that made Top behave as Row stays gone;
- **while following the tail**, which places the frame itself;
- **for a seek or a `.scrollPosition` request** made that frame, which aims at a
  line of the content as it now is;
- **for a change made under "no adjustment"**, which moves the rows with it; the
  row is held from where that change left it on the next one;
- **for a reorder that takes the top row away from the rows either side of
  it** — a sort — which keeps the offset, as SwiftUI's does; following the top
  row would scroll a sorted list to wherever it went. A change that moves it
  alike with either of them is held: rows inserted, removed or moved above them
  (R14), with a row inserted just after it or the row after or before it
  removed in the same change, as SwiftUI holds it
  (`Tools/SwiftUIProbes/Scroll anchoring/beside.out` cases 3–5). Asked of the
  row after it alone (until 2026-10-13), the hold took those for a sort;
- **for a move a `List` or `Table` makes itself** — a move chord, a drop, a
  live drag's step — which puts the cursor on the row it moved and reveals it.
  Held, a row moved onto the top row's place pushed the top row down one, and
  the hold scrolled the moved row out of view and put the cursor on the old top
  row. The move is waited for through up to three frames that find the top row
  where it was, so an `onMove` that applies it a frame or two late is not held
  either (2026-10-13) — and for no longer than three frames' time, 150 ms of
  the frame clock: a move below the top row leaves it where it was, and a list
  that drew nothing more stood waiting, so a change above it seconds later was
  taken for the move and not held.

A designated row (`.anchorPosition(.row(id))`) is held as ever and wins; a
designation naming no row in the data is none, and the top row is held.

| Scrollable | Holds? | How |
|---|---|---|
| `LazyVStack` in a `ScrollView`, equal rows | Yes | The offset moves by however far the row remembered at the top moved: arithmetic |
| … rows of different heights, up to 256 | Yes | The same, from the walked slots, which also see a row above it grow |
| … more than 256 | Yes | The remembered row becomes the anchor, wherever the change put it; the offset follows by the running pitch |
| `List`, `Table` (both row composers) | Yes | `ItemListHandler.holdTopRow`: the row offset moves by the rows inserted or removed above; the focus cursor stays on its row (`followCursorRow`) |
| An eager `VStack` | No | Drawn whole and clipped, with no window to hold — as SwiftUI's eager stack does not hold (decisions C-SCROLLANCHOR-1) |

`.scrollWindowHold(.offset)` (TUI-specific, with `\.scrollWindowHold`) keeps the
scroll position in line coordinates instead — slice 1's Window exactly.

Two things go further than SwiftUI and are recorded as deliberate deviations:
`List` and `Table` hold, where macOS's `List` does not (R13; decisions
A-SCROLLANCHOR-1, kept by the owner on 2026-10-13), and a removal above, or a
row above growing, is held as an insertion is (R14) — "the reader's place" does
not depend on which way the rows above changed.

### What it reverses of slice 1, and why

Slice 1 (`624b040d`) stopped the anchored walk re-binding its anchor to the top
row's key for a view that declared no anchor. That re-bind held rows as the
default, silently, on one render path of three, as a side effect of which path
ran — a placeholder the spec had flagged. The ruling brings the hold back as the
default, and slice 1's reason stands: the hold is now a policy, the same on
every path and every scrollable, decided by the scroll view each frame, held to
the edges' positional rules, and switched off by one modifier.

### How it holds

The uniform and exact paths place rows at absolute content y, so holding the row
moves the offset. When a frame is drawn the stack remembers the row at the top —
its key, its ordinal, its y, the line at the viewport's top, and the key of the
row after it — and on the next
frame moves the offset by however far that row moved (`StackTopRowHold.swift`)
— if the row before it or the row after it moved as far, which is what tells
rows inserted or removed above from a reorder. It is a shift, not a placement: a scroll made since the last frame is kept, and a
frame whose content above did not change moves nothing. Found at its ordinal the
row costs one key read; found elsewhere, a search outward from where it was,
then over every key: about 2k reads for a row moved k places, k up to 64; for
one moved further, about 130 reads and a scan from the first row to it — O(its
position); and for one that is nowhere (removed, or its id changed), about 130
reads and a scan of every key — O(n), and in a `List` or `Table` each id read
can be a build of its row. Gone, the row after it is put where it was — unless the row
before it is still right before that place, or the row after it still as far
after the place the top row had (the row before renamed too, or a first row,
which has none), and the row before it is not now right before the row after
it, the top row gone from between them: then only the
row in that place changed (its id did, `ForEach(names, id: \.self)` with the
top name edited), nothing above it moved, and nothing moves, as in SwiftUI
(`Tools/SwiftUIProbes/Scroll anchoring/beside.out` case 1); taken for the row
gone, the view moved down a row (until 2026-10-13). With rows inserted above as
well, the place is held, where SwiftUI, its row gone, holds nothing (case 2;
decisions B-SCROLLANCHOR-6). The neighbours are those of the last frame that
read them: a frame that finds the top row in place reads nothing — unless the
row count has changed since, as a row inserted or removed beside the top row
leaves it in place, and a row after it a frame stale put the row two after it
on top when the top row was renamed later (fixed 2026-10-13). The correction
reaches the scroll view as a designation's does, as `seekResolvedOffset`, and is
adopted as one is (`jumpProgrammatically`) — except that a focus move made in
the same frame is still revealed (`resolvedOffsetIsHold`): the hold moved with
the content at no one's request, where a seek or a designated row overrules the
reveal. Treated as a seek's, it turned the reveal off, and Tab onto the row below
the screen as rows arrived above left the focus off screen. A frame that holds drops an
overscroll excursion (§1.5), as a seek does. Only a push past the bottom can be
standing then — at the top nothing is held — and only under an allowance the
app asked for, or `.always`'s bounce.

The anchored walk places rows from its anchor, so there the row found becomes
the anchor, with as many of its lines above the viewport's top as the last frame
showed (`rebindingAnchor`), and when it draws a frame it remembers its anchor as
the other two remember their top row. It is one memory, kept by whichever path
drew the frame — and by the frame's last drawing, after a snap or a re-glue — so
a stack that crosses 256 rows holds its row across: "load earlier" onto a list
of 250 rows of different heights, or a capped log trimmed from the top back under
256. Held by the anchored walk's own anchor (until 2026-10-13), the hold was lost
going over, and taken from a frame drawn long before coming back. A designated
row is followed through a reorder by its key, as ever (`rebindAnchor(holdsRow:)`),
its ladder handing it to the nearest surviving row when it is gone.

`List` and `Table` scroll in rows, so the hold is a row count
(`ItemListHandler.holdTopRow`), applied before the clamps so that every rule
after it has the last word; a row found without the row after it beside it is
a reorder there too. Their focus cursor is a row index, so it moves too
when it is on the top row or below it: left where it was it would point at
another row, and the next key's reveal would scroll back to it, undoing the
hold. Then it is checked against its own row's id, remembered from the last
frame (`ItemListHandler.followCursorRow`), and put back on that row wherever
the change took it — a change between the top row and the cursor, a sort, or
any change at all while the list is at its top, where nothing is held. A
`List` with no selection checks it against the id the row says it is
instead, its element's `id` (`ItemListHandler.RowName`, from
`LazyListRowContent.ownID`): its selection type is `Int`, so the rows of a
`ForEach` over strings are named by their places, an id that stays put when
a row arrives above. The top row's hold and a `.row` anchor find their rows
by the same names there, and `ScrollViewProxy.scrollTo(_:)`,
`.scrollPosition(id:)` find its rows by them too
(PLAIN-LIST-IDS, 2026-11-30): by their places, an insert above scrolled the
list by as many rows, and a string named no row. A
cursor row that left the data leaves the cursor where it was, on the row
that took its place.

Nothing is remembered at the top, so a scrollable at rest there pays nothing.
Elsewhere a frame whose content did not change pays one key (or id) read.

### Estimates (§2's trade-off)

Slice 1 recorded that the re-bind it removed also steadied the anchored walk
against extent-estimate error, and that Window leaned harder on the estimate.
With the hold, the anchored walk holds by key again: the rows on screen are laid
out from the held row whatever the running pitch says, so a refined estimate
moves the scrollbar, never the rows. The offset follows the held row by the rows
the change put above it times the running pitch, so the scrollbar and "N more
above" keep up — moving the anchor's `derivedOffset` with it, so the walk sees only a
scroll made since the last frame — and when the held row is the first, the
offset is exact: the lines of it above the viewport.

The same rule holds the top edge with no row held (2026-11-22, H-12). The
offset is dead-reckoned in the estimate's lines (a jump lands by the running
pitch, End at the estimated total's end) and the walk moves the anchor by the
rows' own, so after End or a scrollbar jump over rows the estimate prices short,
paging up ran the offset to 0 with rows still above, which no key, wheel or Home
could reach; priced long, the first row came on top with "N more above" still
showing. Where the walk ends on the first row, the offset is now the lines of it
hidden, and where it ends at offset 0 with rows above, the offset becomes the
lines above (walked by their exact pitches as far as a walked scroll goes,
priced past that), so the scrolls up that follow walk on to the first row
(`ScrollFillColumn.reconciledTopOffset(at:)`). It is answered as a hold, so a
focus reveal still runs, and never against a seek or a designated row. A stack
a column pulls (`VStack { header; LazyVStack { … } }`) is not reconciled: its
offset is the column's to answer, and below the header the first row is placed
by `advanceAnchor`'s negative-offset rule.

The anchored walk's own readings (2026-11-22, H-12) follow the design's sample
rule ("How estimates stay steady", rule 4, in `Historical/Scrolling/SCROLL-FIT
design.md`): a total's rows past the band, a far jump's landing row and a seek's
priced place are read from one sample a row (`RowPitchSample`, which `PulledRows`
keeps too), bounded at 1,024 rows, so drawing the same rows again moves nothing,
and at the mean's fraction, not the line it rounds to. They read the running
pitch before, a sum over every measure of every frame, so the rows a stack dwelt
on outweighed every row after them. A sample is kept per run of rows
(`StackWindowState.noteRowShape`): a width and the rows, told by their first and
last rows' keys and their count; an append is the same run, a replacement, a
prepend or a re-wrap a new one, so the rows are priced at their own lines. Keys,
not the rows' data, which a growing log would compare whole on every frame.

What a measure answers, and a pulled column's children past its band, still read
the running pitch, rounded. The measure must not move with every row sampled, or
it would drop the pass's measures each time (`renderWindowedLadder`). And a
stack walks more than its rows in that state: a sectioned stack walks its
sections as a column and then each section's header and loop as another, at its
own identity, and the per-row sample, tried there, priced the second section, a
child the column had not reached, at the header's one line. Giving those the
per-row rule too means telling the stack's walks apart; it is left open.

The exact walk measures every row. The uniform path places rows by one pitch,
verified against every row it draws — the rows it never drew are priced at it.
The hold measures the remembered row in the geometry of the frame being drawn,
so if the uniform path's pitch is refuted — the frame then drawn by the exact
walk — the offset moves by the difference between the row's true y and the one
the pitch gave it, and the row keeps its line. That is by construction; no test
covers it: in the case tried — one row above the screen taller than the
rest — the pitch was refuted before any frame was drawn by it (why was not
traced).

### Cost

One key or id read a frame where the content above did not change; nothing at
the top, nothing under `.offset`. A/B owed on the quiet machine: `scrollfollow`,
`scrolleager`, `megalist`, `tables-scroll`, `table-churn`, `table-tail`,
`table`, the list scenarios, `kitchensink`, `churn`.

---

## 6. A resize is reversible (2026-12-01)

**Owner ruling (RESIZE-SCROLL a, RESIZE-FOCUS a, 2026-12-01):** shrink the
terminal, or grow it, and go back, and everything is where it was — as far as
practical realities and conflicting rules allow.

### The pattern: chosen and forced

A view keeps the state the person **chose** apart from what a size **forces**
on it. A frame is drawn with the forced copy; the chosen one is left alone,
and comes back when there is room for it. An **action** by the person at the
small size — a scroll, an arrow, a Tab, a click, a move, a keystroke —
chooses again, and what it leaves is the chosen state from then on.

`ChosenPosition` (TUIFoundation) is the pattern for a scroll position. A view
asks it twice a frame, on the render pass only: before its clamps and reveals,
for the position to lay the frame out from — the chosen one, where the size
changed while a size forced another — and after them, with where they left
it. A position that differs at the next frame's start from where the last
frame left it was moved by somebody, and is chosen. A scroll view holds the
chosen position through the passes a resize goes on settling for
(`FocusManager.passIsResized`) even where a frame lands back on it: a focus a
tiny size dropped is handed back at the end of the resize's own pass and
revealed on the next, and that reveal is forced too. What counts as moving it
is the view's to say: a `List` counts its cursor row, so an arrow that moved
the cursor without scrolling chooses again; a scroll view counts the focus
moves a key, a click or the app makes (`FocusManager.focusChoiceGeneration`:
not those a pass's end makes, as when a tiny size drops a focus and a larger
one hands it back) and the focused control taking a key; a text editor its
caret and selection.

| What | Chosen | Forced by a size | Comes back as |
|---|---|---|---|
| A `ScrollView` of a lazy stack | The offset, and the row at its top that the stack remembered (`HeldTopRow`) | The clamp of a taller viewport; the reveal that keeps the focused control in view on a shorter one | The same row, as many of its lines above the top: the top-row hold moves the chosen line by however far the row moved, at any width and past rows inserted or removed above it meanwhile |
| `ScrollView` of content drawn whole (a grouped `Form`, an inline `Menu`, a page's `VStack`) | The offset, and the content's width and height when it was chosen | The same | The offset, exactly at the width it was chosen at; elsewhere scaled by the content's height there, then moved by the reflow as any frame is (below) |
| `List`, `Table` | The top row and the lines of it scrolled off; the cursor row | The clamp; the reveal of the focused row (RESIZE-FOCUS) | The same rows, at any width: rows, not lines |
| `TextEditor` | The top row's line, the character it starts at, its blank rows, the sideways column; the caret and selection | Following the caret | The same character at the top, at any width |
| A pop-up menu, a `Picker`'s menu | The first row shown; the highlighted row | Following the highlight in a window of fewer rows | The same rows |
| A moved or resized sheet, alert or dialog | Its offset and size | Trimmed to the screen it is drawn on | `DialogDrag` keeps the stored offset and draws a trimmed copy (HUNT-RESIZE) |
| A split view's divider, a `NavigationSplitView` column | The width the person gave it | Scaled or held in by a narrower terminal | The given width (`SplitViewResizeRoundTripTests`) |
| The focus | The control that held it | Moved to its neighbour when a size leaves the control no room (a sheet's Resize stop, a split view's divider); to the same control in the arrangement drawn now where a `ViewThatFits` draws another (`FocusManager.arrangedTarget(of:)`) | Handed back when the control is there again, if the focus is still where the resize put it (`FocusManager.returnFocusResizedAway()`) |

The reveal on a shrink is RESIZE-FOCUS: a focused `List` or `Table` row, a
focused control in a scroll view (a grouped `Form`'s, an inline `Menu`'s) and a
`TextEditor`'s caret are kept in view as the terminal shrinks, as a pop-up
menu's highlight already was. It is a forced scroll, so growing back returns
the chosen offset where the focus is in view there. AppKit does not scroll a
table to its selection when a window is resized: a deliberate deviation
(R17 in `SwiftUI parity/Deliberate deviations from SwiftUI.md`).

A scroller a size drops keeps what the person chose above it. An inline
menu given room for all its rows draws them unscrolled, and its scroller
goes, with everything it kept (`MenuColumn.render`'s branch record, so that a
menu served from the cache and one drawn afresh come back alike: the focus
and mouse storm's trial 3). The scroller's position is kept at the menu's own
identity, above the drop, which both paths keep alike
(`ScrollPositionKeeper`), and handed to the scroller made when the menu is
short of room again (RESIZE-2, 2026-12-01). Where the focus moved, or took a
key, meanwhile, the person chose again: the new scroller starts at the top
and scrolls to the focus, as it always did.

A `ViewThatFits` draws each of its candidates at identities of its own, so the
controls of one are not the controls of another, though they are the same
controls arranged otherwise (the Example's Pickers page: four columns, three,
two, one). A resize that has it draw another candidate drops the focused
control with the one it leaves; the focus goes to the control in the one drawn
now that stands where it stood — of the same kind, with the longest run of the
same views above it, counted up from the control — rather than to a neighbour,
and the control it left takes it back when its candidate is drawn again
(RESIZE-2, 2026-12-01). Only on a pass a resize set off: a candidate drawn for
another reason drops its focus as any view going does.

`ResizeRoundTripTests` takes 31 scenarios through 120×40, 40×12, 1×1, 10×3,
20×5 and 30×8 and back to 80×24, and checks the screen and the focus it comes
back to are the ones it left.

### Known exceptions

- **Following the tail, and the edge and row anchors.** A view following its
  tail (`.defaultScrollAnchor(.bottom)`), held at its top or holding a
  designated row keeps those rules (§§1, 3.4); what they leave is the
  position. A seek, a `scrollTo`, a bound position's request or a glide made
  at the small size places the frame, and is chosen.
- **Content drawn whole, at another width than the one chosen at.** A scroll
  view of a lazy stack names its chosen row (RESIZE-2, 2026-12-01): on the
  frame a size first forces its position, the stack hands over the row it
  remembered at the top (`ScrollContentAnchor.chosenTopRow`), and on the frame
  the chosen position comes back it holds that row in place of its own memory,
  so the hold puts it back on the chosen line wherever the content now has it.
  Content drawn whole — a grouped `Form`, an inline `Menu`, a page's `VStack`
  — has no rows a hold names, as SwiftUI's eager stack holds none (§5): at
  the width it was chosen at the offset comes back exactly; at another it
  comes back scaled by the content's height, and the reflow moves it on from
  the last frame drawn, as on any frame. Near enough, not exact. Naming the
  first child on screen there would mean finding it on every frame such
  content draws, a cost on the commonest page there is. A `List`, `Table` and
  `TextEditor` name theirs, and come back exactly.
- **Content that changed meanwhile.** A list's hold moves the chosen rows with
  the rows inserted or removed above them, and a lazy stack's chosen row is
  found where they put it. Content drawn whole holds nothing (§5): the offset
  that comes back is the line chosen.
- **A column that pulls a lazy stack** (`VStack { header; LazyVStack { … } }`)
  keeps the line, as content drawn whole does: its rows are placed by the
  column's own hold, which names no row the chosen position could keep.
