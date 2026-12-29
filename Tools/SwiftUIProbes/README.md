# SwiftUI probes

Small programs that record what SwiftUI does, so that TUI can do the same. These are the ones that TUI's
doc comments, tests and decisions files cite, by path, as the measurement behind a claim about SwiftUI's
behaviour; each is kept with what it printed. A few probes that only lane notes cite stay in the maintainers' working
notes, and a document that cites one of those names its folder there.

Each probe is a short Swift program compiled with `swiftc` against the macOS SDK and run on a Mac. Most host SwiftUI
views in an `NSHostingView`, in a borderless window placed off-screen, and print what they read back: the frames
views were given (through a `GeometryReader` or a `Layout`), how many subviews a container counted, which
`@State` values a body saw, which `update()` calls ran, the colour of the pixels SwiftUI drew down a column. Some
read the AppKit views SwiftUI made instead (an `NSTableView`'s rows, an `NSMenu`'s items), and a few print a value
with no view at all. What a probe printed is in a `.out` file of the same name; a probe with no `.out` file
reported its result in the document that cites it.

One folder, Swift runtime layouts, records the Swift runtime's own layouts that TUI's property walk reads,
with no SwiftUI involved.

They are evidence, not part of the package: SwiftPM, CI and SwiftLint do not see them, and no binary or other
build product is kept here. Nor are pixel dumps and renders (`.png`, `.tiff`, `.rgba`): the probes that made them
make them again. `Tools/TerminalProbes/` is the same idea for terminals.

## Where they ran

On the development Mac, an Apple-silicon VM running macOS 15.8 (15.8.1 where a note gives the point release;
SwiftUI 6.5.4), against the macOS 26.2 SDK of Xcode 26.3, between 2026-10-03 and 2026-10-19; where the notes name
the compiler, it was Xcode's Swift 6.2.4. API that is new in macOS 26 could not be run there, so no probe
measures it. Each folder below says what its citing documents state about the machine.

## Building and running one

Build with Xcode's toolchain, into a directory outside the repository, from the probe's folder:

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
cd "Tools/SwiftUIProbes/Sections and subview counting"
# A program with @main is built together with its folder's shared files (common.swift, and scan.swift in
# "Pinned section headers and footers"):
xcrun swiftc -parse-as-library -target arm64-apple-macos15.0 common.swift b17.swift -o "$TMPDIR/b17"
"$TMPDIR/b17" | diff b17.out -     # no output: SwiftUI still does what was recorded

# A program of top-level code (no @main) is built alone:
cd "../Dynamic properties"
xcrun swiftc -target arm64-apple-macos15.0 dp.swift -o "$TMPDIR/dp"
OS_ACTIVITY_DT_MODE=YES "$TMPDIR/dp"   # the variable lets SwiftUI's runtime warnings reach stderr
```

A probe opens windows, so it runs in the logged-in user's session, where the window server is. Where a probe was
also built with `-D OPTCONF` (a retroactive `Optional: DynamicProperty` conformance), its second output is named
`…-optconf.out`. Re-run on 2026-10-12 on macOS 15.8.1: `b17` built from this folder as above printed `b17.out`
byte for byte.

To add one: give it a topic folder here (or join one), keep its source, its output and any notes, never its
binary, and cite it by its path, `Tools/SwiftUIProbes/<folder>/<file>`.

## When to rerun

Rarely, and by hand. Asked on 2026-11-08 whether the probes should run in CI, the owner said: "these only need
to be run very occasionally, when a new OS or maybe Xcode version becomes available. I don't think that merits
inclusion in CI." So no CI job runs them. Rerun them when:

- **a new macOS ships** (a major version, or a point release that changes SwiftUI's version): SwiftUI's
  behaviour is what most of them record;
- **a new Xcode ships**, for its SDK and Swift toolchain: the Swift runtime layouts below belong to the toolchain
  and the OS, and a new SDK can change what compiles as well as what runs;
- **a citing claim is in doubt**, for that folder alone.

**Which ones first.** In this order:

1. **The set SwiftUI porters rely on:** the order and lifetime rules a ported app's correctness rests on without
   its author ever reading them, so a change there changes what a ported program does, not just how it looks.
   `Effect and update ordering`, `Row state lifetime`, `Plain body re-evaluation`, `Sections and subview
   counting`, `Dynamic properties`, `State keys in dynamic properties`, `Transactions of observed changes` and
   `Disabled between queued events`. This is the set the 2026-11-08 question proposed for a CI job.
2. **The runtime layouts TUI reads:** `Swift runtime layouts`, `Dynamic property discovery` and `Class properties
   held by several views`. The property walk (`Sources/TUIView/Rendering/FieldDescriptors.swift`,
   `Sources/TUIView/State/`) reads the runtime's field records, value witnesses and reference layouts directly, so
   a change here can break TUI rather than make it differ. Rerun these on every new Swift toolchain too, and on
   x86_64 if TUI is ever run there (they ran on arm64 only).
3. **The answers TUI's tests pin,** where a changed answer leaves a test asserting SwiftUI's old behaviour. As of
   2026-11-08 these are the folders, besides those above, cited by both `Sources/` and `Tests/` (`git grep -c
   'SwiftUIProbes/<folder>' -- Sources Tests` counts again): `Form rows`, `Transitions`, `Alignment guides`, `Stack
   spacing per pair`, `Layout priority`, `Flexible frames`, `Matched geometry`, `Scroll anchoring`, `Scroll target
   behaviours`, `Insertion and removal (FB16)`, `Animation curves, springs and keyframes`, `Shape paths (W1)`, `Menu
   items and alert buttons`, `The menu bar (O13)`, `Picker sections`, `List pinned headers and row stripes`,
   `Hierarchical table insertions`, `Badge prominence`, `NavigationLink as a list row`, `Named colours by scheme`,
   `Image paint`, `Blend modes`, `Trailing values and labels`, `Ragged text in a larger frame`, `Markdown attribute
   syntax`, `Localization keys` and `Undo and the pointer leaving (INPUT)`; since 2026-11-10, `Navigation path and
   view destinations` and `Grid narrower than its columns` too; since 2026-11-23, `ViewThatFits widths and spacers
   across the axis (H-62, H-64)`, `Traits through layers and menus (H-63)` and `A control at opacity zero (H-68b)`;
   since 2026-11-24, `Navigation identities (H-69)`; since 2026-11-25, `Aspect ratio past its space (H-65)`; since
   2026-11-28, `Nested sidebar tab views (H-91)`.

The rest only when their subject comes up.

**Rerunning a folder and diffing it.** Most folders keep a program's output as `<name>.out` beside `<name>.swift`;
this loop rebuilds each such program with Xcode's toolchain, as [Building and running one](#building-and-running-one)
does, runs it, and diffs its standard output against the kept one:

```zsh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
cd "Tools/SwiftUIProbes/Transitions"
shared=(common.swift(N) scan.swift(N))      # a folder's shared files, built with each @main program
for src in *.swift; do
  name=${src:r}
  [[ -f $name.out ]] || continue            # shared files and helpers keep no output
  if grep -q '@main' $src; then
    xcrun swiftc -parse-as-library -target arm64-apple-macos15.0 $shared $src -o "$TMPDIR/$name"
  else
    xcrun swiftc -target arm64-apple-macos15.0 $src -o "$TMPDIR/$name"
  fi
  if "$TMPDIR/$name" | diff -u $name.out - > "$TMPDIR/$name.diff"; then echo "same     $name"
  else echo "CHANGED  $name: $TMPDIR/$name.diff"; fi
