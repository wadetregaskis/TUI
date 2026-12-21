#!/usr/bin/env bash
#
# Record an Instruments Time Profiler trace of Example while a
# scripted scenario drives it, then print the hot functions.
#
# This is the end-to-end ("Mode B") profiling flow: it profiles the real
# app the way a user exercises it (input -> dispatch -> render -> diff ->
# write). For deterministic micro-profiling of the render pipeline alone,
# see the headless harness (`RenderHarness`) in README.md.
#
# Usage:
#   Tools/Profiling/record.sh [scenario] [seconds] [rows] [cols]
#
# Examples:
#   Tools/Profiling/record.sh              # tour, 15s, 50x160
#   Tools/Profiling/record.sh emoji 20     # hammer the emoji list for 20s
#   Tools/Profiling/record.sh idle 12      # steady-state per-frame cost
#
# PROFILE_PRODUCT names another executable product to build and drive in
# Example's place: Stress, booted straight into a scenario by its own
# variables, which the driven app inherits, and left alone (`still`):
#   PROFILE_PRODUCT=Stress TUI_STRESS_SCENARIO=fanout Tools/Profiling/record.sh still 12 24 80
# Stress runs under its autopilot (TUI_STRESS_AUTOPILOT=1) unless the caller
# says otherwise: see below. A page that draws its own frames is profiled with
# it off, so the profile is the page's loop alone:
#   PROFILE_PRODUCT=Stress TUI_STRESS_AUTOPILOT=0 TUI_STRESS_SCENARIO=app-shapes \
#       TUI_STRESS_VARIANT=game-loop Tools/Profiling/record.sh still 12 24 80
#
# PROFILE_BINARY names an executable built elsewhere, an app on TUI in its own
# package, to drive in Example's place: nothing is built, and the binary is
# profiled as it is (build it in release; SwiftPM keeps its symbols). Walk it to
# the screen to measure with the `keys` scenario, whose keys PROFILE_KEYS names
# (key names, or characters to type), a step apart, before it sits still:
#   PROFILE_BINARY=../fun/.build/release/fun PROFILE_KEYS="right enter" \
#       Tools/Profiling/record.sh keys 12 52 160
#
# PROFILE_CELL_PIXELS (`16x34`, Ghostty's) gives the PTY a cell size in pixels,
# which a bare PTY lacks: with TUI_GRAPHICS=1 a Canvas is then sent as the
# pictures that terminal would be sent (drive.py's `cell_pixels`).
#
# PROFILE_SWIFT names the `swift` to build with; by default it is Xcode's
# (see below), not PATH's. DEVELOPER_DIR, if set, names the Xcode.
#
# Requires: Xcode (for `xcrun xctrace`, Instruments) and python3. Run from
# the repository root.
set -euo pipefail

SCENARIO="${1:-tour}"
SECS="${2:-15}"
ROWS="${3:-50}"
COLS="${4:-160}"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$REPO_ROOT"

PRODUCT="${PROFILE_PRODUCT:-Example}"

# Stress's interactive shell shows a scenario at rest: nothing on a static page
# changes between steps, so under `still` (no input at all) it draws its first
# frame and then sleeps, and the Time Profiler had nothing of the app's to
# sample — 4 ms in the Stress module over 12 s of `fanout` (2026-11-17), the
# rest kernel wake-ups. Its autopilot bumps the frame counter every 33 ms, so a
# frame is drawn ~30 times a second: the scenarios that read the counter churn
# their content, and the rest redraw the footer that shows it through the whole
# pipeline. Example needs nothing of the kind: its pages breathe a focus ring.
# A caller's own value is kept: 0 for a page that animates by itself.
if [ "$PRODUCT" = "Stress" ]; then
    export TUI_STRESS_AUTOPILOT="${TUI_STRESS_AUTOPILOT:-1}"
fi

# Which Xcode, and with it which `swift` and which `xctrace`. NOT whatever is
# first on PATH: there that is often swiftly's toolchain, which may not build
# main at all, and a build with one compiler after another's flips the whole
# .build between them. Nor `xcode-select -p` taken as it is: it may name the
# Command Line Tools, which have no `xctrace` ("unable to find utility").
# A caller's DEVELOPER_DIR wins; else the selected developer directory if it
# is an Xcode; else /Applications/Xcode.app; else any /Applications/Xcode*.app.
# Exported, so drive.py's `xcrun xctrace record` and analyze_timeprofile.py's
# `xcrun xctrace export` find the same Instruments.
if [ "$(uname -s)" = "Darwin" ] && [ -z "${DEVELOPER_DIR:-}" ]; then
    selected="$(xcode-select -p 2>/dev/null || true)"
    case "$selected" in
        *.app/Contents/Developer) DEVELOPER_DIR="$selected" ;;
        *)
            for app in /Applications/Xcode.app /Applications/Xcode*.app; do
                if [ -d "$app/Contents/Developer" ]; then
                    DEVELOPER_DIR="$app/Contents/Developer"
                    break
                fi
            done
            ;;
    esac
    if [ -n "${DEVELOPER_DIR:-}" ]; then
        export DEVELOPER_DIR
    else
        echo "warning: no Xcode found; xctrace needs one (set DEVELOPER_DIR)" >&2
    fi
