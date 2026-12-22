# Terminal graphics protocols — Sixel, iTerm2, Kitty

**Question:** should TUI draw with real pixels where the terminal can, and
if so, with which protocol and how far beyond `Image` should it go?

**Recommendation, up front:** ship **one** protocol — the **Kitty graphics
protocol, through its Unicode placeholders** — for `Image` only, detected by
handshake rather than by a host table, with the existing half-block renderer
kept as the universal fallback. Do not ship Sixel. Do not ship the iTerm2
protocol. The reasoning is below; the short version is that placeholders are
the only mechanism of the three that puts an image **inside the cell grid**,
and everything TUI does to a view — measuring it, clipping it, scrolling
it, compositing a modal over it, diffing it against last frame — is defined on
cells.

**Revisited 2026-11-02, for Sixel only:** with classic placements built (§15),
the hosts still on glyphs that could draw pixels all speak Sixel, Windows
Terminal among them, and the writer work §11 priced mostly exists. The answer is
now "Sixel last of all, and the iTerm2 protocol still no". §6 has the case, and
§16 what was built: the owner chose to probe and build at once, on 2026-11-02.

Everything measured here was measured on 2026-09-02 with
`Tools/TerminalProbes/graphics_probe.py`; the records are under
`Tools/TerminalProbes/data/*-graphics.json`. Claims taken from a protocol's
documentation rather than measured here say so.

---

## 1. The three, compared

| | **Sixel** | **iTerm2 inline images** | **Kitty graphics** |
|---|---|---|---|
| Escape family | DCS (`ESC P … ST`) | OSC 1337 (`ESC ] … BEL`) | APC (`ESC _ G … ST`) |
| Payload | 6-pixel-tall bands, palette-indexed | base64 of a real image file | base64 raw RGB/RGBA, or PNG |
| Alpha | no (palette index only) | via PNG alpha | full RGBA |
| Sized in | pixels | **cells** | **cells** |
| Placed | at the cursor | at the cursor | cursor, or a *virtual* placement in the grid |
| Retained | no — retransmit every time | no | **yes — by id; transmit once, place many** |
| Deleted | by overdrawing | by overdrawing | explicitly, by id or placement |
| Z-order vs text | none | none | **yes, including below text** |
| Chunked | no | no | yes (4 KB chunks) |
| Capability query | **DA1 parameter `4`** | none | **`a=q` handshake** |
| Age / origin | DEC VT240, 1980s | iTerm2, 2015 | Kitty, 2019; now the de-facto one |

Two rows of that table decide the recommendation on their own — *retained* and
*capability query* — and a third, *virtual placement*, decides how it is built.

---

## 2. What each host does — measured

### 2.1 What they advertise

| Host | version | Sixel in DA1 | Kitty `a=q` | Kitty virtual placement | Draws it? |
|---|---|---|---|---|---|
| Apple Terminal | 455.1 | no (`ESC[?1;2c`) | silent | silent | no — prints the APC |
| iTerm2 | 3.6.11 | **yes** (`ESC[?64;1;2;4;6;17;18;21;22;52c`) | **`OK`** | **`OK`** | **yes**, once the third mark is sent — §2.2 |
| Ghostty | 1.3.1 | no (`ESC[?62;22;52c`) | **`OK`** | **`OK`** | **yes** |
| Warp | v0.2026.08.26… | no (`ESC[?62c`) | **`OK`** | **explicitly refused** | no |
| tmux | 3.7c | **yes** (`ESC[?1;2;4c`) | silent | silent | no |

The last column is new, and it is the one that matters. Three of the five
answer *something* to the protocol query and **two of them draw a picture**
— Ghostty outright, iTerm2 once the third mark is sent (§2.2).

### 2.2 iTerm2 says yes to everything and drew nothing — RESOLVED 2026-09-03: it wants the optional third mark

`placement_probe.py`, iTerm2 3.6.11:

```
Kitty answered      True
virtual placement   True
TRANSMIT_SMALL      OK        PLACE_SMALL   <ESC>_Gi=31;OK<ESC>\
TRANSMIT_LARGE      OK        PLACE_LARGE   <ESC>_Gi=48879;OK<ESC>\
PLACE_AFTER_DELETE  <ESC>_Gi=31;ENOENT:Put command refers to non-existent image with id: 31<ESC>\
```

…and no picture. **It is not lying.** The `ENOENT` after a delete proves
iTerm2 really is tracking images by id and really is processing placement
commands; it accepts every one of them and then never composites the pixels
into the cells. The handshake asks *"will you accept a virtual placement?"*
and gets a truthful yes. The question TUI needs answered is *"will you
DRAW it?"*, and nothing in the protocol asks that.

**The placeholder cells come back BLANK**, which decides how bad this is.
Apple Terminal and Warp both *print* the U+10EEEE glyphs, so a reader sees
that something was attempted. iTerm2 consumes the placeholder codepoint and
stops: the cells are spent, nothing is drawn in them, and because the
framework believed the handshake the glyph renderer was never reached.

**This is not "iTerm2 cannot do graphics", and must not be fixed by deciding
that it cannot.** iTerm2 is believed to have worked, and the shape of the
evidence says something specific changed rather than something being absent.
Two things differ between the exchange iTerm2 acknowledges and the ones it
ignores, and they travel together in everything measured so far — which is
why neither is ruled out:

| | pixel format | chunking |
|---|---|---|
| the startup handshake — acknowledged | `f=32` (one RGBA pixel) | one escape, **no `m` key at all** |
| `placement_probe.py`'s card — blank | `f=24` | `m=1` … `m=0` |
| a real `Image` — blank | `f=24` (measured on the wire) | `m=1` … `m=0` |

`f=24` is the suspicious one on timing: TUI sent `f=32` for everything
until `2eb6c256`, which added three-bytes-a-pixel for opaque photographs
hours after graphics shipped in `eb829a29` on the same day. An opaque
photograph is exactly what the Example draws. But chunking is an equally good
candidate on the evidence, since the only single-escape transmission anybody
has made is one pixel wide.

`Tools/TerminalProbes/pixel_format_probe.py` separates them: the same ramp
transmitted four ways — `{f=24, f=32}` × `{single escape, chunked}` — each
virtually placed.

**CAUSE FOUND AND FIXED, measured 2026-09-03.** It was not iTerm2's absence
of a feature; it was one optional combining mark.

`pixel_format_probe.py` first: five cases in both hosts, four virtual
placements (`{f=24, f=32}` × `{single escape, chunked}`) and one direct.

| | A `f=24` 1 cell | B `f=32` 1 cell | C `f=24` chunked | D `f=32` chunked | E — DIRECT |
|---|---|---|---|---|---|
| Ghostty | draws | draws | draws | draws | draws |
| iTerm2 | blank | blank | blank | blank | **draws** |

So the pixels, the transmission, the chunking and the format were all fine —
iTerm2 draws the identical image without a placeholder — and `f=24` was
innocent despite the timing that made it look guilty. That much said only
"virtual placements do not work", and the conclusion drawn from it — that
iTerm2 does not implement Unicode placeholders — was the first explanation
that fitted rather than the measured one.

`placeholder_spelling_probe.py` measured it properly: one image, one
placement, four spellings of the cells that summon it.

| | two marks | three marks |
|---|---|---|
| 256-colour foreground | blank | **draws** |
| 24-bit foreground | blank | **draws** |

**The third mark decides it, and the foreground spelling is irrelevant.** A
placeholder cell carries the row, the column, and the image id's most
significant byte. For any id below 2^24 that byte is zero, and the spec says
the mark may be omitted — kitty's own documentation example omits it, and
kitty and Ghostty read the two spellings identically. **iTerm2 does not**: it
requires the mark, and without it looks up an image nobody transmitted, then
acknowledges every command and paints an empty rectangle. Which is why the
handshake could not catch it — every answer was true.

TUI now emits the mark. `KittyGraphics.maximumImageID` caps ids at 24 bits
precisely so it is always the mark for zero, so it is a constant two bytes per
cell and nothing else changes: kitty and Ghostty compute `(0 << 24) | fg`
either way. **iTerm2 is a fully supported graphics host**, on the pipeline that
already existed, and the veto that briefly excluded it is gone.

**Worth filing against iTerm2**, since the spec is on the other side: an
omitted third diacritic must mean a high byte of zero, not an absent id.

A second iTerm2 defect fell out of the first probe and stands on its own: a
CHUNKED transmission is acknowledged `i=0` instead of the image's id, where a
single-escape one reports it correctly. The image is stored under the right id
— every placement that follows succeeds — so it is a reply defect, and it
costs TUI nothing because the render path sends `q=2` and reads no replies.
It would break any client matching acknowledgements to requests by id.

Two notes on the probes, because both cost a round trip. The first version of
`pixel_format_probe.py` sent `q=2` and read nothing, so it could not tell a
refusal from an acceptance that drew nothing — the exact distinction it
existed to make. And **the control host is not optional**: four blanks with no
Ghostty run indicts the probe, not the terminal.

### 2.3 What they do when you send one — and the headline finding

Each payload was printed between two brackets on a cleared row and the cursor
asked where it had landed, against the brackets alone. Columns are the delta
from the row's start.

| Host | Sixel (25 B) | iTerm2 OSC 1337 (161 B) | Kitty APC (123 B) |
|---|---|---|---|
| Apple Terminal | **Δcol +21 — PRINTED** | Δ0 — swallowed | **Δrow +1, Δcol +39 — PRINTED** |
| iTerm2 | Δ0 | *(DSR timed out at 1 s — see §7)* | *(same)* |
| Ghostty | Δ0 | Δ0 | Δcol +2 — drew a 2-cell image |
| Warp | Δ0 | Δcol +2 — drew it | Δcol +2 — drew it |
| tmux | **Δrow +1 — drew it** | Δ0 | Δ0 |

