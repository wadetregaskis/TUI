#!/usr/bin/env bash
#
# build-docs.sh — build the TUI documentation as ONE unified archive.
#
# Every public symbol lands under /documentation/tui/, whichever library
# module declares it, because the module split is an implementation detail of
# the package and not something a reader should have to know. See
# unify_symbol_graphs.py for how (and why the obvious approach does not work).
#
# Usage:
#   Tools/BuildDocs/build-docs.sh [--output <dir>] [--static-hosting]
#                                  [--hosting-base-path <path>] [--analyze]
#                                  [--strict]
#   Tools/BuildDocs/build-docs.sh --preview [--port <n>]
#
#   --output <dir>     where to write TUI.doccarchive (default: .build/docs)
#   --static-hosting   emit a tree servable from a plain web server (GitHub Pages)
#   --hosting-base-path <path>
#                      the URL path the tree will be served under, e.g.
#                      `TUI/docs` for https://<owner>.github.io/TUI/docs/
#                      (slashes at either end are ignored). DocC compiles it
#                      into every page, so a tree built for one path is broken
#                      at any other. Tools/Site/assemble.sh passes it.
#   --analyze          report every diagnostic DocC can produce, not just errors
#   --strict           --analyze, and FAIL if it reports anything at all
#   --preview          serve the docs locally instead of writing an archive,
#                      and print the URL to open (default port 8080)
#
# To read the docs:
#   --preview                     browse them; this runs DocC's own server
#   open <output>/TUI.doccarchive   read them in Xcode's documentation window
#
# A plain `python3 -m http.server` will NOT work on the built archive: the
# renderer is a single-page app, so a deep link like /documentation/tui has
# to be answered with index.html rather than a 404 or a redirect. Static hosts
# need the 404.html fallback, or --static-hosting, which writes an index.html
# for every page (what the Pages site uses, see Tools/Site/README.md); locally,
# use --preview.
#
# Exit status is DocC's: non-zero on error. Warnings do not fail the build —
# which is why `--strict` exists and why CI uses it. DocC's warnings are almost
# all broken doc LINKS, and a broken link is invisible to everyone: it renders as
# plain text, so nothing on the page says a reference was lost. Left uncounted
# they accumulate — 659 by 2026-08-04, then 435 again by 2026-09-08 from 82
# source sites, because the docs job built the archive and never read what DocC
# said about it.

set -euo pipefail
cd "$(dirname "$0")/../.."

OUTPUT=".build/docs"
STATIC_HOSTING=()
HOSTING_BASE_PATH=()
ANALYZE=()
STRICT=0
PREVIEW=0
PORT=8080

while [ $# -gt 0 ]; do
    case "$1" in
        --output) OUTPUT="$2"; shift 2 ;;
        --static-hosting) STATIC_HOSTING=(--transform-for-static-hosting); shift ;;
        --hosting-base-path)
            BASE="${2#/}"; BASE="${BASE%/}"
            [ -n "$BASE" ] && HOSTING_BASE_PATH=(--hosting-base-path "$BASE")
            shift 2 ;;
        --analyze) ANALYZE=(--analyze); shift ;;
        --strict) ANALYZE=(--analyze); STRICT=1; shift ;;
        --preview) PREVIEW=1; shift ;;
        --port) PORT="$2"; shift 2 ;;
        -h|--help) sed -n '2,48p' "$0"; exit 0 ;;
        *) echo "unknown option: $1" >&2; exit 2 ;;
    esac
done

# Swift Package Index publishes the docs its own way, one archive per target
# .spi.yml lists, and the umbrella's archive holds no API. Checked first, as it
# costs nothing: a module missing from that list is missing from the published
# reference, which nothing else here would notice. See check_spi_targets.py.
python3 Tools/BuildDocs/check_spi_targets.py

DOCC="${DOCC:-$(xcrun --find docc 2>/dev/null || command -v docc)}"
if [ -z "$DOCC" ]; then
    echo "error: docc not found — install a Swift toolchain or set \$DOCC" >&2
    exit 1
fi

# `--strict`'s reading of DocC's output: a diagnostic is a line that starts
# `warning: ` or `error: `, once colour is stripped (Swift Build began colouring
# its diagnostics into a pipe, which is why check-compiler-warnings.py strips
# it; a DocC that did the same would otherwise count as silent).
ESC="$(printf '\033')"
count_diagnostics() {
    sed "s/${ESC}\[[0-9;]*m//g" "$1" | grep -cE '^(warning|error): ' || true
}

