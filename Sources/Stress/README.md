# Stress

A performance **stress harness shaped like an app**. Its primary purpose is to
be a reproducible instrument for profiling and optimising the TUI render
pipeline; it is *secondarily* a showcase of deliberately absurd TUIs.

Unlike `Example` (built for humans, to demonstrate features), every
scenario here is built to **push a specific part of the pipeline to its limit**:
deep recursion, wide fan-out, very large data sets, heavy modifier chains,
type-erasure, all-invalidating churn, and so on.

## Why it stays small on disk

There is no bundled data. Every data set is synthesised at launch from a seed
(`Synth.swift`, SplitMix64). The same `(scenario, scale, seed)` always produces
byte-identical content, so:

- a "1,000,000-row" list costs **O(1) memory and zero disk** — rows are hashed
  from their index on demand (`mix(seed, index)`), never stored;
- two profiling runs render exactly the same tree, so before/after comparisons
  are meaningful.

## Running it

```sh
# Interactive (needs a terminal): a menu of scenarios.
swift run Stress

# Headless smoke test: render every scenario once, non-zero exit on empty.
swift run Stress --selfcheck

# Play every perf case and compare its work counts with the recorded ones
# (see "Perf cases" below); TUI_RECORD_PERF_COUNTS=1 re-records them.
swift run Stress --check-counts

# Both, each as N processes at once (`--shard I/N`), N defaulting to
# min(6, cores / 2): about five times as fast on the development machine.
Tools/Stress/selfcheck-sharded.sh [N] [selfcheck] [check-counts]

# Headless benchmark of one scenario (no PTY — see "Profiling" below).
swift run -c release Stress -- --bench --scenario fanout --iterations 2000 --cold

# What one @State read and write costs: on the main actor outside a render and
# in a body, and off the main actor (StateAccessBench.swift), median of 7 runs.
swift run -c release Stress -- --state-access

# What a TextBuffer (the chunked text model's store) costs at 1, 16, 100 and
# 512 MB: a key typed, scattered and erased with the version before it held, a
# line found both ways, == a key apart, built from a String, made one again,
# and its memory beyond the text (TextBufferBench.swift). It peaks at about 3.5 GB of
# memory at 512 MB.
swift run -c release Stress -- --text-buffer [--sizes 1,16,100,512]
```

### Configuration (environment variable | CLI flag)

| Env | Flag | Meaning |
|---|---|---|
| `TUI_STRESS_SCENARIO` | `--scenario <id>` | boot directly into a scenario |
| `TUI_STRESS_VARIANT` | `--variant <id>` | pick a variant of a matrix scenario (see below) |
| `TUI_STRESS_SCALE` | `--scale <n>` | size multiplier (1 is already heavy; 10/100 are pathological) |
| `TUI_STRESS_SEED` | `--seed <n>` | synthetic-data seed |
| `TUI_STRESS_AUTOPILOT` | `--autopilot` | self-drive continuous re-renders |
| `TUI_STRESS_STRIPES` | `--stripes <b>` | `--bench` of a scenario only: draw it under `.alternatingRowBackgrounds(<b>)` — `automatic`, `enabled` or `disabled` — to price the stripe on one binary (see below); any other run that states it, or any other value, stops |
| `TUI_HAIRLINES` | — | `1`: `--bench` as if the terminal drew `.hairline` list separators (a list then marks its rows for them; the run loop that places them is not benched) |

`--variants` lists every matrix scenario's variants, grouped by the axis each
one varies. `--bench` also takes `--iterations N`, `--cols C`, `--rows R`, and `--cold`
(fresh state + cache each frame → worst-case measure+render, vs the default
cache-warm steady state). What `--cold` does NOT make afresh is the value hash's
plan table: a plan is a fact about a type, not a memo, so the bench keeps one
table and hands it to every cache it makes, as an app's `TUIContext` keeps one
for its own — a cold frame misses every memo, and is not also the first sight
of every type, which an app pays once. The context a cold frame lets go of is
emptied first, outside the timed region, as an app empties its own when it
quits (`TUIContext.reset()`): its own stores, and what its walk registered with
the input channels every cold context shares (`HeadlessInputChannels.discard`).
What a context keeps holds closures over it, so a context merely dropped kept
itself alive. Until 2026-10-08 every cold frame's did — about 180 KB a frame
on `framedcolumns` and 4.4 MB on `kitchensink` — so a cold run before then
timed a process that grew by that much every frame.

`--frame-checksums` prints each frame's checksum as well as the run's sum (a
session's, each step's screen). `Tools/Profiling/frame_parity.py OLD NEW` runs
two builds over the same scenarios with it and names the first frame that
differs: the oracle for a change that must draw exactly what it drew before,
as SCROLL-FIT's P1 must (`Documentation/Historical/Scrolling/SCROLL-FIT design.md`).
With it the frames read a fixed clock, a sixtieth of a second a tick, rather
than the wall clock, so a scenario that shows the time (`timeline-rows`) draws
the same frames on every run; the timings are the wall clock's either way.

`--stripes` prices the stripe a `Table` draws by default (and a `List` under
`.alternatingRowBackgrounds()`) on ONE build: runs of the same binary under
`disabled` and `automatic` differ by the stripe's own work — the background
each striped line states, its paint — and nothing else, where two builds also
differ by code layout. `ab_bench.py` passes its environment to both binaries
and no flags of its own, so `TUI_STRESS_STRIPES=disabled` before it runs
both binaries unstriped (an older build ignores it); to A/B one build against
itself, give it two one-line wrapper scripts, each `exec`ing the binary under
one setting.

It reaches only a scenario's `--bench`. A session (`--session`, and
`--bench --scenario session/<id>`) builds its own app around its own page,
and `--selfcheck` and the interactive app draw theirs, so a run of any of them
that states `--stripes` stops with an error rather than drawing the default
stripe under a setting that says otherwise; so does a value that names no
behaviour (`--stripes disable`).

Interactive keys: `↑/↓` select · `↩` open · `⎋` back/quit · `+/−` change
scale live · `a` toggle autopilot.

## Scenarios

