# The root under a pushed screen (NAV-HIDDEN)

*Why a `NavigationStack`'s root, drawn off-screen under a pushed screen, cost more than the screen on top, what
was measured and considered, and what was built. Found by PROFILE-CHANGE on 2026-11-29; studied and built the
same day. Id: NAV-HIDDEN.*

## In short

In `session/notes`, 42.6% of the main thread was the stack's root, a list of notes, drawn under the open note.
The root is drawn on purpose: it keeps its `@State` through the prune and captures its `.navigationDestination`
closures afresh, and SwiftUI also runs a covered root's body and rebuilds the screen from what it read
(measured). What it should not have cost was the rows: each is a `NavigationLink`, which is not `Equatable`, so
Option C could not re-check it after the root's body ran, and every row in the window was measured and drawn
again on every keystroke, on screen or off. A link to a value is now re-checked by its value and its label's
`==`: `app-shapes/nav-hidden` 86% cheaper a frame, `session/notes` 27%, with no change of behaviour. A second
change gates the search for a child's stated minimum length by the child's type. Skipping the covered root, or
its rows, would change behaviour, and was put to the owner (A-NAVHIDDEN-1): on 2026-11-30 the owner chose (b), the
rows of the covered root's lazy containers not drawn, which took `session/notes` 27% and `nav-hidden` 62% further.

## The problem

`_NavigationStackCore` draws the root while a screen is pushed, isolated like a modal's backdrop, its buffer
dropped (`NavigationStack.swift`). Mutation-testing the off-screen render out failed 5 of 12 navigation tests
(working notes, 2026-08-09): `endRenderPass` prunes the `@State` of whatever did not draw, and the
`.navigationDestination(for:)` closures a pushed screen is built from are captured from the root's last body. The
builders themselves survive a frame the root is not drawn (`NavigationCoordinator.builders`); their captures do
not refresh.

When the open note is typed into, the text the list reads changes, so the list's body runs: a parent's write.
Every memoized row below it is marked and re-checked by its view's `==` when it is looked up
([RenderCycle.md](<../../../Sources/TUI/TUI.docc/Articles/RenderCycle.md>), "Re-checking Rows After a Parent Writes"). The rows are `NavigationLink<NoteRow, Never>`. The
label is `Equatable`; the link was not, so the row was `RowEligibility.notEquatable`, stored no record, and was
dropped: measured and drawn whole again.

## What was measured

Release, headless `Stress --bench`, 120x40, 300 frames, CPU per frame; Time Profiler attached, ranked with
`analyze_timeprofile.py --thread main`. `app-shapes/nav-hidden` (new: 200 links in a lazy stack, one note pushed
and typed into every tick) and `nav-hidden-root` (the same, nothing pushed):

