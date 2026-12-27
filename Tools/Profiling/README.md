# Profiling TUI

Tooling for CPU-profiling TUI with Instruments' **Time Profiler**, from
the command line, with the results parsed into a ranked list of hot
functions. No GUI, no external Python packages — just the macOS toolchain
(`xcrun xctrace`) and the Python standard library.

## Why this exists

TUI's render pipeline is `@MainActor`-isolated, which blocks the
`ordo-one/benchmark` suite from measuring whole-view rendering (it traps
on a main-thread `DispatchSemaphore`; see
`Documentation/Performance/Benchmark coverage and deferred MainActor benchmarks.md`).
Instruments has no such limitation — it samples whatever thread is running,
and never needs to block the main actor to take a measurement — so the Time
Profiler can measure the real render path end to end. This directory makes
that repeatable.

> Do not read that as "the main thread *is* the main actor", which this
> README used to claim. It is false on Linux: from the first suspension
> point onward the main actor is drained by a cooperative pool thread, not
> the process main thread (measured; see the "Thread correctness" note in
> `Sources/TUICore/Concurrency/StackGuard.swift`). Profile by sampling
> the process, not by assuming which thread the render is on.

## Two profiling modes

| Mode | What it profiles | Status |
|------|------------------|--------|
| **B — end-to-end (this toolkit)** | The real `Example` driven through a PTY: input → 5-layer dispatch → render → diff → `write()` | ✅ working |
| **A — headless render harness** | `renderToBuffer(view:)` on fixed view trees in a tight loop — deterministic, fully CPU-bound, no input timing | ✅ working (`RenderHarness`) |
| **A′ — headless image harness** | `ASCIIConverter` over a picture, per cell and per pixel separately | ✅ working (`ImageHarness`) |

Mode B is the realism check. Mode A is the microscope for iterating on a
fix; it pairs with the existing `TUI_BENCHMARKS=1 swift package benchmark`
malloc/CPU counters for regression guards (benchmarks are opt-in behind the
`TUI_BENCHMARKS` flag).

> **`--attach` vs `--launch`.** Mode B has `drive.py` fork the app in a
> PTY and points `xctrace record --attach <pid>` at it. Some environments
> deny debugger attach entirely ("Not allowed to attach to process" — CI,
> locked-down VMs, sandboxes); there, Mode B cannot record. Mode A's
> harness needs no PTY, so Instruments can **launch** it
> (`xctrace record --launch -- RenderHarness …`), which those environments
> do allow. When attach is blocked, Mode A is the only profiling option.

## Prerequisites

- macOS with Xcode (`xcrun xctrace` — Instruments). The Command Line Tools
  have no `xctrace`: where `xcode-select -p` names them, `xcrun xctrace`
  fails ("unable to find utility"), so point `DEVELOPER_DIR` at an Xcode
  (`export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`) for
  the hand-run commands below. `record.sh` does this itself.
- `python3` (standard library only).
- Run from the repository root.

> Recording attaches Instruments to your own process; no `sudo` needed
> for locally-built binaries. The first run may prompt for Developer
> Tools access.

## Quick start

```bash
# Build (release+symbols), drive a scenario, record, and print hot functions:
Tools/Profiling/record.sh                 # 'tour', 15s, 50x160
Tools/Profiling/record.sh emoji 20        # hammer the 1212-row emoji list
Tools/Profiling/record.sh idle 12         # steady-state per-frame cost
Tools/Profiling/record.sh list 15 24 80   # List page in an 80x24 terminal
# Another product in Example's place, booted into a page by its own variables
# (Stress runs under its autopilot; see `record.sh` below):
PROFILE_PRODUCT=Stress TUI_STRESS_SCENARIO=fanout Tools/Profiling/record.sh still 12 24 80
# A page that draws its own frames, with the autopilot off so it is profiled alone:
PROFILE_PRODUCT=Stress TUI_STRESS_AUTOPILOT=0 TUI_STRESS_SCENARIO=app-shapes \
    TUI_STRESS_VARIANT=game-loop Tools/Profiling/record.sh still 12 24 80
# An app on TUI in its own package, built there in release: walked to a screen
# by the keys PROFILE_KEYS names, a step apart, and then left alone:
PROFILE_BINARY=../fun/.build/release/fun PROFILE_KEYS="right enter" \
    Tools/Profiling/record.sh keys 12 52 160
```

Traces land in `profiling-traces/` (git-ignored). `xctrace` also leaves its raw recording, an `instruments*.ktrace` of often hundreds of MB, in
the user's temp directory; `drive.py` removes the one its recording made.

## What a page costs to ARRIVE — `page_open.py`

`drive.py` measures a scenario running; this measures a page arriving, which is
what "slow to open" means. It resets the menu cursor, opens item *i*, and reads
until the output has been quiet, reporting wall time and bytes per round — in
ONE process, so a cost paid once per page per session shows up as round 0 and
nowhere else.

```bash
Tools/Profiling/page_open.py .build/release/Example 1,13,20 --rounds 4 --cols 200 --rows 50
PROBE_HOST=Apple_Terminal Tools/Profiling/page_open.py .build/release/Example 1
```

`PROBE_HOST` sets `TERM_PROGRAM`, which selects the per-host compensation walks
in `FrameDiffWriter` — those run only in emission, so `Stress --bench` cannot
see them. An animated page never goes quiet and reads as the `--quiet` cap;
that is a limit of the oracle, not a measurement.

## Deciding whether a change actually helped — `ab_bench.py`

Profiling says *where* the time goes. Deciding whether a change moved it is a
separate, and surprisingly easy to get wrong, question:

```bash
swift build -c release --product Stress && cp .build/release/Stress /tmp/old
# …make the change…
swift build -c release --product Stress && cp .build/release/Stress /tmp/new
Tools/Profiling/ab_bench.py /tmp/old /tmp/new                    # every scenario, ~1 h
Tools/Profiling/ab_bench.py /tmp/old /tmp/new --quick            # six of them, ~4 min
Tools/Profiling/ab_bench.py /tmp/old /tmp/new --scenarios fanout --reps 40
Tools/Profiling/ab_bench.py /tmp/old /tmp/new --cold             # all-miss frames
Tools/Profiling/ab_bench.py /tmp/old /tmp/new --cases timed      # the perf cases marked timed
Tools/Profiling/ab_bench.py /tmp/old /tmp/new --tags table,memo  # the perf cases with either tag
```

