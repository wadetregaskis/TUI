# Cross-module optimisation, hot modules (2026-11)

The owner's ruling OPT-CMO (a), 2026-11-28: before deciding on `-cross-module-optimization`, measure
it on the hot modules alone, bytes and speed, beside no CMO and CMO everywhere. Background:
[Swift optimisation tips, audited (2026-11)](<Swift optimisation tips, audited (2026-11).md>),
candidate 3, which measured CMO on the whole package (swift.org 6.4.2, 1cc9dca33): 1–4% faster on
five of nine `Stress` scenarios, stripped `Stress` +40.4%, clean release build +13%, and Xcode's
6.2.4 crashing in TUIView on a parameter pack.

**Result: the hot modules are where the bytes go.** CMO on TUIView, TUIFoundation and TUICore alone
costs 96% of the whole package's growth (+38.5% against +40.1%) and is no faster than CMO everywhere
(slower, if anything, on `session/notes`). A narrower CMO saves nothing worth having, so the choice
stays all or nothing: CMO everywhere, 1–3% faster on seven of nine scenarios for +40% stripped bytes
and a slower clean build, or no CMO.

## Which modules are hot

Time Profiler traces of config A's release `Stress --bench` (the steady state `ab_bench.py` times),
8 s each, attached by PID, read with `analyze_timeprofile.py`'s analysis. Its "by module" table splits
by binary only, and Instruments' demangled names drop the module, so each sampled function was given
the module of the mangled symbol at its address (`nm` of the unstripped binary; a specialisation
belongs to the module whose body it specialises). Self time, as a share of every sample:

| scenario | TUIView | TUIFoundation | TUICore | stdlib generics specialised in TUI | the next TUI module |
|---|--:|--:|--:|--:|--:|
| kitchensink | 6.6% | 1.7% | 1.6% | 3.7% | under 0.2% |
| churn | 8.7% | 7.2% | 2.9% | 4.5% | TUIStrings 0.4% |
| megalist | 5.4% | 0.9% | 1.3% | 2.7% | under 0.2% |
| session/notes | 8.9% | 5.5% | 7.6% | 6.1% | TUIStyling 0.7% (TUIApp 0.3%) |

`libswiftCore` is 44–49% of every scenario and malloc 6–14%. In `kitchensink` and `megalist` the
bench harness's own frame checksum (`Headless.mixed`, in the Stress module) is about 15%, the same in
every configuration. TUIApp is not hot in the steady state, so the hot set is the three modules above.

## Configurations

`git archive` copies of d9cd39575 in the scratchpad, `Package.swift` edited per copy (never
committed), release `Stress` built clean with swift.org 6.4.3 (`swiftly run swift +6.4.3 build -c
release -j 4 --product Stress`), one at a time, each through an ordinary build slot while other lanes
built:

- **A:** no CMO (SwiftPM's release default, `-enable-default-cmo`).
- **B:** `unsafeFlags(["-cross-module-optimization"], .when(configuration: .release))` on TUIView,
  TUIFoundation and TUICore, appended in a loop after the manifest's own per-target settings.
- **C:** the same flag on every TUI library module (the manifest's `libraryModules`, `TUI*`). The
  audit passed it package-wide on the command line. C's +40.1% matches that run's +40.4%, so the two
  ways of applying the flag cost the same.

## Results

Bytes are of `strip -x` copies. Speed is `ab_bench.py`, 10 reps, CPU time per frame, in the exclusive
slot (machine load 1.8–3.7, `XprotectService` busy), the change against A. "≈" is indistinguishable:
the 95% interval spans zero.

| config | stripped bytes | build s | kitchensink | churn | megalist | session/notes | deep | fanout | gradients | scrollfollow | textwall |
|---|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|
| A | 19,775,480 | 225 | | | | | | | | | |
| B | 27,395,144 (+38.5%) | 356 | −3.6% | ≈ (−3.1%) | −3.9% | ≈ (−2.4%) | ≈ | −2.6% | ≈ | ≈ | −2.8% |
| C | 27,710,024 (+40.1%) | 451 | −2.7% | −1.9% | −2.2% | −1.2% | ≈ | −2.8% | −1.9% | ≈ | −2.9% |

The intervals:

- **A → B:** kitchensink −4.9 … −2.1, churn −7.6 … +0.7, megalist −5.2 … −2.0, session/notes
  −13.2 … +0.6, deep −2.2 … +5.2, fanout −6.1 … −1.3, gradients −1.7 … +1.1, scrollfollow
  −1.5 … +0.3, textwall −4.2 … −0.7. This was the noisier of the two runs.
- **A → C:** kitchensink −4.2 … −1.6, churn −2.8 … −1.1, megalist −2.9 … −1.5, session/notes
  −2.3 … −0.4, deep −2.5 … +0.0, fanout −2.8 … −1.4, gradients −2.6 … −1.2, scrollfollow
  −1.6 … +0.1, textwall −4.3 … −1.4.
- **B → C directly** (10 reps): `session/notes` −3.2% (−13.7 … −0.5, faster), the other eight
  indistinguishable (churn −1.6, gradients −1.6, megalist −1.1, kitchensink +0.8). So C is never
  measurably slower than B.
- **Memory:** resident memory +0.2 to +2.2 MB for B and C against A. Nothing was slower in any run.

**The build times** were taken through an ordinary slot while other lanes built, so they are
indicative, not paired: load at the start was 3.3 (A), 16.1 (B), 10.6 (C). The order is what the
flag predicts, since B and C optimise and emit the serialised bodies again in every client module.
The audit's quieter whole-package pair was +13% (312.6 → 353.5 s). The largest single
`swift-frontend` rose from 3.7 GB (A) to 4.8 GB (B) and 4.7 GB (C).

**Xcode's 6.2.4 on B:** not re-measured. The build was queued behind the A/B runs, and when its slot
came the disk had fallen to 9 GB free (other lanes' builds), under the lane's 10 GB floor, so it
stopped before building. The audit's crash is in TUIView's `CrossModuleOptimization` pass on a
parameter pack, and TUIView is in B, so B should be expected to crash 6.2.4 as C does. Either way it
needs a `#if compiler(>=6.4)` gate.

## Why the hot modules carry the bytes

`-cross-module-optimization` serialises the bodies of a module's public functions so that clients
can inline and specialise them. TUIView, TUIFoundation and TUICore hold nearly all of TUI's public
generic API (the `View` machinery, the stacks and modifiers, the environment and identity), and
that is what an app's code and the leaf modules call. Their serialised bodies are inlined and
specialised again in every module that calls them; most of the growth is likely those copies (not
broken down by symbol here). The leaf
modules (controls, menus, pickers) have little that others call, so the flag adds little there:
C − B is 314,880 bytes over ~35 modules.

## Recommendation

- **Do not adopt CMO on the hot modules alone.** It costs 96% of the bytes of the whole package and
  is no faster than it, so it has no advantage over CMO everywhere.
- **If CMO is adopted, adopt C:**
  - the flag on every TUI library module, behind a trait as `DeadStripUnusedAPI` is;
  - only under `#if compiler(>=6.4)` in the manifest (6.2.4 crashes; 6.3 unmeasured);
  - release only.
- **The trade is the owner's** (runtime above bytes above compile time): 1–3% less CPU a frame on
  seven of nine scenarios, none slower, for +40% stripped bytes and a clean release build roughly
  13% (paired) to twice (this lane's loaded builds) slower. My reading is that 1–3% does not pay for
  40% of the binary. If the owner wants the run time, a trait that is **off by default** lets an app
  that wants it opt in, at no cost to apps that do not.
- **A cheaper route to the same run time:** the gains concentrate on a few crossings. Profile B
  against A to find which public generic bodies the inlining actually helped, and mark those
  `@inlinable` by hand, as the module split's recovery did. That costs bytes in proportion to the
  functions chosen, not to the whole public API. Not measured here.

## OPT-CMO-2 (b). Cross-module optimisation is an opt-in trait, off by default

The owner's ruling, 2026-11-29: C, as the trait the recommendation describes. `Package.swift`'s
`CrossModuleOptimization` adds `-cross-module-optimization` to every TUI library module (the
`TUI…` modules of its `libraryModules`, as C did), in release builds only, and only when the
manifest is compiled by Swift 6.4 or later (`#if compiler(>=6.4)`). On 6.2 and 6.3 the trait is
declared, so a dependency naming it resolves, and adds nothing. It is not among the default traits:
an app opts in with `traits: [.defaults, "CrossModuleOptimization"]`. Unlike the two size traits it
is not limited to macOS, since it is a compile flag with no link-time effect; it has been measured
on macOS only. The user's account is `ShippingAnApp.md`'s "Trading Size for Speed".

Checked when it landed (a80c846bb + the trait):

- **As a dependency:** a package depending on TUI by path with the trait on builds in release on
  swift.org 6.4.3, and `-v` shows the flag on TUIView's compile (and every other TUI module's), not
  on the app's own. SwiftPM accepts it there as it does the size traits' flags.
- **Release `Stress`, 6.4.3, one scratch build directory:** with the trait off, 19,792,144 bytes
  stripped, and byte-identical unstripped to a build with main's manifest, which re-planned to the
  same commands and compiled nothing. With `--traits default,CrossModuleOptimization`, 27,726,704
  bytes (+40.1%, as C's +40.1%): 96 swift compiles of 32 modules carried the flag, TUIView's among
  them, and `Stress`'s own did not.
- **Xcode's 6.2.4 with the trait on:** release `Stress` builds, and no command carries the flag:
  the `#if compiler(>=6.4)` gate keeps it from the compiler that crashes on it.

## Record

- Main at d9cd39575; every configuration built with swift.org 6.4.3 (swiftly).
- Binaries, traces and A/B outputs in the lane's scratchpad (`cmo/`), not kept.
- Lane brief: `plan/briefs/cmo-hot.md` (2026-11-29).