# The canary for that reading (hunt TOOLS-19): a catalogue of one page with one
# broken link, which DocC must report and the count must see. Should DocC change
# how it prints a diagnostic, the count would read 0 and `--strict` would print
# "DocC reported nothing" whatever the real archive held; this fails instead.
# Seconds, and before the expensive part.
if [ "$STRICT" -eq 1 ]; then
    echo "==> Checking that --strict still sees a DocC warning"
    CANARY="$(mktemp -d)"
    mkdir "$CANARY/Canary.docc"
    printf '# Canary\n\nA page whose one link, ``NoSuchSymbolAnywhere``, resolves to nothing.\n' \
        > "$CANARY/Canary.docc/Canary.md"
    "$DOCC" convert "$CANARY/Canary.docc" \
        --fallback-display-name Canary \
        --fallback-bundle-identifier dev.tui.canary \
        --output-path "$CANARY/Canary.doccarchive" \
        --analyze > "$CANARY/diagnostics" 2>&1 || true
    if [ "$(count_diagnostics "$CANARY/diagnostics")" -lt 1 ]; then
        cat "$CANARY/diagnostics" >&2
        echo "error: DocC's warning for a broken link (above) is not one --strict counts:" >&2
        echo "       the count reads lines starting 'warning: ' or 'error: '; fix" >&2
        echo "       count_diagnostics in this script for the new shape" >&2
        rm -rf "$CANARY"
        exit 1
    fi
    rm -rf "$CANARY"
fi

echo "==> Emitting symbol graphs for every target"
# `dump-symbol-graph` prints the directory it wrote to; capture it rather than
# guessing, since the path carries the build triple.
#
# Its exit status is deliberately NOT the check here. The command takes no
# target selector — it walks every target in the package, test targets
# included — and a test target's module cannot be loaded by
# swift-symbolgraph-extract:
#
#     error: Failed to emit symbol graph for 'TUIPackageTests':
#            Couldn't load module 'TUIPackageTests' in the current SDK …
#
# so it exits non-zero having already written every library graph this script
# actually wants. Only a CLEAN checkout hits it: once the test bundle has been
# built its module loads, which is why this passed locally for anyone who had
# run `swift test`, and failed in CI on every run.
#
# Those test graphs are unwanted regardless — unify_symbol_graphs.py keeps only
# the five library modules. What matters is that each of those five produced a
# graph, and that is precisely what unify_symbol_graphs.py asserts (it errors
# with "no symbol graph for …" if any is missing), backed by the required-pages
# check at the end of this script. Both are stronger than an exit code, so the
# failure is reported and stepped over rather than being fatal here.
DUMP_LOG="$(mktemp)"
trap 'rm -f "$DUMP_LOG"' EXIT
if ! swift package dump-symbol-graph --minimum-access-level public | tee "$DUMP_LOG"; then
    echo "note: dump-symbol-graph reported errors (above); continuing — the" >&2
    echo "      library modules are verified individually in the next step." >&2
fi
SYMBOL_GRAPHS="$(sed -n 's/^Files written to //p' "$DUMP_LOG" | tail -1)"
if [ ! -d "${SYMBOL_GRAPHS:-}" ]; then
    echo "error: could not determine the symbol-graph directory" >&2
    exit 1
fi

echo "==> Unifying them under a single module identity"
if [ "$PREVIEW" -eq 1 ]; then
    # A preview `exec`s DocC below, which replaces this shell, so no EXIT trap
    # survives to delete the graphs DocC serves from (about 400 MB). So a preview
    # stages into ONE fixed directory that the next preview replaces (the unifier
    # empties its destination first), rather than a fresh temporary that every
    # preview would leave behind. Not signal handling around a child server
    # instead: `exec` keeps `kill <pid>` and Ctrl-C going straight to DocC.
    # The catalog is staged the same way, for the module index below.
    STAGED=".build/docs-preview-symbols"
    CATALOG_STAGE=".build/docs-preview-catalog"
else
    STAGED="$(mktemp -d)"
    CATALOG_STAGE="$(mktemp -d)"
    trap 'rm -f "$DUMP_LOG"; rm -rf "$STAGED" "$CATALOG_STAGE"' EXIT