| id | Stresses |
|---|---|
| `megalist` | `List`/`ForEach` windowing, row-id resolution, lazy row content, per-row memo |
| `scrollfollow` | bottom-anchored `ScrollView` over variable-height rows with one appended per tick — windowed band render, anchor advance, tail estimate, O(window) at any N |
| `scrolleager` | the eager twin of `scrollfollow`: a vertical `ScrollView` over an eager `VStack` of rows whose text changes every tick — every walk of the content (the enclosing stack's ideal-size ask, scrollbar reservation, the natural-extent ladder, the render) touches every row, so an added walk shows at full size |
| `glide` | **a matrix**: a `ScrollView`'s `LazyVStack` of static rows gliding a line a frame, as an animated `scrollTo` glides (decisions B27-ANIMATING) — the bench gives it the run loop's 60 Hz frame clock (`DrivenScenario.runsAnimationClock`, this scenario's alone), it states an animated transaction, and every 32 frames it calls `scrollTo` thirty rows on through a reader's proxy, so a linear half-second glide moves a line on each of thirty frames and lands (`scrollview`, the default); the same in a `List`, a row a frame (`list`); and the `ScrollView` sent a line on by an unanimated `scrollTo` every frame (`jump`), the same motion made as jumps, each of which drops its content's memos with the request. No scenario moved static content a line a frame before 2026-10-24 |
| `table` | `Table` column-width computation, row windowing, per-cell value closures |
| `table-multiline` | multi-line cell wrapping, lazy row sizing (visible window + bottom suffix only), variable-height windowing |
| `truncate` | ANSI-aware clipping, all three truncation modes, per-cell measure/pad |
| `table-churn` | per-row re-render of *unchanged* rows — the data is replaced every frame but ~2% of rows differ |
| `table-churn-wrapped` | the same, 250 rows wrapped: below the extent estimator's row limit, where every row is measured |
| `table-tail` | a window over a growing sequence — rows keep their content and change position |
| `table-api` | **a matrix**: one `Table` built every way the API allows, one variant per point (see below) |
| `app-shapes` | **a matrix**: whole applications — file browser, log viewer, process monitor, mail client, settings form (and the same form in a tab's body, `settings-form-tabbed`, its fields off the page), code editor (settled and tailing), chat, a sidebar source list (tagged, untagged, and filtered in the body: `sidebar-filtered`), a `.columns` form and a two-axis editor filtered in the body (`columns-form-filtered`, `code-editor-filtered`), a sidebar-adaptable tab view with a section of looped folder tabs (`sidebar-tabs`), and pages of still composites under what can keep their memos from serving (H-91): a tab view's content toolbar (`sidebar-tabs-toolbar`), a glass container (`glass-panel`), a line resting with a `.transition` beside the same page without (`resting-transition`, `resting-plain`), and a notes app's `NavigationStack` with a note pushed and typed into every tick, its list of 200 links the root drawn off-screen under it, beside the same stack with nothing pushed (`nav-hidden`, `nav-hidden-root`), and a `NavigationStack` eight screens deep, the seven under the top drawn off-screen, without and with a `List` of links on every screen (`nav-deep`, `nav-deep-lists`) |
| `tables-scroll` | **multiple** `Table`s in a `ScrollView` — N per-table column-width computations, ScrollView windowing over the combined buffer |
| `tables-vstack` | **multiple** `Table`s in a `VStack` (no scroll) — N per-table column-width computations, VStack measure/layout over many table children |
| `deep` | structural `ViewIdentity` chain depth, measure recursion, context propagation |
| `fanout` | non-lazy container measure over **all** children (O(n) layout) |
| `modifiers` | `ModifiedView`/environment-modifier layering, per-node measure overhead. **A matrix of three**: `chains` (the default, the layout chain), `color-effects` (all seven colour effects on coloured rows, their amounts moving with the tick, so every frame pays each effect's SGR rewrite of every line) and `offsets` (every row offset with the tick under a badge overlay, so the root composites a floating layer per row every frame) |
| `preferences` | preference side-effect declaration, value-memo defeat, per-row re-measure |
| `customlayout` | `Layout` protocol call pattern, repeated subview measurement, `AnyLayout` erasure |
| `textwall` | text width measurement, word wrapping, glyph throughput |
| `anyview` | type-erasure fallback (render-to-measure), lost concrete dispatch |
| `dashboard` | `Panel`/`Card` container measure + flexible-width row sharing (also the showy demo) |
| `framedcolumns` | non-infinity `.frame` measure, frames-in-stacks-in-frames cascade, uncacheable interactive rows |
| `churn` | full re-render per frame, cache invalidation, measure with no memo hits |
| `animating` | animation store lookups, uncacheable subtrees, colour resolution per frame |
| `texteffects` | text renderers: a text's layout from its drawing, per-glyph drawing, canvas emission, every frame |
| `translucent` | cell decomposition of both sides, per-cell region lookup, SGR re-emission. Five variants: `faded` (the default: faded labels over shaded rows) and `material` (each label on a thin material over a row of text that changes every frame: a material frosts what is behind it, so this prices the frost — the dropped glyphs and a thin material's 5 × 3 average — which no other scenario draws); and `words-plain`, `words-clear` and `words-tint` (a page of words that change every frame over nothing, over a reader's `Color.clear` and over a faded colour: what laying words over a claim costs) |
| `gradients` | ramp quantisation, per-cell geometry, origin propagation, re-ink on move, SGR runs, mesh patches. Two variants: `bands` (the default: a subtree ramp down a long list, per-leaf ramps, the four geometries, ramped fills under plain text, meshes) and `styled-over-ramp` (40 rows × scale of text inked by a ramp across the row, each over a fill ramped the other way: the fill cuts its row at every column and every column states a colour, so it prices what a cut carries across from the columns before it) |
| `alpharamp` | per-cell alpha compositing over a patterned ground, blend arithmetic. Two variants: `flat` (the default: the ramps on the page) and `breathing` (the same page inside a repeating `.opacity` breath, so every claim a ramp makes carries the breath's cycle and every row is rebuilt once per phase: the cost of a claim per cell inside a pre-rendered fade) |
| `menus` | `ButtonStyle` body measure, menu hug-width pass, shortcut hint column, per-row `@Environment` resolution |
| `keyrows` | per-row registrations (`onKeyEvent`, `.statusBarItems`) under the row memo, per-frame key and status-bar registries, a `.refreshable` panel |
| `sheetrows` | rows that each hold a `.sheet` nobody presents, redrawn every frame: what a dismissed presenter costs a page — its section's name, the dock it posts, its closed-frame bookkeeping — with a content (`Dialog`, rows, buttons, detents) that is built only when presented |
| `controls` | **a matrix**: rows of one common control each — `onTapGesture` text (churning and memo-served), text carrying a closed `.alert` or `.sheet` (churning and still), default-style `Label`, `TextField`, interpolated and Markdown `Text` literals, wrapped styled paragraphs of 500, 1,000 and 2,000 characters (one long run each, so a walk that goes back to its start shows), `ProgressView` — a scroll view resized every frame, 50, 100 and 200 buttons in one focus section (memo-served, and 200 redrawn, beside `texts-200-live`: the 200 redrawn with each button's label, a `Text`, in its place, the control that tells what a button costs from what 200 views cost), and 40 fields bound by `.focused(_:equals:)` in a scroll view in a scroll view; one control's per-render cost in isolation, and focus registration's at a page of controls |
| `grids` | **a matrix**: the dashboard's panels in an adaptive `LazyVGrid` in a scroll view (`lazy`, the default, so the sweep runs it; decisions B71 owes a lazy grid's cost to it), or a `Grid` of `GridRow`s — a header spanning five columns over rows of a name and four trailing-aligned figures that move with the tick (`fixed`): the eager grid's per-cell measure, alignment offsets and placement. No scenario drew a grid before 2026-10-19 (decisions SPB6) |
| `pickers` | **a matrix**: rows of a segmented `Picker` and a horizontal `RadioButtonGroup`, a graphical `DatePicker` under every fourth, the selections moving with the tick (`rows`, the default), or a `Form` in `.formStyle(.grouped)` of pickers, toggles and date pickers whose odd sections an `if` drops every other frame (`grouped-form`). No scenario drew a date picker, a radio group or a grouped form before 2026-10-19 (decisions SPB7) |
| `stateful` | **a matrix**: 50 composite rows (× scale) redrawn every frame, so every row's `body` runs and pays the property walks; the variants differ only in what each row holds — `state-env` (the default: one `@State`, one `@Environment`), `plain` (nothing: its type is planned as holding nothing), `app-property` (an app `DynamicProperty` with a `@State`: `update()` and write-back per body), `optional-property` (a `nil` check per body), `existential` (`any DynamicProperty`, too big for the existential's inline buffer: its dynamic type read per body, the value copied out of its box and put in a new one), `enum-rows` (an enum view with no property: its case read per body). Two more hold class properties that several views show: `shared-objects` (driven: 50 long-lived objects × scale, each with a `@State` and an `@Environment`, shown by memoised rows under one environment and by a detail view of the selected one under another; each frame writes the selected object's state and one row's, and the selection moves every 8 ticks — what a write redrawing every view holding the object costs) and `identity-churn` (500 rows × scale under `ForEach` of models made with a new `UUID` every frame, each row holding a long-lived object with a `@State`: a new holder of every object per row per frame). Two time the pass's edges rather than a body: `flip` (500 rows × scale, each an `if`/`else` of two rows holding a `@State`, every row taking the other arm every frame: one frame drops 500 branches' state) and `onchange-root` (50 memoised rows each holding two `@State`s under a still page carrying one `.onChange` of a value that never changes, which renders every pass: whether the state prune's skip holds, on the bench's `prune walks:` line). An A/B of two builds on one variant prices that kind of field |
| `kitchensink` | split-view + list windowing + container grid simultaneously |
| `cases` | **a matrix**: every perf case's page at rest, a variant each, by its id (see "Perf cases" below), grouped by the table it is written in; an adopted case (`stress:<scenario>`) has none, being a scenario already. The page is drawn at the bench's `--cols`/`--rows`, its `n` times `--scale`. Its script plays as the session `case:<id>` |

## Matrix scenarios and variants

Some questions are not about *a* shape but about a *space of* shapes: how a
`Table` behaves across every way an app can build one. There are dozens of those
points, they differ by a line each, and none of them wants a title a translator
will ever read — so they are **variants** of one registered scenario rather than
scenarios of their own.

```sh
swift run Stress -- --variants                                  # list them
swift run Stress -- --bench --scenario table-api --variant width-fit
```

`--selfcheck` renders every variant of every matrix scenario, not just the one a
config selects, so the whole space is smoke-tested (and, with
`TUI_VERIFY_RENDER_MEMO=1`, memo-verified) on every run. In a debug build,
`TUI_AUDIT_WALK_DEPTHS=1` also fails a variant, or a session over the steps it
plays (here or under `--session`), that measures a view at another environment
depth than it draws it at, or whose `AnyView`s note two erased types at one
place (`WalkDepthAudit`), listing each place `DEPTH:` — the class
ANYVIEW-FLIP and HUNT-DEPTH fixed, where a measure one depth off its drawing
noted an erased type where the drawing noted another and cleared what was kept
above it.

A variant whose page moves every tick says so (`ScenarioVariant.scrolls`, the
pulled pages of `app-shapes`), and both runs fail it when its frames do not
move: `--selfcheck` draws it at a second tick and wants a different frame, and
`--bench` wants some frame to differ from its first. Its timings are a
scrolling page's only if it scrolled. Those pages bound a `ScrollPosition`
rebuilt each frame that the scroll view acted on only once, and from P2 to P4
of SCROLL-FIT `--bench` timed their top frame redrawn (corrected in
`Documentation/Historical/Scrolling/SCROLL-FIT design.md`).

`controls` is the narrowest kind: one control per variant, so a change to that
control's per-render cost reads in its variant and is not diluted by a page
around it. Its rows fold the harness tick into their content so no memo serves
them; `tap-stable` holds them still to price what a served row replays instead.

`app-shapes` is the other kind of matrix: not one API's space but whole
applications, because the costs worth finding live in the COMBINATIONS. A file
browser is a split view over a sortable table of formatter-built cells; a
process monitor re-sorts four hundred rows whose every number moved; a chat is
bottom-anchored bubbles of wildly unequal height. Nothing assembled from single
-purpose fixtures puts those together, and each of them has already priced
something the parts could not — `chat` against `chat-eager` is 1.4 ms against
189 ms for the same application, the only difference being `LazyVStack` where an
app would write `VStack`.

Several variants come in pairs for exactly that reason, and the pair is the
measurement: `chat`/`chat-eager` prices laziness, and `code-editor`/
`code-editor-tailing` prices a SETTLED document against a growing one. The
second of each pair exists because every memo keyed on the rows' data — the row
memo, a `Table`'s `.fit` column, a windowed stack's width over all rows — serves
100% on the settled shape and 0% on the growing one, and a matrix that only ever
measured the settled shape would report the memo's best day as its only day.
`text-editor`/`text-editor-typing` is the `TextEditor`'s pair: one editor over
two thousand lines a tenth wider than the screen, settled and with its middle
line edited every tick — the idle frame and the edit frame of a long note, and
the pair a change to how the editor lays its document out is priced on (the
`code-editor` shape is `Text` rows, not an editor). `text-editor-unwrapped` is
the same settled editor scrolling sideways (`textEditorWrapsLines(false)`), so
it against `text-editor` is the price of the wrap. `text-editor-beside` puts the
settled editor beside a gutter in an `HStack`, which laid it out at three widths
a frame (the full width, the width it is given, and a cell narrower for its
scroll bar) where a lone editor was laid out at two: the shape whose idle frame
a cache of the latest two widths turned into three whole-document wraps. Since
2026-11-22 an editor with more lines than the view has rows is wrapped at the
narrower width alone, and a measure offered a height wraps nothing.
`sidebar`/`sidebar-untagged` is a pair along a third axis: one hand-written
"All projects" row above 300 looped ones, which makes the `List` walk its
flattened children eagerly and recover each looped row's selection value from
the `ForEach` that made it. The tagged variant names every row with the app's
own enum, read off the BUILT row; the untagged one answers by each project's
`id`, a key-path read — so the difference between them is the price of a tag.
It is paid for the rows the frame draws and the handler asks about, as a
windowed loop pays it: the values are asked for, not resolved up front, and
the split view's hug measure asks for none (`ListRowSelectionValueCostTests`
counts both). `sidebar-filtered` is the source list as a `List(data)` over two
thousand projects filtered in the body, so the rows arrive in a new array every
frame: the shape the split view's hug of its widest row is priced on, kept by
the list and compared against rows it has not seen in that buffer before
(`_ListCore.widestRowWidth`). `columns-form-filtered` and `code-editor-filtered`
are the same shape for the two widths kept in `@State` rather than the render
cache: a `.columns` `Form` of two thousand settings in scroll content, whose
label column and rows' width are read once from every row
(`FormColumnsWindowing.swift`), and two thousand source lines in a lazy stack on
both scroll axes, whose width over every row is kept (`StackContentWidth.swift`),
each filtered in the body. (`code-editor` loops over a range, which compares in
O(1), so it never priced that compare.)

Three variants are there to price what TUI OBSERVES. `outline` is forty
sections of rows in one lazy stack, each row reading an `@Observable` counter
of its own in its body, and `scrollfollow-observable` is `scrollfollow` with
every row reading one of 64 notes. Both are DRIVEN (`DrivenScenario`): a model
the view reads is written between frames — one counter, one note a frame — as
an app's model is, because what a write invalidates is part of what a frame
costs and a tick the view derives its content from invalidates nothing.
`--bench` and `--selfcheck` make the write before each frame (outside the
timed region; its invalidations are paid in the frame); the interactive shell
shows the view at rest. `timeline-rows` is a two-axis lazy stack of 400 rows
each holding a `TimelineView(.animation)`, the shape a live timeline beside a
kept width is priced on. `game-loop` is a game: a `Canvas` board and a `Canvas`
preview written inline, with no `.equatable()`, beside a
`TimelineView(.animation)` that steps the rules every frame, the board moving
once a second; the perf case `game-loop` counts a second of it, the frames in
which only the timeline moved drawing neither canvas. `timeline-beside` is a
launcher at rest: an `.equatable()` canvas board with a 60 Hz timeline in its
`.background`, a `List` and a `Button` of canvas previews, and a 5 Hz preview
timeline, under two composites whose bodies sort; the perf case of the same
name counts a second of it, in which neither composite's body runs, no canvas
is drawn, and the preview's content changes five times. `timeline-list` is a
`List` of eight three-line rows, each an animated `Canvas` in its own
`TimelineView(.animation)` beside a title, the first row selected: every row
changes every frame, so no memo serves one, and it prices what the list spends
drawing its rows, each of which it should draw once a frame; the perf case of
the same name counts a second of it with the list holding the focus, which a
`--bench` of the scenario does not give it.
`timeline-tiles` is a
tile launcher written as fun's is: two focusable tiles in a row, each a
bordered column of a `Canvas` preview in a `.frame(width:height:)` over its
name, a score and a blurb, the preview a `ZStack` of the picture and its own
`TimelineView(.animation(minimumInterval:))`, ten entries a second for the
tile that holds the focus and five for the other, each entry moving a demo's
board on a row; the perf case of the same name counts a second of it. What an
entry costs there beyond the moved preview's own drawing is the tiles around
it. `canvas-labels` is a treemap written as overdu's is: one `Canvas` filling
the page, forty tiles filled at its grain and a short name drawn at each with
`context.draw(Text, at:anchor:)`, the colours moved on at every frame of a
`TimelineView(.animation)`, so no memo serves the canvas; `canvas-fills` is the
same map without its names, and the pair prices a canvas's text;
`canvas-interleaved` draws each tile and then its name, so every fill lands on
a canvas that already holds the names before it. `canvas-cells` is a character
plot writing every cell with `setCell`, and `canvas-stroke` a line chart that
draws its axis labels and then strokes a 1,000-point polyline over them. The
perf cases of the same names count a second of each. `pixel-swarm` is a
pixel-art game's sky, as fun's Starhive draws it: a mostly clear
104 × 36 `Canvas` of 45 `drawPixels` sprites stepping every half second and
three shots moving every frame; `pixel-sparse` is the same canvas with ten
2 × 2 squares along its top, one moving, and `pixel-images` draws the swarm
and its shots as an `Image(pixels:)` each, moved by an offset, in place of the
canvas. Where the terminal shows pictures (`TUI_GRAPHICS=1`, a cell size in
pixels) the canvas is one, and what its clear cells cost shows:
`Tools/Profiling/idle_cpu.py --cell-pixels` runs them so.
`pixel-timeline-scroll` is a profiler's timeline, as remora draws it: one
page-filling `Canvas` whose spans, a cell row each in 300 colours, are a bitmap
drawn with `drawPixels`, the cells under each column's stack clear; the window
moves a column a tick, so every cell of the frame changes, and what the frame
costs is mostly writing it (resolving the clear cells, collapsing the escapes).
`pixel-timeline-hover` is the same timeline standing still with the span under
a moving pointer lightened at 0.8: one span's cells change a tick, and what is
left is drawing the bitmap again. Both read the harness's clock, so under
`--autopilot` they draw 30 frames a second: profile them with `record.sh` at
200 × 50, and A/B them with `emit_bench.py`, as `--bench` does not write.
`picture-still`, `picture-scroll` and `picture-sprites` are a pixel-art game's
board, as fun's Nightjar, Lightfoot and Duskwing draw theirs: one opaque
96 × 36 `Canvas` of a night sky over textured ground, each square of it (two
cells across, one down) a `drawPixels` sprite. `picture-still` stands still
beside a sidebar whose clock ticks ten times a second, so a frame should cost
what the clock costs and nothing for the board; `picture-scroll` moves the view
a square along the world at every tick; `picture-sprites` keeps the scene still
under six moths flying a quarter of a square a tick. Where the terminal shows
pictures they price keeping a still picture and moving one: run them with
`Tools/Profiling/idle_cpu.py --cell-pixels 16x34` and `TUI_GRAPHICS=1`
(`TUI_STRESS_AUTOPILOT=0` for `picture-still`, whose clock moves by itself), for
the bytes a frame and the frames a second.
`timeline-tiles-tinted` is `timeline-tiles` with the focused tile's focus
effect on, so the tile draws the focus tint a `.focusable()` view draws behind
its cells: it prices that tint, breathing behind a tile whose preview changes.
`card-grid` is fun's card launcher: 29 cards, three across, in a scroll view at
120 × 40, each a `Button` whose label leaves room for a preview over its name,
a score, a genre and a blurb, bordered by a `ButtonStyle` and kept by
`.equatable()`, with the preview, a `Canvas`, in an `.overlay` over it. One
`@Observable` clock, run by a `TimelineView` beside the page, moves the
previews on, and a preview reads it only while it is drawn and scrolled into
view, so the six cards on screen play, the focused one ten frames a second
and the others five. The cards are a `LazyVGrid`; `card-rows` is the same
cards in a `LazyVStack` of `HStack` rows, as fun wrote them once the grid drew
every card at every frame of the previews. The perf cases of the same names
count a second of each. `breathing-panel` is a panel of text in a fade that
repeats for ever, beside a clock: the perf case of the same name prices what
the fade adds to the frames drawn for the clock.

`table-api` is the first: 43 variants over seven axes — how a column gets its
value (key path, closure, sort-by-one-display-another, non-`Equatable` rows,
class rows), the four width modes, what a cell holds (interpolated integers,
Foundation formatters, SGR, CJK/emoji, over-long text), truncation mode, line
limits and alignment and column spacing, the selection and sort bindings, the
update pattern, and the size/chrome/surroundings. A variant is a struct literal
in `TableAPI*Variants.swift`; adding one costs no registry entry and no
translations.

## Sessions: a UI in use, over time

A scenario is a UI at rest, drawn again and again. A **session** is a UI in
use: an interaction script played against a page step after step — keys typed
into it, rows inserted and moved under it, the terminal resized around it. The
bugs of a UI in use are the ones that need a write, a scroll or a moved row
between two frames, and a screen drawn at rest never has one.

```sh
swift run Stress -- --sessions                                   # list them
swift run -c release Stress -- --session editor --steps 3000 --verify --resize-every 97
swift run -c release Stress -- --bench --scenario session/editor --iterations 2000
```

A session drives the REAL render loop headless (`HeadlessApp`): keys go through
the app's five-layer input chain to the focused control, and a frame is the
loop's own — header, status bar and diff writer included — at an instant the
runner supplies, so two runs of one script draw the same pictures. A hover or a
click arrives at the instant of the frame before it, so a double click's window
and a tooltip's delay count on that clock too, not the machine's. The wheel's
edge grace still reads the machine's clock, and the `notes` session's wheel can
reach it at the top of its list. Its report
prices each KIND of step separately (mean, p50, p95, max, bytes emitted), since
a keystroke and a page-down are different frames, and counts what the render
cache did over the steps: memoized rows composed and served, value-memo hits,
misses and stores, subtree clears and the cached entries they walked. Those
are counts of work, not of time, and the same script does the same work, so
two builds' counts can be compared on a busy machine where their timings
cannot. (Value-memo hits are the exception: they vary by a few in a thousand
between two runs of one build.) The real loop matters: its
first frame runs a measuring walk to size the app header before it draws, which
no direct render does, and that walk was why every app opened a
`defaultScrollAnchor(.bottom)` view at its top — found by the `chat` session,
invisible to every test that rendered the view directly.

`--verify` is the oracle, and it needs no expected pictures: a second instance
plays the same script with its render cache emptied before every frame, and
every frame must match. A cache is right exactly when a frame drawn through it
is the frame drawn without it, so any difference is a memo, a kept width or an
invalidation serving something stale — the class of bug that static renders
cannot see. `--selfcheck` plays every session a short way this way, 150 steps
with the terminal resized under it every 37, so CI does too; a perf case's
session it plays only as far as its script's last phase and its first resize
(see "The cases in the rest of the harness"), and `bigtext-open` 12 steps
resized every 3 (see its row under "Sessions: a UI in use, over time").
`--selfcheck --full-length` plays every session 150 steps resized every 37.

`--selfcheck --shard I/N` plays only the Ith of N slices of its cases: the
scenarios and their variants, then the sessions, as one list, which the N
shards share by what each case costs, so that they take about as long as each
other. The costs are measured seconds (`Headless+Shard.swift`): a session
costs far more than a render, and one, `lazy-tab-100k-unsigned`, a fifth of
the whole, so its shard plays little else. Its last line is
`selfcheck shard I/N of T cases: S cases, all passed` (or `…, F FAILED`), and
the N shards' S add up to T.

The oracle was checked the way a test is: with the kept all-rows width's
challenge disabled (the fix of `65d3015f`), `--session editor --steps 1500
--verify` reports 75 of 1,500 frames different from the twin's, the first at
step 1,106 — the stale width scrolls the rows to a different slice. Note
where: a hundred and fifty steps would not have reached it. The selfcheck is a
smoke test; a change to a memo or a kept value deserves a few thousand
verified steps of the sessions it touches.

The oracle has a blind spot: it cannot see a mistake that both instances
make. A scroll view opening at the wrong end is drawn the same with a render
cache and without one, and `log` opened at its top on every run, verified
clean. So each session can also say what its page must SHOW
(`StressSession.check(_:after:)`), judged from the model the session drives
rather than from another rendering. `chat` and `log` check that, while the
conversation or log is being followed, its newest message or line is on the
screen; `editor` that the caret's line is on the screen once the caret has
moved; and every session with a count or a status line that it says what the
model says. The checks run on every frame of a `--session` run and of the
selfcheck, outside the timed region, and are off for `--bench`. Their first
runs found three bugs that had passed thousands of verified steps: a
bottom-anchored lazy stack of unequal rows opened on blank lines, a log lost
its end on a burst of wrapping lines, and a view following its end let go of
it when the terminal shrank.

Some of what a frame must show is in how it is PAINTED, not in its text: which
row of an open menu is highlighted, whether a label keeps its contrast. A
session says that in `check(styled:after:)`, which is handed the frame as the
diff writer built it; `ScreenCells` takes it apart into cells, each with the
ink and field the SGR in force there paints (reverse video swapped out), and
records the richest colour spelling the frame used. The `menus` session reads
its highlight that way — the row it walked to painted apart from the others —
and its first run found a check of its own that matched "Reopen #5" on the row
"Reopen #52", which is why its rows are found by whole labels.

A check that finds a bug before the fix lands tags its problem with a known
issue's name, `"[name] …"`, and the session lists the name in `knownIssues`
with what it is. The runner reports those frames apart, as
`known issue [name] on N frames`, and fails nothing on them, so a session can
land ahead of the fix of what it found — a test's `withKnownIssue`, for a
session. The fix takes the entry out.

Under `TUI_VERIFY_RENDER_MEMO=1` a session run also reports what the
render-memo verifier found — every served buffer re-rendered and compared, and
the registrations it replays with the ones a fresh render makes — and fails on
any, naming the steps. The twin compares whole frames; the verifier compares
each serve, including those no frame shows (a navigation stack's covered root,
the focus-reach probe's rows). `TUI_VERIFY_MEASURE_MEMO=1` does the same for
sizes — every size served by either measure memo, the per-pass one and the
cross-frame one, re-measured and compared — and a run fails on any of those
too.

`--bench --scenario session/<id>` plays one step per iteration and prints the
lines `ab_bench.py` reads, so a session is A/B'd exactly as a scenario is.

Writing one, `--trace` prints each step as it is played — its action, keys and
mouse events (button, phase and cell), what its frame cost and how many bytes
it wrote — `--show` the last frame with its styling stripped, which is how you
find out that the keys you meant for the list went into the search field that
held the focus, and `--show-steps A-B` the frame after each step from A to B,
which is how you find out why a check failed at step 150. When a frame
differs from the twin's only in how it is painted, the report names the first
cell that differs and both paints. The trace is also
where a cost that follows no action shows itself: every `chat` frame cost 6 ms,
quiet ones included, until the conversation passed 256 messages and the stack
took its windowed path — the rows out of sight had been losing their measure
memos at the end of every frame.

| id | Exercises |
|---|---|
| `editor` | an index-keyed code editor in a two-axis scroll view: a row's width moving under an unchanged collection, the kept all-rows width, `scrollTo` following the caret, per-keystroke frames |
| `inbox` | a searchable, selectable `List` of items that arrive, leave, move and change underneath: keyed rows around the selection, the row memo, `List` windowing, a search narrowing and restoring the collection, search suggestions that come and go as the query is typed, focus between a field and a list |
| `log` | a numbered log viewer following its end while lines arrive in bursts, and a reader paging back: a bottom-anchored lazy stack growing under the viewport, wrapped lines of unequal height, `scrollPosition(id:)` reporting the top line |
| `settings` | a settings `Form` worked through with the keyboard while accounts sync in and out: focus traversal, toggles, a picker, a stepper, a disclosure group opening and closing, every row re-shown when the units change |
| `chat` | a conversation of bubbles arriving at the end, earlier ones edited, the person typing and sending: a bottom-anchored lazy stack of unequal heights under the 256-row window threshold, a row's HEIGHT changing under an unchanged collection, full-width alignment frames, a text field typed into and submitted |
| `notes` | notes opened, written in and closed, a sheet to write one, an alert to delete one, two tabs: navigation push and pop by keyboard and by path, a covered root drawn every frame, a `TextEditor` typed into, a sheet and an alert over the page, a tab switched with a mouse click found on the screen, the wheel over a list, rows changing underneath |
| `playlist` | a playlist rearranged with the keys and the mouse, tracks deleted, added and renamed: `onMove` by the Control/Option chords, by move mode (pick up with Ctrl-R, carry, place or cancel) and by a mouse drag with live feedback, `onDelete`; its check reads the order off the screen and requires a run of the model's |
| `jobs` | a queue of jobs whose spinners turn while their rows stay unchanged: memoized `List` rows holding spinners at six speeds, their frames moving under an unchanged value for many frames — the shape in which a cache serving a row as stored would draw an old frame, which the cache-cleared twin sees at once; progress writes, jobs finishing, failing, retried and arriving; walking and paging |
| `processes` | a sortable, filterable process `Table` whose numbers move on every step: `.fit` columns and the row memo under continuous churn, re-sorting, a filter narrowing the rows, rows appended and removed, selection moved with the keys |
| `residual` | rows that draw what is not their element, three ways on one page: index-keyed lines read from `document.lines[i]`, retyped in place, inserted above and removed; a row computing `selection == item.id` in the `ForEach` closure; a parent `@State` driving `.disabled`, `.bold` and `.help` into rows. Above them a band of the shapes the reviews of Option C named: rows holding a `Binding` (with a hand-written `==` that leaves it out), an existential, a token memo inside an `HStack`; rows reading an object the page injects and swaps; `Button`s that are whole rows; a `List` whose selection is bound through `@Bindable` and whose rows carry the page's badge; a two-axis stack whose widest row, far off the window, reads a counter of its own; rows whose `ViewThatFits` measures, without drawing, a candidate that reads a counter; and tasks under a custom `Equatable` `ButtonStyle` whose `makeBody` reads a model. Each is right today only because the write that changes it clears everything below the page, so this is the oracle for any change to what survives an ancestor's write (Option C). The rows say they are `Equatable`, which is what C asks of a row before it re-checks it rather than drawing it again. Checked against a throwaway C-shaped memo, 400 steps a shape (see the commit that added the band): re-checking the rebuilt value and the environment, refusing rows that hold a `Binding` or an existential and token memos, and observing measured and style bodies, it matches the twin on every shape while serving 56.8 rows a step, where today's page serves 10.0 over 400 steps (3,992 rows), or 9.8 with a resize every 97 (3,923); each part of that switched off fails the shape it guards |
| `residual-opaque` | the same page with rows that are not `Equatable`: what C must refuse and draw again as today. Under the throwaway C-shaped memo it matches the twin and serves what today serves, and under each part of it switched off but one: with a token memo's `==` leaked it fails 355 frames of 400, as `residual` does, because a token memo inside a row is served by its token whether or not the row around it is re-checked. So C must keep token memos dropped below a parent's write, not only refuse them as rows |
| `inbox-tinted` | `inbox`'s script and data under a `.tint` that flips every 23 steps: an environment write above every row, which C compares and draws the rows again for |
| `inbox-pushed` | the inbox pushed onto a `NavigationStack`: every row drawn under the pushed screen's dismiss action. It does not type into the search field (the pushed screen's crumb bar joins the Tab cycle); its search steps are quiet, as many as `inbox`'s and making the same draws, so every other step is `inbox`'s |
| `inbox-pushed5`, `inbox-pushed10` | `inbox-pushed`, the inbox on top of four (nine) more of itself, pushed one a step from one deep so each was drawn before it was covered: the covered screens keep their state while covered (not drawn, retained), so these read what that costs a frame against `inbox-pushed` |
| `inbox-sheet` | the inbox presented in a sheet: every row drawn under the sheet's dismiss action |
| `inbox-observable` | the inbox with its selection bound through `@Bindable`, as an app binds an `@Observable`'s property |
| `inbox-docked` | the inbox beside a live sheet docked under it (`presentationBackgroundInteraction(.enabled(upThrough: .medium))`, detents `[.height(8), .medium, .fraction(0.75), .large]`), which shows the selected item: the page laid out in the rows the sheet leaves. Every 29th step the script Tabs into the sheet, grows it to `.medium`, presses F5 — a key only the page answers, through `onKeyEvent` — grows it past `.medium` to `.fraction(0.75)` — a modal over a dimmed page — presses F5 again, shrinks it back, dismisses it with Escape, opens it again from the app and Shift-Tabs back to the list. It checks that the counts are above the grabber's rule and that the row a select moved the list's cursor to is on the screen above it — which a page laid out at its full height under the sheet fails within a hundred steps; that F5 reaches the page while the sheet is live and does nothing while it is a modal (decided from the frame: the sheet's height against half the content area, and three rows each); and, from the styled frame at 24 bits, that one pane shows the focus — the one whose items the status bar shows: in the sheet the grabber's handle lit and no row of the list breathing, on the page the handle not lit — and that the page above a modal sheet is veiled, no inked cell of it in the page's own body ink, and above a live one is not. The frames that present and dismiss the sheet are drawn before the focus they hand over is painted, so a quiet step after each is what is checked. Each check fails when its rule is broken: the handle always lit (both panes show the focus from step 1), and `upThrough` ignored (the page left unveiled past it, and F5 reaching it). Like `inbox-pushed` it does not type into the search field (the grabber joins the Tab cycle) |
| `inbox-commands` | the inbox under a scene with commands, so the window draws a menu bar: the standard editing, display, toolbar and sidebar commands and a menu of the app's own whose items carry Control shortcuts, with a toggle and a picker among them (`CommandsSessionHost`). Every walk renders the closed menus' items that bind a key, for the shortcuts they register, which nothing else in Stress draws; the items that only name one are left for the list of shortcuts to ask for |
| `log-observable` | `log` with `.scrollPosition(id:)` bound through `@Bindable` |
| `log-captures` | `log` whose rows carry a tap handler capturing the parent's growing list through `self`: today one copy of the list is alive at a time; a memo that serves rows keeps each drawn row's handler, and the list it captured when drawn |
| `image-rows` | a `List` of rows each holding a decoded 64×32 picture (8 KB of pixels) that arrive, leave and are replaced: the resident size of what a memo keeps of a row's VALUE |
| `focus-buttons-200`, `focus-buttons-200-live`, `focus-texts-200-live`, `focus-fields` | `controls`' `buttons-200`, `buttons-200-live`, `texts-200-live` and `focused` pages at 160×50 under a clock moving every step. A scenario is benched with no focus manager, so `--bench --scenario controls` files no control in a focus section and cannot see what registering one costs; a session plays in a `HeadlessApp`, focus and all, so these are what an A/B of focus registration reads |
| `lazy-focus-300`, `lazy-focus-10k`, `lazy-focus-100k`, `lazy-focus-search-100k`, `lazy-focus-absent`, `lazy-focus-absent-10k` | A `@FocusState` written (`write`) to a row of a `LazyVStack` of 100,001 buttons the stack has not built, then frames (`search`) until the app asks for no more, which is when the stack has found the row or looked at every row, then the next write, at 80×24: what looking for the row the value binds costs (`StackBoundFocusSeek.swift`), and what a frame costs while it looks. The first three write the row's data id, so the stack builds that one row, and back to the first; `search-100k` writes the row at 100,000 by a value no row has as its id, so the stack looks at every row out from the window to reach it, and at every row back; the `absent` two write a new value no row binds each time, in 100,001 rows and in 10,001, so each write looks at every row and stops. The stack looks at 256 rows a frame, as in a test, so builds and twins agree frame for frame; `--variant timed` gives it an app's 4 ms a frame instead, for `--bench` alone, whose frames vary from run to run. The session's closing note gives each write's frames and time to settle. A session, as a scenario is benched with no focus manager |
| `lazy-tab-10k`, `lazy-tab-100k`, `lazy-tab-10k-unsigned`, `lazy-tab-100k-unsigned`, `lazy-tab-scroll-100k`, `lazy-tab-scroll-100k-unsigned`, `lazy-tab-buttons-10k` | Tab (`tab`) between the two buttons of a `LazyVStack`, its first row and its last, with 9,999 or 99,999 rows of text between them, then three frames (`idle`), over and over, at 80×24: what Tab costs when it goes on past a long run of rows with nothing to focus (`StackFocusReach.swift`), and what a frame costs while the focus stays put. The rows are a range, so the stack keeps the walk until the focus moves; the `-unsigned` two are elements that cannot be compared, walked again on the frame after each key and on no other. The closing note counts the rows the focus ring's walks looked at on each kind of frame, and the rows each kind of frame built against the rows the render cache served it. `lazy-tab-scroll-100k` and `lazy-tab-scroll-100k-unsigned` go Shift-Tab back from the last button rather than on out of the stack, and turn the wheel a screen away from where the focus landed (`away`) and back (`back`) in place of the second and third of those frames. `lazy-tab-buttons-10k` is 10,001 buttons, Tab straight down, a row a press, so the focused row's neighbours are its next stops either way: what they cost on the frames the focus stays put, and, once the focus passes the screen's last row, the focused row drawn as the margin below the screen on the frame Tab takes it there. A session, as a scenario is benched with no focus manager |
| `scroll-tag-eager`, `scroll-tag-lazy`, `scroll-tag-list` | `ScrollViewProxy.scrollTo` in a `VStack` of 1,000 rows, a `LazyVStack` of 10,000 and a `List` of 10,000, each row tagged with `.id(_:)` on a `Text` inside it, at 80×24: a `write-*` names the next target and the `seek-*` frame after places it, by an element's id (`seek-hit`), by the tag inside a row (`seek-tag`), which builds and measures the rows before it to look inside them, and by a key no row has (`seek-absent`), which looks in every row; back to the top (`seek-top`) between each |
| `file-panel` | `fileImporter`'s open panel held up over a line of text at 110×34, nothing in it moving but the focused table's breath: what a frame costs a program while a file panel shows and is left alone — the path bar's `ViewThatFits`, the view switcher and preview button beside it, the split with the preview pane, the table and the buttons below. The panel browses a folder of a path no machine has, so its path bar draws the same segments everywhere; and a session plays on the main actor from its first step to its last, so the folder's read, a task waiting for the main actor, never runs and the table stays empty. The first page with a file panel: the panels' tests found a still one drawn afresh on every frame (FILEPANEL-MEMO, 2026-11-29), and nothing here could A/B it. Its check is that the panel's path shows its folder. Release, 2026-11-29: 3,239 µs of CPU a frame before the sheet's `\.dismiss` was kept and the path bar and preview pane were memoized (`8a0bb4101`, `5c04910e4`), 1,481 after (−55%) |
| `accumulate` | a clock moving every step over four readers of an `@Observable` property nothing writes until the end — a drawn body, a body only measured (`ViewThatFits`' unchosen candidate), a custom `ButtonStyle`'s `makeBody` and a `@Bindable`-bound `Toggle`. Every body evaluated under observation arms a registration on what it read, freed when that is written, when the model it read is deinitialized, or when the observation lease it was armed under retires — once nothing the render cache keeps depends on it — so what is alive stays flat however long the run; under `TUI_OBSERVATION_RETIREMENT=never`, the cache as it was before leases, a reader drawn every frame of a property nobody writes adds one a frame for as long as the model lives. Reports resident size every 9,000 steps (a quarter of an hour at 10 Hz) and, at the end, how long the first write took: every registration still armed runs inside it. Play it without `--verify` for its numbers — the twin's registrations are in the same process |
| `menus` | a document manager run from its menus: pop-up `Menu`s in the four corners (File top-left, View top-right, Export bottom-left, Help bottom-right), a `Picker(.menu)` status filter, a `.contextMenu` on every document, an inline `Menu` beside the list and a `TextField` whose `.textInputSuggestions` offer tags. Each is opened by the keyboard (Return, Shift+F10 on a document, Down in the field), by a click that leaves it up, and by a press dragged onto a row; walked with the arrows and End, chosen from with Return or a click, dismissed with Escape or a click elsewhere — while documents arrive, leave, are renamed and promoted under an open menu, the File menu's own recent items change while it is up, and the terminal is made short and narrow around it (six sizes, 36 to 120 wide, 12 to 40 tall). The page's `@FocusState` is on its status line, so the checks can say, from the model and the session's own moves: the open menu's box is whole inside the content and draws every row or a way to reach the rest; the row the session walked to is the one painted apart (read from the styled frame), or none after a pointer opened a pop-up menu; every command chosen ran exactly once, and was the one chosen (`MenuDesk.last`, not only a count, which a click that runs the row beside it would pass), and the filter holds the option chosen; no label of a closed menu is left on the screen; and the focus is back where it was once the frame after a close has settled — TUI hands it back at the end of the pass that closes the menu, so the page reads it one frame late. Type-select is not played here: `MenuTypeSelectTests` covers it. Its first runs found that a click under an app header landed that many rows lower in `HeadlessApp` and opened a menu as the keyboard does; that the first line of a wrapped menu item answered no click; that Tab left the focus on a document the list did not scroll into view, a context menu's focus stop publishing no id for the scroll view to find; and that an open menu whose anchor scrolls out of its scroll view went from the screen but stayed open, holding the keyboard and coming back with its row. Now an eager stack's menu stays on the screen, pinned at the edge, and a lazy stack's closes with its undrawn row and hands the focus back — which the session expects when the row's number is gone from the list, and holds the menu to never coming back |
| `themes` | a task list beside a form, a table, a tinted band and a translucent line, used — rows walked and selected, the form tabbed through, typed into, toggled and saved — while its look changes: the app's palette cycled with `t` through all seventeen TUI ships (Green … Solid Colors, and the one that follows the terminal), light and dark among them; the form put on a palette of the session's own (`HarbourPalette`, light, on its own page); the table in any shipped palette; the colour depth pinned to truecolour, 256 and 16 colours (`StressSession.colorDepth`, around the whole step); a tint flipped over a band of controls; quiet steps while the focused rows breathe. Its checks read the painted frame (`ThemesChecks.swift`): no colour spelled for another depth (24 bits at 256 colours, an index TUI computed at truecolour); the page in the app's palette's background; no role colour of a palette the look has just left that no blend of the roles in use could make (truecolour only: the cube lands blends on other palettes' entries); the list showing its cursor exactly while it holds the focus; and a table of `ContrastPromise`s, the floors TUI promises today — the cursor row on the accent's breath and on the wash's at `rowBreathPeakContrastFloor`, a selected row on its tint 3.0 and a plain one 4.5 (the audit's pairs, shipped palettes only), an enabled button's label at `labelContrastFloor` and a disabled one's at `disabledLabelContrastFloor` through the cube — each at the depths it is promised at. A row's kind is read from the fill it is drawn on, not from a cursor the session walks. Add a promise to the table to hold every frame to it. It found that `.palette(_:)` turned the value memos off below it for good whenever the palette was not `Equatable` — a custom one as the Theming guide writes it, or the Terminal palette once the environment has grounded it: 300 steps with the whole page under `.palette(_:)` of the palette it already had gave 668 value-memo hits and 1,780 rows served, against 1,891 and 2,700 without, until the modifier compared a palette as `ComparablePalette` does (today's script: 1,939 and 2,782, with the wrap or without). Every check was perturbed and bites. Its first runs found no fault in TUI's colours; they found that a row an input handler draws is spelled at whatever depth the handler runs at, so a session pinning its depth must pin the input too, and that `.palette(_:)` on a subtree changes what it draws with and not what is behind it — as a colour scheme does in SwiftUI — so a subtree in a light palette over a dark page must paint its own |
| `glides` | parts of a page coming and going under `withAnimation`, one step in seven, often before the last change has landed, with linear, eased and spring animations: siblings gliding in an eager `VStack` and `HStack`, the bordered column round them gliding to its new size (A-FB16-1), a `ZStack` re-centring a layer, a `Layout`'s subviews moving, a row gliding inside an `.equatable()` card whose detail is swapped for a line (a branch, so no `.transition` draws it afresh and hides a memo that kept a frame of the glide; the branch taken fades in only while it comes), a detail leaving and arriving with a transition inside an `.equatable()` note, both served between changes, a banner that is the whole content of a stack of its own in a stack with gaps, a detail folding away under a `Transition` of the app's own whose body changes the view's height (drawn by scrubbing, the rows below gliding — decisions B52), and a loop's middle row fading in with no transition written, and going at once. The only session whose frames are drawn mid-glide: every other one's changes are unanimated, so its stacks only ever draw settled, and its twin and the memo verifiers never see a glide or a removal playing. Its checks say that every part that has had time to land is drawn or not as the model says, and that a column and the banner's stack have closed up or opened to the rows their layout gives |
| `bigtext` | a source pane over a large document, as bonsai's is (its M4 feedback, item 3): one `TextEditor(text:selection:)` holding forty thousand lines of JSON records, 3.2 MB at the default scale, typed into in the middle — runs of letters and spaces, Backspace corrections, a new line now and then, the caret moved a few lines or characters, and the odd jump to another record, which the session makes by writing the selection, as an app putting the caret on a problem does. What a key costs against the size of the document: the edit written back through the binding, the layout and the wrapped rows brought up to date. Its check says the model's text is as long as the keys left it, and the status line says so too |
| `bigtext-open` | the same document opened again every step into bonsai's pane as its M5 feedback (item 1) drew it — a tree beside the source, a heading over a `TextEditor` — each opening a new editor (`.id`), so every frame is an editor's FIRST: its stacks' measures and its render before it has a handler to keep its layout in. What opening a large file costs, where `bigtext` prices a key. Its check says the heading names the opening the model is on and the editor shows the document's first line. `--selfcheck` plays it 12 steps resized every 3, not 150 every 37: every step draws the same frame, so all that can tell a cached frame from a fresh one is the size and the heading's count (the render cache is emptied at a resize), and 150 steps drew it 37 times at each size, about 1,000 s of the selfcheck, debug. The 12 visit the same sizes in the same order, each a resize's frame and two more opens at that size, the count passing from one digit to two, over the whole 3.2 MB, whose overflow and rows past the screen a smaller document would lose (`--full-length` plays 150). Its twin sees a stale heading at step 1 but none of three faults planted inside the editor, for reasons no length changes: see the perf-case design doc's "The selfcheck plays `bigtext-open` 12 steps" |
| `bigtext-rich` | `bigtext` over an `AttributedString`: the same records, each value (the id, the name, the size, the flag) in a colour of its own — eight runs a line, 320,000 at the default scale — in `TextEditor(text:selection:)` bound to an `AttributedString` and an `AttributedTextSelection`, typed into by the same keys (one `BigTextScript`), the jumps made by writing the selection. What an attributed editor's key costs against the size of the document and its runs: the edit made in the value as well as the characters, the value written back and taken, the styles of the lines on screen read from the runs. Its check is `bigtext`'s |
| `bigtext-highlighted` | `bigtext` highlighted: the same document and keys, its editor given the JSON styler (`TUIJSONStyler`, a fixture target that is not a product) through `.textEditorHighlighter`, the seam bonsai's tree-sitter adapter will use. What a key and a scroll cost the editor when what it draws is highlighted: the session told of the edit, the tokens of the lines in its window moved with it, the window's runs joined to the text's and drawn; `bigtext`'s A/B against it is the price of highlighting a large document. The styler runs on its own task, off the main actor and outside the timed region, and only between steps: each step lets it answer what the last one changed and waits for it (`HighlightGate`), so a frame draws what a highlighter as quick as tree-sitter's queries would have published by then, and the twin and the bench draw the same. Its check is `bigtext`'s, and that the highlighter answered every step |
| `bigtext-find` | `bigtext` with the editor's find bar up from the first frame (`.findNavigator(isPresented:)`) on `ok`, which every record has, so the 40,000 lines hold a match each: the query typed into the bar, a click into the text, and `bigtext`'s keys from there. What a key costs while every match is counted by the bar and tinted on screen: the matches brought up to date with the edit, the bar's count, the rows' tints. Its check is `bigtext`'s, and that the bar counts a match for every record |
| `bigtext-find-query` | the same document and bar, the bar's own field typed into: `size` spelled a character at a time, Return pressed three times to step through the matches, and the query taken back with Backspace, over and over. Each key changes what matches, so each is a search of the document; what the step costs beyond that one search is what it prices. Its check is that the text is untouched, and that the bar counts a match for every record while the whole query is typed and none while there is none |
| `bigtext-rich-find` | `bigtext-rich` with the find bar up on `ok`, as `bigtext-find` has it: the query typed into the bar, a click into the text, and `bigtext-rich`'s keys from there, in an editor bound to an `AttributedString`. What a key costs an attributed editor while every match is counted and tinted, where the bar reads the text as the value's characters rather than a `String` the app holds. Its check is `bigtext-rich`'s, and that the bar counts a match for every record |
| `bigtext-replace-all` | Replace All over the first 2,500 of `bigtext`'s records (200 KB at the default scale, `--scale 16` is `bigtext`'s size), every one a match of `ok` whatever its case: each step retypes the replacement in the other case (`OK`, `ok`, …) and presses Replace All from the keyboard, so every step replaces every match, as one undo step. What one Replace All costs against the matches it replaces, in time and in peak memory (`rss-peak`). Its check is that every record's key is in the case the last Replace All wrote |
| `bigtext-undo` | `bigtext`'s document undone and redone: a run of letters typed in the middle, the caret moved a character left so the next run is a step of its own, a second run, then Ctrl-Z twice and Ctrl-Shift-Z twice, over and over. What an undo and a redo cost against the size of the document: the step's edit put back through the binding, the layout and the wrapped rows brought up to date, as a key's are. Its check is `bigtext`'s: the text is as long as the keys, the undos and the redos left it, and the status line says so |
| `bigtext-buffer` | `bigtext` over a `TextBuffer`: the same document and the same keys (one `BigTextScript`), in `TextEditor(text:selection:)` bound to a buffer and a `TextBufferSelection` (`@_spi(TextBuffer)`), the jumps made by writing the selection. What a key costs an editor of a buffer against the size of the document: the chunk it reaches spliced, the buffer written back sharing every other chunk, the app's write told from the editor's by the subtrees the two share, the layout brought up to date. Its A/B against `bigtext` is the price, or the saving, of holding a large document in a buffer; at `--scale 32` (102 MB) a key should still cost under a millisecond. Its check is `bigtext`'s |
| `bigtext-buffer-undo` | `bigtext-undo` over a `TextBuffer`: the same runs, undone and redone by the same keys (one `BigTextUndoScript`), in an editor bound to a buffer. What an undo and a redo cost a buffer: the step's byte edit applied to it, which shares the rest. Its check is `bigtext-undo`'s |
| `bigtext-buffer-find` | `bigtext-find` over a `TextBuffer`: the same document, bar and keys (one `BigTextFindScript`), in an editor bound to a buffer. What a key costs a buffer with a match on every line: the lines it touched searched again, the matches' tree changed where they lie and no match after them moved, the current match found among them by its place. At `--scale 32` (102 MB) the matches are 1.28 million, and a key should still cost under a millisecond. The search goes on a megabyte a frame, so its first hundred frames there hold a slice each. Its check is `bigtext-find`'s |
| `bigtext-buffer-paste` | a kilobyte of `bigtext`'s records pasted into its document, held in a `TextBuffer`, at one place after another, a letter typed after it, both undone, and the paste redone, over and over. What an edit of a dozen lines costs a buffer: the lines spliced in, laid out and wrapped, and their rows put among the rest in their tree. Its check is `bigtext`'s: the text is as long as the pastes, the undos and the redos left it, and the status line says so |
| `longlines` | a `TextEditor` that scrolls sideways (`.textEditorWrapsLines(false)`) over 30 lines of 10,000 characters each (`--scale` multiplies the length), as a log or a minified file is: a quarter of the lines ASCII, a quarter with tabs, a quarter with wide CJK and a quarter with combining accents, a ZWJ emoji and tabs, so a line's cells are not its characters. The caret is put 60–90% of the way along a line by writing the selection, and typed at there — runs of letters, Backspace taking back only what was typed since the caret moved, the caret moved a few characters or lines, the odd jump to another far column. What a frame costs when every line on screen is far longer than the window showing it (H-88). Its check is `bigtext`'s: the model's text is as long as the keys left it, and the status line says so |

Adding one: a `StressSession` — a page built once over a model the session
owns, a `step(_:)` that makes that step's data changes on the model and
returns the input to deliver, and, wherever the page shows something the model
decides, a `check(_:after:)` that says what must be on the screen — plus a
`SessionDescriptor` in `Sessions.all`. Give the rows something the check can
find: a message number, a line number. Make a row view `Equatable`, every
field compared, unless the session is about rows that are not: that is what
Option C asks of a row before it re-checks it after a write above it, rather
than drawing it again, so a session of rows that are not `Equatable` would
tell a change to C nothing. The rows of `editor`, `inbox`, `log`, `chat`,
`notes`, `playlist` and `residual` say they are; `residual-opaque`'s do not,
on purpose. Nothing reads the conformance today: a `ForEach` row is
memoized by its element, not by its view. A session that clicks or wheels over
something where it is DRAWN says `looksBeforeEachStep` and is shown the screen
before each step (`look(at:)`), so both instances of a verified run aim at the
same cell.
Choices come from a `SessionRandom` seeded from the config, so the twin makes
the same ones. Steps' frames are a sixtieth of a second apart unless the
descriptor says otherwise (`stepNanos`): the find bar's sessions (`bigtext-find`,
`bigtext-find-query`, `bigtext-rich-find`, `bigtext-buffer-find`) pace theirs ten
a second, as a person types, since what is drawn from the clock depends on it (a focused control's
breath moves every 50 ms).

A session whose cost is what builds up over a long run says
`checkpointEvery`, and the runner prints the process's resident size and
footprint at every multiple of it. `finish()` is what the session does once its
last step is played — `accumulate` writes its property for the first time and
times the write — and the runner then draws one more frame on both instances
and compares it like any other.

`--census` counts the observation registrations the warm instance arms, the
ones that fire, the ones cancelled and the ones dropped, by kind of reader
(`ObservationCensus`: a body drawn or measured, a style's body, a control's
`Binding`). A registration lives until a property it read is written, when it
fires; until the observation lease it was armed under retires, when it is
cancelled (`ObservationLeases`); or until every object it read from is
deinitialized, when it is dropped without running anything. One armed and
none of those is alive, holding its closure and what that captured; one armed
before the cache knew its view type reads is `unleased`, and no lease can
cancel it (it reports nothing when it fires once a pass that began by
dropping the whole cache has ended, and is counted cancelled then). The report gives each kind's registrations armed over the steps
and per step, fired, cancelled, dropped, and alive at the end (and after the
finish), then one line of per-step counts — registrations armed, fired and
cancelled; the leases' computations opened, leases made, kept results used
and scopes that read a sentinel; and the view types known to read — and each
checkpoint adds what is alive. `--bench --scenario <id> --census` prints the
same line per frame for a scenario. `TUI_OBSERVATION_RETIREMENT` picks the
rule a process's caches cancel by — `leases`, the default; `never`, the cache
before leases, for a baseline in the same build; or the naive `perReader` and
`perReaderAndPrune`, which the tests keep as negative controls.
`accumulate --steps 36000 --census` is the long run that prices a change to
what TUI observes.

`--cache-sizes N` prints, every N steps, how many entries each of the warm
instance's caches and tables holds — the render cache's, the state storage's,
the lifecycle manager's (`HeadlessApp.cacheEntryCounts`) — as one line,
`cache-sizes step=… render.entries=… state.values=…`, as the run goes.
`Tools/Profiling/cache_growth.py` plays a long session with it and names the
tables that keep growing (see `Tools/Profiling/README.md`). `--bench --scenario
<id> --cache-sizes N` prints the same line every N frames for the bench's own
context, so a page whose `rss-peak` climbs with the frame count says which
table holds it (it named the `if` records of the rows a lazy stack scrolled
past, 2026-11-14).

## Perf cases: one line each, counted in the gate

A perf case is one line of a table: a page, a terminal size, a data count, a
script of what is done to the page, and how its work may grow with the count.
`Stress --check-counts` plays every case and compares the work each phase of
its script did with the counts recorded for it, and the gate and CI run it
after `--selfcheck`. These are counts of work, not of time: the same build
playing the same script does the same work on any machine, loaded or not, in
debug as in release, so they are compared exactly and need no quiet machine.
A case marked `timed` is also timed, on demand, by
`Tools/Profiling/ab_bench.py --cases timed`. The design, the owner's rulings
and what the first cases found are in
[A declarative perf-case table](<../../Documentation/Historical/Performance/A declarative perf-case table.md>).

### The tables

The cases are in `Cases/Tables/`, one file per family of situations, so two
people adding cases to different families never edit the same lines:
`Lists.swift`, `Tables.swift`, `Outlines.swift`, `Scrolling.swift`,
`Composites.swift` (tabs and splits), `Editors.swift`, `Adopted.swift`
(existing scenarios, adopted as rows with no new code), `Presentations.swift`
(sheets, item sheets, popovers, alerts), `Navigation.swift` (tab views and
navigation split views), `Narrow.swift` (40x12 and 20x6 terminals),
`Controls.swift` (grids, forms, focus traversal, the value controls, menus),
`Pointer.swift` (hover where the focus follows the pointer) and `Storms.swift`
(resize storms). Each file holds a multi-line string literal or two, each a
`CaseTableSource`, and `CaseTables.all`
(`Cases/CaseTables.swift`) lists them in the order `--check-counts` plays
them. A table is a header line and then one case a line, its columns
separated by runs of spaces, so no column can hold a space. A line that starts
with `#` is a comment. What a case is for goes in a `//` comment above the
literal.

```
id           composition          in     size   n      script                           scales  timed  tags
list-wheel   list.plain           alone  80x24  10000  open;wheel:+5*20                 flat    t      list,window
list-hover   follows(list.plain)  alone  80x24  10000  open;hover:+1*20                 flat    -      list,hover,bytes
list-search  list.search          alone  80x24  10000  open;key:tab;type:ab;key:bksp*2  flat    -      list,search,invalidate
```

| Column | Meaning | Written as |
|---|---|---|
| `id` | Kebab-case and unique across every table: `--case`, the recorded counts and the session `case:<id>` name a case by it | `list-wheel` |
| `composition` | What the page is built from (below) | `table.fit5`, `tabs(list.plain,table.fit5)` |
| `in` | The container around it (`CaseContainer`) | `alone`; `title` (in a `ScrollView` under a line of title); `bottom` (a bottom-anchored `ScrollView`); `sheet` (in a sheet over a line of text); `fixed` (under a title in a `VStack` at its ideal height); `stacked` (under a title in a `VStack` that fills the page); `-` for an adopted scenario, and only for one |
| `size` | The terminal, in cells | `80x24` |
| `n` | The data count: rows synthesised from a seed (`CaseRows`), or an adopted scenario's `--scale` | a positive integer |
| `script` | Phases separated by `;`, each a step with an optional `*k` to take it k times in a row. `open` is the first phase, and is added when left out | `open;key:pgdn*10;type:hello;idle*5` |
| `scales` | The complexity class the counts must keep (below) | `flat`, `linear` or `-` |
| `timed` | Whether `ab_bench.py --cases timed` times it | `t` or `-` |
| `tags` | What it exercises, comma-separated, for `--tags` | words from `CaseTags.known` |

`CaseRows`' content repeats every 100 ids (`CaseRows.period`), so the last
rows of a list of 10n are the same rows as the last rows of a list of n, and a
bottom-anchored rerun draws the same rows at the same heights. Every mistake
in the tables is reported at once, each with its file and line, by `--cases`
and `--check-counts`, which then exit 1. (The `cases` scenario and the case
sessions are then empty, so `--check-counts` is where a mistake shows.)

### The vocabulary

The words a case is written in are Swift enums in `Cases/CaseVocabulary.swift`,
written once. A new composition or step is Swift code there (with its page in
`CaseCompositionView.swift`, or its input in `CaseStep+Playing.swift`), and
every row can then use it.

- **Compositions** (`CaseLeaf`): `list.plain`, `list.search` (the list under
  `.searchable`, filtered by the app's own O(n) code), `list.icons` (rows of
  an icon, a title and a status, as a file browser's), `list.buttons` (rows
  of a title and a button at the trailing edge), `list.sections` (the rows of
  `list.plain` in three headed `Section`s), `table.fit5` (five
  `.fit` columns), `table.wrap5`, `chat.lazy`, `chat.eager`, `editor.wrap`,
  `editor.rich` (the same text as an `AttributedString`, every third word
  coloured, in `TextEditor(text:selection:)`),
  and the outlines `outline.list`, `outline.table`, `outline.rows` (rows
  written as `DisclosureTableRow` content) and `outline.section`, and
  `outline.bound`, `outline.list.bound` and `outline.section.bound`, the
  table, the list and the section with the app keeping the expansion
  (`expansion:`), and `outline.open` (`outline.bound`, every branch open
  from the start); and the
  controls (`CaseControlView.swift`): `grid` (a `Grid`, four cells a row),
  `grid.buttons` (a `LazyVGrid` of a `Button` a row, each bound to a
  `@FocusState` value, beside a `TimelineView` at ten entries a second),
  `form.grouped` and `form.columns` (a `Form` of a `Stepper`, a `Slider` and a
  `DatePicker`, then a `Toggle` a row), `controls` (a `Button` a row),
  `values` (the stepper, slider and date picker alone; `n` draws nothing) and
  `menu` (a `Menu` of a `Button` a row). They combine as `tabs(a,b,…)` (a
  `TabView`, the first tab selected), `split(a,b)` (an `HSplitView`),
  `nsplit(a,b)` and `nsplit(a,b,c)` (a `NavigationSplitView`), and the
  presentations (`CaseCombinedView.swift`): `sheet(a,b)` (`a` with
  `.sheet(isPresented:)` presenting `b`), `sheetitem(a,b)` (`.sheet(item:)`),
  `popover(a,b)` (a `.popover(isPresented:)` on a line of title over `a`) and
  `alert(a)` (an alert of two buttons and a message). `follows(a)` puts the
  whole page in a scene with
  `.focusFollowsPointer(true)`, and wraps only a whole page, never a part.
  `regular(a)` and `compact(a)` put it in a scene that writes both size
  classes, as an app's `.environment(\.horizontalSizeClass, …)` and
  `.environment(\.verticalSizeClass, …)` on its scene do, which wins over the
  classes the terminal's size gives (compact under 80 columns or 24 rows):
  `regular(…)` keeps a small terminal's table in its columns and its split side
  by side, `compact(…)` draws the compact forms at any size. Scene settings
  too, they wrap a whole page or `follows(…)`, never a part.
  `stress:<scenario>[/<variant>]` adopts an existing scenario, or one variant
  of a matrix scenario, built as `--bench` builds it.
- **Steps** (`CaseStep`), named after `TestApp`'s methods. A phase's step is
  taken, then the frames it causes are drawn, and only then is the next step
  taken:

  | Step | What it does |
  |---|---|
  | `open` | The first frame. Always the first phase, and only that |
  | `idle` | A frame with nothing changed |
  | `wheel:+k`, `wheel:-k` | Scrolls down or up by k over the screen's middle |
  | `key:<name>` | Presses `pgdn`, `pgup`, `end`, `home`, `up`, `down`, `left`, `right`, `tab`, `enter`, `space`, `esc` or `bksp`; `oright` and `oleft` are Option-Right and Option-Left, which open and close a whole subtree; `find` is Find (⌃F), which puts the keyboard in a `.searchable` field: the field leaves the first focus to the content, where a typed key is type select, not a query |
  | `type:<text>` | Types a character, draws its frames, then types the next. Printable ASCII, no spaces |
  | `hover:+k`, `hover:-k` | Moves the pointer down or up by k rows |
  | `resize:WxH` | Resizes the terminal |
  | `resize:±Wx±H` | Resizes it by so many columns and rows, as a window dragged at its corner does: `resize:-16x-5*5;resize:+16x+5*5` is a storm of ten |
  | `tick:<ms>` | Advances the clock |
  | `append:k`, `edit:mid`, `remove:i`, `move:a>b`, `replace` | Writes to the case's rows outside any render: k rows appended, the middle row changed, a row removed, a row moved, every row replaced |
  | `present`, `dismiss`, `item:i`, `item:+k` | Writes to what a presentation is bound to, as an app's button would: `present` raises the flag a sheet, popover or alert is bound to, `dismiss` lowers it and clears the item, `item:i` presents an item sheet for row i (or switches it there), `item:+k` moves it on k rows |

- **Scaling** (`CaseScaling`): `flat` (every count the same at 10n), `linear`
  (every count at 2n is the count at n or twice it, ±10%: O(1) or O(n), never
  worse), `-` (not checked).
- **Tags** (`CaseTags.known`): a listed set, so a misspelt tag is a mistake in
  the table rather than a case no `--tags` ever picks. A new word is added
  there.

### Checking the counts

```sh
swift run Stress --check-counts                                # every case
swift run Stress --check-counts --case list-wheel,list-hover   # some
swift run Stress --check-counts --case list-search --show      # and print its last frame
```

Each phase is counted on its own, as totals over its steps (`CaseCounts`),
and recorded as one line of `Cases/RecordedCounts.txt`:

| Count | What it is |
|---|---|
| `steps`, `frames` | The steps the phase took and the frames they drew. `frames` is a count like the others: a page that starts asking for frames it does not need fails on it |
| `listed` | The row boxes a `List` made, drawn or not (`RowWork.listed`) |
| `built`, `served` | Rows composed, and rows served from a memo instead (`RowWork.rendered`, `.served`) |
| `bodies` | Composite bodies evaluated (`RowWork.bodies`) |
| `cells` | Calls into a table column's value closures (`RowWork.cellValues`) |
| `misses` | Measure-memo misses |
| `bytes` | Bytes written to the terminal |

A phase is labelled by its step, and a step that comes again in one script by
its step and `#2`, `#3`, … (`key:right#2`).

- **A rise fails; a fall passes and is reported.** A count above its recorded
  value fails. One below it passes, and prints
  `IMPROVED <case> <phase> <count> <old> → <new>` on every run until it is
  re-recorded, so an improvement is kept as a number rather than lost (owner,
  A-PERFCASE-1). `served` and `misses` may move by 1% either way; every other
  count is exact. A change in `steps` means the script changed, and fails
  until it is re-recorded.
- **Every case is played twice**, and the two plays must agree in every
  count. A count is deterministic, so a difference is flakiness, which exact
  counts are there to catch.
- **A recorded line that no case plays fails** a run of every case: re-record
  to drop it.
- **A failure prints** the case and phase, the recorded and the new line, and
  the two commands a person needs next: `again:` (the `--case` run) and
  `re-record:`. The last line is `check-counts: all N cases match … (M lines)`,
  or `check-counts: FAILED — …`; the gate passes only on the first.
- **`--shard I/N` plays a slice**: the Ith of N, every Nth case of the
  tables from its own place, as `--selfcheck --shard` does. Its last line is
  `check-counts shard I/N of T cases: S cases, all match …` (or
  `…, FAILED — …`), and the N shards' S add up to T. A recorded line that no
  case plays fails in its case's shard, or in the first when it names no
  case. A recording takes every case, so it refuses a shard.
- **The environment is pinned** for the whole process before anything reads
  it, so a count does not depend on how the check was started: every `TUI_`
  variable but `TUI_RECORD_PERF_COUNTS` is unset, and so are `NO_COLOR`,
  `FORCE_COLOR`, `CLICOLOR_FORCE`, `COLUMNS` and `LINES` (`swift test` sets
  `NO_COLOR` when its output is piped); the language and locale are English
  (US); `TUI_CONFIG_DIR` names a folder that does not exist, so no stored
  setting is read; and every frame is drawn at 24-bit colour.
- **Nothing is learned from the clock.** The body keep's `slowBody` and the
  plain memo's `heavySubtree` are lines a body's measured time crosses, so on
  a loaded machine they would keep or memoize different views; every case's
  app has `learnsFromTiming` off and `keepsEveryBody` off (`CasePlayer`), as
  the tests pin them.
- **The counts are a debug build's.** The gate and CI check them with
  `swift run`, and a release build counts differently: as deterministic, run
  after run, but not the same numbers. Fifteen runs of each on 2026-11-28
  (d791cb02a) gave nine `bodies` counts one value in every debug run and
  another in every release run: `grid-scroll open` 5396 against 5378,
  `grid-edit open` 2747 against 2738, `mail-idle open` 8155 against 8154, and
  their `wheel:+3`, `edit:mid` and `@2n` lines. (The grid's are its second
  column's widest cells, whose bodies run 20 times in `grid-edit open` in a
  debug build and 11 in a release one, as every other cell's do.) The grid's
  eight were a string hashed by its buffer's address, and hashing strings by
  their code units made debug and release agree on them (DEBUG-BODIES).
  `mail-idle open` is the one left: hashing arrays by their elements was half
  of it (ARRAY-HASH), and the other half is the mailbox `ForEach`'s content
  closure, which captures a count and so is a new allocation in every body,
  hashed by its address. Lanes that
  checked their release A/B binaries reported those nine as improved and
  re-recorded them, and the gate then failed. So a release build refuses
  `--check-counts`, and exits 1: check an A/B's counts with a debug build of
  each side.
- `--counts-file F` reads and writes another file in place of
  `Cases/RecordedCounts.txt`.

### The scaling reruns: `@10n` and `@2n`

A `flat` case is played again at 10n and a `linear` one at 2n, and its lines
are recorded under `<id>@10n` or `<id>@2n`. The rerun is held to its class in
`listed`, `built`, `served`, `bodies`, `cells` and `misses`; not in `bytes`,
since a scroll bar's thumb sits elsewhere at 10n (`list-wheel` writes 33,981
bytes at n and 33,558 at 10n for the same rows). The rerun's lines are also
recorded and compared exactly, like any other, so a finding that gets worse at
10n fails there even where the class is excused.

### Known issues

A case states what its work should be (its `scales` column). Where the code
falls short, the finding is filed and the case keeps its class: it is not
relabelled to match the code. `Cases/CaseKnownIssues.swift` names, per case,
the counts its rerun is excused in: a bare count (`"listed"`) in every phase,
or a phase's label and a count (`"open cells"`) in that phase alone. Each run
prints them as `KNOWN <id> is not flat: <the finding>`, with the numbers, and
fails for none of them; a count it does not name still fails. The commit that
fixes a finding takes its entry out. The findings are described in the design
("Findings").

### Re-recording

```sh
TUI_RECORD_PERF_COUNTS=1 swift run Stress --check-counts                    # every case
TUI_RECORD_PERF_COUNTS=1 swift run Stress --check-counts --case list-wheel  # only its lines
```

A run of every case rewrites the file, dropping the lines no case plays any
more; `--case` replaces only the named cases' lines. A re-record still fails,
after writing, on what no re-record can settle: two plays that disagree, or a
scaling class broken in a count no known issue names. On Linux it writes an
`@linux` line only for a phase whose counts differ from the shared (macOS)
line, and a Linux failure prints that `@linux` line ready to paste, since
nobody re-records on CI.

The commit that re-records says, per case, what moved and why, with both
numbers, as `.claude/CLAUDE.md` asks of any commit that profiling informed.
`git log -p Sources/Stress/Cases/RecordedCounts.txt` is then the ledger of
what each change did to each case. A rise deserves the question a reviewer
would ask: what does the case now do that it did not do before?

### Adding a case

1. Write its line in its family's table (a new family is a new file under
   `Cases/Tables/`, added to `CaseTables.all`), with a comment above saying
   what it asks.
