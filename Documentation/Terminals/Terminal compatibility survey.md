# Terminal compatibility survey

The canonical record of how each terminal TUI supports behaves — input (keys, mouse), output (cursor advance vs paint,
emoji, glyph ink, colour, OSC features, graphics) and identification — with the version each fact was measured on.

**Maintenance contract**
- Record every new observation here, with the terminal's version and the method (MEASURED by a probe, or DOCUMENTED /
  source-read).
- Consult this document before changing or reviewing anything terminal-specific (`TerminalHost`, the per-host
  `…CursorAdvance` models, `FrameDiffWriter` compensation, `ToggleCharacterSet.automatic`). tmux is a cursor-advance
  model of its own, not "unknown".
- Keep entries to the current state: version, behaviour, TUI's adaptation, evidence; no histories (git keeps them).
- Nothing second-hand is recorded here as measured. Other projects' tables (ucs-detect, terminfo.dev, tmux, chafa,
  notcurses, the hand lists) are audited in [Second-hand terminal sources](Second-hand%20terminal%20sources.md), with
  how far TUI may trust each, feature by feature.
- Advance models state raw-cluster truth, ungated; only the walks and claims are gated on `TerminalWidthTraits`
  (`TerminalLedgerConformanceTests`). Every emission nets the cursor to the claim (`CursorAdvanceConservationTests`);
  every model value traces to a record under `Tools/TerminalProbes/data/`.