done
```

The loop does not cover outputs named per case or per build flag: the `…-optconf.out` builds (add `-D OPTCONF`),
the folders with their own `run.sh` (`Effect and update ordering`, `The menu bar (O13)`), the cases of `Gestures
(lane 17g)`, `Menu items and alert buttons` and `Dropped members (RC5)`, and `Alignment guides/tui.out`, which
is TUI's own output. Each folder's entry below says how its probes were built and run; `stamp.swift` is built `-O`.
Timed outputs (`stamp.out`) and pixel reads vary from run to run, so read their diffs rather than count them.

**When an answer changed.** A changed output is a question, not yet a bug: confirm it twice, then decide whether TUI
follows the new behaviour (the rule is in `.claude/CLAUDE.md`, SwiftUI API parity). Commit the new output under
the same name (git keeps the old one), update the folder's **Answers** and **Ran** lines and, if every probe was
rerun, [Where they ran](#where-they-ran); then take the difference to each file under the folder's **Cited by**.
When nothing changed, note the rerun's date, OS and Xcode in Where they ran, as the 2026-10-12 rerun above is.

## The probes

Each folder says what its probes ask, what is in it, where it lived in the maintainers' working notes (commit
messages cite that path), and what cites it.

### Dynamic properties

- **Asks:** what SwiftUI does with `DynamicProperty.update()` in the cases a review questioned: a plain field, an
  optional one, an enum view, class properties held strongly, weakly and `unowned`, an observation read in
  `update()`, a metatype field beside a wrapper, and an enum view drawn blank and then with a payload (`dp.swift`,
  its cases numbered in `dp.out`); and how many fields the runtime's mirror reports for an enum
  (`enumfields.swift`: none, for one with three cases, two with payloads).
- **Ran:** macOS 15, 2026-10-10.
- **Was:** `DYNP/probe/`.
- **Cited by:** `Documentation/Historical/State and dynamic properties/Finding dynamic properties, and writing back what update() changes.md`;
  `Tests/TUIFoundationTests/DynamicPropertyTests.swift`, `Tests/TUIFoundationTests/ObservableInvalidationScopeTests.swift`. The
  probes of the next three folders reuse its harness.

### Dynamic property discovery

- **Asks:** which stored fields of a view SwiftUI visits for a `DynamicProperty`: a plain field, an optional, an
  existential (`any DynamicProperty`, `Any`), a generic, a modifier held or applied, a class, a `weak` field; and
  whether it runs a `ViewModifier`'s body when the body returns `content` unchanged. `notes.md` is the write-up:
  the answer, how discovery works, the measured matrix against TUI, and the divergences it found.
- **Files:** `op.swift` (built plain and with `-D OPTCONF`; `op.out`, `op-optconf.out`), `weak.swift`
  (`weak.out`), `passmod.swift` (`passmod.out`), `notes.md`. A second round, for the suspects of lane DYNV's bug
  hunt that `op.swift` did not measure (a property in a `let` field, one view value at two places, a class
  property's subclass, a modifier wrapped by `.transaction(_:)` or joined by `.concat(_:)`, a dead `unowned`
  field read first): `dv.swift` (`dv.out`) and `dv2.swift` (run as `./dv2 main` and `./dv2 deadfirst`, which may
  trap; `dv2-main.out`, `dv2-deadfirst.out`). `classmod.swift` (`classmod.out`, each case run on its own:
  `./classmod stored`, `applied`, `fresh`) asks what SwiftUI does with a class that is both a `DynamicProperty` and
  a `ViewModifier`: held in a view's field and never applied, its `update()` runs once per body of the view; applied,
  whether held in a field or made in the body, SwiftUI traps ("view modifiers must be value types").
  `twoplaces.swift` (`twoplaces.out`) draws one view value with a `@Namespace` at two places: each place has a
  namespace of its own.
- **Ran:** macOS 15.8.1, SwiftUI 6.5.4, 2026-10-10; the second round 2026-10-11; `classmod.swift` and `twoplaces.swift` 2026-10-19.
- **Was:** `DYNP/optional/`; the second round `DYNV/probe/`.
- **Cited by:** `Sources/TUIView/State/DynamicProperty.swift`,
  `Sources/TUIView/State/NestedPropertyBinding.swift`, `Sources/TUIView/State/PropertyPlans.swift`,
  `Sources/TUIView/State/State.swift`; `Tests/TUIFoundationTests/DynamicPropertyStateKeyTests.swift` and the other
  `DynamicProperty*Tests.swift` files, `Tests/TUIFoundationTests/StateSharedValueTests.swift`;
  `Documentation/Historical/State and dynamic properties/Finding dynamic properties, and writing back what update() changes.md`,
  `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md`.

### Class properties held by several views

- **Asks:** what SwiftUI does with a class `DynamicProperty` holding a `@State`, a nested struct property with a
  `@State`, an `@Environment` and an `update()` counter, when one object is held by several views at once, by a
  view an `if`/`else` swaps, by `ViewThatFits` candidates, by `ForEach` rows one of which is removed, by a child of
  a view keeping the object in its own `@State`, and made anew with each view value; and whether its
  `@Environment(Model.self)` resolves (`cls.swift`, one case a process: `./cls two`, `swap`, `vtf`, `rows`, `held`,
  `perValue`, `envModel`; `cls.out`). And SwiftUI's model of "the views that read an object are its dependents":
  one `@Observable` shown by two views, one behind an `.equatable()` that always compares equal, written once
  (`memo.swift`, `memo.out`). Answers: `update()` runs before each holder's body, measured-only candidates
  included; `@State` inside the class is a constant and `@Environment` its default; an object made per view value
  starts afresh; `@Environment(Model.self)` there traps; the write to the observable redraws both views.
- **Ran:** macOS 15.8.1, SwiftUI 6.5.4, 2026-10-12; `cls.swift` against the macOS 15.5 SDK.
- **Was:** `DYNVCLAIM/swiftui-first/` (`cls.swift`) and `DYNVCLAIM/object-owned/swiftui/` (`memo.swift`).
- **Cited by:** `Sources/TUIView/State/PropertyWalk.swift`, `Sources/TUIView/State/PropertyWalk+Objects.swift`;
  `Documentation/Historical/State and dynamic properties/Finding dynamic properties, and writing back what update() changes.md`.

### State keys in dynamic properties

- **Asks:** what SwiftUI does with the `@State` inside an enum view's cases, an enum property's cases and a
  multi-value payload, and (under `-D OPTCONF`) an optional property going `nil` and back. Each case prints what
  the body reads, after pokes through the `$state` bindings the bodies hand out.
- **Files:** `skey.swift`, `skey.out`, `skey-optconf.out`.
- **Ran:** macOS 15, SwiftUI 6.5.4, 2026-10-11.
- **Was:** `SKEY/probe/`.
- **Cited by:** `Sources/TUIView/State/NestedPropertyBinding.swift`, `Sources/TUIView/State/StateStorage.swift`;
  `Tests/TUIFoundationTests/DynamicPropertyStateKeyTests.swift`;
  `Documentation/Historical/State and dynamic properties/Finding dynamic properties, and writing back what update() changes.md`.

### Plain body re-evaluation

- **Asks:** when SwiftUI runs a plain child's `body` again: a write in a sibling leaf, a write to an `@Observable`
  property nobody read, and a write in the parent whose body builds the child, repeated four times, for one child
  per kind of stored field (a value, a string or array built anew, a class, closures capturing nothing, an unchanged
  value and the changed value, a `Binding`, `@State`, `@Environment`, `AnyView`, an existential, `@ViewBuilder`
  content).
- **Files:** `bodies.swift`, `bodies.out`.
- **Ran:** macOS 15.8, Xcode's Swift 6.2.4, 2026-11-01.
- **Cited by:** the plain-body memo study (working notes, `plain-body-memo-study.md`).

### Print changes

- **Asks:** what `View._printChanges()` prints for each cause of a body re-run: first appearance, an `@State` write, a
  new input from the parent, a changed `@Environment` value the body reads, and a write to an `@Observable` property
  the body reads and to one it doesn't. For the observed write SwiftUI names the property by its key path,
  `Leaf: \Model.count changed.`, and for the unread one prints nothing.
- **Files:** `pc.swift` (a program of top-level code), `pc.out`.
- **Ran:** macOS 15.8.2 (SwiftUI 6.5.4), Xcode's Swift 6.2.4, 2026-11-08; re-run the same day, it printed `pc.out`
  byte for byte. Kept in the working notes as `plan/probe-printchanges/` before.
- **Cited by:** `Sources/TUIView/Rendering/BodyChangeReport.swift`.

### Row state lifetime

- **Asks:** when SwiftUI drops a row's `@State`: a row of a `List` and of a `LazyVStack` whose id leaves the
  `ForEach`'s data and comes back on a later update — at once, and after 300 other ids have come and gone, five at
  a time — with a `VStack` as the control; a `DisclosureGroup`'s content collapsed and expanded again, in a `List`
  and in a `VStack`; and a `List(_:children:)` and an `OutlineGroup` in a `List`, a branch collapsed and expanded
  through the `NSOutlineView` SwiftUI makes, and a child removed and put back (`rows.swift`, `rows.out`). Each
  row stamps its `@State` with a serial when SwiftUI makes it, and logs the stamp and its `onAppear` (+) and
  `onDisappear` (-). In the lazy containers and every outline, a row whose id left the data, or whose branch was
  collapsed, disappears, and comes back with the state it had — even after 300 other ids; in a `VStack` it comes
  back fresh, and a `DisclosureGroup` in a `VStack` drops its content's state when collapsed.
- **Ran:** macOS 15.8.1, SwiftUI 6.5.4, Xcode's Swift 6.2.4, 2026-10-29.
- **Cited by:** `Documentation/Historical/State and dynamic properties/Row state lifetime (2026-10-29).md`.

### AnyView type swap (H-08)

- **Asks:** what happens to the `@State` of an `AnyView`'s content when the erased type changes to another with
  the same state layout, to one with another layout, back to the first, and to the first inside a modifier
  (`A().padding(1)`); whether the same type wrapped in a new `AnyView` on every body run keeps it; and, as a
  control for a tuple drawn whole, whether a view after an `if` that adds two views keeps its state when the
  condition flips (`anyview.swift`, `anyview.out`). Each view stamps its `@State` with a serial when SwiftUI makes
  it, and a second `@State` is written through a closure its body leaves behind.
- **Answers:** a change of the erased type is a new view with new state, whatever the state's layout: the type
  swapped in starts afresh, the first type swapped back starts afresh, and so does the first type inside a
  modifier. The same type wrapped again keeps its state. The view after the `if` keeps its state across both
  flips.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-21.
- **Was:** written here.
- **Cited by:** `Sources/TUIView/Core/TupleViews.swift`, `Tests/TUIIntegrationTests/TupleDrawnWholeStateTests.swift`;
  for the `AnyView` half, `Sources/TUIView/State/StateStorage+ErasedContent.swift`,
  `Tests/TUIAppTests/AnyViewStateLifetimeTests.swift` and the SwiftUI compatibility guide's Core row. Its first fix
  was taken out of batch 56 (2026-11-21: a menu drawing several erased labels at one identity read as a swap and
  dropped the menu's state); the second drops only what the content made.

### Alignment guides

- **Asks:** whether an explicit alignment guide's value is used as given or clamped to the view's own size, in
  `VStack` and `HStack` for every alignment (`guide.swift`, `guide.out`); then the same question for `ZStack`,
  `LazyVStack`, a single child's `.frame` and `.overlay` placement, a stack inside a frame, and a stack whose
  region a flexible child sets (`guide2.swift` to `guide6.swift`, each with its `.out`; all share
  `guide.swift`'s harness).
- **Also:** `GuideProbeTests.swift`, a Swift Testing suite that records TUI's placements for the same matrix
  into `tui.out` (copy it into `Tests/TUIIntegrationTests` to run it; it was written against TUI at 45e9a1f7a and
  has not been re-checked against today's); `check.py`, which fits SwiftUI's rule and TUI's then rule to the
  two outputs (`python3 check.py`: 135 rows each, no mismatch) and says which of TUI's two rules made each of
  the 72 differing rows differ. `tui.out` records TUI before the fix this probe led to.
- **Also:** `layout1.swift` (`layout1.out`): which guides leave which containers by kind — an edge or centre
  guide out of statically-one-view stacks, stack layouts, branches, loops, `AnyView`, a custom layout and a
  `Grid`; text baselines and custom guides out of rows, layers and layouts (case `A`, `C`) — and a guide through
  `.frame`, `.border`, `.offset`, `.overlay`, `.background`, `.padding`, `.fixedSize`, `.position` (case `B`);
  `EmptyView` under a frame, padding, overlay, background, border, `.id`, `.onAppear` and a `Group`, and a frame
  with an ideal and no maximum offered nothing (case `D`).
  Run on macOS 15.8.1, SwiftUI 6.5.4, Swift 6.2.4, 2026-10-18 (lane LAYOUT).
- **Also:** `badge.swift` (`badge.out`): a custom guide set on a view passes `.badge(_:)` (a count and a string)
  and `.textCase(_:)` as it passes no modifier at all. Run on macOS 15.8.1 with Xcode's `swiftc`, 2026-10-19 (the
  review of lane LAYOUT).
- **Ran:** macOS 15.8.1, SwiftUI 6.5.4, Swift 6.2.4, 2026-10-11.
- **Was:** `GUIDE/probe/` and `GUIDE/probe2/` (and `GUIDE/tuikit.out`); `layout1.swift` was `LAYOUT/probe/l1.swift`.
- **Cited by:** `Tests/TUIChromeTests/AlignmentGuideParityTests.swift`,
  `Tests/TUIChromeTests/AlignmentGuideContainerParityTests.swift`,
  `Tests/TUIFoundationTests/AlignmentGuideKindTests.swift`,
  `Tests/TUIFoundationTests/AlignmentGuideWrapperTests.swift`,
  `Tests/TUIFoundationTests/EmptyContentLayoutTests.swift`;
  `Sources/TUIView/Core/EmptyView.swift`, `Sources/TUIFoundation/Modifiers/OverlayModifier.swift`,
  `Sources/TUIView/Rendering/StaticViewListCount.swift`;
  `Documentation/Historical/Layout and geometry/README.md`.

### Line limit read back (API-LINELIMIT)

- **Asks:** what `@Environment(\.lineLimit)` reads under each form of `lineLimit(_:)`, and whether a limit written
  inside `lineLimit(3, reservesSpace: true)`, by the modifier or through the environment, keeps the reserved lines
  (`linelimit.swift`, `linelimit.out`).
- **Answers:** the most lines, as they were stated: 0 and -2 read back as themselves, `2...5` reads 5, and `2...`
  and no limit read `nil`. The reservation is not in the value, and an inner limit does not undo it: the text stays
  three lines tall. (In TUI an inner limit takes the place of the whole outer one, its reservation with it.)
- **Ran:** macOS 15.8.5, 2026-12-28.
- **Cited by:** `Sources/TUIFoundation/Environment/LineLimitEnvironment.swift`,
  `Documentation/SwiftUI parity/SwiftUI compatibility guide.md`.

### List pinned headers and row stripes

- **Asks:** which macOS `List` styles float (pin) their section headers, and what separator style their table view
  uses (`pin.swift`); which rows a `Table` of each style and a `List`, sectioned or not, tint with alternating
  backgrounds, sampling each row's background pixel (`phase.swift`, built with `common.swift`).
- **Ran:** macOS 15.8, 2026-10-06 and 2026-10-07. Neither output was kept; the results are in the D6L decisions.
- **Was:** `D6L/probe/` (`phase.swift` and `common.swift` in `D6L/probe/phase/`).
- **Cited by:** `Sources/TUILists/Views/_ListCore.swift`, `Sources/TUITables/Views/Table.swift`;
  `Documentation/Historical/Lists, tables and tabs/Stripes, surfaces and separators.md`.

### Sections and subview counting

- **Asks:** how SwiftUI counts the subviews of a `ForEach` row that is a `Group`, a tuple, an `AnyView`, a
  `Section` or an `if` (`b15.swift`); how a `Section` with a header and a footer lays out in stacks, lazy stacks,
  a `ZStack` and a `Grid`, and collapsed (`b16.swift`); how `Spacer`s and alignment guides behave when a container
  proxies its subviews (`b17.swift`); how a tag and a `ForEach` in a body come through `ForEach(subviews:)` and
  `Group(subviews:)` (`cv.swift`); layout values and guides read by a `Layout` (`lv.swift`); whether `zIndex`
  survives `ForEach(subviews:)` in a `ZStack`, from the pixels (`z.swift`). Then, a second round: a view of the
  app's own whose body is several views, beside others in a container, in a loop or behind an `if`
  (`composite.swift`); a `Section` in a `Form` of each style, collapsed and expanded (`form.swift`), and inside a
  view of the app's own (`formcomposite.swift`); deleting the second view of an element's multi-view `List` row
  (`listdel.swift`); and a `Section` in a menu, read from the `NSMenu` of a `CommandMenu` (`menuapp.swift`;
  `menu.swift` tried a `Menu` in a window first, and its pop-up had no items offscreen). All are built with
  `common.swift`, whose `Counter` layout and `probe(_:)` modifier print what a container saw. A third round,
  built alone: a body that is an `if`/`else` of several views, a modifier or an effect on a `Group` of several,
  or an `AnyView`, and a modifier on such a view from outside, in an `HStack`, with how often the effect fires
  (`composite-bodies.swift`).
- **Ran:** macOS 15.8, 2026-10-04 and 2026-10-05; `composite-bodies.swift` macOS 15.8.1, 2026-10-19. `cv.swift`,
  `lv.swift` and `z.swift` kept no output.
- **Was:** `D1S/probe/`, and `D1S/probe2/` for the second round.
- **Cited by:** `Sources/TUIView/Core/AnyViewMembers.swift`, `Sources/TUIView/Rendering/CompositeMembers.swift`,
  `Sources/TUIForms/Views/FormContentExtraction.swift`, `Sources/TUIFoundation/Rendering/MenuSections.swift`,
  `Sources/TUILists/Views/ListRowEditOwner.swift`; `Tests/TUIListsTests/AnyViewMembersTests.swift`,
  `Tests/TUIFoundationTests/SubviewLayoutTraitsTests.swift`, `Tests/TUIListsTests/ForEachRowMembersTests.swift`,
  `Tests/TUIListsTests/ForEachRowVaryingMembersTests.swift`,
  `Tests/TUIListsIntegrationTests/SectionPartsTests.swift`, `Tests/TUIListsTests/CompositeMembersTests.swift`,
  `Tests/TUIListsTests/ListMultiViewRowEditingTests.swift`,
  `Tests/TUIFormsTests/FormWrappedSectionTests.swift`, `Tests/TUIMenusTests/MenuSectionTests.swift`;
  `Documentation/Historical/Layout and geometry/README.md`.

### Pinned section headers and footers

- **Asks:** where SwiftUI pins section headers and footers, read from the pixels down a column (`scan.swift`
  classifies them) as each probe scrolls through an `NSScrollView`: a vertical `LazyVStack` (`p1.swift`); the
  footer clamp, grids, horizontal stacks, `List`s, `scrollTo` under a pinned header, a section inside a row, a
  modified section (`p2.swift`); grid columns and `List` header geometry (`p3.swift`); grids in a fixed frame
  (`p4.swift`); where a grid puts a narrow header and footer and the spacing around them (`p5.swift`); and
  `PinnedScrollableViews`' raw values (`raw.swift`). The `p` probes are built with `common.swift` and
  `scan.swift`.
- **Ran:** macOS 15.8, 2026-10-03.
- **Was:** `w10b/probe/`.
- **Cited by:** `Tests/TUIListsIntegrationTests/PinnedRowSectionTests.swift`,
  `Tests/TUIGridTests/LazyGridSectionTests.swift`; wave 10b's entries in
  `Documentation/Historical/` (found by id through its `Index of decision ids.md`).
### Swift runtime layouts

- **Asks:** not SwiftUI but the Swift runtime: the layouts the planned property walk reads, each checked before
  the walk relied on it. A field record's ownership, from the suffix of its mangled type name, and where a class's
  metadata keeps its descriptor (`own.swift`); calling an enum's value witnesses from its metadata, for a user
  enum, a generic one instantiated at run time and `Optional` (`vwt.swift`); an existential type's flags and how a
  `nil` optional of one looks (`exflags.swift`); what an `unowned` reference holds for a native object, an
  Objective-C one and a tagged pointer, alive and gone (`unex.swift`); loading `weak` and `unowned` references in
  place, held as `AnyObject` (`typedref.swift`); and whether the runtime's box entry points are names the
  compiler reserves (`pb.swift`). No views; none of those kept its output, and the results are in the citing
  comments and the DYNVFIX decisions. And one cost, timed: what each way of noting when a `@State` was made adds
  to making one — a task local read, a clock, a global — over a backing and its box made in a loop, best of five
  runs of two million (`stamp.swift`, built `-O`; `stamp.out`, two runs).
- **Ran:** macOS 15.8, arm64 only (x86_64 is unmeasured), Xcode's Swift 6.2.4, 2026-10-12.
- **Was:** `DYNVFIX/probe/`; `stamp.swift` `DYNVCLAIM/swiftui-first/`.
- **Cited by:** `Sources/TUIView/Rendering/FieldDescriptors.swift`, `Sources/TUIView/State/EnumPayloads.swift`,
  `Sources/TUIView/State/DynamicTypes.swift`, `Sources/TUIView/State/State.swift` (`stamp.out`);
  `Documentation/Historical/State and dynamic properties/Finding dynamic properties, and writing back what update() changes.md`.

### Localization keys

- **Asks:** what key SwiftUI's `LocalizedStringKey` records for each kind of interpolated value — every integer
  and floating-point width, `CGFloat`, `String`, `Text`, `Image`, `AttributedString`, a date style, format styles,
  `specifier:`, `NSNumber` with and without a formatter, a `ReferenceConvertible`, a date range, and a literal `%`
  beside a number — read from the key's stored `key` field (`keys.swift`, `keys.out`). No view is drawn.
- **Ran:** macOS 15.8, SwiftUI 6.5.4, Xcode's Swift 6.2.4, 2026-10-13.
- **Was:** `T10/probe/`.
- **Cited by:** `Sources/TUIFoundation/Localization/LocalizedStringKey.swift`;
  `Tests/TUIPresentationTests/SwiftUIKeySpellingTests.swift`; `Sources/TUI/TUI.docc/Articles/Localization.md`;
  `Documentation/SwiftUI parity/SwiftUI compatibility guide.md`.

### Layout priority

- **Asks:** how SwiftUI's `HStack` and `VStack` give space by `layoutPriority(_:)`: two ten-character `Text`s in
  a row too narrow for both, with no priority, with one on either, with three levels, with a negative one, and
  two of one priority beside a third; a flexible frame with a priority beside a `Spacer` and beside a `Text`; a
  fixed frame wider than the row; which modifiers written after the priority keep it (`.foregroundStyle`,
  `.font`, `.opacity`, `.background`, `.id`, `.tag`, a `Group`) and which lose it (`.padding(0)`, `.frame`); and
  a column of two multi-line `Text`s (`priority.swift`, `priority.out`). Each child's width is read with a
  `GeometryReader` in its background, in characters of a monospaced font. That column fitted both texts once
  SwiftUI's line height was counted, so it answers nothing about priority; `vpriority.swift` (`vpriority.out`,
  2026-11-10) asks again in lines of the font's own height: what a three-line `Text` answers under a width at a
  height of 0, `nil`, one and two lines — plain, `.lineLimit(3)`, `.lineLimit(3, reservesSpace: true)`,
  `.lineLimit(2...)`, `.fixedSize(horizontal: false, vertical: true)` — and how a column four lines tall shares
  between two of them with a priority on either, on neither, and beside one that cannot shrink. A text offered
  fewer lines than it has answers that many, one at the least (its lower bound, or all of them, where a range or
  `fixedSize` says so), and the higher priority keeps its lines while the lower truncates to its minimum.
- **Ran:** macOS 15.8, SwiftUI 6.5.4, Xcode's Swift 6.2.4, 2026-10-13; `vpriority.swift` on macOS 15.8.3 with
  Xcode's Swift 6.2.4, 2026-11-10.
- **Was:** `L12/probe/`.
- **Cited by:** `Sources/TUIFoundation/Views/LayoutValueKey.swift`, `Sources/TUIView/Core/BufferModifier.swift`,
  `Sources/TUIFoundation/Views/StackGuidePropagation.swift`,
  `Sources/TUIFoundation/Rendering/LinearSpaceDistribution.swift`, `Sources/TUIFoundation/Views/Text.swift`;
  `Tests/TUIFoundationTests/LayoutPriorityTests.swift`;
  `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md` (L14),
  `Documentation/SwiftUI parity/SwiftUI compatibility guide.md`.

### Animation curves, springs and keyframes

- **Asks:** what SwiftUI's animation types compute, with no view: whether each transition has motion
  (`p1.swift`); how an `Animation` describes and mirrors itself (`p2.swift`); each `UnitCurve`'s values and
  velocities (`p3.swift`); a `Spring`'s parameters, values and velocities by each way of making one (`p4.swift`,
  `p5.swift`); a `KeyframeTimeline`'s values over time (`p6.swift`, `p7.swift`); and the environment's default
  `contentTransition` and how `ContentTransition`s compare (`p8.swift`). Each is a program alone (`@main`, no
  shared file); the numbers print to six places. `p9.swift` is the exception: it hosts a `PhaseAnimator` and a
  `KeyframeAnimator` off-screen and records, through their closures, which phase or value each is handed as
  their triggers change — a trigger runs a phase animator through every phase, not one step, and keyframes
  replay from the initial value, both against SwiftUI's documentation. `p10.swift` hosts one too, and times
  an animated value: a delay written before `repeatForever` comes before every pass, and one written after
  `speed(_:)` is not scaled by it (the semantic audit's item 4). `p11.swift` prints the value every 0.05 s
  for the orders `p10` left open: an autoreversing repeat's wait holds where each pass starts, a delay after a
  repeat comes once, a delay after a speed repeats unscaled, and a repeat of a repeat is erratic.
  `p12.swift` (hunt H-66) hosts phase animators whose content does not animate, and times each new phase: SwiftUI
  does not pace such a step by its animation's duration. `PhaseAnimator([0, 1, 2]) { Text("P\($0)") } animation:
  { _ in .linear(duration: 0.5) }` steps once, to P1, and then never again (no closure is called in the next
  4 s); so does the same at `.easeInOut(duration: 0.5)`, in a fixed frame, and a `Color` whose width changes with
  animations disabled. With a spring (`.default`, `.spring(duration: 0.5)`) the same `Text` steps every 0.8 s,
  and the `Color` every 0.5 s; with `.monospacedDigit()` the `Text` steps every 0.5 s at linear 0.5 s; p9's
  opacity content every 0.5 s with any of the four. A one-phase animator (`[0]`) calls its content closure at
  appearance and its animation closure never: it rests, drawing nothing more.
- **Ran:** against the macOS 26.2 SDK, on the development Mac, 2026-10-03; `p9` and `p10` on 2026-10-14 (macOS 15.8,
  Xcode's Swift 6.2.4, three runs alike); `p11` on 2026-10-18 (macOS 15.8, Xcode's Swift 6.2.4; a frame's
  timing moves a value in the second decimal from run to run, so compare its shape, not with `diff`); `p12` on
  2026-11-23 (macOS 15.8.3, Xcode's Swift 6.2.4, two runs alike in shape, a gap moving by 0.1 s; compare its
  shape, not with `diff`). `p1`, `p2`, `p3` and `p8` kept no output; their results are in wave
  12's decisions. `p9.out` prints the timing-dependent cases classified (start, end or between), so a rerun
  compares with `diff`.
- **Was:** `w12/probe/`.
- **Cited by:** `Sources/TUIView/Animation/KeyframeCurve.swift`, `Sources/TUICore/Animation/Animation.swift`;
  `Tests/TUICoreTests/AnimationTimingTests.swift`, `Tests/TUIFoundationTests/KeyframeTimelineTests.swift`,
  `Tests/TUIFoundationTests/SpringTests.swift`, `Tests/TUIFoundationTests/UnitCurveTests.swift`; wave 12's entries in
  `Documentation/Historical/` (found by id through its `Index of decision ids.md`).

### Transactions of observed changes

- **Asks:** which transaction SwiftUI updates a body under when one turn of the run loop writes two `@Observable`
  properties the body reads, one plainly and one inside `withAnimation`, in either order; and what an unanimated
  write followed by a `withAnimation` that writes nothing the body read (or nothing at all) is drawn under
  (`txn.swift`, a program of top-level code; `txn.out`). The body records, through `.transaction(_:)`, whether
  each update it was given carried an animation: SwiftUI updates it once per write, the animated write's update
  animated in both orders, and an empty `withAnimation` animates nothing.
- **Also asks** (`txn2.swift`, `txn2.out`): what those updates do for `@State`, which SwiftUI gives at the turn's
  end but at the values between the writes, a turn's reads seeing its writes at once; whether two scopes are two
  updates (of one animation, no; of two, yes) and a scope in a scope; whether a scope that only reads starts one (no:
  it is a write under another transaction that does); whether an `Animatable` value is interpolated when a plain
  change beside it moved it (no); what order `onChange` actions and completions run in.
- **Ran:** macOS 15.8.1, Xcode's Swift 6.2.4, 2026-10-18 (`txn2`: 2026-10-31), in an `NSHostingView`, in a window
  where `animatableData` or `onChange` needed one.
- **Was:** `APPSTATE/probe/`.
- **Cited by:** `Sources/TUIView/State/State.swift` ("An Update For Each Transaction");
  `Sources/TUICore/Animation/Transaction.swift` (`Transaction.updatesAlike(_:)`);
  `Tests/TUIIntegrationTests/ObservedChangeTransactionTests.swift`;
  `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md` (A7);
  `Documentation/Historical/State and dynamic properties/Per-app render state - no singletons.md` (B-APPSTATE-2,
  B-APPSTATE-5).

### Scroll anchoring

- **Asks:** what a scroll view does with no scroll position bound when the content above the row at its top
  changes (`hold.swift`): rows inserted above, rows removed above, a row above growing, rows inserted below or
  inside the viewport, the top row itself removed, every row replaced — in a `LazyVStack`, an eager `VStack` and a
  `List`, scrolled to row 10, part way into it, or at the top, with no `defaultScrollAnchor` and with each of
  `.top`, `.bottom` and `.center`, unlabelled and for `.sizeChanges`; each change made plainly and again under
  `Transaction.scrollContentOffsetAdjustmentBehavior = .disabled`. It prints the clip view's origin before and
  after, and the row at the viewport's top: for a stack computed from the origin, its rows being 20 points tall
  (so after a row above grows it names the row the grown layout would put there — a lazy stack lays out no row
  off screen, so that case says only that the origin did not move), for a `List` read from its `NSTableView`.
  Top-level code, built alone. `reorder.swift`, the same harness, asks what a reorder does to the row at the top:
  every row reversed, the top row moved to the end, swapped with the next, a row from below the screen moved to
  the start, rows from above moved to the end. `beside.swift`, the same harness again, asks what a change to the
  top row itself or to the rows beside it does: its id changed in place, alone and with five rows inserted above
  it, and with five inserted above, a row inserted just after it, or the row after it or before it removed.
- **Ran:** macOS 15.8, a 300×200 window, 2026-10-12 (`reorder.swift` 2026-10-13, `beside.swift` 2026-10-13).
- **Was:** `SCROLLANCHOR/probe/hold/` (`reorder.swift` as `hold3.swift`); `beside.swift` in
  `SCROLLANCHOR/probe/beside/`.
- **Cited by:** `Sources/TUIFoundation/Views/ScrollWindowHold.swift`,
  `Sources/TUIFoundation/Views/StackTopRowHold.swift`, `Sources/TUILists/Focus/ItemListHandler+Anchor.swift`,
  `Tests/TUITablesTests/ScrollWindowHoldTests.swift`; `Documentation/Layout and scrolling/Scroll
  anchoring.md` §5; `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md` (R13, R14);
  `Documentation/Historical/Scrolling/README.md`.

### Scroll transitions

- **Asks:** the threshold SwiftUI's scroll transition configurations start with when none is set
  (`stmirror.swift`, `stmirror.out`): the configuration keeps it as data, so a `dump` reads it — `.visible` (1.0)
  for `.interactive` and `.interactive(timingCurve:)`, `.visible(0.5)` for `.animated` and `.animated(_:)`, kept
  by `animation(_:)`. `stanim.swift` (`stanim.out`) drives each default through a scroll view beside the two
  explicit thresholds, at four offsets, and finds it calling its closure exactly as the threshold it holds does.
  Both are top-level code, built alone.
- **Ran:** macOS 15.8.1, Xcode's Swift 6.2.4, 2026-10-19.
- **Was:** `SCROLL/probe/`.
- **Cited by:** `Sources/TUIEffects/Geometry/ScrollTransitionConfiguration.swift`;
  `Documentation/Historical/Layout and geometry/README.md` (B-D5G-8);
  `Documentation/SwiftUI parity/SwiftUI compatibility guide.md`.

### Scroll target behaviours

- **Asks:** what a scroll target behaviour is handed, and where `.paging` and `.viewAligned` land, under
  `.contentMargins` (`margins.swift`, `margins.out`): a behaviour of the probe's own wraps the built-in one and
  logs each call's container, content and proposed target and what the built-in behaviour returned; a resize of
  the window from 100 to 110 points is what makes SwiftUI consult it. Rows 20 points tall in a vertical scroll
  view, under top and bottom margins, from several offsets. The container is the bounds less the margins, the
  content its size without them, and the target the area inside the margins at the offset, the content's first
  row at 0; `.viewAligned` lands a row at the top margin. `.paging`'s page is the container only without a top
  margin: with one it is the container plus HALF the top margin (`margins2.swift`, `margins2.out`, margins of
  several sizes, the page read off the lattice the stops fall on). `hmargins.swift` (`hmargins.out`) is the
  horizontal case, a carousel of 60-point cards under leading and trailing margins: the same, with the leading
  margin in the top's place. All three are top-level code, built alone.
- **Ran:** macOS 15.8.1, Xcode's Swift 6.2.4, 2026-10-19.
- **Was:** `SCROLL/probe/`.
- **Cited by:** `Sources/TUIFoundation/Focus/ScrollViewHandler+Targeting.swift`,
  `Sources/TUIFoundation/Views/ScrollTargetBehaviors.swift`; `Tests/TUIAppTests/ScrollTargetViewAlignedTests.swift`,
  `Tests/TUIListsIntegrationTests/ScrollTargetBehaviorTests.swift`;
  `Documentation/Historical/Scrolling/README.md` (B-D2S-7),
  `Documentation/Historical/Scrolling/README.md` (B-SCROLL-1),
  `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md` (R15).

### Scroll to a row

- **Asks:** what `ScrollViewProxy.scrollTo(_:anchor:)` does with a row of a vertical stack inside a purely
  horizontal `ScrollView`, which cannot scroll to it down (`hrow.swift`, `hrow.out`): rows of five widths, the stack
  centred and leading, the request naming one row with no anchor and with `.leading`, `.trailing` and `.center`.
  It seeks along x: the row's own span is aligned by the anchor's `x` (row 4, the widest, to 300 under
  `.trailing` and 150 under `.center` in a 200-point view; a centred narrower row to its own edge), and no anchor
  moves nothing where the row already shows. Top-level code, built alone.
- **And asks** (`selrow.swift`, `selrow.out`, built with `-parse-as-library`): whether `scrollTo` on a row of a
  focused `List` or `Table` with a selection moves the selection or the keyboard's row: rows 0 to 99, the table view
  the first responder, row 0 selected (or nothing), `scrollTo(50)` with no anchor and with `.top`, then Down twice,
  for a single and a multiple selection. It moves only the rows in view (row 50 the last in view with no anchor,
  the first with `.top`, under a table's header): the selection binding and the table view's selected row stay on row 0, and Down selects row 1 and
  scrolls back to it. With nothing selected, Down selects row 0, not a row in view. The same for `List` and
  `Table`, `Int?` and `Set<Int>`.
- **And asks** (`firstkey.swift`, `firstkey.out`, built with `-parse-as-library`): what each key does as the first
  in a focused `List` or `Table` of 100 rows named by a cycling letter: Down, Up, Home, End, Page Down, Page Up, `c`
  and `a`, from nothing selected, from row 5 selected, from row 5 selected and then cleared by the app, and from
  nothing selected after `scrollTo(50)`. With nothing selected (however it got so), Down selects row 0, Up row 99,
  and a letter the first row it names (`a` row 0); with row 5, Down row 6, Up row 4, `a` row 26. Home, End and the
  page keys only scroll and never select, with a row selected or without. The same for `List` and `Table`, `Int?`
  and `Set<Int>`.
- **Ran:** macOS 15.8.1, Xcode's Swift 6.2.4, 2026-10-19; `selrow.swift` and `firstkey.swift` on macOS 15.8.3,
  Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-16.
- **Was:** `SCROLL/probe/`.
- **Cited by:** `Documentation/Historical/Scrolling/README.md` (C-SCROLL-1);
  `Documentation/SwiftUI parity/SwiftUI compatibility guide.md`; `Tests/TUITablesTests/ScrollToLeavesTheCursorTests.swift`;
  `Documentation/Historical/Lists, tables and tabs/The first key from an empty selection.md`;
  `Tests/TUITablesTests/FirstKeyFromEmptySelectionTests.swift`.

### Nested scroll position

- **Asks:** what a `.scrollPosition(id:)` bound to an outer `ScrollView` does to a `ScrollView` or a `List` nested
  in its content (`nested.swift`, `nested.out`): thirty 20-point rows, then the nested scrollable 60 points tall,
  its ids apart from the outer's, shared with them, or past them. An id the app writes is sought by the outer view
  where its content holds it, and the nested one stays put; an id only the nested one holds is sought there, by the
  least move, and the outer view does not move to show it. A user's scroll of the outer view writes its row back,
  and the nested one does not follow; a scroll of the nested one writes nothing. A user's scroll is posted as
  AppKit reports one, the live-scroll notifications around a move of the clip view: a bare move writes nothing
  back, even on the outer view. Top-level code, built alone.
- **Ran:** macOS 15.8.1, Xcode's Swift 6.2.4, 2026-10-19.
- **Cited by:** `Sources/TUIFoundation/Views/ScrollView+Content.swift`;
  `Tests/TUITablesTests/ListScrollPositionTests.swift`;
  `Documentation/Historical/Scrolling/README.md` (B-SCROLL-6);
  `Documentation/SwiftUI parity/SwiftUI compatibility guide.md`.

### Scroll position bound to a changing value

- **Asks:** whether a `.scrollPosition` binding whose value changes scrolls the view when no `scrollTo` was called
  (`changing.swift`, `changing.out`): a 20-point scroll view of 200 one-point rows, handed rows 0, 40, 80 and 40 by
  `.scrollPosition(.constant(ScrollPosition(y: line)))` rebuilt in the body, by a `Binding(get:set:)` that builds
  one, by assigning `ScrollPosition(y:)` to a held position, and by `scrollTo(y:)`; then the user scrolls to 10
  (the live-scroll notifications around a move of the clip view) and the same value is handed over again.
- **Answers:** every form scrolls to each new value. Two `ScrollPosition(y: 40)` compare equal, and a
  `scrollTo(y: 40)` of a copy makes it unequal. After the user's scroll, the same value built afresh (`.constant`,
  the getter) leaves the view where the user put it, and the same value assigned to the held position, or
  `scrollTo(y:)` of it, scrolls back: the binding then holds the user's position, which differs. So SwiftUI
  compares the bound value with the one it last read.
- **Asks also:** whether the binding's FIRST value places the view as it appears (`starting.swift`,
  `starting.out`): the same scroll view, eager and lazy, bound to `.constant(ScrollPosition(y: 10))`, to held
  positions `ScrollPosition(y: 10)`, `scrollTo(y: 10)` of an empty one, `ScrollPosition(id: 30)` (with and without
  `.scrollTargetLayout()`), `ScrollPosition(edge: .bottom)` and `ScrollPosition(y: 500)`, past the end; and a `List`
  of the same rows bound to the held positions, then handed new ones.
- **Answers also:** it does. The view opens at 10 for every offset form, at the bottom (180) for the edge, and at
  the last offset (180) for an offset past the end; a position by id opens on its row only in a lazy stack marked
  `.scrollTargetLayout()` (an eager stack, or no mark, opens at 0). The binding keeps the value it was given. A
  `List` (macOS's, a table view) follows no bound position, first or later: its clip view stays at 0 for every one.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-14.
- **Was:** written here.
- **Cited by:** `Sources/TUIFoundation/Views/ScrollPosition.swift`;
  `Sources/TUIFoundation/Views/ScrollView+ScrollPosition.swift`;
  `Tests/TUIListsTests/ScrollPositionValueTests.swift`; `Tests/TUIListsIntegrationTests/ScrollPositionStartTests.swift`;
  `Documentation/Historical/Scrolling/SCROLL-FIT design.md`;
  `Documentation/SwiftUI parity/SwiftUI compatibility guide.md`.

### Ragged text in a larger frame

- **Asks:** where SwiftUI draws the lines of a multi-line `Text` whose lines differ in width ("aaaa" over "bb")
  in a frame larger than the `Text`, wider or taller, under each frame alignment and each `multilineTextAlignment`:
  each line placed by the frame on its own width, or the `Text` placed as one block, its lines aligned inside it
  (`ragged.swift`, `ragged.out`). A program of top-level code; monospaced, so one character's advance stands in
  for a cell, and each line's ink is found in the pixels drawn. The block, in every case: in a 10-wide centred
  frame both lines start 3 characters in.
- **Ran:** macOS 15.8.1, SwiftUI 6.5.4, Xcode's Swift 6.2.4, 2026-10-13.
- **Was:** written for lane BUGS13 (`BUGS13/probe/`).
- **Cited by:** `Sources/TUIFoundation/Modifiers/FrameModifier.swift`; `Tests/TUIListsIntegrationTests/PlacementOverflowTests.swift`;
  `Documentation/SwiftUI parity/SwiftUI compatibility guide.md`.

### Trailing values and labels

- **Asks:** where SwiftUI draws the lines of a value or a label of several lines that `LabeledContent` and `Form`
  put at a trailing edge: each line flush with that edge, or the lines leading inside a block placed there (as a
  frame's alignment alone places them, "Ragged text in a larger frame" above). `LabeledContent` alone, in a grouped
  `Form` and in a columns `Form`, with a value of two lines ("short" over "a much longer line") and one that wraps,
  and a columns `Form` whose label is two lines ("a" over "longer label") beside a longer one (`trailing.swift`,
  `trailing.out`). A program of top-level code, after the ragged probe; the value is drawn black and the label red,
  so that the two can share a row. The grouped form's value ends every line at the trailing edge, its wrapped lines
  too; the columns form's label column places the two-line label as a block at its trailing edge, "a" at the start
  of "longer label"; alone, and in a columns form, the value leads.
- **Ran:** macOS 15.8.1, SwiftUI 6.5.4, Xcode's Swift 6.2.4, 2026-10-13.
- **Was:** written for lane BUGS13's review fixes (`BUGS13/probe/`).
- **Cited by:** `Sources/TUIForms/Styles/LabeledContentStyle.swift`; `Tests/TUIListsIntegrationTests/LabeledContentTests.swift`,
  `Tests/TUINumericControlsIntegrationTests/FormTests.swift`; `Documentation/SwiftUI parity/SwiftUI compatibility guide.md`.

### Labels beside wrapping text

- **Asks:** where SwiftUI puts the one-line part of a label beside text that wraps: a `LabeledContent` whose value
  wraps or whose label wraps, a `Label` whose title wraps, and a `Label` whose icon is a 40-point-tall shape beside
  a one-line and a wrapping title (`rows.swift`, `rows.out`; frames in points, top-left origin, in a 160-point
  column). A program of top-level code. `LabeledContent` alone centres the shorter part on the taller; `Label` puts
  the middle of its icon level with the middle of its title's first line, so a wrapping title keeps its icon beside
  its first line and a one-line title sits at a tall icon's middle. A word too long for its line ("Value" in a
  column eight points wide) breaks between its characters.
- **Ran:** macOS 15.8.3, Xcode's toolchain and the SDK it ships, 2026-11-10.
- **Was:** written for the text-and-styling bug hunt of 2026-11-10.
- **Cited by:** `Sources/TUIFoundation/Styles/LabelStyle.swift`; `Tests/TUIFoundationTests/LabelWrappingTitleTests.swift`.

### Stack spacing per pair

- **Asks:** what `ViewSpacing`'s own values answer `distance(to:along:)` with — `ViewSpacing()` and `.zero` against
  each other, and `.zero` merged with `ViewSpacing()` — and what `LayoutSubview.spacing` holds for boxes, texts,
  colours, buttons, a spacer, a padded box, a nested `HStack`, and layouts that state `.zero`, `ViewSpacing()` or
  keep `Layout`'s default (`distances.swift`); and what a stack's `spacing: nil` puts between two views that state
  their own preferences (`spacing.swift`): layouts that ask for no space on all, the leading or the trailing edge,
  beside each other and beside plain boxes; through `EmptyView`, a `Spacer`, `.padding(0)`, `.padding(4)`, `.id`,
  `.foregroundStyle`, `.frame` (fitting, wider, height-only, and a leading `maxWidth`), `.border`, `.background`,
  `.offset`, `.position`, `AnyView`, a view of the app's own, `AnyLayout`,
  `ForEach`, `Group`, an `if` and a nested `HStack`; in `HStack`, `HStackLayout`, `LazyHStack` and `VStack`; and
  with `spacing:` stated. Built alone, each with `-parse-as-library`. `nested.swift` (`nested.out`, lane LAYOUT,
  2026-10-18): which edges a nested `HStack`, `VStack`, `ZStack` and lazy stack state, and a view of the app's own
  whose body is a stack, an `if`/`else` or a padding.
- **Ran:** macOS 15.8.1, Xcode's Swift 6.2.4, 2026-10-13 (the wider frames, `.position` and `AnyView` rows in the
  review of B20, the same day); `nested.swift` 2026-10-18.
- **Was:** `BITEMS1/probe/`; `nested.swift` was `LAYOUT/probe/sp1.swift`.
- **Cited by:** `Sources/TUIFoundation/Views/ViewSpacing.swift`, `Sources/TUIFoundation/Views/Layout.swift`,
  `Sources/TUIFoundation/Views/StackSpacingPreference.swift`, `Sources/TUIView/Rendering/ChildInfo.swift`;
  `Tests/TUIGridTests/ViewSpacingTests.swift`, `Tests/TUIGridTests/StackSpacingPerPairTests.swift`;
  `Documentation/SwiftUI parity/SwiftUI compatibility guide.md` (the Layout row); B20 in
  `Documentation/Historical/Layout and geometry/Stack spacing, and what a container counts as its children.md`;
  `Documentation/Historical/Layout and geometry/Stack spacing, and what a container counts as its children.md`.

### Flexible frames

- **Asks:** how SwiftUI's flexible frame, `.frame(minWidth:idealWidth:maxWidth:…)`, sizes itself and what it
  offers its content: a five- and a 37-character `Text`, a `Color.clear` and a `Text` made rigid by `.fixedSize()`,
  under an ideal alone, a finite maximum alone, a minimum alone, each pair, `.infinity`, and an ideal above the
  maximum; offered 80 and 20 characters by a fixed outer frame, and offered nothing by `.fixedSize()`; and the
  same for heights, offered 10 and 2 lines and nothing (`frame.swift`, `frame.out`). A program of top-level code,
  after the layout-priority probe; each size is read with a `GeometryReader`, in characters and lines of a
  monospaced font. A maximum fills the offer up to it; an ideal is read only when nothing was offered, and is then
  the frame's size; an ideal above the maximum wins.
- **Ran:** macOS 15.8.1, SwiftUI 6.5.4, Xcode's Swift 6.2.4, 2026-10-15.
- **Was:** written here.
- **Cited by:** `Sources/TUIFoundation/Modifiers/FlexibleFrameAxis.swift`;
  `Tests/TUIFoundationTests/FlexibleFrameSwiftUIRuleTests.swift`;
  `Documentation/SwiftUI parity/SwiftUI compatibility guide.md` (§2.1),
  `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md` (U1).

### Matched geometry

- **Asks:** where SwiftUI DRAWS the views a `matchedGeometryEffect` links, read from the layer tree's
  presentation frames (each view a coloured layer) rather than from a `GeometryReader`, which reports where a
  view is laid out. `mg1.swift`: a follower (`isSource: false`) of a larger source under each property set and
  anchor, with a line below it to show the size it takes in its parent's layout; a follower before its source,
  two sources, a follower in an `HStack`. `mg2.swift`: the same with a follower content that takes the size it
  is offered, and with each pair of follower and source anchors. `mg2b.swift`: a content of fixed size, for
  the formula SwiftUI places it by. `mg3.swift`: under a 4 s linear animation, sampled every 0.5 s — a view
  inserted as another of its id is removed (`if`/`else`, and two `if`s, the inserted view's laid-out size
  logged at each change), a follower whose id changes, a source its layout moves, and two plain insertions.
  Each is a program alone (`@main`, built with `-parse-as-library`); `mg2`–`mg3` copy `mg1`'s harness.
  Found: a follower keeps its own place in the layout and is drawn with its anchor on the point the source's
  anchor names, at the source's size; matching the size alone it stays at its own corner; a fixed content is
  offset from the matched frame by twice its anchor's share of the difference; an inserted view is carried
  from the removed one's frame and laid out at every size between, and a follower whose id changes is scaled
  there instead.
- **Ran:** macOS 15.8, Xcode 26's SDK and Swift 6.2.4, 2026-10-18. `mg1`, `mg2` and `mg2b` print the same on a
  rerun (`diff` their `.out`); `mg3`'s samples move by a point or two with the frame's timing.
- **Was:** `O4/probe/`.
- **Cited by:** `Sources/TUIEffects/Geometry/MatchedGeometryEffect.swift`;
  `Tests/TUIEffectsTests/MatchedGeometryEffectTests.swift`; `Documentation/SwiftUI parity/Deliberate
  deviations from SwiftUI.md` (A8), `Documentation/SwiftUI parity/SwiftUI compatibility guide.md` (the
  Animation row); `Documentation/Historical/Shapes, effects and animation/Matched geometry and the zoom transition.md`.

### Shadowed shape styles

- **Asks:** what `ShapeStyle.shadow(_:)` casts, read back as pixels from an `ImageRenderer` at scale 1 (a
  100 × 100 frame round a 40 × 40 view, `(30, 30)`–`(70, 70)`). `shadowstyle.swift`: which style the static
  `.shadow(_:)` takes in a `.background(_:)` and in a `.backgroundStyle(_:)` (Q1, Q2); `.secondary` and
  `.foreground` under a shadowed foreground style (Q4); a fade before and after the shadow (Q5); whether a
  background's inner shadow is over the content in front of it (Q9); a text's letters, a stroke, a background
  and a border casting (Q10–Q13). `stacked.swift`: two shadows on one style, each kind first (Q6), a
  translucent shadow colour (Q14) and a ramp fading along its length (Q15). Each is a program alone (`@main`,
  built with `-parse-as-library`).
  Found: the static form's style is the foreground, and the background style inside `backgroundStyle(_:)`;
  `.secondary` keeps the shadow at half; a fade on either side of the shadow halves it; an inner shadow in a
  background darkens the fill and not the content in front of it; two shadows are each cast from the style's
  drawing, not one from the other; a ramp's shadow follows its alpha pixel by pixel.
- **Ran:** macOS 15.8, Xcode 26's SDK and Swift 6.2.4, 2026-10-19; both print the same on a rerun.
- **Was:** `W1B/probe/` (`stacked.swift` as `q6.swift`).
- **Cited by:** `Sources/TUIFoundation/Styling/ShapeStyle+Shadow.swift`,
  `Tests/TUIListsIntegrationTests/ShapeStyleShadowTests.swift`; `Documentation/Historical/Shapes, effects and
  animation/Shadows.md` (B-W1B-1).

### Image paint

- **Asks:** how `ImagePaint` repeats an image, read back as pixels from an `ImageRenderer` at scale 1:
  `imagepaint.swift` fills 16 × 16 shapes, and a background and a text's letters, with a 4 × 4 picture of four
  coloured quarters, at scales 1, 2 and 0.5, from an image of scale 2, from two source rectangles, in a
  13 × 13 shape centred in a larger frame, and moved by `ShapeStyle.in(_:)`, and prints a row of pixels from
  each as letters. A program alone (`@main`, built with `-parse-as-library`).
  Found: the tile is the source rectangle's share of the image's size in points, times the scale, repeated
  from the top-leading corner of the frame filled (a shape's, a background's, a text's); `in(_:)` moves where
  the tiles start to its rectangle's origin, and its size changes nothing.
- **Ran:** macOS 15.8, Xcode 26's SDK and Swift 6.2.4, 2026-10-19; prints the same on a rerun.
- **Was:** `W1B/probe/`.
- **Cited by:** `Sources/TUIFoundation/Styling/ImagePaint.swift`, `Sources/TUIFoundation/Styling/ShapeStyle.swift`
  (`in(_:)`), `Tests/TUIBitmapsTests/ImagePaintTests.swift`;
  `Documentation/Historical/Shapes, effects and animation/Shapes.md` (B-W1B-4).

### Transitions

- **Asks:** how SwiftUI plays a view's arrival and removal, read from the layer tree's presentation frames as
  `Matched geometry/mg3.swift` reads them (each view a coloured layer, sampled every 0.5 s under a linear
  animation; a layer's opacity is multiplied down its ancestors). `tr1.swift`: with no `.transition` written,
  an `if`/`else` whose branch flips in a column, a `switch`, a `ForEach` row inserted and removed, and a view
  whose whole body is an `if`/`else`; an `asymmetric` transition whose halves have animations of their own; a
  transition's `.animation(nil)` under `withAnimation`; a transition's own animation with no `withAnimation`;
  and a custom transition that collapses its height. `tr2.swift`: how a transition's own animations compose —
  an outer `.animation` over halves with their own, two `.animation` calls, `nil` before and after an
  animation, and parts of a `combined` transition with different ones. `tr3.swift`: whether a fade reaches
  what a view draws displaced by `.offset`, with no transition and with `.opacity`. `tr4.swift`: what
  `.blurReplace` draws besides the blur — how far it scales, about which point, and whether it fades — in
  `.downUp` and `.upUp`, sampled every 0.25 s under a 2 s animation. `tr5.swift`: a change that reverses a
  transition part-way, 30% into a 2 s linear animation, under another — `.move`, an `asymmetric` pair of moves
  and `.push` removed mid-insertion, and those and `.opacity` inserted again mid-removal — sampled every 0.2 s.
  `tr6.swift`: how long a view is drawn after it leaves by a removal that changes nothing (`.identity`, an
  `asymmetric` pair with it, a zero offset, a body that returns its content), at rest and part-way through its arrival.
  Each is a program alone (`@main`, built with `-parse-as-library`); `tr2` to `tr6` copy `tr1`'s harness.
  Found: with no transition the leaving view fades out where it was, drawn beneath its siblings, while the new
  one fades in and the views below glide — a branch flip, a `switch` case and a `ForEach` row alike, and a
  whole body's two branches overlap at its origin; each half of an `asymmetric` transition keeps its own
  animation, and a half with none takes the change's; the animation nearest the view wins, `nil` included,
  which plays the transition at once under any `withAnimation`; a transition's own animation plays with no
  `withAnimation`; each part of a `combined` transition runs under its own; a collapsing transition's
  neighbours move continuously as its frame shrinks; a view drawn displaced fades with the view it belongs to;
  `.blurReplace` scales about the centre between 0.9 and 1 (`.upUp` leaves to 1.1) and fades between 0 and 1;
  a transition a later change reverses is one view throughout, never a second copy, and is neither restarted nor
  frozen: the animation it interrupted runs on, and each value is taken from wherever that has it to the new
  end by the new animation's fraction (`old(t)` interpolated towards the new end) — a value the reversed half
  sets that the other does not (an `asymmetric` move's other edge, `.push`'s) starts from rest, so a view
  re-inserted mid-removal comes back from the side it was leaving by, and one removed mid-insertion carries on
  from the side it was arriving from; a view whose removal changes nothing is gone by the first sample, whatever
  the animation and even part-way through its arrival, while what is below it glides.
- **Ran:** macOS 15.8, Xcode 26's SDK and Swift 6.2.4, 2026-10-19 (`tr4`: 2026-10-24; `tr5`: 2026-11-11, on macOS
  15.8.3; `tr6`: 2026-12-22, on 15.8.4). Samples move by a point or two, and an opacity by a hundredth, with the frame's timing.
- **Was:** `TRANSITIONS2/probe/`.
- **Cited by:** `Sources/TUIEffects/Animation/AnyTransition.swift`,
  `Sources/TUIEffects/Animation/TransitionModifier.swift`, `Sources/TUIEffects/Animation/TransitionEffects.swift`,
  `Sources/TUIView/Animation/DefaultTransition.swift`, `Sources/TUIView/Animation/ChildFade.swift`,
  `Sources/TUIView/Animation/BranchTransition.swift`; `Tests/TUIEffectsTests/TransitionTests.swift`,
  `Tests/TUIEffectsTests/TransitionAnimationTests.swift`, `Tests/TUIEffectsTests/BranchAndRowFadeTests.swift`,
  `Tests/TUIEffectsTests/DefaultTransitionTests.swift`; `Documentation/SwiftUI parity/Deliberate deviations
  from SwiftUI.md` (A3, A6), `Documentation/SwiftUI parity/SwiftUI compatibility guide.md` (the Animation row);
  `Documentation/Historical/Shapes, effects and animation/Inserting and removing views - transitions and the default fade.md`,
  `Documentation/Historical/Shapes, effects and animation/Matched geometry and the zoom transition.md` (B-O4-2),
  `Documentation/Historical/Shapes, effects and animation/Inserting and removing views - transitions and the default fade.md` (A34);
  `Sources/TUIEffects/Animation/BuiltInTransitions.swift`, `Tests/TUIEffectsTests/BlurReplaceTransitionTests.swift`;
  (`tr5`) `Sources/TUIView/Animation/TransitionClock.swift`, `Tests/TUIEffectsTests/TransitionInterruptionTests.swift`.

### Badge prominence

- **Asks:** where a `.badgeProminence(_:)` written on a `List` row reaches that row's badge: around the
  `.badge(_:)`, inside it, around a padding after it, and on the list with a row's own `.standard` around its
  badge; and whether a `.badge(_:)` with a padding after it is still drawn (`badgeprom.swift`, `badgeprom.out`,
  built with `common.swift`). Counts the non-white pixels in each row's trailing 70 points: a `.standard` badge
  sits in a light grey capsule (1128 pixels), a `.decreased` one is bare grey text (157).
- **Ran:** macOS 15.8.1, Xcode's Swift 6.2.4, 2026-10-18.
- **Was:** `LISTS/probe/`.
- **Cited by:** `Sources/TUIFoundation/Modifiers/BadgeModifier.swift`,
  `Tests/TUIListsTests/BadgeProminenceTests.swift`;
  `Documentation/Historical/Lists, tables and tabs/Badges and the prominence of a row.md` (B72),
  `Documentation/Historical/Lists, tables and tabs/Badges and the prominence of a row.md` (B-LISTS-1).

### Hierarchical table insertions

- **Asks:** which loop of a hierarchical `Table` — a `ForEach` of `DisclosureTableRow`s among the roots, or a
  `ForEach` of rows beneath a branch, each with `dropDestination(for:action:)` — hears a drop between rows, and at
  what offset (`outlineinsert.swift`, `outlineinsert.out`, built with `common.swift`). The table is an
  `NSOutlineView`; the probe hands its data source a drop at the `(item, childIndex)` the outline view would
  propose, carrying a string, as `validateDrop` and then `acceptDrop`. A drop among a branch's rows goes to that
  branch's loop at the child index; one among the roots to the roots' loop. Where a branch's rows have no loop
  with a destination, the roots' loop hears it at the child index — a place among the roots unrelated to the drop —
  and where only the branches' loops have one, a drop among the roots is refused. A drop ON a row (child index -1)
  traps inside SwiftUI and is left out.
- **Ran:** macOS 15.8.1, Xcode's Swift 6.2.4, 2026-10-19.
- **Was:** `LISTS2/probe/`.
- **Cited by:** `Sources/TUITables/Views/TableOutline.swift`, `Tests/TUITablesTests/TableRowDragAndDropTests.swift`;
  `Documentation/Historical/Input, keys and gestures/Drag and drop.md` (B80).

### Picker sections

- **Asks:** how a macOS menu `Picker` draws a `Section` among its options: reads back the menu of the
  `NSPopUpButton` SwiftUI makes and prints each item's kind and title (`pickersection.swift`, `pickersection.out`,
  built with `common.swift`). Each section is wrapped in separators, its header an `NSMenuItem` section header
  over its options. A section a condition empties keeps its header between its separators, over no options,
  and the collapsed control is as wide as that header needs (`emptied`: 197 points, against 74 for its one
  option alone, `baseline`).
- **Ran:** macOS 15.8.1, Xcode's Swift 6.2.4, 2026-10-18; the emptied section 2026-10-19.
- **Was:** `LISTS/probe/`.
- **Cited by:** `Sources/TUIPickers/Views/Picker.swift`, `Sources/TUIPickers/Views/_PickerOptionsReader.swift`,
  `Tests/TUIPickersTests/PickerSectionTitleTests.swift`;
  `Documentation/SwiftUI parity/SwiftUI compatibility guide.md` (§1, Pickers).

- **Also asks** (`ideal-placed.swift`, `ideal-placed.out`): a frame with an ideal width and no maximum round a
  5-wide box, under `.fixedSize()`, as each container places it. A row (`HStack`, `HStackLayout`), a stack of one
  view, `.padding`, `.border` and a background's base pass the unspecified width on (the frame is its ideal, 10);
  a column or a `ZStack` of several, `VStackLayout`, `ZStackLayout`, a `Grid` and an overlay's layer offer it a
  width as they place it (its content's, 5). Ran 2026-10-19, macOS 15.8.1, with Xcode's `swiftc`; cited by
  `EnvironmentValues.offeredNoWidth` (`ContainerAxisEnvironment.swift`) and
  `Tests/TUIFoundationTests/FrameIdealOfferedNothingTests.swift`.

### Form rows

- **Asks:** where a `Form`, columns and grouped, puts a row beside a plain `LabeledContent` with a shorter label.
  `modified.swift` (`modified.out`) writes a modifier on a `LabeledContent` row — `.foregroundStyle`, `.disabled`,
  `.font`, `.padding`, `.frame`, `.background`, `.opacity`, `.offset`, `.help`, `.tag`, `.id`, an `HStack` around it
  — and reads where its label and value go: the label stays in the label column for every one, the modifier applying
  to the row. `rows.swift` (`rows.out`) asks the same of the bare labelled controls — `Picker` in each macOS style,
  `Slider`, `Stepper`, `DatePicker`, `ColorPicker`, `Toggle` as a checkbox and as a switch, `TextField`, `Gauge`,
  `ProgressView` — and of more modifiers: padding on a `LabeledContent`, a `Toggle`, a `Picker` and a `Button`, a
  background, help, a tag, an id, `.onAppear`, `.onChange`, `.task`, `.onTapGesture`, `.overlay`, `.border`,
  `.contextMenu`, `.labelsHidden()` and `.keyboardShortcut`. The control's extent is read off the pixels. A picker
  of any style, a slider, a stepper, a date picker, a colour picker, a switch and a text field are field rows: the
  label in the label column, the control in the value column, and in a grouped form the label leading and the
  control trailing (a slider and a segmented picker from 45% of the row). A checkbox is in the value column, its
  label after it. A leading padding on a field row widens the label column by as much; on a checkbox or a button it
  moves the control on from where it would be. A hidden label takes no part in the column. `unlabelled.swift`
  (`unlabelled.out`) asks where a row with no label goes: a `Slider(value:)`, a control or a `LabeledContent` whose
  label is an `EmptyView`, a `Picker("")`. In a columns form each is in the value column, as a `Text` written bare
  is; in a grouped form the control trails the row (a slider from 45% of it), as a labelled one's does.
  `more-modifiers.swift` (`more-modifiers.out`) writes the modifiers `rows.swift` did not try on a `LabeledContent`,
  a `Picker` and a `Button` — `.onKeyPress`, `.transition`, `.zIndex`, `.layoutPriority`, `.focusedValue`,
  `.preference`, `.onGeometryChange`, `.sheet`, `.popover`, `.alert`, `.confirmationDialog`, `.badge` — and each row
  stays in its place, in both styles. `appview.swift` (`appview.out`) writes each control — a `Picker`, a `Toggle` as
  a checkbox and as a switch, a `Slider`, a `Stepper`, a `Button`, a `LabeledContent`, a `TextField` — directly and
  as the whole body of a `struct` of the app's own, and a picker two such views deep and under a modifier: every
  one lays out exactly as written bare, label and row frames and drawn extent alike, in both styles.
  `textfield-title.swift` (`textfield-title.out`) asks what becomes of a bare `TextField`'s title and prompt, and a
  `SecureField`'s, reading the AppKit field SwiftUI made: in either style the title is the row's label (the field
  starts right of the label column; with an empty title or `.labelsHidden()` it starts further left, beside no label)
  and no longer the placeholder, which is the prompt or nothing; outside a form the placeholder is the prompt,
  else the title.
- **Ran:** macOS 15.8.1, SwiftUI 6.5.4, Xcode's Swift 6.2.4; `modified.swift` 2026-10-14, `rows.swift` 2026-10-19,
  `unlabelled.swift`, `more-modifiers.swift` and `appview.swift` 2026-10-19; `textfield-title.swift` 2026-11-17 on
  macOS 15.8.3, Xcode 26.3.
- **Was:** `PROBES-1014/labeledcontent/` (`p3-modified-rows.swift`) and `FORMS/probes/` (`p4-form-rows.swift`,
  `p5/unlabelled.swift`, `p5/modifiers2.swift`).
- **Cited by:** `Sources/TUIForms/Views/FormContentExtraction.swift`,
  `Sources/TUIForms/Views/Form.swift` (a field row's label column),
  `Sources/TUIFoundation/Views/FormRowRewrapping.swift` and the modifiers' conformances to it (in
  `LifecycleModifier.swift`, `OnChangeModifier.swift`, `GestureModifier.swift`, `KeyboardShortcutModifier.swift`,
  `ContextMenuModifier.swift`, `OverlayModifier.swift`, `FocusPathModifier.swift`, `DragAndDrop+Form.swift`,
  `TransitionModifier.swift`, the presentation modifiers and beside them), `Sources/TUIFoundation/Views/FormControlRow.swift`
  and the labelled controls' conformances (`Sources/TUIPickers/Views/Picker+Form.swift`,
  `Sources/TUINumericControls/Views/NumericControls+Form.swift`, `Sources/TUIColorPicker/Views/ColorPicker.swift`,
  `Sources/TUITextInput/Views/TextField+Form.swift`), `Tests/TUIIntegrationTests/FormModifiedRowTests.swift`,
  `Tests/TUINumericControlsIntegrationTests/FormLabelledControlTests.swift`, `Tests/TUIIntegrationTests/FormTextFieldRowTests.swift`;
  `Documentation/SwiftUI parity/SwiftUI compatibility guide.md` (Containers, `Form`);
  `Documentation/Historical/SwiftUI parity process/The semantic audit of August 2026.md` (item 8, and the verifiers' finding on labelled
  controls).

### Menu items and alert buttons

- **Asks:** what SwiftUI builds for the content of a menu — a `Picker` in each style, with a `Section` or a
  `Divider` among its options, disabled, unlabelled or matching nothing; a `Menu` nested two deep, empty,
  disabled, under `.menuStyle(.button)`, with a primary action, under `.help` or `.keyboardShortcut` — read back
  from the main menu's `NSMenu` items of a `CommandMenu` (`menus.swift` built with `-D CASE_pickers`,
  `pickers.out`); and which modifiers written on an alert's buttons the `NSAlert` it presents keeps — `.disabled`,
  a key equivalent, `.defaultAction`, `.cancelAction`, `.help`, `.tint`, `.foregroundStyle`, a role — read back
  from the alert panel's `NSButton`s (`-D CASE_alert`, `alert.out`; `-D CASE_dialog` for a
  `confirmationDialog`, `dialog.out`). The usage is at the top of `menus.swift`. And where an `.inline` picker's
  separators fall in a menu — first, last, beside a `Divider`, a `Section` or another inline picker — read back the
  same way (`inline.swift`, `inline.out`); and which separators AppKit DRAWS, from the height of the menu window of
  plain `NSMenu`s popped up with leading, trailing and doubled separators (`shown.swift`, `shown.out`).
- **Answers:** a `Picker` of the menu, segmented or palette style is a submenu titled by its label, its options
  items with the selected one checked (a palette's submenu AppKit draws inline, as one row: `Control groups in
  menus`); an `.inline` one is its label as a section header over its options,
  between separators; a nested `Menu` is a submenu whatever its style, and a disabled one is a submenu of
  disabled items. An alert keeps `.disabled` and the key equivalent (`.defaultAction` is Return, `.cancelAction`
  Escape) and shows none of `.help`, `.tint` and `.foregroundStyle`. SwiftUI builds an `.inline` picker as it
  builds a `Section` — a separator either side of a section-header item, wherever it stands, so a menu's items
  can begin, end or double up on separators — and AppKit draws none of those: no separator at the top or bottom
  and never two in a row (`- A B` and `A - - B` draw as tall as `A B` and `A - B`).
- **Ran:** macOS 15.8, 2026-10-19, with Xcode's `swiftc`; the window the alert is presented on is made by the
  probe, since a `WindowGroup` opened none in that session.
- **Was:** `MENUS/probe/`.
- **Cited by:** `Sources/TUIPresentation/Views/AlertActions.swift`,
  `Sources/TUIFoundation/Rendering/MenuSubmenus.swift`, `Sources/TUIMenus/Views/_MenuPopupCore.swift`,
  `Sources/TUIPickers/Views/Picker.swift`, `Sources/TUIPickers/Views/PickerMenuRows.swift`,
  `Sources/TUIFoundation/Rendering/MenuSections.swift`;
  `Tests/TUIPresentationTests/AlertButtonModifierTests.swift`, `Tests/TUIMenusTests/MenuSubmenuTests.swift`,
  `Tests/TUIIntegrationTests/PickerInMenuTests.swift`, `Tests/TUIIntegrationTests/MenuBarSubmenuTests.swift`;
  `Documentation/SwiftUI parity/SwiftUI compatibility guide.md` (§1, Controls; Presentation),
  `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md` (W15, W16),
  `Documentation/Historical/Menus, toolbars and chrome/Pop-up menus - submenus, type select and an alert's buttons.md`.

