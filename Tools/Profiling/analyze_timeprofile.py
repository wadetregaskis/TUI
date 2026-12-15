#!/usr/bin/env python3
"""
Analyze an Instruments **Time Profiler** `.trace` and print the hot
functions — with zero external dependencies (only `xcrun xctrace`, which
you already have, and the Python standard library).

It exports the trace's `time-profile` table to XML via `xctrace export`,
then aggregates CPU time by:

  • self time  — the leaf frame of each sample (where the CPU actually was)
  • inclusive  — every distinct function on a sample's stack
  • module     — per-binary self time (your code vs. system libraries)
  • app only   — self/inclusive restricted to non-system binaries, i.e.
                 TUI + Example, so your own hot code stands out

Why not just use DuckDB / the instruments-analyzer skill? Instruments'
XML writes everything it has written before as a reference, at two levels:

  • a frame: the first occurrence of `swift_release` is
    `<frame id="11" name="swift_release">`, every later one `<frame ref="11"/>`
    with NO name;
  • a whole stack: the first sample with a given stack carries
    `<backtrace id="10">` and its frames, every later sample with that same
    stack only `<backtrace ref="10"/>`, with NO frames at all.

(Binaries, threads, processes, states and weights work the same way.) A
parser that misses either kind loses exactly the work that repeats — the
hottest. This script resolves every `ref` it reads — a sample's weight,
thread, process, state, stack, and the stack's frames and binaries — from
the element its `id` defined earlier, so each sample counts once, with its
weight: a header line says how many rows the export had and how many of them
the filters kept. The export also writes refs for a sample's core, a
binary's path and a process nested in a thread; no number here depends on
them, so they are never read, and never checked.

Until 2026-10-08 it resolved frame refs but NOT backtrace refs: a repeated
stack came out empty and was skipped, so it counted each distinct stack
once — 21-64% of the samples in that day's traces, the hottest stacks
undercounted most. Percentages quoted from it before then are indicative.

Usage:
    analyze_timeprofile.py TRACE [--run N] [--top N] [--thread main|all]
                                 [--state running|all] [--within PATTERN]
                                 [--blame [PATTERN]] [--callers PATTERN]
                                 [--callees PATTERN]

All weights are nanoseconds in the trace; reported as milliseconds.
"""
import argparse
import io
import os
import subprocess
import sys
import xml.etree.ElementTree as ET
import re
from collections import defaultdict

SYSTEM_PREFIXES = ("/usr/", "/System/", "/Library/", "/var/", "/private/var/")
UNSYMBOLICATED = "<unsymbolicated>"
# A sample xctrace recorded without a stack — its stack column is
# `<sentinel/>`, 2 rows of about 300,000 in twelve traces — or whose stack
# is a `ref` to nothing written earlier. Counted under this name, as its
# function and its module, rather than dropped, so the totals stay every
# sample the filters keep. It is a placeholder, not a frame: no `--within`,
# `--blame`, `--callers` or `--callees` pattern matches it.
NO_BACKTRACE = "<no backtrace>"
NO_STACK = [(NO_BACKTRACE, NO_BACKTRACE, "")]
# What `--callees` credits a sample whose leaf is the matched frame itself.
SELF_CALLEE = "<self>"


def export_table(trace: str, run: int, schema: str) -> str:
    """The trace's `schema` table as XML, exported once and then reused.

    `xctrace export` on a 20-second Time Profiler trace takes the best part of a
    minute, and reading one trace properly means several passes over it — the
    ranking, then `--callers` for two or three symbols, then `--blame` for the
    allocator and again for ARC. That was five exports of identical bytes. The
    export is cached beside the trace, keyed by (run, schema); the `.trace`
    bundle is immutable once recorded, so the cache can never be stale for it,
    and it is git-ignored along with the bundle.
    """
    cache = os.path.join(trace, f"analysis-cache-run{run}-{schema}.xml")
    try:
        with open(cache, "r") as handle:
            return handle.read()
    except OSError:
        pass
    xpath = f'/trace-toc/run[@number="{run}"]/data/table[@schema="{schema}"]'
    proc = subprocess.run(
        ["xcrun", "xctrace", "export", "--input", trace, "--xpath", xpath],
        capture_output=True, text=True)
    if proc.returncode != 0 or not proc.stdout.strip():
        sys.exit(f"xctrace export failed for schema '{schema}':\n{proc.stderr}")
    try:
        with open(cache, "w") as handle:
            handle.write(proc.stdout)
    except OSError:
        pass  # A read-only trace is still perfectly analysable, just not twice.
    return proc.stdout