2. Play it with `--check-counts --case <id> --show` and read the last frame:
   check that the script did what it says. Two of the first ten cases did not
   (a Tab that moved the focus where no Right switched a tab, and a hover in a
   scene that does not follow the pointer), and both recorded 0 bytes.
3. Record it with `TUI_RECORD_PERF_COUNTS=1 … --case <id>` in the commit that
   adds it.
4. Break what it guards (switch off the pull, bypass the memo), and watch the
   check fail; then put the code back. A check nobody has seen fail is not
   known to check anything.

Whether to mark it `timed` is in `CONTRIBUTING.md` ("Performance tests").

### The cases in the rest of the harness

Every case is also where the harness's other tools look, so they need no case
of their own:

```sh
swift run Stress --cases [--timed] [--tags table,memo]   # list them: a line each, its id first
swift run Stress --session case:list-hover --verify      # its script, looped, against a cache-cleared twin
swift run Stress --bench --scenario session/case:list-wheel
swift run Stress --bench --scenario cases --variant list-wheel   # its page at rest
```

`--cases` prints a line per case in the table's columns, its id first and no
header, for tools to read; `--timed` keeps the cases marked `t`, and `--tags`
the cases with any of the tags named. A tag no case can have, or a table with
mistakes, exits 1. A case's session plays at the case's size whatever
`--cols`/`--rows` say, a step a frame, its script starting again after its
`open` once it ends; `--scale` multiplies its `n`. `--selfcheck` plays every
case's session and renders every page of the `cases` matrix scenario,
memo-verified, as it does every other session and variant, but plays a case's
session only until every phase of its script has had a step and the terminal
has been resized once: 38 steps for every case so far, not every other
session's 150. A case's job is its counts, which `--check-counts` plays in
full; what the selfcheck adds is the cache-cleared twin over each phase and a
resize, and 150 steps of fifty-nine cases cost the gate about four minutes
more, debug.
`--selfcheck --full-length` plays them 150 steps, as before; so does
`--session case:<id> --verify --steps 150 --resize-every 37`, for one case.
`Tools/Profiling/ab_bench.py --cases timed` (or `--tags table,memo`) times the
cases' sessions, `sweep.py --cases` surveys them, and `frame_parity.py` and
`ab_counters.py` take them as they take any session (`session/case:<id>`).

