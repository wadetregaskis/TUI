# A cheaper departure contract (H91-TRANSITION)

*A design written 2026-11-28 against `main` at 1e54125fb, for the owner's ruling H91-TRANSITION (b),
2026-11-28: look for a cheaper departure contract, and bring any change to how a view leaves back
before it lands. Hunt finding STYLE-5 (`plan/hunt-1120/STYLE.md`, verdict PARTLY), measured by
Stress's `app-shapes/resting-transition` against `app-shapes/resting-plain` (94a7bc43f).*

## In short

A view with a `.transition` declares a render side effect on every frame it renders, at rest as
much as while it plays, so no memo above it keeps a buffer: the page that holds it is drawn afresh
on every frame. Stress measured it at 27.5 to 29.5 µs an idle frame against 7 to 8.7 µs for the same
page without the modifier.

The side effect is there to keep one record alive: the view's parting picture in the
`DepartureStore`, which the view re-declares on every frame it is present because nothing else can
report an absence. A served buffer skips the re-declaration, the store prunes the record at the end
of the pass, and the next frame's animated removal has nothing to play.

At rest that record is a function of what the memo keys on: the buffer the memo stores, the
transition, and the palette the fade blends over. So a memo can make it again on a hit, exactly as
it already makes a subtree's animation records again (`AnimationStore.declareAgain(_:)`). That is
candidate A below, built: the record is kept and played as before, and the side effect is left to
the frames that move (an arrival, a return mid-removal) and to a transition with a body of the
app's own.

## What the decline protects

The record is written by `_TransitionView.renderToBuffer` (`DepartureStore.present`) every frame the
view renders. On the frame an animated change removes the view, whatever stands where it stood —
the `nil` an `if` became (`DepartingSlot`), the container that placed a row or a branch
(`ChildFade`), a conditional drawn whole (`BranchTransition`) — finds the record not re-declared
this pass and plays it. A record no one re-declared and no one started playing is dropped at the
end of the pass (`DepartureStore.endRenderPass()`), which is what keeps the store from leaking the
records of subtrees that vanished whole.

Two more writes join it on the same frames and must survive with it:

- `AnyView` vouches for the picture its content left at its identity
  (`noteDrawnUnchanged(at:leftBy:byErasing:)`), so `if show { AnyView(X.transition(t)) }` plays;
- a view's body, a presentation modifier's content and `.id` leave the picture at their own address
  as well (`noteDrawnWhole(at:by:leftAt:by:)`), so `if show { Detail() }` with the transition on
  `Detail`'s body plays.

What breaks without the decline, with nothing in its place: after one frame served, the record is
gone, and the removal does not play its transition. Measured by building A with its replay turned
into a no-op (the memo stores, the hit leaves nothing), `RestingTransitionMemoTests` failed ten of
its twelve cases. Eight drew other frames than the uncached app from the removal's first frame
(tick 12 or 13): the `if`'s view for both transitions, the erased view and the body's view for the
move, the branch and the `ForEach` rows for both; the rows left nothing at all. In the other two,
the erased view's and the body's fade, the frames matched but the store did not: the `if` found no
record of the view's own and played its default fade (`absentOptional`), which there draws the
same cells. The `.equatable()` shape passed even so; why is not established. Arrivals are not at
stake: an arrival is a render that misses anyway.

The tests that hold this (`RestingTransitionMemoTests`, added with this note): six shapes (an `if`'s
view, the same behind `AnyView`, a composite whose body is the transition, an `if`/`else` branch,
`ForEach` rows each with a transition, an `.equatable()` view) for a fade and a move, each frame of a
cached app held against one that clears its render cache every frame, over twelve idle frames, a
removal under `withAnimation`, a return mid-removal, a removal to the end and a return at once, an
unanimated removal and a return. They pass on `main` because nothing above the transition is ever
stored; they are what any cheaper contract has to keep passing.

`TransitionMemoTests` (2026-09-24) holds the other direction: the `nil` playing a removal declares a
side effect on every frame it draws, or a memo stored the removal's first frame and served it frozen.
That decline stays: those frames move.

## Candidates

### A. The memo makes the resting record again on a hit (built)