fi
python3 Tools/BuildDocs/unify_symbol_graphs.py "$SYMBOL_GRAPHS" "$STAGED"

# The "which module provides it" index (ModuleIndex.md), generated from the
# same graphs while their file names still say which module each symbol is
# from (the unifier renames them all to TUI). Generated here rather than
# committed, so it is never staler than the reference it is part of and no
# commit that changes the API has to regenerate it (which_module.py says
# more). It is written into a COPY of the catalog: the catalog's own
# ModuleIndex.md is the template, a page whose index section says it was not
# generated, which is what a build that does not run this script (the Swift
# Package Index's) shows. A preview therefore serves the copy, and does not
# pick up an edit to the catalog until it is run again.
echo "==> Generating the module index"
rm -rf "$CATALOG_STAGE"
mkdir -p "$CATALOG_STAGE"
cp -R Sources/TUI/TUI.docc "$CATALOG_STAGE/"
CATALOG="$CATALOG_STAGE/TUI.docc"
swift package describe --type json > "$CATALOG_STAGE/describe.json"
# Off Apple platforms TUIAppKit and TUIFilePanelsAppKit declare nothing
# (all of each is `#if canImport(AppKit)`), which the generator otherwise takes
# for graphs that missed a module. Expanded unquoted below: words, or none.
ALLOW_EMPTY=""
[ "$(uname -s)" = Darwin ] || ALLOW_EMPTY="--allow-empty=TUIAppKit --allow-empty=TUIFilePanelsAppKit"
python3 Tools/BuildDocs/which_module.py "$SYMBOL_GRAPHS" \
    --describe "$CATALOG_STAGE/describe.json" \
    --template Sources/TUI/TUI.docc/Articles/ModuleIndex.md \
    --output "$CATALOG/Articles/ModuleIndex.md" $ALLOW_EMPTY

if [ "$PREVIEW" -eq 1 ]; then
    echo "==> Serving — open http://localhost:$PORT/documentation/tui"
    rm -f "$DUMP_LOG"
    exec "$DOCC" preview "$CATALOG" \
        --port "$PORT" \
        --fallback-display-name TUI \
        --fallback-bundle-identifier dev.tui.TUI \
        --additional-symbol-graph-dir "$STAGED"
fi

echo "==> Converting the catalog"
mkdir -p "$OUTPUT"
ARCHIVE="$OUTPUT/TUI.doccarchive"
rm -rf "$ARCHIVE"
# A template, which BSD's and GNU's `mktemp` both take. `-t docc-diagnostics`
# was a prefix to BSD's and, to GNU's, a template with too few X's: the script
# stopped here on Linux, with the symbol graphs built.
DIAGNOSTICS="$(mktemp "${TMPDIR:-/tmp}/docc-diagnostics.XXXXXX")"
# Every temporary so far, not just this one: a `trap … EXIT` REPLACES the
# previous one, so a trap naming only $DIAGNOSTICS left each run's unified
# symbol graphs ($STAGED, about 400 MB) behind in $TMPDIR (53 of them, 7.3 GB,
# by 2026-10-09).
trap 'rm -f "$DUMP_LOG" "$DIAGNOSTICS"; rm -rf "$STAGED" "$CATALOG_STAGE"' EXIT
# `tee` rather than a plain redirect: the diagnostics still go to the console,
# where anyone running this by hand reads them. `PIPESTATUS[0]` is docc's own
# status, which the pipe would otherwise swallow — and `set -o pipefail` cannot
# be relied on to say WHICH side failed.
set +e
"$DOCC" convert "$CATALOG" \
    --fallback-display-name TUI \
    --fallback-bundle-identifier dev.tui.TUI \
    --additional-symbol-graph-dir "$STAGED" \
    --output-path "$ARCHIVE" \
    --emit-lmdb-index \
    ${STATIC_HOSTING[@]+"${STATIC_HOSTING[@]}"} \
    ${HOSTING_BASE_PATH[@]+"${HOSTING_BASE_PATH[@]}"} ${ANALYZE[@]+"${ANALYZE[@]}"} \
    2>&1 | tee "$DIAGNOSTICS"