## Profiling

The `--bench` mode is a counted `renderToBuffer` loop with **no PTY and no
debugger attach**, so — like `Tools/Profiling/RenderHarness` — it can be
profiled by having Instruments *launch* it (works in sandboxes/CI/VMs where
`--attach` is denied):

Each iteration runs the live loop's per-pass lifecycle around the render —
`StateStorage`/`RenderCache.beginRenderPass()` before, `endRenderPass()` /
`removeInactive()` after — and the identity tree is rooted at a type, as
`RenderLoop` roots an app. Both matter: without the lifecycle the cache was
never pruned and the per-pass measure memo never emptied, so an off-screen
row's size was a hit here and a miss in the app, and a memo that grew by
every miss forever put dictionary resizes into profiles of code that has
none; with a raw-string root, every identity's ancestor test rendered path
strings, and the end-of-pass prune was 88–95% of a frame that the app does
not pay. `cpu-per-frame` numbers from before 2026-09-05 were taken without
either and are not comparable.

`--bench` also reports **`rss-peak`, `rss-mean` and `rss-sampled-peak`** —
`ru_maxrss` for the high-water mark, plus the resident size sampled every 64th
frame so a peak reached once is distinguishable from one held all run. Sampling
sits outside the timed region, so the CPU and wall figures still measure exactly
the render. This exists because a render cache buys CPU by keeping buffers, and
until it did, nothing priced that side of the trade: `ab_bench.py` now prints
the peak beside the timing verdict.

