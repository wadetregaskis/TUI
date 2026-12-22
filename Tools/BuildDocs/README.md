# Documentation build

Builds the DocC reference as **one archive covering the whole package**, with
every public symbol under `/documentation/tui/`.

```bash
Tools/BuildDocs/build-docs.sh --preview             # read them: serves on :8080
Tools/BuildDocs/build-docs.sh                       # → .build/docs/TUI.doccarchive
Tools/BuildDocs/build-docs.sh --analyze             # every diagnostic, for a docs audit
Tools/BuildDocs/build-docs.sh --strict              # --analyze, and fail on any of them
Tools/BuildDocs/build-docs.sh --static-hosting \
    --hosting-base-path TUI/docs \
    --output docc-output                            # for publishing
```

The published copy is the `docs/` section of the GitHub Pages site, built by
`.github/workflows/pages.yml` whenever `main` moves; `Tools/Site/README.md`
says how. `--hosting-base-path` is the URL path the tree is served under:
DocC compiles it into every page, so a tree built for one path is broken at
any other.

**`--strict` is what CI runs, and it is not pedantry.** DocC warnings never fail
a build, and nearly all of them are broken doc *links* — a `` ``Symbol`` `` that
cannot resolve renders as plain text, so the page looks fine and nothing says a
reference was lost. Uncounted they pile up: 659 warnings by 2026-08-04, then 435
again by 2026-09-08 from 82 source lines, in both cases because the docs job
built the archive and never read what DocC said about it. `--strict` counts, and
reports SOURCE LINES as well as warnings, because one bad link in a `View`
extension is repeated onto every conforming type — 93 warnings came from one
line of `View+AlertPresenting.swift`.

## Reading the docs

**`--preview`** is the one to reach for. It runs DocC's own server and prints
the URL; open <http://localhost:8080/documentation/tui>.

**Xcode**: `open .build/docs/TUI.doccarchive`. This needs the archive to
carry an LMDB navigator index (`index/navigator.index` + `data.mdb`), which is
why the script passes `--emit-lmdb-index`. Without it Xcode opens its
documentation window on the generic landing page with the archive nowhere in
the navigator — indistinguishable from the archive failing to load.

**Not** `python3 -m http.server`. The renderer is a single-page app: it needs
a server that answers unknown deep paths with `index.html`, and the site root
`/` is not a route at all, so a dumb static server lands you on DocC's own
"The page you're looking for can't be found." A real static host needs either the
`404.html` fallback (copy `index.html` to `404.html`) or `--static-hosting`,
which writes an `index.html` into every page's directory — the Pages site
uses the latter.

## Why this exists (don't replace it with `generate-documentation`)

The obvious command —

```bash
swift package generate-documentation --target TUI     # ← produces a BROKEN site
```

— builds an archive with **no symbol page at all**: not `View`, `Color`,
`Binding`, `Text` or `List`, since the umbrella declares nothing (since module
split step B1), and every catalog link to a symbol dangling.

TUI is several library modules — `TUICore`, `TUIStyling`,
`TUIView`, `TUIImage`, `TUIFoundation` (which compiled every module
of the planned split until each was carved into a target of its own), the
modules carved out of it (`TUIStrings`, `TUITerminalHost`, step B2;
`TUIApp`, step B3; `TUIColorPicker`, step B4; `TUINavigation`, step B5, which compiled the presentations
too until step C1 peeled them into `TUIPresentation`; `TUILists`, step B6, which compiled the tables, the tabs and the grids too until steps C2 to C4 peeled them into `TUITables`, `TUITabs` and `TUIGrid`;
`TUIChrome`, `TUIEffects` and `TUIMenus`, step B5b; `TUIBitmaps`, step B5c; `TUITextInput`, step
B7, which compiled the forms, search, the pickers and the numeric controls too until steps C5 to C8 peeled them into
`TUIForms`, `TUISearch`, `TUIPickers` and `TUINumericControls`; and
`TUICurveEditors`, peeled out of `TUIColorPicker` at C9b; and `TUIGestures` and
`TUIDragAndDrop`, split off in December 2026 so that an app can leave them out), and
the `TUI` umbrella that `@_exported import`s the rest and declares nothing.
That split buys layering, per-module test isolation and build time, and it is
*ours*: a reader writing `import TUI` sees one API and should never have to
learn which module happens to declare `Color`.

DocC, though, builds from symbol graphs one module at a time, and an
`@_exported` re-export does **not** copy the re-exported symbols into the
importing module's graph. Point it at `TUI` and you document only what
`TUI` itself declares, which is nothing. Point it at each module and you
get separate module trees — which leaks exactly the structure we want hidden.

So this script emits the symbol graphs, rewrites their module identity to
`TUI`, and hands the result to `docc convert` as one module. The three
things that must be rewritten, and what each one costs if you skip it, are
documented at the top of `unify_symbol_graphs.py` — the third (the `A@B`
filename convention) is the non-obvious one, and skipping it silently drops
every `View` modifier from the docs.

Symbol identity is the USR, which already encodes the defining module and is
left untouched, so relationships and cross-references still resolve. Nothing
about the built product changes; this is purely how the docs are assembled.

## Swift Package Index

