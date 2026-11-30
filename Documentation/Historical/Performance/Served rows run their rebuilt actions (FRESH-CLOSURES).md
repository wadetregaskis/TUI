# Served rows run their rebuilt actions (FRESH-CLOSURES)

*How a row served after its parent's body ran can take the closures of the row as rebuilt, not the ones it was
drawn with; what was measured and priced; what was built for a `Button` that is a whole row; and what is left.
Found by RECHECK-FIELDS and studied on 2026-11-30. Id: FRESH-CLOSURES.*

## Status: not landed (2026-11-30)

Option (a) below was built and verified (branch `parked-freshclosures`, commit 686088dac: `FreshActionSlot`, 657
lines over ten files with its tests) and is NOT on main. It made one scenario of the corpus faster,
`session/residual` by 1.6%, and nothing else: of the ~26,000 `Button` stores a frame RECHECK-FIELDS counted, almost
none are rows a re-check could serve (no re-check runs on the focus pages, a menu row's environment holds
`dismissMenu`, the `-live` labels change every tick). The mechanism guards against a stale action, the kind of
fault the memo verifiers cannot see, so its cost in code and risk was judged too high for that gain. Revisit if an
app shape with many equal `Button` rows below a parent's write turns up; the branch and this record are the
starting point. Where the text below says "built" or "as landed", read "as built on that branch".

## In short

Option C serves a memoized row after its parent writes only if the row's rebuilt view compares equal to the one it
was drawn from. A `Button` cannot: a served row's registrations (its focus stop, its click, its shortcut, its menu
claim) are made again from the effect journal, and they hold the action closure of the render that drew the row. A
re-check cannot compare closures, so serving such a row would run the action the row was drawn with, though the
parent's body has since built it again with one that may capture something else. RECHECK-FIELDS counted `Button`
the largest blocker of re-checks in the Stress corpus.

Built: a `Button` that is a whole row is compared by everything it draws from and not by its action; its
registrations run the action through a *slot* recorded in the journal beside them, and the re-check that serves
the row puts the rebuilt button's action in the slot. What a press does is what it did when the row was drawn again.
The prize was smaller than the survey's count of stores suggested: in the corpus only `session/residual` has
`Button` rows below a parent's write that come out equal, and it is 1.6% faster a frame; nothing else moved beyond
noise. Gestures, presentation modifiers and bound fields are priced below and left.

## The problem

`EffectJournal` records, while a value memo renders, every registration a subtree makes, and a hit makes them
again (`replayEffects`). A registration's closure captured what the control held when it was drawn. For a row that
compares equal by its `==`, that is harmless: everything a registration holds came from the row's fields, and the
fields are equal. A `Button`'s action is a field no `==` can see: Swift gives a closure no equality, and its bytes
(a function and a context) differ every time a closure that captures anything is made. So `Button` was neither
`Equatable` (as in SwiftUI) nor `_RecheckedByFields`, and every `Button` row below a parent's write was dropped
and drawn whole. Comparing it by everything but the action and serving it would run a stale action: a
`Button("Add") { model.add(count) }` whose parent's `count` moved would add the old count.

## What was measured

RECHECK-FIELDS' count was of *stores* of rows that could not be re-checked (~26,000 `Button` stores a frame summed
over the corpus, most in `focus-buttons-200-live`, `focus-tab-200` and `menu-walk-500`). A store is not a row a
re-check would serve: what a served row saves is a row that is below a parent's write, rebuilt equal. Release,
headless `Stress --bench`, 120x40, the memo counts of the scenarios that store the most `Button` rows, before and
with (a) built:

| Scenario | CPU per frame | rows composed / served a step, before | with (a) |
|---|---|---|---|
| `session/residual` (`Button`s as whole rows, below a parent's write every step) | 1,423 µs | 16.4 / 60.0 | 14.5 / 61.9 |
| `session/focus-buttons-200` | 574 µs | 2.9 / 27.9 | the same |
| `session/case:focus-tab-200` | 1,473 µs | 2.8 / 197.3 | the same |
| `session/case:menu-walk-500` | 4,327 µs | 25.3 / 453.2 | the same |
| `controls/buttons-200` | 126 µs | 1.7 / 19.9 a frame | the same |
| `focus-buttons-200-live`, `controls/buttons-200-live` | 10,928 / 8,353 µs | 221.6 / 0 | the same: every label changes every tick |

So the count overstated the prize. In `focus-buttons-200` and `focus-tab-200` no soft drain reaches the buttons
(the census: 0 suspects marked in 200 steps): they are dropped by hard drains or served by their key, and a
re-check never runs. `menu-walk-500`'s rows are a menu's, whose subtree holds `dismissMenu`, a closure, so its
environment has no stamp and no row of it is re-checked, `Button` or not. The `-live` variants change every label
every tick. Only `residual`, whose `Button`s are whole rows below the page's writes, has rows to serve: 1.9 fewer
composed a step, 12%.

And the first build cost more than it saved. With every `Button` store recording for a re-check (a stamp of its
environment, the record, the slot), `case:focus-tab-200`, which stores 4,466 records in 200 steps against 79 before
and re-checks none, was 5.3% slower (`ab_bench`, 20 reps: 1,472.6 → 1,536.6 µs, CI [+4.1%, +5.7%]), `buttons-200`
2.7%, `focus-buttons-200` and `menu-walk-500` 1.3%; `residual` 1.7% faster. Time Profiler on `focus-tab-200`
(`analyze_timeprofile.py --thread main --callers`):

```
revalidationRecord   0.0% -> 2.1%      (EnvironmentStamps.stamp(of:) 0.2% -> 2.0%)
removeInactive      11.2% -> 14.4%     (staleEntryKeys 5.9% -> 9.7%, IdentityNode.structurallyEqual self 7.2% -> 10.8%)
freshActionSlot      0.0%, rebinding 0.1%, erasedPartsPassTheWalk 0.2%
```

The record is the stamp. The prune's growth is not explained by anything counted: the same entries, stores and
prune walks, no suspects; it went with the records, and is gone with them.

Two changes followed. A `Button` row records only where a soft drain has dropped it unrecorded before
(`RevalidationState.recordsHere(_:at:)`): the first parent's write draws it again, as every one did, and from the
second it is re-checked. And slots and refusals are read by the record and not stored with the registrations
(`FreshActionSlot.withoutMarks`), so a served memo around a button replays nothing more than before.

## What SwiftUI does

SwiftUI's `Button` is not `Equatable`; its action is stored in the graph with the view and the press runs the action
of the view as last evaluated. An action that changed while the label did not redraws nothing. That is what the
slot gives: the label decides the drawing, the latest action decides the press.

## The options

Each against TUI before this work and against SwiftUI.

| Option | Gain | Code, risk | Behaviour vs TUI before | vs SwiftUI |
|---|---|---|---|---|
| **(a) a slot for the action, refilled at the re-check** (built) | `session/residual` -1.6% a frame; nothing else in the corpus has such rows | ~150 lines and a test suite; low-medium: the slot must be refilled exactly when the row is served, and nothing may keep the slot's action past the frame it ran in | none: a press runs the action of the last walk, which is the action the last full render's registration would have held; the two places that keep an action past a frame (a mouse press held to its release, the repeat timer of `.buttonRepeatBehavior(.enabled)`) take it at the press, as the handler that took the press held it | the same: the press runs the rebuilt action, the drawing is the label's |
| (b) register afresh: serve the buffer and the layout, but run the core's registrations again from the rebuilt button | the style's drawing and the label's composition only; `resolve()` (the focus id, the handler, the shortcut claim, the title) still runs | split `_ButtonCore.renderToBuffer` into a drawing half and a registering half; the handler ids the buffer's hit regions carry must come out the same; a label's own registrations must still be replayed, and told apart from the core's in the journal; medium-high | none, in principle: every registration is a full render's | the same |
| (c) compare the action by its bytes (function and context) | rows whose action captures nothing (`Button {}`, a call of a global): Stress's buttons, almost no app's | ~10 lines; low | none: equal bytes are the same function over the same captured box | the same |
| (d) compare by everything but the action and replay the journal as recorded | (a)'s | ~30 lines; none to build | **a stale action**: a press runs the action the row was drawn with | differs |
| (e) the same slot for gestures, `.alert` / `.sheet` / `.confirmationDialog`, `.contextMenu`, `.onKeyPress` rows | the rows the survey counted under them (an alert's 420 a frame in `controls/alert`, a context menu's 729 in `session/menus`) | each modifier its own slot, plus the composition RECHECK-FIELDS left (these rows are `ModifiedView`s, which re-check only through `Equatable`); medium-high | none, done as (a) | as (a) |
| (f) `TextField` and `.focused(_:equals:)` rows | the survey's ~2,500 a frame | not by a slot: what such a row draws is what its `Binding` reads, which no comparison of the row's bytes sees; it needs the binding's read value compared, a different mechanism | — | — |

(d) is a change of behaviour and is not built. (c) is safe but would make Stress's numbers say more than an app
would see, and buys nothing (a) does not. (b) costs more and saves less than (a). (e) waits on the composition
question (RECHECK-FIELDS, "What is left"); (f) is another study.

## How (a) holds

- **The slot.** `FreshActionSlot` (TUIView) holds an action. `_ButtonCore.resolve` makes one when a value memo is
  recording and the pass draws (`RenderContext.freshActionSlot(for:)`), as a journal entry of its own whose replay
  does nothing, and every registration the button makes runs the action from the slot (`ButtonActivation`).
- **The record.** A buffer's revalidation record for a row of a type that names actions it leaves out of its
  comparison (`_RecheckedByFields.freshActions(of:)`) holds the slots its journal recorded, one for each action, or
  is not made: a row that recorded none, or more, or whose drawing refused (below) is drawn again. A size's record
  needs none: a measure registers nothing, and a button's size does not read its action (`_SizedWithoutItsActions`).
  The slots are not stored with the registrations: the record holds them, and nothing else reads them. A memo
  between the row's and the button, served, so hides the slot from the row's memo, which then makes no record:
  hiding can only make a row be drawn again, never serve one with an action no slot carries.
- **Where it records.** Such a row records only where a soft drain has dropped it unrecorded
  (`RevalidationState.recordsHere(_:at:)`): a record costs a stamp of the environment at every store, and only a row
  below a parent's writes uses it. The first write draws the row again; the rest re-check it.
- **The re-check.** When the rebuilt row and its environment are found unchanged, the record puts the rebuilt
  row's actions in the slots, then the row is served and its registrations replayed.
- **What keeps an action past its frame.** A registration runs at an event, between walks, against the last walk's
  registrations, so it runs what the slot held at the last walk: the action a full render would have handed it. Two
  things hold an action longer: the dispatcher keeps the handler that took a press until the release
  (`MouseEventDispatcher.PressCapture`), and a repeating button's timer runs from the press. Both now take the action
  at the press (`HeldButtonPress`), so a frame between press and release that refills the slot changes nothing.
  A spring-loaded pause fires from the last frame's targets at the top of a frame; a menu's rows publish their
  actions every walk (and a menu's subtree holds `dismissMenu`, a closure, so its environment cannot be compared and
  its rows are never re-checked); focus handlers and shortcuts run at the event.
- **A primitive style refuses.** A `PrimitiveButtonStyle`'s body is the whole button, and it captures the
  configuration's trigger in whatever it registers, where no slot reaches. `Button(configuration)` inside it records
  a slot of its own, so the count alone would let such a row through: the core records a refusal
  (`RenderContext.refuseFreshActions()`) when it draws through one, and the row is drawn again. Taken out, the test
  of a style with a tap target beside its button runs the stale trigger.
- **The label.** A `Button` holds its `@ViewBuilder` label erased in an `AnyView`, which the type walk refuses as an
  existential. `_RecheckedByFields.erasedFieldTypes` excuses that field from the walk of the type; the label is
  compared strictly by its dynamic type's comparison (a closure or a `Binding` in it counts as a change), and its
  dynamic type is walked when a record is made (`erasedTypes(of:)`), so a label holding a class that holds a
  `Binding` is still refused, as Option C refuses such a row.

## Verification

- `ButtonRowRecheckTests`: a click on a served row runs the action the parent's body made last (with the refill
  taken out it ran the drawn one: `[1]` for `[71]`); Return on a focused one; the hit regions and the focus ring of a
  served frame are a frame drawn whole's; a changed label is drawn again; a row disabled by the write is drawn again
  and inert; a `.bordered` style draws as a full render; under a primitive style with a tap target beside its button
  the row is drawn again (with the refusal taken out, the tap ran the stale trigger, `[1]`, while the button ran the
  fresh one, `92`); the comparison, and where a row records.