And one line of **counts**, per frame over the timed loop: the per-pass measure
memo's lookups, hits, misses and stores, and the child-views memo's lookups and
hits (`memos/frame:`). The totals line above it includes the warm-up; this one
does not, and it sums every frame of a `--cold` run where the totals see only
the last frame's cache. They are deterministic — the same build and scenario
give the same numbers on any machine, loaded or not — so a change to how the
memos key a view is judged on them first: it must serve as often or more before
its cost is worth timing on a quiet box. (`churn`'s hits used to move by about
±1.5% from run to run, the extra ones all on a `Text` rebuilt within a pass
whose string buffer the allocator happened to hand back at the old address:
the memos keyed a string by its bytes, the address among them. A string of up
to 1,024 code units is keyed by its units now (DEBUG-BODIES), and `churn`
serves 1,200 a frame where it served about 900, every run. A value holding a
class reference, a closure, an array or a longer string is still keyed by an
address.)
`unkeyed` counts the measures and resolutions whose view the value hash
cannot read (a payload enum that has not opted in, say, or a value nested too deep for the stack to hash — which
cuts no tree short, so the stack guard's count of descents stopped leaves
it out): measured or resolved every time, neither looked up nor kept. Build with `-Xswiftc -DTUI_VALUE_HASH_CENSUS` (a scratch path of its
own saves rebuilding the ordinary one) and `--bench` also prints the value
hash's census: lookups by the shape of the plan that answered them — dense,
runs, steps, bypass — and the types behind all but the first. A lookup that
bypasses through a step names what stopped it inside: an optional's payload
or an existential's content that bypasses, by its own type, or a value too
deep for the stack. A last list names the existentials opened by a cast —
a static type the table has no opener for, whose payload is found by boxing it
in an `Any` — which is what a `ValueHashOpener` would make cheap. In a
`--cold` run the census covers every frame, since the table outlives the
caches.