**Perf cases** (`Stress --cases`, `Sources/Stress/README.md`'s "Perf cases") are
timed as the sessions that play their scripts, `session/case:<id>`, each at its
case's own size whatever `--cols`/`--rows` say. `--cases` alone is every case,
`--cases timed` those the table marks `t`, and `--cases a b` the ones named;
`--tags` keeps those with any of its tags, with or without `--cases`. Both add
to `--scenarios` when it is given too, and a case the base binary lacks is
skipped as a scenario is. `sweep.py --cases`/`--tags` surveys the same
sessions. `frame_parity.py` and `ab_counters.py` read the cases unchanged: with
no `--scenarios` both take every session `Stress --sessions` lists, the cases'
among them, and `frame_parity.py` every variant too, the `cases` scenario's
pages among them; `session/case:<id>` names one case to either.

A timed case costs what a scenario does, about 90 s of a quiet machine at the
default 4.5 s × 10 reps for each of two binaries, which is why only the cases
marked `t` are in `--cases timed` and why that set is kept to about an hour
(`CONTRIBUTING.md`, "Performance tests"). A case's counts need no A/B at all:
`Stress --check-counts` compares them with the recorded ones in the gate. In
`sweep.py`'s table a case reports its rows per step, as a session does, and no
cell values, so its `cells` column is 0. To keep the timed cases' readings
from commit to commit, save the run's output for `perf_trend.py` (below).

**The scenario list comes from the binary**, not from this script — a hard-coded
list goes stale silently, and did: `menus` and `gradients` were added to
`Stress` and never added here, so every "full sweep" for weeks quietly skipped
the only scenario with a `Menu` in it. Which is the same failure the `menus`
scenario was written to fix. `animating` and `translucent` are still excluded by
name: both are driven by the harness's frame counter, so a fixed-iteration run
measures a different mix of in-flight work each time — ask for them explicitly
when the question is about animation or compositing.

**`--quick` is for iterating**, not for deciding. Six shapes — `deep`, `fanout`,
`menus`, `modifiers`, `anyview`, `framedcolumns` — at 12 reps: a deep tree, a
wide eager one, styled controls, modifier chains, type erasure, and an ordinary
page. Measured null test (one binary against a copy of itself, 12 reps):

    deep -0.2% [-0.8, +0.8]      fanout    -0.3% [-0.8, +0.3]
    menus -0.5% [-1.0, +0.4]     modifiers +0.2% [-0.5, +0.4]
    anyview -0.2% [-0.8, +1.0]   framedcolumns -0.4% [-1.8, +1.0]

So it resolves ~2% and up. Anything smaller, or anything you are about to
commit, gets the full sweep.

`--cold` resets the state store and render cache before every frame, so nothing
is ever served from a cache. (Before 2026-10-08 it replaced them without
emptying the old ones, which kept each frame's whole render alive — see
`Sources/Stress/README.md` — so cold numbers from before then are not
comparable with later ones.) The default (warm) run measures the steady state an
app spends its life in; `--cold` measures the other end — the first frame of a
page, and, more to the point, **the honest check on any change that trades a
cheaper cache hit for a dearer miss.** Run it whenever the change touched what
happens on a miss.

It prints a change, a 95% interval and a **verdict** per scenario:

```
scenario           iters     old µs     new µs   change           95% CI  verdict
modifiers           1077     1154.7     1492.3   +29.9%    +28.2%  +31.0%  slower
fanout               349     4724.5     4463.0    -5.7%     -6.7%   -2.2%  faster
anyview              727     1974.2     1996.2    +0.5%     -3.2%   +3.1%  indistinguishable
```

`indistinguishable` is the answer that matters. Two changes were committed and
reverted on 2026-08-12/13 (§31 and §33 of
`Documentation/Historical/Performance/Full performance profile of Stress and the Example (2026-08).md`) because a hand-rolled A/B gave
them a number with a sign where the honest answer was "cannot tell".

Four things make it trustworthy, and each was validated by measurement:

| | |
|---|---|
| **CPU time, not wall clock** | Reads the harness's `cpu-per-frame`. Preemption by everything else on the box no longer lands in the number. |
| **RAM beside CPU** | Reads the harness's `rss-peak` and prints `ram OLD->NEW` after the verdict. Plain medians, not a bootstrap: peak RSS barely varies between runs of one binary, so an interval on it would be theatre. A change over a megabyte is worth a look; below that it is allocator noise. |
| **Randomised run order** | A fixed order is a fixed bias — every hand-run pass showed whichever binary ran *second* as slower, including the pass where that was the original. |
| **Paired ratios + a bootstrap CI** | A and B run adjacent in time, so drift hits both; comparing per-rep ratios cancels it, and the interval prices what is left. |
| **Calibrated iteration count** | 300 iterations of a 160 µs scenario is 50 ms of measurement, mostly warm-up. Each run is sized to ~4.5 s (1.5 s with `--quick`), priced by a pilot of up to 1,000 frames: one of 30 priced `glide` by the frames before its first `scrollTo`, and its runs lasted minutes. |

**Noise floor** (identical binary against a copy of itself, machine at load
1.7 with a browser taking 27% of a core): `dashboard` ±0.7%, `table` ±1.7%,
`churn` ±2%, `fanout` ±3% at the then default 15 reps of 1.5 s and ±2% at 40. Run the null
test yourself — `ab_bench.py X X` — whenever you doubt a result; it costs one
command and tells you exactly what this machine can resolve today.

**The Table scenarios** (null test at 20 reps, 2026-09-21, quiet machine):
`table-churn` ±0.4%, `table-churn-wrapped` ±0.4%, `table` ±0.6%,
`table-multiline` ±0.5%, `truncate` ±1.0%. All five resolve a one-percent
change, which they need to: they are the corpus for the question of whether
`Table` should memoise its rows, and the counters in the `rows` / `cells`
column of a sweep move long before the clock does.

**Some scenarios cannot resolve anything small.** `megalist` and
`tables-vstack` null-test at **±15%** on this machine — their own run-to-run
spread swamps any change worth making. Both produced spurious verdicts on a
change that was fine (`tables-vstack` "+3.7% slower", `megalist` "+7.8%"), and
the null test is what exposed them. Check a scenario's floor before trusting
its verdict.

**One false positive per sweep is expected.** Seventeen scenarios at 95%
confidence means roughly one verdict per run is wrong by chance. Treat a
`faster`/`slower` whose interval *edge* sits on zero as a prompt to re-test —
`--reps 40 --seed <something else>` — not as a result. That is exactly what
happened to `table` in commit 114f7fa9: +0.7% [+0.0, +1.6] "slower" on the
first pass, +0.5% [-0.1, +1.0] indistinguishable on the second.

**Two tuning knobs that measured worse, so they are not options:** taking the
minimum of several runs per binary per rep (widened `fanout` to ±5% — the min
is a biased estimator whose bias tracks the local noise, and the extra runs
push A and B further apart in time, weakening the pairing); and shorter runs
with proportionally more reps (helped `churn`, hurt `fanout`, which needs
enough frames to amortise process start-up).

**Longer runs, fewer reps** is the knob that did pay, and why a run is 4.5 s
and a sweep 10 reps (2026-10-27, the owner's suggestion). Null tests of one
binary against itself on `keyrows`, `menus`, `stateful`, `table` and
`geometry`, mean 95% interval width:

| run × reps | time per binary per scenario | mean width | false verdicts |
|---|---|---|---|
| 1.5 s × 15 (the old default) | 22.5 s | 4.3% | 1 of 5 |
| 1.5 s × 30 | 45 s | 4.3% | 0 of 5 |
| 3 s × 10 | 30 s | 1.9% | 2 of 5 |
| 4.5 s × 10 (two rounds) | 45 s | 2.4%, 2.5% | 0 of 10 |
| 7.5 s × 6 | 45 s | 2.5% | 0 of 5 |

Doubling the reps at 1.5 s bought nothing; tripling the run length halved the
interval. A burst from something else on the box lands on one binary's run,
and a longer run averages it into the rest; process start-up is spread over
more frames too. `3 s × 10` looked tighter still, but two of its five null
tests came back `faster`/`slower` at the edge of a narrow interval — chance,
or a bootstrap of ten short runs claiming more than it knows — while
`4.5 s × 10` gave none in ten, so the longer run is the default.
The full sweep takes twice as long as it did, about an hour.

## How the timings move across commits — `perf_trend.py`

An A/B answers one question about two builds. Drift that no single A/B was set
up to catch shows only across many: the owner's ruling A-PERFCASE-3
(2026-11-14) keeps a timing trend, as a CSV in the working notes, never in the
repository. (The counts' trend needs no file of its own: it is the git history
of `Sources/Stress/Cases/RecordedCounts.txt`.)

```bash
Tools/Profiling/ab_bench.py /tmp/old /tmp/new --cases timed | tee ab.log
Tools/Profiling/perf_trend.py ab.log --sha "$(git rev-parse --short=9 HEAD)"
Tools/Profiling/perf_trend.py --report             # the last 5 readings of each
Tools/Profiling/perf_trend.py --report --last 10
```

It reads the saved output and runs nothing. Each result row becomes one CSV
row of the **new** binary's reading: `date` (the log's own time, when the run
finished), `sha` (`--sha`, else this checkout's `HEAD`: name the commit the
new binary was built from), `host`, `load` (as `ab_bench.py` printed it at the
start), `metric` (`cpu` or `wall`, with `-cold` for a `--cold` run, so readings
of different kinds are never compared), `scenario` (a case is
`session/case:<id>`), `iterations`, `median_us`, `ci_low_pct` and
`ci_high_pct` (the 95% interval of the change against the run's base, as
printed) and `rss_mb`. A log appended twice adds nothing the second time.

The CSV is `--csv F`, else `$TUI_PERF_TREND_CSV`, else
`~/Documents/TUI-session-notes/perf/trend.csv` when that folder exists.
With none of them it writes nothing and says so.

`--report` prints, per scenario and metric, the last N rows, and the change of
the latest median from the first of them beside the widest interval
half-width among them: `within` or `beyond` it. Read `beyond` as a reason to
A/B those two commits, not as a result. The interval is a paired A/B's, from
one sitting; two readings from different days are unpaired, on a machine whose
load differed, and move by more than that.

Its tests run with `python3 Tools/Profiling/test_perf_trend.py`, with no build.

## `ab_bench.py` is blind to the whole output half — `emit_bench.py`

`--bench` is a counted `renderToBuffer` loop with **no PTY**. Everything
downstream of the frame buffer therefore never runs:
`FrameDiffWriter.buildOutputLines`, the per-line right-edge clip, the per-host
cursor-compensation walks, the diff, the writes. `buildOutputLines` is called
only from `RenderLoop`, and `ab_bench.py` never starts one.

That is not a small blind spot. It is where every terminal quirk workaround in
the framework lives, and a change there can be measured by `ab_bench.py` as
exactly zero while being worth 2% of a real app's CPU.

The one-command proof, worth re-running whenever this is doubted — force the
heaviest compensation walk of any host and compare it against the lightest:

```sh
TERM_PROGRAM=Apple_Terminal $BIN --bench --scenario dashboard --iterations 4000
TERM_PROGRAM=ghostty        $BIN --bench --scenario dashboard --iterations 4000
```

144.3 µs vs 143.7 µs — identical. If emission were in the timed region it
could not be.

`emit_bench.py` measures that half. It runs the app for real — a PTY,
`--autopilot`, the host forced by environment — and reads the process's own
CPU time over a fixed window, the technique `idle_cpu.py` already established
here (`ps -o cputime=`; `RUSAGE_CHILDREN` reads 0 for a live child). The
statistics are `ab_bench.py`'s, for the same reasons: CPU time not wall clock,
order randomised per rep, paired ratios, a bootstrap interval, and
"indistinguishable" whenever that interval touches 1.0.

```sh
Tools/Profiling/emit_bench.py /tmp/old /tmp/new --host Apple_Terminal
Tools/Profiling/emit_bench.py /tmp/old /tmp/new --scenarios dashboard --window 8.0
```

**Its resolution is coarser than `ab_bench.py`'s**, and the reason is `ps`:
CPU time comes back in centiseconds, so a scenario burning 0.25 s over the
window has two significant digits and ties are common. Lengthen `--window`
before believing a small number — the same measurement went from ±5.2% at
`--window 3.0` to ±3.5% at 8.0. A tie is reported as indistinguishable, not
as a verdict.

## Whether two builds draw alike — `frame_parity.py`

```
Tools/Profiling/frame_parity.py /tmp/old /tmp/new                 # every scenario, variant and session
Tools/Profiling/frame_parity.py /tmp/old /tmp/new --scenarios app-shapes/grouped-feed session/log
```

Runs each scenario on both binaries with `--bench --frame-checksums` and
compares every frame's content checksum, naming the first frame that differs.
It is the oracle for a change that must change no output — a refactor on a hot
path, or SCROLL-FIT's P1 (`Documentation/Historical/Scrolling/SCROLL-FIT design.md`,
gate 4) — over the scenes, sizes and input the scenarios make, which the suite
does not draw. Try `--cols`/`--rows` too: a narrow terminal takes other paths.