### Control groups in menus

- **Asks:** how SwiftUI draws a `ControlGroup` in a menu, in each style (the default, `.automatic`, `.navigation`,
  `.palette`, `.compactMenu`, `.menu`), with and without a label, with buttons that have icons and buttons that do
  not, empty, and beside a `.palette` `Picker` — in a menu bar's menu (a `CommandMenu`) and in a pop-up `Menu` in a
  window. It reads the `NSMenu` items SwiftUI made (their titles, images and on state, and a palette submenu's
  selection mode and selected items), then pops each menu up and, while it tracks, reads the rows its menu window
  drew: each row's height, its view's class, its text, and the palette cells side by side in it — each cell's views,
  the images in them, and its pixels drawn off screen with `cacheDisplay(in:to:)`: the share that has ink, and that
  ink's mean colour (`groups.swift`, `groups.out`). No click and no screen capture: the pop-up `Menu`'s button is
  sent `performClick`. Added later: an unlabelled group of every style, of image-only buttons, of buttons with an
  icon and a title, of `.iconOnly` ones, of a mix, of three, of a button and a toggle, and of a button whose label is
  two `Text`s; and `.palette` pickers with the second option selected, with icons, and under
  `.paletteSelectionEffect(.custom)` and `.symbolVariant(.fill)`.
