# Swift optimisation tips, audited (2026-11)

*An audit, written 2026-11-28 against `main` at 1cc9dca33, in answer to the owner's question of the
same day: what can TUI learn from the Swift project's
[`docs/OptimizationTips.rst`](https://github.com/swiftlang/swift/blob/main/docs/OptimizationTips.rst),
and what of it should be applied? Each tip below is summarised in this document's own words, set
against what TUI's sources do today, what was already measured and decided, and what is left.*

## In short

Almost every tip in the document is either already applied across TUI or was tried here and measured
worse. The package is release-built whole-module, per module, with the compiler's default
cross-module optimisation; 430 of TUI's 443 classes are `final` (every `package` one among them),
and the rest are deliberate hierarchies or parity; every protocol only classes conform to is
class-bound but one, which is public API and cold; the arrays a frame walks hold value types; the
hot counters already use wrapping arithmetic. What the module split costs across modules was
measured and won back step by step with `@inlinable`, and pre-made specialisations were evaluated
and set aside (2026-10-08).

Two tips still had something to give. The `Unmanaged` tip fits the identity chains, linked lists
walked a node at a time with a retain and a release a step: comparing two chains unretained is
measurably faster and landed (`deep` −4.4%, `session/notes` −4.3%, `gradients` −2.7%); climbing one
unretained halved a drain's cost in a profile but no A/B could resolve it, so it waits. And the
generics tip, after the module split, is aggressive cross-module optimisation, which Xcode's 6.2.4
still cannot compile and swift.org's 6.4.2 can: 1–4% faster on five of nine scenarios for 40% more
bytes, a trade for the owner. The rest of what a frame spends in the runtime is the environment's
copy-on-write and `RenderContext`'s references, both priced below.

What a frame spends in the runtime says where the tips could still pay. Time Profiler traces of
release `Stress` under its autopilot (`TUI_STRESS_AUTOPILOT=1`, 80×24, `drive.py --scenario still`,
10 s, main thread, from launch), read with `analyze_timeprofile.py --blame` on the leaf frames of
each kind:

| scenario | reference counting | metadata and conformances | value copies and destroys | malloc | hashing and dictionaries | casts | exclusivity |
|---|--:|--:|--:|--:|--:|--:|--:|
| kitchensink | 14.8% | 6.6% | 7.7% | 8.9% | 3.6% | 0.5% | 0.2% |
| churn | 21.4% | 9.8% | 8.4% | 11.1% | 7.8% | 0.9% | 0.7% |
| megalist | 8.9% | 9.1% | 9.6% | 7.4% | 4.6% | 1.0% | 0.3% |
| textwall | 14.8% | 7.4% | 6.4% | 4.9% | 4.1% | 1.1% | 0.6% |
| scrollfollow | 8.4% | 5.4% | 5.7% | 4.5% | 4.5% | 1.2% | 0.3% |

(The categories are leaf-name patterns: `swift_retain`/`release`/`bridgeObject*` and the refcount
internals; `Metadata`, `ConformanceCache`, `conformsToProtocol`, `TupleCache`; the value-witness
`initializeWithCopy`/`destroy for`/`outlined … of`; `malloc`, `free`, `swift_alloc`; `Hasher`
and the native dictionary and set; `dynamicCast`/`tryCast`; `swift_beginAccess`/`endAccess`. A
leaf can match two. `kitchensink`, `megalist`, `textwall` and `scrollfollow` draw at the
autopilot's pace and spend 0.4–0.9 s on the main thread in the 10 s; `churn` is busy, 3.6 s. The
binary is the release `Stress` of 1cc9dca33 that the A/Bs below used.)

A live run from launch is not what `ab_bench.py` times. `Stress --bench`, the steady state of a
scenario or a session's script with no PTY, traced for 6 s attached by PID, puts the two identity
walks at:

| `--bench` | `clearAffected` (the drains), inclusive | `IdentityNode.structurallyEqual`, inclusive |
|---|--:|--:|
| session/notes | 0.2% | 6.2% |
| session/settings | 0.3% | 2.9% |
| session/inbox | 0.3% | 0.6% |
| session/residual | 1.1% | 0.6% |
| stateful | 1.3% | 1.0% |
| kitchensink | 0.0% | 0.4% |

So the drain's walk is a cost of the live app (a page's first frames, and every write under
autopilot) more than of the benchmarked steady state, and the chain comparison is the reverse.