While a value memo renders on a miss, the departure store notes every identity it writes (the
present, the eraser's vouch, a body's copy). When the memo stores, it journals one entry holding
those records as they stand at the end of its render; a hit puts them back into the store, as it
puts back the animation records. The transition records a *replayable* effect at rest instead of a
side effect, so the buffer memo (the one gate that replays) stores, and every other gate (the measure
memo, `FrameBodyKeep`, the pass compositions, `Table`'s memos) still declines exactly as it did.

What is snapshotted is only a resting record: present this pass, no removal started, not returning
from one. Anything else is a frame that moves, which declares the side effect as before and is
never stored.

The view's arrival record goes with the picture. A served memo keeps the animation records it
logged for `AnimationStore.keepPasses` (64) passes after its last hit, so that an animated value in
a row that comes back within a second carries on. For the arrival that is wrong: a `ForEach` row
removed and brought back half-way through its removal was found already arrived, and drew whole
where the uncached app brought it back from where its removal had it (the first build of A failed
`RestingTransitionMemoTests` there, ticks 27 onward, for a fade and a move). So the transition asks
for its arrival with `keptByMemos: false`, the record carries the key
(`DepartureStore.Departure.arrivalKey`), and a hit stamps it this pass
(`AnimationStore.declareArrivalAgain(_:)`), as a `View.animation(_:value:)` trigger is stamped: it
lives while the view is drawn or served, and goes on the first pass that does neither, as it did.

- **Cost.** On every value-memo miss, two counter operations (begin and end of the log) and, where
  the render presented a transition, one array of (identity, record) pairs and one journal entry.
  On a hit holding one, one dictionary write per record. A memo holding no transition pays the two
  counter operations and nothing else.
- **What could change.** The record a removal plays is the one stored with the memo's buffer rather
  than the one the last frame drew. It differs only if the two renders differ in what the record
  holds while the memo's key says they are equal: the content's picture (the memo's buffer would be
  wrong too, so the memo is already broken), the transition itself, or the palette the fade blends
  over. The transition is a field of the view the memo compares; the palette is in the environment
  stamp. The one way left is an `.equatable()` view whose `==` ignores a field that chooses the
  transition but changes nothing drawn at rest. That view now leaves by the transition it was stored
  with, as SwiftUI's `EquatableView` does (its body is not run, so the old transition stands), where
  TUI's played the new one because it never stored. The same holds today for every handler a served
  subtree replays.
- **Risks.** The record holds the `RenderContext` of the render that stored it, where it held the
  last frame's; the effects path reads only `environment.palette` from it, the same object. A
  transition with a body of the app's own renders that body from the context at removal time, so it
  keeps the side effect (not changed here). The render-memo verifier compares only the kinds of the
  journal's entries, so it cannot see a stale record; the oracle tests can.

- **Measured.** Release Stress, base 1e54125fb against A, `ab_bench.py`, CPU time per frame, ten
  reps, the box busy (load 3.7):

  | scenario | base µs | A µs | change | 95% CI |
  |---|---|---|---|---|
  | `app-shapes/resting-transition` | 24.8 | 7.8 | −68.2% | −69.1% … −67.5% |
  | `app-shapes/resting-plain` | 7.2 | 7.2 | −0.7% | −2.0% … +2.3% |
  | `kitchensink` | 10.4 | 10.4 | +1.4% | −1.0% … +1.9% |
  | `churn` | 7361.7 | 7382.2 | +0.2% | −0.6% … +3.5% |
  | `megalist` | 8.6 | 8.6 | +0.0% | −1.2% … +5.5% |

  The page with a resting transition now costs within 0.6 µs of the same page without one (the
  replayed record and the memo entry's journal); the miss path's two log calls are inside the noise
  on the scenarios that miss most.

### B. A membership stamp: the store keeps a record while its subtree is served

Instead of replaying a snapshot, the store keeps each record for as long as something holding it is
on screen, as an `if`'s own record (`OptionalPresence`) is kept: the record carries the pass that
wrote it, and the end-of-pass prune asks whether the identity was drawn or served this pass
(`StateStorage.retainSubtree`, which every hit already calls for the served identity).

- **Cost.** Nothing per hit beyond what a hit does now, but the prune becomes an ancestor test of
  every record against the pass's served identities, on every frame a transition is on screen: a
  scan of the store against a set, where A is one dictionary write per record served.
- **What could change.** "Present this pass" stops being a fact the view states and becomes one the
  store infers. Every reader of it (`isPresent(at:)`, which an `if`'s default fade stands aside by;
  `removalInterrupted`; `departing`, which must not play a view still present) would have to ask the
  inference, and a served subtree whose view had in fact gone (an entry hit with an old key) would be
  read as present. No exit behaviour need change if that is all done right; there is more to get
  wrong than in A, and nothing is cheaper.
- **Risks.** The ancestor test of identities is the cost every other pruner has worked to avoid
  (`AnimationStore.endRenderPass`, `RenderCache.staleEntryKeys`).

### C. Snapshot at removal from the last drawn frame

Record nothing per frame: when the slot host finds the view gone, cut its picture out of the screen
the last frame drew, at the frame the geometry pass reported for it, and play the transition (kept in
a persistent per-identity record of the modifier's value) on that.

- **Cost.** None at rest; one cut per removal. A per-identity record of each transition's value and
  frame, kept from frame to frame.
- **What changes, precisely.** The picture would be the composed screen, not the view's own buffer:
  anything drawn over the view (a later sibling in a `ZStack`, an overlay, a popover, a focus
  breath at the instant cut, an ancestor's `.opacity` already applied, a selection fill) leaves with
  it; its hit regions, layers and animated cell runs are gone (a spinner inside a fading view stops);
  a view partly off screen or clipped by a scroll view leaves clipped; a move transition carries
  cells that were never the view's. An app would see a removal that takes neighbouring paint with it.
- **Risks.** A behaviour change throughout, and a picture that depends on the compositing order. Not
  pursued.

## Not covered

- **A transition with a body of the app's own** (`Transition`, `_AnyTransitionBox`) keeps the side
  effect at rest. Its departure renders the body again at removal time from the context it was
  recorded in, so a record stored with a memo would render under an older frame's context (its
  clock, its transaction); making it replayable needs that audited first.
- **A matched-geometry member** (`_MatchedGeometryEffectView`) declines for a different reason: it
  joins its group and is placed from where the others are, on every frame, which no stored buffer
  can do. A resting source with no followers could be replayed as a geometry registration; that is a
  design of its own.