- **Answers:** the same in both hosts. A `.palette` group is a submenu item whose submenu has the palette
  presentation style, which AppKit draws inline: one row, 31 points tall, a cell per button side by side, and no
  text, so neither the group's label nor a button's title is drawn as text. Every other style, the default
  included, is a submenu item titled by the group's label, as `.menu` is. An empty group is a submenu item with no
  items.
  - **An unlabelled group's title:** in the default style and `.automatic`, its controls' titles joined by " / "
    (`U1 / U2`, `Z1 / Z2 / Z3`). A control's title is the first text of its label (`S1` of `Text("S1"); Text("S2")`),
    a toggle's included (`T1 / T2`); a button whose label is an image alone adds nothing (`Y1` of `Y1` and an image),
    a `Label` with an icon adds its title (`W1 / W2`), and one drawn `.iconOnly` adds nothing — its item's title is
    empty too. With no titles at all, the submenu's title is empty. In `.navigation`, `.compactMenu` and `.menu`, an
    unlabelled group's submenu has an empty title whatever its controls.
  - **A `.palette` `Picker`** is drawn as the palette group is, inline, with no title. Its submenu's selection mode
    is `.automatic`, its `selectedItems` the selected option, whose item is on. The selected cell is marked in the
    accent (the mean ink `0.00 0.57 1.00`, macOS's blue): a cell with an icon draws it in the accent, the others in
    the label colour; a cell with no icon draws a checkmark (`NSMenuCheckmark`) in the accent where it is selected
    and nothing where it is not. `.symbolVariant(.fill)` draws the selected icon filled (more ink), in the accent.
    `.custom` drops the checkmark of a cell with no icon, so a text-only palette shows no selection, while AppKit
    still tints a selected icon.
  - `pickers.out` in `Menu items and alert buttons`, which reads only the items, records a `.palette` picker as a
    submenu: so are its items, but AppKit draws that submenu inline.
- **TUI:** a `.palette` group's or picker's cells draw their labels' text where they have no icon, where macOS
  draws none; a palette picker's selected cell is drawn in the accent, with no checkmark, and `.custom` marks none.
- **Ran:** macOS 15.8.3, 2026-12-12, with Xcode 26.3's `swiftc` against the macOS 26.2 SDK.
- **Cited by:** `Sources/TUIMenus/Views/ControlGroup.swift`, `Sources/TUIFoundation/Rendering/MenuPaletteRow.swift`,
  `Sources/TUIFoundation/Rendering/MenuItemTitles.swift`, `Sources/TUIPickers/Views/PickerMenuRows.swift`,
  `Sources/TUIPickers/Views/Picker.swift`; `Tests/TUIMenusTests/ControlGroupInMenuTests.swift`,
  `Tests/TUIIntegrationTests/PickerInMenuTests.swift`;
  `Documentation/SwiftUI parity/SwiftUI compatibility guide.md` (Containers, `ControlGroup`; menus).

### Blend modes

- **Asks:** what `View.blendMode(_:)` does to each pixel for every mode: over an opaque backdrop, beside the source
  where it does not reach, with the source at half opacity, and over nothing; which space the formulas work in
  (encoded sRGB or linear light); and what the Porter-Duff modes leave where the source is and where it is not
  (`blendmodes.swift`, `blendmodes.out`). Renders with `ImageRenderer` at scale 1 and reads the pixels back in
  sRGB.
- **Answers:** one line per mode in `blendmodes.out`; what TUI takes from them (the formulas work on the
  encoded sRGB values, macOS's soft light, where alpha comes in) is worked through in the EFFECTS decisions. Over
  nothing every mode but the Porter-Duff ones draws the source unchanged; source atop and destination out draw
  nothing there, and destination over leaves the backdrop wherever there is one.
- **Ran:** macOS 15.8, the macOS 26.2 SDK, 2026-10-19.
- **Asks too (H-67):** what a mode blends against where what is behind it is not one opaque view
  (`blendbackdrops.swift`, `blendbackdrops.out`): `Color.yellow.blendMode(.multiply)` over `Color.blue.opacity(0.5)`
  over a page, and content blended over its own `.background(Color.yellow)`, text and a fill.
- **Answers:** a mode blends against everything composited behind it. Over a white page the yellow (255, 204, 0)
  draws (128, 151, 0), multiply(yellow, the blue at ½ over the page (128, 189, 255)), not multiply(yellow, opaque
  blue) = (0, 98, 0); over a black page (0, 49, 0), the same rule. Inside `.background`, the content multiplies
  into the fill behind it: cyan letters (85, 190, 240) on yellow draw (85, 152, 0), multiply(cyan, yellow), and a
  cyan fill the same. The `.background`'s own fill is not blended: over an opaque blue it stays (255, 204, 0)
  beside and around the content, and the content still draws (85, 152, 0) against it.
- **Ran:** macOS 15.8.3, the macOS 26.2 SDK, Xcode's Swift 6.2.4, 2026-11-23.
- **Cited by:** `Sources/TUICore/Rendering/BlendMode.swift`,
  `Sources/TUIFoundation/Styling/Color+BlendMode.swift`,
  `Sources/TUIFoundation/Rendering/FrameBuffer+ClaimsUnderALayer.swift`; `Tests/TUIFoundationTests/BlendModeTests.swift`,
  `Tests/TUIListsIntegrationTests/BlendInsideAPainterTests.swift`;
  `Documentation/Colour and styling/Opacity as composition.md`,
  `Documentation/Historical/Shapes, effects and animation/Pixel effects - transforms, masks, drawingGroup, blend modes and meshes.md`.

### Search field clear button

- **Asks:** what a macOS search field shows at its trailing end while it is empty and while it holds text, and
  what its cancel button's action and Escape (`cancelOperation`) do to the text (`searchclear.swift`,
  `searchclear.out`). SwiftUI's `.searchable` on macOS is an `NSSearchField` in the toolbar, so the field is made
  directly, rendered with `cacheDisplay(in:to:)` to two PNGs, and the PNGs read by eye.
- **Answers:** empty, the field shows the magnifier and the prompt and nothing at its trailing end; with text, a
  filled grey ⓧ there. Its action and Escape both empty the field.
- **Ran:** macOS 15.8.1, Xcode's `swiftc`, 2026-10-19.
- **Cited by:** `Sources/TUISearch/Modifiers/SearchableModifier.swift`,
  `Tests/TUISearchTests/SearchableTests.swift`; `Documentation/SwiftUI parity/SwiftUI compatibility guide.md`
  (the clear button row), `Documentation/Terminals/Terminal compatibility survey.md` ("The search field's ✕").

### Vertical TextField keys, caret and size (wave 6b)

- **Asks:** what a `TextField(axis: .vertical)` does with each newline-ish key (`keys.swift`); how the caret moves:
  Up and Down across hard and soft lines and off either end, Ctrl-A, E, K, P and N, Home and End, in typed-in
  multi-line text (`nav.swift`); on which of two wrapped rows the insertion point is drawn at the wrap, and what
  the field editor's `selectionAffinity` says, after a click-like set, an arrow key, typing and End
  (`affinity.swift`); and how the field is sized: its growth with wrapped text, under each `lineLimit` form, and
  with a long prompt (`size.swift`). Each puts the field in an `NSWindow` and sends key events through its key path.
- **Also:** `affinity-motions.swift` (`affinity-motions.out`): the lean the field editor gives an insertion point
  at a wrap after the motions `affinity.swift` did not try — Backspace and Forward Delete (from either lean), Down
  and Up, ⌘← and ⌘→, Ctrl-A and Ctrl-E, an arrow, a word move (D4X-FULLER, 2026-10-27).
- **Files:** `keys.swift`, `nav.swift`, `affinity.swift`, `size.swift`, `affinity-motions.swift`. Only
  `affinity-motions.out` was kept: the other results are in the citing documents.
- **Ran:** macOS 15.8, the macOS 26.2 SDK, 2026-10-03; `affinity-motions.swift` 2026-10-27.
- **Was:** `w06b/probe/`.
- **Cited by:** wave 6b's entries in `Documentation/Historical/` (found by id through its `Index of decision ids.md`);
  `Documentation/Historical/SwiftUI parity process/Design studies/Text selection and editing design study, A13, A42 and A43 (2026-10-04).md`.

### Table questions, compile and runtime (wave 8a)

- **Asks:** compile-only questions about SwiftUI's `Table` surface, checked with `swiftc -typecheck`: which
  initialiser a key-path column picks, whether a key path's root is inferred inside a `Group` of columns, and the
  corpus's row and customization shapes (`compile1.swift` to `compile4.swift`); and, run against the macOS SDK, what
  a `Table` does at run time (`run1.swift`), where a column's alignment puts a short cell (`run2.swift`) and what
  each `TableStyle` draws: the `NSTableView` style, grid lines, stripes, the scroll view's border (`run3.swift`).
  `common.swift` hosts a view offscreen for the three `run` programs.
- **Also:** `never_sort.swift` and `linuxcheck/` (whether `Never` is a `SortComparator`, and whether
  `Locale.NumberingSystem` and `SortDescriptor` are there on Linux), `dbgtype/` (a fix attempt for a column and a
  row protocol that both refine one base: each redeclares its associated type with a default, and a user type
  relies on the default), and `tk_group.swift`, the TUI side of `compile2.swift`. These ask the compiler, not
  SwiftUI.
- **Ran:** macOS 15.8, the macOS 26.2 SDK, 2026-10-03.
- **Was:** `w08a/probe/`.
- **Cited by:** wave 8a's entries in `Documentation/Historical/` (found by id through its `Index of decision ids.md`).

### Tab badges, sections and customization (wave 8b)

- **Asks:** what a SwiftUI `TabView` draws in each style, with a section, a badge and a search-role tab
  (`tabs.swift`); what a tab's content reads for `\.tabBarPlacement` and `\.isTabBarShowingSections` under each style
  (`tabenv.swift`); `defaultVisibility(_:for:)` for each placement under each style, and a `TabViewCustomization`
  that hides a tab from the sidebar (`custom.swift`); `Section(isExpanded:)` in a `List` per list style, expanded
  and collapsed (`sections.swift`); and how a `List` row's badge draws under each `BadgeProminence`, in a plain list
  and in the sidebar style (`badge.swift`, `badge_sidebar.swift`).
- **Files:** the six `.swift` files. They write PNGs of what they drew to `NSTemporaryDirectory()`; the PNGs are not
  kept here.
- **Ran:** macOS 15.8, the macOS 26.2 SDK, 2026-10-03 and 2026-10-04. macOS 26 API could not be probed.
- **Was:** `w08b/probe/`.
- **Cited by:** wave 8b's entries in `Documentation/Historical/` (found by id through its `Index of decision ids.md`).

### Scroll geometry, margins and the wheel (wave 10)

- **Asks:** with `contentMargins` of every kind: where a `ScrollView`'s content insets land and how nested margins
  compose (`marg.swift`), where the first row of a `List`, a `Form` and a `Table` sits (`list.swift`, `form.swift`),
  what `containerRelativeFrame` fills (`crf.swift`), and where a `TextEditor`'s first ink is, against
  `safeAreaPadding` (`te.swift`); what `onScrollGeometryChange`, `onScrollPhaseChange` and `ScrollPosition`
  report across a `scrollTo` and an animated one (`geo.swift`); which rows `onScrollVisibilityChange` and
  `onScrollTargetVisibilityChange` call visible (`vis.swift`); and what a wheel event does to the scroll phase
  (`wheel.swift`). `ah.swift` is compiler-only: whether a `Hashable & Sendable` metatype survives a cast through
  `AnyHashable`.
- **Files:** the ten `.swift` files; `common.swift` is the offscreen host.
- **Ran:** macOS 15, 2026-10-03.
- **Was:** `w10/probe/`.
- **Cited by:** wave 10's entries in `Documentation/Historical/` (found by id through its `Index of decision ids.md`).

### Disabled picker options

- **Asks:** what makes an option of a macOS `Picker` one that cannot be chosen (`options.swift`, `options.out`):
  reads back the enabled state of the `NSPopUpButton`'s, the `NSSegmentedControl`'s and the radio buttons' items.
  `.selectionDisabled()` does, in every style, written before or after `.tag(_:)`; of two, the inner one wins; on a
  `Group` it reaches each member; an option selected already stays selected. `.disabled(true)` on an option does
  nothing.
- **Ran:** macOS 15.8, 2026-12-23.
- **Cited by:** `Sources/TUIFoundation/Views/SelectionDisabling.swift`,
  `Tests/TUIListsIntegrationTests/PickerDisabledOptionsTests.swift`.

### Live text formats read back (wave 11a)

- **Asks:** what SwiftUI shows for its live and formatted texts. `ax.swift` and `ax2.swift` read a hosted `Text`
  through the accessibility tree; `ocr.swift` and `ocr2.swift` render it and run OCR on the picture, because the
  tree is empty without an assistive client; `pause.swift` is `Text(timerInterval:pauseTime:countsDown:)` with the
  pause before, inside and after the interval; `variant.swift` and `variant2.swift` ask whether
  `.textVariant(.sizeDependent)` changes a text short of room, and the ladder of readings each live text passes
  through as the width falls. `fmt.swift` and `fmt2.swift` format fixed dates and durations in `en_US` through the
  `SystemFormatStyle` family; `foundation_cmp.swift` does the same with Foundation's own formatters, the
  candidates for reproducing them; `ranges.swift` asks which bound a discrete format moves for a `Range<Date>`
  input, what a `Duration.TimeFormatStyle`'s discrete boundaries are, and whether `FoundationEssentials` imports.
  `precision.swift` asks what `maxPrecision` does to a timer and a stopwatch: it picks how many digits show (two to
  33 ms, one to 100 ms, none to a second, units past it), and the reading steps by the last of them.
- **Files:** the `.swift` files and the results they printed, `*_results_macos15.txt`, `precision_macos15.txt` and
  `foundation_cmp_macos15.txt`, each named for its program; `anchored_vs_reference_macos15.txt`, a table of
  anchored relative-date readings, has no program of its own here.
- **Ran:** macOS 15, 2026-10-03; `precision.swift` macOS 15.8, 2026-12-23. A pass on macOS 26 is owed.
- **Was:** `w11a/probe/`.
- **Cited by:** wave 11a's entries in `Documentation/Historical/` (found by id through its `Index of decision ids.md`).

### Foundation shims and a text snapshot (wave 17)

- **Asks:** `p.swift`, for the refusal review: whether a modifier changes a hosted view's size or its pixels,
  compared with the same view without it (`submitLabel`, `font.leading`, `symbolRenderingMode`, `controlSize`,
  `textScale`, `imageScale`, `scenePadding`, `fontDesign`, `contentShape`, `sensoryFeedback`, `allowsTightening`);
  and `lx.swift` to `lx5.swift`, small Foundation programs (`AttributedString` with Markdown and links, `CGAffineTransform`,
  `FileWrapper`, `NumberFormatter.getObjectValue`, `ReferenceConvertible`) built for the static Linux SDK to see
  which of them compile there.
- **Ran:** `p.swift` on macOS 15.8, 2026-10-03; `lx*.swift` with Swift 6.3.3's static Linux SDK.
- **Was:** `w17/probe/`.
- **Cited by:** `Documentation/Historical/SwiftUI parity process/The refusals re-examined (wave 17).md`.

### Spring loading (lane 17d)

- **Asks:** what SwiftUI does when a drag hovers over a spring-loading target: where spring loading is offered, with
  which options, and what activating does (`spring.swift`, `spring6.swift`, and the same question driven with a
  fake `NSDraggingInfo` in `spring2.swift`, `spring5.swift`); and the same for a `TabView`, with the window on
  screen (`spring3.swift`, `spring4.swift`). Each has its `.out`. And whether a `ColorPicker`'s colour well
  spring-loads under each behavior, the same fake drag scanned over it (`spring7.swift`, `spring7.out`): it does
  not, under any, and its `NSColorWell` is no `NSSpringLoadingDestination` (owner ruling B82).
- **Ran:** macOS 15.8, the macOS 26.2 SDK, 2026-10-04; `spring7.swift` macOS 15.8.1, 2026-10-24. The drag-session
  family is macOS 26's and is from its doc comments.
- **Was:** `w17d/probe/`.
- **Cited by:** lane 17d's entries,
  B82 in `Documentation/Historical/` (found by id through its `Index of decision ids.md`); `Sources/TUIColorPicker/Views/ColorPicker.swift`.

### Gestures (lane 17g)

- **Asks:** what SwiftUI's gestures do with synthesised `NSEvent`s sent into a window: the arbitration between a
  parent's gesture and a child's (`arb.swift`, `arb2.swift`), the thresholds of a tap, a double tap, a long press
  and a drag: the double-tap window, how long a tap may be held, how far it may travel, a release outside the view
  (`taps2.swift`), a tap with modifiers, a long press with and without a tap beside it, its pressing callback and
  maximum distance, and a gesture cancelled by a parent's high-priority drag (`taps3.swift`), and a drag's values
  and their timing (`timing.swift`). `common.swift` is the window harness. `combo.out`, `drag.out`, `lp.out` and
  `taps.out` are results whose programs are not kept.
- **Ran:** macOS 15.8, the macOS 26.2 SDK, 2026-10-04.
- **Was:** `w17g/probe/`.
- **Cited by:** lane 17g's entries in `Documentation/Historical/` (found by id through its `Index of decision ids.md`),
  `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md`.

### Mesh gradient fits (lane 17m)

- **Asks:** what pixels SwiftUI's `MeshGradient` draws, and which model of its geometry and its smooth and
  perceptual colour rules fits them. `mesh.swift`, `mesh2.swift` and `mesh3.swift` render one mesh per case through
  `ImageRenderer` at scale 1 and write the RGBA bytes to a directory (`./mesh OUTDIR`); `anim.swift` asks whether a
  mesh animates inside `withAnimation`. The Python files read those dumps and fit models to them: `model.py` the
  geometry, `bezier_check.py` the explicit Bézier points, `fit.py` a bicubic patch fitted to the coordinates the
  colours encode, `tanfit.py` the vertex tangents, `colour.py`, `colour2.py`, `colour3.py`, `row1d.py`, `cs1d.py`,
  `hue1d.py`, `lms.py` and `lms_rows.py` the colour rule,
  `errmap.py` a model's error per block, `pins.py` the pixels the tests pin, `px.py` a reader for a dump.
- **Not kept:** the `.rgba` dumps (several MB). Run `mesh.swift`, `mesh2.swift` and `mesh3.swift` to make them
  again; the scripts name the cases.
- **Ran:** macOS 15.8, the macOS 26.2 SDK, 2026-10-04.
- **Was:** `w17m/probe/`.
- **Cited by:** lane 17m's entry in `Documentation/Historical/` (found by id through its `Index of decision ids.md`),
  `Tests/TUIFoundationTests/MeshGradientTests.swift`.

### Coordinate spaces and scroll visibility (D5G)

- **Asks:** where a view in a scroll view reports itself in each coordinate space, and what the scroll view's
  offset does to it (`m3.swift`, `m3b.swift`: a reader's frame and bounds in `.scrollView`, a named space and `.global`, with a
  `ScrollPosition(y: 40)` against the scroll view scrolled by AppKit);
  which scroll view `.scrollView` picks when a horizontal one sits in a vertical one (`m4.swift`); the phases each
  row's `scrollTransition` closure is called with (`st.swift`); and `onScrollVisibilityChange` at several thresholds, for views inside and
  outside the scroll view (`vis.swift` to `vis6.swift`, each later one refining the case of the one before).
  `st2.swift` tried to find the default threshold from a picture of the faded band, and did not agree with
  itself, so the default is taken as `.visible`.
- **Files:** the `.swift` files and their `.out` where one was kept (`m3`, `m3b`, `m4`, `st`, `st2`, `vis`, `vis2`,
  `vis3`).
- **Ran:** macOS 15, 2026-10-05.
- **Was:** `D5G/probe/`.
- **Cited by:** `Documentation/Historical/Layout and geometry/README.md`;
  `Documentation/Historical/Layout and geometry/Where a view is - coordinate spaces, geometry readers and scroll visibility.md`.

### Scroll position, margins and disabled scrolling (DECB)

- **Asks:** which anchor wins when a transaction's `scrollTargetAnchor` and a call's own disagree (`anchor/`);
  what SwiftUI does under `Transaction.scrollContentOffsetAdjustmentBehavior = .disabled` (`disabled/`); where an
  `NSScroller` goes under `contentMargins`, by placement, for overlay and legacy scrollers (`margins/`); and what
  velocity is in a `ScrollPhaseChangeContext` at each change that can be made to happen offscreen (`phase/`). Each
  folder holds its `.swift` and its `.out`.
- **Also:** the lane's reading of how AppKit mirrors a key equivalent under a right-to-left layout (decisions B8):
  `mirror.swift` (`mirror.out`) lists the characters AppKit's private mirroring candidates cover and what each
  becomes, and `findsel.swift`, `findsel2.swift`, `imgs.swift` and `ksc.swift` (`ksc.out`) search the Objective-C
  runtime for the selectors that do it. They call private AppKit and TextInput selectors, which is why they are
  here and not in TUI.
- **Ran:** macOS 15.8, 2026-10-12.
- **Was:** `DECB/probe/`.
- **Cited by:** `Documentation/Historical/` (found by id through its `Index of decision ids.md`),
  `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md`.

### Shape paths (W1)

- **Asks:** SwiftUI's own descriptions of the paths its `Path` builders and shapes make (`paths.swift`: a
  triangle, arcs drawn both ways, relative and tangent, a rectangle, an ellipse, rounded rectangles circular,
  continuous, uneven and with too large a radius, the built-in shapes, trimmed paths, insets, offset, rotation and
  scale, each with its bounding box), and how its rounded rectangle clamps a corner size larger than the rectangle
  (`clamp.swift`). `iso/` (`iso.swift` to `iso4.swift`) and `onlytui/` are isolation experiments on a
  stand-in `Shape` and `View` protocol pair, and on TUI alone; they say nothing about SwiftUI's behaviour.
- **Also:** `review/` is the lane's review round: `desc.swift`, `addarc.swift` and `cap.swift` (SwiftUI's
  descriptions of the arcs the review's fixes pin, of `addArc` past a turn and of a relative arc's segmentation
  near the cap, where it stops adding quarter turns), `arcs.swift` (how CoreGraphics and SwiftUI build arcs of
  non-finite or huge angles, and how CoreGraphics dashes an odd-length or a very fine pattern) and
  `dashfine.swift` (where CoreGraphics stops drawing a pattern as dashes and draws the line whole, and what a very
  long dashed line costs).
- **Ran:** macOS 15.8, 2026-10-18.
- **Was:** `W1/probe/` and `W1/probe2/`.
- **Cited by:** `Documentation/Historical/Shapes, effects and animation/Shapes.md`;
  `Sources/TUIFoundation/Shapes/Path+Builders.swift`, `Sources/TUIFoundation/Rendering/ShapeStroker.swift`;
  `Tests/TUIFoundationTests/PathTests.swift`, `Tests/TUIFoundationTests/ShapeTests.swift`.

### Insertion and removal (FB16)

- **Asks:** whether SwiftUI moves a view's siblings when the view is inserted or removed with a transition that
  does not move it (opacity, scale, identity). `FB16Probe.swift` builds five columns (`opacity`, `scale`,
  `move top`, `identity`, `push`), each inserting its middle row with one transition under an 8 s linear
  animation, on a loop (shown 10 s, hidden 10 s); `samples.txt` is the Core
  Animation presentation frames every 0.5 s, per column and per phase (`insert` and `remove` lines).
- **Ran:** macOS 15.8, 2026-10-17.
- **Was:** `plan/fb16/`.
- **Cited by:** `Documentation/Historical/Shapes, effects and animation/Inserting and removing views - transitions and the default fade.md`,
  `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md`; `Sources/TUIEffects/Animation/TransitionModifier.swift`,
  `Sources/TUIFoundation/Views/StackGlide.swift`, `Sources/TUIView/Animation/ChildGlide.swift`,
  `Sources/TUIView/Animation/PlacementStore.swift`; `Tests/ExampleTests/AnimationPageShowHideTests.swift`,
  `Tests/TUIEffectsTests/DefaultTransitionTests.swift`, `Tests/TUIEffectsTests/StackGlideTests.swift`,
  `Tests/TUIEffectsTests/TransitionTests.swift`.

### Small parity items (PARITYMISC)

- **Asks:** whether SwiftUI parses Markdown in a `Tab` title, a `TableColumn` header and a `TextField` title
  (`b87/`: `probe.swift` reads the AppKit views a hosted view makes; `tabs.swift` to `tabs4.swift` dump the view
  tree of a `TabView` with a Markdown tab title; the renders they also made are not kept); how a `Text` key is looked up under `\.locale`, with `en`, `de`
  and `fr` tables and without a table for `pt` or `ja` (`locale/probe.swift`; it needs a bundle, so build it as
  `Probe.app/Contents/MacOS/probe` with `Info.plist` and `Resources/` beside it); what a `Binding<AnyHashable>`
  made from a `Binding<Int>` does on a read, and on a write of an `Int`, an `Int8` and a `String`
  (`binding_anyhashable.swift`);
  whether `.scrollIndicators(_:axes:)` shows the AppKit scrollers (`shows_indicators.swift`); and the number of
  `NSTextContentType` cases (`tct.swift`). `entry_probe.swift` (SwiftUI's `@Entry`) and `entry_diag.swift` (TUI's
  macro's diagnostics) check the `@Entry` macro on both sides. `locale-scripts/probe.swift` (H-54) asks whether
  `\.locale` picks a script's and a region's table (`zh-Hans`, `zh-Hant`, `pt`, `pt-BR`, `pt-PT`), and whether
  `Text` of a `LocalizedStringResource` follows `\.locale` and draws Markdown; `run.sh` builds its bundle and runs
  it, and `probe.out` is what it printed.
- **Ran:** macOS 15, 2026-10-18; `locale-scripts/` on macOS 15.8.3, 2026-11-23.
- **Was:** `PARITYMISC/probes/`.
- **Cited by:** `Documentation/Historical/Text, editing and the clipboard/Text fields and the wrapping editor.md`,
  `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md`, `Documentation/Historical/Localization/Script,
  region and the C locale.md`, `LocalizationExtensions.swift`, `LocaleEnvironment.swift`, `LanguageTag.swift`.

### Undo and the pointer leaving (INPUT)

- **Asks:** whether `NSTextView` coalesces a run of typing into one undo step, and what ends the run: a pause, a
  caret move, a deletion (`undo.swift`); what ends it beyond those: the first responder moving to another text view
  that shares the window's undo manager and back, an unrelated undo registered on that manager mid-run,
  Option-Return and Ctrl-O (`undo2.swift`); and whether an undo group's user info names the newest step, so that a
  text control can ask whether its run's step is still the newest (`undo3.swift`).
- **Also:** `pointer_leave_probe.py` is not a SwiftUI probe: a PTY check of the Example app for the pointer
  leaving a help view, written for BUGS13-POINTER-LEAVE.
- **Ran:** macOS 15.8, 2026-10-18.
- **Was:** `INPUT/probes/` (the three programs were `undo/main.swift`, `undo2/main.swift` and `undo3/main.swift`).
- **Cited by:** `Documentation/Historical/Input, keys and gestures/The kitty keyboard protocol and modified keys.md`;
  `Sources/TUIFoundation/Focus/TextUndoBridge.swift`, `Sources/TUITextInput/Focus/TextUndoHistory.swift`;
  `Tests/TUITextInputTests/TextUndoCoalescingTests.swift`.

### Markdown attribute syntax

- **Asks:** what Foundation's Markdown parser does with Apple's `^[text](attributes)` when the attributes do not
  parse, and how it finds the `)` that ends them: forty-odd cases parsed with `.inlineOnlyPreservingWhitespace`,
  each one's characters printed (B86's open item).
- **Files:** `attrs.swift`, `attrs.out`.
- **Ran:** macOS 15.8, Xcode's Swift 6.2.4, 2026-10-27.
- **Cited by:** `Sources/TUIStrings/Rendering/InlineMarkdownParser.swift`;
  `Documentation/Historical/Text, editing and the clipboard/Links, Markdown and attributed text.md`.

### Picker pop-up highlight

- **Asks:** which item a `.menu`-style `Picker`'s pop-up highlights when the pointer opens it: the current value, or
  none, as a pointer-opened `Menu` does in TUI (PICKER-POINTER-OPEN). It clicks the `NSPopUpButton` SwiftUI made
  (`performClick`) and reads the menu's highlighted item from inside its tracking loop.
- **Files:** `popup.swift`, `popup.out`: the current value ("Banana") is highlighted.
- **Ran:** macOS 15.8, Xcode's Swift 6.2.4, 2026-10-27.
- **Cited by:** `Documentation/Historical/Menus, toolbars and chrome/Pop-up menus - submenus, type select and an alert's buttons.md`.

### The menu bar (O13)

- **Asks:** what SwiftUI puts in the main menu for a few `.commands` shapes: the order of the menus, how a
  `CommandGroup`'s three positions compose, what `commandsRemoved()` and `commandsReplaced` take away, what the
  standard command sets add. It builds a SwiftUI app per case and reads the main menu back: `menus.swift`, with
  `run.sh <case>` (cases `base`, `two`, `removed`, `removedInner`, `replaced`, `order`, `keys`). The probe could not
  make its window key on the development Mac, and with no key window the main menu took the key, so how a command's
  key equivalent is routed is unmeasured. Cases `toolbarId` and `toolbarIdStd` host a page with a customizable
  toolbar (`toolbar(id:)`) in a window of the probe's own and read the View menu without and with `ToolbarCommands`
  (`toolbarId.out`, `toolbarIdStd.out`): without, it holds no Customize Toolbar…; with, Show Toolbar and Customize Toolbar… (disabled, the
  window not being key).
- **Ran:** macOS 15.8, 2026-10-18; the toolbar cases on macOS 15.8.1, 2026-10-29.
- **Was:** `O13/probe/`.
- **Cited by:** `Documentation/Historical/Menus, toolbars and chrome/The menu bar.md`,
  `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md`,
  `Documentation/SwiftUI parity/SwiftUI compatibility guide.md`; `Sources/TUIApp/App/SceneCommandsDeclaration.swift`,
  `Sources/TUICommands/Commands/CommandGroup.swift`, `Sources/TUICommands/Commands/CommandGroupPlacement.swift`,
  `Sources/TUICommands/Commands/CommandMenu.swift`, `Sources/TUICommands/Commands/CommandsCollector.swift`,
  `Sources/TUICommands/MenuBar/SceneOwnCommands.swift`, `Sources/TUICommands/Scene+Commands.swift`,
  `Sources/TUIFoundation/Views/KeyboardShortcutRegistry.swift`;
  `Tests/TUICommandsTests/CommandsCollectionTests.swift`.

### Disabled between queued events

- **Asks:** whether a `.disabled` written by one activation applies before a second activation already queued
  behind it (`queued.swift`). Each case posts all its `NSEvent`s from one main-queue job and lets `NSApp.run()`
  deliver them: a `Button` clicked (plain and bordered), Space on a focused one, a default action's Return, a
  `.keyboardShortcut`, an `onTapGesture`, a checkbox `Toggle`, a `Link`, a field's `onSubmit` and a character typed
  into a field, with the write made at once or first thing in a `Task`. Each runs with no `.disabled`, which runs
  the action twice, so one is not a lost event; with it, which runs it once in every case; and with it and 0.3 s
  between the presses. `PROBE_ONSCREEN=1` puts the window on the screen, with the same counts. `menu.swift` asks the
  same of a `CommandMenu` item's key equivalent, and is **inconclusive**: its `.disabled` did not take effect at all
  in the probe, even with half a second between the presses.
- **Ran:** macOS 15.8.1, the macOS 26.2 SDK, 2026-10-31.
- **Cited by:** `Sources/TUIApp/App/ActivationHold.swift`, `Tools/Smoke/activation_batch_smoke.py`,
  `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md`.

### Dropped members (RC5)

- **Asks:** what SwiftUI shows of content that is not what its container sorts its members by: a `Picker`'s
  members with no tag, a tag of another type than the selection, a `nil` tag under an optional selection, a
  `Toggle` and a `Button`, read back from a `CommandMenu`'s `NSMenu` items (`dropped.swift` built with
  `-D CASE_pickers`, `pickers.out`); and an alert's actions that are not buttons — a `TextField`, a
  `SecureField`, a `Text`, a `Toggle`, an `Image`, and a button and a text field each inside a view of the app's
  own — read back from the alert panel's AppKit views (`-D CASE_alert`, `alert.out`).