DOCC_STATUS=${PIPESTATUS[0]}
set -e
[ "$DOCC_STATUS" -eq 0 ] || exit "$DOCC_STATUS"
    # `--emit-lmdb-index` writes index/navigator.index + data.mdb. Xcode's
    # documentation window reads THAT, not index.json: without it Xcode opens
    # the archive and shows an empty navigator, which looks exactly like the
    # archive failing to load. The swift-docc-plugin passes it as a matter of
    # course, which is why an archive built by hand behaves differently.
    #
    # (the `[@]+` guards are for macOS's bash 3.2, where `set -u` treats an
    # empty array expansion as an unbound variable)

PAGES=$(find "$ARCHIVE/data/documentation" -name '*.json' | wc -l | tr -d ' ')
echo "==> $ARCHIVE ($PAGES pages)"

# A regression guard with teeth: these types live in the modules the umbrella
# re-exports (it declares nothing itself), and their absence is the exact
# failure this script exists to prevent. Cheap to check, and it fails loudly the
# day someone documents just one target again. `text` is TUIFoundation's,
# `localizationservice` TUIStrings', `terminalclient` TUITerminalHost's
# (the modules step B2 carved out of it), `windowgroup` TUIApp's (step B3),
# `colorpicker` TUIColorPicker's (step B4), `gradienteditorpanel`
# TUIColorPicker's too (TUIColorEditors' from C9b to 2026-10-12),
# `tonecurveeditorpanel` TUICurveEditors' (named TUIColorEditors until then), `navigationstack`
# TUINavigation's (step B5), `alertpanel` TUIPresentation's (named `alert` until the type became
# AlertPanel on 2026-10-23, and TUINavigation's from step B5 until step C1
# peeled it out), `list` TUILists' (step B6),
# `table` TUITables', `tabview` TUITabs' and `grid` TUIGrid's
# (TUILists' from step B6 until steps C2 to C4 peeled them out), `statusbar`
# TUIChrome's, `anytransition` TUIEffects' and `menu` TUIMenus' (step
# B5b), `asyncimage` TUIBitmaps' (step B5c), `textfield` TUITextInput's
# (step B7), `form` TUIForms', `searchfieldplacement` TUISearch's,
# `picker` TUIPickers', `draggesture` TUIGestures' and
# `dropproposal` TUIDragAndDrop's (both since 2026-12-21)
# and `slider` TUINumericControls'
# (TUITextInput's from step B7 until steps C5 to C8 peeled them out), the
# rest the lower modules'.
MISSING=()
for symbol in view color binding state environmentvalues framebuffer palette text \
    localizationservice terminalclient windowgroup colorpicker gradienteditorpanel tonecurveeditorpanel \
    navigationstack alertpanel \
    list table tabview grid statusbar anytransition menu asyncimage \
    textfield picker form searchfieldplacement slider draggesture dropproposal; do
    [ -e "$ARCHIVE/data/documentation/tui/$symbol.json" ] || MISSING+=("$symbol")
done
if [ ${#MISSING[@]} -gt 0 ]; then
    echo "error: no page for ${MISSING[*]} — the modules did not get unified" >&2
    exit 1
fi
# And the module index is the generated one, not the template's note: its
# summary line, and a table with as many rows as that line counts. A module's
# name is no evidence, since the template's prose names modules too.
python3 Tools/BuildDocs/which_module.py \
    --verify-rendered "$ARCHIVE/data/documentation/tui/moduleindex.json"

# The other regression guard: DocC said nothing. Counted per SOURCE LINE, not per
# warning, because one bad link in a `View` extension is reported once per
# conforming type — 93 warnings from a single line of View+AlertPresenting.swift.
# The count is the honest measure of the work; the warning total is not.
if [ "$STRICT" -eq 1 ]; then
    COUNT=$(count_diagnostics "$DIAGNOSTICS")
    if [ "$COUNT" -gt 0 ]; then
        SITES=$(sed "s/${ESC}\[[0-9;]*m//g" "$DIAGNOSTICS" | grep -A 1 -E '^(warning|error): ' \
            | grep -oE '^ *--> [^:]+:[0-9]+' | sort -u | wc -l | tr -d ' ')
        echo "error: DocC reported $COUNT diagnostics from $SITES source lines" >&2
        echo "       (the archive still built — DocC warnings never fail it, so" >&2
        echo "        they are invisible without this check; a broken doc link" >&2
        echo "        renders as plain text and nothing on the page says so)" >&2
        exit 1
    fi
    echo "==> DocC reported nothing"
fi