## What a change did, in counts — `ab_counters.py`

Times need a quiet machine; counts don't. `ab_counters.py` runs every scenario
(`--bench`, a fixed `--iterations`) and every session (`--session --census`, a
fixed `--steps`) on two builds and prints each count that moved by more than
`--threshold` percent (1 by default): memo hits, lookups and stores, rows
composed and served, cell values, bytes written per step and per action, the
observation census, the re-check, and with `--allocs` every allocation the
process makes (`AllocCount/alloc_count.c`, macOS). The counts are read off the
harness's output, not listed in the script, so a counter `Stress` starts
printing is compared from then on; times, sizes, percentages and per-step rates
are left out. A bench's `checksum` is compared for equality: a difference means
the two builds drew different pictures.

```sh
Tools/Profiling/ab_counters.py /tmp/old /tmp/new                     # two binaries
Tools/Profiling/ab_counters.py main WORKTREE --allocs                # builds both
Tools/Profiling/ab_counters.py HEAD~1 HEAD --scenarios fanout session/inbox --all
```

Each side is a `Stress` binary, a git revision, or `WORKTREE`. A revision is
built in release in a temporary checkout, which is removed with its build once
the binary is copied out: a few GB of disk while it lasts. `TUI_RUN_WRAPPER`
prefixes the builds, as in `Tools/Dev/quick.py`.

An A/B tool, not a gate: nothing is checked in, nothing fails. A count moving
can be the point of the change — a memo serving more — so read what moved
against what the change meant to do. Allocation counts repeat to within about
1% between runs of one binary (a session measured −0.7% against a copy of
itself); everything else here repeats exactly. Body runs are counted too
(`bodies/frame` on a bench, `bodies` on a session's memoized-rows line): every
composite `body` the walks evaluated, `RenderCache.RowWork.bodies`.

## Caches that keep growing — `cache_growth.py`

```sh
Tools/Profiling/cache_growth.py .build/release/Stress                    # every session, 3000 steps
Tools/Profiling/cache_growth.py .build/release/Stress --sessions log --steps 20000 --every 100
```

Plays each session with `Stress --session ID --cache-sizes N`, which prints
every N steps how many entries each table holds — the render cache's, the
state storage's, the lifecycle manager's (`HeadlessApp.cacheEntryCounts`) —
and names each table that is still growing over the last half of the run,
after a warm-up: a least-squares line through those samples that rises by more
than `--min-growth` percent (5) and `--min-entries` (2), with the table's floor
and peaks both higher in the last quarter than in the first half. A table that
rose and levelled off fits a flat line there and is not reported, however high
it stopped; nor is a sawtooth, a cache trimmed now and then, whose floor stays
put (the measure memo swings between about 70 and 385 entries on `log`). The largest tables at the end are listed as well, since a bounded
cache can still be bigger than it should be. A tool, not a gate: `accumulate`
grows on purpose, and a table a session legitimately fills reads as growth
until its run is long enough to see it stop.

## Input to frame — `input_latency.py`

```sh
Tools/Profiling/input_latency.py .build/release/Example                  # list, table, scroll, mouse
Tools/Profiling/input_latency.py /tmp/old /tmp/new --scenario list --reps 6
Tools/Profiling/input_latency.py .build/release/Example --gap 0.1         # one frame per input
```

The whole loop's latency, which a frame cost can't show: the app in a PTY, the
`drive.py` scenarios played into it, and for each input the time from writing
it to the end of the first frame read after it. A frame's end is in the byte
stream — the synchronized update's `ESC [ ? 2026 l` (`TUI_SYNCHRONIZED_OUTPUT=1`
is set) — so nothing is guessed from silences. Prints p50, p95 and max per
scenario and binary, the inputs that got no frame, and the spread of the
per-rep medians, with binaries run in an order shuffled per rep.

