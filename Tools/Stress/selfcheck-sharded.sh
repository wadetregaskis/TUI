#!/usr/bin/env bash
#
# selfcheck-sharded.sh — `Stress --selfcheck` and `Stress --check-counts`, each
# as N processes at once (`--shard I/N`), from one built binary.
#
# Usage: Tools/Stress/selfcheck-sharded.sh [N] [selfcheck] [check-counts]
#
#   N             shards of each check; default min(6, cores / 2), at least 1
#   selfcheck,    which checks to run; default both, at once (2N processes).
#   check-counts  The environment reaches every shard: TUI_VERIFY_RENDER_MEMO=1
#                 verifies the selfcheck's memo serves as a plain run does, and
#                 check-counts pins its own environment whatever this one is.
#
# Builds once (`$SWIFT build --product Stress`, SWIFT defaulting to `swift`),
# then runs the shards and waits for all of them. Each shard's whole output is
# in .build/stress-shards/<check>-<I>.log; a failing shard's is printed. Fails
# if any shard fails, prints no last line, or the shards' case counts do not
# add up to the whole's, which every shard states: so a shard that played too
# few cases, or too many, fails as surely as one that crashed.
#
# On success the last lines are the unsharded runs' own forms, which the gate
# reads: `selfcheck: all T cases passed in N shards` and
# `check-counts: all T cases match … in N shards`, the second followed by
# `; K counts improved, re-record to keep them` when the shards found any.
#
# One process plays one case at a time, on one core: the selfcheck alone took
# 10–12 minutes in a gate. Its shards share its cases by what each costs, and
# one session costs a fifth of the whole, so beyond six shards it sets the
# wall time (Sources/Stress/Headless+Shard.swift); check-counts' shards take
# every Nth case.
#
# Stopped (SIGTERM or SIGINT, to the script alone or to its group), it stops
# its shards and exits 130.

set -uo pipefail
cd "$(dirname "$0")/../.." || exit 2

cores=$(sysctl -n hw.ncpu 2>/dev/null || nproc 2>/dev/null || echo 2)
shards=$((cores / 2))
((shards > 6)) && shards=6
((shards < 1)) && shards=1
checks=()
bin=""
while (($# > 0)); do
    arg="$1"
    shift
    case "$arg" in
        --binary)
            if (($# == 0)) || [[ -z "$1" ]]; then
                echo "usage: $0 [--binary PATH] [N] [selfcheck] [check-counts]" >&2
                exit 2
            fi
            bin="$1"
            shift
            ;;
        --binary=*)
            bin="${arg#--binary=}"
            if [[ -z "$bin" ]]; then
                echo "usage: $0 [--binary PATH] [N] [selfcheck] [check-counts]" >&2
                exit 2
            fi
            ;;
        selfcheck | check-counts) checks+=("$arg") ;;
        *[!0-9]* | '' | 0)
            echo "usage: $0 [--binary PATH] [N] [selfcheck] [check-counts]  (N a whole number above 0, '$arg' is not)" >&2
            exit 2
            ;;
        *) shards=$arg ;;
    esac
done
((${#checks[@]} == 0)) && checks=(selfcheck check-counts)

if [[ -z "$bin" ]]; then
    # `xcrun --toolchain X swift` in CI: split into words, as the workflow's `$SWIFT` is.
    read -ra swift <<<"${SWIFT:-swift}"
    "${swift[@]}" build --product Stress || exit 1
    bin="$("${swift[@]}" build --product Stress --show-bin-path)/Stress"
fi
logs=.build/stress-shards
mkdir -p "$logs"

# `jobs -p` gives the subshells below, one a shard, and each passes the signal
# on to its `Stress`. A subshell killed outright does not: its child is not
# signalled, and with the shard run in the subshell's foreground every `Stress`
# ran on to the end of its work, minutes of busy cores, still writing its log
# beside a new run's.
trap 'kill $(jobs -p) 2>/dev/null; exit 130' INT TERM

started=$SECONDS
for check in "${checks[@]}"; do
    for ((index = 1; index <= shards; index++)); do
        (
            begun=$SECONDS
            # In the background and waited for, not in the foreground: bash
            # runs a trap only once the command in the foreground has ended,
            # and `wait` is the one a signal interrupts.
            shard=""
            trap '[[ -n $shard ]] && kill "$shard" 2>/dev/null; exit 130' INT TERM
            "$bin" "--$check" --shard "$index/$shards" >"$logs/$check-$index.log" 2>&1 &
            shard=$!
            wait "$shard"
            echo "$? $((SECONDS - begun))" >"$logs/$check-$index.status"
        ) &
    done
done
wait

status=0
for check in "${checks[@]}"; do
    played=0
    improved=0
    whole=""
    for ((index = 1; index <= shards; index++)); do
        log="$logs/$check-$index.log"
        read -r code seconds <"$logs/$check-$index.status"
        # The shard's last line: `<check> shard I/N of T cases: S cases, …`.
        line=$(grep -E "^$check shard $index/$shards of [0-9]+ cases: [0-9]+ cases, " "$log" | tail -1)
        echo "  $check $index/$shards: exit $code in ${seconds} s: ${line:-no last line}"
        if [[ $code != 0 || -z $line ]]; then
            echo "---- $log" && cat "$log" && echo "----"
            status=1
        fi
        [[ -z $line ]] && continue
        total=$(sed -E 's/.* of ([0-9]+) cases: .*/\1/' <<<"$line")
        count=$(sed -E 's/.*cases: ([0-9]+) cases, .*/\1/' <<<"$line")
        if [[ -n $whole && $total != "$whole" ]]; then
            echo "$check: the shards disagree on the whole: $whole and $total cases"
            status=1
        fi
        whole=$total
        played=$((played + count))
        # Printed until it is re-recorded: a fall nobody records can be spent by the next rise.
        fell=$(sed -nE 's/.*; ([0-9]+) counts improved.*/\1/p' <<<"$line")
        improved=$((improved + ${fell:-0}))
    done
    if [[ -z $whole || $played != "$whole" ]]; then
        echo "$check: FAILED — the shards played $played cases of ${whole:-an unknown number}"
        status=1
    elif ((status == 0)); then
        case "$check" in
            selfcheck) echo "selfcheck: all $whole cases passed in $shards shards" ;;
            check-counts)
                better=""
                ((improved > 0)) && better="; $improved counts improved, re-record to keep them"
                echo "check-counts: all $whole cases match Sources/Stress/Cases/RecordedCounts.txt in $shards shards$better"
                ;;
        esac
    fi
done
echo "$((SECONDS - started)) s for ${checks[*]} in $shards shards each"
exit $status