- **Answers:** every picker member is an item of the menu, enabled, tagged or not and whatever its tag's type.
  An alert shows its text fields and secure fields (the one inside a view of the app's own too), and a toggle as
  a button titled by its label; it leaves out a `Text` and an `Image`.
- **Ran:** macOS 15.8.1, Xcode's `swiftc`, the macOS 26.2 SDK, 2026-10-24.
- **Cited by:** `Sources/TUIFoundation/Views/DroppedMembers.swift`,
  `Sources/TUIPickers/Views/_PickerOptionsReader.swift`, `Sources/TUIPresentation/Views/AlertActions.swift`;
  `Documentation/Historical/SwiftUI parity process/The semantic audit of August 2026.md` (root cause 5).

### NavigationLink as a list row

- **Asks:** what a `NavigationLink` does as a row of a `List`, with and without a selection, in a
  `NavigationSplitView` and in a `NavigationStack`: the selection and the path after Down, Return, Space and a click,
  for a value of the selection's type whose element `id` is another type, a multiple selection, an explicit `.tag`, a
  value of another type, a link inside an `HStack`, a link to a view, a `nil` value and a modifier on the link
  (`links.swift`, `links.out`). A `@main` program, built alone with `-parse-as-library`. Keys and clicks are synthetic
  `NSEvent`s sent to a table made first responder.
- **Answers:** in a selecting list, the link's value is the row's selection value whatever the element's `id` is, and
  a `.tag` outranks it. It is read through a modifier and not through an `HStack`. A row with neither a usable link
  value, a tag nor an `id` of the selection's type selects nothing. In a split view, selecting pushes nothing. In a
  stack, the row's link is followed as it is selected, whatever the selection, and in a list with no selection too.
  A sidebar with no selection shows the link's destination in the detail. So a row is reached through the list, with
  no Tab to the link first. On a Mac, Down is the gesture that does all this; Return and Space then do nothing.
- **Not answered:** the synthetic clicks did not reach the rows in the cases that had a row left on screen.
- **Cited by:** `Sources/TUIFoundation/Extensions/View+Tag.swift`, `Sources/TUILists/Focus/ItemListHandler+Selection.swift`,
  `Tests/TUIListsIntegrationTests/NavigationLinkListRowTests.swift`.
- **Ran:** macOS 15.8.1, Xcode's `swiftc`, the macOS 26.2 SDK, 2026-10-31.

### Return on a List row that is a Button

- **Asks:** what Return (and keypad Enter, Space and a click) does on a `List` row whose content is a `Button`, or
  whose only control is one (beside a `Text` and a `Spacer`), with no selection, a single one and a set, with a
  `.plain` button style and with a disabled button (`buttonrows.swift`, `buttonrows.out`; NR-BUTTONROW, 2026-11-30).
  A `@main` program, built alone with `-parse-as-library`. Keys and clicks are synthetic `NSEvent`s sent to the table
  made first responder; a click's release is queued before its press, since a press on an `NSButton` tracks the
  mouse in a loop of its own until a release arrives.
- **Answers:** Return, Enter and Space press no button in any of the cases, and the table stays first responder; with a
  selection Down selects the row and Return leaves it selected. A click on the row's button presses it, without
  changing the selection. Run on macOS 15.8.3, 2026-11-30.
- **Not answered:** the click on a `.plain` button (30 points in from the row's leading edge) pressed nothing; where
  its label's hit area lies was not looked for.
- **Cited by:** `Sources/TUILists/Focus/ItemListHandler+Selection.swift`,
  `Tests/TUIListsIntegrationTests/ListButtonRowReturnTests.swift`,
  `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md` (V11).

### Named colours by scheme

- **Asks:** what SwiftUI's fifteen named colours resolve to under a light and a dark colour scheme, and in a bare
  `EnvironmentValues` (what a view body sees), with `Color.resolve(in:)`; and what AppKit's `NSColor.systemRed`
  and friends are under the aqua and darkAqua appearances, converted to sRGB, as a cross-check
  (`namedcolours.swift`, `namedcolours.out`). No view: top-level code, built alone.
- **Answers:** a bare environment answers the light values. Thirteen names have a dark value of their own, which
  is AppKit's darkAqua value; `.white` and `.black` are the same in both.
- **Ran:** macOS 15.8.1, Xcode's `swiftc`, the macOS 26.2 SDK, 2026-10-24.
- **Cited by:** `Sources/TUIStyling/Color/SystemColor.swift`, `Sources/TUIStyling/Color/Color.swift`,
  `Tests/TUIStylingTests/NamedColorTests.swift`;
  `Documentation/Historical/Colour and styling/Named colours, asset catalogues and dark values.md`
  (B-D6M-3).

### Interpolated values drawn (TEXTFMT)

- **Asks:** what SwiftUI draws for a value interpolated into a `Text`'s key with no specifier — an `Int`, an
  `Int8`, a `UInt`, a `Double`, a `Float`, in `en_US` and `de_DE` — and for a `Substring`, an `AttributedString`,
  and a `ClosedRange<Date>` and a `DateInterval`, interpolated and as `Text(_:)`; with Foundation's own interval
  formats beside the range's (`drawn.swift`, `drawn.out`). Each `Text` is rendered through `ImageRenderer` and read
  back by Vision, as "Live text formats read back (wave 11a)" does.
- **Answers:** a number is formatted through its printf conversion in the locale (`1,234,567`, `3.500000`;
  `1.234.567`, `3,500000`); a range of an hour reads `11:13 PM-12:13 AM` and one of days `May 8 - May 11`, with no
  year even 400 days apart, which is none of Foundation's interval formats.
- **Ran:** macOS 15.8.1, Xcode's `swiftc`, the macOS 26.2 SDK, 2026-10-24, in the `America/Los_Angeles` zone.
- **Cited by:** `Sources/TUIFoundation/Localization/LocalizedStringKey+Interpolation.swift`;
  `Documentation/Historical/Text, editing and the clipboard/Formatting and live text.md`
  (B-TEXTFMT-1, C-TEXTFMT-1).

### Live titles (TEXTFMT)

- **Asks:** which consumers of a title keep a live value live: a timer interpolated into a button's title, a text
  field's and a secure field's title (drawn as the placeholder), a table column's header and a window's navigation
  title (`titles.swift`, `titles.out`), and into an alert's title and message (`alert.swift`, `alert.out`). Each is
  a `WindowGroup` app that reads the window's title, the fields' `placeholderString`, the table's column titles,
  the alert panel's fields, and what is drawn (by Vision), at three times.
- **Answers:** live in the button, both placeholders and the header; read once (`0:00` throughout) in the window's
  title and the alert's title and message.
- **Ran:** macOS 15.8.1, Xcode's `swiftc`, the macOS 26.2 SDK, 2026-10-24.
- **Cited by:** `Documentation/Historical/Text, editing and the clipboard/Formatting and live text.md`
  (B51-LIVE), `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md` (T5),
  `Sources/TUIFoundation/Views/Text+Markdown.swift`, `Sources/TUITextInput/Views/TextField.swift`,
  `Sources/TUITables/Views/TableColumn.swift`; `Tests/TUINumericControlsIntegrationTests/LiveTitleTests.swift`.

### Effect and update ordering

- **Asks:** when SwiftUI runs a view's effects — `onAppear`, `onChange(of:)`, `onPreferenceChange`,
  `onGeometryChange(for:of:action:)`, `onScrollGeometryChange`, `.task` — against its body evaluations, a custom
  `Layout`'s calls, `GeometryReader` content, drawing (a `Canvas` renderer) and the Core Animation commit that
  carries a frame to the screen; whether the first frame drawn after a state write made in an effect shows the old
  state or the new; how many update passes a chain of effects gets per frame, and where the "tried to update
  multiple times per frame" warnings start; whether a `GeometryReader` is ever run with a provisional size; on which
  executor `.task` starts; and what a `@State` write inside `body` does. One program, `ordering.swift`, one case a
  process (`appear`, `change`, `chain`, `selfloop`, `prefloop`, `geofeedback`, `geocount`, `geoscroll`, `geolist`,
  `bodywrite`), each in an on-screen borderless window, logging one numbered line per event from an
  `NSHostingView` subclass's `updateConstraints()`/`layout()`, main run-loop observers at the lowest and highest
  order of every activity, a Core Animation post-commit handler (SPI `addCommitHandler:forPhase:`) that renders the
  committed layer tree, and the view's `CADisplayLink`. With `PROBE_STACKS` it prints the stack behind a few events.
- **Files:** `ordering.swift`; `run.sh`, which builds it with Xcode's `swiftc`, runs every case with
  `OS_ACTIVITY_DT_MODE=YES` (SwiftUI's runtime warnings appear in the log as `[runtime] …`) and writes
  `<case>.out`, its stacks demangled. The times and frame numbers in the `.out` files differ from run to run; the
  order of events did not, over four runs of each case, except in the two ways that
  `Documentation/Historical/State and dynamic properties/The update model - when effects run.md` names.
- **Answers:** no effect ran inside a body or inside a `Layout` call: SwiftUI runs them in `Update.dispatchActions()`,
  either from `ViewRendererHost.render(…)` inside `NSHostingView.layout()` or from `Update.end()` at the end of a
  graph update in SwiftUI's own run-loop observer. A state write in `onAppear`, `onChange` or `onPreferenceChange` is
  drawn before the first commit after it: no frame after the write shows the state before it. A layout pass re-renders
  after two rounds of effects at most, and that state is committed; the rest of a chain runs in SwiftUI's
  `beforeWaiting` observer (98 more `onChange` steps, 298 more `onGeometryChange` calls, no limit met) and is drawn in
  a second commit. The same `onChange` or preference action runs at most twice after a draw ("… tried to update
  multiple times per frame"); the change after that gets no call, then or later. `onGeometryChange` has no count
  limit, but stops when a value repeats one it delivered ("Geometry action is cycling between duplicate values."). A
  reader's content runs once per update, with that update's final size, never for a measuring proposal. `.task` starts
  after the first commit, on the main actor, whatever its priority. A write in `body` warns "Modifying state during
  view update, this will cause undefined behavior." and is lost.
- **Ran:** macOS 15.8.1 (SwiftUI of macOS 15.8.1), Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK,
  2026-10-24.
- **Cited by:** `Documentation/Historical/State and dynamic properties/The update model - when effects run.md`.

### Modal sheet keys

- **Asks:** behind a window-modal sheet and an app-modal alert on macOS, which key equivalents still work: an app
  command (a main-menu item whose target is the app delegate, ⌘K), a window command (a main-menu item with no
  target, implemented by the document window's view, ⌘J) and a button's key equivalent in the window (⌘B). Each
  invocation and each menu validation is logged with what was modal at the time. AppKit, not SwiftUI: the question
  is the platform's rule, which a SwiftUI app's menus and buttons follow.
- **Files:** `modalkeys.swift` (build with `swiftc`, wrap it in an app bundle so the keys can be sent to it, run it,
  press the keys); `modalkeys.out`, the log of the run.
- **Answers:** with nothing modal all three run. Behind the sheet ⌘K runs; ⌘J and ⌘B do nothing, and the window
  command is disabled in the menu. Behind the app-modal alert nothing runs, and both menu items are disabled.
- **Ran:** macOS 15.8.1, Xcode's Swift 6.2.4, 2026-10-27, the keys sent by computer use.
- **Cited by:** `Sources/TUIFoundation/Views/KeyboardShortcutRegistry.swift` (`Scope`);
  `Documentation/Historical/Presentation and windows/Sheets - sizes, detents, live sheets and the page behind.md`
  (A-MODALS-1).

### Navigation path and view destinations

- **Asks:** whether a screen pushed with a view destination goes into a `NavigationStack`'s path binding, for a
  `NavigationPath` binding and a typed `[Int]` one: after `navigationDestination(isPresented:)` and `(item:)` push,
  written on the root and on a pushed value's screen, and after a view-destination `NavigationLink` in a `List` row
  is followed (Down); then what is on screen, and what the flags say, after the app pops, appends to or clears the
  path (`navpath.swift`, `navpath.out`). A `@main` program, built alone with `-parse-as-library`; what is on screen
  is read from `onAppear` and `onDisappear`.
- **Answers:** the two bindings behave alike. Such a screen is never in the binding: a `NavigationPath`'s `count`
  stays the app's values' and its `codable` stays non-`nil`. It sits over the screen its modifier is written on, so
  one written on the root, presented while a value is pushed, empties the path (case B). Taking off, or clearing,
  the value it was pushed over takes it off too and sets its flag back to `false` (C, G). A value the app appends
  while it is on top replaces it: the screen goes, its flag is set back to `false`, and the value is drawn in its
  place (D, E, F, H).
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-10.
- **Was:** written here.
- **Cited by:** `Sources/TUINavigation/Views/NavigationStack.swift`, `Sources/TUINavigation/Views/NavigationCoordinator.swift`,
  `Tests/TUINavigationTests/NavigationPathScreensTests.swift`, `Tests/TUINavigationTests/TypedPathScreensTests.swift`.

### Grid narrower than its columns

- **Asks:** what SwiftUI's `Grid` does offered less width than its columns ask for: two rows of monospaced text in
  three columns (short words; a sentence that can wrap; short words), the same with `.lineLimit(1)`, the same with
  one unbreakable word in the middle column, and four columns where the third holds texts made rigid by
  `.fixedSize()` and the fourth a `.frame(maxWidth: .infinity)` text; each offered its ideal width, 60, 40, 34, 30,
  26, 20, 15, 10 and 5 characters (`grid.swift`, `grid.out`). Top-level code, after `Flexible frames`; one character
  between columns, leading alignment, and every cell in a pass-through `Layout` that records the widths it is asked
  about.
- **Answers:** a grid shares a short width among its columns exactly as an `HStack` shares it among its children.
  Each cell is asked its width offered nothing and offered everything; a column's range is its cells'. The columns
  are then dealt the width left, the least flexible first, each offered an equal share of what is left, and a column
  takes its widest cell's answer: the three-column grid at 20 characters gives 6, 7 and 5 (not 6, 21 and 7), at 15
  gives 4, 4½, 4½, and at 5 gives 1, 1, 1. No column is dropped. A squeezed text wraps, the grid growing taller (2
  lines become 7 at 20 characters, 28 at 5), and with `.lineLimit(1)` it truncates instead, staying one line. A
  rigid column keeps its width and the others take what is left, down to none (four columns at 10: 0, 0, 7, 0); when
  even that does not fit, the grid is wider than its offer (10 at 5). A flexible column takes what the others leave,
  more than its text: 13 at 40, 23 at 60. Wider than its columns, a grid with no flexible column stays its ideal
  width. The grid reports the columns' sum and its gaps. (SwiftUI's wrapped text counts a trailing space in its
  width, so its third column at 20 is 5, "2048 " over "KB"; TUI's text does not, and gives 6, 8 and 4 there.)
- **What TUI does with it:** deals the columns with the stacks' own distribution
  (`Sources/TUIGrid/Views/GridLattice.swift`, `fit(toWidth:grows:rows:minimum:measure:)`), so the shares match in
  whole cells. One deviation, the stacks' own: where even the columns' minimums do not fit (four columns at 5), the
  columns are placed in order until the width runs out, rather than the grid drawing wider than its frame. A column
  a spanning cell or a full-width child widened is asked what that cell needs past the other columns it covers, at
  their own widths (hunt H-45, `h45.out` case E), and is dealt last, as the most flexible: so TUI's grid hands the
  span what the narrower columns leave and fills its offer where SwiftUI's leaves part of it unused (the hunt's grid
  at 30: 28 by 3, the description 24 wide, where SwiftUI's is 23 by 3 and 19). A span's growth is spread equally
  over the columns it covers, at its natural width and squeezed, as SwiftUI's is, the cell a division leaves going to
  the first columns (the hunt's grid: 3, 18 and 17; its full-width child: 13, 11 and 10).
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-10.
- **Also:** `h76.swift` (`h76.out`; top-level code, after `grid.swift`, in points, one point standing for a cell;
  hunt H-76, 2026-11-28): (A) a cell under `.gridCellUnsizedAxes(.horizontal)` wider than its column, as a `Layout`
  that wraps like text and as a monospaced `Text`; (B) a grid with a `.frame(maxWidth: .infinity)` column beside a
  sibling in an `HStack`, beside another filling view, in a `VStack`, and its answers to nil, 0, ∞ and 40; (C) cells
  with `.alignmentGuide` on `.leading`, `.center`, `.trailing`, a custom guide whose default is trailing, and `.top`,
  through the grid's alignment and `gridColumnAlignment`, and under `gridCellAnchor`; (D) `LazyVGrid` columns of
  `.flexible` tracks with different minimums and maximums, `.fixed` and `.adaptive` ones among them, at 61, 150, 300
  and 500. A cell's frame is read inside its `.alignmentGuide`, because a `.background` outside it is centred on the
  cell's explicit centre guide. **Answers:** (A) offered a width, the row grows to the height the cell wraps to in
  its column (2 by 6 for 11 in a column of 2); offered none (`.fixedSize()`), the cell sizes its column after all,
  13 wide where offered 30 it is 4. (B) the grid is flexible: 37 of 40 beside a 3-wide view, 20 beside another
  filling view; it answers 6 offered nil or 0 and the offer past that. (C) a column's cells put their guides on one
  line, as a `VStack`'s do, and the run they make is placed in the column's box by the alignment's default (leading
  edge on leading, trailing edge on trailing, middle on middle), past the box where the run is wider; the column
  keeps its widest cell's width, so a pushed cell overlaps the gap or the next column; a row's cells do the same; an
  anchor beats a guide. (D) the gaps and fixed tracks come off the top, and the other items take what is left in
  order, each offered an equal share of what is left for it and those after it: a flexible track held to its range,
  an adaptive item repeating as often as its minimum fits its share; a capped track's remainder is not handed back
  (`[.flexible(), .flexible(maximum: 20)]` at 300 is 150 and 20, centred). Where the tracks need more than the
  width, the grid is as wide as they are and lays them out again at that width (`[.flexible(), .flexible(minimum:
  200)]` at 300: 175 and 200).
- **Ran (`h76.swift`):** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-28.
- **Also:** `h45.swift` (`h45.out`; top-level code, after `h76.swift`, in points; hunt H-45, 2026-11-28): (E) a
  cell of 36 spanning the last two of three columns ([3, 1, 1] alone), wrapping and rigid, the same 36 as a
  full-width child (not in a row), and a span over two columns of 8, offered their ideal and 40, 39, 30, 20 and 10;
  (F) a column of no width between two of 10 (a `Color.clear` unsized on both axes, and a 0-wide `Color` that sizes
  its column), and two phantom columns made by a span of 4 over a row of 2, offered their ideal and less.
  **Answers:** (E) a span's growth is spread equally over the columns it covers, not given to the last (ideal: 3,
  17½, 17½; a full-width child's over every column: 12⅔, 10⅔, 10⅔). Offered a width, each column is offered an equal
  share and the span the sum of its columns' shares (26⅓ at 40, 19⅔ at 30), its answer then spread over them; the
  width a narrow column leaves is not handed on to the span, so the grid is narrower than its offer even at its own
  ideal width: 30 by 3 at 40, 23 by 3 at 30 (the description 19 wide, 2 lines), 17 by 4 at 20. A rigid span keeps
  its 36 and squeezes the columns beside it (the key column 1 wide, the grid 38 at 10 to 40). A wrapping full-width
  child is offered the whole width and the grid is as wide as it (30 by 3 at 30, 10 by 6 at 10); a rigid one keeps
  its 36. (F) every gap is charged, beside a column of no width and beside a phantom column alike: 10, 0, 10 at 22 is
  22 wide; at 21 and 20 the columns get 19 between them (9½ each); two columns of 10 and two phantom ones are 23.
- **Ran (`h45.swift`):** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-28.
- **Was:** written here.
- **Cited by:** `Sources/TUIGrid/Views/GridLattice.swift`, `Sources/TUIGrid/Views/GridLattice+Guides.swift`,
  `Sources/TUIGrid/Views/GridItem.swift`, `Tests/TUIGridTests/GridNarrowTests.swift`,
  `Tests/TUIGridTests/GridProbeParityTests.swift`.

### Redacted text fields

- **Asks:** what SwiftUI does with a `TextField` under `.redacted(reason: .placeholder)`, and marked
  `.privacySensitive()` under `.privacy`, beside a plain field and a `SecureField`: whether the AppKit field behind
  it still holds and draws the real text, takes the focus, moves by words and selects a word on a double-click
  (`redactedfield.swift`, `redactedfield.out`). A program of top-level code; it never touches the pasteboard. A
  `Text`, plain and redacted, checks that the harness draws redaction at all (3104 bytes of its bitmap differ).
- **Found:** redaction does not reach a text field. A redacted field's bitmap is byte for byte a plain one's; it
  holds `hunter2 abc`, takes the focus, `moveWordBackward:` from the end stops at 8 and the word around 2 is 0..<7,
  where a `SecureField` stops at 10 and selects 0..<11.
- **What TUI does with it:** the opposite, by the owner's ruling of 2026-11-10 (deviation T12): a redacted field
  hides its text as a `SecureField` does.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-10.
- **Was:** written here.
- **Cited by:** `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md` (T12).

### Tab into rows off screen (1110F)

- **Asks:** where Tab goes when the next control is below the visible area: rows of text fields in a 300 × 200
  point key window, the first focused, Tab sent through the window sixteen times (`NSWindow.sendEvent`), the focused
  row and the scroll view's clip origin printed after each. Four containers: a `ScrollView` of a `LazyVStack`, of a
  `VStack`, a `Form` in `.formStyle(.grouped)` and one in `.formStyle(.columns)`.
- **Files:** `tab.swift` (`swiftc -parse-as-library`), `tab.out`.
- **Answers:** a lazy stack made 7 of its 60 fields, and Tab walks those 7 and wraps to the first: it never reaches
  a row not yet made, and nothing scrolls. An eager stack's Tab walks on into the rows below; the clip origin stayed
  at 0 throughout. A grouped form's Tab walks on and scrolls each row in at the bottom edge (37 points a row). A
  columns form makes no scroll view at all: Tab walks on into rows the window cuts off.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-11.
- **Was:** written here.
- **Cited by:** `Documentation/Historical/SwiftUI parity process/The owner's decisions of 2026-11-08.md` (FORM-SCROLL,
  LAZY-TAB); `Tests/TUIIntegrationTests/FormGroupedScrollTests.swift`.

### Focus state on rows off screen (HUNT-WINDOWED)

- **Asks:** whether a `@FocusState` binding set to a row below the visible area focuses it and scrolls it in, and
  whether `.defaultFocus` names one: rows of text fields, each `.focused($focus, equals: index)`, in the 1110F
  harness (a 300 × 200 point key window); the first field focused, the binding set to 50, then to 3, the focused
  row, the binding as the body last read it and the clip origin printed after each. Containers: a `ScrollView` of a
  `LazyVStack` and of a `VStack` (60 rows), a grouped `Form` of 60 and of 400 rows; and each of the first three
  with `.defaultFocus($focus, 50)` and nothing else asking for the focus.
- **Files:** `focusstate.swift` (`swiftc -parse-as-library`), `focusstate.out`.
- **Answers:** a lazy stack made 7 of its 60 fields; the binding set to 50 leaves the focus on row 0 and the binding
  reads 0 again, nothing scrolled; set to 3, a made row, it focuses it. An eager stack focuses row 50 without
  scrolling (the clip origin stays 0). A grouped form, of 60 rows or 400 (all 400 made), focuses row 50 and scrolls
  it in (1707 points), and row 3 back (131). `.defaultFocus` focused nothing in any container (the window's own
  view stayed first responder), so the probe says nothing about it; `Default focus on rows off screen` does.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-12-06.
- **Was:** written here.
- **Cited by:** the HUNT-WINDOWED lane's report (TUI's windowed grouped form leaves the focus where it was).

### Default focus on rows off screen (DEFAULTFOCUS-FAR)

- **Asks:** whether `.defaultFocus($focus, 300)` focuses row 300 of 400, far below the visible area, and scrolls it
  in: rows of text fields, each `.focused($focus, equals: index)`, in a 300 × 200 point key window, in a grouped
  `Form`, a `GroupBox` in a `ScrollView`, a `VStack` in a `ScrollView` and a `LazyVStack` in a `ScrollView`; and a
  control case of three rows with the default on the second. Four ways of asking for the focus, one per run: none
  (the window appears and settles), the hosting view made first responder, `resetFocus(in:)` on a `focusScope`
  around the rows, and a `@FocusState` write of 0, a row on screen (H-70 saw a write into a region carrying a
  default land on the default). The focused row, the binding as the body last read it, the clip origin and the
  rows made are printed after each. Run as an app through `open`, so that it is active and its window key: launched
  from a shell, as the two probes before it were, it is neither. Built with `-D APP`, a `WindowGroup` opens the
  window, for the control case.
- **Files:** `defaultfar.swift` (`swiftc -parse-as-library`, into an app bundle; the header says how),
  `defaultfar.out`.
- **Answers:** no default is applied when the window opens, whether it is the program's own or a `WindowGroup`'s,
  nor when the hosting view is made first responder or the focus is reset: nothing is focused, in every container,
  the control case included. A write of 0 lands on the default instead, as H-70 saw: row 1 of the control case;
  row 300 of the grouped form, scrolled in (10957 points); row 300 of the `GroupBox` and of the eager stack, not
  scrolled (the clip origin stays 0, as for a `@FocusState` write in `Focus state on rows off screen`). The lazy
  stack made 7 of its rows, and the write lands on row 0, where it was asked: the default's row is not made. So
  where SwiftUI applies a default, it reaches a row off screen exactly where a `@FocusState` write does.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-12-06.
- **Was:** written here.
- **Cited by:** `Sources/TUIFoundation/Views/StackBoundFocusSeek.swift`;
  `Tests/TUIIntegrationTests/WindowedDefaultFocusSeekTests.swift`;
  `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md`.

### Focus sections in a lazy stack (1117L)

- **Asks:** whether `.focusSection()` changes where Tab and Shift-Tab go in a `ScrollView` of 60 text fields, lazy
  and eager: each row its own section, and the stack one section under a section of two fields outside the scroll
  view. The harness of 1110F: a 300 × 200 point key window, the first row focused, Tab (twelve times) or Shift-Tab
  (four) sent through the window, the focused field and the clip origin printed after each.
- **Files:** `sections.swift` (`swiftc -parse-as-library`), `sections.out`.
- **Answers:** sections change nothing. Each lazy stack made 6 or 7 of its rows; Tab walks those, then (stack
  section) the two outside fields, and wraps to the first row, and Shift-Tab from the first row goes to the last row
  made (row 6, or row 5 after the outside fields), never further. The eager stacks walk every row, Shift-Tab entering
  at row 59. Nothing scrolled: the clip origin stayed at 0 throughout, eager too.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-17.
- **Was:** written here.
- **Cited by:** `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md` (L7);
  `Tests/TUIIntegrationTests/LazyStackFocusSectionTests.swift`.

### Default focus priority (H-70)

- **Asks:** whether `.defaultFocus(_:_:priority: .userInitiated)` re-applies its default on every pass or once,
  and whether Tab, a click or a `@FocusState` write wins afterwards (hunt FOCUS-5, owner ruling O-13). Text fields
  in a 300 × 260 point key window: a page of three fields a, b, c with the default on b, and a field "out" above a
  region r1, r2, r3 with the default on r2; each with no default, `.automatic` and `.userInitiated`. Tab, Shift-Tab
  and clicks are sent through the window, `@FocusState` writes come from the app's `onChange`, and a render
  re-evaluates the body with no focus change asked; the focused field and the `@FocusState` value are printed after
  each step.
- **Files:** `defaultfocus.swift` (`swiftc -parse-as-library`), `defaultfocus.out`.
- **Answers:** `.automatic` and `.userInitiated` printed the same, step for step. Neither re-applies on a render:
  Tab and a click move the focus and it stays where they put it. Tab into the region from "out" lands on r1, the
  first in Tab order, not the default r2, each time. Writing `nil` leaves nothing focused, and the next Tab goes to
  the first field; the control case does the same. One difference from the control: a `@FocusState` write to a
  field inside the region carrying the default (a, then c) landed on the default (b), with either priority, where
  without a default it landed where it was asked; a write to "out", outside the region, landed there. The harness's
  window applied no default at start for either priority (nothing focused until the first Tab, which went to a), so
  when a default lands first is not measured here.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-23.
- **Was:** written here.
- **Cited by:** `Sources/TUIFoundation/Focus/FocusState.swift` (`DefaultFocusEvaluationPriority`);
  `Tests/TUITextInputTests/FocusStateTests.swift`.

### Tables in a scroll view (1111T)

- **Asks:** what height SwiftUI gives `Table`s of 2, 5 and 30 rows, each under a title, stacked in a `VStack` in a
  vertical `ScrollView` with no frame (windows 400 points wide and 300, 600 and 1200 tall), and whether it draws rows
  or stripes past a table's last row. For each table: the height it was laid out at (a `GeometryReader`), the
  `NSTableView`'s rows and the height they need, its `NSScrollView`'s height, whether it draws alternating rows, and
  the colours drawn down its first column below the last row. Then the same with `.scrollDisabled(true)`,
  `.fixedSize(horizontal: false, vertical: true)`, `.frame(height: 150)`, `.frame(minHeight: 150)`,
  `.alternatingRowBackgrounds(.disabled)` and the last two together; and a lone table's size under a `Layout`'s
  proposals.
- **Files:** `tables.swift` (`swiftc -parse-as-library`), `tables.out`.
- **Answers:** with no frame every table is **0 points tall**, in every window, so none of it shows: its ideal
  height is 0 (`.unspecified` gives 0 × 0, `400 × nil` gives 400 × 0), and neither `.scrollDisabled(true)` nor
  `.fixedSize(horizontal: false, vertical: true)` changes that. `.frame(height: 150)` and `.frame(minHeight: 150)`
  both give 150: the 30-row table then scrolls within it, and below the 2-row table's last row the stripes go on
  (`fffeff f6f7f7 fffeff`), alternating rows being on by default; with them disabled the space is plain.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-11.
- **Was:** written here.
- **Cited by:** `Documentation/Historical/SwiftUI parity process/The owner's decisions of 2026-11-08.md`
  (TABLE-IN-SCROLL-HEIGHT, TABLE-IN-SCROLL-BLANK); `Documentation/SwiftUI parity/Deliberate deviations from
  SwiftUI.md` (L19); `Tests/TUITablesTests/TableInScrollViewHeightTests.swift`.

### Table keys, type select and expansion (APPFB)

- **Asks:** what a focused single-selection `Table` does with the keys an app's commands also want, and how its tree
  rows start, for the first app built on TUI (tuitop's feedback, 2026-11-14). A table of five rows, with a
  `Button`'s `.keyboardShortcut("k", modifiers: [])` beside it and `.onKeyPress("t")` on it, is sent Down, `k`, `t`
  and `z`, a second apart, and the selection and which handler ran are printed after each. Then the rows drawn at
  first by `Table(_:children:)` over a tree of eight rows, and by the same tree written as a custom
  `TableRowContent` that recurses through `DisclosureTableRow(_:isExpanded: .constant(true))`. A process started
  from a shell is not let take the key window there, so the keys take AppKit's route for a key window by hand
  (`NSWindow.performKeyEquivalent`, the main menu's, then `NSWindow.sendEvent` to the first responder, the table).
- **Files:** `appfb.swift` (`swiftc -parse-as-library`), `appfb.out`.
- **Answers:** Down moves the **selection** (alpha to bravo). The bare-`k` shortcut **fires** as a key equivalent,
  ahead of type select (the selection stays on bravo, not kilo). The table's `onKeyPress("t")` **runs** ahead of
  type select (the selection stays on bravo). An unbound `z` type-selects zulu. `Table(_:children:)` draws only its
  2 roots. The recursive `DisclosureTableRow` bound to `true` draws 5 of the 8 rows: every first-level branch open
  and the one second-level branch closed, with AppKit's "reentrant operation in its NSTableView delegate" warning.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-14.
- **Was:** written here.
- **Cited by:** `Documentation/Historical/SwiftUI parity process/The owner's decisions of 2026-11-08.md`
  (APPFB-1 to APPFB-4); `Tests/TUITablesTests/TreeOpenAtFirstTests.swift`,
  `Tests/TUITablesTests/TypeSelectGivesWayToOnKeyPressTests.swift`.

### Bug-hunt parity items (1116B)

- **Asks:** four questions a bug hunt left open, each a probe built alone (`swiftc -parse-as-library`), its output
  beside it. `scrollid.swift` (`scrollid.out`): what `.scrollPosition(id:)` with no anchor does when the app writes
  the id: rows 0 to 99, 20 points tall, in a 200-point viewport, in a `LazyVStack` and a `VStack` marked
  `.scrollTargetLayout()` and in a `List`, and the lazy stack again with `anchor: .top`; the app writes 50, writes it
  again, the user scrolls to the top (the live-scroll notifications), the app writes 50, the user scrolls to row
  80, the app writes 50, then 52. `sections.swift` (`sections.out`): where the keyboard goes in a `List(selection:)`
  of two `Section`s, single and multiple selection, in each list style: Down from no selection, past the second
  header, Up, End, Home, Up from no selection. `sheetitem.swift` (`sheetitem.out`): a `.sheet(item:onDismiss:)`
  whose item is replaced while it is up, by another id and by the same id with other contents. `datefields.swift`
  (`datefields.out`): a `DatePicker` showing `.hourAndMinute`, `.date` or both, bound to 09:26:37.250, its first
  field stepped with Up and its second after Tab.
- **Answers:** with no anchor a written id is sought by the least move (row 50 from the top lands at the bottom, top
  row 41; from row 80 it lands at the top), and the binding keeps the id the app wrote (SwiftUI writes it back
  itself); writing it again does nothing, a written id already in view moves nothing, and the binding reads the top
  row only after the user scrolls; a `nil` id is not written as the view appears. `anchor: .top` puts the row at the
  top every time. macOS's `List` follows no `scrollPosition(id:)` at all. A section header is never the keyboard's
  row: Down from no selection selects the first section's first item, Down and Up step over the second header, End
  and Home move no selection, and Up from no selection selects the last item, in every style and both selection
  kinds. Replacing a sheet's item keeps the sheet up, the same window: no `onDismiss`, no `onDisappear` or
  `onAppear`, and the content keeps its `@State`, seeing the new id through `onChange`; `onDismiss` runs once the
  item is `nil`. Every edit keeps the components the picker does not show: the seconds and their fraction survive
  an hour, minute, month or day step.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-16.
- **Was:** written here.
- **Cited by:** `Tests/TUIAppTests/ScrollPositionIDHoldTests.swift`, `Tests/TUIListsTests/ListMultiSectionRowsTests.swift`,
  `Tests/TUIPresentationTests/SheetItemSwitchDismissTests.swift`, `Tests/TUIPickersTests/DateFieldModelTests.swift`.

### Pasted line breaks and drops (1117)

- **Asks:** what a SwiftUI `TextField` (plain and `axis: .vertical`), a `SecureField` and a `TextEditor` bind when
  "ab", a line break and "cd" are pasted (LF, CRLF, CR, U+2028, U+2029, U+0085), and a tab, an ESC and a trailing
  LF; whether `onSubmit` runs; what the field draws once it loses the focus; and whether each takes a string dropped
  with no modifier held, focused and not (`paste.swift`, `paste.out`). The paste is the Edit menu's: `paste:` sent
  to the field editor SwiftUI installed, with `NSPasteboard.general` redirected to a pasteboard of the probe's own,
  so the real clipboard is never read or written. The drop is the destination's half only, through an
  `NSDraggingInfo` of the probe's own offering copy, generic and move, to the view under the field that registers
  for strings: AppKit's drag loop needs a real mouse, so the source's half is not measured. The probe's app was not
  active and its window not key (a shell launched it), which a paste and a drop do not ask for.
- **Answers:** every view binds exactly what was pasted, CRLF and CR, U+2028, U+2029, U+0085, a tab and ESC
  included, and nothing is changed when the field loses the focus; no paste runs `onSubmit`. A one-line field's
  editor lays the text after a break out on a second line, and the field, not focused, draws only the first ("ab");
  a trailing LF draws nothing; a `SecureField` draws a bullet per UTF-16 unit, breaks included (six for "ab\r\ncd").
  A `TextField` or `SecureField` that is not focused registers no drag types and takes no drop; focused, its field
  editor takes the dropped string as a copy and inserts it. A `TextEditor` takes it as a copy whether or not it has
  the focus, without taking the focus.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-17.
- **Was:** written here.
- **Cited by:** `Sources/TUITextInput/Focus/TextFieldHandler+Clipboard.swift`;
  `Tests/TUITextInputTests/PastedLineBreakTests.swift`.

### Foreground style on controls (FGSWEEP)

- **Asks:** which parts of each control a `.foregroundStyle(_:)` written on it colours: the label, the value, the
  chrome, the typed text and the prompt of every control that draws text the app supplied or the user typed — `Text`,
  `Label`, every button style, toggles, pickers, steppers, sliders, fields, editors, date and colour pickers, `Link`,
  `Menu`, `DisclosureGroup`, list rows and section headers, a table's header and cells, form rows and values,
  `GroupBox`, `LabeledContent`, `ProgressView`, `Gauge`, tab labels, `NavigationLink`, the search field
  (`fgsweep.swift`, with `common.swift`; `fgsweep.out`). Each is drawn on white with and without a pure red style
  and its pixels read back (`cacheDisplay`, which reaches AppKit's controls and SwiftUI's own drawing only over an
  opaque background): how many are red, where, and how full a red; `labelsHidden` variants and parts pinned blue
  isolate a control's own parts from its label.
- **Answers:** the text of every control takes it, as do a borderless, plain or link button's label, a `Link`, a
  `ColorPicker`'s label, a table's titles and a grouped form's value (whole, not a secondary level of it); the prompt
  of an empty field does not. What macOS draws with AppKit does not: an automatic, bordered or bordered-prominent
  button's label, a `.button` toggle, every `Menu` style, a `.menu` picker's value, a segmented picker, a date
  picker's field, tab labels, a `NavigationLink` outside a list, and every control's chrome. In a grouped form a
  value's text is secondary and a field's is not.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-17.
- **Was:** written here.
- **Cited by:** `Sources/TUITextInput/Rendering/TextFieldContentRenderer.swift`,
  `Sources/TUIFoundation/Styles/_ButtonStyleBody.swift`, `Sources/TUIFoundation/Environment/ColorEnvironment.swift`,
  `Sources/TUIForms/Styles/LabeledContentStyle.swift`, `Sources/TUITables/Views/Table.swift`,
  `Sources/TUITabs/Views/TabViewStrip.swift`, `Sources/TUIPickers/Views/DatePicker.swift`;
  `Tests/TUINumericControlsIntegrationTests/ForegroundStyleReachesContentTests.swift`,
  `Tests/TUINumericControlsIntegrationTests/ForegroundStyleSmallerControlsTests.swift`; the SwiftUI compatibility guide's "Closed:
  `.foregroundStyle` on a control reaches the text in it".

### Disabled editor ink and toggle subtitles (1119)

- **Asks:** whether `.disabled(true)` fades or recolours a `TextEditor`'s text: the default ink, a
  `.foregroundStyle(.red)`, and an attributed editor's runs (macOS 26 API). A `TextField` and an attributed `Text`
  are drawn beside it. And what colour a `Toggle`'s subtitle (the second view of its label) takes under
  `.foregroundStyle(.red)` and `.foregroundStyle(.red, .blue)`: checkbox and switch, bare and in a `.grouped` `Form`
  (`ink.swift`, `ink.out`, `notes.md`). Each sample is drawn at 3x twice, real and blank, and the core pixel of
  each text line is printed in 8-bit sRGB.
- **Answers:** a disabled `TextEditor`'s text keeps its exact colour (#000000, a red's #FF3B30). Clicks stop
  reaching it, but its `NSTextView`'s colours are untouched. A `TextField` does fade (grey #262626 → #A7A7A7,
  red → #FF847D). The attributed editor could not run on macOS 15 and is unmeasured. With no style a toggle's
  subtitle is `.secondary` (#808080). Under a stated style it takes the style's primary at full strength (#FF3B2F,
  as the title), and `(.red, .blue)` draws no blue. This is the same in all four placements. `notes.md` compares
  TUI's behaviour.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-19.
- **Was:** written here.
- **Cited by:** nothing yet; the owner decides TUI's behaviour from `notes.md`.

### Paragraph attribute types (attralign)

- **Asks:** which declarations of `AttributedString.TextAlignment` and SwiftUI's paragraph `alignment` compile, and
  where naming them is ambiguous, for TUI's stand-in declarations in each shape the owner's ruling attralign weighed
  (TUI declaring Core Text's names everywhere; Core Text's own on the 26 SDK with and without a re-export; TUI's
  `paragraphAlignment`), beside AppKit, under `MemberImportVisibility`, at macOS 15 and 26 targets, against the 26.2
  and 15.5 SDKs, and SwiftUI itself for reference (`StandIn.swift`, the three `Client*.swift`, `probe.sh`,
  `probe.out`, `notes.md`). And what of Core Text's `LineHeight` can be read back (`LineHeightReading.swift`).
  Type-checks only: nothing runs.
- **Answers:** declaring Core Text's names beside Core Text is ambiguous once AppKit is imported; Core Text's own
  types, re-exported, compile exactly where SwiftUI's do and refuse exactly what SwiftUI refuses; without the
  re-export a `MemberImportVisibility` file cannot name them; on the 15 SDK every shape compiles;
  `paragraphAlignment` compiles everywhere. `LineHeight` has no accessor for its factor; `==`, Codable and `Mirror`
  type-check but need macOS 26 to run.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK and the Command Line Tools' 15.5
  SDK, 2026-11-19.
- **Was:** written here.
- **Cited by:** `Sources/TUIFoundation/Views/AttributeScopes+CoreText.swift`, `Sources/TUI/Exports.swift`,
  `Tools/APIParity/CompileCorpusMemberImportVisibility.swift`; the G3 design §5; Deliberate deviations T14.

### Text foregroundStyle levels (TXTFG)

- **Asks:** what a `Text`'s own `foregroundStyle(_:) -> Text` draws for each content level, for `.tint` and for
  `.foreground`, under no style, `.red`, a two- and a three-style `foregroundStyle`, a view's `.secondary` and
  `.red.secondary`, and a `.tint`; for a text joined into another; and which of two of a text's own styles wins
  (`levels.swift`, `levels.out`, `notes.md`). The 1119 probe's method: each sample drawn real and blank, the core
  pixel of each line read back. Then (`stacked.swift`, `stacked.out`) which of two of every `Text`-returning
  modifier of one kind wins, and of `lineLimit` and `truncationMode`, by comparing `Text(s).a.b` with
  `Text(s).a` and `Text(s).b` pixel for pixel; how a bold and a weight combine; what `fontWeight(nil)` does; and
  which of two custom attributes a `TextRenderer` reads. Then (`nested.swift`, `nested.out`) a text's own level under
  a view's level, of no style and of a colour, a view's level under a view's level, and a text's own `bold()` under
  each view `fontWeight`. Then (`variants.swift`, `variants.out`) the variants of those: a bold under a medium,
  semibold or heavy weight with a view's `bold()` on either side and weights nested; each view level under each
  outer level, of none, of red, of `.red.secondary` and of `foregroundStyle(_:_:)`'s named levels, a shape's level
  beside it; and a view's `.foregroundStyle(.foreground)` under every kind of style.
- **Answers:** a text's own level is the style above at macOS's label strengths (under `.red`, `.secondary` is
  #FF9C96), with no part for a level that `foregroundStyle(_:_:)` names; under a view's `.secondary` the levels are as
  with no style. `.tint` and `.foreground` resolve where the text is drawn. Of two styles on one text the first written
  wins, and a level written first is exactly that level of the style after it. The first wins for every other
  style modifier too, `lineLimit` and `truncationMode` included; a `bold` applies to the weight written after it;
  `fontWeight(nil)` is the font's own weight; `customAttribute` alone keeps the last. Under a view's level of no style a
  text's own level replaces it (`.secondary` #808080, `.primary` #272727); under a view's level of a colour it is a
  level of that level (#FFCDCA below `.red`). A text's own `bold()` keeps a view's weight for every weight but
  `.regular`, a light one light; a view's weight beats a view's `bold()` on either side of it. A text's own `bold()`
  is what the nearest view `bold()` came to against the weight where it was stated (bold above a medium weight,
  ultralight below an ultralight one). A view's level under a view's level replaces it, a level of what the outer one
  was a level of; under `foregroundStyle(_:_:)` a level past the last named is that one at full strength. A view's
  `.foregroundStyle(.foreground)` is no style: the default foreground, and the plain levels inside it.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-19 (`variants`
  2026-11-20).
- **Was:** written here.
- **Cited by:** `Sources/TUIFoundation/Views/Text+ForegroundStyle.swift`,
  `Sources/TUIFoundation/Styling/SemanticShapeStyles.swift`, `Sources/TUIFoundation/Views/Text+StatementOrder.swift`,
  `Sources/TUIFoundation/Views/Text.swift`, `Sources/TUIFoundation/Views/Text+CustomAttribute.swift`,
  `Sources/TUIFoundation/Styling/StyleAttributes.swift`;
  `Tests/TUIFoundationTests/TextForegroundStyleTests.swift`, `Tests/TUIFoundationTests/TextModifierOrderTests.swift`;
  the SwiftUI compatibility guide's "Closed: `foregroundStyle` takes `some ShapeStyle`"; Deliberate deviations C3.

### Drags and drops on a disabled view (H-35)

- **Asks:** whether `.disabled(true)` stops a drop on, or a drag from, a SwiftUI view: `dropDestination(for:)` and
  `onDrop(of:isTargeted:perform:)`, `draggable(_:)` and `onDrag(_:)`, each enabled, with the modifier inside the
  disabled scope (`.dropDestination(…).disabled(true)`) and outside it (`.disabled(true).dropDestination(…)`)
  (`disabled.swift`, `disabled.out`). The drop is the destination's half only, as in `Pasted line breaks and drops
  (1117)`: a string offered through an `NSDraggingInfo` of the probe's own to the view SwiftUI registers for drags
  (a `_PlatformDraggingDestinationView`, which hit-testing never returns, so the probe walks down to it). The drag
  is a press, three drags and a release posted to the window, with `beginDraggingSession(with:event:source:)`
  replaced by one that records the call and starts nothing, since AppKit's drag loop needs a real mouse.
- **Answers:** a disabled view is still a drop destination: in all three cases, for both modifiers, the destination
  view is registered (`public.data`, `public.item`), `draggingEntered` and `draggingUpdated` answer a copy, and the
  action runs with the string. A drag is stopped by `.disabled(true)` around the modifier and not by one inside it:
  `draggable(_:)` and `onDrag(_:)` begin a session (one item of `public.utf8-plain-text`) enabled and disabled
  outside, and none disabled inside, which is `onHover`'s scoping.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-23.
- **Was:** written here.
- **Cited by:** `Sources/TUIDragAndDrop/DragAndDrop.swift`; `Tests/TUIDragAndDropTests/DisabledDragAndDropTests.swift`.

### ViewThatFits widths and spacers across the axis (H-62, H-64)

- **Asks:** four layout questions in monospaced text, one character's advance standing in for a cell and one line
  for a row (`fits.swift`, `fits.out`; top-level code, after `Grid narrower than its columns`; each candidate in a
  pass-through `Layout` that records the proposals it is asked about). What `ViewThatFits` proposes to its
  candidates under `in: .vertical`, `in: .horizontal` and both axes, with a 60-word paragraph and `Text("short")` in
  a frame 30 characters wide and 5 lines tall, and which one draws. How tall `HStack { Spacer() }` is, alone and
  between two texts in a column. How large `ZStack { Text("x"); Spacer() }` is offered nothing and a great deal, and
  beside a text in a row, and a `ZStack` of spacers alone. And whether a `Spacer(minLength:)` longer than its stack
  is thick is counted across the stack's axis, in `HStack`, `HStackLayout`, `AnyLayout(HStackLayout())`, `VStack`
  and `VStackLayout`.
- **Answers:** `ViewThatFits` replaces the proposal with nil on the tested axes only and keeps the real extent on
  the other: under `in: .vertical` each candidate is asked at 30 wide and an unspecified height, so the paragraph
  wraps past 5 lines and "short" draws (a 10-word paragraph, 2 lines there, draws itself); under `in: .horizontal`
  at an unspecified width and the real 5 lines; under both, nil on both. A row of only a spacer is 0 lines tall and
  as wide as its column (`HStack { Spacer() }` and `HStackLayout { Spacer() }` offered 1000 square answer 1000 by
  0): `VStack(spacing: 0) { Text("a"); HStack { Spacer() }; Text("b") }` puts "b" on the line under "a", and the
  column is 30 wide. Under the default spacing that empty row still takes a gap on both sides. A `ZStack` with a
  layer that is not a spacer ignores its spacers, minimum and all: `ZStack { Text("x"); Spacer() }` is 1 by 1
  however much it is offered, and does not fill its row. A `ZStack` of spacers alone is as large as a spacer outside
  a stack: its minimum on both axes, and all it is offered. A spacer's `minLength` counts along its stack's axis
  only: a row of one-line texts with a spacer 3 lines long is 1 line tall, and a column of "ab" with one 10
  characters long is 2 wide, in the stacks and their `Layout` values alike. Alone, a spacer takes its minimum on
  both axes.
- **What TUI does with it:** `ViewThatFits` grounds the axis it does not test in the real extent
  (`Sources/TUIFoundation/Views/ViewThatFits.swift`). `Spacer` takes its `minLength` along the axis its stack
  publishes and none across it (`Sources/TUIFoundation/Views/Spacer.swift`). A row of only spacers (or of spacers and
  views that draw nothing) is no rows tall and still declares its width; any other row, a row of colours included,
  keeps one row (`Sources/TUIFoundation/Views/HStack.swift`, H-64b). A `ZStack` sizes itself by
  its spacers only when it has nothing else (`Sources/TUIFoundation/Views/ZStack.swift`). TUI's column still gives
  an empty row no gap, as it gives an `EmptyView` none; its default vertical spacing is 0, so that shows only under
  an explicit `spacing`.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-23.
- **Was:** written here.
- **Cited by:** `Sources/TUIFoundation/Views/ViewThatFits.swift`, `Sources/TUIFoundation/Views/Spacer.swift`,
  `Sources/TUIFoundation/Views/HStack.swift`, `Sources/TUIFoundation/Views/ZStack.swift`.

### Layers over a control (H-68)

- **Asks:** whether a later layer of a `ZStack` stops a click reaching a `Button` under it (`covered.swift`,
  `covered.out`). A press and a release are posted at the button's centre, under each layer in turn, with a
  bordered button (AppKit's control inside SwiftUI) and a plain one (SwiftUI's own hit testing); `none` is the
  control. `PROBE_ONSCREEN=1` puts the window on the screen, with the same answers.
- **Answers:** a layer that paints absorbs the click, and one that paints nothing lets it through:

  | Layer over the button | Click |
  |---|---|
  | `Color.black.opacity(0.4)`, and `Color.black.opacity(0.001)` | blocked |
  | `Color.black.opacity(0.4).disabled(true)` | blocked |
  | `Color.black.opacity(0.4).allowsHitTesting(false)` | reaches the button |
  | `Color.clear`, `Color.black.opacity(0)` | reaches the button |
  | `Rectangle().fill(.black).opacity(0)`, a `Text` at `.opacity(0)` | reaches the button |
  | a `Text` with a glyph at the centre, and one with a space there (inside the text's own bounds) | blocked |
  | a `Text("x")` off the centre, in a 200 × 200 `.frame` (the frame's blank area at the centre) | reaches the button |
  | a scrim over the half without the centre / over the half with it | reaches / blocked |
  | no layer, the button itself at `.opacity(0)` | blocked (the button takes no click) |

  Both button styles agree in every case. So a layer is hit where its own content draws with an alpha above zero
  (a colour, a shape's fill, a text's run including its spaces), and not where it draws nothing (a clear colour,
  opacity zero, a frame's empty padding); `.disabled` does not make a layer transparent to clicks. The last row says
  a view at `.opacity(0)` is not hit itself either: a faded-out button is not clicked.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-23.
- **Was:** written here.
- **Cited by:** `Sources/TUICore/Rendering/FrameBuffer+ClickShields.swift`,
  `Sources/TUIFoundation/Rendering/TextFrames.swift`; `Tests/TUIAppTests/LayerAbsorbsClicksTests.swift`; H-68 in
  the maintainers' working notes (`plan/hunt-1120/HUNT-QUEUE.md`), for owner ruling O-10 (a).

### Navigation identities (H-69)

- **Asks:** when a `NavigationStack`'s pushed screen is a new one, which `navigationDestination(for:)` a pushed
  value finds, and what a split does with its columns' state when its size class turns compact (`navident.swift`,
  `navident.out`; a `@main` program built alone with `-parse-as-library`, laid out as `navpath.swift` in
  `Navigation path and view destinations`). Each destination stamps a `@State` with a serial when SwiftUI makes it,
  holds a counter the probe writes 4 through a closure its body leaves behind, and logs `onAppear`, `onDisappear`
  and the start and cancellation of a `.task`. Case 1 holds `[1]`, writes the counter, and replaces 1 with 2 in one
  action: `ints = [2]`, `ints[0] = 2`, `removeLast()` and `append(2)` together, and for a `NavigationPath`
  `path = NavigationPath([2])` and the same pair; with controls for the same value written again, a buried value
  replaced under an unchanged top (`[1, 2]` to `[3, 2]`) and one value at two depths. Case 2 pushes a `Circle`, a
  subclass of a `Hashable` class `Shape`, with `navigationDestination(for: Shape.self)`: appended to a
  `NavigationPath` as a `Shape` and as a `Circle`, held by a typed `[Shape]` path, and followed from
  `NavigationLink(value: circle as Shape)` in a `List` row; then with `Circle` registered and a `Shape` pushed.
  Case 3 registers `String` on the root and on the screen for `1`, and pushes a string over that screen; then on
  that screen alone, pops it, and pushes a string from the root. Case 4 writes `.compact` and then `.regular` to a
  three-column `NavigationSplitView`'s `horizontalSizeClass`.
- **Answers:** a pushed screen is its place on the path, not its value. Replacing the value at a place, on top or
  buried, by any of the writes above keeps the screen: the same stamp, the counter still 4, the body drawing the
  new value, no `onAppear` or `onDisappear`, and the `.task` neither cancelled nor started again. Only a screen
  taken off with a frame drawn before the next push is a new one (`navpath.out`, case F). One value at two depths
  is two screens, each with its own state. A destination is found by the static type the value was pushed as, not
  its dynamic type: a `Circle` pushed as a `Shape` (appended, in a `[Shape]` path, or from the link) shows the
  `Shape` destination, and one appended as a `Circle` shows none; with only `Circle` registered, a `Circle` pushed
  as a `Shape` shows none. Of two registrations of one type, the one closest to the root is used, and SwiftUI warns
  ("A navigationDestination for “Swift.String” was declared earlier on the stack. Only the destination declared
  closest to the root view of the stack will be used."). A popped screen's registration answers nothing: a string
  pushed from the root after the screen that declared `String` went shows no destination. A split on macOS does not
  collapse for a compact size class: its three columns stay drawn, each with its state, so the collapse is not
  measured here.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-24.
- **Was:** written here.
- **Cited by:** `Sources/TUINavigation/Views/NavigationStack.swift`,
  `Sources/TUINavigation/Views/NavigationCoordinator.swift`, `Sources/TUINavigation/Views/PushedNavigationValue.swift`; `Tests/TUINavigationTests/NavigationScreenStateTests.swift`,
  `Tests/TUINavigationTests/NavigationDestinationLookupTests.swift`; H-69 in the maintainers' working notes
  (`plan/hunt-1120/HUNT-QUEUE.md`).

### Traits through layers and menus (H-63)

- **Asks:** whether a trait written on a view survives a wrapper written after it, for `.overlay { }`,
  `.background { }`, `.contextMenu { }`, `.clipped()`, `.clipShape(Rectangle())` and `.mask { }`, with no wrapper
  and `.padding(0)` as controls (`traits.swift`, `traits.out`, built with `common.swift`). A z-index: which colour
  of `ZStack { Color.red.zIndex(1).<wrapper>; Color.green }` is on top. A tag: which row of a `List(selection:)` of
  `Text(…).tag(n).<wrapper>` rows the table shows selected for the selection 2, and the selection after the table
  selects its first row, with untagged rows as the control. A row badge: the inked pixels where
  `Text("Inbox").badge(7).<wrapper>` draws its badge in a `List`, against a plain row. A `Picker` option's tag: the
  `.menu` pop-up's selected item for the selection 2, and the selection after choosing the first item, with
  untagged options as the control. A spacer's spacing preference (none): how wide
  `HStack { box; Spacer(minLength: 0).<wrapper>; box }.fixedSize()` is, against a zero-wide colour between the
  boxes. A layout priority: the widths `.layoutPriority(1).<wrapper>` on the first of two 20-character texts in 30
  characters gives them.
- **Answers:** every one of the six wrappers keeps every trait, exactly as no wrapper and `.padding(0)` do: red
  is on top, the second row shows selected and selecting the first writes 1, the badge is drawn, and the picker
  shows "Two" and writes 1. Untagged rows and options show no selection and write none. The spacer keeps its
  preference through each (the row is 20 points, the two boxes touching, where the control's is 36), and the
  priority survives each (20 and 9 characters), where `.padding(0)` loses it (15 and 14), as the `Layout priority`
  folder found.
- **What TUI does with it:** each of the six conforms to `SingleContentWrapper`, so a z-index, a tag, a row badge,
  a layout priority and a spacing preference written inside one are its own
  (`Sources/TUIFoundation/Modifiers/OverlayModifier.swift` and the five beside it).
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-23.
- **Was:** written here.
- **Cited by:** `Sources/TUIFoundation/Modifiers/OverlayModifier.swift`,
  `Sources/TUIFoundation/Modifiers/BackgroundLayerModifier.swift`,
  `Sources/TUIFoundation/Modifiers/ContextMenuModifier.swift`, `Sources/TUIFoundation/Modifiers/ClippedModifier.swift`,
  `Sources/TUIFoundation/Modifiers/ShapeClipModifier.swift`, `Sources/TUIFoundation/Modifiers/MaskModifier.swift`;
  `Tests/TUIListsIntegrationTests/TraitsThroughLayersTests.swift`.

### A control at opacity zero (H-68b)

- **Asks:** whether a button drawn at a low opacity takes a click, and whether Tab stops on a control at opacity
  zero (`faded.swift`, `faded.out`; after `Layers over a control (H-68)`, whose last case found a button at
  `.opacity(0)` takes no click). A press and a release are posted at the centre of a bordered and a plain button
  under `.opacity(x)` for `x` from 0 to 0.5, under an ancestor's `.opacity(0)`, under `.opacity(0).opacity(1)`,
  under two `.opacity(0.1)`s, and faded out by an animation. Tab is sent from a text field to a text field, a
  `.focusable()` view and a bordered button at opacity 1 and 0, with `@FocusState` reporting where it went.
- **Answers:** a button takes no click under an `.opacity(_:)` of 0.0208 or less, and takes it from 0.0209 up (the
  cut is consistent with 1/48), with both button styles. The test is each modifier's own value, not the product:
  `.opacity(0).opacity(1)` takes none, `.opacity(0.1).opacity(0.1)`, 0.01 in all, takes the click. An ancestor's
  `.opacity(0)` and an animated fade to 0 take it away too. Tab is not affected: it still stops on a text field and
  a `.focusable()` view at opacity 0, as at 1. A bordered button is no Tab stop at either opacity, with Full Keyboard
  Access off (as on the machine it ran on).
- **What TUI does with it:** a view under an `.opacity(_:)` below 1/48 takes no clicks, as under
  `.allowsHitTesting(false)`, and keeps its place in the focus ring
  (`Sources/TUIFoundation/Modifiers/OpacityModifier.swift`).
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-23.
- **Was:** written here.
- **Cited by:** `Sources/TUIFoundation/Modifiers/OpacityModifier.swift`,
  `Sources/TUI/TUI.docc/Articles/AppearanceAndColors.md`; `Tests/TUIAppTests/FadedControlClicksTests.swift`.

### Aspect ratio past its space (H-65)

- **Asks:** what SwiftUI lays out under `.aspectRatio(_:contentMode:)` where a fill is larger than its space, and
  how wide a column is that holds a title over a fitted view at a stated height (`aspect.swift`, `aspect.out`;
  top-level code, the harness of `Flexible frames/ideal-placed.swift`; one point stands in for a cell, and a ratio
  of 2 for a square in cells twice as tall as they are wide). A `GeometryReader` under `.aspectRatio(2,
  contentMode: .fill)` in a frame 40 by 5, in the same frame aligned `.topLeading`, as the root of a 40 by 5
  window, and in a frame 10 by 20; and `VStack(spacing: 0) { title; fitted }` offered 80 by 24, beside a box in a
  row, and under `.frame(height: 24)`.
- **Answers:** a fill is laid out at the fill's size, not the space's: 40 by 20 in the 40 by 5 frame, 40 by 20 in the
  10 by 20 one. The aspect view reports that size, and what places it decides where it sits: a frame centres it
  (y −7.5, x −15), a `.topLeading` frame and the window's root put it at the origin. The column gives the title its
  line and the fitted view the 23 left, where it is 46 by 23, and the column is 46 wide, in a row and under a
  stated height alike; the box beside it starts at column 46.
- **What TUI does with it:** a fill past its space is laid out at the fill's size and cut to the space about its
  centre, where a frame centres it (`Sources/TUIFoundation/Modifiers/AspectRatioLayout.swift`). A column measures a
  child whose width follows its height in the share of the height it draws it in
  (`Sources/TUIFoundation/Views/StackFillingChild.swift`).
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-25.
- **Was:** written here.
- **Cited by:** `Sources/TUIFoundation/Modifiers/AspectRatioLayout.swift`,
  `Sources/TUIFoundation/Views/StackFillingChild.swift`; `Tests/TUIFoundationTests/AspectRatioLayoutTests.swift`.

### Style nesting and label colours (H-79)

- **Asks:** what style a control gets when it sits inside a custom style's own configuration content (hunt FSTY-3),
  and what colour a borderless button's label is drawn in, spelled as a string and as a view (FSTY-6)
  (`nesting.swift`, `nesting.out`). Each custom style's body records its tag, prefixed by the tags of the styled
  bodies around it, so a nested control drawn in the style records the tag twice. The kinds are `GroupBox`, `Label`,
  `LabeledContent`, `Toggle`, `Button` (and a primitive style), `ProgressView`, `ControlGroup`, `Form` and
  `DisclosureGroup`; the `GroupBox` and `Label` cases also nest under two styles, restate the style on the inner
  control, and draw a fresh control in the style's body. The colour is the drawn pixel farthest from the white
  background, for `.borderless`, `.plain`, `.automatic` and `.link`, with a string, a `Text` and a `Label` label.
- **Answers:** a control in a custom style's configuration content draws as the style outside the custom one would,
  exactly as `X(configuration)` and a fresh control in the style's body do: the default under one style ("A"), the
  next style out under two ("Q QA"), and the default when the inner style builds `X(configuration)` ("P PA"). A style
  stated on the inner control reaches it ("A AB", "A AA"). Every kind probed agrees. A borderless button's label is
  one colour whichever way it is spelled: the secondary tier (0.57 grey, as `Text.foregroundStyle(.secondary)`),
  and the tint once one is stated (`.tint(.red)` red, `.tint(.accentColor)` the accent); `.plain` and `.automatic`
  are the primary ink and `.link` the link blue, for every spelling. The window was not key (the probe's process
  could not activate), but the accent itself resolved to its blue there. No iOS simulator was installed, so iOS is
  unmeasured.
- **What TUI does with it:** the style chain's pop covers a style's whole body, configuration content included, as
  here (`Sources/TUIFoundation/Styles/StyleChain.swift`). A borderless button's two spellings now draw alike, in the
  accent, the owner's ruling (2026-11-21, O-17) and what TUI's borderless style documents; a disclosure header keeps
  the secondary tier with an appearance of its own.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-28.
- **Was:** written here.
- **Cited by:** `Sources/TUIFoundation/Styles/StyleChain.swift`, `Sources/TUIFoundation/Styles/ButtonStyle.swift`;
  `Tests/TUIFormsTests/GroupBoxTests.swift`, `Tests/TUIFoundationTests/LabelStyleTests.swift`,
  `Tests/TUIPresentationTests/ButtonTests.swift`.

### Calendar and clock locales (H-74)

- **Asks:** what a graphical `DatePicker` spells its month and weekdays in, and which weekday it starts on, as
  `\.locale` and `\.calendar`'s own locale vary (`calendar.swift`, `calendar.out`): it reads the `NSDatePicker`
  SwiftUI made (its locale, its calendar, that calendar's locale and first weekday) and OCR of what it drew, for
  2026-10-15. And which digits and separators the clock faces use outside English (`clocks.swift`, `clocks.out`):
  `SystemFormatStyle.Timer` and `.Stopwatch` read back through `format(_:)`, and `Text(timerInterval:pauseTime:)`
  and `Text(_:style: .timer)` drawn and compared, pixel for pixel, with `Text(verbatim:)` of each candidate, under
  `de_DE`, `fi_FI`, `ar_SA`, `hi_IN@numbers=deva`, `ar_EG`, `fa_IR`, `af_ZA` and `lt_LT`.
- **Answers:** `\.locale` decides the calendar's names and first weekday, whatever the calendar's own locale says:
  under `de_DE` the picker reads "Okt. 2026" from Monday with the default calendar, an `en_US`-localed one, one with
  no locale, one localed as the system is, `Calendar.current` and `.autoupdatingCurrent`; `en_US` over a
  `de_DE`-localed calendar reads "Oct 2026" from Sunday. The picker's calendar is `\.calendar` with its locale
  replaced by `\.locale`, and a first weekday set on the calendar explicitly survives that (4 under both locales),
  as it does through Foundation's `Calendar.locale` setter. Every clock face is `Duration.TimeFormatStyle` in
  `\.locale`, its leading field never grouped: the locale's digits, time separator, decimal separator and padding
  (`1.02.05` in `fi_FI`, `١:٠٢:٠٥` in `ar_SA`, `१:०२:०५` in `hi_IN@numbers=deva`, `01:02:05` in `af_ZA`; a
  stopwatch's `00:05,25` in `de_DE`), and `1000:00:00`, not `1,000:00:00`, for a 1000-hour timer. Both `Text`
  initialisers draw what the format styles write.
- **Ran:** macOS 15.8.3 (system locale `en_AU@rg=uszzzz`), Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK,
  2026-11-28. The two programs have `@main` and are built alone (`swiftc -parse-as-library`); the clock probe's
  pixel comparisons are exact, so a run on another Mac may print "no candidate matched" where fonts differ.
- **Was:** written here.
- **Cited by:** `Sources/TUIPickers/Styles/GraphicalDatePickerStyle.swift`,
  `Sources/TUIStrings/Formatting/ClockSpelling.swift`; `Tests/TUIPickersTests/GraphicalDatePickerLocaleTests.swift`,
  `Tests/TUIFoundationTests/ClockSpellingTests.swift`.

### Symbol variants on varied names (H-75)

- **Asks:** which symbol SwiftUI draws for `Image(systemName: base).symbolVariant(v)` when `base` already carries
  a variant component, and which components a miss drops (`variants.swift`, `variants.out`; a program alone,
  `@main`, built with `-parse-as-library`). SwiftUI shows no resolved name, so each case is drawn by an
  `ImageRenderer` at 32 points and its pixels compared with every name the case could mean, each drawn plainly:
  the stem with every subset of slash, an enclosure and fill, in SF Symbols' order. `NSImage(systemSymbolName:)`
  says which of those names exist.
- **Answers:** a variant is appended to the name as written, never merged with the name's own components:
  `bell.fill` + `.slash` draws `bell.fill` (`bell.slash.fill` ships), `heart.circle` + `.slash` draws
  `heart.circle`, `star.fill` + `.circle` draws `star.fill`, `bell.fill` + `.fill` draws `bell.fill`. A miss
  falls back by dropping the enclosure and keeping the rest: `person` + `.square.fill` draws `person.fill`,
  `person` + `.slash.circle` draws `person.slash`, `star` + `.slash.square.fill` draws `star.slash.fill`.
  `speaker.wave.2` + `.slash` draws `speaker.wave.2`, as no slashed cut of it ships.
- **What TUI does with it:** appends to the name as written, as SwiftUI does
  (`Sources/TUIFoundation/SFSymbols/SymbolVariants.swift`). On a miss it draws the name as written, with none of
  the variant, so `person` + `.square.fill` draws `person` where SwiftUI draws `person.fill`: a difference put to
  the owner (H-75), not yet decided.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-28.
- **Was:** written here.
- **Cited by:** `Tests/TUIFoundationTests/SymbolVariantsTests.swift`.

### Nested sidebar tab views (H-91)

- **Asks:** what a `.sidebarAdaptable` `TabView` nested in a tab of another `TabView` draws of the outer one's
  toolbar and sidebar accessories (`nested.swift`, `nested.out`; a `@main` app with one `WindowGroup`, built alone
  with `-parse-as-library`). Each marker is a `Text` over an AppKit view that says where it is drawn: in the window's
  toolbar, or at an x from the window's left edge, the outer sidebar's at 8 to 16 and the inner one's at 149 to 157
  where both are drawn. Cases 1 to 3: `.toolbar { ToolbarItem { OUTER } }` on an automatic outer tab view, on its
  tab's content (the inner tab view) and on a sidebar-adaptable outer tab view, with `INNER` in a `.toolbar` on the
  inner tab's content. Cases 4 to 9: `tabViewSidebarHeader`, `…Footer` and `…BottomBar` on the inner tab view alone
  (the control), on a sidebar-adaptable outer one alone, on both, on an automatic outer one, the inner one setting
  only a header, and the outer one with a tab selected that holds no tab view.
- **Answers:** both toolbars are in the window's at once, OUTER and INNER, in all three placements. A nested
  sidebar tab view draws the outer one's header, footer and bottom bar as its own, each that it does not set itself:
  with the outer one's alone, each is drawn twice, once in each sidebar; set on both, each sidebar draws its own;
  with only the inner one's header, the inner sidebar draws that header and the outer one's footer and bottom bar.
  An automatic outer tab view draws no sidebar, and the inner one draws the accessories written on the outer.
  `.contentToolbar(for: .tabViewSidebar)` (iOS 18.4 and visionOS 2.4) and `tabViewBottomAccessory` (iOS 26) are
  unavailable on macOS, so neither is measured.
- **What TUI does with it:** a sidebar tab view leaves its header, footer, bottom bar and content toolbar to its
  tabs' content under a key no stamp compares, and one nested there draws each it sets none of
  (`Sources/TUITabs/Views/TabViewSidebarAccessories.swift`); the content toolbar by analogy, unmeasured. A window
  toolbar's items join the window's bars from anywhere in the page, as they did.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-28; twice, the same.
- **Was:** written here.
- **Cited by:** `Sources/TUITabs/Views/TabViewSidebarAccessories.swift`, `CHANGELOG.md`;
  `Tests/TUIListsIntegrationTests/NestedSidebarTabViewTests.swift`; H-91 in the maintainers' working notes.

### Slider keyboard and wheel increment (H-28)

- **Asks:** how far one Right arrow, one Left arrow and one scroll-wheel notch move a step-less
  `Slider(value:in:)` (hunt CTRLS-4), and whether that depends on the range or the slider's width
  (`sliderstep.swift`, `sliderstep.out`). Each case hosts one slider in a key window, its value at the middle of
  its range, makes its `NSSlider` the first responder and sends the arrows through the window as the keyboard
  would, then a one-line wheel event to the `NSSlider`'s `scrollWheel(with:)`. Ranges `0...100` (200 and 400
  points wide), `0...1`, `0...255`, `-1...1` and `20...20_000`.
- **Answers:** an arrow moves the value by a twentieth of the range, whatever the range and the width: 50 to 55 on
  `0...100` at both widths, 0.5 to 0.55, 127.5 to 140.25, 0 to 0.1, 10,010 to 11,009; Left brings it back. SwiftUI
  backs the slider with an `NSSlider` over `0...1` (continuous, no tick marks, no `altIncrementValue`), so the step
  is AppKit's 0.05 of that. The wheel notch moved nothing.
- **What TUI does with it:** a slider with no `step:` moves by a twentieth of its range for Shift+arrow and a Shift
  wheel notch (or a cell where a cell is more), and by one cell of its track for a plain arrow key, ◀/▶ press and
  wheel notch: a deliberate deviation, as a twentieth jumps several cells of a terminal track (owner, 2026-11-28;
  `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md`, V10). TUI's wheel steps a slider, as it
  does every control with a value.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-28. Built alone
  (`swiftc -parse-as-library`).
- **Was:** written here.
- **Cited by:** `Sources/TUINumericControls/Views/_SliderCore.swift`;
  `Tests/TUINumericControlsTests/SliderContinuousStepTests.swift`.

### Slider and stepper value outside the range

- **Asks:** whether showing a `Slider` or a `Stepper` over a value outside its range writes the value back
  (`outsiderange.swift`, `outsiderange.out`). One window holds a slider over 95 in `0...0.1`, the same with a step,
  one over NaN and a stepper over 12 in `1...10`, each through a binding that records its writes. Then the sliders'
  range grows to `0...200`, and the stepper is clicked.
- **Answers:** nothing is written, by being shown or by the range's change: the slider then draws 95 where it is in the
  new range, and NaN at the start. The stepper's first click writes 9, one down from its bound.
- **What TUI does with it:** the same. A key, the wheel or an arrow starts from the nearer bound.
- **Ran:** macOS 15.8, Xcode's `swiftc`, 2026-12-24. Built alone (`swiftc -swift-version 5`).
- **Was:** written here.
- **Cited by:** `Tests/TUINumericControlsTests/ValueOutsideTheRangeTests.swift`.

### Covered navigation root (NAV-HIDDEN)

- **Asks:** what a `NavigationStack` does with its root while a screen is pushed over it, when something the root
  reads changes (`covered.swift`, `covered.out`; a `@main` program built alone with `-parse-as-library`). The
  root's body reads an observed model's `count` and a `@State` of its own, lists five `NavigationLink(value:)` rows
  whose labels log their bodies, and builds its `navigationDestination(for:)` screen from the two values it read.
  With a screen pushed, `count` is written (the second time to the value it has), the root's `@State` is written
  through a closure its body left, and the pushed screen's own `@State` is written; then the screen is popped and
  another pushed. Case D is the same with the rows in an eager `VStack` rather than a `List`; case C writes the
  same with nothing pushed.
- **Answers:** a covered root's body runs when what it read changes, as an uncovered one's does, and the pushed
  screen is built again from the destination that run declared: it shows the new `count` and the new `@State` at
  once. A write of the same value runs the root's body and not the screen's. The covered root's rows are not
  evaluated while it is covered when they are a `List`'s (they run when the root is uncovered, with what changed),
  and are when they are an eager `VStack`'s: there each changed row's body runs, covered or not. A write to the
  pushed screen's own state runs only the screen's body.
- **Asks, too** (`covered-lazy.swift`, `covered-lazy.out`, 2026-11-30, for A-NAVHIDDEN-1): the same with the rows
  in a `ScrollView { LazyVStack }` (case E), a one-column `Table`'s cells (F) and a `ScrollView { LazyVGrid }` (G):
  a screen pushed, `count` written twice, the screen popped; case H writes `count` with nothing pushed.
- **Answers, too:** a covered `Table` is as a covered `List`: its cells are not evaluated while covered, and run
  on the pop. A covered `LazyVStack` and `LazyVGrid` are not: their changed rows run while covered, as with
  nothing pushed, and not again on the pop. TUI draws no rows of any covered lazy container (A-NAVHIDDEN-1 (b));
  for the lazy stacks and grids that is a deliberate deviation.
- **Asks, third** (`covered-middle.swift`, `covered-middle.out`, 2026-12-22): the same of a pushed screen that is
  itself covered. The root pushes a middle screen, which reads the model's `count` and a `@State` of its own and
  builds its `navigationDestination(for: String.self)` screen from the two; that screen is pushed over it, and the
  same writes are made (case E). Case F has the root declare the destination, and the middle screen declare nothing.
- **Answers, third:** a covered middle screen is as a covered root. Its body runs when what it read changes, and
  the screen over it is built again from the destination that run declared, showing the new `count` and the new
  `@State` at once; a write of the same value runs the bodies under the top screen and not the top's. Where the
  root declares the destination, the covered middle's body still runs for what it reads, and the top screen is
  built again only for what the root captured. TUI draws its covered screens off-screen for this, as it does its
  covered root, on the frames where what they read has changed.
- **Asks, fourth** (`covered-appearance.swift`, `covered-appearance.out`, macOS 15, Xcode 26's Swift, 2026-12-24):
  whether a covered screen is said to have disappeared. The root, a middle screen and a top one each log
  `onAppear`, `onDisappear` and their `.task`'s start and cancellation, while each is pushed and popped.
- **Answers, fourth:** no. Neither the root nor the middle says it disappeared when it is covered, or appeared when
  it is uncovered, and neither's task is cancelled: a screen's is, and it disappears, when it is popped. As in TUI.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-29 (`covered-lazy`
  2026-11-30; `covered-middle` on macOS 15, 2026-12-22, its toolchain not noted).
- **Was:** written here.
- **Cited by:** `Tests/TUIIntegrationTests/NavigationHiddenRootTests.swift`,
  `Tests/TUINavigationTests/NavigationCoveredScreenTests.swift`,
  `Sources/TUINavigation/Views/NavigationStack+Screens.swift`,
  `Documentation/Historical/Performance/The root under a pushed screen (NAV-HIDDEN).md`,
  `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md`.

### Type select by a row's text (HUNT-TYPESELECT)

- **Asks:** what text a focused `List(selection:)` finds a row by when the user types, for rows that are not a plain
  `Text`, and how its type select treats repeats, case, accents, sections, a disabled row and a `Table`'s columns
  (`typeselect.swift`, `typeselect.out`; a `@main` program built alone with `-parse-as-library`). Each case sets the
  selection, sends keys through AppKit's route for a key window (as `appfb.swift` does) a second and a half apart
  unless said, and prints the selection after each. The rows of the first list, each tagged with its name: a `Text`,
  a `Button`, a `Label` with an SF Symbol, a `Toggle`, an `HStack` of an `Image` and a `Text`, one of the `Text`s "42"
  and "foxtrot", a `Picker`, a `Menu`, a `Link`, one of a bullet `Text` and a `Text`, then `Text`s "Kilo", "émile",
  "Ölberg", "日本" and a `.disabled(true)` "xenon".
- **Answers:** a `Button`, a `Label`, a `Toggle`, a `Picker`, a `Link` and the stack that begins with an `Image` are
  found by their titles' first letter; the stack of "42" and "foxtrot" by `4` and not by `f`; the `Menu` not by its
  title's letter, nor the stack that begins with a bullet `Text` by the letter after the bullet. Case is set aside
  (`k` finds "Kilo"), and so are accents, in the row and in what is typed: `o` finds "Ölberg", and `é` finds "echo"
  ahead of "émile". `日` finds "日本"; `x` finds the disabled row. The same letter typed again a tenth of a second apart
  does not cycle (`b b b` stays on "banana": the prefix "bbb" names no row); a second and a half apart each `b` goes
  on to the next row starting with it. Matching wraps round, and with no selection the first letter finds the first
  row with it. Section headers ("Quebec", "Romeo") are not found by their letters. A `Table` of two columns finds a
  row by either column: the first row after the cursor any of whose columns starts with the prefix (`p` finds the row
  whose city is "Paris"; from the last row, `b` finds the first row by its city "Bonn" ahead of the second by its
  name "bravo"), and by a column's start only (`l`, inside "alpha", "charlie" and "Oslo", moves nothing).
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-11-30.
- **Was:** written here.
- **Cited by:** `Sources/TUIFoundation/Focus/TypeSelectingFocusHandler.swift`,
  `Tests/TUIListsIntegrationTests/ListTypeSelectRowTextTests.swift`,
  `Documentation/Historical/Lists, tables and tabs/Moving through a list - type select, Home and End.md`.

### Stacked presentations (HUNT-PRESENT)

- **Asks:** what macOS does with presentations stacked inside a sheet (`stacked.swift`, `stacked.out`; a `@main`
  program built alone with `-parse-as-library`). A page presents an outer sheet whose content presents an inner
  sheet, an alert, a confirmation dialog and a popover, each on a flag of an `ObservableObject`; both sheets log
  `onDismiss`, and each content logs `onAppear`, `onDisappear` and a serial its `@State` took when it was made. The
  steps: the outer sheet, then the inner; the outer flag set false while the inner is up; the outer presented again
  with the inner flag as it was left; both flags false in one change; the outer set false while the alert is up,
  then while the confirmation dialog is up, then while the popover is up, each presented again after; the inner
  sheet and the alert asked for in one change, with the alert written after the sheet and, in a second outer
  content, before it.
- **Answers:** the outer sheet dismissed while the inner one is up takes the inner with it: the inner's `onDismiss`
  runs, then the outer's, then the inner content disappears, then the outer's; the inner flag is left true, and the
  outer presented again presents the inner again, each with new `@State`. (Both flags set false in one change, the
  inner's `onDismiss` and `onDisappear` come before the outer's, but how the two pairs interleave differs from run to
  run.) Dismissed while an alert or a confirmation
  dialog is up, the outer sheet takes it with it and sets its flag false, so presented again it comes back alone.
  (A popover's flag stays true, and it disappears only when the outer is presented again.) An inner sheet and an
  alert asked for in one change: the sheet is presented, whichever modifier is written first, and the alert waits,
  to be presented once the sheet is dismissed.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc`, the macOS 26.2 SDK, 2026-12-01.
- **Was:** written here.
- **Cited by:** `Sources/TUIFoundation/Environment/LifecycleManager+DisappearOrder.swift`,
  `Sources/TUIFoundation/Focus/FocusManagerPresentedSection.swift`,
  `Sources/TUIFoundation/Modifiers/PopoverPresentationModifier.swift`,
  `Sources/TUIPresentation/Modifiers/AlertHold.swift`,
  `Sources/TUIPresentation/Modifiers/ModalPresentationModifier.swift`,
  `Tests/TUIIntegrationTests/AlertClosedWithItsSheetTests.swift`,
  `Tests/TUIListsIntegrationTests/AlertWaitsForSheetTests.swift`,
  `Tests/TUIIntegrationTests/DisappearOrderTests.swift`,
  `Tests/TUIIntegrationTests/InnerSheetOnDismissWithHostTests.swift`,
  `Tests/TUIIntegrationTests/PopoverClosedWithItsSheetTests.swift`.

### Escape in a focused list or field (HUNT-ESCAPE)

- **Asks:** what Escape does to a focused `List` or `Table` that has a selection, and to a focused `TextField` that
  holds text, and whether the key goes on to an `.onExitCommand` around them, as a page's "back"
  would hear it (`listescape.swift`, `listescape.out`; a `@main` program built alone with
  `-parse-as-library`, `CONTENT` naming the case: `multi`, a `List` bound to a `Set`; `single`, one bound to an
  `Optional`; `table`, a `Table` bound to a `Set`; `field`, a `TextField`). The list is made first responder and two
  rows selected (one for `single`), or the field made first responder, then Escape is sent through AppKit's route
  for a key window twice, half a second apart.
- **Answers:** nothing the focused view holds changes: the selection stays `[1,2]` (or `2`), the field keeps "abc"
  and the focus, and each Escape goes on to the exit command around it (1, then 2). So SwiftUI's `List` and `Table`
  do not clear a selection on Escape, as TUI's multi-selection `List` and `Table` did until the owner's ruling
  HE-LISTESC (2026-12-05) made them keep it and let the key go on (`ItemListHandler.handleEscapeKey()`), nor does a
  `TextField` keep the key.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-12-05.
- **Was:** written here.
- **Cited by:** `Sources/TUILists/Focus/ItemListHandler.swift`.

### Editor scroll through an app write (HUNT-EDITOR-WRITES)

- **Asks:** where a text view's scroll goes when the app edits its text above, below or across what is on screen
  (`editorscroll.swift`, `editorscroll.out`; a `@main` program built alone with `-parse-as-library`). Part 1: an
  `NSTextView` in an `NSScrollView`, TextKit 1 and 2, 100 lines, line 40 the first visible and the caret on line 45,
  then a `textStorage` edit: 3 lines put in at the start or just above line 40, 3 lines taken above, 3 put in below
  the caret, 3 appended. Part 1b: the caret on the last line visible and 3 lines put in at the start, so the edit
  carries it below the visible rect. Part 2: SwiftUI's `TextEditor(text:)`, placed the same way through the
  `NSTextView` it hosts, the app writing the `@State`.
- **Answers:** the scroll stays where it was in points: the first visible line is line 40 after every edit, so the
  lines put in above push what the person was reading down, and the clip view's origin never moves. A caret the edit
  carries off the screen (Part 1b, line 53 to 56) is not followed. SwiftUI's `TextEditor` keeps its scroll the same
  way, its caret going to the end of the text as `SELECTION-REPLACE` Part 3 measured, unfollowed. TUI's editor keeps
  its top line too, and follows a caret carried off the screen, as it follows the caret after anything but the wheel.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-12-06.
- **Was:** written here.
- **Cited by:** `Documentation/Historical/Text, editing and the clipboard/Text fields and the wrapping editor.md`
  (EDITOR-REWRAP).

### Editor undo through an app write (EDITOR-UNDO)

- **Asks:** what a `TextEditor(text:)`'s and a `TextField(text:)`'s undo does after the app writes the text they are
  bound to (`appwriteundo.swift`, `appwriteundo.out`; a `@main` program built alone with `-parse-as-library`, each
  case run in a child process of its own so a raise ends only that case). "ONE TWO THREE", with "abc" typed at its
  end and "xyz" at its start through the hosted text view (two steps); then the app replaces "TWO" with "2"
  (between the steps), puts ">> " at the start (before both), replaces the text whole, or makes the same middle edit
  while another field has the focus; or an `onChange` upper-cases each letter as it is typed; or one undo comes
  first and the redo after the app's edit. Undo and redo are sent as ⌘Z and ⇧⌘Z are, up the responder chain.
- **Answers:** the editor's steps are its `NSTextView`'s, in the window's undo manager (the one `\.undoManager` is),
  and stay through the app's write, which is no step of its own; the upper-casing `onChange` is taken into the
  typing's step (one undo takes "ABC" away, the redo puts "ABC" back). But the steps keep their places in UTF-16
  units: after the edit at the start an undo took ">> " away instead of "xyz", after the middle edit the second undo
  raised (`NSRangeException`, range {13, 3} of a 14-unit string) and ended the app, and after the text was replaced
  whole the undo made "laced" of "replaced". A redo after an edit it does not reach makes its edit again. The field's
  steps are its field editor's, in an undo manager that is not the window's: the app's write is a step there, its
  undo changes the field and never the bound text, even after the field ends editing, and the focus leaving takes
  every step away. TUI's field and editor follow the owner's model instead (ruling EDITOR-UNDO, T18): a write in the
  update of the typing is folded into its step, one the app registered a step of its own for is that step, one under
  `Transaction.preservesTextUndo` keeps the steps, moved around it, and any other is a barrier undo stops at.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-12-06.
- **Was:** written here.
- **Cited by:** `Sources/TUITextInput/Focus/TextUndoHistory+AppWrite.swift`,
  `Tests/TUITextInputTests/TextUndoAppWriteTests.swift`, `Documentation/Historical/Text, editing and the
  clipboard/Text fields and the wrapping editor.md`, `Documentation/SwiftUI parity/Deliberate deviations from
  SwiftUI.md` (T18).

### Modified sections (SECTION-WRAPPERS)

- **Asks:** whether a `Section` with a modifier on it is still a section to the containers that read one, and whether
  the modifier reaches its parts. `modified.swift` (`modified.out`; a `@main` program built alone with
  `-parse-as-library`) writes a section with a header, two views and a footer, beside one loose view, under
  `.foregroundStyle`, `.tint`, `.disabled`, `.padding`, `.opacity`, `.font`, the stack
  `.foregroundStyle(.red).disabled(true).tint(.blue)`, and as the rows of a `ForEach` each under `.foregroundStyle`;
  it reads what `Group(sections:)` hands its transform and how many `NSTableView` rows a `List` of each makes.
  `menus.swift` (`menus.out`, built the same way) writes the same modifiers on a section in a `CommandMenu` and
  reads back the `NSMenu` SwiftUI made.
- **Answers:** a modifier never stops a section being one. `Group(sections:)` hands over two sections in every case,
  the modified one with one header, two content views and one footer, as the bare one; a `List` makes five rows of
  each (the loose view, the header, the two views, the footer), nine of the loop; a menu sets each off between
  separators under its header item. The modifier reaches each part: under `.disabled(true)`, alone or in the
  stack, each of the section's menu items is disabled, and in the loop only the one section's.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-12-06.
- **Was:** written here.
- **Cited by:** `Sources/TUIFoundation/Views/SectionWrapping.swift`, `Tests/TUIListsTests/SectionWrapperTests.swift`,
  `Tests/TUITestSupport/SharedFixtures/SectionWrapperCases.swift`, `Tests/TUIMenusTests/MenuSectionTests.swift`.

### Modified groups (GROUP-WRAPPERS)

- **Asks:** whether a modifier written on a `Group` of two views reaches each member, so the container round the
  group still has two children, or makes the group one view; and, for a modifier that does something besides draw,
  whether it does it once for the group or once for each member. `groups.swift` (`groups.out`; a `@main` program
  built alone with `-parse-as-library`) writes some seventy modifiers in turn on `Group { a; b }` in an
  `HStack(spacing: 30)` and reads the frames of `a` and `b`; writes the list-row modifiers (and a few others) on it
  in a `List` and counts the `NSTableView` rows; and counts what a preference written on the group reduces to,
  `onPreferenceChange` and `onGeometryChange` calls, sheets and alerts presented (beside the same on one view),
  popovers shown and toolbar items made.
- **Answers:** nearly every modifier reaches each member: `a` and `b` stay side by side 30 points apart, and a
  `List` makes a row of each. That holds for `.overlay`, `.background`, `.clipped`, `.mask`, `.aspectRatio`,
  `.contextMenu`, `.onHover`, `.focusable`, `.onKeyPress`, `.draggable`, `.dropDestination`, the list-row
  modifiers, `.swipeActions`, the presentation and toolbar modifiers, the preference modifiers and more. What a
  member's copy does, it does for that member: a preference written on the group is reduced from two values (a
  sum of 2), `onPreferenceChange` is called once for each member's value, a popover is shown twice and a toolbar
  item made twice. A sheet and an alert are presented once, as on one view, as `.onAppear` and `.task` fire once
  (measured 2026-09-20; `Sources/TUIView/Rendering/OnceAcrossMembers.swift`). Six make the group one view, its members
  stacked as in a `VStack`: `.focusSection()`, `.onGeometryChange` (called once, with the stack's width),
  `.onScrollVisibilityChange`, `.inspector`, `.toolbar(removing:)` and `.searchable`. `.safeAreaInset` reaches each
  member and makes each take the space it is offered, so its line reads apart rather than "members".
- **Why a sheet is once and a popover twice (asked by the owner, 2026-12-06).** The hypothesis was that SwiftUI
  applies every modifier on a group to each member, with no special case. A popover is anchored to its view's frame,
  so it shows twice, and toolbar items are gathered from each member. A sheet would then show once only because a
  window carries one sheet at a time, with the second dropped, perhaps with a runtime warning. Run with
  `OS_ACTIVITY_DT_MODE=YES` and stderr read, the probe gives **no** warning for the sheet or the alert. The only
  runtime messages were two `navigationDestination` "misplaced modifier" warnings from the layout case, which has
  no `NavigationStack`, and AppKit's note about the probe's own window count. Nothing was queued either: once AppKit
  ends the sheet shown, the window shows the same one sheet again, its content having appeared once, exactly as for
  one view. A `.constant(true)` binding re-presents it, so that is the control, not a second member's sheet. A
  binding that counts its reads is read as often on the group as on one view (sheet 2 and 2, alert 2 and 2,
  popover 5 and 5), even for the popover that then shows twice. So SwiftUI resolves the presentation's inputs once
  per modifier, and the per-member copies, where there are any, are not visible from outside. The measurements
  refute "the second sheet is dropped, with a warning". They cannot tell a sheet presenter SwiftUI keeps once by
  design from per-member presenters merged silently. The popover and toolbar results agree with plain
  distribution.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc` (Swift 6.2.4), the macOS 26.2 SDK, 2026-12-06; the stderr reading
  with `OS_ACTIVITY_DT_MODE=YES`.
- **Was:** written here.
- **Cited by:** `Sources/TUIView/Rendering/ChildInfo.swift`, `Tests/TUIListsTests/GroupWrapperTests.swift`,
  `Tests/TUIIntegrationTests/GroupWrapperWalkTests.swift`, `Tests/TUITestSupport/SharedFixtures/GroupWrapperCases.swift`,
  `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md` (W18).

### Modified Return and the default button (MODKEY-1)

- **Asks:** whether Control-, Option-, Command- and Control-Option-Return press a `.keyboardShortcut(.defaultAction)`
  button, with nothing focused and from a focused `TextField` with and without `onSubmit`, and whether Control-,
  Option- and Shift-Space press a focused `Button` (`modreturn.swift`, `modreturn.out`; MODKEY-1, 2026-12-12). A
  `@main` program, built alone with `-parse-as-library`. Keys are synthetic `NSEvent`s sent to the window, the field's
  editor made first responder where there is a field.
- **Answers:** a Return held with Control, Option or Command presses no default button and submits no field; Shift-Return
  is Return. In a field, Control-Return puts in U+2028 and Option-Return a newline, and Command-Return does nothing.
  Space, Shift-Space and Option-Space press a focused button; Control-Space does not.
- **Not answered:** what the field without `onSubmit` does with a plain Return: it pressed no default button here, but
  the field held line breaks the earlier keys had put in by then.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc`, 2026-12-12.
- **Cited by:** `Sources/TUIApp/App/InputHandler.swift`, `Tests/TUIIntegrationTests/ModifiedKeyTests.swift`.

### Table row backgrounds (TABLE-ROW-BG)

- **Asks:** whether a `Table` row on macOS can have a background of its own, for the second app built on TUI (am's
  feedback, item 6, 2026-12-13). `rowbg.swift` (`rowbg.out`) draws a two-column table whose row 1 has
  `.listRowBackground(Color.red)` on its first cell's view, then `.background(Color.red)` there instead, unselected
  and selected, and a `List` row with `.listRowBackground(Color.red)` beside them, and samples each row's pixels at
  its left edge, the middle of each column and the gap between the columns. A process started from a shell is not let
  take the key window, so each selected case is drawn again with the row views marked emphasised, for the accent
  selection a key window draws. `rowbg-tablerow.swift` (`rowbg-tablerow.out`) type-checks
  `TableRow(x).listRowBackground(Color.red)`. A `@main` program, built alone with `-parse-as-library`.
- **Answers:** the table **ignores** `.listRowBackground` on a cell: row 1 keeps its stripe, and when selected shows
  the selection, grey or accent. `TableRow` has no `listRowBackground` ("value of type 'TableRow<Item>' has no member"),
  and the SDK's interface gives `TableRowContent` no background modifier at all. A cell's `.background` fills only the
  cell's content, inset from its edges (points 41 to 181 of a column 190 wide), and is drawn over a selected row's
  highlight. A `List` row's `.listRowBackground` fills the row's whole width, and is drawn over its selection, grey or
  accent.
- **Not answered:** iOS, where a compact table is a list of its first column: no simulator runtime here.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc`, the macOS 26.2 SDK, 2026-12-13.
- **Cited by:** `Sources/TUILists/Modifiers/ListRowBackgroundReceiver.swift`,
  `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md` (V14).

### Context menu on a disabled view (Q-A)

- **Asks:** whether a secondary click presents a `.contextMenu` (two buttons and a submenu of one) on a `Text`, a
  `Button` and a `VStack` that `.disabled(true)` covers, with the menu inside the disabled scope
  (`.contextMenu { … }.disabled(true)`) and outside it (`.disabled(true).contextMenu { … }`), and in what state its
  items come up; and whether a disabled view can take the focus SwiftUI's keyboard route to a context menu needs
  (`ctxdisabled.swift`, `ctxdisabled.out`; owner question Q-A, 2026-12-14). A `@main` program, built alone with
  `-parse-as-library`. The click is a right press and release sent to the window, as in `Drags and drops on a
  disabled view (H-35)`; the menu is read when AppKit begins tracking it, and the tracking cancelled.
- **Answers:** the menu presents in every case. Inside the disabled scope its buttons come up disabled, and a
  submenu's own row stays enabled, its items disabled; outside it every item is enabled. No disabled view takes the
  focus, in either order, so no key reaches its menu.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc`, 2026-12-14.
- **Cited by:** `Sources/TUIFoundation/Modifiers/ContextMenuModifier.swift`,
  `Sources/TUIFoundation/Modifiers/MenuPopover.swift`, `Sources/TUIFoundation/Rendering/MenuSubmenus.swift`,
  `Tests/TUIMenusTests/ContextMenuDisabledTests.swift`,
  `Tests/TUIListsIntegrationTests/DisabledRowContextMenuTests.swift`.

### What a hidden view keeps (Q-B)

- **Asks:** what a `Button` inside `.hidden()` still does besides presenting a sheet: whether its `.help` tooltip
  would show under the pointer, whether its `.toolbar` item, `.navigationTitle` and a preference value it writes
  still reach the window, whether `.onAppear` and `.task` run, and whether its `.keyboardShortcut` fires, with the
  modifiers inside `.hidden()` and outside it (`hiddeneffects.swift`, `hiddeneffects.out`; owner question Q-B,
  2026-12-14). A SwiftUI app with one `WindowGroup`, run once per arrangement (`MODE=shown`, `hidden`,
  `hiddenFirst`). The pointer cannot be synthesised for AppKit's tooltip timer, so the probe asks the hosting view's
  dynamic tooltip manager the question AppKit asks on a hover.
- **Answers:** everything is kept but the tooltip: the lifecycle runs, the title, the toolbar item and the preference
  reach the window, and Command-K fires the hidden button's shortcut. The tooltip at the hidden view is none, in both
  orders, while the visible `Text` beside it keeps its own.
- **Ran:** macOS 15.8.3, Xcode 26.3's `swiftc`, 2026-12-14.
- **Cited by:** `Sources/TUIGestures/HitTestingModifier.swift`,
  `Tests/TUIAppTests/HiddenViewHelpTests.swift`.

### Room in a ZStack and over a background (ZSTACK-CLEAR)

- **Asks:** whether what is beneath shows through the cells a view leaves clear — its padding, the room a frame gives
  it, a `Spacer`, the gap between two views, a `Color.clear` — when it is a `ZStack`'s later child, and when it stands
  in front of a `.background { }` (`zstackclear.swift`, `zstackclear.out`; read from the pixels). `Padding in an overlay
  (LAUNCHER-5)/` asks the same of an `.overlay`.
- **Answers:** it shows through all of them, in both.
- **Ran:** macOS 15.8.4, Xcode 26's SDK, 2026-12-22.
- **Cited by:** `Sources/TUIFoundation/Rendering/FrameBuffer+LayerShowingThrough.swift`,
  `Tests/TUIFoundationTests/StackClearCellsTests.swift`, `Documentation/SwiftUI parity/SwiftUI compatibility guide.md`.

### Overlapping children in a stack (OVERLAP-CLEAR)

- **Asks:** whether a later child a negative spacing pulls over an earlier one covers it with the room it leaves clear,
  in a `VStack`, an `HStack`, their lazy twins, a `Grid` and a `safeAreaInset`, and by a negative padding or
  an `.offset` (`overlapclear.swift`, `overlapclear.out`; read from the pixels).
- **Answers:** the earlier child shows through it in all of them. (A `Grid`'s negative `horizontalSpacing` overlaps its
  columns; TUI holds that spacing at zero.)
- **Ran:** macOS 15.8.4, Xcode 26's SDK, 2026-12-22.
- **Cited by:** `Sources/TUIFoundation/Views/StackGlide.swift`,
  `Tests/TUIFoundationTests/OverlapClearCellsTests.swift`, `Tests/TUIGridTests/GridNegativeSpacingTests.swift`,
  `Tests/TUIChromeTests/NegativePaddingTests.swift`.

### Explicit timeline entries

- **Asks:** which of its dates a `TimelineView(.explicit(dates))` hands its content first, for lists wholly ahead,
  wholly past and across the present, of one to four dates (`explicit.swift`, `explicit.out`). Hosted in an
  `NSHostingView` in no window, so only the first evaluation is measured: nothing schedules an update there, and how
  the view moves on is taken from the schedule's documentation ("the timeline view updates its content on exactly
  those dates"). With the argument `window` the probe hosts the views in a borderless window off screen and prints
  each change as it comes; that was not run.
- **Answers:** with a date still ahead, the latest date already past, or the first date where none is past. With every
  date past, the last but one (of `t-3, t-2, t-1`, `t-2`; of four, the third; of one, that one).
- **Ran:** macOS 15.8.4, Xcode 26's `swiftc`, 2026-12-22.
- **Cited by:** `Sources/TUIFoundation/Views/TimelineView.swift`, `Tests/TUIAppTests/ExplicitTimelineEntryTests.swift`.

### Custom timeline entries

- **Asks:** when a `TimelineView` asks a schedule of the app's own for its entries, and which it hands its content, for
  one that counts from the date it is asked from (`custom.swift`, `custom.out`), in a borderless window.
- **Answers:** once, from the date the view appeared. An evaluation between two entries gets the one shown. When the
  body that makes the view runs again it asks again, from that moment, both of a schedule with other values and of one
  with equal values in a new array. The last entry is never shown: 0, 1 and 3 s shows the first two.
- **Differs:** TUI starts again only for another value, and shows the last entry too.
- **Ran:** macOS 15.8.4, Xcode 26's `swiftc`, 2026-12-23.
- **Cited by:** `Sources/TUIFoundation/Views/TimelineView+CustomSchedule.swift`,
  `Tests/TUIAppTests/CustomTimelineEntryTests.swift`.

### Date picker out of its range

- **Asks:** whether a `DatePicker(selection:in:)` whose date lies before its range writes the range's start to the
  binding when it is only shown (`pickerrange.swift`, `pickerrange.out`). Hosted in an `NSHostingView` in no window,
  laid out twice: weak evidence, since a picker in a window may do more.
- **Answers:** nothing is written: the binding's setter is not called, and the date stays a day before the range.
- **Ran:** macOS 15.8.4, Xcode 26's `swiftc`, 2026-12-22.
- **Cited by:** `Sources/TUIPickers/Focus/DatePickerHandler.swift`,
  `Tests/TUIPickersTests/DatePickerOutOfRangeTests.swift`.

### Closed menu item shortcuts

- **Asks:** whether `.keyboardShortcut` on a `Button` inside a `Menu` runs the item's action while the menu is
  closed and has never been opened. A plain button's Command-K beside the menus is the control; then Command-S for
  an item of a `Menu` in the window's content and Command-D for one in its toolbar. The keys take AppKit's route
  for a key window by hand, as the table keys probe's do.
- **Files:** `closed-menu-shortcut.swift` (`swiftc -parse-as-library`), `closed-menu-shortcut.out`.
- **Answers:** the plain button's shortcut **fires**; neither closed menu's item does. A closed `Menu`'s items
  hear no keys.
- **Ran:** macOS 15.8.4, Xcode 26's `swiftc`, 2026-12-22.
- **Cited by:** the Keyboard Shortcuts article and `Sources/TUIMenus/Views/Menu.swift`, which say so.

### Table column at a point

- **Asks:** which column `NSTableView.column(at:)` gives for a column's cells, the spacing between two columns, the
  margins and the space below the rows, in three table styles. No SwiftUI and no window: the table lays itself out.
- **Answer:** half the spacing on each side of a column is that column's; the margins, the space past the last column
  and the space below the rows are none (`-1`).
- **Ran:** macOS 15, 2026-12-23.
- **Cited by:** `Sources/TUITables/Views/Table+Menus.swift`.

### POD-COMPARE

- **Asks:** how SwiftUI decides whether a view's plain-data (POD) field changed (O-26), including `-0.0` vs `0.0`,
  `NaN`, and `EquatableView` when bitwise comparison and `==` disagree (`probe.swift`, `probe.out`, `probe-sync.out`).
- **Answers:** a view's plain data whose bytes are all defined is compared bitwise (`memcmp`), so `-0.0` after `0.0`
  redraws and `NaN` does not; `EquatableView` treats values as equal when either bitwise comparison or `==` says so.
- **Ran:** macOS 15.8.3, SwiftUI 6.5.4, 2026-11-21 (moved from `Documentation/SwiftUI parity/POD-COMPARE/`).
- **Cited by:** `Sources/TUIView/Core/EquatableView.swift`, `Sources/TUIView/Rendering/ValueHashPlan.swift`,
  `Tests/TUIIntegrationTests/PlainDataComparisonTests.swift`,
  `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md`.

### SELECTION-REPLACE

- **Asks:** what macOS text views (`TextField` and `TextEditor` / `NSTextView`) do with the text selection when the
  app replaces or edits the bound text programmatically (O-28; `probe.swift`, `probe.out`, `probe-edges.out`,
  `probe-past-end.out`).
- **Answers:** records selection clamping and caret movement across Parts 1, 1b, 3, and 4 (including shorter
  replacements and past-end bounds).
- **Ran:** macOS 15.8, 2026-11-21 to 2026-11-23 (moved from `Documentation/SwiftUI parity/SELECTION-REPLACE/`).
- **Cited by:** `Sources/TUITextInput/Focus/AppTextEdit.swift`,
  `Sources/TUITextInput/Focus/TextSelection+Handlers.swift`,
  `Tests/TUITextInputTests/AppTextEditBindingTests.swift`,
  `Tests/TUITextInputTests/AppTextEditSelectionTests.swift`,
  `Tests/TUITextInputTests/ShorterTextSelectionTests.swift`,
  `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md`.

### File dialog modifiers and document panels

- **Asks:** whether `fileDialogMessage`, `fileDialogConfirmationLabel` and `fileDialogDefaultDirectory` on a
  document's content reach the Save, Save As and Open panels a `DocumentGroup` puts up itself (`filedialog.swift`,
  `filedialog.out`, `filedialog-unmodified.out`, `NOTES.md`).
- **Answers:** no; they reach the panel of a `fileExporter` in that content only.
- **Ran:** macOS 15.8, 2026-12-27.
- **Cited by:** `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md`.

### Custom layout placement (LAYOUT-UNPLACED, LAYOUT-ORDER)

- **Asks:** where a custom `Layout`'s subview is drawn, and at what size, when `placeSubviews` never places it; and
  in what order overlapping subviews are drawn when `place` is called in another order than the content's
  (`layoutplace.swift`, `layoutplace.out`). And in what order Tab visits a layout's subviews: the content's, the
  order `place` was called in, or by where they are (`layoutfocus.swift`, `layoutfocus.out`; in two dimensions,
  `layoutfocus2d.swift`, `layoutfocus2d.out`). And what becomes of an
  unplaced subview when the layout answers a zero width, a zero height or both (`layoutplace.swift` again).
- **Answers:** an unplaced subview is drawn, centred on the centre of the bounds (past their edges when it is the
  larger) and offered the proposal the layout itself was given, not its bounds. That holds for a layout with a side
  of zero: it is drawn whole round that point or edge, over the view before the layout in a `VStack` and under the
  one after. A subview that was placed there is drawn whole as well, in a frame of no size too; `.clipped()` cuts it
  and so does a scroll view's edge. Overlapping subviews are drawn in
  content order whatever order they were placed in, re-sorted by `zIndex`. Tab goes by where the subviews are, left
  to right: three fields a, b, c laid out c, b, a are visited a, c, b from a, and the order of the `place` calls
  changes nothing. In two dimensions it goes along rows from the top, each from left to right: fields whose heights
  overlap at all, by 2 points of 22, are in one row, and those that only touch are in two. So it goes across uneven
  columns, and across stacks: `HStack { VStack { a; b }; VStack { c; d } }` and a custom layout of the two stacks
  are both visited a, c, b, d. With `.focusSection()` on each stack it is a, b, c, d.
- **Ran:** macOS 15.8.5, Xcode's Swift 6.2.4, 2026-12-27; the layouts of zero size and `layoutfocus2d` 2026-12-28.
- **Cited by:** `Sources/TUIFoundation/Views/LayoutSubview.swift`,
  `Sources/TUIFoundation/Views/LayoutCore+Composite.swift`,
  `Sources/TUIFoundation/Views/LayoutCore+NoSize.swift`,
  `Tests/TUIFoundationTests/LayoutUnplacedSubviewTests.swift`,
  `Tests/TUIIntegrationTests/LayoutDrawOrderTests.swift`,
  `Documentation/SwiftUI parity/SwiftUI compatibility guide.md`.

### Sheet with no sizing (W20)

- **Asks:** how big a macOS sheet is with no `presentationSizing`, and with `.automatic`, `.fitted`, `.form` and
  `.page`, over content of a fixed size, a short and a long `Text`, a `Color`, a `Form` and a padded stack
  (`sheetsize.swift`, `sheetsize.out`).
- **Answers:** with none, and with `.automatic`, the sheet is as wide as fixed content and at least 80 points tall;
  content that takes what it is offered is offered 470 points across. `.form` and `.page` differ from that only for
  content flexible both ways (470 by 400, 520 by 460); `.fitted` has no floor on its height.
- **Ran:** macOS 15.8.5, Xcode's Swift 6.2.4, 2026-12-27.
- **Cited by:** `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md` (W20).

### Focus effect on a focusable view (I15)

- **Asks:** what SwiftUI draws on macOS round or behind a `focusable()` view while it has the focus
  (`focusring.swift`, `focusring.out`, `NOTES.md`).
- **Answers:** not answered. Run from a shell the probe's window is never key, and a focus ring is drawn only in a
  key window: a focused `TextField` shows none either. It does record that such a view is focused as soon as it is
  shown, that AppKit is not asked for a ring (default `focusRingType`, empty mask bounds, no view or layer added),
  and that `.activate` alone does not take the focus without keyboard navigation turned on.
- **Ran:** macOS 15.8.5, Xcode's Swift 6.2.4, 2026-12-27.
- **Cited by:** `Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md` (I15).

### Collapsing a split's pane by its divider (SPLIT-COLLAPSE)

- **Asks:** whether dragging a divider well past a pane's minimum collapses the pane, for an `HSplitView`, a
  `VSplitView`, a `NavigationSplitView`'s sidebar and an inspector, and what is written through `columnVisibility` and
  `isPresented` (`splitcollapse.swift`, `splitcollapse.out`).
- **Answers:** a sidebar and an inspector collapse once the divider leaves less than about half their minimum, the
  binding written there and then, and open again when dragged back in the same gesture; shown again by the app, they
  have the size they had before the drag. `interactiveDismissDisabled()` on an inspector's content prevents it. An
  `HSplitView`'s or a `VSplitView`'s pane, and the view an inspector is on, never collapse: the divider stops at their
  `.frame(minWidth:)`.
- **Ran:** macOS 15.8.5, Xcode's Swift 6.2.4, 2026-12-28.
- **Cited by:** `Sources/TUINavigation/Views/Inspector.swift`, `Sources/TUINavigation/Views/SplitPaneMove.swift`,
  `Sources/TUINavigation/Modifiers/SplitViewPaneCollapsed.swift`,
  `Documentation/SwiftUI parity/SwiftUI compatibility guide.md`.

### Small parity items (1228)

- **Asks:** what a gradient of no colours draws; which of a label's alignment guides move a `DisclosureGroup`'s
  triangle; whether a `ScrollViewReader`'s proxy reaches a scroll view in a reader inside it; and what a `Table` does
  with a saved column width, or a saved hidden column, that the column's declaration no longer allows
  (`smallbits.swift`, `smallbits.out`).
- **Answers:** nothing: what is behind shows. The label's `VerticalAlignment.center`, and not its first text baseline;
  with neither the triangle is centred. It does, and so does the inner one's. A fixed column has its declared width and
  one with bounds is held to them, the saved width kept as it was; a column with `.resize` or `.visibility` disabled
  keeps the width, or stays hidden, as it was saved.
- **Ran:** macOS 15.8.5, Xcode's Swift 6.2.4, 2026-12-28.
- **Cited by:** `Sources/TUITables/Views/TableColumnSpec.swift`,
  `Documentation/Historical/Layout and geometry/Alignment guides that travel out of their view.md` (B-LAYOUT-2).