```sh
swift build -c release --product Stress -Xswiftc -g
BIN="$(swift build -c release --product Stress --show-bin-path)/Stress"
xcrun xctrace record --template 'Time Profiler' --output stress.trace \
    --launch -- "$BIN" --bench --scenario megalist --iterations 5000 --cold
python3 Tools/Profiling/analyze_timeprofile.py stress.trace
```

Always profile a **release** build; debug Swift is an order of magnitude slower
and the relative hot-spots shift.

### How this relates to the other harnesses

- **`Tools/Profiling/RenderHarness`** — tiny, AnyView-free trees for *micro*
  profiling a single shape with maximum signal. Add a tree there when you want
  to isolate one view's dispatch.
- **`Benchmarks/TUIBenchmarks`** (ordo-one) — statistical benchmarks with
  warmup/baselines for regression tracking.
- **`Stress`** (this) — large, realistic, *app-shaped* worst cases for
  finding where the pipeline falls over at scale. Start here to discover a
  bottleneck; reproduce it minimally in `RenderHarness`; lock it in
  `TUIBenchmarks`.

## Adding a scenario

1. Add `Sources/Stress/Scenarios/Foo.swift` with a `FooScenario.descriptor`
   (`Scenario` value) and a private `View`.
2. Append `FooScenario.descriptor` to `Scenarios.all` in `Scenario.swift`.
3. Prefer **on-demand** synthesis (`mix(seed, index)` per visible row) over a
   pre-materialised array, so memory stays O(visible). If you must materialise
   (e.g. `Table`), build it once in the view's `init`, not in `body`.

Adding a **variant** to an existing matrix scenario is smaller: append a
`variant(_:axis:_:_:)` literal to the relevant group in that scenario's
`*Variants.swift`. It is listed, benchable and self-checked from there, with no
registry entry and no strings to translate.
