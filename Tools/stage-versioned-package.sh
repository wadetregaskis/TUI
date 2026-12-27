#!/usr/bin/env bash
#
# stage-versioned-package.sh DEST TAG — copy the working tree into a fresh git
# repository at DEST and tag it TAG, so that a package can depend on THIS tree
# by version, `.package(url: "file://DEST", exact: "TAG")`, the way a client
# depends on a release. SwiftPM then resolves it through the version machinery
# rather than treating it as a local checkout, and builds it as somebody
# else's dependency.
#
# The tree under test, not a published tag: a gate that only examines what is
# already released tells you about a mistake you have already made.
#
# Used by Tools/verify-versioned-consumer.sh and
# Tools/ProductSmoke/verify-products.sh. Bash 3.2 compatible.

set -euo pipefail

if [ $# -ne 2 ]; then
    echo "usage: $0 DEST TAG" >&2
    exit 2
fi
DEST="$1"
TAG="$2"
cd "$(dirname "$0")/.."

mkdir -p "$DEST"

# The WHOLE tree, not just Sources/ and the manifests.
#
# SwiftPM validates every target's path when it loads a manifest, including
# targets the consumer will never build. Ours declares four outside Sources/ —
# Tools/EmojiBugScanner, Tools/EmojiBenchmark, Tools/Profiling/RenderHarness,
# Benchmarks/TUIBenchmarks — so a staging area holding only Sources/ fails
# resolution with "invalid custom path", which says nothing about whether the
# package is consumable. (It said exactly that on the consumer gate's first
# run.)
#
# A consumer clones the repository, so copying the tree is also the faithful
# thing. It costs nothing at build time: the consumer builds the products it
# names and only what they need, so Tests/ and the harnesses are never
# compiled.
#
# What git would commit from this tree as it stands: the tracked files and the
# new ones it does not ignore, with their uncommitted changes, since the tree
# under test is the working tree. Nothing else, so the artefacts a clone would
# not carry stay behind without a list of them to keep up. The list this had
# (`.git`, `.build`, `.swiftpm`) missed the scratch builds beside `.build`
# (`.build-preflight-64` and the rest, a whole debug build for each toolchain)
# and the worktrees under `.claude`: all of it was copied to the temporary
# folder, gigabytes that `git add .` below then left out, and on a nearly full
# disk the copy died in `tar` with "No space left on device".
#
# A file deleted here and not yet committed is still listed, and is skipped:
# `tar` would stop at it. `--no-recursion`, as a checkout of another
# repository inside this one is listed as its directory, and is not ours.
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    git ls-files -z --cached --others --exclude-standard \
        | while IFS= read -r -d '' file; do
              if [ -e "$file" ] || [ -L "$file" ]; then printf '%s\0' "$file"; fi
          done \
        | tar -cf - --no-recursion --null -T - \
        | tar -xf - -C "$DEST"
else
    # No git to ask (an exported tree, or a checkout git will not trust): the
    # whole tree but the build directories. `.build` in particular holds the
    # host's own build products, which would be both enormous and wrong.
    tar -cf - --exclude=./.git --exclude=./.build --exclude='./.build-*' --exclude=./.swiftpm -C "$PWD" . \
        | tar -xf - -C "$DEST"
fi

git -C "$DEST" init --quiet
git -C "$DEST" config user.name "TUI consumer gate"
git -C "$DEST" config user.email "consumer-gate@localhost"
# No background repack. The commit below writes a loose object for every file
# and folder, more than git's `gc.auto` threshold (6,700), so git would start
# `gc --auto` behind this script's back, and that deletes the loose objects as
# it packs them: within four seconds, measured. SwiftPM clones this repository
# by copying its object files, and one that goes missing half way is "failed
# to copy file … No such file or directory" and a failed build of the fixture.
git -C "$DEST" config gc.auto 0
git -C "$DEST" add .
git -C "$DEST" commit --quiet -m "Working tree under test"
# The version is arbitrary: what matters is that the consumer asks for it
# EXACTLY, so SwiftPM resolves through the version machinery rather than
# treating the dependency as a local checkout.
git -C "$DEST" tag "$TAG"