**Conventions.** Host columns run Apple Terminal | iTerm2 | Ghostty | Warp | tmux | others. Apple Terminal is versioned
by build (455.1 = Terminal 2.14, macOS 15), Warp as `v0.2026.MM.DD`. *Advance* = cells the cursor moves (DSR); *paints*
= cells with ink; *claim* = `Character.terminalWidth`. **Bold** in a table = diverges from the claim. Covered and
measured: Apple Terminal, iTerm2, Ghostty, Warp, tmux; partly: xterm.js, GNOME Terminal, Windows Terminal, conhost.
One-screen comparison: [measured advance table](#measured-advance-table-divergences-and-key-rows).

## Methodology

### Four numbers, not one

| Number | Measured by | Governs |
|---|---|---|
| advance | DSR (`ESC[6n`) | the internal column: wrapping, where later writes land |
| landing | pixels | where the next glyph paints |
| ink | pixels | cells the glyph covers |
| reserve | wrap test | whether the row wraps early |

- A fifth, the **stored width** (Apple Terminal only), decides where everything later on the row paints; no cursor move
  repairs it. Advance = landing on iTerm2, Ghostty, Warp for all 78 pixel-probed rows; on Apple Terminal they differ on
  28, by up to 9 cells.
- A compensation ends each cluster with advance, landing and store at the claim; a claim is never narrower than the
  landing.
- A DSR advance that disagrees with the claim is a hypothesis: confirm by paint (`|<c>|<c>|<c>|X`) or the wrap test
  before compensating.

### Probes

In `Tools/TerminalProbes/`, run inside the terminal under test; every record carries a `probe_stamp.py` stamp (screen,
DEC mode 2027). `advance_probe.py` (DSR; `PROBE_ALT=1` for the alternate screen, TUI's), `landing_probe.py` +
`landing_analyze.py` (pixels; needs Screen Recording), `overhang_card.py` / `visual_card.py` (read by a person),
`mouse_probe.py`, `key_probe.py`, `keyboard_events_probe.py`, `identity_probe.py`. `swift run TerminalClientQuirks` shows
the detected host and model; `TerminalQuirksTests` pins the four hosts' walks.

## Identifying the host terminal

An unidentified host gets **no compensation** (every compensation repairs a measured defect); the risk is a known host
landing there, as Apple Terminal does over ssh.

**The terminal is asked at every launch, and a recognised answer beats every variable** but `TUI_TERM_PROGRAM`
(`TerminalHost.environment(_:answeredBy:)`). A terminal that sets no `TERM_PROGRAM` passes on the one it was started in,
and nearly all pass on `TMUX`, so a variable may be another terminal's: kitty and Alacritty started from Apple Terminal,
iTerm2, Ghostty or a tmux pane were drawn for as that terminal.

| What it answers | Which terminal |
|---|---|
| Not asked: `TUI_TERM_PROGRAM` is set, or there is no terminal | the environment's |
| An XTVERSION text TUI knows (`iTerm2 …`, `ghostty …`, `Warp(…`, `VTE(…`, `tmux …`, `xterm.js(…`) | that one |
| Any other XTVERSION text | none TUI has a model of |
| No XTVERSION, a known DA pair (below) | that one, or none TUI has a model of |
| Something TUI does not recognise | the environment's if its variables agree (`TerminalHost.namesAgree`), else unidentified |
| Nothing before the deadline | the environment's |

- **An unrecognised answer never overrules by itself**, so an Apple Terminal that came to answer differently is still
  Apple Terminal. It answers alike on 455.1 (macOS 15) and 489.11 (macOS 27.3.1, 2026-12-24); **macOS 26 is
  unmeasured**.
- **A Windows console's answer does not overrule a `TERM_PROGRAM`** that names another terminal. A pseudo console
  (ConPTY) may answer in the place of the terminal that runs over it, and **nobody has measured what it answers**. It
  does overrule `WT_SESSION`, which a classic console opened from a Windows Terminal tab inherits.
- `TMUX` still beats `TUI_TERM_PROGRAM` (`detectTmux`). Where only the answer names tmux (ssh from a pane), TUI draws
  for tmux but runs no `tmux` command, which would reach whichever server that machine has (`tmuxServerIsKnown`).
- The answer is kept in the process (`TerminalHost.startupIdentity`), never in its environment, which a program the app
  starts inherits.
- What the environment had turned on or off before the answer (autowrap, Shift-click capture, pointer shapes) is
  decided again after it (`Terminal.adoptHost`).

The variables, which decide where the answer does not:

| Signal | Names | Crosses ssh |
|---|---|---|
| `TERM_PROGRAM` | Apple Terminal, iTerm2, Ghostty, Warp, tmux | no |
| `LC_TERMINAL` | iTerm2, which sets it itself (an advanced setting turns it off) | yes |
| `TERM` | Ghostty only (`xterm-ghostty`; often downgraded over ssh) | yes |
| `VTE_VERSION` / `GNOME_TERMINAL_*` | GNOME Terminal | no |
| `WT_SESSION` | Windows Terminal (reaches WSL via `WSLENV`) | no |
| XTVERSION / DA | below | yes |
| `TUI_TERM_PROGRAM` | anything (user override, `TERM_PROGRAM` vocabulary) | yes |

`TerminalHost.hostProgram(environment:)` takes, in order: tmux (`$TMUX`, `TERM_PROGRAM=tmux`), `TUI_TERM_PROGRAM`, a
session keeper (`SessionLocality.sessionKeeperVariables`: `STY`, `ZELLIJ…`, `ABDUCO_SESSION`, `SHPOOL_SESSION_NAME` →
unidentified, full redraw), then `TERM_PROGRAM`, `LC_TERMINAL`, VTE variables, `WT_SESSION`, `TERM`.
Generic termtypes (`xterm-256color`, `tmux-256color`, `screen-256color`) are ignored; VTE variables are
skipped when `TERM` or `KITTY_WINDOW_ID`, `ALACRITTY_WINDOW_ID`, `KONSOLE_VERSION`, `WEZTERM_PANE`, `XTERM_VERSION` name
another terminal (they are inherited by nested terminals and panes).
- **Terminals known second hand** (`TerminalClient.Profile`, `TerminalHost.detectProfile`): where nothing names a
  measured host, a terminal another project's table describes is named by its fingerprint — `TUI_TERM_PROGRAM` over
  its XTVERSION reply over its `TERM_PROGRAM` over its `TERM` or DA pair over a variable of its own; two equally
  strong, or a session keeper's inherited environment, name nothing. A profile whose own XTVERSION is on record and
  whose reply this was not is not named at all, whatever the environment says: a terminal that sets no `TERM_PROGRAM`
  inherits the one it was started in (kitty from a WezTerm window carries `TERM_PROGRAM=WezTerm`), and its reply is
  its own word (`TerminalHost.inheritedName`, shown in `TerminalClientQuirks`). Never over `TUI_TERM_PROGRAM`. Its `program` stays `.unidentified`, so nothing is
  repaired, and it is shown as second hand wherever it is shown. What its sources may settle:
  [Second-hand terminal sources](Second-hand%20terminal%20sources.md). The table
  (`TerminalClient.Profile.secondHand`) is generated from ucs-detect's runs at a pinned commit
  (`Tools/TerminalProfiles/`): sixteen terminals (foot, kitty, Alacritty, st, Konsole, xterm, mintty, mlterm,
  terminology and others), each named only by a string that is its own alone, with ucs-detect's DECRQM, kitty and Sixel
  answers as observations. No capability and no width comes from it.
- **Terminals measured, not modelled** (`TerminalClient.Profile.probed`, generated from their records by
  `Tools/TerminalProfiles/generate.py`): Contour, Rio, Tabby and WezTerm, named the same way, and over ssh by their
  Device Attributes pair (DA1 and DA2 exactly; a DA2 alone is shared, Tabby's with xterm.js) or their XTVERSION text,
  which the startup exchange keeps. At equal strength TUI's own measurement wins over another project's. Their
  `program` stays `.unidentified` too: their probes' answers are shown, not acted on, and no width repair rests on a
  cursor report ([Measured, not modelled](#measured-not-modelled-contour-rio-tabby-wezterm)).
- GNU screen 4.00.03 sets `TERM=screen`, `STY`, passes the outer `TERM_PROGRAM`, `LC_TERMINAL`, `VTE_VERSION` through, and
  answers DA itself (DA1 `?1;2c`, DA2 `>83;40003;0c`). Open: its advance model; zellij; screen inside tmux reads as tmux.

### Asking the terminal — Device Attributes

`identity_probe.py`, primary screen, 2026-10-19 (`data/*-identity.json`); GNOME Terminal 2026-10-23, Windows 2026-11-16.
Apple Terminal 489.11 (macOS 27.3.1, 2026-12-24) gives 455.1's answer to every one.

| Query | Apple Terminal 455.1 | iTerm2 3.7.6 | Ghostty 1.3.1 | Warp v0.2026.09.30 | GNOME Terminal 3.56.2 | Windows Terminal 1.24 | conhost 26300 |
|---|---|---|---|---|---|---|---|
| XTVERSION | silent | `iTerm2 3.7.6` | `ghostty 1.3.1` | `Warp(v0.2026.09.30.08.29.stable_01)` | `VTE(8001)` | silent | silent |
| DA1 | `?1;2c` | `?64;1;2;4;6;17;18;21;22;52c` | `?62;22;52c` | `?62c` | `?61;1;21;22;28c` | `?61;4;6;7;14;21;22;23;24;28;32;42;52c` | `?61;1;6;7;21;22;23;24;28;32;42;52c` |
| DA2 | `>1;95;0c` | `>64;2500;0c` | `>1;10;0c` | `>0;95;0c` | `>61;8001;1c` | `>0;10;1c` | `>0;10;1c` |
| DA3 | DA1 reply | `iTrm` | silent | silent | `~VTE` | `00000000` | `00000000` |
| XTGETTCAP `TN` | silent | `xterm-256color` | `xterm-ghostty` | silent | silent | silent | silent |

Also: tmux 3.7c XTVERSION `tmux 3.7c`, DA1 `?1;2;4c`, DA2 `>84;0;0c`; GNU screen 4.00.03 silent, `?1;2c`,
`>83;40003;0c`; kitty 0.49.1 `kitty(0.49.1)`, DA2 `>1;4000;49c` (2026-12-24). Read from their sources, not measured:
xterm.js 7 `xterm.js(…)`; Alacritty silent, `?6c`, `>0;<version>;1c`; JetBrains silent, `?6c`, `>0;10;0c`; mosh silent,
`?62c`, `>1;10;0c`; zellij `Zellij(…)`.

- **Named by their XTVERSION text** (`TerminalHost.nameFromDeviceAttributes`): `iTerm2 …`, `ghostty …`, `Warp(…`,
  `VTE(…`, `tmux …`, `xterm.js(…`.
- **Fingerprints** (the same function): Apple Terminal = XTVERSION silent + DA1 `?1;2c` + DA2
  `>1;…;0c`; GNOME Terminal = DA1 `?61;` + DA2 `>61;…;1c`; Windows Terminal / conhost = DA2 `>0;10;1c`, DA1 attribute
  `4` (Sixel, WT) vs `1` (conhost); xterm.js before 7 = DA1 `?1;2c` + DA2 `>0;276;0c`; tmux = DA2 `>84;…`. None TUI
  has a model of (`TerminalHost.verdict(on:)`): GNU screen = DA2 `>83;…`, and Alacritty, JetBrains and mosh by the
  pairs above. mosh's DA2 is Ghostty's and its DA1 Warp's, so neither alone names anything.
- Asked at every launch, before anything else and inside tmux too: `CSI > 0 q`, `CSI c`, `CSI > c`, fenced by `CSI 5 n`
  (`TerminalIdentityQueryTests`, `Tools/Smoke/identity_smoke.py`). `CSI 6 n` is never a fence: its reply collides with
  modified F3.
- **Once one of the launch's exchanges waits out its deadline (0.5 s), the rest are not sent** (`Terminal.askingAtLaunch`):
  a silent terminal took 2.3 s to its first frame, and a late reply could end the next exchange early. So a link slower
  than that goes without pictures, the terminal's colours and the kitty keyboard protocol.
- **Never send DCS at startup**: Apple Terminal prints the payload.
- **Apple Terminal leaks a CSI's final byte iff it has both a `?` marker and an intermediate byte** (455.1; iTerm2,
  Ghostty, Warp clean), so DEC-private DECRQM (`CSI ? Ps $ p`) is unsafe there; it answers no DECRQM anyway. TUI asks
  DECRQM only once identification has ruled it out (`TerminalModeReport.mayAsk`): a modelled host measured to answer it
  (iTerm2, Ghostty, Warp, GNOME Terminal, xterm.js, Windows Terminal, conhost), a terminal measured but not modelled,
  or one that answered XTVERSION, which Apple Terminal never does; never through tmux or a session keeper, never a
  terminal known only second hand. One that sends a question back as input is not asked a mode again.
- iTerm2's DA1 lists `52` whether or not clipboard access is enabled.

## Apple Terminal.app

**Identity:** `TERM_PROGRAM=Apple_Terminal`, `TERM=xterm-256color`, no XTVERSION. `COLORTERM`: unset on 455.1,
`truecolor` on 489.11 (macOS 27.3.1), so TUI draws in 24-bit colour there. Everything below is measured on 455.1, macOS
15.7 (2026-07 to 2026-10). 489.11 advances alike (`data/apple-terminal-489.11-advance.json`, 2026-12-24, primary screen:
244 rows, all 193 that 455.1 was measured on unchanged, and the model right for the rest; `AppleTerminalAdvanceModelTests`).
**What 489.11 paints is unmeasured.** Walk: `withTerminalAppCursorCompensation()`.

Advance, stored width and paint can all differ, so treatments were settled on cards (`landing_probe.py`), not DSR. Any
`CUB`/`DCH` over a composed cluster re-renders it as its bare first segment (strips a tone); a cluster stored wider than
it paints shifts every later write on the row left.

| Class | Paints / advances | Claim | TUI emission |
|---|---|---|---|
| VS-16 pictograph (❤️ ✏️ 🖥️), lone RI, Plane-16 PUA (SF Symbols), bare SMP pictograph | 2 / **1** | 2 | `ECH(2)` + glyph + `CUF(1)` |
| Skin tone, emoji-presentation base (🤙🏽 👍🏽) | merged 2 / **4** | 5 | base + **ZWNJ** + modifier: base, blank cell, swatch; tone kept |
| Skin tone, text-presentation base (☝🏻 ✍🏿 ⛹🏾) | merged 2 / **3** | 5 | `ECH(5)` + VS-16-promoted base + ZWNJ + modifier + `CUF(1)` |
| ZWJ sequence (👨‍👩‍👧‍👦 ❤️‍🔥) | composed 2 / 4–11 | Σ segments | **decomposed**: joiners dropped, each segment its own class (👨‍👩‍👧‍👦 8, 👩🏽‍🚀 7, ❤️‍🔥 4 as `ECH(2)` ❤️ `CUF(1)` 🔥) |
| Flag pair (🇺🇸) | 2 / 2, stores 3 | 2 | sent as the **country code** (`US`); store surgery leaves a boxed letter |
| Keycap with VS-16 (1️⃣) | 2 / 2, stores 3 | 2 | cluster + `CUB(1) DCH(1) CUF(1)` |
| Bare keycap (1⃣) | not recorded / **2** | 1 | cluster + `CUB(1)` |
| Tag flag (🏴󠁧󠁢󠁳󠁣󠁴󠁿) | 2 / 2 + tags | 2 | cluster + `CUB(tags)`; drawn as bare 🏴 |

- **ZWNJ** is the only separator that stops base + tone re-composing (cursor moves, SGR, CGJ and reversed order fail).
- **Colour:** 256 colours (`ColorDepth.detect()` gives `.palette256`). A `38;2;r;g;b` that reaches it is read as plain
  SGR parameters: the `2` is faint and stays latched, a `5` blinks. Anything that changes a colour after
  `effective(for:)` must fit it again (`ASCIIConverter.convert`).
- **Block elements** fall short of the line and adjacent `█` show seams: `blockElementsFillTheLine` false,
  `ToggleCharacterSet.automatic` = `.emoji` (VS-15 ⬛︎ ⬜︎ is seamless here), image half blocks use `▀`, block styles set
  `paintsBackground`, a canvas at its automatic grain draws half blocks. Measured 2026-12-09 (455.1, macOS 15.8.3, the
  Basic profile's font; `block_height_card.py`, 2× pixels): of a 28-pixel line the ink spans 22, rows 5…26, so **5
  pixels short at the top and 1 at the bottom**, every glyph alike; the eighths step 3 pixels (`▁` 3 … `█` 22); a
  half's split is at row 16, not the line's 14 (upper quadrants rows 5…15, lower 16…26). A cell of one colour (a
  space on its field) fills all 28, so any glyph whose ink reaches its top stands 5 pixels lower than a field cell
  beside it: am's quadrant area charts rose and fell as they scrolled. See [Canvas glyph grains](#canvas-glyph-grains).
- **Right-edge phantom cells:** `FrameDiffWriter.repaintRightEdge` runs a scoped second pass; autowrap is kept on
  ([Autowrap](#autowrap-off-while-the-app-runs--not-on-apple-terminal)).
- **Apple Color Emoji vertical overhang:** measured 2026-12-30 (455.1, macOS 15.8.5, Basic profile, 28-pixel Retina
  line height): full-height Apple Color Emoji (`⬜` U+2B1C, `🟧` U+1F7E7, `🟦` U+1F7E6) paint across 28 pixels shifted
  1 pixel upward (`y = rowTop - 1 … rowTop + 26`), overhanging 1 Retina pixel into the bottom pixel row of `row - 1`
  (and 0 pixels into `row + 1`). Overwriting `row` alone (with spaces or `ESC[2K` + spaces) or repainting `row + 1`
  leaves 336 non-background pixels (max RGB 227) stranded on `row - 1`; repainting `row - 1` (before erasing `row`)
  clears the overhang completely (0 pixels left). `FrameDiffWriter` therefore repaints `row - 1` whole on Apple
  Terminal whenever a changed row previously held an Apple Color Emoji.
- **In-place whole-row overwrites without `ESC[2K`:** measured 2026-12-30 (455.1, macOS 15.8.5): because Apple
  Terminal lacks synchronized output (mode 2026), emitting `ESC[2K` before streaming a `.wholeLine` update flashes
  the remainder of the row in the page background whenever a display refresh ticks mid-row (streaming 24×120
  half-block + emoji-sidebar rows with `ESC[2K` flashed black in 5 of 12 captures, 30 black scanlines; without
  `ESC[2K`, 0 of 12 captures, 0 scanlines). Overwriting full-width rows in place without `ESC[2K` — tested with
  plain emoji, VS-16 compensated `ECH(2)+glyph+CUF(1)`, half blocks + emoji sidebar, and 1-column-shifted wide
  emoji — left 0 stale pixels. `FrameDiffWriter` therefore strips the opening `ESC[2K` on Apple Terminal when
  overwriting an existing row in place with a non-empty full-width line, and `ANSIRowCells.prefixDiff` span-diffs
  the 1-cell prefix before the first multi-cell cluster whenever the suffix is byte-identical with matching SGR.
- Bidi controls LRO/PDF draw as boxes ([Right-to-left text](#right-to-left-text)); shaped scripts drift
  ([What Apple Terminal paints](#what-apple-terminal-paints)).

| Input | Behaviour | TUI |
|---|---|---|
| ↑ / ↓ | all modifiers stripped (bare `ESC[A`/`B`); ← → keep them | Shift+↑/↓ accelerators cannot work |
| Shift+F5…F12 | sent as F13…F20 | [re-mapped](#shifted-function-keys-are-re-coded-apple-terminal) |
| Mouse | SGR 1006; wheel 64/65; trackpad horizontal 66/67; right-click reported | — |
| Shift+wheel | taken for scrollback, never reported | Mouse demo notes it |
| ⌘-click | a plain click | ⌘-click multi-select impossible |
| ⌥-click | +8 (meta) on press and release, Option-as-Meta on or off | `MouseEvent.meta`; ⌥-click toggles rows |
| Dead key (⌥E, Option-as-Meta off) | draws the pending `´` at its cursor, pushing the row right | the hidden cursor is parked on the focused field's caret each frame (`RenderLoop+Cursor.swift`); owner-observed |

## iTerm2

**Identity:** `TERM_PROGRAM=iTerm.app`, `LC_TERMINAL=iTerm2` (survives ssh), `ITERM_SESSION_ID`, `COLORTERM=truecolor`,
XTVERSION `iTerm2 <version>`. Models from 3.6.11 (2026-07), default profile only (widths follow Settings → Profiles →
Text → Unicode version; re-run `advance_probe.py` for another profile). Walk: `withITerm2CursorCompensation()`.

| Class (3.6.11, alternate screen) | iTerm2 | TUI |
|---|---|---|
| VS-16 pictograph | paints 2, **advances 1** (primary screen 2); EAW bases 〰️ 〽️ 2 | `ECH(2)` + glyph + `CUF(1)` |
| Keycaps (bare or VS-16), Plane-16 PUA | paints 2, **advances 1** | `ECH(2)` + `CUF(1)` |
| ZWJ led by VS-16 (❤️‍🔥 🏳️‍🌈) | **1**; other ZWJ 2 | `iTerm2CursorAdvance` models 1 |
| Skin tone, SMP emoji base (👍🏽) | merged, 2 | none |
| Skin tone, BMP base (✊🏻 ☝🏽) | base + swatch, **4 / 3** | claim widened (`skinTone` `.detachedOnBMPBases`) |
| Skin tone, SMP text base (🏋🏽) | merged narrow, **1** | `ECH(2)` + `CUF(1)` |
| Tone + redundant VS-16 (☝️🏽 🏋️🏽) | 3 | walk strips the VS-16 |
| VS-15 chrome ⬛︎ ⬜︎ | monochrome, 2 | `supportsEmojiChrome`; `ToggleCharacterSet.automatic` = `.emoji` |

- **Bold brightens** named colours ([Bold is a COLOUR](#bold-is-a-colour-on-some-hosts)).
- **Block elements:** `█` gap-free; `░▒▓` a sparse crosshatch, so `TrackStyle.block` / `.blockFine` paint the empty run
  as background.
- OSC 1337 (proprietary) unused.

### iTerm2 3.7.6 re-measured

`advance_probe.py`, both screens, 2026-10-19 (`data/iterm2-3.7.6-*.json`). Against 3.6.11, six skin-tone rows now advance
2 (✊🏻 4 → 2, ☝🏽 3 → 2, ✌️🏼 ☝️🏽 🏋️🏽 3 → 2, 🏋🏽 1 → 2); on the primary screen also keycaps 1 → 2 and conjoining jamo → 2.
Everything else unchanged. **Not acted on (open):** traits still claim the detached widths, so a BMP-base tone row may end
short on 3.7.6 and 🏋🏽 takes a needless `CUF`; the paint is unmeasured (tone card, `landing_probe.py`). 3.6.11 and 3.7.4
detached, so the model would have to follow the version.

| Input (byte-captured 2026-07-14, 3.6.11) | Behaviour | TUI |
|---|---|---|
| Mouse | SGR 1006, symmetric press/release; wheel 64/65; drags +32 | — |
| Shift+wheel | horizontal 66/67 (+4 Shift = 70/71) | `.scrollLeft` / `.scrollRight` |
| Right-click | default profile opens iTerm2's menu; the app never sees it (user-reported; configurable, undetectable) | `.contextMenu` also opens on **Ctrl-click** |
| ⌘-click | +8 (meta) on press and release | multi-select toggles on `ctrl \|\| meta`; hints name ⌘-click here |
| ⌥-click | swallowed (rectangular selection) | — |
| Shift-/Ctrl-click | not captured | — |

## Ghostty

**Identity:** `TERM_PROGRAM=ghostty`, `TERM=xterm-ghostty` (the only host naming itself in `TERM`; often overridden for
ssh), `COLORTERM=truecolor`, `GHOSTTY_*`, XTVERSION `ghostty <version>`. Measured on 1.3.1, macOS 15.7 (2026-07 to
2026-10); later rows on 1.4.0 say so. Walk: `withGhosttyCursorCompensation()`.

VS-16 pictographs, ZWJ sequences, skin tones on emoji bases (merged), keycaps, flags and lone RIs advance the claimed 2
on both screens; the skin-tone strip is not applied.

| Class | Ghostty 1.3.1 | TUI |
|---|---|---|
| VS-15 chrome ⬛︎ ⬜︎ | paints 2, **advances 1** | `ECH(2)` + `CUF(1)`; this is why Ghostty is on `supportsEmojiChrome` |
| Plane-16 PUA (SF Symbols), bare SMP pictograph | paints **1**, advances 1 | claim stays 2; `ECH(2)` + `CUF(1)` leaves one blank cell |
| BMP text base + tone (☝🏽 ☝🏻 ✌🏼 ✍🏽 ⛹🏾), 🏋🏽 | merged, **1** | `ECH(2)` + `CUF(1)`, tone kept |
| Tone + redundant VS-16 (☝️🏽) | detached, **4** | walk strips the VS-16 |
| Devanagari conjuncts | 2 (cluster rule) | `textClusters` `.clustered` |

- **Colour over ssh:** OpenSSH forwards `TERM`, drops `COLORTERM`; `ColorDepth.truecolorTerminalNames` treats
  `xterm-ghostty` (and `xterm-kitty`, `wezterm`, `alacritty`, `foot`) as truecolour. Not checked over a real hop.
- **Mouse:** textbook SGR 1006; wheel 64/65, horizontal 66/67. Not captured: modifier-clicks.

### A symbol spills over the blank cell after it

Read in 1.4.0's source (`constraintWidth`, `src/renderer/cell.zig`; `is_symbol`, `src/build/uucode_config.zig`) after the owner
saw a playing card's `♥` two cells wide, 2026-12-21; seen there before and after (fun's Klondike, Ghostty's default font).

- A one-cell **symbol** is drawn up to two cells wide when the next cell is empty, U+0020 or U+2002; one cell wide in
  the last column, after another symbol, or before anything else, **U+00A0 included**. A glyph no wider than a cell looks
  the same either way, so it is the glyphs of a fallback font that change size with their neighbour.
- Symbols: any private use character, and the blocks Arrows, Dingbats, Miscellaneous Symbols, Enclosed Alphanumerics and
  their Supplement, Miscellaneous Symbols and Pictographs, Emoticons, Transport and Map Symbols. (Not Geometric Shapes.)
  This is also why `↵` overhangs here ([the ink half](#the-ink-half-per-host)).
- **TUI:** on Ghostty, the space after a one-cell symbol is sent as U+00A0
  (`String.keepingSymbolsInTheirCells()`), so the symbol keeps to the cell it was laid out in. Text selected with
  Ghostty's own selection copies that no-break space; TUI's own selection copies the space the app wrote.

### A picture's cell beside the last column

Read in the source of 1.3.1, 1.4.0 and the tip of 2026-12-21 (`print`, `src/terminal/Terminal.zig`) after the owner saw
a replacement glyph (a `?` in a diamond) in the last column of each row of am's rightmost chart, 2026-12-27, Ghostty
1.4.0. **Not measured:** no probe has been run, and what follows is the code's logic.

- With mode 2027 set and autowrap **off** (as TUI runs, [below](#autowrap-off-while-the-app-runs--not-on-apple-terminal)),
  a combining mark that arrives while the cursor is on the last column joins the last column's cell if that cell holds
  text, and the cell to its left only if the last column is empty. Ghostty cannot tell a cursor that has just printed
  in the last column from one that has just moved onto it.
- So a picture's cell written in the column **before** the last, in a span, loses its three marks to whatever the last
  column already holds. am's header is padded by one cell: the chart's last cell is in that column and the padding's
  space in the last. The space with three marks on it has no glyph in any font, and Ghostty draws U+FFFD for it; the
  picture's cell is left a bare placeholder.
- A row written whole is right: its opening `ESC[2K` empties the last column (an erased cell holds no text), so the
  marks join the cell just written, and the last column's own cell is written after.
- **TUI:** a span never writes a picture's cell in the column before the last; such a row is written whole
  (`ANSIRowCells.diff`), as every row with a picture in it was before 2026-12-21. On every host, since none is measured.
- A picture's cell in the last column itself is read to be right in Ghostty (the cell just written holds text, so its
  marks join it). With mode 2027 reset the two cases swap, by the same source: the marks then always join the cell to
  the cursor's left.

To measure: `CSI ? 7 l`, a row of spaces to the last column, then `CSI row;col H` to the column before the last and one
placeholder cell of a transmitted image (its id in the foreground, three marks), and look at both cells; again with the
row erased first, with the cell in the last column, with mode 2027 reset, and on kitty and iTerm2.

### Mode 2027 (grapheme clustering)

All Ghostty numbers assume DEC mode 2027 **set**, the default. Reset (1.3.1, 2026-08-26):

| Cluster | Set | Reset |
|---|---|---|
| 🖥️ VS-16 pictograph, 1️⃣ keycap | 2 | **1** |
| ⬛︎ VS-15 chrome | 1 | **2** |
| 🇺🇸 flag, 👍🏽 tone, 👩‍🚀 ZWJ | 2 | **4** |

- The mode **outlives the process** that reset it (`DECRQM` → `ESC[?2027;2$y` in a later program).
- **TUI:** reads Ghostty's `DECRQM` answer off the startup colour exchange; if "supported, off", sets it and restores
  on exit, and asks again on a resume; silence, `0`, `4` leave it alone. The same for a terminal TUI has no model of
  (above, "What the framework asks at startup"). Pinned by `Tools/Smoke/mode_pin_smoke.py`.

## Warp

**Identity:** `TERM_PROGRAM=WarpTerminal` (never match `TERM_PROGRAM_VERSION`, which changes with each self-update),
`COLORTERM=truecolor`. Models from v0.2026.08.26 on the **alternate** screen (Warp differs across screens most); landing record `data/warpterminal-v0.2026.08.26.17.59.stable_01-*.json`.
Walk: `withWarpCursorCompensation()`, model `warpCursorAdvance`.

| Class (v0.2026.08.26, alternate) | Warp | TUI |
|---|---|---|
| VS-16 pictograph, VS-15 chrome | 2 | none; on `supportsEmojiChrome` |
| Skin tone | base + swatch, **4** (3 on BMP text bases) | claim widened (`skinTone` `.detached`, every base); redundant VS-16 stripped |
| Lone RI, Plane-16 PUA, bare SMP pictograph | **1** | `ECH(2)` + `CUF(1)` |
| Unicode 16.0 emoji (🪉 🪏 🪾 🫆 🫜 🫟 🫩) | **1** (width table is Unicode 15.1) | modelled; re-run `recent_emoji_sweep.py` on updates |
| ⌚ ⌛ ⏫ ⏬ ⏳ | advance 2, ink in the left cell only (monochrome font) | nothing: font fallback |
| ZWJ sequence | components, each joiner a blank column | walk drops joiners; claim = segment sum (👨‍👩‍👧‍👦 8, 👩🏽‍🚀 6) |
| Keycaps, 〰️ 〽️ ㊗️ ㊙️, tag flag | **3** (over-advance) | unhandled: `TerminalLedgerConformanceTests.knownAdvanceDivergences` (7); unguarded at the right edge |
| Flag pair | 2, drawn as two boxed letters | sent as plain letters |

- **v0.2026.09.30 moved (open):** keycaps and 〰️ 〽️ now advance 2, and raw ZWJ lost the joiner column. TUI's output is
  unchanged, but `knownAdvanceDivergences` and `warpCursorAdvance`'s kept-joiner sum are stale; a landing re-run would
  settle it.
- **Bold does not brighten**, but named foregrounds are lightened ([recolour](#a-host-may-recolour-a-foreground-it-cannot-read)).
- **Input:** SGR 1006 works; nothing byte-captured.

## tmux

**Identity:** its answer (`tmux 3.7c`, DA2 `>84;…`), which also says that a `TMUX` was inherited by a terminal started from
a pane; else `$TMUX` → `TerminalHost.isTmux`, checked **before** every native host (native variables leak into panes).
Measured on 3.7b and 3.7c (Homebrew's, macOS, 2026-07 to 11), and 3.8 for U+FE0F and `variation-selector-always-wide` (2026-12). tmux re-renders from its own grid, so **its** width table
is the one to satisfy; the client does not change it (58 clusters, five client setups, zero differences). Model
`String.tmuxCursorAdvance`, walk `withTmuxCursorCompensation()`.

### tmux cursor advance

| Cluster | tmux | Claim | TUI |
|---|---|---|---|
| Plane-16 PUA, bare SMP pictographs, domino, playing card | **1** | 2 | `CUF(1)` after each (bare, no `ECH`: hole unmeasured) |
| Skin tone on a base tmux **detaches** (64 of 134, e.g. ✊🏻 🤙🏽 ☝🏽) | **4** | 2 | stripped (`withSkinToneFallback(scope:)`) |
| Skin tone on a base tmux **merges** (70, `Character.tmuxMergedToneBases`) | 2 | 2 | kept only when every client is Ghostty |
| VS-15 chrome, CJK, emoji, ZWJ, flags, lone RI, NFD, powerline | = claim | | none |
| Devanagari conjuncts, consonant + spacing vowel | 3 / 1 | 2 | not handled ([complex scripts](#what-the-hosts-advance)) |
| A one-cell base + U+FE0F that is no emoji (`A️` `é️` `─️`, 3.8) | **2** | 1 | the selector dropped ([below](#tmux-and-ufe0f)) |
| `variation-selector-always-wide off`: an emoji + U+FE0F on a one-cell base (`⚠️` `©️` `1️` `❤️‍🔥`, 3.8) | **1** | 2 | `ECH(2)` + glyph + `CUF(1)` ([below](#tmux-and-ufe0f)) |

- Merge/detach is per codepoint: record `data/tmux-3.7b-tonebases.json` (`advance_probe.py --modifier-bases`), pinned by
  `TmuxCompatibilityTests`.
- tmux paints BMP skin-tone and ZWJ rows scrambled even with TUI absent (its arithmetic is right): a tmux bug.

### tmux and U+FE0F

`advance_probe.py --only vs16_`, alternate screen, tmux 3.8, 2026-12-14 (`data/tmux-3.8-alternate-vs16-base*.json`):

- **Any one-cell cell followed by U+FE0F becomes two** (`screen_write_combine`: `variation-selector-always-wide`, added
  in 3.6, default **on**): a letter (`A` `é` `Ω` `Ж`), an arrow that is no emoji (`→`), `─` `█`, a BMP Private Use
  glyph, `±`, a space, a decomposed `é`, two selectors: all 2. A wide base stays 2 (`中️`); U+FE0E and U+FE00 widen
  nothing. Every native host advances all of these 1 on both screens (`data/*-vs16-base.json`, Apple Terminal 455.1,
  iTerm2 3.7.9, Ghostty 1.4.0, Warp v0.2026.11.18), as the claim says.
- **Client-independent:** the same 41 rows inside a client attached from Apple Terminal and with none (`-apple-client`).
- **Remedy:** a selector on a base that has no emoji form asks for nothing, so under tmux the walk sends the cluster
  without it (`Character.tmuxRespelling`): `A` is one cell in tmux's grid, in the claim and on the client. The model
  (`tmuxCursorAdvance`) answers the raw 2, for the record and its test (`TmuxVariationSelectorTests`).
- **With the option off** (`set -s variation-selector-always-wide off`) tmux widens no selector at all: it joins the
  selector to the cell, which keeps its first scalar's width. The whole battery, on and off, in detached sessions
  (`data/tmux-3.8-alternate.json`, `-wide-off.json`, the option stamped in each): 46 of 244 rows differ, every one a
  cluster carrying U+FE0F, and every one 2 on, 1 off. One: `⚠️` `ℹ️` `©️` `1️` `#️` `A️` `1️⃣` `❤️` `🖥️` `🛡️` `🏳️`, and
  a ZWJ sequence led by one (`❤️‍🔥` `❤️‍🩹` `🏳️‍🌈` `🏳️‍⚧️` `👁️‍🗨️`). Still 2: a wide base (`〰️` `〽️` `中️` `⌚️`
  `😀️`), the nine text-default modifier bases (`☝️` `✌️` `✍️` `⛹️` `🏋️` `🏌️` `🕴️` `🕵️` `🖐️`, which tmux 3.8 makes
  two cells **even bare**: the model knows this of the bare `☝` alone, an over-advance it cannot repair; open for the
  other eight), and a selector before a skin tone (4 either way).
- **What the client then draws** (`vs16_ascii_card.py` inside tmux, attached from each terminal, alternate
  screen, before and after `refresh-client`; `data/tmux-3.8-alternate-vs16-ascii-card-<client>-client-wide-<on|off>.json`):

  | Option, client | Raw `⚠️` `1️` `#️` `©️` `1️⃣` | `ECH(2)` + cluster + `CUF(1)` | `A️` raw |
  |---|---|---|---|
  | on, Apple Terminal 455.1 | lands, but for `1️⃣`, 1 short each (open) | 1 long each | 1 long each (TUI drops the selector) |
  | on, Ghostty 1.4.0 | lands | 1 long each | 1 long each (TUI drops the selector) |
  | off, Apple Terminal 455.1 | glyphs overlap, 1 short each | **lands, glyphs whole**, after a redraw too | lands |
  | off, Ghostty 1.4.0 | lands on screen, but tmux's grid is 1 short each | 1 long each on screen | lands |

  Ghostty advances these 2 natively, so behind a tmux that advances them 1 its cursor runs ahead of tmux's: whatever
  is sent, a row holding one is placed differently in Ghostty and in tmux's grid, and a redraw shows it (the raw row's
  later text moves). tmux's manual calls the widening a feature of some terminals, so the option off suits one without
  it (Apple Terminal, iTerm2 on the alternate screen); with Ghostty it should stay on. No sequence makes Ghostty and
  tmux agree there.
- **Model:** TUI asks tmux (`TerminalHost.tmuxWidensVariationSelectors`, `show-options -sv`, bounded) with the clients:
  at launch and when a resize or a client change re-asks them (`ClientCapabilityRefresher`), never per frame. On: the
  default walk, above. Off: `tmuxCursorAdvance(widensVariationSelectors: false)` (the first scalar's width in tmux)
  and Apple Terminal's repair, `ECH(2)` + glyph + `CUF(1)`, which makes tmux's grid the claim and lands on a client
  that advances the emoji 1. No answer (tmux before 3.6 has no such option, a timeout, an unknown value) is the
  version's behaviour (`TERM_PROGRAM_VERSION`, which tmux sets since 3.2): tmux 3.4 and 3.5 widen unconditionally,
  3.3a and older never (their `screen_write_combine`, read in tmux's source; CHANGES: "Add an option
  variation-selector-always-wide" under 3.6). An unstated version is taken for a current one. Pinned by
  `TmuxVariationSelectorOptionTests`.
- 24-bit SGR survives; underline styles are re-spelled per client (`Smulx`/`Setulc`).

### Identifying the clients

Used only for emoji chrome and skin tones.

| Client | `#{client_termtype}` | `#{client_termfeatures}` |
|---|---|---|
| Apple Terminal | empty | bpaste,ccolour,clipboard,cstyle,focus,title (any bare `xterm-256color`) |
| iTerm2 | `iTerm2 3.6.11` | rich (sixel, sync, extkeys, …) |
| Ghostty | `ghostty 1.3.1` | bpaste,ccolour,clipboard,cstyle,focus,RGB,title |
| Warp | `Warp(v0.2026.07.08…)` | as Ghostty |

- Each client from `list-clients`: its XTVERSION termtype, else its owning app via the client's process tree
  (`#{client_pid}`, `sysctl` + `proc_pidpath`; local only). The leaked environment is the first client's, forever: never
  used. **Every** attached client must be recognised, or the emoji chrome goes.
- **Hooks, no polling:** self-cleaning global hooks (index = PID) on attach, detach, session change and
  `client-light-theme` / `client-dark-theme` send SIGWINCH (`TerminalHost.installTmuxThemeChangeHooks()`), which triggers
  an async `list-clients` and colour re-query after a 150 ms trailing-edge resize debounce (so a window-edge drag sends
  one exchange instead of one per step, and a standalone client-change SIGWINCH is answered ~150 ms later). Whether the
  theme hooks fire on a real change is unmeasured.

### Through-tmux results

tmux redraws a VS-15 cell as `⬛ BS BS ⬛︎` and re-emits 👍🏽 verbatim; no compensation reaches the client.

| Client | VS-15 net advance | 👍🏽 advance | Chrome | Tones |
|---|---|---|---|---|
| Apple Terminal 455.1 | 2 | 4 | ⬛ ⬜ (■ □ over ssh) | stripped |
| iTerm2 3.6.11 | 2 | 2 (detached look) | ⬛ ⬜ | stripped |
| Ghostty 1.3.1 | **1** | 2 | **■ □** | kept |
| Warp v0.2026.07.08 | 2 | 4 | ⬛ ⬜ | stripped |
| unknown / silent | — | — | ■ □ | stripped |

- Mouse: SGR 1006 passes through with correct coordinates at `mouse off` (default). Unmeasured: `mouse on`, modifier bits.
- tmux forwards no `ws_xpixel`/`ws_ypixel`: `cellPixelAspect()` is nil.
- Probe under a private `-L` socket and `TUI_CONFIG_DIR`.

## xterm.js — the browser

**Identity:** `TerminalClient.Program.xtermJS`, by `TERM_PROGRAM=xterm.js` (the demo's worker) or its answer
(above), which beats an embedder's own name: VS Code says `vscode`, and answers as xterm.js, whose advances these are.
xterm.js 7 answers XTVERSION as `xterm.js(…)`. Measured xterm.js 6.0.0 in Chromium 148 via
`Tools/Web/glyph-probe.html` (2026-09-05; `data/xtermjs-6.0.0-graphemes-advance.json`). The buffer is the model, so
advance = landing.

**Emoji width is a configuration:** load `@xterm/addon-unicode-graphemes` with `unicode.activeVersion = '15-graphemes'`
(61 of 78 clusters agree with TUI's claim, against 33 with the default tables and 31 with `addon-unicode11`).

- Advance: `Character.xtermJSCursorAdvance` (1 for SF Symbols, bare pictographs, lone RI, Unicode 15+ emoji, spacing
  vowel signs → `ECH` + `CUF`); Devanagari conjuncts (3 vs 2) and LRM/RLM (1 vs 0) over-advance, unrepaired.
- DECRQM recognises `?1049 ?2004 ?1006 ?1002`, not `?2027`; truecolor; SGR mouse; OSC 8 followed by the page's
  `linkHandler`; underline styles and colour under WebGL. Block elements and corner triangles fill the cell under WebGL,
  not the DOM renderer (Safari 27.2), which is undetectable.
- Clipboard, notifications, progress, pointer shapes: undetermined; sent only with `TUI_OSC52` / `TUI_NOTIFICATIONS` /
  `TUI_PROGRESS` = 1.
- Graphics: none in core 6.0.0; `@xterm/addon-image` 0.10.0-beta answers Kitty `OK` but drew nothing
  (xtermjs/xterm.js#6132), so TUI's handshake leaves graphics off.

## GNOME Terminal / VTE

**Identity:** `VTE_VERSION` (`8001` = 0.80.1), `GNOME_TERMINAL_SCREEN`; remotely by DA. Measured on GNOME Terminal 3.56.2 /
VTE 0.80.1, Debian 13 arm64, Wayland (2026-10-23). Walk: `String.withGnomeTerminalCursorCompensation()`.

| Class | VTE advance | Claim | TUI |
|---|---|---|---|
| VS-16 pictograph, bare SMP pictograph, lone RI, keycap, Plane-16 PUA, Unicode 16.0 emoji | **1** | 2 | `ECH(claim)` + glyph + `CUF(claim − advance)` |
| VS-15 chrome ⬛︎ ⬜︎ | 2 | 2 | none; `supportsEmojiChrome` |
| Skin tone | base + detached swatch (all bases) | base + 2 per swatch | claimed detached |
| ZWJ sequence | decomposed, joiner 0 | segment sum | — |
| Complex scripts (38 rows) | per-code-point | = claim | none |

Hyperlinks, clipboard, sync, title, progress, graphics: see each topic's table (it honours OSC 8 and nothing else there).

## Windows Terminal and the classic console

**Identity:** both by DA, which tells a classic console from the Windows Terminal tab it was opened from (it inherits
`WT_SESSION`; conhost sets nothing). What a pseudo console answers for other terminals is unmeasured (above). Measured on Windows Terminal 1.24.12741.0 (advance, paint) and 1.25.3131.0 (kitty keys, colour queries,
file links), conhost of Windows 11 build 26300, ARM64, default profiles (Cascadia Mono / Consolas), 2026-11-16 to 20.
Probes `Tools/TerminalProbes/windows/`; records `data/windows-terminal-*.json`, `data/conhost-10.0.26300-*.json`.

**Advance: Windows Terminal.** Mode 2027 permanently set; composes ZWJ, merges tones (traits `.composing`); both screens
agree. `Character.windowsTerminalCursorAdvance`, `String.withWindowsTerminalCursorCompensation()`.

| Class | Advance | Claim | TUI |
|---|---|---|---|
| Bare SMP pictograph (paints 2), lone RI, Plane-16 PUA | **1** | 2 | `ECH` + `CUF` |
| LRM, RLM, U+2060–2064, U+180E | **1** | 0 | none possible |

**Advance: conhost.** No clustering, no zero width: every code point takes a cell, two if wide
(`Character.windowsConsoleCells`, `WindowsHostTests`); traits `decomposedDroppingJoiners`, `detached`, `perCodePoint`.
`Character.windowsConsoleCursorAdvance`, `Character.windowsConsoleRespelling`,
`String.withWindowsConsoleCursorCompensation()`.

| Class | Advance | Claim | TUI |
|---|---|---|---|
| Bare SMP pictograph, Unicode 16 emoji | **1** | 2 | `ECH` + `CUF` |
| Selector after a wide base (⬛︎ 〰️) | 3 | 2 | sent without the selector |
| `e` + U+0301 | 2 | 1 | sent composed |
| Flag 🇺🇸 | 4 | 2 | sent as `US` |
| Keycap 1️⃣ | 3 | 2 | none |
| Uncomposable marks, conjuncts (स्त्र 5 vs 3), conjoining jamo | over | | none possible |

**Paint:** both draw block elements full height without seams, ⬛︎ ⬜︎ as a narrow square + blank, underline styles and
SGR 58; Windows Terminal draws colour emoji, quadrants, strikethrough in text colour only, corner triangles short of the
edges; conhost draws monochrome emoji, no strikethrough, and Consolas lacks quadrants, `▔ ▏ ▕` and corner triangles.
Flags: `supportsEmojiChrome` false, `blockElementsFillTheLine` true, `cornerTrianglesFillTheCell` false.

**conhost's font** (`ConsoleFont`: `GetCurrentConsoleFontEx` + GDI `GetGlyphIndicesW`, at launch and on each
`WINDOW_BUFFER_SIZE_EVENT`; Windows Terminal's pseudo console always names a placeholder `Consolas`):
- No quadrants in Consolas, Lucida Console → `TerminalClient.fontHasQuadrants(_:)` false (corners in whole cells).
- Fallback works only within a same-style run, so coloured key symbols box: keys spelled in ASCII
  (`PlainTerminalText.spellsKeysForItsFont(in:)`; `TUI_PLAIN_TEXT=0` keeps symbols).
- **Stand-ins**: `◀ ▶ ◯` (missing in Consolas/Lucida) become `◄ ► ○` at output (`ConsoleFont.standIns`,
  `FrameDiffWriter.glyphStandIns`).

**Keys (legacy: conhost always, Windows Terminal before 1.25):** xterm spellings; conhost sends ⌃, as `0x0C` (= ⌃L),
so ⌃, is bound only under the kitty protocol. fn-F10, ⌃F1, fn-F1 arrived as nothing.

### Keys under the kitty protocol

Windows Terminal 1.25.3131.0 (1.24 silent; conhost none), 2026-11-19, `keyboard_events_probe.py`, all 31 flags, a Mac
keyboard into the VM, `PROBE_MOUSE_INPUT=0`. Every key per the specification, replayed by `KittyKeyDecoderTests`:
- Text and case, Caps Lock, every release (`:3`), repeats (`:2`), each modifier key (left/right Shift distinct), and
  the legacy-colliding Ctrl keys as themselves (⌃\ `CSI 92;5u`).
- Windows Terminal's own default bindings take their chords first, so the app sees a modifier or a release alone: ⌃,
  ⌥⇧- ⌃- ⌃⇧V ⌃⇧P ⌃⇧N ⌃⇧D ⌃⇧A ⌃⇧. ⌥↩ ⌃⇧↑↓ ⌃⇧Home/End/PgUp/PgDn ⌃⇧K ⌃⇧F ⌃⇧T ⌃Tab ⌃⇧Tab ⌃⇧W — all in
  `TerminalClient.keptChords`. Contextual ones (⌥⇧ arrows, ⌃⇧C) arrive whole. Unmeasured: dead keys, keypad.

**Mouse (both):** SGR press/release; one wheel notch = one report (65 down, 64 up); right 2, middle 1, Alt +8, Ctrl-wheel
+16; drag +32 per cell. Shift is never reported ([XTSHIFTESCAPE](#shift-clicks-reaching-the-app-xtshiftescape)). A
window-activating click: Windows Terminal drops it, conhost sends its release alone. `ENABLE_MOUSE_INPUT` is required by
conhost (`ConsoleModes.raw`).

### A crash

Both, 2026-11-17: `IdleProbe` with `IDLE_PROBE_MODE=crash` (a `fatalError`, 6.3.3 debug) ends with
`STATUS_ILLEGAL_INSTRUCTION`; the unhandled-exception filter restores the cursor, the console modes and mouse reporting,
leaving the frame on the alternate screen as POSIX does. Unmeasured: other key modifiers, scroll regions, a cell's size in
points.

## Measured, not modelled: Contour, Rio, Tabby, WezTerm

The core probe set (`identity_probe.py`, `advance_probe.py` on both screens, `decrqm_probe.py`, `sync_probe.py`,
`osc_colour_probe.py`, `hyperlink_probe.py`, `title_probe.py`), run in each terminal's own window on macOS 15.8.3, arm64,
default settings, 2026-12-06. WezTerm ran with `front_end = "WebGpu"`: its OpenGL front end fails on this VM. Records
`data/<terminal>-<version>-<kind>.json`, and each run's log as `data/<terminal>-<version>-run.log`.

| | Contour 0.8.0.9335 | Rio 0.5.32 | Tabby 1.0.238 | WezTerm 20240203-110809-5046fc22 |
|---|---|---|---|---|
| `TERM_PROGRAM`, `TERM` | `contour`, `contour` | `rio`, `rio` | `Tabby`, `xterm-256color` | `WezTerm`, `xterm-256color` (+ `WEZTERM_PANE`) |
| XTVERSION | `contour 0.8.0.9335` | `Rio 0.5.32` | silent | `WezTerm 20240203-110809-5046fc22` |
| DA1 | `?65;1;3;4;7;9;18;21;22;29;52;314c` | `?62;4;6;22;52c` | `?62;4;9;22c` | `?65;4;6;18;22c` |
| DA2 | `>65;800;0c` | `>0;532;1c` | `>0;276;0c` | `>1;277;0c` |
| DA3 | `C0000000` | silent | silent | `00000000` |
| DECRQM 2004 / 2026 / 2027 | reset / reset / set | reset / reset / set | reset / — / — | reset / reset / permanently set |
| DECRQM 2031 / 2048 / 1049 | reset / reset / reset | — / — / reset | — / — / reset | — / — / **—** |
| kitty keyboard `CSI ? u` | `?0u` | `?0u` | silent | silent |
| OSC 10 / 11 / 4 | answered / answered / 64 of 64 | answered / answered / 64 of 64 | answered / answered / 64 of 64 | answered / answered / 64 of 64 |
| `CSI ? 996 n` | `?997;1n` | silent | silent | silent |
| OSC 8, both screens | swallowed | swallowed | swallowed | swallowed |
| Title: OSC 2, XTWINOPS 22/23 | reported; stack kept | not reported | not reported | not reported |

— = DECRQM answered 0, not recognised. No query printed anything, and mode 2026 set and reset left no byte behind.

- **Tabby is xterm.js inside.** Its DA2 is xterm.js's (`>0;276;0c`), but its DA1 is not xterm.js 6.0's `?1;2c`, so
  `TerminalHost.nameFromDeviceAttributes` does not name it xterm.js, and nothing here says it paints as xterm.js does.
- **WezTerm answers DECRQM 1049 with 0** although it has the alternate screen (`advance_probe.py` ran there). A mode a
  terminal does not report is not proof it lacks it.
- **WezTerm's kitty keyboard is off by default** (`enable_kitty_keyboard`), so its silence is a setting, not a verdict;
  TUI asks at run time either way.
- **OSC 8 is swallowed, not shown to be honoured**: `hyperlink_probe.py` measures parsing; whether a link opens is a
  person's check, not done. `TerminalClient.honoursHyperlinks` stays off for all four.
- **Their advance records measured nothing**: every cluster, `a` included, reads `0` in all four
  (`data/<terminal>-*-advance.json`), so the cursor reports did not move between cluster and cluster. They cannot show
  a mode 2027 answer wrong, and need taking again before anything reads them.
- **Advance and paint.** Both screens' DSR advances are recorded and read by nothing: a cursor report says how far the
  terminal advanced, not what it painted, and none of these four has a pixel record. No width repair is made for any
  of them, and none has a `TerminalClient.Program` model.

## Measured advance table (divergences and key rows)

DSR on the alternate screen (`advance_probe.py`, `PROBE_ALT=1`); ASCII, box drawing, NFD, CJK, `██` and a lone 🏽 match
the claim everywhere. Apple Terminal and Ghostty measure the same on both screens (Ghostty re-measured 2026-10-19),
iTerm2 and Warp do not.
tmux: [its own table](#tmux-cursor-advance); newer iTerm2 and Warp: [iTerm2 3.7.6](#iterm2-376-re-measured),
[Warp](#warp).

| Cluster | Claim | Apple Terminal 455.1 | iTerm2 3.6.11 | Ghostty 1.3.1 | Warp v0.2026.07.08 / 08.26 |
|---|---|---|---|---|---|
| ⬛︎ ⬜︎ (VS-15 chrome) | 2 | 2 | 2 | **1** | 2 |
| ⌚ ⏩ 👍 ✊ (emoji presentation) | 2 | 2 | 2 | 2 | 2 |
| ❤️ ✏️ ⚙️ ⚠️ 🖥️ (VS-16) | 2 | **1** | **1** | 2 | 2 |
| 〰️ 〽️ (EAW base + VS-16) | 2 | 2 | 2 | 2 | **3** |
| 🇺🇸 (flag pair) | 2 | 2 | 2 | 2 | 2 |
| 🇦 (lone regional indicator) | 2 | **1** | 2 | 2 | **1** |
| 1️⃣ #️⃣ (keycap) | 2 | 2 | **1** | 2 | **3** |
| 1⃣ (bare keycap) | 1 | **2** | 1 | 1 | 1 |
| 👍🏽 (SMP base + tone) | per host | 4 | 2 merged | 2 merged | 4 |
| ✊🏻 (BMP emoji base + tone) | per host | 4 | 4 swatch | 2 merged | 4 |
| ☝🏽 (BMP text base + tone) | per host | 3 | 3 swatch | **1** | 3 |
| ☝️🏽 (+ VS-16; stripped before emission) | 2 | 3 | 3 | 4 | 4 |
| 👩‍🚀 / ❤️‍🔥 / 👩🏽‍🚀 (ZWJ, raw) | per host | 5 / 4 / 7 | 2 / **1** / 2 | 2 / 2 / 2 | 5 / 5 / 7 |
| U+100038 etc. (SF Symbols, Plane-16 PUA) | 2 | **1** (paints 2) | **1** (paints 2) | **1** (paints 1) | **1** |
| 🖥 🛡 🕹 🎞 (bare SMP pictograph) | 2 | **1** | **1** | **1** | **1** |
| स्त्र ष्ट्र स्त्री (Devanagari conjuncts)¹ | per host | 3 / 3 / 4 | 3 / 3 / 4 | 2 / 2 / 2 | 3 / 3 / 4 |

¹ 2026-10-19 (iTerm2 3.7.6, Warp v0.2026.09.30); claim per host via `TerminalWidthTraits.textClusters`; the rest in
[complex scripts](#what-the-hosts-advance).

### The claim follows the host

ZWJ and skin-tone claims are per host (`TerminalWidthTraits`, `TerminalClient.widthTraits(of:)`), so TUI does not strip a
modifier or ZWJ component (which changes meaning, e.g. 🏳️‍🌈 → 🏳️), except tmux's detaching bases.
- Detached tone = base width + 2 (👍🏽 ✊🏻 4, ☝🏽 3); decomposed ZWJ = segment sum (+ 1 per joiner where the host draws one).
- Claim = advance for these, so no compensation fires; verified by the wrap test (a row budgeted at the claim must not
  change row; full-width rows end on the last column in normal and inverse video).
- Still misaligned, no rule: Warp keycaps, 〰️, tag flags at 3 ([Warp](#warp)).
- A row-width check cannot find a wrong model: measure an app's clusters with `page_clusters_probe.py`.

### A skipped cell is not a painted cell

`CUF` moves without painting, so on a coloured run the skipped cell shows the default background. `background_probe.py`,
bgfill card, 2026-08:

| Host | Hole under `CUF` alone |
|---|---|
| Apple Terminal 455.1 | every under-advancer |
| iTerm2 3.6.11 | SF Symbols, keycaps, VS-16 |
| Ghostty 1.3.1 | SF Symbols only |
| Warp v0.2026.08 | lone 🇦 |
| tmux | unmeasured |

- TUI: every native walk emits `ECH(n)` + glyph + `CUF`; tmux stays bare `CUF` until measured. `ECH`, not spaces + `CUB`
  (spaces inflate every later width).
- **Fields first, then compensation:** an `ECH` paints in the background in force (Apple Terminal, iTerm2, Ghostty, Warp;
  `ReplayedEraseFieldTests`).
- Rule: every byte reaches the terminal through the advance model exactly once; any new direct-write path owes the same
  ([animation replay](#the-animation-replay-compensates-a-second-time)).

### Bare (selector-less) pictographs

A bare 🖥 (no U+FE0F) is not 🖥️: SMP text-presentation pictographs (🖥 🛡 🕹) claim 2 and advance **1** on all four hosts
while Apple Terminal paints 2 (Apple Color Emoji fallback); BMP text presentation (✏ ❤ ☝) and in-block non-emoji
(🁠 🂡 🬀) are 1, SMP emoji presentation (👍 🀄) 2 (2026-07-14, `advance_probe.py` + `visual_card.py`).
`Character.isBarePictographUnderAdvancer` → `CUF` in every model, tmux's included. Claim rule for U+1F000–1FBFF (2 for
U+1F200–1F2FF and emoji, else 1) measured on all 1361 assigned non-emoji scalars on Apple Terminal 455.1 and Ghostty
1.3.1, 0 disagreements.

### ZWJ: where DSR lies

- Apple Terminal 455.1 paints a composed ZWJ glyph in 2 cells but reserves the decomposed width (5 / 8 / 11) and wraps a
  row budgeted at 2; DSR reports the reserved width. Fixed by software decomposition ([Apple Terminal](#apple-terminalapp)).
- Warp composes tag-sequence flags but advances 3 against a claim of 2 (`flag_scotland`): uncorrectable.

### VS-16 on a keycap base, without the keycap: 1️ #️ *️

`1` U+FE0F (likewise `0`–`9`, `#`, `*`) is a valid emoji presentation sequence (emoji-variation-sequences.txt 18.0), but
not RGI: no Basic_Emoji row and no emoji-test.txt row, so no qualification status; the base is Emoji=Yes only as a
keycap base (Emoji_Component, E0.0). `A` U+FE0F is no variation sequence at all. Claim: `1️` `#️` `*️` 2 (the base is
`isEmoji`, so `terminalWidth`'s VS-16 rule), `A️` 1, `1︎` 1. `advance_probe.py --only vs16_ascii_` (both screens) and
`vs16_ascii_card.py` (three copies between bars, DSR at the row's end, and TUI's `ECH(2)` + cluster + `CUF(1)`), all
2026-12-14 (`data/*-vs16-ascii*.json`):

| Alternate screen | Apple Terminal 455.1 | iTerm2 3.7.9 | Ghostty 1.4.0 (2027 set) | Warp v0.2026.11.18 | tmux 3.8 |
|---|---|---|---|---|---|
| `1️` `0️` `#️` `*️` | paints 2, **1** | paints 2, **1** | 2 | 2 | 2 |
| `©️` (contrast) | paints 2, **1** | paints 2, **1** | 2 | 2 | 2 |
| `1️⃣` | 2 | **1** | 2 | 2 | 2 |
| `A️` | 1 | 1 | 1 | 1 | **2** |
| `1︎` | 1 | 1 | 1 | 1 | 1 |

- **The digit pair is the VS-16 pictograph class** on every host: the same numbers as ⚠️ ©️ in the same run, alone
  and at a row's end (the card's three copies end at exactly three times the lone advance), so
  `isVS16UnderAdvancer` already covers it. Apple Terminal and iTerm2 draw a dark digit two cells wide; a raw row's
  follower lands one cell in, under the ink, and TUI's `ECH(2)` + `CUF(1)` row lands its `X` on the ruler's column.
  Warp draws a pale emoji-font digit in the left cell. Ghostty's ink is unread (a second Ghostty instance's window
  could not be captured).
- **Colour** (`vs16_colour_card.py`, the pairs in red, green and dark grey beside plain digits, 2026-12-14): Apple
  Terminal draws `1️` `#️` `*️` as text, in the foreground colour; iTerm2 draws them black and Warp pale grey whatever
  the colour, as it does `©️` and `⚠️`: emoji-font glyphs, which no colour or fade reaches. Ghostty unread (as above).
  So `Character.isEmojiPresented` (and with it a toast's emoji hiding during its fades) counts the pair as an emoji,
  as the width rule does: blank during a fade on Apple Terminal costs nothing, and full strength on iTerm2 and Warp was
  the defect the hiding exists for. The ASCII spelling (`TUI_PLAIN_TEXT=transliterate`) spells it as the key alone,
  `1`, not as the keycap's `[1]`.
- **Primary screen:** iTerm2 advances the digit pair, `©️` and `1️⃣` 2; Warp advances them 1. Apple Terminal and Ghostty
  as above.
- **Warp's keycap** advances 2 on the alternate screen, confirming the v0.2026.09.30 move noted in [Warp](#warp).
- **Pinned** by `VS16KeycapBaseTests`: each pair's claim under every host's traits, every alternate-screen row above
  against its host's model (read from the records), the bytes each host is sent for `[1️]` (`ECH(2)` + pair + `CUF(1)`
  on Apple Terminal, iTerm2 and GNOME Terminal, whose model is the class's though these rows were not measured there;
  as written on Ghostty, Warp and tmux), and conservation on every host.
- **tmux 3.8 widens any one-cell base + U+FE0F to 2**, `A️` included, against a claim of 1: its
  `variation-selector-always-wide`, which is on by default. See [tmux and U+FE0F](#tmux-and-ufe0f): TUI drops the
  selector from such a cluster under tmux.

### Zero-width characters a text input holds

`advance_probe.py --only zerowidth_`, 2026-11-23, both screens identical
(`data/{apple-terminal-455.1,ghostty-1.4.0}{,-alternate}-zerowidth.json`):

| Row | Apple Terminal 455.1 | Ghostty 1.4.0 (2027 set) | pyte 0.8.2 |
|---|---|---|---|
| U+200B ZWSP, U+FEFF BOM | 1 | 0 | 0, drops the rest of the run |
| U+00AD soft hyphen | 1 | 1 | 1 |
| U+0301 alone | 0 | 0 | 0 |
| `a` U+200B `b` | 3 | 2 | — |

- TUI: the text inputs draw a standalone zero-width character as U+FFFD, one cell everywhere measured
  (`TextFieldHandler.displayCharacter`); a mark merged into the previous character is drawn as is
  (`ZeroWidthCharacterTests`). Soft hyphen claims 1 (`SoftHyphenWidthTests`).
- pyte's dropped run is a PTY-harness artefact. Not measured there: iTerm2, Warp, tmux, WezTerm, kitty, Windows Terminal.

`zero_width_probe.py`, 2026-12-29 (`data/*-zero-width.json`): cells past TUI's claim of 0 that one such character
takes, on its own or between two letters.

| | Apple Terminal 455.1 | iTerm2 3.7.7 | Ghostty 1.4.0 | Warp 2026.12.16 | tmux 3.7c | GNU screen 4.00.03 |
|---|---|---|---|---|---|---|
| U+200B | **1** | **1** | 0 | 0 | 0 | 0 |
| U+FEFF, U+2060, U+180E | **1** | 0 | 0 | 0 | 0 | 0 |
| U+200E, U+200F | **1** | 0 | 0 | 0 | 0 | 0 |
| U+061C | **1** | 0 | 0 | 0 | 0 | **1** |
| U+2066, U+2069 | 0 | 0 | 0 | 0 | 0 | **1** |
| U+200C, U+200D | **1** | 1 alone, 0 between letters | 0 | 0 | 0 | 0 |
| Reorders `אב` | yes | yes | no | no | — | — |
| Reorders `אב` with U+200E after each | no | yes | no | no | — | — |

- Wherever a character takes a cell, a row TUI counts as exactly the window's width **wraps** with autowrap on, in
  mid-screen and on the last row, where it scrolls the screen. With autowrap off it stays on its row. TUI leaves autowrap
  on for Apple Terminal (`keepsAutowrap`), so there it happened to a view's text.
- TUI leaves out of a row what shows nothing and takes a cell there: U+200B, U+2060 and U+FEFF on Apple Terminal, U+200B on
  iTerm2 (`leavesOut(at:after:)`), unless the characters beside it would then join. U+180E shapes Mongolian and the
  direction marks order text, so those are sent, and still take their cell on Apple Terminal.

### Right-to-left text

`bidi_card.py`, 2026-09-01 (versions not recorded): `|<sample>|X` rows, plain and with each RTL run in LRO (U+202D) … PDF
(U+202C).

| | Apple Terminal | iTerm2 | Ghostty | Warp |
|---|---|---|---|---|
| Plain RTL runs keep their columns | yes | yes | yes | yes |
| LRO / PDF | **a one-cell missing-glyph box each** | zero width | zero width | zero width |

- **TUI emits no bidi control** (the override regresses Apple Terminal, is unneeded elsewhere); one arrives only in pasted
  content.
- Widths: bidi controls (LRM, RLM, ALM, U+202A–202E, U+2066–2069), U+2060–2064, U+180E claim 0 (`BidiControlWidthTests`,
  `ZeroWidthScalarTests`; from Unicode properties). Apple Terminal, xterm.js and Windows Terminal advance LRM/RLM 1.
- **Which hosts reorder** (2026-12-29, `zero_width_probe.py`, `אב` read from the window's pixels): Apple Terminal and
  iTerm2 do, Ghostty and Warp don't. U+200E after each letter stops it on Apple Terminal, not on iTerm2. Mixed text
  (`digits_after_rtl`) is still unread.

### RTL characters as image PIXELS — still OPEN

Apple Terminal mirrors a picture made of RTL glyphs (a `TUIImage` `.customRamp` of Hebrew letters), 2026-09-01,
`rtl_image_card.py`: the `hebrew`, `coloured` (SGR per cell) and `positioned` (`ESC[nG` per cell) blocks mirror; only
`lrm` (U+200E after each cell) is correct. It reorders what it stores. U+200E per glyph (`ASCIIConverter`) was reverted:
it displaced the Example's Image page by tens of columns. Open: the `lrm+coloured` and `lrm+wide` blocks are unread; other
hosts unmeasured.

## Complex scripts — 38 corpus rows

Indic, Thai/Lao, Tibetan, Arabic, Hebrew, Hangul jamo and format-control rows (`data/width-corpus.json`). Two claim
rules: **cluster** (`String+TerminalWidth.swift`) and **per-scalar** (`Unicode.Scalar.loneTerminalWidth`); since Unicode
15.1 GB9c a Devanagari conjunct is one grapheme, and they disagree on five rows (`ComplexScriptWidthTests`).

### What the hosts advance

DSR, 2026-10-19, both screens agreed (Ghostty with 2027 set). **Bold** = differs from that host's claim.

| Row | Cluster | Per-scalar | Apple Terminal 455.1 | iTerm2 3.7.6 | Ghostty 1.3.1 | Warp v0.2026.09.30 | tmux 3.7c | GNOME Terminal 3.56.2 |
|---|---|---|---|---|---|---|---|---|
| स्त्र, ष्ट्र | 2 | 3 | 3 | 3 | 2 | 3 | **3** | 3 |
| स्त्री | 2 | 4 | 4 | 4 | 2 | 4 | **3** | 4 |
| 한 as jamo (LVT / LV) | 2 | 4 / 3 | 2 | 2 | 2 | 2 | 2 | 2 |
| कि को कौ किं, កា | 2 | 2 | 2 | 2 | 2 | 2 | **1** | 2 |
| ரா | 2 | 2 | 2 | 2 | 2 | **1** | **1** | 2 |
| ന്‍ (ZWJ chillu), a+ZWJ, a+ZWNJ | 1 | 1 | **2** | 1 | 1 | 1 | 1 | 1 |
| LRM, RLM | 0 | 0 | **1** | 0 | 0 | 0 | 0 | 0 |
| other 22 rows | | | claim | claim | claim | claim | claim | claim |

- **TUI:** `TerminalWidthTraits.textClusters`: `.clustered` on Ghostty, tmux, unidentified hosts; `.perCodePoint` (conjoining
  vowel / trailing jamo after the first scalar priced 0) on Apple Terminal, iTerm2, Warp. Emoji never take the sum. No
  compensation: the models report the claim (`ComplexScriptBorderTests`, `ComplexScriptHostAdvanceTests`).
- tmux advances per code point with its own table (`Mc` marks 0): a tmux pricing would match all 38 rows; pending a tmux
  with another width table.
- **Open:** Ghostty with 2027 reset, kitty, xterm; a lone V/T jamo; paint on every host but Apple Terminal (all rows in
  `TerminalLedgerConformanceTests.awaitingLandingMeasurement`). Measure with `advance_probe.py` and
  `landing_probe.py --wrap`; trust advance over appearances.

### What Apple Terminal paints

455.1 (SF Mono 11), 2026-10-25, `landing_probe.py` over the 38 rows and a 103-row Devanagari battery
(`data/apple-terminal-455.1-complex-script-paint.json`):
- Shaped text is drawn at the font's proportional advance, and **everything after it on the row** (absolute addressing
  included) is drawn that much left; DSR still reports the claim. About one cell lost per non-spacing mark, fractional.
- Nothing re-anchors (`reanchor_card.py`), except store surgery, which deletes glyphs.
- **TUI does not align these scripts on Apple Terminal** (owner, 2026-10-25).
- iTerm2 3.7 and Ghostty 1.3.1 drew the README clip's Hindi row on its claim; their battery paint, and Warp's, unmeasured.

## Glyphs the framework draws

### The framework's own chrome

Status-bar keys (`⎋ ↵ ⏎ ⇥ ⇤ ⌫ ⌦ ␣ ↑ ↓ ← → ⇧ ⌃ ⌥ ⌘`) and drawing glyphs (`◀ ▶ ▼ ▲ ● ◯ ◌ █ ▌ ▐ ▒ ─ │`) **advance 1 on all
four hosts** (Apple Terminal 455.1, iTerm2 3.6.11 and 3.7.6, Ghostty 1.3.1, Warp v0.2026.09.02 and 09.30; alternate screen
2026-10-19; `ChromeGlyphAdvanceTests`). Landing awaits (`TerminalLedgerConformanceTests.awaitingLandingMeasurement`).
`BorderGrip` glyphs (`═ ║ ╝ ━ ┃ ┛`): unmeasured.

#### The ink half: PER HOST

Read by a person on `overhang_card.py`, 2026-09-04, same versions; font not recorded.

| Glyph | Apple Terminal | iTerm2 | Ghostty | Warp |
|---|---|---|---|---|
| `↵` U+21B5 | contained | contained | **overhangs** | contained |
| `⎋ ⏎ ⌫ ⌦ ␣ ⌥ ⌘` | contained | contained | contained | **overhangs** |
| the other 29 chrome rows, `漢` | contained | contained | contained | contained |

- Unread everywhere: `↩ ↖ ↘ ⇞ ⇟` (`↩` is the status bar's Return: read it on Ghostty first).
- **TUI:** `TerminalWidthTraits.chromeOverhang` (`ChromeOverhang.returnArrow` on Ghostty, `.keyboardSymbols` on Warp,
  `.contained` elsewhere): those glyphs claim 2 and get `ECH(2)` + glyph + `CUF(1)`. Box Drawing and Block Elements can
  never be listed (`CompensationGateTests`, `ChromeOverhangTests`).

### Key symbols — macOS's spelling

`KeySymbols` spells keys as a macOS menu does (`⌃⇧Z`). The 22 key glyphs advance 1 on Apple Terminal 455.1, iTerm2 3.7.3,
Ghostty 1.3.1, Warp v0.2026.09.30, tmux 3.7c; ink as in the table above, `↩ ↖ ↘ ⇞ ⇟` unread. `⇧`, the arrows and `↖ ↘`
are East Asian Ambiguous; every Ambiguous glyph claims 1. Unmeasured: kitty, iTerm2 ambiguous-wide. `TUI_KEY_SYMBOLS=0` or
`Scene.keyNotation(.spelledOut)` spells keys as names.

### Wide scripts past the first plane

Tangut, Khitan, Nushu, the kana supplement (hentaigana) and every ideograph in planes 2 and 3 claim 2 cells, as Unicode's
East Asian Width gives them. Unmeasured on every host; one with an older table may advance 1.

### Ambiguous characters drawn wide: the startup probe

Hosts with the setting (documented): iTerm2, Apple Terminal, GNOME Terminal, WezTerm, xterm, mintty; none on Ghostty,
Warp, kitty, Windows Terminal, tmux. **TUI:** `TerminalAmbiguousWidthQuery` rides the startup colour exchange (concealed
`─●` at row 2 of the alternate screen, then a cursor report: column 3 narrow, 4–5 wide); wide turns off span writes
(`FrameDiffWriter.writesSpans`) and moves bands whole-width. Open: every host's answer.

### The drop-operation badge

`DropOperation.badgeGlyph` `+ ↗ ⊘`: advance 1 on Apple Terminal 455.1, iTerm2 3.7.4, Ghostty 1.3.1, Warp v0.2026.09.30,
tmux 3.7c. Ink unmeasured.

### A button's face at each control size

Faces (`ButtonFaceEdges.swift`, `ControlEnds`) use `▕ ▏ ▄ ▀ ▗ ▖ ▝ ▘`, `( ) [ ] < > ╭ ╮ ╰ ╯ ┌ ┐ └ ┘ ─ │ ⟨ ⟩` and enclosed
glyphs (`Ⓐ ① ⓿ ⊕ ◉ 🅐` …): all advance 1 on the four hosts (iTerm2 3.7.4–3.7.5; `*-alternate.json` or hand DSR), except
base + U+20DD, **2 on Apple Terminal**. `▙ ▛ ▜ ▟` and Braille have no committed record
(`ChromeGlyphAdvanceTests.awaitingAdvanceMeasurement`). Ink unmeasured.
- **Block Elements fill the line** except on Apple Terminal (`blockElementsFillTheLine`, through tmux via
  `ClientCapabilities`); a gradient there keeps one colour per cell.
- **Bracket pairs** (`compact_glyph_card.py`, 2026-10-17): `⦇⦈ ⦉⦊ ❲❳ ❪❫ ❨❩ ⟦⟧ ⟨⟩` clean on all four; on Warp
  v0.2026.10.14 `⦅⦆` overhangs, `⸨⸩` is not drawn, `⟮⟯` is off-centre (also iTerm2). Any pair via
  `ButtonBorderShape.brackets(_:_:)`.
- **A double-width scrollbar's arrows** (`scrollbar_arrow_card.py`; TUI never sends DECDWL): `◢◣` / `◥◤` read as one
  solid arrow on iTerm2 3.7 and Ghostty 1.3.1 (drawn shapes), small but whole on Warp v0.2026.10.14, two separate
  triangles on Apple Terminal 455.1. DECDWL: honoured by Apple Terminal and iTerm2, ignored by Ghostty and Warp. TUI:
  `cornerTrianglesFillTheCell` on iTerm2, Ghostty and unmeasured hosts; `▲▲`/`▼▼` on Apple Terminal and Warp.

### A fill that starts within a cell

`TrackRenderer.MirroredEdge` (complementary eighth block, `mirrored_ramp_card.py`): clean on iTerm2 3.7.6 and Ghostty
1.3.1; a sliver shows on Apple Terminal 455.1 (glyph short of the line). Warp, kitty, xterm.js unread.

### The search field's ✕

`.searchable` draws `✗` (U+2717, Neutral, row `chrome_cross`), not ⓧ (Ambiguous, colour). Advance unmeasured.

### A file panel's ↰

`FilePanelPathBar` draws `↰` (U+21B0, Neutral, row `chrome_enclosing_folder`); advance unmeasured. Row icons are emoji only
where `supportsEmojiChrome`.

### A switch under Lines: ○ ● ⦗ ⦘

`ControlEnds.SwitchTrack` uses `○` (Ambiguous) and `⦗ ⦘` (Neutral): advance unmeasured; `⦗ ⦘` share a block with `⦅⦆`,
which overhangs on Warp.

### Notification glyphs: ℹ️ ✅ ⚠️ ❌

`NotificationStyle.glyph`, claim 2 (`advance_probe.py --only chrome_emoji_`, alternate screen): ℹ️ and ⚠️ advance **1** on
Apple Terminal 455.1 and iTerm2 3.7.6, 2 on Ghostty 1.4.0 and Warp v0.2026.10.21; ✅ ❌ 2 everywhere — each host's VS-16
model (`ChromeGlyphAdvanceTests.emojiChromeAdvancesAsModelled`). Emoji ignore SGR, so meaning rests on shape and border.
Unmeasured: GNOME Terminal, tmux, kitty.

### Underline shapes and colours

Read by the owner from `line_style_card.py`, 2026-10-18; kitty unread.

| Sent | Apple Terminal 455.1 | iTerm2 3.7 | Ghostty 1.3.1 | Warp v0.2026.10.14 |
|---|---|---|---|---|
| `4` | yes | yes | yes | yes |
| `21` | no | yes | yes | no |
| `4:2` | green background | yes | yes | yes |
| `4:3`–`4:5` | background colour | yes | yes | plain |
| `58;5;n` | misread (blink, background) | yes | yes | misread (bg/fg change) |
| `58:2::r:g:b` | ignored | yes | yes | ignored |
| `9` | not drawn | yes | yes | yes |
| `9` + `58` | not drawn | coloured | text colour | — |

Apple Terminal drops colons (`4:3` → SGR 43). **TUI** (`TerminalHost.lineStyles`): underline colour only in colon form;
double is `4:2`, never `21`. iTerm2, Ghostty, tmux: all; Warp: `4:2` and `4`; Apple Terminal and unmeasured hosts: `4`.

### SF Symbols over a session from elsewhere

`TerminalClient.drawsSFSymbolsAtLaunch` → `EnvironmentValues.drawsSFSymbols`: `TUI_SF_SYMBOLS=1` always, `0` never, unset =
local font present **and** `SessionLocality.isLocal()`. Unmeasured: which terminals draw them over ssh.

### Canvas glyph grains

`Canvas` uses pictures where `KittyGraphics.isSupported`, else quadrants; half blocks where the font has none
(conhost in Consolas) or `blockElementsFillTheLine` is false (Apple Terminal, measured above: an upper quadrant's ink
starts 5 of 28 pixels below the line's top, where a neighbouring field cell starts at it); sextants and octants only
via `.canvasGrain(_:)` (a missing glyph draws a box). In half blocks a two-colour cell is `▄` on the top's field, which
fills the line, so only a lone `▀` over nothing shows the gap. Sextants and octants: not measured.

## What an ANSI colour actually paints

Palettes measured with `palette_probe.py` (OSC 4/10/11): Apple Terminal 455.1 "Basic" (2026-08-24), iTerm2 3.7.1
"Default" and Ghostty 1.3.1 default (2026-09-14). Warp v0.2026.09.02 does not answer OSC 4. Every colour TUI chooses
itself is a palette role (RGB) or `Color.default`, never a fixed ANSI slot.

- **Apple Terminal 455.1 "Basic"** is a LIGHT terminal (black on white). 15 of 16 slots differ from xterm's, all muted
  (red 153,0,0; yellow 153,153,0; blue 0,0,179; white 191,191,191; slot 0 matches); the cube and grey ramp match xterm.
- **iTerm2 3.7.1 "Default":** 16,16,16 on 250,250,250; slots close to xterm's (blue 46,67,192, slot 0 21,25,30).
- **Ghostty 1.3.1** (Tomorrow Night): `#ffffff` on `#282c34`; slot 0 `#1d1f21` (a 16-colour image cannot paint darker),
  blues and cyans desaturated (`#81a2be`, `#8abeb7`). Not defects.
- Full 16-slot values: run `palette_probe.py` (earlier revisions of this file list them).

#### What that costs, computed

- Apple Terminal's muted palette gives every name more contrast on its white page than xterm's table predicts (yellow
  3.04:1, not 1.70); `.ansi(.yellow)` and `.ansi(.white)` are below 4.5:1 on either table.
- Contrast and quantisation use the REPORTED slots (xterm's table would pick another slot for 43–67% of colours); a slot
  short of a contrast floor is swapped for another name, never re-spelled as RGB.
- `30–37`/`90–97` and `38;5;0–15` name a slot of the user's scheme (OSC 4 can change any of 0–255); `38;2` is exact
  though a host may still adjust it; `39`/`49` are the user's default (`Color.default`).

### Asking the terminal for its colours: OSC 10, 11, 4 and `?996n`

`osc_colour_probe.py` (tmux also `tmux_colour_harness.py`), 2026-09-14, macOS 15.7.9, Light appearance. Latency is
order-of-magnitude.

| Host | OSC 10 / 11 | OSC 4 (0–15) | `?996n` | Reply terminator | Latency |
|---|---|---|---|---|---|
| Apple Terminal 455.1 | 0,0,0 / 255,255,255 | all 16 | silent | always BEL | ~0.1 ms |
| iTerm2 3.7.1 | 16,16,16 / 250,250,250 | all 16 | `997;2` | always ST | **~15–20 ms** |
| Ghostty 1.3.1 | 255,255,255 / 40,44,52 | all 16 | `997;2` (**also on a black background**) | mirrors query | ~0.05 ms |
| Warp v0.2026.09.02 (light) | 17,17,17 / 255,255,255 | **silent** | silent | mirrors query | ~0.03 ms |
| tmux 3.7c | a client's (below) | one client's | tmux answers | mirrors query | ~0.1 ms |
| GNU screen 4.00.03 | silent | silent | silent | — | — |
| Windows Terminal 1.25 | answered | answered | silent | not recorded | not recorded |
| conhost 26300 | none | none | none | — | — |

- Replies are `rgb:`, 4 hex digits per channel; accept BEL and ST whatever was sent. iTerm2 alone sets `COLORFGBG=0;15`.
- Ghostty's `997` contradicts its own OSC 11, so `997` means "re-ask". `TerminalColorQuery.resolve` ranks the reported
  background, then `997`, then `COLORFGBG` (ignored under tmux and screen). conhost: `GetConsoleScreenBufferInfoEx`
  (`TerminalColorQuery.classicConsoleReport()`).
- Not measured: `?996n` under Dark; Apple Terminal with a dark profile; ssh.

#### What the framework asks at startup

`TerminalClient.detectColors(using:)`, once, after graphics detection, with a TTY in raw mode:
- Native: OSC 10, 11, OSC 4 × 16 (ST), `CSI 5n` — 170 bytes, one write; waits for the fence or 0.5 s; result in
  `TerminalColors.current`. Round trip measured only on Apple Terminal 455.1 (0.28 ms).
- tmux: OSC 10, 11, `CSI 5n`; the slots after the first frame (`TerminalColorRequester`), unawaited, because tmux holds
  the fence ~0.5 s when its client is silent.
- Riding the same write, ahead of the colours and so ahead of the fence: DECRQM for 2004, 2026, 2027, 2031 and 2048
  (`TerminalModeReport`, 45 bytes), of a host DECRQM is safe for (above, "Asking the terminal — Device Attributes"). No
  round trip of its own. The answers (`TerminalClient.answeredModes`, `0` and `4` both "unsupported") are first hand
  and shown in `TerminalClientQuirks`. `TerminalColorStartupTests`.
- **Taken at the terminal's word** (`TerminalClient.modeVerdicts`, provenance `queried`), unless TUI has measured that
  terminal answering that mode wrongly: then the measurement wins (`TerminalClient.modeOverrides`, provenance
  `measured`, each with its record; `TerminalModeTrustTests`). The overrides on record: iTerm2 `4` for SGR-Pixels mouse
  (1016), which works (3.7.6, `pixel_mouse_probe.py`); WezTerm `0` for the alternate screen (1049), which it has
  (20240203, core probe set). Neither mode is asked at startup. Of the five that are, no measured answer is a lie:
  every `0` (GNOME Terminal 3.56.2 for 2026; conhost 26300 and Tabby 1.0.238 for 2026, 2027, 2031 and 2048; Rio,
  WezTerm and Windows Terminal for 2031 and 2048) is of a mode no record shows the terminal having, and every `1`–`3`
  of one no record shows it lacking. What each verdict changes:
  - 2026: `0` or `4` holds no frame (below, "Synchronized output").
  - 2004: `0` or `4` and bracketed paste is not asked for again on a resume (the startup's request went before the
    answer). No measured terminal answers so.
  - 2031: likewise for colour-scheme reports: Rio, Tabby, WezTerm, Windows Terminal and conhost answer `0`.
  - 2027: `2` (recognised, reset) sets grapheme clustering, put back on exit, on Ghostty and on a terminal TUI has no
    model of, whose widths TUI takes to be clustered (`TerminalWidthTraits.composing`); never on another modelled
    host, measured as it comes. No width trait follows from a `0`: the two non-clustering hosts measured (xterm.js,
    conhost) advance differently from each other (स्त्र 3 and 5; `TerminalClient.widthTraits`).
  - 2048: recorded only. TUI does not set in-band resize: on a native host its report would outrank `COLUMNS`/`LINES`
    and race SIGWINCH (`Terminal.getSize`), so using it needs its own design. Contour answers `reset`; Rio, Tabby,
    WezTerm, Windows Terminal and conhost `0`; the others are unmeasured. A report that comes anyway (the mode left
    on by another program; NOT MEASURED that a host keeps it on after that program exits) is believed until
    `TIOCGWINSZ` gives a size other than the one it gave when the report came
    (`Terminal.standingWindowSizeReport`): a resize while the app is stopped sends the app no report.
- Asked again on resize, resume, tmux client or theme change, focus regained and a `997` report; late replies are merged
  by `TerminalColorRefresher` (`Tools/Smoke/colour_query_smoke.py`).

#### tmux 3.7c

- OSC 10/11: answered from what the **earliest-attached** client reported at attach (asked twice, never again).
- OSC 4: forwarded to the **most recently active** client only, so fg/bg and slots may come from different clients; a
  silent client holds the fence ~500 ms (pane output is not held). Multi-pair OSC 4 works.
- `?996n`: tmux answers itself, from the client's background.

### Colour-palette update notifications (mode 2031)

With `?2031h`, a host that repaints its palette sends `CSI ? 997 ; Ps n` unprompted (`osc_colour_probe.py`,
`PROBE_SUITE=m3m7`; `data/ghostty-1.3.1-m3m7.json`). `?2031h`/`l` is swallowed by all of Apple Terminal 455.1, iTerm2
3.7.1, Ghostty 1.3.1, Warp v0.2026.09.02, tmux 3.7c, screen 4.00.03. DECRQM `?2031`: iTerm2, Ghostty and tmux (per pane)
track it; Warp and screen are silent; Apple Terminal is silent and **prints one cell**.
- TUI: `Terminal.enableRawMode` sets 2031 after `?1004h`, `disableRawMode` resets it; sent blind
  (`Tools/Smoke/suspend_probe.py`). Asked at startup (above, "What the framework asks at startup"): a terminal that
  answers `0` or `4` is not asked for it again on a resume.
- No host sent `997` on enable. Unmeasured: a real theme change on any host; tmux forwarding a client's report.

### A host may recolour a foreground it cannot read

Warp's `appearance.text.enforce_minimum_contrast` defaults to `only_named_colors`: an illegible NAMED foreground is
lightened (`38;2` only under `always`). `bold_bright_card.py`: half blocks with fg == bg band at cell pitch in
16-colour pictures — bold block only on iTerm2 (bold as colour), plain and bold on Warp, neither on Apple Terminal or
Ghostty. TUI: a cell whose two pixels match is a SPACE with only a background (86.5% of cells at 16 colours on the demo
photo).

### Bold is a COLOUR on some hosts

Bold with a `30`–`37` foreground paints the bright twin on some hosts; backgrounds and `38;2` never change.

| | Apple Terminal | iTerm2 | Ghostty | Warp |
|---|---|---|---|---|
| Brightens bold | no ("Use bright colors for bold text", off in Basic) | **yes** (`Use Bright Bold`, default on) | no (weight; `bold-color`) | no (measured) |

- TUI: `ASCIIColorMode/foregroundSurvivesBold` — half blocks are emboldened only where the fg has no twin. Rule: no
  decorative bold or faint over one of the sixteen.
- On iTerm2 a bold label in a standard slot is already the twin, so a hover's lift to the twin shows no change
  (inferred).

### Without colour: what `.noColor` relies on

`NO_COLOR` (`ColorRequest.swift`) leaves state to attributes and glyphs: reverse video for focus, bold for a selected tab
(`TerminalClient.drawsBold`), `░ ▒ █` for scroll thumbs, faint for disabled. Faint (`faint_card.py`, 2026-11-07) dims on
Apple Terminal and iTerm2 (light); on Warp (light) it leaves the default fg, bright blue and 256 orange unchanged, so where
`TerminalClient.drawsFaint` is false disabled is faint + italic (`ANSIRenderer.applyPersistentDisabled`). Ghostty
unmeasured (`faint-opacity` 0.5 documented); kitty unmeasurable on the VM.

### Reverse video (SGR 7)

- **Cursor:** SGR 7 prints nothing and text advances normally on Apple Terminal 455.1, iTerm2 3.7.1, Ghostty 1.3.1, Warp
  v0.2026.09.02, tmux 3.7c, screen 4.00.03 (`osc_colour_probe.py`, `PROBE_SUITE=m3m7`).
- **Paint** (`reverse_video_card.py`, by eye, 2026-09-19): correct on iTerm2, Ghostty, Warp, tmux; Apple Terminal wrong
  only in the 24-bit reference column (the latched faint, [Apple Terminal](#apple-terminalapp)). The per-row matrix (rows
  A–J, keys 1–6) is not recorded on any host; record new readings with version, theme and date.

**What a reversed cell paints.** SGR 7 exchanges the pair in force, so TUI states both beside it
(`ESC[7;<ink>;<field>m`) wherever a highlight's colours cannot be measured and at `ColorDepth.noColor`. Open: Warp's
minimum contrast on a reversed cell.

## Shorter spellings of a row: measured 2026-12-29

`Tools/TerminalProbes/row_bytes_probe.py` writes each of three spellings beside the longer one it stands for, and
compares the two: on the window's own pixels, or for tmux in its own grid (`capture-pane -e`), and for GNU screen in
the grid of a tmux it draws to. The records are `data/<host>-<version>-row-bytes.json`.

| Host | `CSI C`, `CSI n C` along a row | SGR 22 to 29 | `CSI 2K` erases with the background |
|---|---|---|---|
| Apple Terminal 455.1 | as an absolute move | honoured (blink and strike didn't show) | yes |
| iTerm2 3.7.7 | as an absolute move | honoured (blink didn't show) | yes |
| Ghostty 1.4.0 | as an absolute move | honoured (blink didn't show) | yes |
| Warp v0.2026.12.16.08.18 | as an absolute move | honoured (faint, blink and conceal didn't show) | yes |
| tmux 3.7c | as an absolute move | honoured, all of them | yes |
| GNU screen 4.00.03 | not after an emoji (below) | honoured (conceal and strike didn't show) | yes, `defbce` on or off |

"Didn't show" is an attribute whose sample looked like plain text, by the host's nature or in the still picture taken
of it, so that its off-code says nothing. Not measured: GNOME Terminal, xterm.js, Windows Terminal, the Windows
console and kitty.

Two answers TUI doesn't rely on. **GNU screen 4.00.03** counts U+1F333 as one column, so a relative move after it lands
a column left of the absolute one; TUI writes a row holding such a character whole. **Warp** answered a `CSI 99 C` that
would pass the margin with column 128 of 124; TUI never moves past it. On the others it stopped at the margin.

## Erasing with a background set: `ESC[2K`

A built row opens with the page's background and `ESC[2K`, then its text, then padding to the right edge in that
background. On a host with "background colour erase" the erase alone paints the row, and the padding is bytes that
change nothing; on a host without it the erase paints the terminal's OWN default colour, and only the padding gives
the cells right of the text the page's background.

So `FrameDiffWriter` leaves the padding out (`trimmedWholeLine`: 4.3% of first-frame bytes over Stress's 92 cases by
0dee084b1's count) only on the hosts in `hostsThatEraseWithTheBackground`: iTerm2, Ghostty, Warp and tmux, measured
above. The owner's ruling (2026-12-27): off by default, on where it is known to work. Apple Terminal erases so too,
and stays out: its rows are repainted at the right edge for other reasons. Inside GNU screen no host is identified, so
the padding is sent; it erased with the background here in both settings, against its documentation, which says that
it does so only with `defbce on`. Why wasn't looked into.

## Moving along a row: `CSI C` between spans

Where a row changed in places, `FrameDiffWriter` writes each changed span of cells. The first span on a row is
reached by an absolute move (`CSI row;col H`). On the hosts in `hostsThatMoveAlongARow`, those measured above, a later
span on the same row is reached by a relative one, `CSI C` for one cell or `CSI n C` for more, counted from where the
span before it ended (up to 9.9% of a Stress case's bytes, by the change's own count). On any other host, an
unidentified one included, every span has its absolute move.

**What it relies on:** after a span's bytes the cursor is at exactly `span.column + span.cellCount`, and `CSI n C` moves
`n` cells. A span is only made of a row whose every cell is one column wide (`ANSIRowCells` declines a row with a cursor
move, a hyperlink or a multi-cell claim), a span that ends at the right edge is followed by an absolute move (the
pending wrap there is not relied on), and a row drawn by Sixel keeps absolute moves.

**Why the gate:** an absolute move re-anchors every span, so a character that a terminal advances differently from
TUI's count spoils one span; with relative moves it shifts every later span on that row, until the row is next written
whole.

## Turning an attribute off: SGR 22 to 29 in a delta

Between two styled runs TUI writes the difference between their SGR states (`SGRState.appendRendered`). Until
2026-12-26 a run that turned an attribute off was spelt from a reset (`ESC[0;…m`, restating both colours) because no
single off-code was taken to be safe everywhere. It now writes the ECMA-48 off-codes: `22` (bold and faint, restating
whichever of the two stays on), `23` italic, `24` underline, `25` blink, `27` reverse, `28` conceal, `29` strike.
`21` is never written: terminals disagree on whether it is "bold off" or "double underline". The reset is kept where
an underline colour is in force and where it is the shorter spelling (3.9% of one captured session's bytes, under 1%
of two others, by the change's own count).

**What it relies on:** each off-code being honoured wherever its on-code is. A host that ignored one would keep the
attribute on until the next reset. No host measured above did. `22`, `27` and `29` were already written elsewhere before
the change (the SGR writer, the opacity blend, the strike sweep); `23`, `24`, `25` and `28` in a delta are new.

The off-codes still go to every host, an unidentified one included.

## Asked together at launch: mode 5522, `CSI 14 t`, and tmux in one call (not measured)

Three changes of 2026-12-26 cut the round trips before the first frame by sending questions together. Recorded
2026-12-27 from the code and the changes' own messages; none was measured with a probe.

| What is sent together | To which hosts | Relies on | Measured? |
|---|---|---|---|
| DECRQM `?5522` on the colour exchange ([above](#what-the-framework-asks-at-startup)), after the other mode questions and before the colours and the fence | Ghostty, kitty, WezTerm, foot (`TerminalClient.mayAskMIMEClipboard`) | the host answers it, or ignores it, in order and before `CSI 5 n`'s reply; a host that sends the question back is caught by the echo guard (`echoesModeQueries`) and not asked again | **Not measured** on any of the four as part of this exchange. Asked alone, kitty answers `2` ([OSC 5522](#osc-5522-clipboard-any-mime-type)); Ghostty, WezTerm and foot are not recorded there either |
| `CSI 14 t` on the same exchange, in place of a round trip of its own | iTerm2, where the tty reports a pixel size | `CSI 14 t` moves no cursor and writes nothing; its reply (`CSI 4 ; height ; width t`) can't be taken for another reply; iTerm2 answers it before the fence | **Not measured** in the combined exchange. That iTerm2 3.6.11 answers `CSI 14 t` asked alone is [recorded](#a-cells-size-in-points--what-the-hosts-report-and-in-which-unit) |
| `list-clients -F … ; display-message -p <separator> ; show-options -svq variation-selector-always-wide` as one `tmux` call (`TerminalHost.probeTmux()`), started off the main actor beside the terminal's own exchange | tmux | the three commands' output comes in order; `show-options -svq` exits 0 with nothing on a tmux that lacks the option, so the client list is kept | tmux 3.7c: three runs, timings only (seven `tmux` calls before the first frame became three; the combined one took 5.0 to 5.6 ms). An older tmux, and one without the option: **not measured** |

tmux's hooks (a client attaching or detaching, a theme change) are installed after the first frame, not before it.
For the few milliseconds between, tmux has no hook. A client change in that window is covered: the capabilities are
asked again once the hooks are in. A theme change in it is **not covered** by anything in the code: the colours are
those of the launch exchange until the next report.

To measure the first two: a probe that sends the combined request and prints the replies in the order they arrive,
on Ghostty, kitty, WezTerm and foot for `?5522` and on iTerm2 for `CSI 14 t`, directly and under tmux. For tmux: the
combined call on the oldest tmux still supported.

## OSC 8 hyperlinks

Probe `hyperlink_probe.py`; code `TerminalClient.honoursHyperlinks(_:)`, `TerminalHyperlink`. Every host swallows any
OSC, so emitting is safe (a wrong guess costs a dead link). "Honours" is not queryable.

| Host | Honours | Reveal / open |
|---|---|---|
| Apple Terminal 455.1 | no | — |
| iTerm2 3.6.11 | yes | ⌘-hover shows the URL (OSC 8 only); ⌘-click opens |
| Ghostty 1.3.1 | yes; refuses `file:///` (empty host) | ⌘-shift-hover shows the URL |
| Warp v0.2026.08.26 | **no, by decision**: its link handling excludes the alternate screen (`TUI_HYPERLINKS=1` overrides) | — |
| tmux 3.7c | stores (`capture-pane -H`); forwards only to clients with `hyperlinks` (from XTVERSION: iTerm2 yes; Ghostty, Warp, Apple Terminal no) | — |
| GNOME Terminal 3.56.2 | yes | Ctrl+click |
| Windows Terminal 1.25 | yes; refuses `file://<this machine>/…` | dotted underline, Ctrl+click |
| conhost 26300 | no (swallowed) | — |

- Shift-click is not a bypass: Ghostty and Warp select text, iTerm2 opens.
- A link the terminal opens reaches the user's browser even over ssh; one the app opens runs on the server, so TUI opens
  none itself by default (`TUI_OPEN_URLS`, `Scene.opensURLs(_:)`): a `Link` shows its destination.
- **Encoding:** ST; non-printable bytes percent-encoded; `file://<hostname>/path` (`TerminalClient.localHostName`; no host
  on Windows Terminal); URIs over 2083 encoded bytes not linked (VTE and iTerm2 drop them).
- **Open:** whether iTerm2, Ghostty, kitty open `file://<hostname>/path`; a link split around an unlinked blank.

## The window title: OSC 2, and its stack (XTWINOPS 22 and 23)

`TerminalHostState` pushes the title (`CSI 22;2 t`) before its first OSC 2 and pops it (`CSI 23;2 t`) on no title,
suspend, exit and fatal signal; OSC 2, not OSC 0. `title_probe.py` (`data/*-title.json`):

| Host | Swallowed, both screens | `CSI 21 t` reply | Keeps the stack |
|---|---|---|---|
| Apple Terminal 455.1 | yes | none | unmeasured |
| iTerm2 3.7.6 | yes | none (default settings) | unmeasured |
| Ghostty 1.3.1 | not run | only with `title-report = true` (documented) | — |
| Warp v0.2026.09.30 | yes | none | unmeasured |
| tmux 3.7c | yes; the pane's title (outer window only with `set-titles on`) | none | **yes** |
| GNOME Terminal 3.56.2, Windows Terminal, conhost | yes | none | unmeasured |

Owed: a look at the GUI hosts with `title_probe.py --hold 20`.

## Progress and attention: OSC 9;4, OSC 9 and BEL

`.terminalProgress(_:)` sends OSC 9;4 on change (every 5 s, except under tmux) where
`TerminalClient.honoursProgressReports` (`TUI_PROGRESS`); under tmux only while every client has `progressbar`.
`\.requestAttention(_:)` sends OSC 9 where `TerminalClient.honoursNotifications` (`TUI_NOTIFICATIONS`), else `BEL`. Toasts
with `desktop:` fall back to a local system notification (`osascript`/`notify-send`, `TUI_SYSTEM_NOTIFICATIONS`).

| Host | OSC 9;4 bar | OSC 9 notification | Bell | Sent |
|---|---|---|---|---|
| Apple Terminal 455.1 | no | no | its own | neither |
| iTerm2 3.7.6 | yes ("Enable Progress Bars"; default unread) | yes | visual (default profile) | both |
| Ghostty 1.3.1 | yes (`progress-style`, default on; unrefreshed bar removed after ~15 s, documented) | yes (`desktop-notifications`, default on) | Dock bounce while unfocused, 🔔 in tab title | both |
| Warp v0.2026.09.30 | no | no | its own | neither |
| tmux 3.7c | keeps per pane, no timeout; forwards changes to `progressbar` clients (iTerm2, mintty; not Ghostty, Apple Terminal, Warp) | **not forwarded** | forwarded | progress |
| GNOME Terminal 3.56.2 | no | no | bell | neither |
| Windows Terminal | drawn (tab + taskbar) | no (bell marks the tab) | — | neither |
| conhost | no | no | — | — |
| kitty 0.49.1 | yes from 0.47 | yes; ignores `4;…` from 0.38 | — | neither (not modelled) |

tmux MEASURED 2026-10-19 (`progress_probe.py`, `data/tmux-3.7c-progress*.json`; only changes forwarded; a later client
gets the current bar); other rows documented.

### Whether a notification appears

Measured 2026-11-10, macOS 15.8.3:

| Route | Its window in front | Another app in front |
|---|---|---|
| Ghostty 1.4.0 OSC 9 | nothing posted | banner |
| iTerm2 3.7.6 OSC 9 | posted, no banner | banner |
| `osascript display notification` | posted as Script Editor's | same |

So `.whenInactive` matches the terminals. The `osascript` route needs Script Editor's notifications allowed
(`SystemNotifier` checks and warns once). Owed: a look at the bar
on Ghostty and iTerm2 (`progress_probe.py --hold 20`); leak checks on Apple Terminal and Warp under `TUI_PROGRESS=1`.

## OSC 52 clipboard writes

`ESC ] 52 ; c ; <base64> ESC \`; no host acknowledges. Every copy goes through `ClipboardWriter`, one route per copy:
(1) OSC 52 where the host writes it by default (`TerminalClient.clipboardWrites`); (2) the local helper (`pbcopy`,
`wl-copy`, `xclip`, `xsel`) only when `SessionLocality` shows the user at this machine; (3) OSC 52 where the host MAY
write it ("Sent to the terminal's clipboard"); (4) "Not copied". Spelling: selector `c`, ST, never empty or malformed
(Ghostty clears the clipboard), never `?`; sent outside the 2026 hold. `TUI_OSC52=1`/`0`.

| Host | Writes OSC 52 | DA1 lists 52 | Rung | Evidence |
|---|---|---|---|---|
| Apple Terminal 455.1 | no | no | — | MEASURED |
| iTerm2 3.7.6 | only with "Applications in terminal may access clipboard" (off by default); then up to 512 KiB, 1 MiB cut to 786,430 bytes | yes, either setting | 3 | MEASURED 2026-10-19 |
| Ghostty 1.3.1 | yes by default; ST, BEL, empty selector; up to 1 MiB whole | yes | 1 | MEASURED 2026-10-19 |
| Warp v0.2026.09.30 | no | no | — | MEASURED |
| tmux 3.7c | `external` (default) ignores; `on` keeps a buffer and forwards to `clipboard` clients | no (tmux's own) | 3 | MEASURED; through a Ghostty client unmeasured |
| GNU screen 4.00.03 | bare dropped; DCS-wrapped passes (below) | — | 3 | MEASURED 2026-10-24 |
| GNOME Terminal 3.56.2 | no | no | — | MEASURED 2026-10-23 |
| Windows Terminal, conhost | yes, base64 ≤ 32,756 bytes (`largestClipboardWrite(of:)`) | yes | not recorded | MEASURED 2026-11 |
| kitty, WezTerm, foot | yes by default | — | 1 | documented |

None printed anything. Records `data/*-clipboard*.json`; probe `clipboard_probe.py` (`--destructive`, `--manual`). Open:
kitty; empty or malformed payloads everywhere.

### OSC 52 through screen and tmux

What a keeper passes on (`keeper_passthrough_probe.py`, 2026-10-24, no GUI terminal; record
`data/keepers-screen-4.00.03-tmux-3.7c-passthrough.json`):
- **screen 4.00.03:** bare OSC 52 dropped; a BEL-terminated write in DCS strings of at most 256 bytes passes whole (to
  64 KiB tested); one DCS of 260 bytes or more is dropped whole (the limit counts `ESC P` and `ESC \`). TUI cuts at 256
  (`STY`, ruling D4X-LOCALITY) and reports "Sent".
- **tmux 3.7c:** bare passes only with `set-clipboard on`; wrapped (`ESC P tmux;`) passes with `allow-passthrough on`
  (64 KiB whole). TUI sends it plain under `on`, else wrapped where `allow-passthrough` is `on`/`all`; `writeRecipients`
  checks whether every client is inside screen ("Not copied"). Passthroughs carry text only.
- Nested (tmux inside screen): screen drops the passthrough's bare write, so TUI sends nothing. Unmeasured: screen 5,
  tmux past 64 KiB.

## OSC 5522 clipboard: any MIME type

kitty's protocol (<https://sw.kovidgoyal.net/kitty/clipboard/>): `type=write` / `type=wdata` per MIME type, answered
`DONE` or an error; support via DECRQM `?5522` (0 or 4 = none). TUI asks only Ghostty, kitty, WezTerm, foot
(`TerminalClient.mayAskMIMEClipboard`); where supported a copy sends every form plus `text/plain` (`TUI_OSC5522=1/0`).

| Host | DECRQM 5522 | Write |
|---|---|---|
| Apple Terminal 455.1, Warp | no reply | no |
| iTerm2 3.6 | `4` | no |
| Ghostty 1.3.1 | NOT MEASURED (protocol only on its development branch) | |
| GNOME Terminal 3.56.2, Windows Terminal, conhost | swallowed / no | no |
| kitty (version not recorded) | `2` | `DONE`; types landed (owner, 2026-10-17) |

Paste events (mode 5522, kitty ≥ 0.44.1) are set where supported: from kitty's source, UNMEASURED.

## Pointer shapes (OSC 22)

`View.pointerStyle(_:)` → OSC 22 in the host's names when the shape under the pointer changes (`Terminal.showPointerShape`,
`PointerShapeHost`); re-sent after any mouse-mode change (Ghostty resets on one); the empty name at teardown.
`TUI_POINTER_SHAPES=0`/`1`/`apps`. Probe `pointer_shape_card.py`.

| Host | Since | Names | Detected by | Measured |
|---|---|---|---|---|
| Apple Terminal, Warp | — | none | not sent | — |
| iTerm2 | 3.5.0 | 19 X11 names (no grab, zoom, diagonals) | `TERM_PROGRAM`, `LC_TERMINAL` | 3.7.6: named shapes draw, others show the I-beam; a new shape shows only after a click; reset works |
| Ghostty | 1.0.0 | CSS (+ X11 aliases) | `TERM_PROGRAM`, `TERM` | 1.3.1 macOS: 13 shapes draw; `col-resize`, `row-resize`, diagonals, zoom ignored (pointer keeps its last shape). Reset UNMEASURED |
| tmux, GNU screen, zellij | — | unknown if forwarded | not sent | UNMEASURED |
| kitty, foot, xterm | 0.31.0, 1.12.0, patch #367 | CSS; CSS + X11; X11 cursor font | `TERM`, `KITTY_WINDOW_ID`, `XTERM_VERSION` | UNMEASURED |
| Windows Terminal 1.25, conhost 26300 | — | none | not sent | 2026-11-19: pointer never changed |

- Ghostty's macOS app draws only some CSS names (`SurfaceView.setCursorShape`), so TUI maps (`PointerShapeHost.ghosttyName`):
  dividers → `ew-resize`/`ns-resize`, diagonals and zoom → `default`; applied to every Ghostty (ssh hides the platform).
- Open: Ghostty's reset (`PointerShapeHost.resetIsMeasured` false); unmeasured hosts' reset on quit and Ctrl-Z.
  `pointerVisibility(_:)` stays refused unless a host has a hiding name.

### Hiding the pointer — source-read 2026-12-20

**No terminal lets an app hide the pointer.** Every hiding a host does is its own, while the person types, and the
next move of the mouse shows the pointer again, so none can hide it while the pointer steers something (a paddle, an
aim). Read from each host's source at its development head on 2026-12-20, and from the shape table in the installed
Ghostty 1.4.0 binary; not seen on screen (the pointer is not in a screenshot here, and placing it needs the owner's).

| Host | OSC 22 name that hides | Hides itself | App control |
|---|---|---|---|
| Ghostty 1.4.0 | none: `terminal/mouse.zig`'s `Shape` is CSS's names without `none`; an unknown name is dropped | `mouse-hide-while-typing` (macOS: `NSCursor.setHiddenUntilMouseMoves`) | none |
| kitty | none: the 30 CSS names of its pointer-shapes page and some X11 aliases; `screen.c` refuses any other name, shape unchanged | `mouse_hide_wait` | none |
| foot | none: `cursor-shape-v1`'s names, else the cursor theme's; its `hidden` shape is internal | `[mouse] hide-when-typing` | none |
| iTerm2 | none: `screenSetPointerShape`'s 23 X11 names (19 up to 3.6.11); an unknown name gives the default pointer | not read | none |
| xterm | none: X11 cursor-font or Xcursor-theme names | `pointerMode` resource | XTSMPOINTER `CSI > Ps p` (a private CSI, not a DECSET): `2`/`3` hide on every key, mouse mode or not; "redisplayed if the user moves the mouse" (xterm(1)) |
| WezTerm | no OSC 22 at all (`wezterm-escape-parser/src/osc.rs` has no 22) | `hide_mouse_cursor_when_typing` | none |
| Apple Terminal 2.14, Warp, Windows Terminal, tmux | no OSC 22 (see the table above) | — | none |

- So `pointerVisibility(_:)` stays refused (decisions C-O12-2): an inert one would compile a SwiftUI game, but its
  pointer would stay. A game steered by the pointer keeps a shape that says so — `.pointerStyle(.rectSelection)`, the
  crosshair, where the host draws one (iTerm2, Ghostty, kitty, foot, xterm).
- XTSMPOINTER is not sent: it hides only until the next move, and changes the user's own setting for the session.

## Focus reporting (mode 1004)

Set by `Terminal.enableRawMode`, reset on quit and suspend; `ESC [ I` / `ESC [ O` move `ScenePhase` between `.active` and
`.inactive` (`AppRunner.terminalFocusChanged`) and focus out clears hover. A host without it stays `.active`; a crash
leaves 1004 on.

- **tmux 3.7c** (measured, uncommitted harness): `select-pane` away/back sends a pane with 1004 `ESC[O`/`ESC[I` only
  with `focus-events on` (set before attach); tmux sends `?1004h` to the client only when it is on and the client answers
  DA1. Clients must re-attach after the option changes; DECRQM in a pane reports the pane's mode only.
- Recognised (DECRQM) by Windows Terminal and conhost.
- **Native hosts:** all UNMEASURED (Apple Terminal, iTerm2, Ghostty, Warp): window blur, tab switch, ⌘-Tab, report on
  enable, focusing click. Planned probe `focus_probe.py` (not committed).

## Synchronized output (mode 2026)

TUI holds each frame that writes a row (one write, image deletes inside the hold); teardown sends the end marker first.
Asked at startup (`TerminalModeReport`): a terminal that answers `0` or `4` has no frame held
(`Terminal.applyModeVerdicts`), so GNOME Terminal 3.56.2, conhost and Tabby 1.0.238 are sent no hold; one not asked,
Apple Terminal among them, is sent it as before. **Not under tmux**
(`TUI_SYNCHRONIZED_OUTPUT=1` forces it, whatever the terminal said). `SynchronizedOutputTests`,
`TerminalModeClaimTests`.

| Host | Implements | DECRQM `?2026` | Unended hold |
|---|---|---|---|
| Apple Terminal 455.1 | hypothesis no | not asked | — |
| iTerm2 3.7.3, 3.7.6 | hypothesis yes | `reset` | unknown |
| Ghostty 1.3.1, 1.4.0 | yes (source) | `reset` | ends after 1000 ms (`sync_reset_ms`) |
| Warp v0.2026.10.21 | hypothesis yes | `reset` | unknown |
| tmux 3.7c | takes the hold, does not forward it, repaints the whole pane at its end | — | unknown |
| GNOME Terminal 3.56.2 | no | `0` | — |
| Windows Terminal | recognised | `reset` | unknown |
| conhost | no | not recognised | — |
| Contour 0.8.0.9335, Rio 0.5.32, WezTerm 20240203 | not measured | `reset` | unknown |
| Tabby 1.0.238 | not measured | not recognised | — |
| kitty | hypothesis yes | UNMEASURED | unknown |

- The pair prints nothing (iTerm2 3.7.3, Ghostty 1.3.1). Ghostty painted an erased row mid-frame for unheld one-row frames
  (a toggle flicker), hence every row-writing frame is held.
- tmux cost (`tmux_scroll_probe.py`, 120×39): one changed cell 6,198 bytes held vs 38 unheld; hence off under tmux.
- SIGKILL or SIGSTOP mid-frame freezes the display until the host's timeout.
- Open: whether hosts defer a delete to the hold's end; hold timeouts; Apple Terminal and kitty. Probe `sync_probe.py`.

## Graphics protocols, and a parser gap

Design and bytes: `Documentation/Images and terminal graphics/Terminal graphics protocols.md` ("graphics notes").

**Apple Terminal parses OSC and does NOT parse DCS or APC** (`graphics_probe.py`, 455.1): OSC 1337 swallowed; DCS Sixel
printed (+21 columns); APC Kitty printed (+1 row, +39 columns). DCS and APC are sent only on positive evidence. The
handshake brackets its payload with DECSC/DECRC (`ESC 7`/`ESC 8`) and an erase — DECSC, not `CSI s`, which Ghostty reads
as DECSLRM under mode 69.

**tmux and GNU screen keep an APC string for themselves** (2026-12-29, each on a PTY of its own, sent the handshake's
transmit, place and delete): tmux 3.7c makes it the pane's title, the last one standing (`Ga=d,d=I,q=2,i=…`), with
`allow-passthrough` on or off, and leaves the title alone with `allow-set-title off`; GNU screen 4.00.03 makes it the
window's hardstatus (`%h`), each in turn. Neither printed anything or answered but to the DSR fence. So neither is sent
the handshake (`TerminalGraphicsQuery.isAskable`). zellij: unmeasured, still asked.

### What each host advertises

| Host | Sixel in DA1 | Kitty `a=q` | Unicode placeholder |
|---|---|---|---|
| Apple Terminal 455.1 | no | silent | silent |
| iTerm2 3.6.11 | yes | `OK` | `OK`, needs all three diacritics¹ |
| Ghostty 1.3.1, 1.4.0 | no | `OK` | `OK` |
| Warp v0.2026.08.26, 10.21 | no | `OK` | refused by name (`UnicodePlaceholderUnsupported`) |
| tmux 3.7c | yes | silent | silent |
| GNOME Terminal 3.56.2 | no | silent (swallowed) | silent |
| Windows Terminal 1.24 | yes | none (issue #8389 open) | — |
| conhost 26300 | no | — | — |

¹ iTerm2 draws nothing without the spec-optional third mark (`placeholder_spelling_probe.py`); the encoder writes all
three.
- `XTGETTCAP Su` is not a Sixel signal (iTerm2 says absent, Ghostty present): use DA1.
- Every render-path command sets `q=2`, or acknowledgements arrive as keystrokes. Ghostty acknowledges deletes with
  silence.

### Deflated transmissions (`o=z`)

The handshake sends a 32×32 block as 26 deflated bytes (`TerminalGraphicsQuery.compressionProbeID`); on `OK`, with a
`SystemZlib`, every image is sent deflated. `TUI_GRAPHICS_COMPRESSION=0` disables it. Ghostty 1.3.1: acknowledged and drawn
identically to raw (2026-10-19, `data/ghostty-1.3.1-graphics-compression.json`). iTerm2, Warp: unmeasured.

### The image placeholder

U+10EEEE advances **one cell, on every host** measured (Apple Terminal 455.1, iTerm2 3.6.11, Ghostty 1.3.1, Warp;
`placement_probe.py`), so it is exempt from the Plane-16 compensation (`Unicode.Scalar.terminalImagePlaceholder`).
- Pixels of another aspect than the box: Ghostty 1.3.1 and iTerm2 3.7.3 fit them, aspect kept and centred
  (`.scaledToFit()` relies on it; filmed 2026-10-28). kitty, WezTerm unchecked.
- **Name the placement:** a second `a=p,U=1` without a placement id keeps the first size on Ghostty 1.3.1, and draws
  nothing on iTerm2 3.7.6 after a delete; with `p=1` both replace (`replacement_probe.py`, 2026-10-26). Every virtual
  placement names placement 1 (`KittyGraphics.placement(id:columns:rows:)`).
- **Written a few cells at a time.** Since 2026-12-21 the frame writer rewrites only a row's changed picture cells,
  after a cursor move, rather than the whole row (`ANSIRowCells`). A cell carries its id, row and column, so the
  protocol puts it right wherever it lands. Checked on Ghostty 1.4.0 by stream only: fun's games in Pixels mode,
  replayed frame by frame, every 25th frame's cells name held images and agree with their neighbours on where each
  image's corner is. Unchecked by eye, and on iTerm2.
- Across a screen switch (`screen_switch_picture_probe.py`, 2026-11-23, iTerm2 3.7.7 and Ghostty 1.4.0): the image is
  still held after `?1049h` and after `?1049l`/`h`. TUI does not rely on it: suspend and hand-off delete every picture
  (`TerminalImageStore.handBack()`) and the next frame re-sends them.

### A line on a row boundary: kitty classic placements — measured 2026-10-08, Ghostty 1.3.1 and iTerm2 3.7.3

A classic placement draws a 1–2 px line on a row boundary at no cost in rows: a 2048 × 2 px `f=24` strip placed
`a=p,i,p,x=0,y=0,w,h=2,C=1,z` at the run's first cell on the lower row. `hairline_probe.py`; records
`data/{ghostty-1.3.1,iterm2-3.7.3}-hairline.json`. Neither host met a kill criterion.

| Question | iTerm2 3.7.3 | Ghostty 1.3.1 |
|---|---|---|
| Drawn on the boundary | yes | yes |
| Ends at its bars | **no** | yes (643 px for 40 columns) |
| `C=1` holds the cursor | yes | yes |
| Pixel unit | none found (`CSI 16 t` unanswered; `CSI 14 t` in points) | 16 px cells; exact end OPEN (`TIOCGWINSZ` 1592 × 1192 vs `CSI 14 t` 1584 × 1190) |
| `z=-1` on all four bands | yes | no |
| `z=+1` over `│ ┼ █ ▀` | no | yes |
| After `ESC[2J` | line gone, strip kept | line gone, strip freed |
| After `?1049l`/`h` | **line shown on the primary screen** | gone, strip freed |
| Image store | shared | one per screen |
| SGR 53 overline | **not drawn** | drawn |

Both survive `ESC[2K`, overwrite and ECH and are steady at 60 Hz. iTerm2 answers a chunked transmit with `i=0;OK`.

#### What TUI draws

`.hairline` list separators (`ListSeparatorStyle`, `HairlineLayer`):

| Host | Drawn | z |
|---|---|---|
| Ghostty | yes, when the handshake places pictures and `TIOCGWINSZ` gives pixels | `+1` |
| iTerm2, kitty, WezTerm, Rio, Konsole, Warp, xterm.js, others | only with `TUI_HAIRLINES=1` | `-1` |
| Apple Terminal, tmux | never | — |

- None in a list whose environment has `\.terminalGraphics` false, on any host.
- Crop of n columns = n × (`ws_xpixel` // `ws_col`); strips re-placed on resize and resume, deleted on suspend and quit
  (`SIGQUIT` deletes images, not strips). Konsole hides `z<0` under painted cells (source-read). Open: Ghostty's exact
  line end on TUI rows.

### A whole picture as a classic placement

`classic_placement_probe.py`, 2026-11-01 (`data/*-classic-placement*.json`):

| | iTerm2 3.7.6 | Ghostty 1.4.0 | Warp v0.2026.10.21 |
|---|---|---|---|
| `a=p,U=1,q=0` | `OK` | `OK` | refused by name |
| `a=p,q=0` reply | `p,i;OK` | `i,p;OK` | `i;OK` |
| Cursor after, no `C`, from (3,3) | **(4,4)** | (3,4) | (3,4) |
| `C=1` on the last row | no scroll | no scroll | no scroll |
| Source rect `x,y,w,h` | crops | not looked at | **ignored** |
| `z` | not looked at | not looked at | **no effect** (always over text) |

TUI: the handshake (`TerminalGraphicsQuery`) asks a classic-placement question with cursor reports (off row 1); hosts
without placeholders draw `Image` as classic placements at `z=1`. Warp (`TerminalClient.classicPlacementsCrop`) is sent
each visible rectangle as its own image (exact, 2026-11-02). Source-read: Konsole and WezTerm crop.

**A picture under text** (classic placement at z=-1, `frost_over_image_card.py`, 2026-10-26): Ghostty 1.3.1 draws it
below glyphs, above a default field (cells must state `ESC[49m`); iTerm2 3.7.6 refuses ("invalid payload"); kitty
unmeasured. `TerminalClient.picturesUnderTextSupported` is Ghostty only; `TUI_PICTURES_UNDER_TEXT=1` forces it.

### What a picture costs Ghostty to draw

Measured 2026-12-21 on Ghostty 1.4.0, macOS 15 in a VM (a paravirtual GPU), a 193 x 66 window, one frame drawn 40 times a
second, with `Tools/Profiling/ghostty_e2e.py --glass` on `picture_streams.py`'s made-up streams. A picture of 160 x 56 cells,
standing still; only a line of text beside it changes:

| The picture's images are | Runs of cells | Shown a second | Late (median) | Ghostty's CPU |
|---|---|---|---|---|
| 160 cells wide | 56 | 38 | 16 ms | 10% |
| 80 | 112 | 40 | 16 ms | 17% |
| 40 | 224 | 35 | 18 ms | 26% |
| 20 | 448 | 39 | 30 ms | 61% |
| 8 | 1120 | **20** | **195 ms** | 98% |
| 4 | 2240 | 10 | 336 ms | 96% |
| 2 | 4480 | 6 | 597 ms | 98% |
| one image, its cells out of order in runs of 8 | 1120 | 20 | 188 ms | 98% |
| one image, in runs of 2 | 4480 | 6 | 588 ms | 98% |

- **The price is per run**: consecutive cells of a row that name consecutive cells of one row of one image. About 40 µs
  each here, every frame Ghostty draws, whatever changed. How many images there are makes no difference, and nor does
  their height: a row is a run of its own.
- Why (`sample`, and 1.4.0's source, `src/renderer/image.zig`): Ghostty makes a placement of each run and draws each with a
  Metal buffer made for it alone (`newBufferWithBytes`, over half the renderer thread's time) and a draw call of its own;
  most of the rest is waiting for the GPU. It queues up to three frames, so a slow frame is also three frames late.
- It goes on READING at full speed: a status request after each frame was answered in 0.2 ms, with the glass half a second
  behind. Nothing an app can ask tells it.
- Bytes are cheap beside that. The same picture sent again whole every frame (176 KB), as one image or as strips four rows
  tall, was shown 37 times a second, 16 ms late, for 47% of a core; as 56 strips one row tall, 31 times.
- Editing an image in place (`a=f,r=1,X=1` with `x`, `y`, `s`, `v`, deflated) costs less than a new image: the cells need
  not be written again. The glass counted the frames by the marks in the window's first row, which are text; that the
  edited pixels reach the screen was seen apart ([below](#editing-a-picture-where-it-stands)).
- **On a Mac's own GPU it costs CPU and a little lateness, not frames** (the owner's Mac, 2026-12-22, the same 40 frames a
  second sent to 193 x 66 cells): 1,120 runs, all 40 shown, 18 to 20 ms late, 35% of a core; one image in 4,480 runs, 40 shown,
  33 to 36 ms late, 121 to 124%; 4,480 different images, 39 or 40 shown, 41 ms late, 154%. The lost frames in the table are
  the VM's.
- A patch to Ghostty that joins the draws of one image's neighbours, built here and not offered to anyone, takes those three
  to 11%, 7% and 43%: [the investigation](../Investigations/Ghostty%20draws%20each%20run%20of%20a%20picture%20on%20its%20own.md).
- Unmeasured: what a run costs iTerm2 and kitty.

### A scaled picture's cells blend with their neighbours in the image

Ghostty (1.4.0's `shaders.metal`) samples a picture linearly, over the whole image. So where a picture is sent at fewer
pixels than its cells have, the outermost pixels of a run take a share of whatever the IMAGE holds past the run, not
of what is drawn beside it. A run cut from the middle of an image, or cells packed side by side in one, show thin
bars of their old neighbours along their edges; the edge of an image itself is clean. Seen 2026-12-21 (fun's Strata and
Lightfoot at 8 x 17 pixels a 16 x 34-pixel cell). TUI therefore draws a picture's cells only from an image of that very
place in the picture, never from a cell that happens to hold the same pixels.

### Sixel

- iTerm2 3.7.6 (2026-11-02, `sixel_probe.py`, `data/iterm2-3.7.6-sixel.json`): text, space, ECH, EL, ED erase pixels per
  cell; `TIOCGWINSZ` 14 × 34 is the true cell; pixels move with a scroll region; the cursor ends on the picture's last row,
  first column. iTerm2 cannot turn its Kitty graphics off (`no_kitty_proxy.py` drops APC to test Sixel).
- **Strips** (`sixel_strip_probe.py`, `data/*-sixel-strips.json`, 2026-12-29): a picture sent as strips of four rows, each
  its own image with colours from register 0, against the same picture whole. **WezTerm 20240203** (in a virtual Mac,
  drawing by Metal) and **xterm 414** (XQuartz, `-ti vt340`): no pixel differs, with 21 colours a strip and with 256, sent
  from the top or from the bottom, and with one strip drawn again. Both answer DA1 with 4; WezTerm says it has 65,536
  registers, xterm 1,024 (its `numColorRegisters` changes that). TUI sends strips to these two, in as many colours as they
  say (`TerminalClient.sixelStripRegisters(profile:registers:)`), and whole pictures to every other Sixel host, unmeasured.
  By default TUI draws in WezTerm by the Kitty protocol's classic placements, which it acknowledges and draws (Example's
  Images page), so strips go out there only under `TUI_GRAPHICS=sixel`.
- Windows Terminal 1.24 (2026-11-16): `CSI 16 t` 10 × 20, `CSI 14 t` 1200 × 600 for 120 × 30; with DECSDM the cursor stays
  at the picture's start.

### Kitty graphics animation

`animation_probe.py` (`data/*-animation.json`); kitty via `animation_kitty_headless.py`.

| | iTerm2 3.7.6 | Ghostty 1.4.0 | Warp v0.2026.10.21 | kitty 0.49.1 (headless) |
|---|---|---|---|---|
| `a=f,q=0` | nothing | `r=2;OK` | `UnsupportedAction` | `r=3;OK` |
| `a=c,q=0` | nothing | `OK` | `UnsupportedAction` | — |
| `e=f` query | `invalid payload` | `EINVAL` | bare `OK` | too old |
| Plays | no | **yes** (seen 2026-11-09) | no | by state |

- The handshake credits playback on an `r=2` reply, not a bare `OK`. `TUI_GRAPHICS_PLAYBACK` is supported,
  off by default (`playbackTrustsHandshake`).
- Source-read: `v=n` is n−1 passes (TUI sends passes left + 1); no catch-up for short delays.

### Editing a picture where it stands

`a=f` with `r=1` draws over the first frame, the picture as it was sent; `X=1` replaces what is there, where the default
blends (a clear pixel would leave the old one). TUI uses it for a tile that changes
([Pictures sent as tiles](../Images%20and%20terminal%20graphics/Pictures%20sent%20as%20tiles.md#edited-in-place)).
Probe: `picture_edit_probe.py`, whose card has each edited picture beside one sent as it should end up.

| | Ghostty 1.4.0 | kitty 0.49.1 | iTerm2 3.7.6 | Warp v0.2026.10.21 |
|---|---|---|---|---|
| Says | `r=1;OK` | `r=1;OK` (headless) | nothing to any `a=f` | `UnsupportedAction` to any `a=f` |
| Holds the edited pixels | yes (its own test, "edit root frame bumps generation") | yes, with and without alpha (headless) | no | no |
| Draws them again | **yes, seen** (macOS 15.8.4, 2026-12-22): all four pairs of the card alike, clear pixels, a whole picture in chunks and 24 edits 40 ms apart among them. The cursor stays | unknown | | |
| Inside a synchronized update | drawn only when it ends (source: the renderer returns while mode 2026 is set) | unknown | | |

- The first edit turns a picture sent as RGB into RGBA in Ghostty's store: a third more memory for that image.
- An edit adds no frame, so Ghostty's animation clock stays off (source: an image with no second frame is skipped). What
  stops it reading, below, was only ever seen with pictures it was playing.
- The handshake asks: a frame added (`r=2`), then the first one edited. The answer counts only if both replies are right,
  since the second question names its own answer. It is acted on (`TerminalClient.pictureEditsTrustHandshake`), in kitty
  too, where the pixels are right and no screen has been looked at; `TUI_GRAPHICS_EDITS=0` turns edits off.

### Ghostty stops reading an app's output after playing an animation itself — measured 2026-11-11, Ghostty 1.4.0

With `TUI_GRAPHICS_PLAYBACK=1`, leaving the Example's animated ball sometimes stalled Ghostty's acceptance of writes for
5–52 s: 1 of 6 long (190 s) plays behind another window; 0 of 44 short plays, 0 of 47 standalone-script runs, 0 of 1 byte
replay. Cause unknown (hypothesis: display-link stop/start in a background window); VM only. Draft report in
`Documentation/Working notes/Ghostty report/` (git-ignored). TUI keeps playback off by default.

## A cell's size in points — what the hosts report, and in which unit

A non-resizable `Image` takes its natural size in points, so TUI needs the cell in points: `CellPointsCalibration`, chosen
at startup and applied to each frame's pixel reading, publishes `\.imageCellPoints` (`nil` = unknown;
`.imageCellPoints(_:)` overrides). The aspect, `Terminal.cellPixelAspect()` (ioctl, sanity band 1.0–4.0, default 2.0),
feeds `\.imageCellAspect` each frame (`.imageCellAspect(_:)` overrides). Probe `cell_aspect_probe.py`.

| Host | `TIOCGWINSZ` per cell | Its unit | `CSI 14 t` per cell | Points | TUI |
|---|---|---|---|---|---|
| Apple Terminal 455.1 | 7 × 14 | points | 7.05 × 14.13 | 7 × 14 | as is |
| iTerm2 3.6.11 | 14 × 34 | retina pixels | 7.125 × 18.32 | 7.125 × 18.32 | `CSI 14 t` once at startup (fenced), ratio to ioctl kept |
| Ghostty 1.3.1 | 16 × 34 (includes padding) | device pixels | 16 × 34 (`CSI 16 t`; `14 t` = grid × `16 t`) | 8 × 17 at scale 2 | ÷ main display's scale, local sessions only |
| Warp v0.2026.08.26 | 8 × 16 | points | — | 8 × 16 | as is |
| tmux | not forwarded | — | — | unknown | aspect nil |
| conhost 26300 | none; window client area 15 × 32 | device pixels | — | 7.5 × 16 at 200 % | `ConsoleWindow.cell()` (`GetClientRect` / grid × 96 / `GetDpiForWindow`), local only |
| Windows Terminal, ssh pseudo consoles | none (0 × 0) | — | Sixel only | unknown | the image fits what it is offered |

- Aspect (ioctl / CSI), default fonts: Apple Terminal 2.000 / 2.005, iTerm2 2.429 / 2.571, Ghostty 2.154 / 2.125, Warp
  1.956 / 2.000. Open: whether iTerm2's CSI value is the better source; which hosts re-report pixels on a font change.
- **Known wrong (open):** iTerm2 3.7.6's `CSI 14 t` is the whole window; its true cell is 7 × 17 (`CSI 16 t`, mouse
  reports), so the calibration is 2 % too wide and 8 % too tall.
- A window moved to a display of another scale keeps the startup scale (Ghostty, conhost).

## Keyboard modifiers on key events

### Command is never reported

- No terminal sends ⌘ on a key event in the legacy encodings. Under the kitty protocol a ⌘ chord the host does not keep
  may arrive as Super (kitty, Ghostty on macOS: DOCUMENTED, not measured).
- TUI: `CommandKeyBinding`; the app names a stand-in once (`.commandKey(.control)`); a real ⌘ matches shortcuts only with
  `.keyboardShortcutsMatchCommand()` (owner ruling B-D1K-1, 2026-10-23).
- Mouse reports differ (iTerm2 sends ⌘ as meta, Apple Terminal ⌥): never design around one macOS modifier.

### Caps Lock and the numeric pad are never reported — in the legacy encodings

- No releases or repeats either (`KeyPress.phase` is always `.down`). Caps Lock gives the capital; a keypad key the plain
  key unless DECKPAM. The kitty protocol reports all of these; shortcuts needing them are undeliverable
  (`KeyboardShortcut.isDeliverableInTerminal`).
- DECKPAM/DECCKM left on by a killed program are reset at startup ([inherited state](#inherited-state-the-defaults-raw-mode-asserts)),
  and every SS3 form is read anyway (`SS3Modifier`, `ApplicationModeKeyTests`, CI `tui_walk.py --application-keys`). Open:
  `printf '\e[?1h\e='` then Example on each host.

### Shift, Option and Control

- **Shift** on a key that typed a character is its case, legacy and kitty alike; `KeyboardShortcut` matches on case
  (deviation: SwiftUI has Shift on `!`).
- **Option:** ⌥→ arrives as `ESC[1;3C` (Alt), `ESC[1;9C` (Meta, "Option as Meta") or `ESC ESC[C` ("Esc+"); `KeyEvent.parse`
  folds Meta onto `alt`; `ESC` + another byte in one read is one chord. `TerminalCapabilities.Feature.optionAsMeta` is
  learnt from an Option chord on a printable. An ⌥ binding is an accelerator, never the only route. Per-host defaults
  expected, not measured; open: ⌥←/⌥→ and ⌥⌃A per host.
- **Control** collides with C0: ⌃H Backspace, ⌃I Tab, ⌃M Enter, ⌃[ Escape; ⌃- ⌃_ ⌃/ all 0x1F. Under the kitty protocol
  they arrive as themselves. Raw mode disables `VINTR`/`VSUSP`, so ⌃C (copy) and ⌃Z (undo) arrive; ⌃Q (0x11, `IXON`
  cleared) is the default quit key (measured on a Darwin PTY and tmux 3.7c, `Tools/Smoke/quit_key_smoke.py`).

0x1C (⌃\\) per chord, measured by the owner 2026-10-06 (`cat -v`, legacy, US keyboard); TUI aliases these
(`TerminalClient.quitByteAliases`):

| Chord | Apple Terminal 455.1 | iTerm2 3.7.3 | Ghostty 1.3.1 | Warp v0.2026.09.30 |
|---|---|---|---|---|
| ⌃4 | nothing | 0x1C | 0x1C | 0x1C |
| ⌃⇧\\ (⌃\|) | 0x1C | 0x1C | `CSI 124;5u` | 0x1C |
| ⌃, | nothing | `,` | `CSI 44;5u` | `,` |

#### The quit key, ⌃\\

Raw mode keeps `ISIG` and the user's `VQUIT`; under `.quitConfirmation` the app masks it to ask first
(`Terminal.maskQuitKey(for:)`, `UnreadQuitKeyWatch`). Under the kitty protocol ⌃\\ is `CSI 92;5u`, then `SIGQUIT`
(`QuitKeyReport`); `StallWatchdog` pops the flags after 1.5 s of unread input so a hung app still quits (Ghostty 1.4.0,
2026-11-09: at the first press). kitty, WezTerm, foot unmeasured.

#### Chords that compete

`NavigationSplitView`'s ⌃⌘S / ⌥⌘S are ⌃S / ⌥⌃S under `.control`. Owner, 2026-09-13 (versions, Option settings not
recorded): ⌃S is `0x13` everywhere; ⌥⌃S is `ESC 0x13` only on Ghostty, plain `0x13` on Apple Terminal, iTerm2, Warp.

### Keys a sheet's grabber uses

Bare ↑ ↓ (reach the app everywhere), Home, End. ⌃↑ ⌃↓ rejected: Mission Control takes them, Apple Terminal strips ↑ ↓
modifiers. Home, End, Page Up/Down UNMEASURED (`key_probe.py`).

### Shifted function keys are re-coded (Apple Terminal)

Measured 2026-07-27 (455): Shift+F5…F12 send F13…F20 (`ESC[25~`…`ESC[34~`); others send `ESC[n;2~`. TUI maps them back on
Apple Terminal only (`KeyEvent.normalizingLegacyShiftedFunctionKeys()` in `Terminal.finalize`); Option+Fn is not
normalised.

### Ctrl-Return is Terminal's own (Apple Terminal)

Measured 2026-12-09 (455.1, macOS 15.8.3; one ⌃↩ from System Events into a raw-mode byte logger): Terminal keeps the
chord and opens a menu of its own at the pointer (New Tab with Profile, then the profiles). With no mouse mode on, the
app gets **nothing**. With `?1003` and `?1006` on, it gets one right-button press at the pointer, `CSI <2;41;13M`, and
no release, so a TUI app opens the context menu of whatever is under the pointer, not of the focused row, beneath
Terminal's menu. Escape closes Terminal's menu. Neither menu hung: both were up within 2 s, and the app's RSS and
Terminal's CPU stayed flat (am, 45 s, its RSS polled every 50 ms). Ctrl-Return as itself (`CSI 13;5u`) needs the kitty
protocol, which Apple Terminal lacks.

### The menu bar's keys — F10 and Alt-letter

- F10 (`ESC[21~`; fn-F10 on a default Mac) enters bar mode (`_MenuBarCore.isMenuBarKey`). DOCUMENTED.
- ⌥letter is `ESC` letter only with Option as Meta. Ghostty 1.4.0's default composes: ⌥F = `CSI 102;3;402u` (measured
  2026-10-28), read via `KeyEvent.optionComposedKey`. Letters from `MenuBarMnemonics`.
- Underlined letters need a lone-modifier report (kitty flag 8): never on Apple Terminal or tmux.

### The redraw key, F5

F5 (`ESC[15~`; Linux console `ESC[[E`) = View ▸ Redraw (`ScreenRedraw`). DOCUMENTED; ⌃L is taken.

### The help key, `?`, `⌥?` and `⇧F1`

- `?` shows the focused tooltip (`TooltipState.helpKey`); ⌥? all tooltips (`ESC ?` with Meta; Ghostty 1.4.0 default
  `CSI 47:191;4;191u`). ⌃? is Backspace (0x7F).
- ⇧F1 (all tooltips), measured 2026-10-28: `CSI 1;2P` on iTerm2 3.7.6, Ghostty 1.4.0, Warp v0.2026.10.21; **nothing** on
  Apple Terminal 455.1.

### The list of keyboard shortcuts' key: F1

F1 (`ESC O P`) opens `KeyboardShortcutOverlay`. No host's default configuration binds it (Apple Terminal 455.1, iTerm2,
Ghostty 1.4.0; Warp not read); not pressed. ⌃F1 rejected (macOS keyboard-access toggle).

### Other keys

- F2 (`ESC O Q`) opens `SettingsPanel`; ⌃, is offered only under kitty disambiguation (`CSI 44;5u`) and not where the
  host keeps it (`keptChords`: Windows Terminal).
- Modified F1–F4 are `CSI 1;m P`…`S` (xterm); `CSI 1;m R` doubles as a row-1 cursor report, so TUI never asks for one on
  row 1 (`CursorReportRequestScanTests`).
- Legacy ⌃⇧letter arrives as ⌃letter, so `FilePanelCommand`'s ⌃⇧ chords fire only under the kitty protocol.

### Modified keys an app did not ask for, the Linux console and rxvt

- tmux 3.7c, measured 2026-11-23 (`tmux_extended_keys_probe.py`): with `extended-keys always`, ⇧↩ ⌃↩ ⌃⇥ ⇧␣ arrive as
  `CSI 27;m;code~` or `CSI code;m u`; off/on send legacy bytes; Control letters stay C0. Open: what iTerm2 and Ghostty
  send tmux.
- DOCUMENTED (terminfo): rxvt Home/End `ESC[7~`/`ESC[8~`, ⇧arrows `ESC[a`…, ⌃arrows `ESC O a`…; Linux console F1–F5
  `ESC[[A`…`E`, ⇧⇥ `ESC TAB`. rxvt's ⇧ with an editing key ends in `$`, not `~` (`kHOM=\E[7$`, `kEND=\E[8$`,
  `kDC=\E[3$`, `kIC=\E[2$`, `kPRV=\E[5$`, `kNXT=\E[6$`, `kf21=\E[23$`, `kf22=\E[24$`), ⌃ in `^` and ⌃⇧ in `@`.
  NOT MEASURED on an rxvt: run `Tools/TerminalProbes/` there before relying on more than terminfo says.
- TUI reads both extended spellings (`KeyEvent.parseModifiedOtherKey`), the console's F1–F5, rxvt Home/End and arrows,
  and rxvt's `$` forms as the key with ⇧; not its `^ @` forms, which are dropped whole (their last byte is a final
  byte). `$` is an intermediate byte, so `ESC [ <digits> $` is ended at the `$` (`endsRxvtShiftedKey`): walked on to
  a final byte, it took the next key typed with it. `ESC TAB` is ⌥⇥ on purpose (`escTabIsAltTab`).

## The kitty keyboard protocol

Spec <https://sw.kovidgoyal.net/kitty/keyboard-protocol/>. Measured only on Windows Terminal 1.25
([its section](#keys-under-the-kitty-protocol)) and in part on Ghostty 1.4.0 (flags 31: a lone Control `CSI 57442;5u`,
⌃\\ `CSI 92;5u`, release `CSI 92;5:3u`). Probes `keyboard_protocol_probe.py`, `keyboard_events_probe.py`; TUI's side
against a spec-playing PTY: `Tools/Smoke/keyboard_protocol_smoke.py` (CI).

- **TUI** asks `CSI ? u` at the head of the startup colour exchange (its `CSI 5 n` fence doubles as "no"; never asked of
  Apple Terminal), pushes `CSI > 31 u` on the alternate screen's stack, asks again and reads keys by the second answer
  (8 without 16 → push again without 8). Pops `CSI < u` on quit, suspend and every catchable fatal signal before leaving
  the alternate screen (`FatalSignalTerminalRestore`). `TUI_KEYBOARD_PROTOCOL=0` stays out. Decoder: `KittyKeyDecoder`.
- Flag 8 alone is dangerous (Return becomes `CSI 13 u`, so a SIGKILLed app leaves a shell that cannot read Return); 16
  makes it safe (text is taken from the report).
- Bit 8 is Super (⌘): a textless chord becomes `KeyEvent.command`. Open: a host sending Option-as-Meta in that bit.

| Apple Terminal | iTerm2 | Ghostty | Warp | tmux | xterm.js | Windows Terminal |
|---|---|---|---|---|---|---|
| not asked | listed (its own CSI u mode deprecated) | listed; no setting | listed (issue comment) | no; `extended-keys` differs, tmux answers the query | listed | 1.25 measured |

"Listed" = in the spec's implementation list (2026-10-04), with kitty, Alacritty, foot, WezTerm, rio. To measure: flags
taken, releases, flag-16 text with dead keys and IMEs, Option per setting, which ⌘ chords arrive.

## Undo and redo

The keys are `UndoCommand.defaultShortcuts` (`.undoShortcuts(_:)` replaces them); documented, not measured.

| Key | Legacy bytes → reading | Kitty protocol |
|---|---|---|
| Undo: ⌃Z | `0x1A` → undo | `CSI 122;5u` |
| Undo: ⌃- / ⌃/ | `0x1F` → undo | `CSI 45;5u` / `CSI 47;5u` |
| Redo: ⌃Y | `0x19` → redo (yank in a text control) | same |
| Redo: ⌃⇧- / ⌃⇧Z | `0x1F` / `0x1A` → undo | `CSI 45:95;6u` / `CSI 122:90;6u` |
| Redo: ⌥_ | `ESC _` if Option is Meta → redo after the ~200 ms dead-sequence wait | `CSI 45:95;4u` |

The status bar names the first bound key the terminal can deliver (`AppUndoKeys.hint(for:sparing:)`).

## modifyCursorKeys (XTMODKEYS)

Read from ctlseqs, NOT measured. `Terminal.enableRawMode` sends `CSI > 1 ; 2 m` (modified arrows as `CSI 1 ; mod X`);
teardown and the signal debt send `CSI > 1 m` (reset to the initial value, `Terminal.inputModesOff`), never
`CSI > 1 ; 0 m` (that sets the obsolete encoding 0). xterm implements it; Apple Terminal ignores it; iTerm2, Ghostty,
kitty, WezTerm, VTE, tmux unmeasured. To measure: after an app quits, `cat -v` shows Ctrl+Left as `^[[1;5D` as before.

## Mouse button codes: bit 7 means two different things

In an SGR button code, `+128` with the wheel bit (64) is a horizontal wheel; without it, xterm's buttons 8–11. TUI
declines 8–11 (`MouseEvent.decodeSGRButton`), so "back" is never a left click. From ctlseqs; no host seen sending them.

## Wheel reports per notch — a host's choice, not normalised

Reports per notch, from a third-party log on one Mac (OpenAI Codex tui2 `scroll_input_model.md`, 2025-12-19; NOT
reproduced): Apple Terminal 3, iTerm2 1, Ghostty 9, Warp 9, kitty 3, WezTerm 1, Alacritty 3. Windows Terminal and conhost:
1 (measured). TUI scrolls 3 rows per report; **not normalised** (owner, 2026-10-12): the speed is the host's users' choice.
No host sends a delta, phase or velocity, so `ScrollPhaseChangeContext.velocity` is (0, 0).

## Shift-clicks reaching the app (XTSHIFTESCAPE)

TUI sends `CSI > 1 s` when mouse reporting goes on and `CSI > 0 s` when it goes off, in teardown and the signal debt
(`Terminal.applyMouseSupport`, `inputModesOwed`). Not sent on Apple Terminal (it reports Shift anyway; a parser ignoring
`>` would read SCOSC). `TUI_SHIFT_CLICKS=0` disables. Probe: `PROBE_SHIFT_ESCAPE=1 mouse_probe.py`.

| Host | `CSI > 1 s` | Shift-click | Status |
|---|---|---|---|
| Apple Terminal | not sent | reported (+4) | documented |
| iTerm2, Warp | nothing documented | selects text | documented |
| Ghostty | honoured under default `mouse-shift-capture = false` | reported (+4) | documented |
| tmux | unknown | — | UNMEASURED |
| xterm | defined (`shiftEscape`) | — | documented; kitty unknown |
| Windows Terminal 1.25 | ignored | not reported (selects text; Shift-wheel lost) | MEASURED 2026-11-19 |
| conhost 26300 | ignored | not reported as Shift | MEASURED 2026-11-19 |

## SGR-Pixels mouse (`?1016`)

Measured 2026-11-01, `pixel_mouse_probe.py` + `pixel_mouse_driver.swift` (24 points clicked in cell and pixel mode;
`data/*-pixel-mouse.json`), one Retina Mac.

| Host | DECRQM `?1016` | Works | Unit | Origin | `CSI 16 t` | `CSI 14 t` | Wrong cells |
|---|---|---|---|---|---|---|---|
| Apple Terminal 455.1 | no reply (prints the query) | no | — | — | no reply | 570 × 343 | — |
| iTerm2 3.7.6 | **4 always** | **yes anyway** | points | 1, text area | 7 × 17 | the whole window | 0 / 24 |
| Ghostty 1.4.0 | 2, then 1 | yes | device pixels | 0, text area | 16 × 34 | grid × `16 t` | 0 / 24 |
| Warp v0.2026.10.21 | no reply | not exercised | — | — | no reply | 992 × 752 | — |
| xterm.js 6.0.0 (source) | 2, then 1 | yes | CSS pixels, floored | 0 | only with `windowOptions.getCellSizePixels` | only with `getWinSizePixels` | — |
| Windows Terminal, conhost | not recognised | no | | | | | |

- `?1006` and `?1016` are one setting, last set wins; `?1016l` falls back to legacy encoding, so return with `?1016l`
  then `?1006h`. Pixel mode reports every motion event.
- **TUI (`PixelMouseNegotiation`):** only while something wants sub-cell locations, and only on Ghostty, iTerm2,
  xterm.js, and kitty / WezTerm / foot / xterm where named (`TUI_PIXEL_MOUSE=0` disables). iTerm2's `4` is ignored
  (`?1006` moving 1 → 2 confirms). Cell size from `CSI 16 t`, re-asked on a grid or `TIOCGWINSZ` change.
- End to end (Ghostty 1.4.0, iTerm2 3.7.6): 16 taps, all correct. Unmeasured: kitty, foot, WezTerm, xterm; other fonts,
  mixed-scale displays.
- Within one cell a held button's move is reported as a drag at the same cell, as a move without it is reported as
  motion (the fun lane's repro, Ghostty and iTerm2, 2026-12-19; not re-measured here). TUI hands such a drag to
  gestures and to the `onMouseEvent` that took the press; a control hears a drag only to another cell, as from a
  terminal reporting cells (`MouseEventDispatcher.saysOnlyWhereInTheCell`).
- On a `Canvas` the fraction is scaled with the row into the canvas's square units (y × `imageCellAspect`, as the
  canvas drew; `CanvasPointerLocationTests`), so a location is exact to the pixel where `imageCellAspect` is the
  reported cell's height over its width. Not yet checked on a terminal (2026-12-19).

## A press with no release

A terminal can report a press and never its release: Apple Terminal's ⌃↩ (a right press, "Ctrl-Return is Terminal's
own"), Windows Terminal's window-activating click (its release dropped), and, reported by the fun lane
(2026-12-19, unmeasured), a left button let go outside the window or behind a multiplexer. TUI takes the next press
of the button as superseding the lost one: the new press's capture replaces its own, a drag and drop under way ends
as over nothing (`MouseEventDispatcher.supersedeLostDrag`), and the gestures its arena began are cancelled, a drag's
`@GestureState` reset with no `onEnded`, before the new press starts them (`GestureStateTests`).

## Inherited state: the defaults raw mode asserts

`Terminal.enableRawMode` (startup, every resume) first sends `Terminal.inheritedDefaults`, undoing modes a killed program
left set; none is restored on exit.

| Sequence | Resets | Cost if left |
|---|---|---|
| `CSI r` | DECSTBM | scrolling confined to an old region |
| `CSI ? 69 l` | DECLRMM (and DECSLRM margins) | rows stop at an old right margin; `CSI s` read as DECSLRM |
| `CSI ? 6 l` | DECOM | positions offset or clamped |
| `CSI ? 1 l` | DECCKM | arrows sent as `ESC O A` |
| `ESC >` | DECKPNM | keypad sent as `ESC O p` |

Shapes measured clean on Apple Terminal 455.1, iTerm2, Ghostty, Warp (`ESC >` not measured); `TerminalOutputTests` pins
the bytes. Effect on hosts UNMEASURED: `printf '\e[5;10r\e[?6h\e[?69h\e[10;40s\e[?1h\e='`, then Example.

## Moving a band of rows: DECSTBM, DECSLRM, DECCRA — measured 2026-11-01

`FrameDiffWriter` moves a band instead of rewriting it where cheaper, capped per host by `ScrollOutput.level`; on by
default, only on measured hosts. `TUI_SCROLL_OUTPUT=off` disables. Study `Documentation/Performance/Scroll regions for
output.md`; probe `scroll_region_probe.py` (pixel comparison, `data/*-scroll.json`).

| | Apple Terminal 455.1 | iTerm2 3.7.6 | Ghostty 1.4.0 | Warp v0.2026.10.21 |
|---|---|---|---|---|
| DECSTBM + SU/SD, IL/DL, IND/RI | ok | ok | ok | ok |
| Exposed rows | pen background | pen background | pen background | pen background |
| DECSLRM (`?69h`, `CSI 11;70 s`) then SU/SD/DL | **ignored: whole width moves** | ok | ok | **ignored** |
| DECRQM `?69` | not asked (prints) | 2 | 2 | no reply |
| DECCRA | ignored | **destination row/column swapped** | ignored | ignored |
| Kitty classic placement in the band | — | stays | **moves** | stays |
| One-row placements at the band's edges (2026-12-23) | — | unmeasured | inside: move; leaving: deleted; beside: stay | unmeasured |
| Kitty Unicode placeholder | — | moves | moves | inconclusive |

- `CSI r` homes the cursor on all four; a treated VS-16 / flag row scrolled, then written at column 40, lands at 40; the
  pixel differential (`drive --replay`) found no difference.
- SU/SD on all four; DECSLRM only to iTerm2 and Ghostty; DECCRA never. No band moves while a graphics mark is on screen
  (`PicturePlacementLayer`, `HairlineLayer`), but for hairlines on Ghostty, which go with a whole-width band
  (`HairlineLayer.follow`). The signal debt (`Terminal.outputModesOff`) owes `ESC 7`, `CSI r`,
  `CSI ? 69 l`, `ESC 8`.

Levels (`ScrollOutput.level`; unasked → maximum with `TUI_SCROLL_OUTPUT`): Apple Terminal `exact`; iTerm2, Ghostty
`exact` → `margins`; Warp `exact` → `residue`; tmux `exact`, nothing while frames are held; GNOME Terminal, xterm.js,
Windows Terminal, conhost and unidentified hosts nothing → `exact` (UNMEASURED). Over ssh a host must still be named;
under GNU screen the leaked outer `TERM_PROGRAM` decides. Unmeasured: kitty, xterm, foot, WezTerm, screen.

## Autowrap off while the app runs — not on Apple Terminal

`Terminal.enableRawMode` sends `CSI ? 7 l`; `Terminal.outputModesOff` sends `CSI ? 7 h` in teardown and the signal debt.
With it off, an over-advanced cluster clips its own row instead of wrapping (and scrolling) and corrupting the diff
model.
- **Apple Terminal keeps autowrap on** (`Terminal.keepsAutowrap`): `FrameDiffWriter.repaintRightEdge` and its clip were
  built for a wrapping row. Decided by the environment as raw mode starts, and again by the terminal's own answer, on or
  off (`Terminal.adoptHost`).
- Peak guard: an over-advancer whose emission reaches past the edge before its `CUB` repair is replaced with spaces
  (`TerminalQuirks.peakAdvance(of:)`, `QuirksRightEdgeClipTests`); Warp's keycaps, EAW-base VS-16 and tag flag go out
  unguarded.
- All hosts UNMEASURED. Card first on Apple Terminal (light, dark) with `printf '\e[?7l'`, then iTerm2 ambiguous-wide,
  Ghostty, Warp, kitty, tmux.

## Where the adaptations live

| Adaptation | Code symbol | Terminals |
|---|---|---|
| Host identification | `TerminalHost.hostProgram(environment:)`, `nameFromDeviceAttributes` | all |
| Emoji chrome allowlist | `TerminalHost.supportsEmojiChrome` | Apple Terminal, iTerm2, Ghostty, Warp, GNOME Terminal |
| Advance models | `Character.…CursorAdvance` (one per host), `String.tmuxCursorAdvance` | per host |
| Width claims | `TerminalWidthTraits`, `TerminalClient.widthTraits(of:)`, read by `Character.terminalWidth` | per host, once at startup |
| Line rewriters | `String+CursorCompensation.swift` (`withCursorForwardCompensation(advance:)`); Apple Terminal's own walk | per host |
| Skin-tone strip | `String.withSkinToneFallback(scope:)` | tmux; no-traits fallback on iTerm2, Warp |
| ASCII-only output | `PlainTerminalText`, `TerminalSymbols.ASCII`, `TextTransliteration`; `TUI_PLAIN_TEXT=1` / `0` / `transliterate` | a non-UTF-8 locale charset; not measured on any terminal |
| Input sequence caps | `Terminal.maxControlSequenceBytes` (16 KiB), `maxStringSequenceBytes` (64 KiB); excess skipped | all |
| Capabilities published | `TerminalCapabilities`, `\.terminalCapabilities` | unmeasured = *undetermined*, not unsupported |

Evidence: `TerminalLedgerConformanceTests` (models against `data/`, known-divergence ledger), `GhosttyWarpCompatibilityTests`,
`StringTerminalWidthTests`, `ComplexScriptHostAdvanceTests`.

### Per-host output pipeline (FrameDiffWriter)

tmux is checked first: its grid is what the output lands in.

| Host | Clip | Then |
|---|---|---|
| Apple Terminal | cursor-aware | `withTerminalAppCursorCompensation()`; right-edge repaint |
| iTerm2 | plain | `withITerm2CursorCompensation()` |
| Ghostty | plain | `withGhosttyCursorCompensation()` |
| Warp | plain | `withWarpCursorCompensation()` |
| tmux | plain | `withSkinToneFallback(scope:)` (`.keepingTmuxMerged` when every client is Ghostty, else `.all`) → `withTmuxCursorCompensation()` |
| GNOME Terminal, Windows Terminal, conhost, xterm.js | plain | their own walks (sections above) |
| anything else | plain | untouched (compensation would corrupt a correct terminal) |

#### The animation replay compensates a second time

The replay (`RenderLoop.replayAnimations`) splices an `AnimatedCellRun`'s frame into a built row, restating each bare
cell's field and style (mechanics: `Opacity as composition.md`). `FrameBuffer.patchingAnimatedCells` strips the render's
compensation for the replaced columns first (at the far edge an `ECH` stays, a `CUF` goes), or the row runs one `CUF`
long (seen on Ghostty with `⬜︎`, Apple Terminal and iTerm2 with `⚙️`). Open: a cell over `ESC[7;39…m`
(`reverse_video_card.py` rows I, J). pyte keeps no SGR 2, so PTY probes cannot see a dim mismatch.

### SGR codes the output path emits

`String.collapsingAdjacentSGR()` states a line's styling once, then deltas. Emitted: `0`; `1 2 3 4 5 7 8 9`;
`30–37 90–97 38;5;n 38;2;r;g;b` and the background equivalents per the depth rules; `39`/`49` (every host here, tmux, the
Linux console). Never emitted: `21 22 23 24 25 27 28 29`; `21` is double underline in ECMA-48 and bold-off on several terminals, so
`SGRState.rendered(changingFrom:)` turns an attribute off by restating from `ESC[0m`.