`libswiftCore` is 31–48% of every frame's self time. Most of it is diffuse, and much of it is what
the design already chose (the environment is a dictionary of `Any`, identities are chains of
objects). Three things stand out:

- **Reference counting in one walk.** In `kitchensink`, `RenderCache.clearAffected(softlyBy:)` is
  34 ms of the 548 on the main thread (6.2%): 28 ms of reference counting and 4 ms of
  `ViewIdentity.isAncestor(of:)` itself, whose climb up `IdentityNode.parent` retains and releases
  every node it passes. The drain asks it of every cache entry below the writer. This is
  the document's own example of the `Unmanaged` tip, a linked list walked in a loop. Candidate 1.
- **`RenderContext` copies.** Its copies and destroys (`destroy for RenderContext`, `outlined init
  with copy of RenderContext`) are 7.6% of a `churn` frame inclusive, 5.0% of it in the runtime's
  reference counting and copying: it carries the environment's dictionary, the render cache, the
  state storage and the identity, four counted references a copy. Candidate 4.
- **The environment's copy on write.** In `churn`, `EnvironmentValues`' setter is 5.1% of the
  frame, almost all of it a row's write of the container relationship
  (`TUIFoundation/Environment/ContainerAxisEnvironment.swift:128`, inlined into `_HStackCore`'s
  measure and draw) as rows and columns alternate, and 4.4% is `_NativeDictionary.copy()`: the
  whole table copied, `Any` by `Any`, to change one entry. The write is already skipped where it
  would not change the value. The large-values tip names this cost; the storage redesigns that
  would avoid it measured slower (2026-10-18). Candidate 6.

One false lead, for whoever reads such a profile next: `destroy for ClosedRange<>.Index` and
`initializeBufferWithCopyOfBuffer for ClosedRange<>.Index` (1–2% of `churn`) are not ranges. The
linker folds identical value-witness functions into one symbol, and that name is the one it kept;
its callers are `outlined init with copy of Any` and `destroy for RenderContext`.

### A two-module toy

What the compiler serialises across a module, and what an unretained walk compiles to, measured
with `swiftc -O -wmo` on Xcode's 6.2.4 and swiftly's 6.4.2 (the same on both), calls counted in the
client's assembly:

