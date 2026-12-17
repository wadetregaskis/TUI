#!/bin/bash
# ci-check.sh : TUI's programs linked, stripped and run as "Shipping size" in Sources/TUI/TUI.docc/Articles/ShippingAnApp.md ships them.
#
# That document offers app developers a link flag that changes the whole program, `-Xlinker -deduplicate`, beside
# TUI's default traits, whose `UnexportTUISymbols` takes TUI's symbols out of the program's export table (it
# replaced the README's old `-Xlinker -no_exported_symbols`, which ld refuses beside it). This keeps TUI correct under
# them:
#
#   1. Relinks Stress with the flag and `--disable-dead-strip`, so that every key path TUI's objects form is in it
#      (a dead-stripped Stress keeps 227 to 288 of 315), and runs dedup_check.py on it and the release objects.
#   2. Relinks Stress, Example and IdleProbe with the flag, as an app developer would, checks that none of them
#      exports a symbol of a TUI module (the trait's patterns reached the link), and strips them.
#   3. Runs `Stress --selfcheck`, with the render-memo verifier, and the quick PTY smoke (Tools/Smoke/ci-pty-smoke.sh:
#      the walks, the handshake, the kitty keyboard protocol, the quit key's SIGQUIT handler) on the stripped
#      programs.
#
# It compiles nothing: run `swift build -c release` first, with the default traits, and every step here is a link.
# It leaves the three programs deduplicated and stripped in the release directory. macOS only (the flag and the
# trait's are ld64's). `$SWIFT` (default `swift`) is the toolchain, as CI's workflow sets it.
#
#   swift build -c release && Tools/DedupCheck/ci-check.sh
#
# Run by CI's "macOS 27 · Swift 6.4" and "macOS 15 · Xcode 26" (6.2.4) lanes (.github/workflows/ci.yml, the step
# "Deduplicated, stripped release programs pass the dedup check, selfcheck and PTY smoke"), after their release builds:
# which functions fold is the compiler's.
set -euo pipefail
export SWIFT_DETERMINISTIC_HASHING=1

if [[ "$(uname -s)" != Darwin ]]; then
    echo "ci-check: macOS only (-deduplicate is ld64's); nothing to check"
    exit 0
fi
# -P: the physical path, as `swift build --show-bin-path` prints it, so that the bin path relative to the package
# root (for the PTY smoke) comes out right from a checkout reached through a symlink.
cd -P "$(dirname "$0")/../.."
# Unquoted on purpose: CI's $SWIFT is a command line (`xcrun --toolchain … swift`).
SWIFT=${SWIFT:-swift}
flags=(-Xlinker -deduplicate)
bin=$($SWIFT build -c release --show-bin-path)
relbin=${bin#"$PWD"/}
if [[ "$relbin" == /* ]]; then
    echo "ci-check: the bin path $bin is not below the package root $PWD" >&2
    exit 2
fi
# This build's objects only: Swift Build (6.4's default) keeps the per-file ones under
# `<scratch>/out/Intermediates.noindex/` and the merged ones beside the products, `<scratch>/out/Products/Release`;
# the native build system keeps both in the bin directory. All of `.build` would also read another toolchain's release
# build beside this one, whose consumers and C functions are not this binary's.
case "$bin" in
    */Products/*) objects=${bin%/Products/*} ;;
    *) objects=$bin ;;
esac

echo "── dedup check: Stress linked whole with ${flags[*]} ──"
$SWIFT build -c release --product Stress --disable-dead-strip "${flags[@]}"
python3 Tools/DedupCheck/dedup_check.py --binary "$bin/Stress" --objects "$objects" --demangle "$SWIFT demangle"

products=(Stress Example IdleProbe)
for product in "${products[@]}"; do
    echo "── $product linked with ${flags[*]}, then stripped ──"
    $SWIFT build -c release --product "$product" "${flags[@]}"
    # `_$s` + a length + `TUI…` begins every symbol Swift names under a TUI module. With the default trait
    # `UnexportTUISymbols` none is exported; thousands are if its patterns miss the link. Read before `strip`
    # empties the symbol table `nm` lists; `-gU` lists the exported definitions only.
    exported=$(nm -gU "$bin/$product" | grep -cE ' _\$s[0-9]+TUI' || true)
    if [[ "$exported" != 0 ]]; then
        echo "ci-check: $product exports $exported symbols of TUI's modules: UnexportTUISymbols' patterns" \
            "did not reach its link (Package.swift, the App size section)" >&2
        exit 1
    fi
    strip "$bin/$product"
done

echo "── stripped Stress --selfcheck, render memo verified ──"
TUI_VERIFY_RENDER_MEMO=1 Tools/Stress/selfcheck-sharded.sh --binary "$bin/Stress" selfcheck

echo "── stripped programs in a real PTY ──"
Tools/Smoke/ci-pty-smoke.sh quick "$relbin"