def is_app(path: str) -> bool:
    """A binary that is part of the app under test, not a system library."""
    return bool(path) and not path.startswith(SYSTEM_PREFIXES)


def analyze(trace: str, run: int, top: int, thread_filter: str, state_filter: str,
            callers_of=None, process_filter=None, blame=None, within=None, callees_of=None,
            without=None):
    xml = export_table(trace, run, "time-profile")

    # Global id -> value maps. Instruments shares ONE id namespace across
    # all element types, and a `ref` always re-appears as the same element
    # type it was defined as, so per-type maps keyed by the global id are
    # unambiguous. The definition always comes first in document order, so
    # one forward pass resolves every ref it reads.
    weight_by_id, thread_by_id, state_by_id, process_by_id = {}, {}, {}, {}
    blame_ms = defaultdict(float)
    blame_n = defaultdict(int)
    blame_matched = [0.0]
    blame_unattributed = [0.0]
    frame_by_id = {}    # id -> (name, binary_name, binary_path)
    binary_by_id = {}   # id -> (binary_name, binary_path)
    backtrace_by_id = {}  # id -> [frame, ...], leaf first, as resolve_frame returns
    # Refs with no earlier definition, by element type. Zero in every export
    # seen; anything else means the XML is not shaped the way this assumes.
    unresolved = defaultdict(int)
    repeated_stacks = 0  # rows whose stack was a <backtrace ref>, kept or not
    no_stack = 0         # kept samples counted under NO_BACKTRACE
    samples = 0          # rows the filters kept: every one is counted
    within_samples = 0   # of those, the ones `within` kept (all, without it)
    without_ms = 0.0     # what `without` dropped before anything was counted
    without_samples = 0

    self_ms, self_n = defaultdict(float), defaultdict(int)
    incl_ms = defaultdict(float)
    mod_ms = defaultdict(float)
    app_self_ms = defaultdict(float)
    app_incl_ms = defaultdict(float)
    thread_ms = defaultdict(float)
    callers_ms = defaultdict(float)
    callers_matched_ms = 0.0
    callees_ms = defaultdict(float)
    callees_matched_ms = 0.0

    total_ms = 0.0
    # With `within`, every sample the other filters keep, so a percentage
    # still reads as a share of the whole profile; `total_ms` is then only
    # the samples with a matching frame on the stack.
    all_ms = 0.0
    within_re = re.compile(within) if within else None
    without_re = re.compile(without) if without else None
    rows = 0

    def lookup(by_id, el, default):
        """The value of the earlier element whose `id` is `el`'s `ref`."""
        value = by_id.get(el.get("ref"))
        if value is None:
            unresolved[el.tag] += 1
            return default
        return value

    def resolve_weight(el):
        ref = el.get("ref")
        if ref is not None:
            return lookup(weight_by_id, el, 0)
        val = int((el.text or "0").strip() or 0)
        if el.get("id") is not None:
            weight_by_id[el.get("id")] = val
        return val

    def resolve_thread(el):
        ref = el.get("ref")
        if ref is not None:
            return lookup(thread_by_id, el, "")
        val = el.get("fmt", "")
        if el.get("id") is not None:
            thread_by_id[el.get("id")] = val
        return val

    def resolve_process(el):
        # `--all-processes` recordings carry a <process> per row (the same
        # id/ref scheme as <thread>); a --launch recording has one process and
        # may omit it, in which case nothing is filtered out.
        ref = el.get("ref")
        if ref is not None:
            return lookup(process_by_id, el, "")
        val = el.get("fmt", "")
        if el.get("id") is not None:
            process_by_id[el.get("id")] = val
        return val

    def resolve_state(el):
        ref = el.get("ref")
        if ref is not None:
            return lookup(state_by_id, el, "")
        val = el.get("fmt", "")
        if el.get("id") is not None:
            state_by_id[el.get("id")] = val
        return val

    def resolve_frame(f):
        ref = f.get("ref")
        if ref is not None:
            return lookup(frame_by_id, f, (UNSYMBOLICATED, "", ""))
        name = f.get("name") or UNSYMBOLICATED
        # Collapse PLT trampolines into the function they jump to, so a
        # hot cross-module call shows up as one line, not two.
        if name.startswith("DYLD-STUB$$"):
            name = name[len("DYLD-STUB$$"):]
        bname, bpath = "", ""
        b = f.find("binary")
        if b is not None:
            if b.get("ref") is not None:
                bname, bpath = lookup(binary_by_id, b, ("", ""))
            else:
                bname, bpath = b.get("name", ""), b.get("path", "")
                if b.get("id") is not None:
                    binary_by_id[b.get("id")] = (bname, bpath)
        if f.get("id") is not None:
            frame_by_id[f.get("id")] = (name, bname, bpath)
        return (name, bname, bpath)

    def resolve_backtrace(bt):
        # The stack, leaf first. xctrace writes a stack it has already written
        # as `<backtrace ref="N"/>` with NO <frame> children, so a repeated
        # stack — the hottest kind — is only reachable through the map.
        nonlocal repeated_stacks
        if bt.get("ref") is not None:
            repeated_stacks += 1
            return lookup(backtrace_by_id, bt, [])
        # Resolve every frame in document order (defs precede refs) so the
        # id maps stay correct even when we later .clear() the element.
        frames = [resolve_frame(f) for f in bt.findall("frame")]
        if bt.get("id") is not None:
            backtrace_by_id[bt.get("id")] = frames
        return frames

    # Stream the (potentially large) XML row by row.
    for _event, el in ET.iterparse(io.StringIO(xml), events=("end",)):
        if el.tag != "row":
            continue
        rows += 1

        w_el = el.find("weight")
        weight = resolve_weight(w_el) if w_el is not None else 0
        ms = weight / 1e6

        th_el = el.find("thread")
        thread = resolve_thread(th_el) if th_el is not None else ""

        st_el = el.find("thread-state")
        state = resolve_state(st_el) if st_el is not None else ""

        # A process is DEFINED (id + fmt) inside the <thread> of the first row
        # that mentions it and only REFERENCED by the row's own <process>
        # thereafter, so register every definition in the row before resolving.
        for defined in el.iter("process"):
            if defined.get("id") is not None:
                process_by_id[defined.get("id")] = defined.get("fmt", "")
        pr_el = el.find("process")
        process = resolve_process(pr_el) if pr_el is not None else ""

        # Resolved before the filters below, which may skip this row: a
        # later row's refs can point into it.
        bt = el.find("backtrace")
        frames = resolve_backtrace(bt) if bt is not None else []
        el.clear()

        if state_filter == "running" and state != "Running":
            continue
        if thread_filter == "main" and "Main Thread" not in thread:
            continue
        if process_filter is not None and process_filter not in process:
            continue
        # Dropped before it is counted, unlike `within`: the work it names is
        # not the program's (a bench's own checksum), so no share should
        # include it, the denominator least of all.
        if without_re is not None and any(without_re.search(name) for name, _bn, _bp in frames):
            without_samples += 1
            without_ms += ms
            continue
        # Every sample the filters keep is counted, with its weight. Skipping
        # one with no frames here is how every repeated stack used to vanish.
        samples += 1
        if not frames:
            no_stack += 1

        all_ms += ms
        thread_ms[thread.split(" (")[0] or "?"] += ms
        # The patterns below see only `frames`, which is empty for a sample
        # with no stack; the tables see `stack`, which names it NO_BACKTRACE.
        if within_re is not None and not any(within_re.search(name) for name, _bn, _bp in frames):
            continue
        stack = frames or NO_STACK
        within_samples += 1
        total_ms += ms

        leaf_name, leaf_bn, leaf_bp = stack[0]
        if blame is not None and (not blame or (frames and re.search(blame, leaf_name))):
            # BLAME: credit this sample to the nearest frame that is OUR code.
            #
            # Self time answers "where was the CPU", and for this framework the
            # answer is mostly `swift_release`, `swift_retain` and `malloc` —
            # true, and useless, because none of those is a thing anyone can go
            # and fix. They are caused by whatever TUI frame is sitting just
            # underneath them on the stack. Walking leaf-to-root to the first
            # app frame turns "the runtime is busy" into "this function is
            # making it busy", which is the question worth asking.
            blame_matched[0] += ms
            for name, _bn, bp in frames:
                if is_app(bp):
                    blame_ms[name] += ms
                    blame_n[name] += 1
                    break
            else:
                blame_unattributed[0] += ms
        self_ms[leaf_name] += ms
        self_n[leaf_name] += 1
        mod_ms[leaf_bn or "<unknown>"] += ms
        if is_app(leaf_bp):
            app_self_ms[leaf_name] += ms

        if callers_of is not None:
            # Attribute this sample's weight to the immediate caller(s) of
            # every frame matching the pattern (frames are leaf -> root, so
            # the caller is the next entry). Recursion dedups per sample.
            matched_callers = set()
            for i, (name, _bn, _bp) in enumerate(frames):
                if callers_of in name and i + 1 < len(frames):
                    matched_callers.add(frames[i + 1][0])
            if matched_callers:
                callers_matched_ms += ms
                for caller in matched_callers:
                    callers_ms[caller] += ms

        if callees_of is not None:
            # The other direction: this sample's weight to what the OUTERMOST
            # frame matching the pattern was calling (frames are leaf -> root,
            # so the callee is the previous entry), or to SELF_CALLEE when the
            # match is the leaf. The outermost, so a recursive match counts
            # once and the shares add up to the pattern's inclusive time.
            for i in range(len(frames) - 1, -1, -1):
                if callees_of in frames[i][0]:
                    callees_matched_ms += ms
                    callees_ms[frames[i - 1][0] if i > 0 else SELF_CALLEE] += ms
                    break

        seen, seen_app = set(), set()
        for name, _bn, bp in stack:
            if name in seen:
                continue
            seen.add(name)
            incl_ms[name] += ms
            if is_app(bp) and name not in seen_app:
                seen_app.add(name)
                app_incl_ms[name] += ms

    return {
        "rows": rows, "total_ms": total_ms, "all_ms": all_ms, "thread_ms": thread_ms,
        "self_ms": self_ms, "self_n": self_n, "incl_ms": incl_ms,
        "mod_ms": mod_ms, "app_self_ms": app_self_ms, "app_incl_ms": app_incl_ms,
        "callers_ms": callers_ms, "callers_matched_ms": callers_matched_ms,
        "callees_ms": callees_ms, "callees_matched_ms": callees_matched_ms,
        "blame_ms": blame_ms, "blame_n": blame_n,
        "blame_matched_ms": blame_matched[0], "blame_unattributed_ms": blame_unattributed[0],
        "top": top, "samples": samples, "within_samples": within_samples,
        "without_samples": without_samples, "without_ms": without_ms,
        "repeated_stacks": repeated_stacks,
        "no_stack": no_stack, "unresolved": dict(unresolved),
    }