Swift Package Index (SPI) hosts the docs the project template links to
(`/documentation/tui`), and it does not run this script: it runs
`generate-documentation` once per target `.spi.yml` lists, and serves the
archives behind a selector, the first as the landing page. So `.spi.yml` lists
the umbrella first (its archive is the catalog's articles, with no API, and
keeps the template's link) and then every other module in
`unify_symbol_graphs.py`'s `MODULES`, each its own archive. That shows readers
the module structure the unified build hides, and the landing page's links to
symbols dangle. So do a module's links to symbols of modules it does not
depend on: `docc convert --analyze` on TUICore's symbol graph alone
(2026-10-08) warns "doesn't exist" 15 times, for symbols of TUIView,
TUIStyling, TUIImage and TUIFoundation (`View` and `Text` among
them), and since step B3 TUIFoundation's links to `Scene`, its modifiers
and `WindowGroup` (eight source lines) are more. Links to a dependency's
symbols dangle as well: the same analysis of TUIColorPicker's graphs alone
(step B4, 2026-10-08) warns 32 times: 31 for symbols of the modules it is
built on, directly or under TUIFoundation (`LocalizedStringKey` 14,
TUIImage's `ASCIIToneCurve` 5, `Slider`, `Gradient`, `Color`,
TUICore's `OpacityRegion` …), and one for the `TUI/` that roots
``TUI/View/colorPickerLabelWidth(_:)`` at the umbrella. All of them resolve in
the unified build, which is the one `--strict` checks. The other way, one
reference, needs the archive this script builds hosted somewhere and
`.spi.yml`'s `external_links` pointed at it (decisions file
`Step B1, TUIFoundation and the umbrella (SPB1).md`, B-SPB1-2).

`check_spi_targets.py` fails the build (it runs first, and costs nothing) when
the list lacks a module of `MODULES` or does not start with the umbrella: when
the umbrella stopped declaring anything, at step B1, a list naming only it
would have published an empty reference. A module carved out of
`TUIFoundation` joins `MODULES`, and then the list.

## The module index

Unifying the graphs hides which module declares a symbol, and since every module
is a library product of its own (2026-10-11), a client that depends on
per-module products needs to know: a name from a module it has no product for
is an error that names no module. So before the graphs are unified,
`which_module.py` reads them, while their file names still say which module each
symbol comes from (`TUITables@TUIView.symbols.json` holds TUITables'
extensions of TUIView's types), and writes the index of every public type,
function and modifier with its module and product into a staged copy of the
catalog, as the `ModuleIndex` article. The product comes from
`swift package describe --type json`. The script's docstring says which symbols
get a row. A library product's module with no row fails the build, as graphs
that missed it would, except TUIAppKit off Apple platforms, where all of it
is `#if canImport(AppKit)` (build-docs.sh passes `--allow-empty` there).

It is generated with the reference rather than committed beside it, so it is
never staler than the reference and no commit that changes the API has to
regenerate it: a committed table with a freshness check would make every such
commit dump the symbol graphs (a build) and touch one shared file, which the
project's parallel lanes would then conflict on. The catalog's own
`ModuleIndex.md` is the template: the generator keeps it up to its
`## The index` heading and replaces the rest, which there tells a reader of an
ungenerated copy (the Swift Package Index's, which documents each module as an
archive of its own) where to look instead. The script checks that the built
page is the generated one (`which_module.py --verify-rendered`: the page's
summary line, and a table with as many rows as that line counts; the
template's prose names modules too, so a module's name proves nothing).
`test_which_module.py` tests the generator on hand-written graphs, and the check
on hand-written render JSON (`python3 -m unittest discover -s Tools/BuildDocs`).

## The regression guard

After converting, the script asserts that pages exist for a handful of types
declared in the sibling modules. That is precisely the failure mode this tool
exists to prevent, it costs nothing to check, and it fails loudly the day
someone "simplifies" the build back to a single target.

## Diagnostics

`--analyze` turns on DocC's full diagnostic set. The current residue is
per-symbol doc-comment hygiene — undocumented parameters, links to internal
types that have no page — not structural. Fix them at the source comment; a
link to something internal should be single-backtick code, not a
``doc-link``.

`Tools/validate-doc-links.py` finds the commonest of them from the sources
alone, in seconds, so they need not wait for this build: a link qualified by a
module (``Foundation/AttributedString/x``: the archive is one module, so it is
``AttributedString/x``), a link to a declaration that is not public, a link
whose labels no declaration takes, a name nothing declares or extends, and a
`<doc:>` link to no article or heading. It runs in CI beside the Markdown link
check. It passes what it cannot decide, so this build stays the authority; the
script's docstring says what it reads and what it leaves alone.

A link to one of several overloads names it by a disambiguator. Prefer the
parameter types (``init(_:content:)-(LocalizedStringKey,_)``) to DocC's hash
(``buttonStyle(_:)-5m1ib``): the hash is taken over the symbol's USR, which
names the module that declares it, so it changes whenever the symbol moves
module: the module split's step B1, which renamed the module of everything
above the lower four, broke all five hash links to those symbols. Only where
the types cannot tell the overloads apart (two generic `S` constrained
differently) is the hash the way.

## Where a page's symbols are listed

The landing page, `Sources/TUI/TUI.docc/TUI.md`, lists only articles and the
themed pages in `TUI.docc/Collections/`, and those pages list the symbols. A
public symbol that no page lists appears on the landing page anyway, in a section
DocC makes for it, so add a new one to the page and section where a reader
would look for it.