Two limits. Inputs sent faster than frames finish share the next frame, each
charged from its own write, which is what a user feels under that stream;
`--gap` spaces them so each gets its own. And an animating page draws frames on
its own, one of which can be taken for an input's: use the still scenarios.
Wall time, so as noisy as the machine: compare medians over several reps, and
read a difference inside the per-rep spread as none. Not a CI gate.

## What it is like in real Ghostty — `ghostty_e2e.py`

Every tool above reads the app through a PTY that swallows its bytes at once, so none sees what the terminal then does
with them. On 2026-12-21 that hid the worst of a slowness for a day: fun's Lightfoot, 44 frames a second out of the app,
was **7 frames a second on the glass, half a second late**, with Ghostty holding a whole core.

```bash
Tools/Profiling/ghostty_e2e.py BIN --setup '{wait 3}{enter}{wait 1}' --key '{+space}{-space}' --secs 8 --cells 193x66 --glass
Tools/Profiling/ghostty_e2e.py BIN … --sample ghostty.txt --app-sample app.txt --shot window.png --dump stream.bin
Tools/Profiling/ghostty_e2e.py --replay stream.bin --cells 193x66 --glass          # the same bytes, no app
```

It opens a Ghostty of its own (never the user's), runs the app in it through a proxy, types the keys, and asks the
terminal for its status after every frame. `behind` is how long the terminal took to READ a frame. `GLASS` (`--glass`) is
what matters to a person: the frames SHOWN a second, how `late` each was after its last byte, and how long a key took to
show. The proxy numbers each frame in black and white cells and a watcher reads them off that window with
ScreenCaptureKit, so it needs Screen Recording, and the window has to stay on the screen.

It quits that Ghostty itself, however the measurement ends: a failure, a time limit, Ctrl-C or a `kill`. Should the
tool be killed outright (`kill -9`), the proxy inside sees it gone within a second and ends, which closes the window.

`picture_streams.py` writes streams to replay with no app at all: a picture cut into images of a given size, standing
still, sent again, or edited in place. It is how a terminal's price for a run of picture cells is measured apart from its
price for bytes and for images. What Ghostty charges is in the
[terminal survey](../../Documentation/Terminals/Terminal%20compatibility%20survey.md#what-a-picture-costs-ghostty-to-draw).

Read `behind` near 0 with a high `late` as the terminal's renderer being the bottleneck, not its parser or the bytes.
Compare builds back to back and take two runs of each: the numbers include a real window server.

## The pieces

### `record.sh` — orchestrator
Builds `Example` in release with `-g`, drives the chosen scenario
under the Time Profiler, then analyzes the trace.
`record.sh [scenario] [seconds] [rows] [cols]`.
`PROFILE_PRODUCT` builds and drives another product in Example's place.
`PROFILE_BINARY` drives an executable built elsewhere, and builds nothing; its
`keys` scenario sends the keys `PROFILE_KEYS` names (`up`, `down`, `left`,
`right`, `enter`, `tab`, `esc`, `space`, or characters to type), 0.3 s apart,
and then sits still as `still` does.

A PTY reports no pixels, so an app driven through one knows no cell size and
draws no `Canvas` in the terminal's own pixels. `PROFILE_CELL_PIXELS=16x34`
gives the PTY Ghostty's cell (`drive.py` sets the window's pixels to the cells
times that); with `TUI_GRAPHICS=1` and `TUI_GRAPHICS_COMPRESSION=1` the app then
sends what it would send Ghostty:

```bash
PROFILE_CELL_PIXELS=16x34 TUI_GRAPHICS=1 TUI_GRAPHICS_COMPRESSION=1 TUI_TERM_PROGRAM=ghostty \
    PROFILE_BINARY=../fun/.build/release/fun PROFILE_KEYS="t o a d i e enter" \
    Tools/Profiling/record.sh keys 20 48 160
```

It builds with Xcode's toolchain, not whatever `swift` is first on PATH (often
swiftly's, which may not build main, and a build with one compiler after
another's flips the whole `.build` between them). The Xcode is the caller's
`DEVELOPER_DIR` if set; else `xcode-select -p` if that is an Xcode (not the
Command Line Tools); else `/Applications/Xcode.app`; else the first
`/Applications/Xcode*.app`. `record.sh` exports that `DEVELOPER_DIR`, so the
`xctrace` calls in `drive.py` and `analyze_timeprofile.py` use the same
Instruments, and builds with its `xcrun --find swift`. `PROFILE_SWIFT` names
another `swift` to build with:
`PROFILE_SWIFT=$HOME/.swiftly/bin/swift Tools/Profiling/record.sh still 5`.

The build runs in a fixed environment (`env -i` with `HOME`, a `PATH` of the
swift's own directory and the system's, and only the variables that pick the
toolchain, SDK and package graph: `DEVELOPER_DIR`, `TOOLCHAINS`, `SDKROOT`,
swiftly's, `TUI_BENCHMARKS`), so a second run on unchanged sources builds
nothing: about a second instead of 3–5 min. With the caller's environment it
rebuilt the whole of release Stress most runs, because that environment
changes between runs (`TUI_STRESS_SCENARIO` names the page), a changed
environment makes SwiftPM plan the build afresh, and a fresh plan writes the
default traits' defines (`-DDeadStripUnusedAPI -DUnexportTUISymbols`) in a
Set's order, which differs per process: when the pair swaps, every Swift
module's command line differs and all of them recompile (measured
2026-11-29). The flags, so the binary, are unchanged, and the driven app
still gets the caller's environment. Another release build in the same
`.build` with a different environment (a plain `swift build -c release`
from your shell) re-plans it, so the next `record.sh` re-plans once more,
with even odds of a full rebuild.

With `PROFILE_PRODUCT=Stress`, `record.sh` turns Stress's autopilot on
(`TUI_STRESS_AUTOPILOT=1`) unless the caller set it. Without it, a `still`
recording of a Stress scenario was all but empty: Stress's interactive shell
shows a scenario at rest, so with no input nothing changes, the app draws its
first frame and then sleeps, and the Time Profiler has nothing of the app's to
sample. `fanout` for 12 s at 80x24 (2026-11-17) gave 4 ms of main-thread samples
in the Stress module, the rest kernel wake-ups; with the autopilot, 556 ms in
Stress and 1,809 ms on the main thread. The autopilot bumps Stress's frame
counter every 33 ms and its footer reads the counter, so a frame is drawn about
30 times a second: a scenario that reads the counter too changes its content
each frame, and one that does not is redrawn around an unchanged page, which is
a memoized frame's cost, not a cold one's (`--bench --cold` is that). Example
needs nothing like it: its pages breathe a focus ring, which draws frames on its
own. Set `TUI_STRESS_AUTOPILOT=0` for a page that animates by itself
(`app-shapes/game-loop`), so the profile is its own loop and not the footer's
too.

### `drive.py` — PTY driver
Launches a binary inside a pseudo-terminal (so raw mode + `TIOCGWINSZ`
work), feeds it scripted keyboard/mouse input, and drains output so the
child never stalls. Scenarios: `tour`, `list`, `table`, `emoji`,
`scroll`, `mouse`, `idle`, `progress`, and `tabviews` (sits on the Tab
Views page, whose mascot tabs draw each bundled picture a few cells wide:
for its `peak-rss=`), and `images` (opens the Images page and steps
through its pictures with `p`, each drawn as large as the page allows).

```bash
# Drive without profiling — a fast sanity check that the app responds:
.build/release/Example        # don't run this directly; use:
swift build -c release --product Example
python3 Tools/Profiling/drive.py \
    "$(swift build -c release --product Example --show-bin-path)/Example" \
    --scenario mouse
```

With `--trace`, it fails (exit 3, `[drive] ERROR: no trace recorded at …`,
xctrace's last lines on stderr) when the `.trace` bundle is missing or empty
or xctrace exited non-zero: xctrace can write nothing (no Xcode under `xcrun`,
an attach the system denied, an unknown template) and the run would otherwise
look like any other.

Keyboard input is raw terminal bytes (arrows = `ESC[A/B/C/D`, page jumps
= the `ContentView` shortcut chars). Mouse input is SGR 1006 reports
(`ESC[<button;col;row;M/m`). It returns to the main menu with two
Escapes — one may only close a combo field's suggestions — and quits the app
with ⌃Q from there; an app that does not quit is reported as an error (exit
2), since the scenario's keys went somewhere it did not mean them to.

It starts the scenario at the app's first output, or at `--settle` seconds
(0.6 by default) if nothing comes: a deadline, not a pause. That first output
is its sign the app has claimed the terminal (TUI switches to the alternate
screen just before it enters raw mode, and every scenario's first step drains
at least 0.1 s before it writes). If the deadline passes with nothing read it
warns (`[drive] WARNING: the app wrote nothing within --settle …`), since keys
sent to a PTY still in its cooked defaults are echoed into the stream, ⌃Q is
taken as XON, and raw mode's TCSAFLUSH discards whatever was queued. A longer
`--settle` costs nothing when the app is quick. `test_drive.py`'s stand-ins
write a marker once they are in raw mode, for the same reason, and pass a
30 s settle.

The app runs with `TUI_CONFIG_DIR` set to a fresh temporary directory,
deleted when the run ends, so a profile neither reads nor writes your own
settings and every run starts from the defaults. Set `TUI_CONFIG_DIR`
yourself to profile against a particular saved state; that directory is used
as given and kept. `python3 Tools/Profiling/test_drive.py` checks both.

Its last line ends with `peak-rss=` and `cpu=`: the app's peak resident set
and its CPU time (user and system) over the whole run, startup and the way out
included, read from the `wait4` that reaps it. That is the Example's RAM and
CPU over a scripted session, which `Stress`'s `rss-peak` (a headless loop)
cannot stand in for. The peak barely varies between runs of one binary (46.2
to 47.7 MB over six runs of `list`); read a difference under a megabyte as
none. The CPU time moves by several percent: compare medians of runs
alternated between two binaries.

`--dump OUT.ansi` writes the app's output exactly as it arrived, and beside it
`OUT.ansi.steps.json`: the scenario, the size, and one marker per scripted
step — its index, the input sent (`ESC[B`, `-`, or empty for a pause), and
the dump `offset` at the moment it was sent. Startup is marker 0, at offset 0.
The bytes from one marker to the next are what the app wrote in answer to that
step, as near as a PTY can say: a slow frame can spill past the next marker,
since nothing in the stream says where a frame ends. The markers live in a
sidecar, not in the stream, so every byte count taken from the dump is still
the app's own. `test_drive.py` checks that the stream is unchanged, that no
marker falls after its own step's reply, and that most fall after
the previous step's.

### `analyze_timeprofile.py` — trace → hot functions

> **`--blame` is usually the one you want.** Self time says where the CPU was,
> and for this framework the honest answer is `swift_release`, `swift_retain`
> and `malloc` — true, and useless, because none of them is a thing anyone can
> go and fix. `--blame` credits each sample to the nearest TUI frame
> *beneath* the leaf, turning "the runtime is busy" into "this function is
> making it busy". With a regex it restricts to samples that bottomed out in a
> particular kind of work:
>
> ```sh
> python3 Tools/Profiling/analyze_timeprofile.py t.trace --blame
> python3 Tools/Profiling/analyze_timeprofile.py t.trace \
>     --blame 'swift_retain|swift_release|_malloc|tiny_|Metadata'
> ```
>
> On the `menu` tree the leaf view said 55% libswiftCore and named nothing
> actionable; `--blame` said environment access 15.8%, `AnyIterator.next()`
> 9.2%, identity nodes 3.8%, string building 3.3% and array regrowth 3.0%.
> Those shares were taken before 2026-10-08, so they count each distinct stack
> once; see "Shares quoted before 2026-10-08" below.

**`--within PATTERN`** is the other way round: it keeps only the samples with
a frame matching PATTERN (a regex) somewhere on the stack, and ranks what
THEY spent their time on — what one function's inclusive time is made of,
leaves and all. Percentages stay shares of the whole profile, so the same
command over a before and an after trace compares directly:

```sh
python3 Tools/Profiling/analyze_timeprofile.py t.trace --within 'viewValueHash' --top 30
```

On the value hash's wiring (`fanout`, 2026-09-29) it said that 238 ms of the
hash's 422 — more than half — was the main actor's executor check
(`swift_task_isCurrentExecutor`, `Actor.unownedExecutor`, `MainActor.shared`,
the metadata accessors under them), which the inclusive view spreads across
every closure the hash passes to `withUnsafeBytes`, and no leaf ranking puts
together. Those milliseconds were taken before 2026-10-08, so they count each
distinct stack once; see "Shares quoted before 2026-10-08" below.

**`--without PATTERN`** drops every sample with a frame matching PATTERN
before anything is counted, so the work it names is in no share and not in the
total either. It is for a harness's own work. `Stress --bench` checksums every
frame it draws and reads the thread's CPU clock around it. Both happen outside
its timed region but inside a profile: on `kitchensink` (2026-12-15) they were
2.4 s of 8.1 s, and every share the profile reported was about 30% too small.

```sh
python3 Tools/Profiling/analyze_timeprofile.py t.trace --process Stress \
    --without 'Headless\.(contentChecksum|isBlank|hasVisibleContent)|threadCPUNanoseconds'
```

**`--callers PATTERN`** and **`--callees PATTERN`** look one level either side
of a function: who called it, and what it was calling (the outermost match's
callee, its own time as `<self>`, so the shares add up to its inclusive time).
`--within` ranks every level at once; `--callees` keeps the split by callee, as
in what each kind of replayed registration costs a memo's serve:

```sh
python3 Tools/Profiling/analyze_timeprofile.py t.trace --thread main --callees replayEffects
```

**Profiling the live app, emission included.** Instruments cannot `--launch`
a PTY app and `--attach` is denied here, but `xcrun xctrace record
--all-processes --time-limit 8s` records everything on the machine while
`idle_cpu.py` drives the app under autopilot; `--process <name>` then keeps
only that process's samples. That is the only profile that shows the output
half of a frame (`FrameDiffWriter`, the cell diff, `SGRState`), which
`--bench` never runs. The recording is large and Instruments leaves an
`instruments*.ktrace` of 100–900 MB in `$TMPDIR` after EVERY recording —
delete both once analysed.
Exports the trace's `time-profile` table via `xctrace export` and
aggregates CPU time into five views:

- **Self time** — leaf frame of each sample (where the CPU actually was)
- **Inclusive time** — every distinct function on a sample's stack
- **By module** — your code vs. system libraries
- **App only (self / inclusive)** — restricted to TUI / Example

```bash
python3 Tools/Profiling/analyze_timeprofile.py profiling-traces/emoji-….trace
python3 Tools/Profiling/analyze_timeprofile.py TRACE --thread main --top 40
python3 Tools/Profiling/analyze_timeprofile.py TRACE --state all   # include off-CPU
python3 Tools/Profiling/analyze_timeprofile.py TRACE --process Stress  # one process of an --all-processes trace
```

**What a percentage is a share of:** every sample the filters keep
(`--state`, `--thread`, `--process`), each with its weight, which is 1 ms per
sample in a Time Profiler recording. The header gives the counts. `rows=` is
every sample in the export, and `counted=` is the ones the filters kept; under
`--state all` with no other filter the two are equal. `--within` keeps that
denominator and narrows only the numerators. So the header, threads
included, still counts every sample the filters kept, and the `within` line
says how many of them had a matching frame.

**Why a custom parser instead of DuckDB?** Instruments' XML writes anything it
has written before as a reference, at two levels. For a frame, the first
occurrence is `<frame id="11" name="swift_release">` and every repeat is
`<frame ref="11"/>`, with no name. For a whole stack, the first sample with it
carries `<backtrace id="10">` and its frames, and every later sample with the
same stack carries only `<backtrace ref="10"/>`, with no frames at all. A tool
that misses either kind (the common DuckDB exporter misses frame refs)
**undercounts exactly what repeats, which is the hottest work**. This parser
resolves every ref it reads (a sample's weight, thread, process, state and
stack, and the stack's frames and binaries), so each sample counts once with
its weight, and it reports on stderr any of those refs it cannot resolve. The
export's refs for a sample's core, a binary's path and a process nested in a
thread feed no number, so it does not read them. A sample xctrace recorded
with no stack (`<sentinel/>`; 2 rows of about 300,000 in twelve traces) is
counted as `<no backtrace>`, which stands for both its function and its
module. It is a placeholder, so no `--within`, `--blame`, `--callers` or `--callees`
pattern matches it.

> **Shares quoted before 2026-10-08 count each distinct stack once.** Until
> then this parser resolved frame refs but not backtrace refs. A repeated
> stack came out empty and was skipped, so it kept only each stack's first
> sample: 21–64% of the samples in that day's traces, with the hottest stacks
> under-weighted most. In one trace of Stress's `app-shapes`, the app's own
> sort was 19.1% inclusive before the fix and 75.2% after. The percentages in
> earlier commit messages, and this README's examples, were computed that way.
> Treat them as indicative; a full count may rank them differently.

### `idle_cpu.py` — idle-cost probe
Launches the app in a PTY, waits a settle period (optionally sending keys
to reach another screen first), then measures CPU time and render output
bytes over a no-input window. A static screen must approach 0% CPU and
0 bytes/s; an animating one (spinner, focused pulse, text cursor) is
non-zero continuously. This is the probe behind the demand-driven
animation-clocks work.

```bash
python3 Tools/Profiling/idle_cpu.py BIN [settle_s] [window_s] [keys]
python3 Tools/Profiling/idle_cpu.py BIN 3 10 --page spinners --wakeups
```

`--size COLSxROWS` sets the terminal's size (120x40), and `--cell-pixels WxH`
reports a cell's size in pixels with it, as a terminal that draws pictures
does, so that with `TUI_GRAPHICS=1` in the environment the app draws them.
`--sample FILE` records `/usr/bin/sample` of the app over the window, and a
window with any bursts also prints **CPU ms/burst**, what each frame cost: the
reading for a page that draws every frame and holds a core, where CPU % can
rise no further. Stress's `pixel-swarm`, a picture canvas, in a debug build:

```bash
TUI_GRAPHICS=1 TUI_STRESS_SCENARIO=app-shapes TUI_STRESS_VARIANT=pixel-swarm TUI_STRESS_AUTOPILOT=0 \
    python3 Tools/Profiling/idle_cpu.py .build/debug/Stress 4 6 --size 110x40 --cell-pixels 9x18
```

`--page NAME` launches the binary with `--page NAME` (the Example lands on that
`DemoPage` case without navigating); positional `keys` still drive there by
keystroke instead. The child always runs with `TUI_CONFIG_DIR` pointed at a
fresh temporary directory, removed afterwards, so a probe never touches the
user's settings.

Three numbers per window, plus one on request:

| | |
|---|---|
| **CPU %** | `ps -o cputime=` before and after (`RUSAGE_CHILDREN` reads 0 for a live child). Centisecond resolution: lengthen the window before believing a small one. |
| **bytes/s** | Render output drained from the PTY. |
| **bursts/s** | Reads that arrive more than 5 ms after the previous one — roughly one per frame or replayed tick that wrote something. A wake that wrote nothing is invisible to it. |
| **idle wakeups/s** (`--wakeups`) | `top -l N -s 1 -pid PID -stats pid,cpu,idlew` sampled across the window. IDLEW is cumulative, so the reading is the difference between the first and last sample, per second — never a single row. Counts every exit from idle, whether or not it drew. macOS only. |

For an A/B, alternate the two binaries run by run (five each is the minimum
worth reporting) on a machine whose load average is below about 1.5, with
nothing building, testing or benchmarking, and report the median and spread of
each column. A single run of an animated page moves by several percent.

## How fast an animation really steps — `animation_rate.py`

`idle_cpu.py` says what an animated page costs; this says whether it is running
at the rate it asked for, which the cost cannot tell you (a clock that runs slow
makes a page look cheaper). It decodes the child's output with `pyte`, times
every change of every cell's character, groups adjacent animating cells into one
animation, and prints each one's median change interval beside its nominal
`SpinnerStyle.interval` — parsed from `Spinner.swift`, so the table cannot
drift — and the ratio.

```bash
python3 Tools/Profiling/animation_rate.py BIN 12                 # the Spinners page
python3 Tools/Profiling/animation_rate.py BIN 12 --page progress  # medians only
```

A ratio near 1.00 on every style is the goal. The same ratio well above 1 on
every style at once means the animation clock loses time, not that any one
spinner asks for the wrong duration. Only character changes are seen, so a
colour-only animation (a breathing focus ring) is invisible, and needs `pyte`
like `page_open.py`. **pyte abandons a write at a U+FE0F** (VS-16): a row with
an emoji-presentation cluster reads truncated whatever the app sent — use
`Tools/Smoke/raw_probe.py` for those.

### `analyze_stream.py` — where the BYTES went
Attributes the output a run produced, rather than the time it took. Give it a
stream captured by `drive.py --dump OUT.ansi` and it splits it into the three
things a stream can be — styling (SGR), positioning and erasing (other CSI),
and the cells themselves — then replays it through a minimal terminal model to
say how much of the styling was *necessary*. That last part is the point: a
frame can be correct, fast to produce, and still spend most of itself
restating a colour the terminal already had.

```bash
python3 Tools/Profiling/drive.py BIN --dump /tmp/frames.ansi
python3 Tools/Profiling/analyze_stream.py /tmp/frames.ansi
```

Two estimates price output changes before anybody builds them
(`Documentation/Historical/Terminals/Ghostty VT reference adoption study.md`, O2 and O3):

- **`--runs`** counts, against today's stream, what each of O3's four byte
  trims would save on its own: the padding a whole-line row writes after its
  `ESC[2K` (the erase already painted those cells — counted only where a
  trailing blank shows nothing but the background in force at the erase, so
  a reversed or differently coloured run to the row's end, such as a selected
  row's highlight, is not padding), blank runs of five or more
  at a span's end that `CSI n X` could erase (only where the blanks carry
  nothing an erase would lose, such as an underline), absolute moves to a later
  column of the row the cursor is on that `CSI n C` could replace, and the `;1`
  of a column-1 `CSI r;1 H`. The four overlap — a move counted under CUF may
  also be a column-1 move — so they are not added up.
- **`--shift`** is O2's hardware-scroll estimate. It replays the stream
  through `pyte`, step by step from the markers file, and asks of each step
  whether a band of at least four rows moved by k whole rows (|k| up to half
  the height). Where one did, it counts the bytes the step spent on the band,
  less what painting the rows a scroll exposes would cost and the ~20 bytes of
  `CSI a;b r`, `CSI k S` and `CSI r`. It prints the total, the share, the
  shifts used, and the three steps that pay most, by marker index, to check
  by eye. An upper bound on the saving: it knows nothing of O2's exclusions
  (compensated clusters, images, replayed animation rows). And pyte abandons a
  write at a U+FE0F (above), so on a page with emoji the model is wrong from
  that point; prefer the text-heavy scenarios.

`python3 Tools/Profiling/test_analyze_stream.py` checks both against streams
small enough to count by hand.

`--shift` reports two searches. **Exact bands** are rows equal to their
source k rows away, as O2 is specified. **With an N-cell residue** (`--residue
N`, default 4) a row also rides the shift when it differs from its source in
at most N cells, which are then repainted after it: a scroll view's own
indicator column (the arrows and the thumb sit still while the rows move under
them) cuts every exact band, and the residue is what O2's step 4 says the
ordinary diff writes. Only shifts that moved at least one row exactly are
tried.

The capture O2 and O3 wait on (M0 in the adoption study). Bytes, not time, but
a loaded machine coalesces keys into fewer frames and so writes fewer bytes, so
take the numbers that go in a commit message from a quiet box. Pass
**`--answer-fence`**: without it the PTY answers none of the app's startup
exchanges, each waits out its half-second deadline, and the first frame comes
about 1.5 s after launch — so a scenario's keys land during startup and are
parsed as one burst once the app is up. Measured 2026-10-05 on a debug
Example, `scroll` drew its page for the first time at step 83 of 93 without
the flag. It is off by default so a number taken before it existed stays
comparable; one taken since the startup exchanges existed may share that
artefact, and which do is not established.

```bash
BIN="$(swift build -c release --product Example --show-bin-path)/Example"
mkdir -p /tmp/m0
for scenario in tour splitdrag table scroll list; do
    python3 Tools/Profiling/drive.py "$BIN" --scenario "$scenario" --answer-fence \
        --dump "/tmp/m0/$scenario.ansi" --quiet
done
python3 Tools/Profiling/analyze_stream.py --runs --shift /tmp/m0/*.ansi
```

The study's thresholds: a trim is kept only where its scenario shows at least
3%, and the hardware scroll is built only if `scroll` and `list` show at least
50% fewer bytes.

**Read the scenarios before the numbers (2026-10-05).** None of the five
scrolls a full-width band. `scroll`'s views are bordered boxes seven rows tall
with their own indicator column; `table`'s file browser shows five rows; and
`list` scrolls nothing at all, because the Lists page now opens with the focus
in a search field and its Down keys move nothing (the bytes after its first
frame are a blinking caret). So a 0% from `--shift` on these says the
scenarios cannot answer O2, not that O2 saves nothing; only a page with a
tall, full-width list can. (Since 2026-11-08 `list` Tabs from the field to
the fruit list under it before its arrows, which scroll that list; it is
still not full-width band scrolling.)

### `idle-image.sh` + `IdleProbe` — idle cost with nothing else awake
`idle_cpu.py` answers "what does a static screen cost?" only for a screen that
is genuinely static, and every `Example` page carrying an `Image` also carries
focusable controls — a focused control pulses, so the loop is legitimately
awake and the reading says nothing about the image. `IdleProbe` is a minimal
app whose whole scene is the thing under test and nothing else;
`idle-image.sh` builds and runs it for the `Image` case.

```bash
Tools/Profiling/idle-image.sh
```

Reach for this shape whenever the question is "does X keep the loop awake?"
and X shares a page with anything else that legitimately does.

## Interpreting a run

A driven `tour` trace typically shows (on this hardware):

- ~99% of CPU on the **Main Thread** — the render loop is single-threaded.
- Inclusive: `AppRunner.run` → `RenderLoop.renderScene` → `renderToBuffer`
  (~85%), with `measureChild` / `ChildView.measure` (the two-pass layout
  **measure** pass) a large fraction of that.
- Self time dominated by **Unicode width measurement**
  (`_swift_stdlib_getBinaryProperties`, `Character.terminalWidth`) and
  **String/UTF-8 scalar-index** work — both prime caching / algorithmic
  targets.

Capture both a **driven** trace (page switches + scrolling: layout +
diff heavy) and an **idle** trace (`idle` scenario: steady-state per-frame
cost) — they stress different paths.

## On Windows — `sample_windows.py`

Windows has no Instruments, and its own samplers (WPR, the Visual Studio
profiler) trace the kernel, which needs an administrator. `sample_windows.py`
samples a running app from another process instead, with nothing but Python's
standard library: it suspends each thread in turn, reads its registers,
unwinds its stack with `dbghelp`'s `StackWalk64` (Swift keeps no frame-pointer
chain on Windows, so the unwind reads each image's `.pdata`), and resumes it.
It names the frames afterwards with the toolchain's `llvm-symbolizer` (the
DWARF Swift writes into a PE) and `swift-demangle`, and a DLL without debug
information by the nearest name in its export table, which is right for a
system DLL's exported functions and approximate for `dispatch.dll`'s.

Run it with the toolchain's own Python, which is a native ARM64 one on an ARM64
machine; an emulated x64 Python cannot read an ARM64 thread's registers:

```powershell
$root = "$env:LOCALAPPDATA\Programs\Swift"
& "$root\Python-3.10.1\usr\bin\python.exe" Tools\Profiling\sample_windows.py `
    --pid (Get-Process Example).Id --seconds 10 --toolchain "$root\Toolchains\6.3.3+Asserts" --stacks 5
```

A thread is sampled only when it has spent more than `--min-cycles` since the
last round (`QueryThreadCycleTime`), so a waiting thread adds nothing; most of
what is left is threads that ran and are back in a wait when looked at, so the
self-time table is mostly `ZwWaitForSingleObject` and its kin. The table to
read for cost is the last, **Cycles by thread**: each thread's own cycle count
over the run, and the frame nearest its start that is not the system's or the
dispatch pool's (`AppRunner.runLoop()` for the run loop's). `--within NAME`
keeps the samples with that frame on the stack, and `--stacks N` prints the
commonest whole stacks.

What it found the first time (2026-11-18, the Example in conhost, release
build): at rest on the menu, 81 million cycles a second, 10 of them the run
loop's and 56 libdispatch's manager thread, which runs the dispatch timers
`Task.sleep` waits on, and which spent a tenth of its samples in
`ZwQuerySystemInformation` (a query of the whole system, called from
`dispatch.dll` through ADVAPI32). An idle Swift program awaiting one long sleep
costs nothing; one waking 60 times a second costs 25 million, the same thread
and the same query among them. It is libdispatch's, not TUI's: what TUI can do
about it is wake less.

Build the app being profiled with `-c release -Xswiftc -g`, so its frames have
names.

## Recording results

Profiling that motivates a change is recorded **in the commit message**,
not as committed files — raw `.trace` bundles are large and git-ignored.
A profiling-driven commit quotes the relevant `analyze_timeprofile.py`
excerpts (the hot functions / percentages that matter) and explains how
they informed the change (what was hot, why the change addresses it,
before/after when available). See the "Performance & profiling" rule in
[`.claude/CLAUDE.md`](../../.claude/CLAUDE.md).

## Mode A — headless render harness (`RenderHarness`)

`RenderHarness` is an executable target (`Tools/Profiling/RenderHarness`)
that builds a representative view tree and calls
`renderToBuffer(view, context:)` in a counted loop, then exits. Each tree
keeps its concrete `View` type (no `AnyView` erasure) so the profile
reflects the real `measureChild` / `Layoutable` dispatch.

Trees (`--tree`): `alignment` (three flexible bordered boxes — heavy on the
measure pass), `nested` (a Panel column beside that row), `frames` (bare
`.frame`s where each `FlexibleFrameView` is itself the measured child),
`paneled` (a Panel and a Card wrapping multi-line content — the
labeled-container measure path), `memoRows` (a column of `.equatable()`
bordered rows — the value-based measure memo), `stackRows` (plain
`ForEach` rows in a `VStack` — the automatic `Equatable`-element row
memo), `list` (a long `List` of `ForEach` rows — the lazy visible-window
row rendering), `form` (a settings page of interactive controls), and `blend`
(thirty blended gradients, the comparison's `lat-blend`, which also prints a digest
of every row up to its last cell, so two builds can be shown to draw the same frames).
Seeds: the shapes in `Benchmarks/TUIBenchmarks/RenderBenchmarks.swift`
and the layout tests.

```bash
swift build -c release --product RenderHarness -Xswiftc -g
BIN="$(swift build -c release --product RenderHarness --show-bin-path)/RenderHarness"
xcrun xctrace record --template "Time Profiler" --output harness.trace \
    --launch -- "$BIN" --tree alignment --iterations 10000
python3 Tools/Profiling/analyze_timeprofile.py harness.trace
```

The harness installs what `RenderLoop` installs — state storage, a render
cache, a preference store, a **volatile read tracker** (a precondition of the
measure memo, not a diagnostic), an identity tree rooted at a TYPE — and runs
the per-pass lifecycle around every iteration. That is fidelity, not ceremony:
without the prune this harness reported `list` at 108 MB of peak RSS and
`memoRows` at 23 MB, against 8.3 MB and 7.9 MB once the pass closes properly.
A harness that never prunes is measuring itself.

This gives deterministic, input-timing-free profiles ideal for
before/after comparisons while optimizing. Because the harness exits
quickly and takes no input, a plain `/usr/bin/time -p "$BIN" --tree …` is
also a reliable, low-overhead before/after signal where Instruments
sampling is impractical (e.g. a VM where the Time Profiler runs slowly).

Build it with `--product RenderHarness` (or set `BENCHMARK_DISABLE_JEMALLOC=1`)
so the build does not pull the `jemalloc`-backed benchmark target.

Future trees worth adding: a `Table`, a `ScrollView` mid-scroll.

## Mode A, for pictures — `ImageHarness`

`RenderHarness` loops a view render; `ImageHarness`
(`Tools/Profiling/ImageHarness`) loops an `ASCIIConverter` over a picture. It
needs a target of its own because the image pipeline has **two halves with
costs two orders of magnitude apart**, and a change to one of them says nothing
about the other:

| `--path` | what it runs | asked | reported as |
|---|---|---|---|
| `glyph` | `convert` — an SGR per cell | ~2 per CELL | ns/cell |
| `pixel` | `recoloured` — the picture a graphics protocol carries | once per PIXEL | ns/pixel |
| `colour` | `Color.downsampledToPalette256()` alone, over distinct colours | — | ns/colour |
| `decode` | `PlatformImageLoader` on one file (`--image`), whole or `--reduction R` | once per picture shown | ms/decode |

A cell is about 8×17 device pixels, so the same picture asks the pixel path
roughly two hundred times more often than the glyph path. That is why an exact
palette search is affordable per cell and ruinous per pixel, and why a table
lookup can be the right trade in one and pointless in the other.

`--path colour` exists because in both of the others the quantiser is a small
part of a large total — resampling, sharpening, glyph choice and string
building are most of what a conversion costs — so a quantiser that got four
times dearer can hide inside `--path glyph`'s noise and still be the wrong
trade. It uses distinct colours deliberately: `Color`'s answer is memoised, and
a loop over one colour measures a dictionary.

```bash
swift build -c release --product ImageHarness
BIN="$(swift build -c release --product ImageHarness --show-bin-path)/ImageHarness"
"$BIN" --path glyph --mode ansi256 --iterations 30
"$BIN" --path pixel --mode ansi256 --dither floyd --iterations 8
"$BIN" --path colour --cols 400 --rows 100 --iterations 3
```

Modes (`--mode`): `truecolor`, `ansi256`, `ansi16`, `grayscale`, `mono`,
`shades8`. The source picture is synthetic but has a photograph's colour
*statistics* — smooth gradients with enough grain that the colours are nearly
all distinct — because a picture of flat bands is answered by any memo and
would measure the memo instead of the quantiser.

`--edge-contrast <amount>` switches on the unsharp mask
(`ASCIIConverter.edgeContrast`), and it is the only way to measure that stage
at all. It is off everywhere by default — the environment value defaults to 0
and the Example page's toggle starts off — so without the flag
`RGBAImage.sharpened` never runs; and `Stress` has no image scenario, so
`ab_bench.py` and `emit_bench.py` never reach the image pipeline in the first
place. Measure it on `--path pixel`, where the mask runs at radii 1×1 over the
whole pixel grid (816,000 px at 120×50); on `--path glyph` it runs over the
box-reduced sub-cell grid instead — 120×100 for the default charset, sixty-odd
times smaller — so a glyph-path number says almost nothing about it.

`--path decode --image FILE` decodes one picture file as a view does to draw it,
whole or at `--reduction R` of its size (a power of two, as decode-to-size picks),
and prints the fastest and the median decode: what a picture decoded on the frame
that first shows it costs that frame. The decoder is the build's, ImageIO on Apple
platforms and stb_image elsewhere. On flat PNGs (2026-11-28, release) ImageIO took
4.5 ms for a megapixel and 25 ms for 3000 × 2000, stb_image 3.8 and 21 ms; a 3000 × 2000 JPEG took 21 ms
whole and 2.7 ms at a quarter, a PNG 22 ms at a quarter (PNG has no reduced decode):

```bash
"$BIN" --path decode --image picture.png --iterations 15
"$BIN" --path decode --image photo.jpg --reduction 4
"$BIN" --path decode --image photo.jpg --at-once 8     # eight together, as a page of them loads
```

`--image FILE` converts the frames of an animated file instead (a GIF
anywhere; an APNG or WebP where ImageIO reads them), each once per iteration,
and prints the cost per frame and the first pass's slowest frame: what a
playing picture pays the first time round, and the first pass also pays for
the process-wide tables a mode builds on first use. `--shape-aware` matches
glyphs by shape (`ASCIIConverter.shapeAware`), the costliest glyph mode. On
the Example's bouncing ball at 140×45 cells (2026-11-11), a shape-aware frame
cost 8.0 ms in release and about 200 ms in a debug build, a dithered `ansi256`
one 1.4 ms and 25 ms, and the first shape-aware or dithered conversion in a
debug process 1.1 to 1.9 s:

```bash
"$BIN" --image Sources/Example/Resources/bouncing-ball.gif --mode truecolor --cols 140 --rows 45 --shape-aware
```

One trap in reading the checksum: switching the flag on CHANGES it, because the
mask moves the middle pixel it samples. So a checksum that is equal with and
without `--edge-contrast` is proof the mask never ran, and a checksum that
differs between those two runs is the cheapest positive confirmation that it
did. Only compare checksums between two BUILDS at the same flag setting.

Each run prints a checksum derived from the output, both to defeat dead-code
elimination and so two builds that should agree can be seen to.

For an A/B, build both binaries, keep a copy of each, and alternate them —
`ab_bench.py`'s statistics do not apply here (this harness reports wall time
for one binary, not paired CPU-time ratios), so run three or more alternating
reps and look at the spread before believing a small difference.