| a call from module B into module A | default CMO (`-enable-default-cmo`, SwiftPM's release) | `-cross-module-optimization` | `-package-cmo -allow-non-resilient-access` |
|---|---|---|---|
| a small public generic (`x + x`, a wrapper's getter) | inlined | inlined | as default |
| a public generic loop over an array | called, unspecialised | inlined | as default |
| a small public non-generic function | inlined | inlined | as default |
| anything `package` (a generic, an initialiser, a method of a final class) | called | called | called; with library evolution too |

| a climb of `depth` parent links | retain and release calls in the loop |
|---|---|
| a strong `var cursor: Node?` (today's) | 2 retains, 4 releases, 1 `retain_n` in the function |
| an `unowned(unsafe) var cursor` (2026-10-17's) | 2 retains, 2 releases |
| an `Unmanaged` cursor read in `_withUnsafeGuaranteedRef` | none |

## The tips, one by one

Counts are of `Sources/` at 1cc9dca33 (`grep`, Swift files only). "Decided" names the record that
already settled a tip, where one did.

| Tip (in short) | Applies? | Sites | Expected effect | Already decided? |
|---|---|---|---|---|
| **Build optimised.** Pick `-O` (speed), `-Osize` (bytes) or `-Onone` (debugging). | Yes, and done: SwiftPM's release configuration is `-O`. | `Package.swift` sets no level. | None left. | `-Osize`: −8.3% of an app's bytes for +4.5% to +20.5% CPU a frame, ruled out ([Binary size](<../Module split, compile time and binary size/Binary size.md>), build options; M2 in [Compile time and the test targets](<../Module split, compile time and binary size/Compile time and the test targets.md>)). `-Ounchecked` not proposed: it turns the overflow and bounds traps into undefined behaviour. |
| **Whole-module optimisation.** Compile a module as one unit, so the optimiser sees every file. | Yes, and done per module: release builds pass `-whole-module-optimization`. | Every target. Since the split, a module is one of ~40, so WMO sees much less of TUI at once. | None left within a module; the split's cross-module cost is the generics row below. | Yes: the flags are recorded in [Binary size](<../Module split, compile time and binary size/Binary size.md>) (the build command lines). |
| **`final` where nothing overrides.** Lets calls on a class go direct, not through the vtable. | Yes, and nearly all done. | 430 of 443 classes are `final`, every one of the 118 `package` classes among them, which matters most: a `package` class can be subclassed by another module of the package, so WMO cannot infer `final` for it. The 13 others are deliberate: `UndoManager` and `FileWrapper` are `open` for Foundation parity; `GestureNodeBase` → `GestureNode` → `WrappingGestureNode` → `PassThroughGestureNode`, `ErasedGesture`, `KeptValues` and `SearchFocusOffer` are bases with subclasses; `FocusReference` (`TUIFoundation/Focus/FocusReference.swift:27`) is public, not `open`, with no subclass, so WMO already treats it as final. | None. | No record; nothing to decide. |
| **`private` / `fileprivate`, and `internal` under WMO.** Narrow visibility lets the compiler prove nothing overrides. | Yes, done by the rows above. | As above. | None. | — |
| **Value types in arrays.** No Objective-C bridging, and fewer retains than an array of objects. | Yes, done. | What a frame walks is arrays of values: `FrameBuffer.lines` (`[String]`), rows, runs, claims, identities. Arrays of classes are few and cold (`[TextUndoMark]`, `[FocusSection]`, `[AnimationCompletion]`: 8, 7 and 6 sites). | None. | — |
| **`ContiguousArray` for objects that never bridge.** Skips the bridging check `Array` keeps for class elements on Apple platforms. | Barely: see the previous row. Linux and Windows have no bridging at all. | 9 uses today (`ValueHashPlans`' slot and step tables). | Unmeasurable: no array of objects is hot. | — |
| **Mutate in place (`inout`), not reassign.** A value passed in and returned can be copied whole when the caller still holds it. | In two places, both already met. | `BufferModifier.modify(buffer:context:) -> FrameBuffer` (`TUIView/Core/BufferModifier.swift:33`, public, 12 implementations) returns a new buffer; the ones that are hot build new line arrays anyway (`PaddingModifier.swift:303`), so there is no copy-then-mutate; no profile shows an array copy under one. `EnvironmentValues` (`TUICore/Environment/EnvironmentKey.swift:84`, one `[ObjectIdentifier: Any]`) copies its table on every write while a parent still holds it. | None found. | The environment's copy-on-write was tried two ways and measured slower ([Optimisations that did not pay](<../../Performance/Optimisations that did not pay.md>), 2026-10-18): reads outnumber writes fifteen to one. |
| **Wrapping arithmetic where overflow cannot happen.** `&+`, `&-`, `&*` skip the overflow trap. | Yes, done where it counts. | 368 sites: the value hashes, the counters, the frame clocks. | A branch a site; nothing in a profile. | — |
| **Keep generic code where it is used.** A generic is specialised only where its body is visible: in its own module, or across modules when serialised. | **Yes: the module split is exactly this.** | 315 `@inlinable`, 390 `@usableFromInline`, 76 `@_alwaysEmitIntoClient`, each placed by the split's recovery lanes; CONTRIBUTING's rules on what crosses a module. The compiler's default (conservative) cross-module optimisation, which SwiftPM's release builds turn on, serialises small public functions, generic ones included, but not a bigger one (a generic loop over an array, in the toy) and nothing `package`; `-cross-module-optimization` adds the bigger public ones, and still nothing `package` (a two-module toy on 6.2.4 and 6.4.2, below). | See candidate 3. | At length: the split's cost was measured and won back ([Winning back the module split's cost](<../Module split, compile time and binary size/Winning back the module split's cost.md>)); pre-made specialisations (`@_specialize(exported:)`, SE-0460's `@specialized`) do not fit TUI's crossings ([Compile time and the test targets](<../Module split, compile time and binary size/Compile time and the test targets.md>), 2026-10-08); `-enable-default-cmo` was measured neutral before the split, and `-cross-module-optimization` crashed the compiler then ([Full performance profile](<../../Performance/Full performance profile of Stress and the Example (2026-08).md>), §30 and §35, 2026-08-13); `-enable-cmo-everything` grows the modules 4–8 times and crashes ([Binary size](<../Module split, compile time and binary size/Binary size.md>)). Tried again after the split, 2026-11-28: candidate 3. |
| **Large values: copy-on-write.** A big struct copied often costs allocations and retains; put its bulk behind a shared buffer. | Yes, and mostly done. | `FrameBuffer` is its line array; `EnvironmentValues` its dictionary; `RenderContext` (`TUIView/Rendering/RenderContext.swift:23`) is a handful of words and four counted references (the environment's table, the render cache, the state storage, the identity), copied per child. | Candidate 4. | The environment, above. |
| **`Unmanaged` to skip reference counting in a hot loop** (the document's example is a linked list). | **Yes: the identity chains are linked lists.** | `ViewIdentity.isAncestor(of:)` (`TUICore/Rendering/ViewIdentity.swift:395`) and `IdentityNode.structurallyEqual(_:_:)` (`:572`) walk `IdentityNode.parent` with strong cursors. `Unmanaged` is already used where lifetime is guaranteed: the property walks (`TUIView/State/PropertyWalk+Objects.swift:232`), the fibre stacks (`TUICore/Concurrency/LargeStack.swift`). | Candidates 1 and 2. | Walking two chains with `unowned(unsafe)` cursors measured slower (deep +12.2%, [Optimisations that did not pay](<../../Performance/Optimisations that did not pay.md>), 2026-10-17). The toy below shows why: those cursors still retain. |
| **Class-only protocols are `AnyObject`.** Cheaper existentials and reference counting. | Yes, and done. | 99 protocols say `: AnyObject`, or inherit it (`Focusable`, `TerminalProtocol`). The one whose conformers are all TUI classes and that does not, `StorageBackend` (`TUIFoundation/State/StorageBackend.swift:89`), is public, an app may conform a struct to it, and it is read once an `@AppStorage` access. | None. | — |
| **A captured `var` in an escaping closure is boxed; pass it `inout` when the closure does not escape.** | No hot site found. | `swift_allocBox` is in no profile's top leaves (below). | None. | — |
| **Underscored optimiser attributes** are unsupported hints. | Used with care. | `@inline(__always)` 137, `@inline(never)` 26, `@_alwaysEmitIntoClient` 76, `@exclusivity(unchecked)` 32 (under CONTRIBUTING's rule for a class's stored state); no `@_effects`, `@_semantics` or `@_optimize`. | — | CONTRIBUTING: `@inline(__always)` does not cross a module, so a crossing also needs `@inlinable`. |

## Candidates, ranked

Cheap and safe first; each is measured before it lands (the commits carry the numbers).

1. **Climb an identity's chain unretained** (tip: `Unmanaged` in a linked-list walk, the document's
   own example). `ViewIdentity.isAncestor(of:)` (`TUICore/Rendering/ViewIdentity.swift:395`)
   climbs `IdentityNode.parent` with a strong cursor: a retain and a release a step. The drain
   asks it of every cache entry below a writer. A two-module toy on 6.2.4 shows a strong cursor
   retaining and releasing every step and an `unowned(unsafe)` one still retaining (why the
   2026-10-17 attempt lost), while an `Unmanaged` cursor read through `_withUnsafeGuaranteedRef`
   makes no reference-counting call at all. A dozen lines in one function, no API.
   **Tried, not landed.** Built (as bc0c185b4, in this lane), the live `kitchensink` trace's
   `clearAffected(softlyBy:)` fell from 34 to 15 ms, its reference counting gone. But no A/B
   could see it: `ab_bench.py` against 1cc9dca33 was indistinguishable on six of seven
   scenarios and put `churn` at +1.7% (+0.4 … +3.8%, a busy box), and `emit_bench.py` (the live
   app under `--autopilot`, 12 reps of 8 s from 0.3 s after launch) was indistinguishable on
   `kitchensink`, `textwall` and `churn` (±3–8%). Under the rule that a change lands on a
   measured win, it waits for a scenario that writes state under a deep page every frame,
   which no `--bench` scenario does today (`stateful`, the nearest, spends 1.3% in the drains).
2. **Compare two chains unretained** (the same tip). `IdentityNode.structurallyEqual(_:_:)`
   walks two chains the same way: 6.2% of `session/notes` under `--bench`, 5.0% of `deep`, 2.9%
   of `session/settings`. The 10-17 attempt is the same idea with the mechanism that did not
   remove the counting. **Landed** (the commit after this document). Alone, against 1cc9dca33
   (`ab_bench.py`, 14 reps): `deep` −4.4% (−5.2 … −3.1%), `session/notes` −4.3% (−5.1 …
   −0.4%), `gradients` −2.7% (−3.3 … −1.7%), `fanout` −2.3% (−3.5 … −0.5%), four more
   indistinguishable, nothing slower; every frame the same (`frame_parity.py`). Profiled, the
   walk's retains and releases (3.3% of `session/notes`) are gone and its share fell from 6.2%
   to 3.5%.
3. **Aggressive cross-module optimisation** (tip: keep generic code where it is used). **A
   priced option for the owner.** `-cross-module-optimization` serialises every public function
   body, so an app's calls into TUI's public generics (modifiers, stacks, `Button.init`) can be
   specialised and inlined; the split's recovery did this by hand for the hottest crossings. It
   reaches nothing `package`. Measured 2026-11-28 on 1cc9dca33, release `Stress`:
   - **Xcode's 6.2.4 cannot build it:** `swift-frontend` crashes in TUIView, in the
     `CrossModuleOptimization` pass, on a parameter pack ("Abstract conformance with bad subject
     type", `each V` conforming to `View` and `Equatable`), the crash August met, now pinned to
     packs. Worth a minimised upstream report.
   - **swift.org's 6.4.2 builds it.** Against the same tree on 6.4.2 without the flag
     (`ab_bench.py`, 10 reps, a busy box): `kitchensink` −2.9% (−3.7 … −1.8%), `megalist` −3.9%
     (−5.1 … −2.6%), `textwall` −2.6% (−3.2 … −1.3%), `fanout` −3.9% (−4.5 … −0.7%),
     `session/notes` −1.2% (−2.8 … −0.9%); `churn`, `scrollfollow`, `deep` and `modifiers`
     indistinguishable; nothing slower. Resident memory +0.2 to +2.2 MB.
   - **The price:** the stripped `Stress` grows from 19,466,704 to 27,339,984 bytes (+40.4%),
     and its clean release build from 312.6 to 353.5 s (+13%).
   - **How it would ship:** `unsafeFlags` on the library modules behind a trait, as
     `DeadStripUnusedAPI` is, and only where the compiler takes it (`#if compiler(>=6.4)` in the
     manifest; 6.3 unmeasured). The owner ranks run time above bytes above compile time; 1–4% of
     run time for 40% of the bytes is the trade to decide. A narrower form (the flag on the few
     modules whose public generics an app calls per frame, TUIFoundation's stacks and modifiers)
     might keep most of the run time for less of the bytes, unmeasured.
4. **Fewer references in `RenderContext`** (tip: large values). Its copies and destroys are 7.6% of
   a `churn` frame (the environment's dictionary, the render cache, the state storage, the
   identity: four retains a copy, four releases a destroy). The render cache and the state storage
   are the same for a whole pass; behind one reference they would be one retain, not two, so at
   best a quarter of that share, and every read of either (545 sites, `context.renderCache` and
   `context.stateStorage`) would pay a second load. Not cheap, and not obviously a win.
5. **The environment's existential reads** (tips: existentials, large values). `outlined init
   with copy of Any` and `tryCast` are 1–3% of `churn` and `scrollfollow`: each read copies the
   stored `Any` out and casts it. A typed box per value would read without either, at a heap box
   per write. A storage redesign of the kind that measured slower on 2026-10-18; not cheap.
6. **Share a derived environment among siblings** (tip: large values, copy-on-write). Each of a
   column's rows that publishes the same axis from the same parent copies the parent's table
   again; a per-pass memo keyed by the parent's storage (`EnvironmentValues.storageWord`, which
   says it must keep the storage alive for the pass) and the relationship written would make that
   one copy a parent. Up to most of `churn`'s 5.1%, nothing for a page whose stacks do not
   alternate. Moderate: a memo with a lifetime rule, and siblings that then share one storage
   look alike to whatever keys by that word, so it wants the render-memo verifier's run as well
   as an A/B.