> ### Apple Terminal parses OSC and does **not** parse DCS or APC — measured
>
> This is the finding that most changes what is safe to build, and it
> contradicts the natural assumption. All three protocols ride
> string-terminated escape families, so it is tempting to reason that any
> terminal with an escape parser will consume them whole and ignore what it
> does not implement — which is exactly what all four hosts do with OSC 8
> hyperlinks (see `Terminal compatibility survey.md`, "OSC 8 hyperlinks").
>
> Apple Terminal does that for **OSC** and nothing else. Given `ESC P` it
> consumes the `P` as though it were a two-byte escape and **prints the rest of
> the payload as text**: 21 visible cells out of a 25-byte Sixel, which is
> exactly `25 − ESC − P − ESC − \`. Given `ESC _` it prints 119 of 123 bytes,
> wrapping the row. A page-sized image would be tens of kilobytes of base64
> sprayed across the screen.
>
> So the safety question has three different answers for three protocols on the
> single most common macOS terminal, and the one that is safe there is the one
> whose coverage is worst. Sixel and Kitty must be gated on positive evidence
> and never sent speculatively. (The same parser weakness is already recorded
> elsewhere in this project: `probe_stamp.py` skips DECRQM on Apple Terminal
> because it prints that query's final byte.)

### 2.4 tmux is the mirror image

tmux advertises Sixel in DA1 and drew the band into its own grid; it answers
nothing for Kitty and swallowed both other payloads. So under tmux, Sixel is
the only one of the three that reaches the screen at all — and then only if the
attached client also has it, which tmux decides from its own `terminal-features`
table. Measured at 3.7c with one server per host, `sixel` is granted to
**iTerm2 alone** of the four (the same table, and the same asynchronous-detection
trap, as the hyperlink measurement in `Terminal compatibility survey.md`).

---

## 3. Coverage, which is the whole argument

### 3.1 The four hosts this project has measured

| Protocol | Native hosts that render it | Detected by |
|---|---|---|
| **Kitty** | Ghostty, iTerm2 — **2 of 4**; Warp answers the handshake and refuses the placeholder by name (§2.1) | handshake, per feature |
| Sixel | iTerm2; tmux, forwarding to iTerm2 | DA1 parameter |
| iTerm2 | iTerm2, Warp | nothing — a host table |

Within those four, Kitty covers as many hosts as the iTerm2 protocol — Ghostty
where the other has Warp — *and* is the only one with a per-feature handshake.
Sixel's only unique host is tmux, and tmux's Sixel is useful only when the outer
client also has it, which today means iTerm2, a host Kitty already covers.

**A second protocol therefore buys at most one more of these four** — Warp,
through the iTerm2 protocol, and only because it refuses the placeholder. It
buys a second encoder, a second placement model, a second lifetime model, a
second fallback path, and a second set of failure modes — and, on Apple
Terminal, a second way to spray base64 across somebody's screen.

That sentence used to end this section without the words "of these four", which
made a claim about four terminals read as a claim about the ecosystem. §3.2 is
the ecosystem, and it does not say the same thing.

### 3.2 The ecosystem — surveyed 2026-09-05

Not measured here. Every row rests on the project's own documentation,
changelog, issue tracker or source, read on 2026-09-05; where a row rests on
something weaker it is marked ⚑ and the weakness is named in §3.3. **Y** yes,
**N** no, **F** only behind a build flag, patch or non-default setting, **P**
partial, **?** unknown.

| Terminal | Sixel | iTerm2 `File=` | Kitty APC | U+10EEEE | Evidence |
|---|---|---|---|---|---|
| xterm | **F** | N | N | N | compiled in by default since patch #359 (2020-08-17), and gated shut at runtime — see §3.3. The changelog also says it *ignores* APC |
| Apple Terminal ⚑ | N | N | N | N | absence of evidence only — see §3.3 |
| iTerm2 | **Y** | **Y** | **Y** | **Y** | `iTermImage+Sixel.m`; its own docs; commit 4fe5b21 (2024-08-21) adds `createUnicodePlaceholder` and `0x10EEEE` |
| kitty | **N** | N | **Y** | **Y** | zero "sixel" hits in the whole changelog; placeholders `versionadded 0.28.0` (2023-04-15) |
| Ghostty | **N** | **N** | **Y** | **Y** | `osc/parsers/iterm2.zig` lists `File=` in the *unimplemented* branch; `kitty_virtual_placeholder: u21 = 0x10EEEE` |
| WezTerm | **Y** | **Y** | **Y** | **N** | kitty images default-on since 20210814, animation absent; placeholders are PR #7924, still open |
| foot | **Y** | **N** | **N** | N | README (1.2.0+); the kitty/iTerm2 issue #481 has been open since 2021-05-06 |
| Contour ⚑ | **Y** | **Y** | **Y** | **N** | master's source has all three parsers; no `10EEEE` anywhere in `src` |
| mintty | **Y** | **Y** | N | N | iTerm2 images in 3.1.0 (2019-11-23); kitty appears only for underline colours |
| mlterm | **Y** | **Y** | N | N | sixel unconditional in `configure.in`; `SUPPORT_ITERM2_OSC1337` default-on since 2016-02-28; no kitty in 24k lines of ChangeLog |
| Alacritty | N | N | N | N | none of the three anywhere; sixel rejected by the maintainers |
| VTE (gnome-terminal, Tilix, Terminator, Ptyxis, Xfce, guake) | **F** | N | N | N | `meson_options.txt`: `option('sixel', value:false)` — a build option, off by default |
| Black Box | **F** | N | N | N | needs a sixel-enabled VTE; on in the Flatpak builds only |
| Konsole | **Y** | **Y** | **Y** | **N** | `Vt102Emulation.cpp` has all three; a full-tree grep for `10EEEE` returns nothing (26.08.0) |
| Windows Terminal | **Y** | **N** | N | N | `SixelParser.cpp`, shipped in 1.22; `DoITerm2Action` handles marks only |
| ConEmu | N | N | N | N | issue #807 open since 2016; has its own non-standard image sequences |
| Rio | **Y** | **Y** | **Y** | **Y** | `place_virtual_graphic` (`a=p,U=1`) with tests, plus sixel and `File=` (v0.5.27) |
| Warp ⚑ | **N** | **Y** | **Y** | **N** | closed source; kitty images in the 2025-03-26 changelog; placeholders are issue #6210, open |
| Hyper ⚑ | **F** | **F** | N | N | pins `xterm-addon-image`, loaded only when `imageSupport` is set |
| Terminology | **N** | N | N | N | its XTSMGRAPHICS handler is a `DBG(… TODO)` stub; uses its own OSC media protocol |
| DomTerm | **Y** | **N** | N | N | `sixel-decode.js`; `case 1337:` is an empty `break` |
| Yaft | **Y** | N | N | N | README: "sixel (experimental)" |
| Zellij | **Y** | N | **Y** | **N** | sixel 0.31.0; kitty graphics 0.45.0 (2026-08-20); no `10EEEE` in the tree |
| tmux | **F** | N | N | N | `--enable-sixel`, off by default; no kitty of its own — placeholders pass through |
| GNU screen | N | N | N | N | nothing in the ChangeLog |
| MobaXterm | N | N | N | N | nothing through 26.4 (2026-06-11) |
| PuTTY | N | N | N | N | nothing in `changes.html` |
| SecureCRT | N | N | N | N | nothing through 9.7.3 (2026-07-01) |
| Tabby ⚑ | **Y** | **Y** | **N** | N | pins `@xterm/addon-image` at a version predating its kitty support; default state unverified |
| Wave Terminal ⚑ | N | N | N | N | inferred from a missing dependency; its image features are the file previewer |
| xterm.js + `addon-image` | **Y** | **Y** | **P** | **N** | 0.10.0-beta.301 says "partially Kitty"; placeholders are issue #5711, open. §"xterm.js" of `Terminal compatibility survey.md` records what it did here |
| VS Code terminal | **F** | **F** | N | N | `terminal.integrated.enableImages`, **off by default** |
| st + patch | **F** | N | **F** | **F** | the st-graphics patch ships placeholders, and builds classic placements on top of them; sixel is a different patch |
| Eat (Emacs) ⚑ | **Y** | N | N | N | one README phrase |
| Zed | N | N | N | N | issue #20860 closed *not planned* (2024-11-19) |
| JetBrains terminals | N | N | N | N | IJPL-196803 unresolved |
| wayst ⚑ | **Y** | N | **Y** | **?** | one README line; placeholders not mentioned |
| AbsoluteTelnet, Mobile SSH ⚑ | ? | ? | **Y** | **?** | listed only by kitty's own documentation |

**The counts, and the one that matters:**

| | |
|---|---|
| Sixel or iTerm2 images and **no** Kitty at all | **14** — 7 of them on by default, 6 behind a flag, patch or terminal-ID setting, 1 unverified |
| Kitty APC graphics | **14** — 12 read from source or project docs, 2 resting only on kitty's list |
| …of which **Unicode placeholders**, which is all TUI emits | **5** — kitty, iTerm2, Ghostty, Rio, patched st |
| …of which explicitly **not** placeholders | **6** — WezTerm, Contour, Konsole, Warp, Zellij, xterm.js |
| …unknown | 3 — wayst, AbsoluteTelnet, Mobile SSH |
| Placeholder hosts that *also* speak Sixel or iTerm2 | 2 — iTerm2 and Rio |

(2026-11-01: §15 builds the second placement model. Warp is measured to draw by
it; the rest of the six are unmeasured.)

So the ecosystem does not say what §3.1 says. **TUI's pictures reach five
terminals**, and the largest single group of hosts it misses is not the Sixel
crowd at all: it is the **six that implement the Kitty protocol and not the
placeholder**. What that group needs is not a second protocol — it is a second
*placement model* for the protocol already built. §12.

### 3.3 Where this survey is weakest

Carried rather than smoothed over, because a coverage table is the kind of
document people quote:

- **xterm's Sixel is compiled in and switched off**, which is a trap worth more
  than a footnote because every community table this survey started from says
  "yes". Read from xterm 411's own `ptyx.h`: `optSixelGraphics(screen)` is true
  only when `GraphicsTermId(screen)` is 240, 241, 330, 340 or 382. That macro
  reads `decGraphicsID`, whose default `"420"` `charproc.c` maps to 0, and then
  falls back to `decTerminalID`, which also defaults to 420. So a stock xterm
  answers no to DA1 parameter `4` and draws nothing until it is started as
  `xterm -ti vt340` or given `decGraphicsID`. Detection is not affected — the
  DA1 answer is honest either way — but the coverage count is, and the row is
  `F`, not `Y`.
- **Apple Terminal** is an all-`N` row resting on absence of evidence.
  `terminfo.dev` actively claims it supports Kitty graphics *and* placeholders,
  which contradicts everything else here and which §2 measured the other way —
  Apple Terminal has no APC parser and prints the payload. Read as a probe
  artefact, and a reason not to use that table as a source: it also marks
  WezTerm as having no Kitty support, which its changelog contradicts.
- **Contour**'s three yeses come from reading master. Its own README advertises
  only Sixel, so which *released* version shipped the other two is unknown.
- **Warp** is closed source: changelog and issue tracker only.
- **Tabby, Hyper, Wave Terminal** are inferred from `package.json` plus at most
  one call site, not from product documentation.
- **wayst, AbsoluteTelnet, Mobile SSH, Eat** each rest on a single line.
- **mlterm's Sixel default** is inferred from the option having disappeared and
  the code being unconditional, not from a statement.

---

## 4. Why placements, and not pixels at the cursor

TUI renders into `FrameBuffer`: rows of styled strings, measured in cells.
Everything the framework does downstream is defined on that unit — `clamped`
clips it, `composited(with:at:)` overlays it, `ScrollView` windows it,
`FrameDiffWriter` diffs it cell by cell and rewrites only the runs that differ.
An image drawn at the cursor is none of those things: it is pixels at a screen
position the grid knows nothing about. It does not scroll, it is not clipped by
the container that clips its cells, a modal composited over it does not cover
it, and the diff writer cannot tell whether it is still there.

Kitty's **Unicode placeholders** dissolve that problem rather than working
around it. The image is transmitted once with an id; a *virtual* placement
(`a=p,U=1,i=<id>,c=<cols>,r=<rows>`) declares its size in cells; and it is then
drawn by writing **ordinary cells** containing U+10EEEE, with the image id in
the cell's foreground colour and the row/column of the image encoded in
combining diacritics. The terminal composites the image over exactly those
cells.

An image placed that way is, to every part of TUI:

- **C cells wide and R rows tall** — so `strippedLength`, `clamped`, and every
  layout container already handle it;
- **text** — so it survives compositing, padding, alignment and the row diff
  with no new `FrameBuffer` payload, and none of the ~30 container placements in
  `ContainerPayloadAudit` needs to learn anything;
- **scrolled and clipped by whatever scrolls and clips its cells**, because they
  are its cells.

This is the single fact that makes the feature affordable. Without it, image
support means a fourth buffer payload (beside overlays, hit regions and animated
runs), propagation through every container, and a diff writer that reasons about
pixels — and `container-payload-audit` is the record of how expensive one more
payload is to keep correct.

### 4.1 Three concrete hazards in *this* codebase

Derived from what is already measured and shipped here, not from the protocol
spec:

1. **The placeholder is Plane-16 PUA, and this framework compensates that whole
   plane.** `TerminalQuirks.planeSixteenPUA` records that every measured host
   paints a Plane-16 codepoint two cells wide and advances one — it is how SF
   Symbols behave — so the walks emit `ECH` + glyph + `CUF` for them. U+10EEEE
   is not a glyph; the terminal intercepts it and advances one. Left in the
   general rule, every placeholder cell would be erased and CUF'd and the
   placement would shear. The character must be exempted **by codepoint**, and
   the exemption must be tested, because the failure looks like an image drawn
   one cell to the right rather than like a bug.
2. **A placeholder cell is a multi-scalar cluster, so the row declines the span
   diff.** `ANSIRowCells(decomposing:)` bails on any character that is not a
   standalone cluster scalar, and diacritics are exactly that. Rows carrying an
   image will be rewritten whole whenever they change. That is correct and
   affordable — an image's rows rarely change — but it should be a decision with
   the reasoning attached, exactly as the OSC 8 bail-out now is.
   **Revisited 2026-12-21:** pictures sent in tiles (`Pictures sent as tiles.md`)
   made a game board's rows change every frame, and rewriting them whole was
   nine bytes in ten of what fun's Flower Defence sent Ghostty. A cell with all
   three marks names its image, row and column, so it is right wherever a span
   lands: the decomposer now takes the placeholder and exactly three marks as
   one cell and diffs them; any other count of marks still declines the row.
3. **The image id lives in the foreground colour**, so the SGR netting must not
   treat it as decoration. `paintsBlankCellsIdentically` deliberately ignores a
   foreground on a blank cell; a placeholder is not blank, so today's rule is
   safe — but it is safe by accident, and a future widening of that
   optimisation would silently drop images.

### 4.2 What else the integration needs

- **Cell pixel geometry** — already solved. `environment.imageCellAspect` is
  plumbed through `_ImageCore`, measured by `cell_aspect_probe.py` from
  `TIOCGWINSZ`, or `CSI 14t` over `CSI 18t` (pixels over cells — what `cell_aspect_probe.py` asks). Sizing an image to C×R cells needs the same
  numbers.
- **Encoding** — `ImageLoader` already produces `RGBAImage`, which is Kitty's
  `f=32` format verbatim. No re-encode; optionally `o=z` (zlib) to cut the wire
  cost, which is the standard library's `compress` away.
  **Superseded 2026-09-02:** neither `o=z` nor `f=100` is being adopted, and
  the aside above understates `o=z` — it needs a deflate encoder this package
  will not carry. The investigation, the measured crossover for passing PNG
  bytes through untouched, and what would reopen it are in
  `Documentation/Images and terminal graphics/Compressed image transfer.md`.
  **Revised 2026-09-04:** `o=z` IS adopted, through the host's own `libz`
  borrowed at runtime (`SystemZlib`) and gated on a second handshake
  question; `f=100` is not. See §10 and the top of that document.
- **Lifetime** — images must be deleted by id when their view goes away, or the
  terminal's image store fills. This is the one genuinely new resource TUI
  would own, and it wants the same discipline `LifecycleManager` already applies
  to view tokens.
- **Fallback** — unchanged. Half blocks remain the renderer for every host
  without a placement, which today is Apple Terminal, Warp, tmux and every
  terminal nobody has measured. The graphics path is an enhancement over a
  complete picture, never a prerequisite for one.

---

## 5. Beyond `Image` — what these protocols can and cannot do for the framework

The user's question was whether graphics could solve problems elsewhere: layer
composition, high-fidelity gradients, and so on. One boundary settles most of
it, and it is worth stating once:

> **TUI cannot draw text into an image, because it does not have the
> terminal's font.** Everything that would require rasterising the app's own
> text — a blur, a drop shadow under a label, real anti-aliasing, sub-pixel
> placement, an opacity fade of mixed content — is out of reach whatever the
> protocol. The framework composes *cells* and hands them to something else to
> draw.

With that fixed, each idea sorts cleanly:

| Idea | Verdict | Why |
|---|---|---|
| **High-fidelity `Image`** | **the reason to do this** | ~50× the pixels. A 120×40 terminal is 120×80 half-block "pixels" and roughly 840×600 real ones. No palette quantisation, no contrast floor, no cursor-advance compensation. |
| **Charts, sparklines, plots** | **yes, later** | A plot's interior is pure geometry with no text in it; axis labels stay cells. This is the second-best fit after `Image` and needs nothing new beyond a drawing surface. |
| **Gradients / images behind text** | **interesting, conditional** | Kitty places images below text with a negative `z`, so a true-colour gradient could sit behind ordinary styled cells. The condition is real: the text cells must state **no background**, or the background paints over the image. TUI paints backgrounds nearly everywhere, so this is a change to how backgrounds are emitted, not a drawing feature. And gradients already render well at truecolor — the gain is smooth diagonals and sub-cell vertical steps, not colour fidelity. |
| **Layer composition / `.opacity`** | **no** | TUI blends colours in software because the terminal has no alpha for text. The content being faded is text, and see the boundary above. A protocol that composites images with cells does not help composite cells with cells. |
| **Rounded corners, borders, shadows** | **no, for chrome around text** | Same boundary. Feasible only for ornament that contains no text, which is not what a border is for. |
| **Icons / SF Symbols** | **marginal** | They already render from the font where the font has them, at zero bytes. An image version would work on more hosts at the cost of transmitting bitmaps and matching the font's metrics. |
| **Animation / video** | **defer** | Kitty can drive animation frames itself, which would let a spinner run with no app-side clock at all — attractive against the idle-render work in `Full performance profile of Stress and the Example (2026-08).md`, and far too narrow a win to lead with. An animated `Image` (2026-11-01) goes this way by default: each frame is an ordinary picture under an id of its own, kept in the terminal up to a budget, and a tick rewrites the cells to name the next, so about 12 bytes a cell per tick by placeholders and one placement a block by classic ones, on every host that draws a still. `TUI_GRAPHICS_PLAYBACK=1` (2026-11-02) hands the frames to the terminal after one pass: 0 bytes and no wake a tick, against 7,243 at 40 x 16 cells (`TerminalPlayedImageTests`, `TerminalImageStore+Playback.swift`). Off by default until someone sees it draw. Who takes the commands: the survey, "Kitty graphics animation". |

---

## 6. Recommendation

**The answer as of 2026-11-02: reverse "do not ship Sixel", and keep "do not ship
the iTerm2 protocol".** Sixel is the last path before glyphs, for a host that says
`4` in DA1 and has no Kitty at all, and a host with any Kitty placement never takes
it. The owner chose option b of §6.7. The probe passed on iTerm2, the one host here
that speaks it, and it is built: §16 has what was measured and how it differs from
what this section planned.

§6.1 is the recommendation of 2026-09 as it stood, kept because later sections
argue with it. §6.2 onward is the revisit. Evidence there is marked **[measured]**,
**[read]** (source or a project's own page, not run) or **[inferred]**.

### 6.1 The recommendation of 2026-09, now built apart from its line on Sixel

**Build, in this order:**

1. **Detection by handshake.** Send Kitty's `a=q` query, then a *virtual
   placement* probe, at startup alongside the existing identity queries — and
   believe only the answers. Do not add a host table for this. The Warp result
   is the argument: a host that answers `OK` to the protocol query and refuses
   the placement query would be recorded as "supports Kitty" by any table
   somebody wrote from a feature list.
2. **`Image` through Unicode placeholders**, behind that detection, with half
   blocks as the fallback. Handle §4.1's three hazards explicitly and test
   each: the PUA exemption by codepoint, the span-diff decline as a stated
   decision, the id-in-foreground as a pinned invariant.

   > **Corrected while building it.** This item originally read "with half
   > blocks as the fallback *and the default*". That was the wrong call, and
   > the reason is the detection in item 1: a capability that is asked for and
   > positively answered cannot be wrong about a host, so "on where detected"
   > costs nothing it does not buy. Off by default would mean a feature nobody
   > finds behind a modifier nobody knows to write. Shipped as
   > `\.terminalGraphics`, defaulting `true`, ANDed with the handshake's
   > answer — the same shape `\.terminalHyperlinks` already had, and the same
   > reasoning.
3. **Image lifetime** — delete by id when a view goes away; one owner, tested
   the way the render caches are.

**Do not build:**

- **Sixel.** One unique host (tmux, useful only into iTerm2, which Kitty already
  covers), no alpha, no retained images, no placements — and it *prints* on
  Apple Terminal. Its one virtue is that DA1 detection is trivial and reliable.
  Reconsider only if Ghostty ships it *and* Kitty placements have not spread,
  which is the opposite of the current direction.
- **The iTerm2 protocol.** It covers iTerm2 and Warp; Kitty covers both, plus
  Ghostty. It has no capability query at all, so support could only ever be a
  host table. Its single advantage is that it is safe on Apple Terminal — which
  matters only if you emit without detecting, and detection is the first item
  above.

**Defer, with the trigger written down:** images behind text (§5) — revisit when
something in the framework genuinely wants a picture *under* type, and expect
the work to be in how backgrounds are emitted rather than in the protocol.

**The through-line:** every one of these decisions is the same one. Prefer the
mechanism that lets an image be a *cell*, because the framework's entire
architecture is defined on cells, and prefer the protocol that will *tell you*
what it supports, because every other terminal capability in this project has
had to be measured host by host and re-measured on every release.

### 6.2 What changed since 2026-09

- **Classic placements landed (§15).** Pictures now reach the six hosts that
  speak Kitty without placeholders, so the group §3.2 called the largest miss is
  no longer missed. What is left on glyphs is a different group, and every member
  of it that can draw at all speaks Sixel (§6.3).
- **The writer work exists.** §11.7 priced Sixel at "an encoder per protocol, a
  damage model with three invalidation paths, an erase-then-draw ordering rule, a
  per-host last-row measurement, a host table … and repairs". Since then §13 and
  §15 built the substitution at the writer (`extractingPlaceholders`), the blocks
  (`PicturePlacementLayer`), repair of a block across a written row
  (`rowsWrittenInLastDiff`), no band moves while a run is on screen
  (`marksOnScreen`), and invalidation on resize and resume **[read]**. What remains
  is §6.6.
- **Windows became a goal.** Windows Terminal draws Sixel and no Kitty (§6.5).
  §6.1 weighed Sixel against four macOS and Linux hosts, and the old line "one
  unique host" was true only of those four.

What did not change: §4's reasoning, and every limit in §6.4. They are now costs
to pay for hosts that have nothing better, not reasons to refuse.

### 6.3 Who draws what now

From §3.2, read from each project on 2026-09-05 and not surveyed again, apart from
Windows Terminal (§6.5). "Measured" is on this machine.

| Path | Hosts | Evidence that pixels appear |
|---|---|---|
| Placeholders | kitty, iTerm2, Ghostty, Rio, patched st | Ghostty and iTerm2 **[measured]**; others **[read]** |
| Classic placements (§15) | Warp, WezTerm, Konsole, Contour, Zellij; xterm.js only with a Kitty-capable image addon | Warp **[measured]**, whole pictures only; Konsole and WezTerm **[read]** in source; the rest **[read]** from changelogs, decided at run time by the handshake |
| **Glyphs now; Sixel would draw, on by default** | **Windows Terminal, foot, mintty, mlterm, DomTerm, Yaft, Eat**; Tabby unverified | **[read]**, none run here |
| **Glyphs now; Sixel behind a switch** | xterm (`-ti vt340`), VTE and GNOME Terminal (build flag), Black Box, Hyper, VS Code (setting), tmux (build flag) | **[read]**; tmux's DA1 **[measured]** |
| Glyphs, and no protocol to reach them by | Apple Terminal, Alacritty, ConEmu, Terminology, GNU screen, MobaXterm, PuTTY, SecureCRT, Wave, Zed, JetBrains | **[read]**; Apple Terminal **[measured]** |

Two things follow.

**The iTerm2 protocol reaches no one Sixel does not.** Five of those fourteen have
`File=` (mintty, mlterm, Tabby, Hyper, VS Code), and all five have Sixel too. It was
once a way to crop on Warp, which ignores Kitty's source rectangle, and Warp is now
sent cropped copies in the Kitty protocol instead (§15).

**The last group stays on glyphs for good.** Nothing here helps Apple Terminal or
Alacritty. Half blocks remain the universal path.

One side benefit: TUI's browser demo. The released `@xterm/addon-image` decodes
Sixel and not Kitty (survey, measured 2026-09-05), so Sixel is also a way to show
pictures in a browser with no change to the addon **[inferred]**.

### 6.4 What Sixel cannot do, and what each limit costs TUI

| Limit | What it means here | The answer | State |
|---|---|---|---|
| **No alpha.** A register is opaque; P2=1 only leaves unset pixels alone, which is one bit of alpha | A translucent picture cannot blend with what is under it | Flatten at encode time over the cells' stated background. A fade or frost is already a copy of the picture (§14.3, §14.4), so it follows the same path. On the terminal's own default field the colour comes from OSC 11, and where that is unknown a pixel is either on or off | **[inferred]** |
| **Nothing retained** | The terminal keeps no copy, so TUI must. Today `DerivedImages.remember` keeps a small copy, and the full pixels only up to a limit | Keep each on-screen picture's pixels: about 0.5 MB RGB at 49×17 cells on a 10×20 cell, 1.4 MB on Retina. New memory, but only on these hosts | **[read]** the store; arithmetic |
| **Every repair is pixels** | See the table below | A byte budget a frame; over it, a block stays blank until it settles, as a partial picture on Warp already does (§15) | **[measured]** bytes; policy **[inferred]** |
| **No placements**: no delete, no replace, no z, no crop on the wire | A picture that goes away must be overwritten. Under §15 its cells are spaces before and after, so the diff sees nothing to write | The layer writes those cells itself. Crops are free: the encoder takes a rectangle. No hairlines, no pictures under text | Whether a written space erases Sixel pixels was **the one answer that could kill this**: on iTerm2 3.7.6 it does, cell by cell **[measured, §16]**. Elsewhere it is unmeasured, and a host that does not erase needs a repaint of what was under it, which nothing holds |
| **No cursor policy** | The cursor after an image is the host's choice, and on the last row it can scroll the screen. DECSDM's sense has varied between hosts (§11.4) | Decline a block that reaches the last row, or set DECSDM where a record says which way it goes. The cursor itself does no harm: every span has its own `CUP` (§11.2) | **unmeasured** except by reading Windows Terminal (§6.5) |
| **Sized in pixels** | The picture must be resampled to the cell's true pixels. There is no `c`,`r` to fit a box | `cellPixelSize()` where `TIOCGWINSZ` answers. A font change re-sends everything. Windows has no such ioctl (§6.5) | **[read]** |
| **Palette** | 256 registers or so, per host, read by XTSMGRAPHICS | `ASCIIPalette+Adaptive`'s median cut, with the seam §11.4 names | **[read]**, unbuilt |
| **Not chunked** | One DCS, and it draws, so it belongs inside the frame's hold. Transmissions go before the hold today because they can outlast it (`RenderLoop`) | Measure whether a hold survives half a megabyte. If not, Sixel goes after the hold | **unmeasured** |
| **It prints where it isn't known** | Apple Terminal: a 25-byte DCS printed 21 cells **[measured, §2.3]** | Only send on DA1 `4`. Apple Terminal, Ghostty, Warp and GNOME Terminal do not say it **[measured]** | Solved by detection |
| **DA1 can be true and useless** | tmux says `4` for itself **[measured]**, and a client without Sixel would get blank cells where glyphs were **[inferred]** | Keep glyphs under tmux unless `TUI_GRAPHICS=sixel`. A table of one, as `classicPlacementsCrop` is | **[inferred]** |

**What the pixels cost.** **[measured]** 2026-11-02, by a throwaway encoder written
for this section and not kept: the Example's `demo-image.jpg` resampled to 49×17
cells, 256 colours by median cut in RGB, per band and per colour with `!n` run
length. Low figure with no dither, high with a 4×4 ordered dither. Error diffusion
would be higher, TUI's OKLab palette is untried, and encoding time is unmeasured.

| | 10×20 cell (Windows Terminal) | 16×34 cell (Retina) | Kitty, same picture |
|---|---|---|---|
| The whole picture | 238–327 KB | 539–792 KB | 1.8 MB uncompressed, once (§8.6) |
| A cell of it, in a whole picture | 286–393 B | 647–950 B | 2,170 B once |
| Repairing one row of cells, 49 wide | 22–28 KB | 44–59 KB | about 60 B a block (§15), 568 B by placeholders |
| Repairing one cell alone | 1.3–1.4 KB | 2.5–2.7 KB | 12 B by placeholders |

So §11.5's 2,170 bytes a cell was too high for Sixel, by two to three times on the
same Retina cell: a palette and run lengths beat raw RGB. Repair stays 40 to 230
times the cost of placeholders, and hundreds of times a classic placement, and
the case to fear is motion: a picture scrolling in a list is a whole picture a frame, 7 to 24 MB a
second at 30 frames. That is why the budget is in the list above. Over ssh, it is
the difference between usable and not **[inferred]**.

### 6.5 What Windows Terminal offers

Read 2026-11-02 from `microsoft/terminal`'s main branch and issue tracker, through
summaries of the pages rather than line by line, and **not run**: there is no
Windows machine here.

| | |
|---|---|
| **Sixel** | Yes, since 1.22 (§3.2). `SixelParser` lives in the shared adapter, so conhost has the same code |
| **iTerm2 images** | No: `DoITerm2Action` handles marks only (§3.2) |
| **Kitty graphics** | No. Issue #8389 is open, and was locked on 2026-08-31; a maintainer wrote on 2026-08-01 that the team is experimenting with it |
| **Cell size for Sixel** | A fixed 10×20 at conformance level 2 and up (`CellSizeForLevel`), not the font's. So one picture should have the same pixels at any font size, and TUI should need no pixel query there, only a table of one **[inferred]** |
| **Colours** | The parser's full `MAX_COLORS` above level 3, 16 at level 3 and 4 at levels 1 and 2 |
| **Transparency** | P2's transparent select is honoured, and undrawn pixels leave what is under them |
| **Storage** | Per row, as `ImageSlice` on the text buffer's rows, so a picture scrolls with its row. `EraseCells` and `EraseBlock` exist; whether writing text calls them is not established by what was read |
| **Cursor** | Without DECSDM, on the row the image's last band ends and the same column, scrolling if it must. With DECSDM set, the image is clamped at the bottom and the cursor stays |
| **Limits** | No overall size cap. Width and height stop at the margins |

Two consequences. **It is the cheapest Sixel host to size for**, because of the
fixed cell, and **the last-row hazard has a documented answer there**, though not
one to trust from reading alone.

And one risk. If Windows Terminal ships Kitty graphics, Sixel's largest argument
goes, and what remains is foot, mintty and the rest. Check #8389 before starting.

Windows does not block this and cannot prove it. The encoder is pure and belongs in
`TUICore` beside `KittyGraphics`, which builds on Windows today. The layer is in
`TUIApp`, which does not, and iTerm2 draws Sixel here, so all of it can be built
and run on this Mac under `TUI_GRAPHICS=sixel`. What cannot be known until someone
runs it is whether Windows Terminal or foot agree with iTerm2.

### 6.6 The work, if the answer is yes

About ten commits, and about two weeks of one lane **[inferred]**; the earlier
estimate in the SwiftTUI comparison was two to three weeks. Each step comes with
tests, and step 1 can stop the rest.

1. **`sixel_probe.py`**, with a card and records: does a written space, `ECH` or
   `ESC[2K` erase pixels; the last row with and without DECSDM; P2=1 over a
   painted field; one image's registers against the next; half a megabyte inside
   `?2026`. On iTerm2, and on the demo's xterm.js. Half a day. Survey updated.
2. **`SixelEncoder` in `TUICore`:** pure, about 300 lines (SwiftTUI's is 275
   **[read]**), bands, passes per colour, run lengths, a rectangle to crop to.
3. **The palette seam of §11.4:** the centres from before the re-fit to the
   terminal's colour depth.
4. **Detection:** read `4` from the DA1 that `TerminalIdentityQuery` already sends,
   XTSMGRAPHICS for the registers, `TUI_GRAPHICS=sixel`, tmux's table of one. The
   order is placeholders, classic placements, Sixel, glyphs.
5. **The store keeps the pixels** on these hosts, and sends no `a=t`.
6. **`SixelLayer`:** blocks shared with `PicturePlacementLayer`, whose lifetimes
   differ. It erases what has gone, and emits what is new or changed.
7. **The writer reports written spans, not only rows.** §15 re-places a block
   across any written row at 60 bytes; at 22 KB that would make a spinner beside a
   picture ruinous. A repair must need an overlap.
8. **Flattening** for alpha, fade, frost and veil.
9. **The last row and the byte budget.**
10. **Documents:** a section here, the survey, DocC, CHANGELOG.

**Left out on purpose:** hairlines, pictures under text and gradients as pixels,
all of which keep their glyph forms. Animated images stay at their glyphs too.

**What it costs an app that doesn't use it:** one more arm in a choice already made
at startup, and no new work on the Kitty paths. It should be invisible, and the
usual A/B would say so. Binary size is an encoder and a layer **[inferred]**.

**What will still look worse than Kitty:** dithering at 256 colours, and any picture
under motion.

### 6.7 The question for the owner

**SIXEL: which of these?** Answered 2026-11-02: **b**. Kept for the prices.

| | What happens | Cost | What you get |
|---|---|---|---|
| **a (recommended)** | Run the probe now. Build when the `TUIApp` Windows port starts, after checking #8389 | Half a day now; about two weeks later | The one fatal unknown answered, a firm price, and nothing to maintain until something needs it. foot and mintty users stay on glyphs meanwhile |
| **b** | Run the probe, and if it passes, build now | About two weeks of one lane now, and a third picture path to keep working from then on, tested here only on iTerm2 | Pictures on foot, mintty, mlterm, DomTerm, Yaft and Eat straight away, and on those behind a switch once it is on; Windows Terminal is ready the day `TUIApp` builds there |
| **c** | Keep "do not ship" | Nothing now; Windows Terminal stays on glyphs unless it ships Kitty | No third path. Half blocks would draw there |


---

## 7. What is not measured, and should be

- **iTerm2's virtual placements — measured 2026-09-03, §2.2.** They draw, once
  every cell carries the third (image-id) mark; the two earlier walls — `open
  -a iTerm <file>` doing nothing, AppleScript refused at the object model with
  `-1743` — were got round by running the probes from inside an iTerm2 window.
  What is still not captured for iTerm2 is the cursor advance over a
  placeholder row: the probe's report was never quoted, so
  `Terminal compatibility survey.md`'s advance table omits the host.
- **iTerm2's cursor behaviour after an image.** Its DSR went unanswered inside
  one second after both image payloads. The probe now waits four (`IMAGE_TIMEOUT`),
  but the number has not been re-taken. A terminal that takes measurable time to
  decode an image is a scheduling fact worth knowing before images go on a render
  path.
- **Whether anything actually appeared.** Every table above is escape-sequence
  evidence. The probe prints a card of one small square per protocol for a human
  to look at, and the `rendered` field of each record is filled in by hand:
  Ghostty's says a person confirmed the picture, three say why none can appear
  (Apple Terminal and tmux have no APC parser; Warp refuses by name), and four
  still read `unmeasured`. Filling those in is the difference between "the
  terminal consumed the bytes" and "the picture is there".
- **Sixel under tmux, end to end.** tmux drew the band into its grid; whether it
  reaches an attached iTerm2 client, and how it survives a pane resize, was not
  followed through — it only matters if Sixel is ever built, which is not the
  recommendation.
- **Placement under a modal.** The claim that placeholder cells are clipped and
  covered like any other cells follows from what they are, and has not been
  demonstrated with a real overlay over a real image.

---

## 8. What shipped, and what it measured

Built on the `kitty-graphics` branch, in the order §6 recommends. The
measurements that decided each piece are in `Terminal compatibility survey.md` under
"The image placeholder advances ONE cell"; the raw records are
`Tools/TerminalProbes/data/*-placement.json`.

### 8.1 The hazards, and what each turned out to be

| §4.1 hazard | Verdict | What was done |
|---|---|---|
| Plane-16 PUA compensation catches U+10EEEE | **real, and worse than stated** — the width table claimed 2 cells AND five host advance models claimed an under-advance | Exempted by codepoint through one predicate every Plane-16 test in the module now goes through. Measured: the placeholder advances **one column on all three hosts that answered**, the two that do not implement the protocol included. |
| A placeholder row declines the cell-span diff | **real, and now deliberate** (since 2026-12-21, only for a cell short of its three marks: a full cell is diffed whole, see §4.1) | The placeholder answers `false` to `isStandaloneClusterScalar`, so the decline does not depend on the encoder emitting diacritics. That in turn is why the **run-length elision is not used** despite working and saving a third of a row's bytes: a diffing writer writes runs after a cursor jump, and a cell that means "the one after the last one" is meaningless there. |
| The id in the foreground colour could be netted away | **not real, and still safe** | SGR collapsing merges *adjacent* escapes and nets them by value, so the foreground survives; and the depth downgrade happens at `Color`→ANSI time, not as a pass over emitted strings, so a 256-colour terminal cannot quantise an id. Pinned by a test that reads the id back out of every row. |

### 8.2 One thing the feature found that had nothing to do with it

The Kitty row/column diacritics are combining marks from a dozen scripts, and a
test that asserted "every mark is zero cells wide" failed on **214 of 297**.

`isWidthNeutralExtraScalar` named five blocks — the Latin diacriticals, the
selectors, the symbol marks — and Unicode has 354 ranges of them. Everything
else measured **one cell**: Hebrew points, Arabic vowels, Cyrillic, Devanagari,
Syriac, Thai, Tibetan, Ethiopic, Khmer, and the CJK tone and kana voicing marks
that sit *inside* the East-Asian-Wide ranges and were scored **two**. A line
carrying one measured wider than it painted, so every column after it landed
short — the same defect the bidi controls had, found the same way and fixed in
the same place. This is not an exotic script: it is any Hebrew or Arabic text
with points.

The fix is by Unicode general category (`Mn`/`Me` occupy no column, `Mc` does),
through a generated range table rather than the property itself — see §8.3.

### 8.3 The cost

Asking `Unicode.Scalar.Properties.generalCategory` on the width path is a
second standard-library lookup for every non-ASCII scalar the earlier fast paths
do not take, which in a terminal UI is every arrow, bullet, ellipsis, braille
cell and spinner frame. Measured with `Tools/Profiling/ab_bench.py`, 15 paired
reps, order randomised:

    scenario        old µs   new µs   change      95% CI      verdict
    table            518.5    526.6    +2.0%  +0.2% +2.9%     slower
    dashboard        171.2    174.9    +2.8%  +1.6% +3.4%     slower
    customlayout     402.9    411.7    +2.6%  +1.4% +3.3%     slower
    kitchensink      634.8    644.3    +1.0%  +0.3% +2.1%     slower

Four scenarios outside the interval is a real regression, so the property was
replaced by a binary search over `combiningMarkRanges` — generated from the
**Unicode Character Database** by `Tools/GenerateCombiningMarks/generate.swift`,
with a test that walks all 1,114,112 codepoints against the runtime's own
property. The table is an optimisation, so it is checked against the thing it
optimises rather than trusted — but not for equality: the runtime's Unicode
lags the published data (macOS 15 answers Unicode 16 where macOS 26 answers
17, under one Xcode), so the table follows the newest release and the test
holds it to the one relation that survives a version gap. Every mark the
runtime knows must be in the table, and anything the table adds must be a
codepoint the runtime has not assigned at all. A toolchain shipping a newer
Unicode than the table is caught rather than silently mis-measuring whatever
script gained a mark; a table newer than the toolchain is what it should be.

### 8.4 What it looks like, and the one thing that surprises

**The picture is made of cells, and at small sizes you can see it.** A virtual
placement declares its size in `c=` columns by `r=` rows, so an image always
occupies a whole number of them — which is exactly the property §4 is about.
Shrinking one far enough snaps it to 2 cells, then 1, and stops there: one cell
is the floor, because there is no half a placement. Between those steps the
cell box's proportions can differ visibly from the image's, a cell being
roughly twice as tall as it is wide.

The glyph renderer quantises identically and always has. The difference is that
a photograph makes it obvious and a field of `▄` does not.

### 8.4a Which settings still mean something

`Image`'s rendering controls split cleanly in two, and the split is not a
compromise — it is what the two halves always were.

| Setting | Real pixels | Why |
|---|---|---|
| `.imageColorMode` | **applies** | a quantisation of colour, and pixels have colour |
| `.imageToneCurve` | **applies** | says what a TONE becomes; nothing about characters |
| `.imageEdgeContrast` | **applies** | an unsharp mask on the picture itself |
| `.imagePosterization` | **applies** | N levels a channel, the last change to the picture before the colour mode reads it |
| `.imageDithering` | **applies** | diffuses the error of each quantisation above it — the posterization's and the colour mode's; at true colour with no posterization there is no error, and it changes nothing |
| `.imageInkThreshold` | **applies** in mono | a mono picture's pixels are ink or paper by it; in every other mode there is nothing for it to split |
| `.imageCharacterSet` | inert | there is no character to choose |
| `.imageShapeAware` | inert | chooses a character by its ink distribution |
| `.imageEdgeThreshold` | inert | draws directional line *glyphs* at edges |
| `.imageSupersampling` | inert | how many pixels feed one glyph's sample |

`ASCIIConverter.recoloured(_:width:height:)` is the applying half, and both
renderers go through it — so the two drawings of one picture agree about what
the picture is, rather than agreeing by coincidence. Two deliberate
differences from the glyph path:

- **The colour depth cap does not apply.** `ColorDepth` exists because SGR
  cannot express more than the terminal has; a transmitted image is not SGR, so
  a 256-colour terminal that draws images draws them in full colour. Asking for
  `.ansi256` still gets 256 — it is a look, and looks are honoured.
- **Local contrast is measured in pixels, not cells.** The glyph path uses a
  radius of one cell because a cell is its resolution and a finer lift would
  average straight back out before a character was chosen. Here the pixels
  survive.

The Example greys the inert half rather than hiding it: their absence would be
a puzzle, and their presence, greyed, is the answer. They are deliberately not
*snapped* to a default the way a genuinely dependent knob is — a charset while
pixels are being drawn is not a lie about the screen, it is simply unused, and
discarding it would lose the user's choice every time they compared the two
renderings.

### 8.5 The bug that shipped, and the test that would have caught it

The first version used **U+10EFFF**. The placeholder is **U+10EEEE**. Every
test passed, because every test compared the encoder against the encoder's own
constant; the DSR advance measurements were all still valid, because any
unassigned Plane-16 codepoint advances one column; and the four hosts agreed
with each other, because they agreed about a character none of them had ever
heard of. What a terminal showed was a grid of missing-glyph boxes, in the
near-black of the image id.

`KittyGraphicsDiacriticTests.matchesTheSpecificationsExample` is the test that
was missing: it transcribes kitty's own two-line `printf` for a 2x2 placeholder
of image id 42 and compares the encoder's cells against it. **A constant taken
from a specification has to be checked against that specification, spelled
out** — otherwise the tests only prove the code agrees with itself.

The same round found two more, both of which the codepoint bug was hiding:

- **`RGBAImage.scaledBilinear` was dropping the alpha channel.** It
  interpolated red, green and blue and then built its pixel with
  `RGBA(r:g:b:)`, whose alpha defaults to opaque. Nothing noticed while its
  only consumers read luminance to pick a glyph; a renderer that hands the
  pixels to the terminal notices at once, because the terminal is what
  composites them.
- **A terminal reply was being read as typing.** `ESC _ G i=7;OK ESC \`
  reached the input parser as Alt+underscore followed by the keystrokes
  `G i = 7 ; O K`, and `=` is the zoom-in shortcut on the image pages — so an
  acknowledgement moved a control nobody touched. The parser now swallows
  every string-terminated family (OSC, DCS, APC, PM, SOS); a reply is output
  the terminal volunteered, and this parser reads the keyboard.

### 8.6 What an image costs

| | Ghostty 1.3.1, 16×34-pixel cells |
|---|---|
| A full-screen image, 49×17 cells | 1.8 MB of base64, transmitted and acknowledged in **43 ms** |
| A 12×4-cell image | 104 KB, **2 ms** |
| One placeholder row, 12 cells | 139 bytes for id 42, of which 24 are the id's high-byte mark — §2.2. Pinned by `KittyGraphicsDiacriticTests.rowByteCost`. |

One-time per image and per size, not per frame: the image is *retained* by the
terminal under an id, and `TerminalImageStore` re-transmits only when the
picture or the cell box changes. **Never larger than the source**: the terminal
fits the image to the placement rectangle, so upscaling before transmission
buys nothing — and at zoom 2 on a 135x48 grid of Retina cells the unclamped
size is 56 MB of RGBA resampled up from a 1101x1080 photograph, which is what
"super slow to load" turned out to mean. An opaque picture is sent as `f=24`,
three bytes a pixel instead of four. It also deletes by id when the view goes away,
which is the one genuinely new resource TUI now owns — nothing in the
terminal will free it otherwise.

**A picture that changes is swapped, never blanked (2026-10-27).** A view that
moves on to a different picture — another photo after a navigation, or the
same one at the resolution a new box needs — gets it under a fresh id: the
new bytes travel ahead of the frame's synchronized-update hold, as every
transmission does, and the old image's delete is written inside the hold,
after the cells that stop naming it (`TerminalImageStore.takeDeletes()`). The
old picture stays on screen until the frame that replaces it is shown whole.
Until then the store deleted the old image first and sent the new one on the
same id, all ahead of the hold: the picture was blank for as long as the
bytes took to arrive — 2.5 s for a 720×550 photo while a split view's divider
was dragged, about 90 ms for a navigation's new photo — and then, as the
cells were unchanged (same id, same box), the new picture drew for a frame
in the old layout. Found filming the Navigation README clip; pinned by
`SynchronizedOutputTests` and `TerminalImageStoreTests`. An id whose delete
is still owed is not handed out again until it is written, and a `SIGQUIT`'s
farewell deletes those too.

**A picture is sent at the aspect its mode asks for, so its box rounding to
whole cells never distorts it (2026-10-28, the owner's PICTURE-ASPECT).** A
picture's cell box is whole cells, so its aspect is the picture's only to
within a cell, and it moves at nearly every step of a resize. Pixels sent at
the box's aspect fill it, which stretched the picture a little, differently at
every size; pixels kept from an earlier box were letterboxed by the terminal,
which fits pixels to a box with their aspect kept, so one box drew a picture
at two sizes by what it had been drawn in before (the Galago stretch, found
filming the Navigation README clip). Filmed side by side
(`ScreenClips --child aspectreview`, four ways), the owner chose the picture's
own aspect: a face must not fatten or thin as it resizes. So the pixels sent
follow the content mode (`_ImageCore.PixelFit`):

- **`.scaledToFit()`, and a picture at its natural size:** the picture's own
  aspect. The terminal fits it to the box and centres it, leaving up to half a
  cell on one axis showing the page (Ghostty 1.3.1 and iTerm2 3.7.3, filmed:
  the page's ground, nothing else). Kept pixels draw every box alike, so a
  shrink sends nothing and a growth is sent at twice the box: the same sends
  as before, each no larger.
- **`.scaledToFill()`:** the box's aspect, the picture cropped to it, centred
  (`TerminalImageSignature.cropsToFill`): the box covered edge to edge, nothing
  distorted — the choice for a background or a picture that must meet a border.
- **`.resizable()` with no aspect ratio:** the box's aspect, stretched, as
  asked.

Kept pixels are placed in a new box only where they draw it within a pixel of
a fresh send (`_ImageCore.drawsAlike`), which own-aspect pixels always do and
cropped or stretched ones do only in a box of their aspect.

**At rest, a picture is drawn from pixels sent for its exact box
(2026-10-28).** Filmed in Ghostty 1.3.1 (`ScreenClips --child restreview`):
one 12-column box sent for itself beside the same box showing pixels sent for
a box 2×, 1.25× and 1.1× as wide, scaled down by the terminal. The terminal's
scaling is visibly softer — edge sharpness 21.3 for the exact send against
18.8, 17.5 and 16.7, PSNR about 33 dB — and softest at the smallest ratios.
So kept pixels are placed only while the box moves: once it has held still
for a quarter of a second (`PictureSettle`, a wake asked for then), pixels of
another size are sent again at the box's own. A picture keeps its aspect, so
all that changes is that it sharpens. The owner's ruling for a known
destination (a zoom, matched geometry): send the final picture once and let
the terminal scale it on the way — never a second picture for an overshoot,
whose switch mid-motion would show the two scalings' difference.

---

## 9. Reproducing all of it

```sh
cd Tools/TerminalProbes
PROBE_OUT=/tmp/graphics.json  python3 graphics_probe.py
PROBE_OUT=/tmp/placement.json python3 placement_probe.py
```

Run both inside each terminal you have. The first records what the host
advertises and what its cursor does with each of the three payloads; the second
asks the question this design rests on — whether a placed image behaves like
cells — and measures the advance, the elision, both id encodings, delete-by-id,
and what a full-screen transmit costs. Each prints the card that asks the
question no escape sequence can. Records belong in
`Tools/TerminalProbes/data/<terminal>-<version>-{graphics,placement}.json`.

---

## 10. Gradients as pixels — built 2026-09-04

§5 filed "gradients behind text" under *interesting, conditional*, and the
condition is still real: a placeholder cell IS the image, and holds no
character, so a ramp under type stays cells. What §5 did not consider is how
often a ramp has nothing in front of it — a `LinearGradient` used as a view,
a `.background` on a spacer, the fill of a progress bar or slider whose style
is a solid block, the indeterminate `.gradient` sweep. Those cells are colour
and nothing else, and colour is what a picture is.

**What ships.** Where the terminal answered the handshake and
`.gradientGraphics` (default `true`, ANDed with `.terminalGraphics`) has not
turned it off, those four are drawn as pictures through the same
`TerminalImageStore` and the same placeholder cells as `Image`:

| Where | Cells | Picture |
|---|---|---|
| `BackgroundModifier` over a BLANK buffer (a gradient view, `.background` on a spacer) | one colour per cell | `GradientRaster` — one per pixel, any geometry, the `.gradientExtent(.subtree)` window honoured |
| `TrackRenderer` for a `TrackConfiguration.isColourField` style (`.block`, `.blockFine`, a custom `█`-on-`.solid`) | full cells + an eighths ramp | `TrackRaster` — the boundary on a PIXEL, the fill gradient sampled per pixel |
| The indeterminate `.gradient` motion over a `█` fill | 4 samples a cell, re-coloured every frame | `IndeterminateRaster` — a picture per frame, transmitted once; a frame is a row of unchanged cells naming a different id |
| everything with a glyph in it — shade, braille, dot, knob, text over a ramp | unchanged | — |

**Lengths in cells, sampled in pixels (fixed 2026-10-28).** `GradientRaster`
samples the ramp over the extent in the terminal's pixels, and converted the
frame, but not the lengths a paint states itself: a `RadialGradient`'s radii,
which are horizontal cells, and a `.in(_:)` extent. So `endRadius: 6` reached
its last stop six pixels from the centre — a dot in a flat field of the last
colour in Ghostty, where the cells drew a circle (the owner, 2026-10-28).
`GradientRaster.inPixels` states both in pixels first: a radius times the
cell's width, an extent times the cell.

**What declines, and is drawn in cells instead.** A translucent colour
(`Opacity as composition.md` §15.1). Since 2026-09-15, also a colour with no RGB:
`Color.default`, or the terminal's own foreground or background before it has
reported them. A pixel has to be told a colour, and such a colour has none to
tell. The three rasters sent it as black; each now returns `nil` for it, and the
cells spell it the way the terminal does. `Image` in `.mono` declines the same way
when its ink or paper has none (`ImageMonoColours.pixels`), where the pixels had
been baked white or black. §77 of the opacity document has the rest.

**Three facts about the protocol decided the shape**, and two of them are
the opposite of what one would guess:

1. **A virtual placement never stretches.** The terminal fits the picture to
   the cell box with its aspect preserved and centres it (`Compressed image
   transfer.md` §1.1, from kitty's and Ghostty's sources). So the obvious
   optimisation — send a horizontal ramp one pixel tall and let the terminal
   stretch it — draws a hairline across the middle of the row. The picture
   must carry the box's proportions, and the smallest one that does is the
   box's pixel size over a common factor of its width and height.
   `GradientRaster.resolution` picks the largest factor that keeps eight
   pixels a cell in each direction; at a 16×34 cell that is 2, so a 40×1 box
   is a 320×17 picture. The rows of a horizontal ramp are then identical,
   which is what compression is for:

   | picture | raw | deflated (zlib 6) | zlib 1 |
   |---|---|---|---|
   | 320×17 ramp | 16,320 B | **1,093 B** | 1,141 B |
   | 640×34 | 65,280 B | **1,439 B** | 1,914 B |
   | 1280×68 | 261,120 B | **2,726 B** | 8,631 B |

   (python zlib on a synthetic three-channel ramp; the framework's numbers
   come from whichever `libz` it borrows, and every zlib inflates them
   identically.) So `o=z` is what makes the "one-pixel strip" affordable
   after all — not by sending one row, but by sending seventeen rows that
   cost one. This is why `SystemZlib` exists (`Compressed image transfer.md`).
2. **A cell names an image, not a placement.** The protocol can crop a
   placement to a source rectangle (`x=,y=,w=,h=`), which would let one
   picture of the moving ramp serve every frame by sliding the window — the
   design first sketched for the indeterminate bar. But a placeholder cell
   addresses its image by id in the foreground colour, and choosing between
   several placements of one image needs a placement id in the *underline*
   colour, which no host has been measured to honour, and re-issuing one
   placement per frame needs the terminal to repaint unchanged cells when
   their placement changes, which no host has been measured to do either.
   A picture per frame needs nothing beyond what every drawing host has been
   measured to do: transmit by id, name by id. Forty-eight frames of a
   forty-cell bar are forty-eight 320×17 pictures — about a kilobyte each
   deflated, once — and thereafter a frame is one row of cells whose only
   difference from the last frame is the id in its foreground. The cells'
   own renderer rewrites forty SGR runs a frame; this rewrites forty
   placeholder cells. Neither sends a pixel.
3. **A boundary is a pixel now.** `.blockFine` had eight sub-cell steps from
   the eighths ramp and `.block` had one; the picture has sixteen at a
   16-pixel cell and the arithmetic is the same rounding the cells used, so
   50% of an even width is exactly half in both. The picture changes with the
   value — every distinct boundary pixel is a new transmission, a slider
   being dragged sends one a frame — which is a row of pixels deflated to
   about a kilobyte against the SGR-per-cell row it replaces, on an id the
   store reuses.

**One picture, many views.** `TerminalImageStore` now keys images by content
(a signature and a cell box that compare equal) with a holder set per image,
so a column of identical bars, or a list of one icon, transmits once and
frees when the last holder goes. The signature is type-erased
(`AnyImageSignature`) so a picture's, a ramp's, a track's and a frame's
signatures each stay a typed struct of the fields that decide them. Finding a
picture does not compare it against every image the store holds. Each
signature also gives a `storeBucket` (`ImageStoreSignature`), a hashable
projection of some of its fields that two equal signatures always share: an
image's path, a ramp's place in its extent, a track's boundary pixel, a frame's
index. The store files each image under its bucket and cell box, and compares a
request only against the images filed there.

**Lifetime** is `Image`'s: `RenderContext.gradientGraphics(token:frames:)`
records the owner as appeared and registers a disappear that releases every
frame's picture, and declares a render side effect so the memo never serves
a cached row naming an image that has been freed.

**Measured through a PTY, 2026-09-04** — `Tools/Smoke/raw_probe.py` on the
Example with `TUI_GRAPHICS=1 TUI_GRAPHICS_COMPRESSION=1` (so the
handshake is skipped and the answer forced; the PTY reports no pixel size,
so the cell is the 8×16 default), 120×40, 2.6 s of capture per page:

| page | transmits | `o=z` | placements | deletes | placeholder cells | pictures |
|---|---|---|---|---|---|---|
| Colors (six gradient views) | 10 | 10 | 10 | 0 | 2,538 | 752×16, 1.2–2.6 KB each deflated (36 KB raw) |
| ProgressView (block tracks, the 72-frame sweep, gauges, demo bars advancing) | 169 | 169 | 169 | 20 | 10,978 | 192–464×16; a flat track deflates to **48 bytes**, a gradient one to ~1 KB |

The deletes are the demo bars' previous pictures going as their value
advanced, on ids the store reused; the sweep's 72 frames are among the
transmits, once. Everything that reached the wire was deflated, and no
picture was sent twice.

**Unmeasured, and said so.** No host has yet been run against
`Tools/TerminalProbes/graphics_compression_probe.py`, so whether iTerm2 and
Ghostty *acknowledge* `o=z` and whether they *draw* a deflated picture are
both open, and `Terminal compatibility survey.md` carries the empty table. Until a
row is filled in, the framework acts on the host's own answer at startup —
which is what the handshake is for — and `TUI_GRAPHICS_COMPRESSION=0` is
the switch for a host that says yes and draws nothing. The gradient pictures
themselves rest on mechanisms every drawing host HAS been measured to do
(§8), so a host that draws `Image` draws them.


---

## 11. Working around the cursor-anchored protocols — assessment, 2026-09-05

**Question:** §4 rejected Sixel and the iTerm2 protocol because they draw pixels
at the cursor rather than into the cell grid. Can that be worked around?

**Answer: yes, and by a smaller mechanism than the rejection implies — but the
workaround does not make a second protocol cheap.** What follows is a design
assessment. Nothing here is built, and the parts that would need measuring
before it could be are named as such.

### 11.1 Three losses, and only one of them is the interesting one

"Not Kitty" is really three separate absences, and they do not cost the same:

| Loss | Bites where |
|---|---|
| **No retained store** | every repair retransmits pixels — the cost, §11.5 |
| **No in-grid placement** | the terminal does not know the picture occupies cells — what §4 called fatal |
| **No capability query** (iTerm2 only) | detection could only be a host table — §11.6 |

The second is the one §4 argued from, and it is the one that turns out to be
addressable, because of *where* the substitution can happen.

### 11.2 The mechanism: substitute at the writer, not at the renderer

Keep the placeholder representation exactly as it is. `TerminalImageStore`
still hands `_ImageCore` rows of cells; `strippedLength` still measures them,
`clamped` still clips them, `composited(with:at:)` still overlays them,
`ScrollView` still windows them, and `FrameDiffWriter` still decides which rows
changed. Only at the last moment — where a row becomes bytes — does a row
carrying placeholder cells stop being written as text. The writer finds each
maximal run of cells naming one image at consecutive columns of one image row,
and emits, in place of that run, a `CUP` to its first column plus a
cursor-anchored image of exactly the sub-rectangle those cells cover.

Two properties make that work, and both are already true of this code:

- **The crop is read off the cells, not computed.** Every placeholder cell
  carries its own image row and image column (`KittyGraphics.placeholderRows`
  spells them into every cell rather than using the protocol's run-length form
  — for the diffing reason recorded there). A run of surviving cells therefore
  *names* the sub-rectangle it wants. Clipping, scrolling and compositing are
  not re-implemented for pixels; they have already happened, and what is left
  says what to send. A modal covering half a picture leaves half the cells, so
  half the picture is emitted, with no z-order in the protocol and none needed.
- **Every span is positioned absolutely, and nothing scrolls.** `writeDiff`
  emits a `CUP` before every span and before every whole line, and the frame
  builder emits no `IL`, `DL` or scroll region at all. So an image that leaves
  the cursor somewhere implementation-defined damages nothing, because nothing
  downstream reads the cursor. This is the single fact that makes the
  substitution cheap.

  Relative motion does exist, but only *inside* a span: the Plane-16 and
  emoji compensations inject `ECH`+`CUF` into a built line, scoped after
  clipping (§4.1, `withTerminalAppCursorCompensation`). A substitution
  therefore has to split its span at the run's boundaries and give each
  surviving piece its own `CUP` — which it must do regardless, since the
  cursor after an image is the terminal's business. Both halves of that are
  worth a test if this is ever built: a future optimisation that elided a
  `CUP` by tracking the cursor would silently break images, and so would a
  compensation that survived across a run boundary.

Whole rectangles coalesce: where every row of an image survives intact, the
runs are identical and stacked, and one image covering the whole rectangle can
replace them. The per-row slice is the general case, not the common one.

### 11.3 What still has to be built — the damage model

This is the real work, and it is the thing placeholders give away for free.

A placeholder picture is a pure function of the cells: rewrite the cell and the
image comes back. A cursor-anchored picture is separate state that only the
writer knows about, so the writer has to decide when to re-emit. The rule falls
out of the diff — re-emit a run whenever its row is one the diff chose to write
— and that covers content change, movement, and being uncovered. It does not
cover damage the app did not cause: a resize, an alternate-screen switch,
another process writing to the terminal. TUI already has whole-frame
invalidation for those (`invalidate()`, `invalidateIfProgramChanged()`), and
each of those paths would have to force every image run to re-emit rather than
trusting `previousLines`.

**And the cells underneath have to be erased, not merely skipped.** The text
layer keeps whatever was last written into those cells. If the picture is lost
before the next repaint, the terminal reveals stale glyphs rather than the
page. So a run is written as spaces in the row's background first and the image
drawn over it — which also fixes an ordering rule in place: within a row, erase
then draw, and never write text into a cell an image is currently covering.
Whether writing text over an image erases the pixels underneath is
host-dependent and **is not measured here**; `graphics_probe.py` is where the
answer would go.

### 11.4 What still has to be built — two encoders, unequal

**Sixel reuses more of this package than it looks like.** It is palette-indexed,
and the palette machinery already exists: `ASCIIPalette+Adaptive` derives an
adaptive palette by median cut in OKLab, and `ASCIIConverter+Dithering` already
carries quantisation error through one. The one seam to open is that today's
derivation re-fits its centres to the terminal's colour depth, and a Sixel
colour register takes an arbitrary RGB triple — so it wants the centres from
*before* that re-fit. How many registers is not a guess: xterm's XTSMGRAPHICS
reads the current count with `CSI ? 1 ; 1 S` and the maximum with
`CSI ? 1 ; 4 S`, and `CSI ? 2 ; 1 S` reports the largest Sixel geometry in
pixels (xterm `ctlseqs`; not measured here). The encoder itself is small —
bands of six pixel rows, a pass per colour, `!<n>` run-length — and a slice one
cell tall is a partial band, which the format handles, because an unset bit
paints nothing when the DCS's P2 parameter declares unset pixels transparent.

**The iTerm2 protocol needs an encoder this package does not have**, because its
payload is a real image file rather than pixels. PNG is the format every
implementation reads, and a PNG can be written with deflate *stored* blocks —
no compressor at all, only CRC-32 and Adler-32 — which keeps it independent of
`SystemZlib`, whose whole point is that it is optional and dlopened; where a
zlib is present the same encoder compresses properly. Sizing is in cells and is
documented: a bare `width=N;height=N` means N character cells (`Npx` and `N%`
are the other spellings), with `preserveAspectRatio=0` so the picture fills the
rectangle exactly, which is what a crop needs. Nothing in the documented
argument list controls whether the cursor moves afterwards.

**The bottom row is a new hazard, of a familiar shape.** Both protocols advance
the cursor past the image, and on the last row that scrolls the screen — the
same family as the last-column problem `repaintRightEdge` exists for, but not
the same problem and not covered by it. Sixel has a mode for it, DECSDM
(`CSI ? 80 h`), and it is a trap rather than a solution: its sense was inverted
in xterm for years relative to the VT382 manuals, corrected in xterm patch #369,
and foot, mintty and contour each followed at a different release — so an app
that sets it cannot know which of two opposite behaviours it just asked for
without measuring the host. The cheap answer is to measure last-row behaviour
per host and let the framework decline the substitution for an image that would
land there, falling back to glyphs. That decline is a seam the renderer already
has, but only at whole-image granularity (`placeholderRows` returning `nil`); a
per-row decline would be new.

### 11.5 What it costs

Arithmetic over §8.6's measurements, not a new measurement. On Ghostty's
16×34-pixel cells an opaque picture transmits at about **2,170 base64 bytes a
cell** (1.8 MB for 49×17 cells; 104 KB for 12×4 — the two agree). A placeholder
cell repairs for **11.6** (139 bytes for a 12-cell row, pinned by
`KittyGraphicsTests.rowByteCost`).

| | Kitty placeholders | Cursor-anchored |
|---|---|---|
| First draw of a picture | pixels once | pixels once |
| Picture undisturbed, per frame | nothing | nothing |
| **Repairing one cell of it** | **~12 bytes** | **~2,170 bytes** (Retina cell) |

So the steady state is identical — an image nothing touches is transmitted once
either way, because the diff writes no rows — and the price of *disturbance*
rises by about **190×** on a Retina cell, nearer 45× on a non-Retina 8×17 one,
and better than either on flat content that run-lengths or deflates well. What
that buys or costs in practice is decided by how often something moves next to a
picture: a menu opening over its corner, a spinner ticking on the row beside it,
a selection travelling through a list of thumbnails. Those are nearly free today
and would not be.

### 11.6 Detection is still asymmetric

Unchanged from §1, and it decides how far this could go. Sixel is detectable and
reliable about it: DA1 parameter `4`, plus XTSMGRAPHICS to size the palette
before encoding for it. The iTerm2 protocol has no query at all, so support for
it could only ever be a host table — which §6 rejected on evidence rather than
taste: Warp is a host that answers a protocol query `OK` and then refuses the
feature, and a table written from feature lists would have got it wrong.

### 11.7 Verdict

The limitations are workable, and the reason is narrower than "Sixel turned out
to be better than §4 said". It is that the substitution happens *after* every
cell-defined operation has run, so clipping, compositing, scrolling and the row
diff never learn that pixels exist — exactly the property §4 wanted, arrived at
from the other end. §4's reasoning stands; its conclusion has one more option
under it than it knew.

What the workaround does not do is make a second protocol cheap. It costs an
encoder per protocol, a damage model with three invalidation paths, an
erase-then-draw ordering rule, a per-host last-row measurement, a host table for
the half of it that cannot be detected, and repairs one-to-two orders of
magnitude more expensive than today's. **The recommendation in §6 does not
change on this analysis alone.** What could change it is coverage — how many
hosts draw one of these and no Kitty placement — which is §3.2's question, and
§3.2 answers it by pointing somewhere else entirely. The mechanism above is
worth having; the protocol it should be pointed at first is not Sixel. **§12.**

---

## 12. The cheap half of §11: Kitty's *classic* placements — assessment, 2026-09-05

§3.2 counted six terminals that implement the Kitty graphics protocol and
explicitly not the Unicode placeholder: **WezTerm, Contour, Konsole, Warp,
Zellij and xterm.js**. TUI emits only placeholders, so it draws nothing on
any of them, and they are a larger group than any this framework currently
reaches. They want no new protocol. They want the *other* placement of the
protocol already built.

Everything below is read from the protocol specification, not measured. §12.4
says what would have to be.

### 12.1 A classic placement is cursor-anchored, and §11 is the answer to that

`a=p` without `U=1` renders the image "at the current cursor position, from the
upper left corner of the current cell". That is exactly the property §4
rejected Sixel and the iTerm2 protocol for — so §11's mechanism applies
unchanged: keep the placeholder cells in the buffer, let clipping, compositing,
scrolling and the diff run on them, and at the writer replace each surviving
run with a `CUP` plus a placement.

The difference is what a classic placement keeps that Sixel and the iTerm2
protocol threw away. §11's costs were four, and this loses three of them:

| §11's cost | With a classic Kitty placement |
|---|---|
| An encoder per protocol | **gone** — same `a=t` transmission, same `f=24`/`f=32`, same `o=z` |
| Retransmitting pixels to repair | **gone** — the image is still retained by id; a repair is a placement command |
| The bottom-row scroll hazard | **gone** — `C=1` sets the cursor movement policy to *no movement* |
| Cropping | **free** — `x,y,w,h` select a source rectangle in pixels of the stored image |
| The damage model (§11.3) | **stays** — the pixels are still not the cells |
| Erase-then-draw (§11.3) | **stays**, for the same reason |

Two more keys are there and are not needed: `z` places an image below text, and
TUI resolves z-order in the buffer before the terminal sees anything; and a
placement has its own id (`p`), so a picture can be *deleted* rather than
overdrawn, which is a cleaner answer to a view disappearing than any Sixel has.

### 12.2 What is reused verbatim

Nearly all of it, which is the argument:

- **The encoder and the wire format.** `KittyGraphics.transmit` is unchanged,
  including the `f=24` opaque path and the `o=z` deflation and its second
  handshake question (§10).
- **`TerminalImageStore`.** Ids, content-keyed sharing between views, holder
  sets, delete-on-last-release — a classic placement needs every one of those
  and needs them for the same reasons. What it adds is a placement id beside
  the image id.
- **The handshake's shape.** The exchange already asks two questions and tells
  the answers apart by id (`TerminalGraphicsQuery.parse`). A third — a classic
  placement — is one more command and one more id. It has to *draw*, unlike the
  virtual one, but the exchange already saves the cursor, wipes and restores
  (`ESC 7` … `ESC 8 ESC[J`, DECSC/DECRC since 2026-10-05) precisely because a
  payload might print.

### 12.3 What it costs on the wire

A placement command for one run is on the order of sixty bytes: the APC
envelope, the image id, the placement id, four source-rectangle keys, `c`/`r`,
`C=1`, `q=2`, and the `CUP` in front of it. A placeholder run costs 11.6 bytes a
cell (§11.5). So a placement is *cheaper* than placeholders for a run longer
than about five cells and dearer below it, and both are the same order — which
is the whole point of the comparison with §11.5's 2,170 bytes a cell. Repair
stops being the problem.

### 12.4 What has to be measured before any of it

None of the above is measured, and three of the claims are exactly the kind
this project has been wrong about before:

1. **Does each of the six draw a classic placement at all?** The survey read
   "implements the Kitty graphics protocol" from changelogs and source. §2.2 is
   the standing reminder that a host can implement a protocol, acknowledge
   every command, and paint nothing.
2. **Does each honour `C=1`?** If a host moves the cursor anyway the writer
   does not care — every span is positioned absolutely (§11.2) — but a
   placement on the last row would scroll the screen, which is fatal and is the
   one hazard `C=1` was going to remove.
3. **Does each honour the source rectangle `x,y,w,h`?** Clipping depends
   entirely on it. A host that ignores those keys draws the whole picture where
   a crop belonged, which is worse than drawing nothing.

`graphics_probe.py` is where all three go, one command each, with the card a
person looks at. Until they are answered this is a design and not a plan.

### 12.5 Verdict

**This is the cheapest coverage available, by a wide margin, and it should be
measured before Sixel is reconsidered.** It roughly doubles the hosts TUI
draws on — five to eleven — for one new placement model, one new handshake
question, and §11's writer substitution and damage model, with the encoder, the
compression, the image store and the lifetime discipline all reused as they
stand.

§6's "do not ship Sixel, do not ship the iTerm2 protocol" is untouched by this;
if anything §3.2 strengthens it, because the fourteen Sixel-or-iTerm2 hosts cost
two encoders and a host table to reach and these six cost neither. What §6 did
not consider is that the protocol it *did* choose has two placement models and
this framework only ever built one.

## 13. The first classic placements TUI sends: hairline list separators — built 2026-10-24

§11's writer substitution has its first user, and it is not `Image`: the
`.hairline` list separator look (decisions A-D6L-2, the owner's option 4;
`Documentation/Historical/Lists, tables and tabs/Stripes, surfaces and separators.md`).
A list marks the cells a line runs along with a private SGR parameter
(`HairlineMarker`), the diff writer reads the runs off the composited frame
and takes the mark out, and `HairlineLayer` keeps the terminal's placements
in step with them — the damage model of §11.3, for one picture per colour,
cropped per run. The encoder is `KittyGraphics.classicPlacement(id:placement:sourceWidth:sourceHeight:z:)`
and `deletePlacement(id:placement:)`.

What it does NOT do yet is what §12 is about: `Image` still draws through
placeholders only, so no host gains pictures from this. The handshake asks no
classic-placement question either; the lines are gated on a measured host
(Ghostty) instead (`KittyGraphics.isHairlineSupported`), with
`TUI_HAIRLINES=1` to try any other. The per-host rules are in
`Documentation/Terminals/Terminal compatibility survey.md`, "What TUI draws".

§15 is what §12 was about.

## 14. Frosting a picture the terminal draws — probed 2026-10-26

The owner asked whether glass, materials and fades work over a Kitty image,
and to try the best answer in probes before any clip uses it.

**Why they do not today.** An image is cells naming a picture the terminal
holds (§8), so the pixels under a translucent layer are not TUI's to blend.
The opacity resolution reads a placeholder cell's foreground as the image's
id, not as a colour, and skips such rows; `.dimmed()` passes them through
unchanged for the same reason. An OPAQUE layer covers an image cell by cell,
like any other cells. That is inferred, still not demonstrated (§7).

**The probe.** `Tools/TerminalProbes/frost_over_image_card.py` draws one
photo with one glass panel across it three ways:

- **A, covered.** The panel's cells are opaque in the glass's tint. This is
  the floor.
- **B, blocks.** The cells under the panel are half blocks of the frosted
  picture (blurred about a cell, mixed toward the tint in encoded sRGB). This
  is what TUI can do from pixels it has, with no help from the terminal.
- **C, derived image.** A second image is transmitted once: the whole
  picture, blurred and tinted at full resolution. The cells under the panel
  name it instead of the original, at the same row and column, so it lines up
  exactly. A cell the panel writes text in cannot also hold a picture, so it
  takes the frosted picture's average colour there.

**Measured in Ghostty 1.3.1** (fawn under dark glass, forest path under light
glass): C reads as frosted glass, smooth at pixel resolution, and its text
cells' solid fields are barely visible behind the words. B is plainly blocky.
C is the one to build.

**Found on the way.** Transmitting an id the terminal already holds replaces
the picture under every cell that already names it. The card's second run
repainted the first until each run took its own ids. For TUI that means a
derived image needs an id of its own, and that changing a derived image in
place (a glass whose tint animates, say) is one retransmission and no cell
rewrites.

**What building C takes.**

- Source pixels at composite time. `TerminalImageStore` transmits them and
  would keep them, or a way back to them, for derivation.
- A derived image per (image, blur, tint), transmitted once and shared like
  any other.
- A covered placeholder cell is re-pointed at the derived id, keeping its
  row and column.
- A glyph cell over the picture takes the frosted average there.

The same move answers `.dimmed()` and `.opacity` over an image: a derived
copy, darkened or mixed toward what is behind, in place of "the picture keeps
its own brightness".

### 14.1 A tiny copy is enough (measured 2026-10-26)

`--derived-pixels N` sends the frosted copy at N pixels across a cell. At one
pixel a cell (36×24 pixels for a 36×12 box, under 3 KB) both Ghostty and iTerm2
3.6 scale it as smoothly as the full-resolution copy: a frosted copy has no
detail a terminal's own scaling loses. So TUI keeps only a small copy of each
picture, 2 × 4 pixels a cell (square pixels on a 1:2 cell), to make its copies
from, and each copy costs that much to send.

### 14.2 Built (2026-10-26)

C is what TUI does.

- **The store.** `TerminalImageStore` keeps a small copy of each picture it
  transmits (`DerivedImages`), shrunk by the resampler every picture is
  (`PixelResampler`, an area average weighted by alpha, since 2026-11-23:
  O-36 (a)), as is each cell's backdrop read from it. It makes a copy for a transform on request:
  blurred over about a cell where a material frosts, then mixed toward a colour
  by an amount in 64ths. Each copy gets an id of its own and is placed in the
  picture's box. It is kept until the picture goes, and deleted with it; past
  8 to a picture the one least lately asked for goes first, but never one the
  frame being built or the frame before it asked for (§14.8).
- **The resolution.** Where a translucent layer is spent over a picture's
  cell, the blend no longer reads the image id as a colour
  (`OpacityBlend+Pictures.swift`). A cell painting nothing leaves the picture
  alone. One painting a field or a frost draws the copy's cell: the topmost
  painter's field at its claim's alpha where a painter is under the content (a
  material, a `.background`), or the cell's own field. One drawing a glyph
  stands on the copy's average colour there.
- **Both routes.** A compositor inside the tree reaches the store through
  `CompositeEnvironment`. The screen root's composite of floating layers (an
  `.offset` panel, a popover) reaches it through
  `compositingOverlays(maxWidth:maxHeight:palette:images:)`.

Reviewed live in Ghostty with `ScreenClips --child frostreview`: a share
panel on `.thinMaterial` and a toast on `.regularMaterial` over four photos
read as frosted glass.

### 14.3 A faded picture (2026-10-26)

`.opacity` on a picture drew it at full strength: the resolution left any row
holding a picture alone, since it read each cell's id as a colour. Where the
store is known, it no longer does. Each picture cell inside a fade draws a copy
mixed toward what is behind it (the cell's field there, or the surface) by
what the fade takes away. A picture is not a glyph, so no contest at ½: it
draws, fainter, at any alpha above none. Both the screen root's resolution and
a compositor's reach the store.

A fade's copy keeps the picture's detail. A frost's copy is made from the
small copy, since a blur hides that. A fade's made that way was visibly soft
(the trillium's water drops went), so the store keeps each picture's own
pixels too, up to 4 MiB a picture, and makes an unblurred copy from them at
the picture's own size. A larger picture fades from its small copy, soft
rather than unbounded.

Under a repeating fade the copies are taken at eight levels rather than in 64ths, so a cycle's copies fit the
eight kept of a picture (2026-11-22, `Opacity as composition.md` §120): its frames are built for every phase at
each render, and at 64ths they made each copy again on every row and named the ones they pushed out.

### 14.4 A picture behind a sheet, and copies of copies (2026-10-26)

The modal veil rewrites the page's colours toward the overlay colour
(`veiledAsBackdrop`), and passed a picture's rows over, so a picture kept
its own brightness behind a sheet or an alert. With the store known, each
picture cell on the veiled page draws a copy mixed toward the scrim as the
veil mixes a colour: by ½, in linear light, as `Color.compositing(_:over:)`
mixes. So `ImageTransform` carries whether a mix is linear. Since 2026-10-28
the veil keeps a quarter and first takes 60% of the colour out, so a mix can
also be toward each pixel's own grey (`ImageTransform(greying:)`, the
`Color.saturated` arithmetic per pixel), and the veil's copy is the two in
turn (`FrameBuffer.modalVeilTransform(toward:)`).

**Layers stack, so copies do.** A faded picture, or glass over one, is already
a copy when the veil reaches it. A copy's id names no picture the store
holds, and the veil had rewritten its row's colours, id included, so it drew
nothing: the faded photo vanished behind the sheet, and the frosted panel went
flat. A transform is now a blur and then a chain of mixes. The store
remembers each copy's picture and transform, and copies a copy from the
picture itself, by the copy's transform and then the new one.

Reviewed live with `ScreenClips --child veilreview`: four photos, one
faded, the frosted panel and the toast, behind an open sheet, all veiled
alike. Not yet done: `.dimmed()`, which flattens a page to two colours on
purpose and still passes a picture's rows through.



### 14.5 Under the text: a classic placement (measured 2026-10-26)

A cell that writes a glyph over a frosted picture cannot also hold the
picture, so it takes the frosted copy's average colour (§14.2): a small
block of colour behind each letter, which the owner noticed ("blockiness
around the three lines of text, where you can see the cell shapes behind
each character"). Panel **D** of the probe lays the frosted copy UNDER the
text as well, by a Kitty *classic* placement (§12) cropped to the glass,
at `z=-1`, the text cells holding no field so the picture shows through
them:

- **Ghostty 1.3.1:** exact. The words sit on the frosted picture, no
  blocks. A cell with any field of its own hides a `z=-1` placement, which
  is why the cells must state none.
- **iTerm2 3.7.6:** refused ("invalid payload"); and its z order is not the
  spec's (z=0 under text, z=-1 over a cell's fill, from the hairline probe).
- **kitty:** not measured from this VM (no OpenGL 3.3); the spec puts
  `z=-1` below text and above cell fields, as Ghostty draws it.

The owner's ruling (2026-10-26): build it, adapted to the terminal in use and
conservative by default — the plain rendering, the average-colour cells,
everywhere it is not measured to work.

**Built (2026-10-26).** Where `KittyGraphics.isPictureUnderTextSupported`
(Ghostty that places pictures; `TerminalClient.pictureUnderTextSupport`, then
`TUI_PICTURES_UNDER_TEXT=1`/`0`, override the table), a glyph over a
frosted picture stands on the terminal's own field and carries a private
mark, `ESC[7745:…m`, naming the copy and the rectangle of its pixels the
cell covers (`PictureUnderTextMarker`, sharing `SGRMarks` with the hairline
mark). The diff writer reads the marked runs back off the finished frame and
takes the marks out; `PicturePlacementLayer` places each run — the copy
cropped to the run's pixels, scaled to its cells, `z=-1` — and deletes it
when it goes, sending only what changed. Everywhere else the glyph stands on
the copy's average colour, as before

**As present as its layer (2026-12-22).** Either way the glyph was drawn as
its layer stated it, whatever the layer's opacity: a caption faded to nothing
over a photo stayed, at full strength. Now its ink is mixed toward the copy's
average colour by the layer's alpha and its own; at no opacity the cell is the
picture's; and on the average-colour block, which hides the picture, a glyph
in a layer under one half yields to it (`Opacity as composition.md` §124).

### 14.6 One backdrop under the glass (2026-10-26)

Frosted one picture at a time (§14.2), each photo blurred inside its own box,
the glass showed hard rectangles where a photo ended, and the page between
photos frosted cell by cell, beside smooth pixels; and a picture's cells,
read as colours by the box averages, lent the averages the image's id as
ink, darkening every gutter beside a photo. The owner: "the jagged-looking
frosting, where the images behind have rectangles cut off in the blurred
version".

Now, where a frost covers any picture, it makes one picture of everything
behind it (`FrameBuffer.frostBackdrop`): each picture cell its small copy's
pixels (2 × 4 a cell), every other cell a block of its effective colour, read
as far as the frost's boxes reach and blurred at that width, then cut to what
the glass covers. The store files it as a picture of no view, never sent
(`TerminalImageStore.backdrop(pixels:columns:rows:pixelsPerCell:)`, the same pixels the
same id, the least lately asked for let go with its copies past six), and the frost hands the
blend its cells in place of what was behind (`FrostFields.backdropRows`):
each covered cell draws the backdrop's copy tinted by the glass — one image
across the photos and the gaps between them — and a glyph stands on it as on
any picture (§14.5 where the terminal can). A picture's cell no longer lends
the averages any colour. With no picture behind, the frost is the averages,
as before.

Where the terminal lays a picture under text (§14.5), every cell over the
backdrop carries the mark, not only a glyph's (`overPicture`): with only the
glyphs laid, a seam showed around each word, where a placeholder cell met a
laid one — two drawings of a few pixels a cell, each scaled and sampled on
its own. The layer gathers runs of rows below one another — the same cells
across, the same image, the next row of its pixels — into blocks
(`PicturePlacementLayer.blocks(of:)`), so the whole glass is one classic
placement, scaled as one picture.

**More panes than six (2026-12-22).** Each pane of glass over a picture of
its own has a backdrop of its own: a photo grid with a caption on a material
over each tile is one a tile. Making the seventh let the first go, with its
copies, in the frame whose cells had just been pointed at them, so the first
caption's glass drew nothing, and the next frame made all seven again, each
a blur and a transmission. A backdrop now carries the frame that last asked
for it, as a copy does (§14.8), and one this frame or the frame before asked
for is not let go: a frame that draws more panes than six keeps a backdrop
for each, and the store comes back within six once two frames have gone
without them. `FrostBackdropTests` frosts seven pages in one frame: before,
the first pane's picture was deleted after the cells that drew it.

**How fine (2026-10-26).** The backdrop has 2 × 4 pixels a cell by default,
and a cell is about 18 × 37 pixels on a Retina screen: the terminal scales it
up nine times each way, which the owner saw as "a tad pixelated". Nothing but
cost holds it there — bytes (32 a cell, sent again whenever what is behind the
glass changes), the blur's work, and a picture's detail, which the small copy
lacks — so `.materialFrostResolution(_:)` (TUI-specific) sets it for a
subtree in the terminal's own pixels: `.native` (Ghostty's 16 × 34 a cell
here), or `.downsampled(by: n)`, each `n` × `n` of them merged into one;
`.automatic`, the default, stays 2 × 4 whatever the terminal. The frost claim
carries the pixels a cell (`OpacityRegion.Frost.averaging`), a picture
cell's pixels are sampled from the picture's own where they were kept
(`DerivedImages.cellPixels(of:column:row:across:down:)`), and the blur is a
running sum, which costs a pixel the same whatever its radius. The
Example's Colors page shows factors 8, 4, 2 and 1 side by side.

### 14.7 Colour effects over a picture (2026-10-28)

`.brightness`, `.contrast`, `.saturation`, `.grayscale`, `.hueRotation`,
`.colorInvert` and `.colorMultiply` rewrite the colours a subtree's escapes
name (`SGRColorRewrite`), and a picture cell's foreground is its image's id.
So the rewrite turned the id into one no image has, and the terminal drew
nothing: in Ghostty, which draws a `LinearGradient` as a picture (§10), every
row of the Example's colour effects was a blank strip but `.colorMultiply`'s,
whose tint, (80, 160, 255), happened to leave a low id's bytes alone — so it
drew the gradient untinted (the owner, 2026-10-28).

Now a picture cell under a colour effect draws a copy recoloured by it, as the
veil's cells draw a veiled copy (§14.4): `ImageTransform.Recolour`, the effect
with its amount in 64ths (a turn in whole degrees), run per pixel through the
same `Color` arithmetic the cells use (`SGRColorRewrite.rewriting(_:
defaultForeground:defaultBackground:pictures:images:transform:)`). Where there
is no copy to draw — no store, a tint with no RGB, a picture the store cannot
copy — the cell keeps its own id, and the picture is drawn as it was rather
than blanked. A translucent multiply tint's alpha fades the layer as before,
and the fade's resolution draws its own copy (§14.3).

### 14.8 A copy a frame names outlives the frame (2026-12-22)

A translucent gradient over a picture is a field of another alpha on each of
its rows (a strip a column, or a cell, for a horizontal or a radial one), so a
copy of the picture for each: twenty for the usual caption scrim, clear at the
top and black at the bottom, over a photo twenty rows tall. The store kept 8
and pushed out the oldest whenever a ninth was made, without asking whether
the frame being built had just pointed a row at it. The delete goes after the
frame's cells, so about twelve of the twenty rows named a picture the terminal
no longer had and drew nothing, and each frame that composed the stack again
sent every copy again (hunt 12-22, `tui-found-render-2`).

Now the store counts frames, one ending where its deletes are taken
(`TerminalImageStore.takeDeletes()`, after the frame's cells), and a copy
carries the frame that last asked for it, as a crop does (§15,
`CroppedImages`). Making a copy past the limit pushes out the ones least
lately asked for, as many as bring the picture back within it, but never one
that this frame or the frame before asked for (`DerivedImages.make(of:by:as:inFrame:)`).
This frame's are named by cells already built. The frame before's are most
likely about to be asked for again: with only this frame's spared, one new
copy made ahead of the scrim's rows pushed out the first row's, which that row
then made again, pushing out the second row's, and so on down the picture,
every copy sent again in one frame. So a picture
under a twenty-row scrim holds twenty copies for as long as the scrim is over
it, sends each once, and comes back within 8 at the first copy made two frames
after the scrim has gone.

The limit bounded bytes too, so a copy made past it is made from the small
copy (2 × 4 pixels a cell), soft rather than sharp, as a picture over 4 MiB
fades (§14.3): the first 8 of a frame keep the picture's detail. That is a
seam part-way down a tall scrim, in its darker rows where it is least seen.
One picture with the ramp already blended in, as a frost's backdrop is one
picture (§14.6), would have no seam and one transmission; it is not built.

A repeating fade still copies at eight levels (§14.3): its frames are built
for every phase at each render, and its copies are all this frame's, so past
eight they would now all be kept, and sent, rather than pushed out.

What this leaves: a row whose resolved cells are kept from an earlier frame
and not asked about again (a compositor inside the tree whose subtree was not
rendered again) names copies no frame has asked for since, and those can
still be pushed out by another picture's worth of copies. The screen root's
rows ask every frame (`OpacityRowReuse`).

`DerivedImageTests`: twenty copies asked for in one frame, and a 20-row
picture under the scrim. Before, twelve of the copies the rows named were
deleted after them; now none, and the next frame makes none again.

## 15. Pictures by classic placement: `Image` — built 2026-11-01

§12 made real, with its §12.4 questions measured on the one such host here. The
numbers are in `Documentation/Terminals/Terminal compatibility survey.md`, "A
whole picture as a classic placement".

**Nothing above the writer changed.** `_ImageCore`, gradients, the store, opacity,
frost and the veil go on making placeholder cells, so clipping, covering and
scrolling are still done on cells. `FrameDiffWriter.buildLine` turns each cell
into a space (`KittyGraphics.extractingPlaceholders`), keeping its styling, and
reports the runs. The store turns a run into pixels (`placementRun(for:)`),
counting across the box its cells count across. `PicturePlacementLayer`, the
layer pictures under text were already using, gathers them into blocks and keeps
the terminal in step: a second instance, at `z=1`, since the cells under it are
blank. No virtual placement is sent (`KittyGraphics.placement` answers `""`).

**Looked at live, 2026-11-01:** `Example --page images` drew its photograph in real
pixels in Warp v0.2026.10.21, by the handshake, and in iTerm2 3.7.6 under
`TUI_GRAPHICS=classic`. Neither had a key pressed in it: a picture moving, covered
or resized has been run only through the tests.

**Which hosts.** `KittyGraphics.drawsPicturesByClassicPlacement`: the handshake
said no virtual placement and yes to a classic one, or `TUI_GRAPHICS=classic`,
which is how to try it on a terminal that has both. Placeholders win where there
are both. So a host needs no table to get pictures. `TUI_GRAPHICS=0` is the answer
to one that answers and draws nothing, as it always was.

**The damage model (§11.3).** A resize or a resume invalidates the layer, as it
does the hairlines'. A block across a row the frame wrote is placed again by its
`(i, p)`: WezTerm keeps a picture in its cells (source read), so a row written
over it would lose that row of the picture. About sixty bytes a block. Warp and
iTerm2 were measured to need no such thing. The diff writer moves no band of rows
while a run is on screen (`marksOnScreen`), as it does not for the other two kinds
of mark. A suspend and a quit delete the placements.

**Warp ignores the source rectangle.** Every spelling drew the whole picture, and
no reply shows it, so `classicPlacementsCrop` is a table of one. A crop placed there
would draw the whole picture in the crop's cells, so each block that is not a whole
picture is sent as an image of its own, of just its pixels, and placed whole
(`TerminalImageStore.croppedRun`, `CroppedImages`). The blocks are already rectangles
of whole cells that cover what a clip or a cover leaves, with no overlap, whatever its
shape: a view in the middle of a picture leaves four, one over a corner two, and a
scroll clip one. No other host is known to need this: Ghostty and iTerm2 were
measured to crop, and Konsole and WezTerm crop in their source. Warp also ignores
`z`, and draws over the text; TUI's blank cells make that no matter.

The pixels are the store's: a picture's own where it kept them, a copy's changed as
its picture's were, and otherwise the small copy, at 2 x 4 pixels a cell. Where
`classicPlacementsCrop` is `false` it keeps a picture's own pixels whatever their size
(`DerivedImages.fullPixelLimit` does not apply) and a playing picture's frames' as
well, so that host pays one RGBA copy of what the terminal already holds. A crop holds
no pixels here. One in use stays. What is left in the terminal for a crop to be asked
for again keeps to 64 crops and 32 MiB, least recently used going first, and a crop
goes with its picture.

Measured in Warp v0.2026.10.21, 2026-11-02, looked at and through a proxy logging the
app's bytes (photo 448 x 343 px, deflated, 345 KB whole):

| | Bytes | Images sent |
|---|---|---|
| A view appears in the middle | 334 KB | 4 |
| Moves to a corner | 360 KB | 2 |
| Two views | 316 KB | 3 |
| A step of a scroll, 266 x 279 px of a logo zoomed 3x | 83 to 109 KB | 1 |
| The same step back, its crop still held | about 450 B | 0 |

No seam showed where the rectangles meet, at the eagle's face at twice the size.

Only the host that needs this pays for it. Elsewhere `prepare`'s closure is `nil` and
the placements are the ones they were.

**What is not done.**

- A snapshot (`ViewRenderer`) draws blank cells on a host with no placeholders: it
  keeps no placement to delete and its image goes with it.
- A host's quota can evict an image with no placement (the spec's rule) and under
  `q=2` the placement of it is then silently nothing. The hairlines delete a strip
  rather than risk this. A picture's image is held by the store while a view draws
  it, and a picture scrolled wholly out of its clip on Warp has none.
- A cell of text over a picture is a cut in the picture, as under placeholders.
  Pictures under text remain Ghostty's (§14.5).

## 16. Pictures by Sixel — probed and built 2026-11-02

§6's plan, measured on the one host here that speaks it. Everything measured is
iTerm2 3.7.6 on a Retina Mac; numbers are in `Documentation/Terminals/Terminal
compatibility survey.md`, "Sixel". **No other Sixel host has been run:** foot,
mintty, mlterm and Windows Terminal may disagree with any row below.

### 16.1 What the probe found

`Tools/TerminalProbes/sixel_probe.py`, looked at card by card:

| Question | iTerm2 3.7.6 |
|---|---|
| Does a written space erase pixels? | **Yes, exactly its cell**, and in its own background. So do `ECH`, `EL`, `ED` and text |
| A row's repair | A picture of one row over a row needs no erase and shows no seam. Rows tiled alike show none |
| The cell, for a whole-cell picture | `TIOCGWINSZ`'s 14 x 34 is Sixel's pixel; `CSI 16 t` answers 7 x 17, in points. A picture sized by that draws at half the size with white beyond it |
| A height that is no multiple of 6 | With raster attributes and `P2=1`, exactly that height: text on the row below stays |
| `P2=1`, unset pixels | They show the terminal's default field, **not** the text or colour under them: one bit of alpha, over one colour |
| Registers | Each picture's own: a second picture's `#1` did not change the first |
| Scroll region | Pixels go with their rows |
| The last row, no mode | **Does not scroll.** The cursor is on the picture's last row, in its first column |
| `?80h` (DECSDM) | The picture goes to the screen's top left, whatever the cursor. Never set |
| `?8452h` | Ignored |
| 887 KB inside `?2026` | The reply took 28 ms. The picture showed within about a second, and later than the hold's end |

So the answer that could have killed it passed, and more simply than §6.4 feared:
pixels behave as cells do.

### 16.2 What was built, against §6.6's plan

**The cells are not written.** §6.4 expected the layer to erase what had gone, and
§6.6 the writer to report spans. Neither was needed. On a Sixel host a picture's
cells stay in the row as bare `U+10EEEE`, which counts as a cell everywhere, and go
out as a move past them (`KittyGraphics.skippingPictureCells`), so:

- a row written beside a picture does not touch it, however it is written. A whole
  row loses its opening `ESC[2K`, which would take the pixels; it is padded anyway;
- a cell that stops being a picture differs from last frame's and is written, and
  that erases it. There is no erase path of its own.

**What is on screen is kept by the cell** (`SixelPictureLayer`): which image, and
which cell of it. Only cells showing something else are drawn, gathered by
`PicturePlacementLayer.blocks`. Opening a menu over a picture costs no Sixel, and
closing it costs the rectangle it uncovered: 915 bytes for the corner it was over.

**The store sends nothing.** No APC goes to the terminal: not the image, not its
copies, not a delete. As on Warp (§15) it keeps a picture's own pixels and a playing
one's frames, and copies are changed as they are cut, so fade, frost and veil need
nothing new. That is one RGBA copy of what is drawn, and only on these hosts.

**Detection** is on the capability route, in this order: placeholders, classic
placements, Sixel, glyphs. `TerminalClient.sixelInUse` wants no answer to either Kitty
question, `4` in DA1 and no tmux. DA1 was asked at startup only of a host the
environment could not name, so it is now also asked of a named host with no Kitty:
seven bytes and a round trip, once, on those hosts only. Hosts with Kitty pay nothing.
`TUI_GRAPHICS=sixel` forces it on any host, tmux too, and is how to prefer it on a
terminal that has both. A host about to draw this way is also asked `XTSMGRAPHICS`
for its registers and `CSI 16 t`, the fallback where `TIOCGWINSZ` says nothing.

**iTerm2 has no setting for its Kitty graphics** (none in its binary's strings), so
nothing on the terminal's side could turn them off. `Tools/TerminalProbes/no_kitty_proxy.py`
sits on the wire and drops every APC, so the app's own handshake finds none and DA1's
`4` by itself: that is how everything here was run, with iTerm2's settings untouched.

**Colours:** at most what `XTSMGRAPHICS` says, else 256, chosen once per picture by
median cut, so two rectangles of a picture match and no seam shows. No dither.

**Alpha:** flattened over the page's background (the palette's where it states one,
else OSC 11). A translucent picture on a panel of another colour flattens over the
page, not the panel. Where neither is known a pixel is on or off, and off shows the
default field, which on iTerm2 is what was there.

**The last row:** `?8452h` around a block that reaches it, as xterm and foot are read
to put the cursor below a picture and so would scroll. iTerm2 ignores it and does not
scroll. A host that does neither would shift the screen by a row **[inferred, none
known]**; `TUI_GRAPHICS=0` is the answer there. §6.4's other answer, declining the row,
costs every picture touching the bottom its last row.

### 16.3 The bound on bytes

Two limits, in `SixelPictureLayer`: 1 MiB a frame past its first block, so a page of
many pictures draws over a few frames rather than stalling on one write, and 1 MiB a
second over time, about what iTerm2 was measured to show (887 KB within a second of
its write), so that motion cannot fall behind the screen.

Past either, **a cell already showing pixels keeps them**, and any other gets half
blocks, about 40 bytes a cell, written once. A timed wake draws what is owed. Chosen
over blank cells because a picture appearing should appear, and over half blocks
everywhere because a sharp picture alternating with a blurred one is worse than one
that is a frame or two late. On the scroll below, 16 steps at 8 a second drew 6 of
them and it settled on the right picture; no half block was written, as every cell
already held pixels. So half blocks have run only in the tests. The policy was not
chosen by a measured comparison of looks: one host, one page.

### 16.4 What it costs

Measured through the proxy, `Example --page images`, 80 x 25 at 14 x 34 pixels a cell:

| | Sixel bytes |
|---|---|
| The mascot, about 23 x 13 cells, first draw | 95,551 |
| The eagle, about 26 x 8 cells | 137,997 |
| Idle, focus breathing | 0 |
| A menu opening over the corner of a picture | 0 |
| It closing | 915 |
| The animated ball, each frame, about 10 a second | 661 to 729 |
| A scroll step of a photo zoomed 4 times, about 25 x 11 cells | 84,656 to 136,142 |

So the 16 x 34 row of §6.4 was about right, and a flat picture is far cheaper. An
animated picture's frames go as whole pictures, drawn through the same store, so a
small flat one plays and a large photographic one falls to what the second's limit
lets through, keeping its last frame between. §6.6 left them on glyphs; nothing had to
be done to play them.

A host without Sixel pays one read of a flag a frame. `byte_compare.py`, base against
this, `Example --page images` with the same keys on a pty answering as a plain terminal:

| | Bytes, old → new | Distinct frames |
|---|---|---|
| `TUI_GRAPHICS=1`, placeholders | 1,834,877 → 1,834,877 | all the same |
| No Kitty, no `4` | 42,849 → 42,856 and 42,665 → 42,672 | all the same |
| `TUI_GRAPHICS=0` | 40,267 → 40,137 | one differs |

The seven bytes are `ESC[c` and its fence, above. The last row's difference is the
clock: the old build against itself differs the same way (40,204 → 40,230, one frame).
A first run after a build once differed in four frames and did not again.

A/B of `Stress`, base against this, 8 pairs, with the box busy, so noisy:
`session/image-rows` 949 → 950 µs (+0.6%, CI -2.3% to +1.0%) and `gradients` 23,462 →
23,574 µs (+0.3%, CI -0.2% to +2.8%), both indistinguishable, and resident memory down
0.9 MB in each, which nothing here explains.

### 16.5 How far Windows is

The encoder is in `TUICore`, pure and free of POSIX, and `KittyGraphics.skippingPictureCells`
beside it, so both build on Windows today. `TerminalSixelSupport.swift` and
`TerminalSixelQuery.swift` and `SixelPictureLayer.swift` are in `TUIApp`, which builds on Windows since 2026-11-16,
and in Windows Terminal the Example draws its pictures in real pixels through Sixel (2026-11-17, the terminal survey's
"Windows Terminal and the classic console"); `sixel_probe.py` there reads its cell as the fixed 10 x 20 (§6.5) its
source gives. **Not run on foot or mintty:** whether text erases pixels there is the
first thing to check, with `sixel_probe.py`, and #8389 before relying on any of this.

### 16.6 What is not done

- A resize or a font change, through a real window: redraws by the same path as a
  resume, tested only in unit tests here.
- Hairlines, gradients as pixels and pictures under text stay in glyphs or their
  placeholders' absence, as §6.6 chose.
- Encoding time on a release build is unmeasured.