| | nav-hidden | nav-hidden-root | session/notes |
|---|---|---|---|
| CPU per frame, before | 5232.5 µs | 4760.5 µs | 3291.6 µs |
| the root off-screen (closure #2 in `_NavigationStackCore.renderToBuffer`) | 90.1% | (on screen) | 43.2% |
| `_NavigationLinkCore.sizeThatFits` / `renderToBuffer` | 52.8% / 29.7% | 58.4% / 31.0% | 30.2% / 32.3% |
| rows a frame, composed / served | 40.2 / 0 | 40.2 / 0 | |
| CPU per frame, links re-checked | 705.8 µs | 381.8 µs | 2407.9 µs |

The root on screen cost what it cost off-screen: the cost was the rows' memo misses, not that the root was
hidden. In `session/notes` a keystroke (`type`) went from 2175.9 to 1334.9 µs mean, a sync from 5782.4 to 3420.7;
the steps that change the page (open, back, a modal) did not move.

## What SwiftUI does

Apple's documentation says the root "is always present" and that a destination belongs where the stack can
"always see" it, outside a lazy container (`NavigationStack`, `navigationDestination(for:destination:)`); it
says nothing of re-evaluating a covered root. So it was measured
(`Tools/SwiftUIProbes/Covered navigation root (NAV-HIDDEN)/covered.out`, macOS 15.8.3):

- A covered root's body runs when what it read changes, and the pushed screen is rebuilt from the destination
  that run declared, showing the new values at once (cases A, B).
- Its rows are not evaluated while it is covered when they are a `List`'s; they run when it is uncovered. In an
  eager `VStack`, the changed rows run, covered or not (case D).

## The options

Each against TUI before this work and against SwiftUI. Gains are of `app-shapes/nav-hidden` unless named.

| Option | Gain | Code, risk | Behaviour vs TUI before | vs SwiftUI |
|---|---|---|---|---|
| **(b) re-check a link to a value as a row** (built) | prototyped and A/B'd: -86% a frame; `session/notes` -27% | ~40 lines; low: the mechanism an app's `Equatable` row wrapping a link already had | none: equal links draw the same, served links replay their registrations; frame checksums unchanged | closer: SwiftUI does not run an unchanged row either (cases C, D) |
| (b′) also a link to a view, by its destination's `==` | only for a destination that is `Equatable`, rare | small; the replayed registration is the view the link was built with, trusted to an app's `==` | none where the `==` is honest; a stale destination where it is not | as (b) |
| (a1) do not draw the covered root; keep its state (`retainSubtree`) and its builders | the rest of the root: 54.5% of what is left of nav-hidden, 25.8% of `session/notes` | small; high | destinations keep what the root read when it was covered: a note renamed in a sync shows its old title in the open screen | differs: SwiftUI runs the covered body and rebuilds the screen (cases A, B) |
| (a2) run the covered root's body, but draw no rows of its lazy containers, their subtrees retained | most of what is left of the root: the re-checks (6.0%) and the links' measures and draws (16.6%) | medium: a covered flag the lazy stacks, `List` and `Table` read, scroll positions kept with no window; medium | rows in the window no longer run while covered: their `onChange`, `task`, `onAppear` and anything registered in a row (a `.navigationDestination` inside a lazy row, which Apple's documentation warns against) wait for the pop | as SwiftUI's `List` (case A); differs from an eager `VStack`'s changed rows (case D), unless eager stacks keep drawing |
| (c) draw the covered root at a lower cadence (every Nth frame, or when idle) | up to (N−1)/N of the root | medium (the prune, the title, the registration sweep must hold on a skipped frame); high | a destination and the root's `onChange` lag by up to N frames | differs: SwiftUI rebuilds the screen at once |
| (d) re-check any row of a framework view by its fields (the plain memo's comparison) | every framework-view row: `Button`, `Label`, `Toggle` rows | medium; medium; a study of its own | none where the fields say all; rows holding closures or bindings count as changed, as composites do | closer |

Built: (b), and, separately, the minimum-length gate below. (a1) and (c) change what a pushed screen shows and
are not recommended. (a2) is the only one with more to give, and it is a change of behaviour: A-NAVHIDDEN-1.

## The minimum-length gate

`statedMinimumLength(of:horizontally:)` walked every child's wrappers for a frame with a cast per step, against
the rule `throughWrappers` states (never walk without a gate). It was 2.2% of `session/notes` (224 ms in
10 s; `throughWrappers` 218 ms under it), 1.7% once links were re-checked, and is 0.04% gated. It is now gated by `viewTypeStatesMinimumLength(_:)`, the walk's
question asked of the type once and kept in `BodyWitnessMemo`, looking through single-content wrappers and
optionals as the casts do, so it lets through everything the walk would find a frame in.

## Where it stands

Both built on 2026-11-29, each its own commit with its profile and A/B in its message. A/B (`ab_bench.py`, CPU
per frame, release, 20 reps, on a busy box): the re-check made `session/notes` 28.4% faster and
`app-shapes/nav-hidden` 85.4% faster, and moved nothing else beyond noise (`mail-client`, `churn`, `kitchensink`,
`megalist`, `gradients`, `deep`); the gate made `session/notes` 1.0% and `nav-hidden` 1.3% faster, nothing slower.
Both memo verifiers, the recorded counts (unchanged) and frame parity at 120x40 and 60x20 (367 of 367 alike) held.
A-NAVHIDDEN-1, below, was answered (b) on 2026-11-30 and built the same day (NAV-COVERED): `ab_bench.py`, CPU per
frame, release, 20 reps, against the commit before it: `session/notes` 3241.0 to 2340.4 µs (-27.0%),
`app-shapes/nav-hidden` 779.0 to 290.6 µs (-61.5%, 7 MB less resident), and nothing else beyond noise
(`mail-client` +1.7%, CI -0.8% to +5.5%; `churn` -0.4%; `kitchensink`, `megalist`, `deep` 0.0%). Time Profiler,
`nav-hidden` driven live, main thread: the covered root (closure #2 in `_NavigationStackCore.renderToBuffer`) 31.9% to
6.7%, the links' measures and draws (5.4% and 5.4%) gone, the pushed screen 16.0% to 28.1% of a busier loop. Both memo
verifiers over `--selfcheck` and the recorded counts held, and frame parity drew 367 of 367 cases alike at 120x40 and 60x20 (the covered rows are off-screen).

## Option (d), surveyed (RECHECK-FIELDS)

*2026-11-30.* Which other framework views make a row unable to be re-checked, and which can be compared by their
fields without changing what anything does. Surveyed with a temporary counter in `RenderCache.revalidationRecord`
(every store of a row that cannot be re-checked, by type, and, by `Mirror`, the innermost parts of it that are neither
`Equatable` nor `_RecheckedByFields`), over every scenario, variant and session of `Stress --bench` (367, 20 frames,
120x40, debug).

What keeps rows from a re-check, by stores a frame summed over the corpus, and where:

| Part | Stores a frame | Mostly in | Can it be compared? |
|---|---|---|---|
| `Button` (its action, its label's `AnyView`, a menu trigger) | ~26,000 | `focus-buttons-200-live`, `focus-tab-200`, `menu-walk-500` | No: a served row replays the registration it was drawn with, and that holds the action closure it captured; a re-check cannot see that the closure is the same, and serving it stale is a change of behaviour |
| `TextField`, `.focused(_:equals:)` (bindings, closures) | ~2,500 | `focus-fields`, `controls/fields` | No: the type walk refuses a `Binding` |
| `ConditionalView` (an `if` in a row), `ModifiedView` with `PaddingModifier`, `BackgroundModifier`, `_BorderRings` | ~6,400 in `chat-eager` alone | `app-shapes/chat-eager`, `chat`, `animating`, `translucent/*`, `stateful/*` | Yes by their fields; but both wrappers are public types, so `Equatable` would be a public conformance, and a row of them is in an `HStack` / `TupleView`, which compose only through `Equatable` (see below) |
| `AnyView` | ~2,800 | `session/settings`, `grouped-form`, the form cases | No: an existential |
| app composites (`MetricCard`, `ButtonLine`, `JobRow` …) | | | Not framework views |
| `_TaggedView` (`.tag(_:)`) | 501 | `case:picker-walk`, `session/menus` | Yes: built |
| `_LayoutValueView`, `Label`, `_StyleEnvironmentView` on a non-`Text` | under 800 each | `grids/fixed`, `controls/labels`, `modifiers/chains` | Yes, but their rows change every tick in those scenarios: nothing to gain there |

Built: a tagged row (`_TaggedView`, internal, so `Equatable` is not public) is compared by its content, its
`includeOptional` and its tag, the same value of the same type. And NAV-HIDDEN's link compared its value by
`AnyHashable`'s `==`, which calls `1`, `Int8(1)` and `1.0` equal: a link whose value became `1.0` was served and
replayed the push of `1`, to `navigationDestination(for: Int.self)`. Both now compare by
`AnyHashable.isSameValue(as:)`. A/B (`ab_bench.py`, 20 reps): the tagged row made `case:picker-walk` 0.9%
faster, whose options are a small part of its frame, and moved nothing else beyond noise; the link's comparison
moved nothing. Each commit's message has its numbers.

### What is left, and why

- **Composition.** `_RecheckedByFields` is seen only on a row's own type: `HStack`, `TupleView` and the other
  containers are `Equatable` where their parts are, so a row that holds a link, a `Label` or any other
  `_RecheckedByFields` part inside a stack is still dropped. Built since, without a public conformance: see
  "Composed rows (COMPOSED-ROWS)" below.
- **Closures.** `Button`, gestures, `.alert` / `.sheet` / `.contextMenu` rows: serving them needs the served row's
  registrations to take the rebuilt row's closures rather than the ones it was drawn with. A change to the effect
  journal, and a behaviour question in itself. Priced for a `Button` that is a whole row by FRESH-CLOSURES
  ([Served rows run their rebuilt actions (FRESH-CLOSURES)](<Served rows run their rebuilt actions (FRESH-CLOSURES).md>)):
  built with no change of behaviour, and not landed for its small gain.

## Composed rows (COMPOSED-ROWS)

*2026-11-30.* `chat-eager`'s rows, an `HStack { if mine { Spacer() }; VStack { … }.padding(.horizontal, 1).border(); if !mine { Spacer() } }`,
are `Equatable` views (`Text`, `Spacer`) in the framework's wrappers: `ModifiedView` (the padding), `ConditionalView`
(the border's `if`), `_BorderRings` (the border, an `AnyView` of a `ContainerView`), `Optional` (an `if` without an
`else`), `TupleView` and the stacks. None of those is `Equatable` where its content is not, and `ModifiedView` and
`ConditionalView` not at all, so all 1,576 rows composed a frame were drawn again.

**Go/no-go, measured first.** A throwaway hack compared every row that is not `Equatable` by the plain memo's
strict field comparison (`ValueHashPlans.comparison(for:)`, a closure or a `Binding` counting as changed) and the
border's rings by the view they erase: an upper bound on any per-part design. Debug counts, then a release A/B
(`ab_bench`, 10 reps):

| Scenario | rows composed / served a frame, before → with the hack | CPU per frame |
|---|---|---|
| `app-shapes/chat-eager` | 1,530 / 0 → 811 / 720 | -38.9% [-40.4, -38.2] |
| `app-shapes/chat` (the lazy twin) | 10 / 0 → 1 / 9 | -63.4% [-64.9, -62.4] |
| `translucent/faded` | 120 / 0 → 120 / 0 (debug: 3.7 served) | indistinguishable |
| `session/notes`, `mail-client`, `churn`, `kitchensink`, `megalist`, `gradients`, `deep` | unchanged | indistinguishable |

`stateful/*` and `animating` serve nothing either way (their rows change every tick). So: go.

**Built.** `_RecheckedByParts` (package): a wrapper names the types of its parts and compares two values by what it
holds of its own (an alignment, a spacing, a title) with `==` and each part through `RowPartComparison`, which
compares a part by the rules a row of that type is re-checked by: its `==` (bytes first where every byte is
defined, O-26), `_RecheckedByFields`, or, a wrapper itself, its parts. A row of such a type can be re-checked when
every part type can, decided once per type in `RevalidationState.eligibility(ofRowsOf:)` (a part's type is a
generic parameter of its wrapper's, so the question never comes back round); how each part type compares is kept
per type beside it. Conformances: `ModifiedView` (its modifier and content), `ConditionalView` (the same arm, that
arm's content), `Optional`, `TupleView` (element-wise), `HStack`, `VStack`, `ZStack`, `ContainerView`, and
`_BorderRings` (its erased rings, of the same type and equal by their parts; its static parts are the bordered
view, so a border round something that cannot be compared refuses as a type). `PaddingModifier` and
`BackgroundModifier` (where its style is) became `Equatable`: package types, so not public.

What it holds to: no public conformance (an app's `extension ModifiedView: Equatable` compiles as against
SwiftUI); no closure compared (a modifier holding one is not `Equatable`, and refuses the row: tested); a `Binding`
or an existential still refused by the type walk of the leaf that holds it. A NavigationLink or a tagged row inside a
stack now composes too, by its own `rowsEqual`.

**Measured.** `ab_bench`, 20 reps, release: `chat-eager` 124,371 → 78,809 µs a frame, -36.4% [-36.8, -35.2]
(rows 1,530 / 0 → 811 / 720 composed / served); `chat` -59.3% [-59.7, -58.8] (10 / 0 → 1 / 9); `session/notes`,
`mail-client`, `churn`, `kitchensink`, `megalist`, `gradients`, `deep` and `translucent/faded` indistinguishable.
Time Profiler (main thread, 10 s): the rows' measures and draws, `measureValueMemoized`'s and `renderValueMemoized`'s
miss closures, 45.3% and 42.9% of `chat-eager`'s frame before, are under 0.4% and 3.4% after; the re-check, `recheckRow`, is
22.9%, of which the comparison is 11.4% and the row's rebuild 4.8%. The comparison's cost is spread (tuple
metadata, copies of each part out of its row, retains), with no one hot spot: comparing in place is a follow-up.
Peak RSS rose (`chat-eager` 90 → 154 MB at 100 frames) while the footprint fell (44.7 → 39.8 MB): pages the
allocator keeps, not memory held. Both memo verifiers, the recorded counts (unchanged, no re-record)
and frame parity at 120x40 and 60x20 held.

What it does not reach: a bare `AnyView` part (left out: the type cannot say what it erases, so every row of one
would record, compare and redraw, the cost FRESH-CLOSURES measured), and so a border round a background
(`paddingBeneathBackground` erases its content) or a border wider than one ring; and `chat-eager`'s other half:
about 1,000 rows a frame are re-checked equal and then refused by their environment: in the census every such
refusal was `ScrollContentWindowKey`, the scroll view's window, which differed from what the row was drawn under
(why it moves frame to frame was not studied). That key is the next thing to look at.

**The window key (WINDOW-KEY, 2026-11-30).** What moved was the window's offset itself: `chat-eager` is anchored
at its end and its content's height changes every tick, so the offset follows it a line or so a frame (a debug
print of the published windows: 6744, 6744, 6745, 6746, every other field the same). The eager column handed
every row its own context, window and all, though no row among several reads it: each reader asks first whether
it stands at the window's origin (single-child steps from the scroll content), and a row, a keyed or indexed step
below the column, never does, nor anything below it. The column now hands its rows a context without the window
when none of them can be at that origin (`RenderContext.withholdingScrollWindow(from:)`); a lone row, which is,
keeps it, and the key is not made neutral, since a view at the origin reads it and must redraw when it moves. The
bench census (`Stress --bench --census`, which now prints the re-checks too), debug, per frame: 1,351 composed /
300 served → 302 / 1,349, and 1,349 environment refusals → 0. The perf cases `chat-eager-follow` (rows built
9,725 → 35) and `grid-scroll` (bodies 6,345 → 25) were re-recorded for it. Release A/B (`ab_bench`, 20 reps):
`chat-eager` 88,012 → 46,637 µs a frame, -47.1% [-47.8, -46.1] (rows 824 / 705 → 60 / 1,470 composed / served);
`chat`, `session/notes`, `mail-client`, `churn`, `kitchensink`, `megalist`, `gradients` and `deep` indistinguishable.
What is left of `chat-eager` is the re-check of every row (43.8% of its main thread), now that each passes; 7.6% of
it is equal environment stamps compared entry by entry, a stamp on an anchor not being interned: a follow-up.

**Equal stamps walked once (WINDOW-KEY-2, 2026-11-30).** The 7.6% was equal environment stamps that were not one
object: a stamp on the pass's anchor is interned only among those on that anchor, and `chat-eager`'s anchor, the
pass's first stamp, is not the same environment from frame to frame (one holding the scroll window is new whenever
the window moves). Every row re-checked then walked its kept stamp against the frame's to the end, about 1,500 a
frame, though the rows of one column hold the same pair. The re-check now asks
`EnvironmentStamps.isEquivalent(_:toKept:)`, which keeps each pair found equivalent for the rest of the pass: one
walk a pair a pass (0.6 a frame in the census, which now prints them). Handing the frame's environment the kept stamp
instead was tried and dropped: the rows then held a mix of older stamps that never converged. In a Time Profiler run
(80x24) the walk went from 5.5% of the main thread to nothing; `ab_bench` prices it lower, -0.9% [-1.4, -0.4] on
`chat-eager` at 120x40 and indistinguishable at 80x24, and why the interactive run spent more of a frame on it was
not studied.

**The other eager containers (WINDOW-KEY-2, 2026-11-30).** An eager `HStack`, a `ZStack` and an app's `Layout`
handed every child their own context, window and all, as the column had. Measured on `Stress` variants made for it
(`app-shapes/chat-hstack`, `chat-zstack`, `chat-layout`: the same chat in each), the row's and the layout's children
were refused on `ScrollContentWindowKey` (3.3 and 1,648.9 a frame); the dozen layers were not, their height seldom
moving, though a test shows them refused as the others are when it does. Each now hands its children
`withholdingScrollWindow(from:)`: the row as it draws its columns and as its draw lays them out again, the layers as
they are placed, drawn and guided, the layout's subview proxies, so its own `sizeThatFits` and `placeSubviews` measure
them without it too. A lone child, at the origin, keeps it, as do the pulled paths. `chat-layout` -39.7%
[-40.0, -39.1] and `chat-hstack` -20.5% [-22.0, -19.7]; the rest indistinguishable.

**Rebuilt once a walk (REBUILD-ONCE, 2026-12-01).** A row's size and its buffer are looked up apart, each a suspect
after a write above it, and each re-check rebuilt the row from its builder to compare it. On `app-shapes/mail-client`
the reading pane's paragraphs, each a sentence the row's builder synthesises, were rebuilt for the split view's
measure and again for its draw: `RenderCache.recheckRow` 19.3% of the main thread, 11.2% the measure's rebuild and
8.0% the draw's (PROFILE-ROUND). Taking the measure's row for the draw where the two environments' stamps were one
gained nothing, because they never are. A census of the pairs (each re-check's stamp diffed, key by key, against the
one before it at the same row in the walk) found every one of `mail-client`'s 21.6 draws a frame differ from its
measure: eight keys the draw has and the measure has not (`ScrollContentWindowKey`, `ScrollViewportSizeKey`,
`FitsVerticalScrollContentKey`, a split view's `SidebarToggleScopeKey` and `ContentColumnToggleScopeKey`,
`FocusIndicatorKey`, `FocusIndicatorOriginDepthKey`, `ActiveFocusSectionKey`) and `ContainerRelativeSizeKey`, which
both have and differ in; on `chat-eager`, 1,049 of 1,349 a frame, by `ScrollContentWindowKey` alone. They differ
because a scroll view hands its content its window and viewport only to draw it, a split view its columns' scopes
and the focus their keys only as they draw, and the measure asks the container's proposal where the draw has the
container. But a builder reads none of that: a row is its `ForEach`'s closure applied to its element, and a closure
reads only what it captured, when the body that made it ran. Where that body ran again under the draw's environment,
it made another closure. So the guard is the builder, not the environment (`_MemoizedRow.rebuiltContent(at:)`): a
later re-check in the walk takes the row an earlier one built where the row's closure is the same, by its bytes, and
its element equal, the earlier row's closure held so its context cannot be freed and another made at its address.
The census found the closure the same at every one of `mail-client`'s pairs; `chat-eager`'s, which captures
nothing, is the same function. The rows shared: 21.6 a frame on `mail-client`, 2,998 on `chat-eager`. A body that
reads a key the measure and the draw differ in runs for each, and its rows are built for each
(`RecheckRebuildOnceTests`, which serves last frame's row without the guard). The source is compared by the
element's own `==`, where it is of the element's type, as a `ForEach` row's is; a first guard that cast it to
`any Equatable` boxed it, and on `chat-eager`, whose rows build cheaply, cost what it saved. In a Time Profiler run
(120x40) of `mail-client` `RenderCache.recheckRow` went from 20.8% of the main thread to 15.5%, and the paragraphs'
`Synth.sentence` from 13.0% to 7.0%; release A/B (`ab_bench`, 20 reps): `mail-client` -6.0% [-6.6, -5.5],
`chat-eager` -4.8% [-5.5, -4.5], the rest indistinguishable.

**A link's label sized by measuring it (REBUILD-ONCE, 2026-12-01).** What was left of `session/notes` after
A-NAVHIDDEN-1 was the note list's links: `_HStackCore.drawnRow` 22.1% of the main thread, of it a link's button sized
by drawing its label row (`_ButtonStyleBody.viewLabelSize` 16.8%) and then drawn again to be shown (16.1%). A button
with a `@ViewBuilder` label draws its row to be measured, unless the row's measure is an answer the drawing must agree
with, which was a `Text` that fits (H-99b). A row that fills its offer is one too: the drawing would draw it the whole
width and then ask that same measure whether it fills, and a link's row, `Text`, `Spacer`, `Text`, always does. Such a
row is now measured, not drawn, to size the button. Measuring every other label first was dearer:
`case:timeline-beside`'s button of a canvas, rigid, was measured and then drawn, +5.2% [+4.6, +6.0]. So which way a
label is sized is learned for its type (`TypeVerdicts`, on the cache's `BodyKeep`): a type whose row did not fill is
only drawn, as before, until a drawing finds it filling; neither way can give another answer, only cost the other's
work. `viewLabelSize` 16.8% → 9.3% and `drawnRow` 22.1% → 13.7% of `session/notes`; release A/B (`ab_bench`, 20 reps):
`session/notes` -8.6% [-10.1, -7.6], `case:timeline-beside` and `session/menus` indistinguishable, as is the rest.
The plain variant, which sizes its label by drawing the whole button (`measureFixedByRendering`), is left as it was:
no page measured draws a filling label in it.

**A re-checked row compared once a walk (COMPARE-ONCE, 2026-12-01).** After REBUILD-ONCE, re-checking was still 36.0%
of `app-shapes/chat-eager`'s main thread, and comparing the rebuilt rows 20.9% of it: a bubble is a row of the
framework's wrappers, compared by its parts down to its two `Text`s, and a row is re-checked by its measure, by each
measure under another proposal and by its draw, each against the snapshot its own entry holds. By REBUILD-ONCE those
re-checks share one rebuilt row, and an entry a re-check finds unchanged takes the row it was compared with, so from
the second walk on every entry of a row holds a copy of one value and every re-check of the row compares the same
two values, bit for bit. Each snapshot is now named when it is made and takes the rebuilt row's name when it takes
the row (`RebuiltRowVerdict`), and a re-check that finds the rebuilt row already compared with a snapshot of its own
snapshot's name takes that verdict. Not by the rebuilt row alone: an entry holding another value, one stored at
another frame, compares for itself, or a row that changed would be served from a snapshot of what it was
(`RecheckCompareOnceTests`, plant-checked). A verdict taken so cannot differ from the one it stands for: the two
comparisons are of the same values, and a row's `==` is as pure as its builder must already be for REBUILD-ONCE. 2,547
of chat-eager's 4,872 re-checks a frame take one; the comparisons went from 20.9% of the main thread to 11.5%, and
`RenderCache.recheckRow` from 36.0% to 28.5%. Of the comparisons left, 1,424 a frame are rows built for the first
re-check in a walk, which must compare, and about 375 more a second remembered verdict would take (measured: about
2% of the frame, so not taken). Release A/B (`ab_bench`, 20 reps): `chat-eager` -14.9% [-17.7, -11.8] (again -15.1%
[-19.4, -12.5]), `chat` -7.9% [-10.2, -2.5], `mail-client` -0.9% [-1.9, -0.3], the rest indistinguishable.

**A tab view's size memo no longer redraws its tab (TABMEMO, 2026-12-01).** The note list's links were not drawn
every frame: in steady frames every one was served. They were drawn whole on the frames after a change of the
tab's natural size, a walk of the focus down the list scrolling other rows into its window, a deletion, an alert:
a `TabView` remembers each tab's natural size per extent, and wrote that memo into a `StateBox` when the selected
tab's size moved. A `@State` write drops every entry at, above and below the writer at the next pass, so the frame
after the change drew the whole tab again, 35 links, and asked for one more frame. The memo is read by nothing but the
tab view, which re-measures the selected tab before it reads it, so what it draws never rests on a size the memo
held before; it is now held in a class in the box and written without writing the box (`TabSizeMemo`), as a scroll
view keeps what it saw last. Over 400 steps of `session/notes` (debug census): bodies 153.6 → 118.1 a step, rows
composed 2,342 → 2,074, value-memo misses 4,422 → 3,947. What is left of the links' drawing is the frames that do
change them: a tab switched back to, the veil of a sheet or an alert going up or down, a covered root uncovered.
Release A/B (`ab_bench`, 20 reps): `session/notes` -4.5% [-5.7, -1.5], the rest indistinguishable. The perf cases
with a tab view draw one frame where they drew two after a switch or a resize (`tabs-switch`, `tabs-kinds`,
`resize-storm`); `tabs-switch`'s hidden table now reads its `.fit` columns at the second switch to it rather than in
the first switch's extra frame (PERFCASE-F5, in `A declarative perf-case table.md`).

## For a future reader

- (b) holds only while a link to a value draws nothing but its label and pushes nothing but its value. A field
  added to `NavigationLink` that changes what it draws must join `rowsEqual(_:_:)`.
- A row whose label holds a class that holds a `Binding` is not re-checked: the type walk refuses a source
  reader in a class. That is Option C's rule, not this one's.
- What is left of the covered root in nav-hidden after (b): its body and `ForEach`'s rebuild of 200 rows, the
  re-checks of the window's rows, and their measure memo's re-checks.

## The record

### A-NAVHIDDEN-1. Draw no rows of a covered root's lazy containers?

Asked 2026-11-29. SwiftUI runs a covered root's body, and does not evaluate a covered `List`'s rows; TUI draws
the rows in the window of every lazy container in the covered root, which after (b) costs the re-checks and the
measures of those rows (about a fifth of nav-hidden's frame, a little under a sixth of `session/notes'`).

| Option | What changes | Cost |
|---|---|---|
| (a) keep drawing them (today) | nothing | that fifth |
| (b) draw none, retaining their state, while the stack covers the root | a covered row's `onChange`, `.task`, `onAppear` and registrations wait for the pop, as in SwiftUI's `List`; a `.navigationDestination` written inside a lazy row (Apple's documentation says not to) is not found while its row is covered | a covered flag read by the lazy stacks, `List` and `Table`; their scroll positions held with no window; a lane and its tests |
| (c) as (b), for `List` and `Table` only, as SwiftUI's | the same, for those two | less code; less gain where a root is a `ScrollView` of a `LazyVStack`, as `session/notes`' is |

**Answered 2026-11-30: (b).** While a screen is pushed, every lazy container in the covered root (the lazy stacks
and grids, `List`, `Table`) draws no rows and retains their state; the root's body still runs. The consequences the
owner accepted are the option's: a covered row's `onChange`, `.task`, `onAppear` and registrations wait for the pop,
and a `.navigationDestination` inside a lazy row is not found while its row is covered. Measured first
(`Tools/SwiftUIProbes/Covered navigation root (NAV-HIDDEN)/covered-lazy.out`, cases E to H): a covered `Table` is as
a covered `List`, its cells waiting for the pop; a covered `LazyVStack` and `LazyVGrid` evaluate their changed rows,
so for them the ruling is a deliberate deviation (deviation F5).

Built as `EnvironmentValues.isCoveredByPushedScreen`, set by `_NavigationStackCore` on the context it draws the
covered root in, and `RenderContext.drawsNoLazyRows()`, which each container asks first: told yes, it measures
`.zero` (a `List` or `Table` the space it is offered), draws nothing, marks its identity, retains its subtree's state
and memo entries, and declares the read unkeyed, so no memo above it keeps a picture without its rows. A lazy stack is
told apart from the columns the framework windows (an eager loop's, a form's, a flow's) by a flag only `LazyVStack`
and `LazyHStack` set. A covered `ScrollView` draws its content at its last offset and width and writes nothing to its
handler, so its position survives the content coming back short (before this, a scrolled `ScrollView` in a covered
root came back at its top: its handler, read but not drawn by the full path's focus registration, was pruned). The
numbers are in "Where it stands".