fi

# PROFILE_SWIFT names the `swift` to build with, overriding the choice below:
# the developer directory's (`xcrun --find swift`) on macOS, PATH's elsewhere.
if [ -n "${PROFILE_SWIFT:-}" ]; then
    SWIFT="$PROFILE_SWIFT"
elif [ "$(uname -s)" = "Darwin" ] && SWIFT="$(xcrun --find swift 2>/dev/null)"; then
    :
else
    SWIFT="swift"
fi

# The build runs in a FIXED environment, not the caller's, so that a second
# run on unchanged sources builds nothing. A different environment makes
# SwiftPM plan the build afresh ("Planning build"), and a fresh plan writes
# the default traits' defines (`-DDeadStripUnusedAPI -DUnexportTUISymbols`)
# in a Set's order, which differs from process to process: half the time the
# pair swaps, every Swift module's command line changes, and the whole of
# release Stress rebuilt (3-5 min) though no source had changed. The caller's
# environment did differ run to run: TUI_STRESS_SCENARIO names the page.
# (Measured 2026-11-29: an env change re-planned 5 times of 5, and 4 of them
# rebuilt everything; the only difference in the manifest was that pair's
# order.) The driven app still gets the caller's environment; only the build
# is scrubbed, and its flags, so the binary, are the same. Kept: what decides
# the toolchain, SDK and package graph (DEVELOPER_DIR, TOOLCHAINS, SDKROOT,
# swiftly's own variables, and TUI_BENCHMARKS, which Package.swift reads;
# a new `Context.environment` read there belongs on this list too), and the
# few a process expects. PATH is the swift's own directory and the system's.
# The same list as Tools/ParallelTest/parallel_test.py's BUILD_ENVIRONMENT,
# which quick.py's and parallel_test.py's builds use: keep them in step. And,
# as there, deterministic hashing, so the pair keeps one order even when a
# build does re-plan (parallel_test.py's `build_environment` says when).
SWIFT_PATH="$(command -v "$SWIFT")" || { echo "no $SWIFT on PATH" >&2; exit 1; }
BUILD_ENV=(env -i "HOME=$HOME" "PATH=$(dirname "$SWIFT_PATH"):/usr/bin:/bin:/usr/sbin:/sbin"
    SWIFT_DETERMINISTIC_HASHING=1)
for name in TMPDIR USER LOGNAME DEVELOPER_DIR TOOLCHAINS SDKROOT TUI_BENCHMARKS \
    SWIFTLY_HOME_DIR SWIFTLY_BIN_DIR SWIFTLY_TOOLCHAINS_DIR; do
    if [ -n "${!name:-}" ]; then BUILD_ENV+=("$name=${!name}"); fi
done

if [ -n "${PROFILE_BINARY:-}" ]; then
    BIN="$PROFILE_BINARY"
    [ -x "$BIN" ] || { echo "PROFILE_BINARY is not an executable: $BIN" >&2; exit 1; }
else
    echo "==> Building $PRODUCT (release, with debug symbols) with ${SWIFT}…"
    "${BUILD_ENV[@]}" "$SWIFT_PATH" build -c release --product "$PRODUCT" -Xswiftc -g
    BIN="$("${BUILD_ENV[@]}" "$SWIFT_PATH" build -c release --product "$PRODUCT" --show-bin-path)/$PRODUCT"
    [ -x "$BIN" ] || { echo "build did not produce $BIN" >&2; exit 1; }
fi

OUTDIR="$REPO_ROOT/profiling-traces"
mkdir -p "$OUTDIR"
STAMP="$(date +%Y%m%d-%H%M%S)"
TRACE="$OUTDIR/${SCENARIO}-${STAMP}.trace"

echo "==> Recording '$SCENARIO' for ${SECS}s at ${COLS}x${ROWS} → $TRACE"
python3 "$REPO_ROOT/Tools/Profiling/drive.py" "$BIN" \
    --scenario "$SCENARIO" --rows "$ROWS" --cols "$COLS" \
    --trace "$TRACE" --time-limit "$((SECS * 1000))"

echo "==> Analyzing…"
python3 "$REPO_ROOT/Tools/Profiling/analyze_timeprofile.py" "$TRACE" --top 25

echo
echo "Trace saved at: $TRACE"
echo "Re-analyze any time with:"
echo "  python3 Tools/Profiling/analyze_timeprofile.py \"$TRACE\" --thread main --top 40"