def print_table(title, items, total_ms, top, counts=None):
    print(f"\n## {title}")
    print(f"{'ms':>9}  {'%':>6}  {'n':>6}  function" if counts is not None
          else f"{'ms':>9}  {'%':>6}  function")
    ranked = sorted(items.items(), key=lambda kv: kv[1], reverse=True)[:top]
    for name, ms in ranked:
        pct = (ms / total_ms * 100) if total_ms else 0
        short = name if len(name) <= 78 else name[:75] + "..."
        if counts is not None:
            print(f"{ms:9.1f}  {pct:6.1f}  {counts.get(name,0):6d}  {short}")
        else:
            print(f"{ms:9.1f}  {pct:6.1f}  {short}")


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("trace")
    ap.add_argument("--run", type=int, default=1)
    ap.add_argument("--top", type=int, default=30)
    ap.add_argument("--thread", choices=["main", "all"], default="all",
                    help="restrict to the Main Thread (the render loop) or all threads")
    ap.add_argument("--state", choices=["running", "all"], default="running",
                    help="restrict to on-CPU samples (default) or include all")
    ap.add_argument("--process", metavar="NAME", default=None,
                    help="keep only samples whose process name contains NAME — for an "
                         "`xctrace record --all-processes` recording of a PTY app that "
                         "Instruments cannot launch or attach to (e.g. the live `Stress` "
                         "under autopilot, emission included)")
    ap.add_argument("--blame", metavar="PATTERN", nargs="?", const="", default=None,
                    help="attribute samples to the nearest TUI/app frame beneath "
                         "the leaf, instead of to the leaf itself. With no PATTERN, "
                         "every sample; with one (a regex matched against the leaf "
                         "name), only samples that bottomed out there — e.g. "
                         "--blame 'swift_(retain|release)|malloc|Metadata' answers "
                         "'which of OUR functions is generating this runtime traffic'.")
    ap.add_argument("--within", metavar="PATTERN", default=None,
                    help="keep only samples with a frame whose name matches PATTERN (a "
                         "regex) anywhere on the stack, and rank what they spent it on — "
                         "'what is viewValueHash's inclusive time made of?'. Percentages "
                         "stay shares of the WHOLE profile, so they compare across traces")
    ap.add_argument("--without", metavar="PATTERN", default=None,
                    help="drop every sample with a frame whose name matches PATTERN (a "
                         "regex) anywhere on the stack before counting, so the work it "
                         "names is in no share, nor in the total: a harness's own work, "
                         "such as Stress --bench's frame checksum "
                         "('Headless\\.(contentChecksum|isBlank)')")
    ap.add_argument("--callers", metavar="PATTERN", default=None,
                    help="also aggregate the immediate CALLERS of every frame whose "
                         "name contains PATTERN — answers 'who is invoking this hot "
                         "function?' without opening Instruments")
    ap.add_argument("--callees", metavar="PATTERN", default=None,
                    help="also aggregate what the outermost frame whose name contains "
                         "PATTERN was CALLING (its own time as <self>), so the shares add "
                         "up to its inclusive time — 'what is replayEffects made of, one "
                         "level down?', where --within ranks every level at once")
    args = ap.parse_args()

    if not os.path.exists(args.trace):
        sys.exit(f"no such trace: {args.trace}")

    r = analyze(args.trace, args.run, args.top, args.thread, args.state, blame=args.blame,
                callers_of=args.callers, process_filter=args.process, within=args.within,
                callees_of=args.callees, without=args.without)

    print("=" * 78)
    print(f"Time Profiler analysis: {args.trace}")
    # `rows` is every sample in the export, of which so many repeat an earlier
    # stack (a <backtrace ref>); `counted` is the ones the filters kept, each
    # with its weight — all of them under `--state all` with no --thread main
    # or --process. These two lines are the denominator, so --within leaves
    # them alone and says on a line of its own what it kept.
    print(f"rows={r['rows']:,} ({r['repeated_stacks']:,} repeat an earlier stack)  "
          f"counted={r['samples']:,}  on-CPU≈{r['all_ms']:.0f} ms  "
          f"thread={args.thread}  state={args.state}"
          + (f"  no stack={r['no_stack']:,}" if r["no_stack"] else ""))
    print("per-thread on-CPU ms: " + ", ".join(
        f"{t}={ms:.0f}" for t, ms in
        sorted(r["thread_ms"].items(), key=lambda kv: kv[1], reverse=True)[:6]))
    if args.without is not None:
        print(f"without {args.without!r}: dropped {r['without_samples']:,} samples, "
              f"{r['without_ms']:.0f} ms, before counting")
    if args.within is not None:
        share = (r["total_ms"] / r["all_ms"] * 100) if r["all_ms"] else 0
        print(f"within {args.within!r}: {r['within_samples']:,} of the {r['samples']:,} "
              f"counted samples, {r['total_ms']:.0f} ms of {r['all_ms']:.0f} ms "
              f"({share:.1f}%); percentages below are of the whole {r['all_ms']:.0f} ms")
    print("=" * 78)
    if r["unresolved"]:
        refs = ", ".join(f"<{tag}> {n:,}" for tag, n in sorted(r["unresolved"].items()))
        print(f"warning: refs with no earlier definition: {refs}. The export is not "
              f"shaped the way this script assumes; an unresolved stack is counted as "
              f"{NO_BACKTRACE}, a frame as {UNSYMBOLICATED}.", file=sys.stderr)

    t = r["all_ms"] if args.within is not None else r["total_ms"]
    print_table("Self time — leaf frames (where the CPU actually was)",
                r["self_ms"], t, r["top"], counts=r["self_n"])
    print_table("Inclusive time — every function on the stack",
                r["incl_ms"], t, r["top"])
    print_table("Self time by module (your code vs. system)",
                r["mod_ms"], t, r["top"])
    print_table("APP ONLY — self time in TUI / Example",
                r["app_self_ms"], t, r["top"])
    print_table("APP ONLY — inclusive time in TUI / Example",
                r["app_incl_ms"], t, r["top"])
    if args.blame is not None:
        matched = r["blame_matched_ms"]
        unattr = r["blame_unattributed_ms"]
        label = args.blame or "every sample"
        print_table(
            f"BLAME — nearest app frame beneath the leaf, for leaves matching {label!r} "
            f"({matched:.0f} ms = {(matched / t * 100) if t else 0:.1f}% matched, "
            f"{unattr:.0f} ms had no app frame at all)",
            r["blame_ms"], t, r["top"], counts=r["blame_n"])
    if args.callers is not None:
        print_table(
            f"Callers of '{args.callers}' "
            f"(matched {r['callers_matched_ms']:.0f} ms = "
            f"{(r['callers_matched_ms'] / t * 100) if t else 0:.1f}%)",
            r["callers_ms"], t, r["top"])
    if args.callees is not None:
        print_table(
            f"Callees of '{args.callees}' "
            f"(matched {r['callees_matched_ms']:.0f} ms = "
            f"{(r['callees_matched_ms'] / t * 100) if t else 0:.1f}%)",
            r["callees_ms"], t, r["top"])


if __name__ == "__main__":
    main()