- Both memo verifiers over `Stress --selfcheck` (249 cases, 118 sessions, no mismatch), `--check-counts` (77 of 77,
  nothing re-recorded), frame parity against the base at 120x40 and 60x20 (367 of 367 alike), 1,890 tests of the
  button, focus, key, mouse, menu, presentation, memo and re-check suites, Swift 6.4.3 builds of the three modules
  with no warning.
- A/B (`ab_bench.py`, CPU per frame, release, 20 reps, a busy box), the base against the build as landed:
  `session/residual` 1,667.9 → 1,620.7 µs, -1.6% [-3.7%, -0.2%]; `deep` -2.1% and `menus` -2.6%, neither of which
  draws a button row; nothing slower beyond noise (`session/notes` +3.2% [-0.2%, +6.9%], `case:focus-tab-200` +1.3%
  [-5.4%, +4.5%], `controls/buttons-200` -0.4%, the rest within ±1.6%).

## For a future reader

- A field added to `Button` that changes what it draws or registers must join `rowsEqual(_:_:plans:)`; a closure
  added to it must go through a slot, or keep the row from a record.
- Anything new that keeps a button's action past the frame it ran in must take it when it starts, as a held press
  does, not read the slot when it runs.
- The memo verifiers compare buffers and the kinds of registrations; they cannot see which action a registration
  runs. `ButtonRowRecheckTests` is the oracle: a click on a served row runs the rebuilt action.
