# Second-hand terminal sources

What other projects publish about terminals, how each of them found it out, every way each can be wrong for TUI,
and how far TUI may lean on it. The companion of [Terminal compatibility survey](Terminal%20compatibility%20survey.md),
which records what TUI measured itself and stays the canonical record: a fact here is never copied there without a
first-hand measurement.

**The owner's ruling (TERM-ONBOARD-1 and -3, 2026-12-06).** Second-hand data may be used, conservatively. Ask the
terminal itself wherever a question exists; where none does, be cautious about Unicode repairs and anything else that
can be mismeasured, and judge each source by its methodology. A second-hand fact is unverified by TUI and is always
marked so wherever TUI shows or acts on it: `TerminalCapabilities.provenance(of:)` answers `.secondHand(record)`, and a
terminal named only by a second-hand table is a `TerminalClient.Profile` whose `isSecondHand` is true and whose
`program` is `.unidentified`. The features a second-hand source may settle are
`TerminalCapabilities.Feature.secondHandSettled`, the "Settles" rows below; the "Supported only" rows are not yet acted
on.

**The standing rule it sits under** (`TerminalClient`): absent explicit evidence, a terminal renders correctly. A
repair applied to a terminal without the defect breaks good output, so a source that can be wrong about a defect can
never switch a repair on.

## Trust levels

| Level | Meaning |
|---|---|
| **Settles** | May set a capability supported and unsupported, for the terminal and version it measured, where no first-hand answer exists. |
| **Supported only** | May set a capability supported; its "no" is not evidence (a default setting, an untested case). |
| **Identifies** | Its strings (`TERM`, variables, XTVERSION, DA) may name a terminal. Naming switches nothing on by itself. |
| **Informational** | Shown with its provenance in diagnostics; never sets a capability. Usually because TUI asks the terminal itself. |
| **Not usable** | Contradicted by measurement, or its method cannot see what TUI needs. |

**Unicode and width repairs: no second-hand source is usable, for any terminal** (see
[Width repairs](#width-repairs-none-from-second-hand-data)).

## The trust table

| Source | Feature | Level |
|---|---|---|
| ucs-detect | XTVERSION reply, DA1 reply, `TERM`, `TERM_PROGRAM` | Identifies |
| ucs-detect | DECRQM 2026, 2027, 2031, 2004, 1004, 2048 | Informational (TUI asks) |
| ucs-detect | kitty keyboard flags, kitty graphics `a=q`, Sixel in DA1 | Informational (TUI asks) |
| ucs-detect | iTerm2 inline images (cursor moved one cell) | Not usable |
| ucs-detect | widths: WIDE, ZWJ, VS-16, VS-15, flags, Fitzpatrick, languages | Not usable for repairs |
| ucs-detect | spillover, bidi (screenshots) | Informational |
| terminfo.dev, real apps | curly, dotted, dashed underline; underline colour (`58:2::`); strikethrough | Settles |
| terminfo.dev, real apps | double underline | Not usable (tests `21`; TUI sends `4:2`) |
| terminfo.dev, real apps | OSC 52 write, OSC 9 / 777 notifications | Supported only |
| terminfo.dev, real apps | truecolor (pixels) | Informational (`ColorDepth` is not a capability) |
| terminfo.dev, real apps | OSC 8, OSC 22, OSC 9;4 | Not usable (untestable or undecided) |
| terminfo.dev, real apps | sync 2026, kitty keyboard, kitty graphics | Informational (TUI asks) |
| terminfo.dev, real apps | grapheme cursor width | Not usable for repairs |
| terminfo.dev, headless backends | everything | Not usable (parser only) |
| terminfo.dev, published site tables | everything | Not usable (contradicted) |
| tmux `tty-features.c` | XTVERSION prefixes, DA2 codes | Identifies |
| tmux `tty-features.c` | feature lists | Not usable (what tmux sends) |
| chafa `chafa-term-db.c` | environment fingerprints | Identifies (facts only, LGPL) |
| chafa `chafa-term-db.c` | graphics, OSC 8, colour | Not usable |
| notcurses | XTVERSION prefixes, DA3 ids | Identifies |
| notcurses | quirks, `TERMINALS.md` | Informational |
| termstandard/colors | truecolor | Informational |
| Alhadis/OSC8-Adoption | OSC 8 | Informational |
| arewesixelyet | Sixel | Informational (TUI reads DA1) |
| kitty keyboard adopters | kitty keyboard | Informational (TUI asks) |
| contour vt-extensions | sync 2026 adopters | Not usable (stale) |
| terminal-unicode-core | mode 2027 | Nothing to use (no adopter list) |

## The sources

Fetched 2026-12-06 into a scratch directory; commits are exact.

### ucs-detect (Jeff Quast)

`github.com/jquast/ucs-detect` at `954451e21c496bc17e5b97aeaa6b46285fb14a2a` (2026-12-02, v2.3.13), its queries in
`github.com/jquast/blessed` at `12cdc8801c0eb4a1f84eba7315161616b2ee61b5` (2026-11-20). MIT, both, including
`data/*.yaml`. 46 terminals, one run each, 2026-11-13 to 11-26 for most (SecureCRT, Tera Term, SyncTERM and the Linux
framebuffer older).

| Feature | How measured |
|---|---|
| Widths (WIDE, ZWJ, VS-16, VS-15, flags, lone Fitzpatrick, languages) | DSR: `CSI 6n`, write the cluster, `CSI 6n`; passes iff the column moved exactly what `wcwidth` expects (`measure.test_support`). Primary screen. By default only the "contested" clusters, chosen from earlier runs' failures. |
| SPILL | Screenshot (xwd, `screencapture -l`) over a checkerboard: ink outside the DSR advance. |
| Bidi | Screenshot, alternate screen. |
| DEC modes 2004, 2026, 2027, 2048, 1004, 1006, 5522, 2031 | DECRQM reply, raw value 0–4 kept. A timeout drops the mode; a first timeout marks every later mode not queried and drops it too; Terminal.app is never asked. |
| DA1 | Reply kept raw; DA2 never asked. |
| XTVERSION | `CSI > q`; with no reply it falls back to `TERM_PROGRAM`, then an ENQ answerback, recording which (`software_method`). |
| Kitty keyboard | `CSI ? u`, then each flag set and read back. |
| Graphics | Kitty `a=q` reply `OK`; Sixel = DA1 parameter 4; iTerm2 = a one-cell image moved the cursor one cell. |
| Colours | OSC 10/11 replies; the 16-colour palette from a screenshot. |

Each record carries the date, the tool's and `wcwidth`'s versions, the OS name, `TERM`, `COLORTERM`, `TERM_PROGRAM`,
`TERM_PROGRAM_VERSION` — not the OS version, the font in use (most runs force GNU Unifont), or the host under a
multiplexer. The terminal's version can be typed in by the operator.

Ways it is wrong for TUI:
- **A DSR advance is not the paint.** Apple Terminal fails all 1445 ZWJ rows (advance 3–14), but paints a composed
  ZWJ glyph in two cells and reserves the decomposed width (survey, "ZWJ: where DSR lies"); the failure is real, and the
  number does not say which repair works (TUI's is software decomposition, found on treatment cards).
- **"Pass" means "agrees with `wcwidth`",** not with TUI's claim: Ghostty is the only terminal passing VS-15, and the one
  TUI compensates VS-15 glyphs for.
- **Skin tones are tested only as lone modifiers and inside ZWJ sequences.** A base plus modifier (👍🏽), where iTerm2,
  Warp and tmux diverge, is never tried.
- **A missing DEC mode is not "unsupported".** Warp answers DECRQM (`reset` for 2026, measured) and has no modes
  recorded at all; so has tmux.
- **One run, one version, one environment**: Ghostty and Warp were run on Linux, not macOS; most under Xvfb with
  Unifont; tmux, screen, zellij and libvterm inside Ghostty, so their widths mix two terminals' rules.
- **Windows replies may be ConPTY's**, the tool's own footnote says. (Windows Terminal 1.24 answers its own DA1, measured:
  it differs from conhost's.)

**What TUI takes from it** (`Tools/TerminalProfiles/second_hand.py`, pinned to commit `954451e2`, 2026-12-02; data
under the MIT licence). `--import` reads the checkout into `Tools/TerminalProfiles/ucs-detect.json`, the few fields
used per run, and `generate.py` renders that into `TerminalClient+SecondHandProfiles.generated.swift`, which CI
checks is current. A run names its terminal only by a `TERM`, `TERM_PROGRAM` or XTVERSION prefix that is not generic,
appears in that run alone (libvterm's and Zellij's `xterm-ghostty` was Ghostty's, which they ran in), and matches the
terminal's name (Tecolot answers XTVERSION as SwiftTerm, its library). The terminals TUI models or has measured, and
the session keepers, are left out, so TUI's own record always names them. The DECRQM, kitty keyboard, kitty graphics
and Sixel answers become observations, shown in `TerminalClientQuirks`; nothing becomes a capability or a width.

### terminfo.dev (Bjørn Stabell)

`github.com/beorn/terminfo.dev` at `aaddbbf0e0871570767ba2f550163f99c7d8affd` (2026-12-06); the site fetched 2026-12-07
02:33 GMT. Data CC BY 4.0 (`LICENSE`); the CLI package MIT; contributed results asked to be CC0.

Three kinds of subject, which must never be mixed: **real apps** (launched on GitHub's macOS 26 and Windows Server 2025
runners or under Xvfb; `content/probes-apps/`), **headless backends** (a terminal's parser library driven by Termless
with no screen; `content/probes-libs/`) and **multiplexers** (inside kitty). Every app record carries the app's version,
the OS version, a timestamp per probe, the raw replies and the assertion type.

| Feature | How measured, on a real app |
|---|---|
| SGR decorations | Screenshot: a same-run pixel predicate (a wave for curly) against controls (plain text, an invented SGR 99, a single underline). Double underline is sent as `21`. Underline colour as `58:2::255:0:128`. |
| Sync 2026, kitty keyboard, kitty graphics | The query's reply only (DECRPM, `CSI ? u`, `a=q`). |
| Sixel, truecolor | Screenshot against a reference. |
| OSC 52 write | The real clipboard read back, where the run owns one; else left open. |
| Notifications | Delivered to the desktop's notification service, where the run owns one (Linux); else open. |
| OSC 8 | Untestable on every app (no read returns a cell's link). |
| Grapheme | The cursor's width over one ZWJ emoji (DSR). No mode 2027 probe. |

Primary screen, unless a probe enters `?1049` itself. On a headless backend a "✓" means the parser accepted the
sequence, as the site itself says.

Ways it is wrong for TUI:
- **The published site lags the repository.** Its curly-underline page (analysis 2026-09-28) lists Warp and
  Terminal.app "✓ yes", several without a version; the repository's newer screenshot verdicts say Warp v0.2026.11.18
  draws no curly line and Terminal.app 2.15 no strikethrough or underline colour, as TUI measured. Only per-run records
  from the repository are evidence.
- **A different sequence than TUI's.** Double underline is tested as `21`; TUI sends `4:2`, which Warp draws and `21`
  it does not.
- **A default setting reads as "unsupported".** iTerm2 3.6.11's OSC 52 write is unsupported with its default setting;
  the setting is the person's, and no program can read it, which is why TUI leaves iTerm2 undetermined.
- **Headless backends are not their apps**: the xterm.js 6.0.0 library refuses the kitty keyboard query VS Code answers;
  Ghostty's libraries fail the grapheme probe its app passes.
- **Windows Terminal has no decided result**: in 1.21 the console host answered every query.
- One run per configuration, in a virtual machine, on the primary screen.

### tmux `tty-features.c`

`github.com/tmux/tmux` at `ad13dba9dc5854290fb84954c37d01bd35a31312` (2026-12-06; the file 2026-12-04). ISC.

- **Identification:** `tty_default_features` is keyed by XTVERSION prefixes (`iTerm2 `, `ghostty `, `kitty(`, `foot(`,
  `XTerm(`, `mintty `, `tmux `, `Rio `, `WezTerm`) and DA2 codes (77 mintty, 84 tmux, 85 rxvt-unicode); DA1 last as the
  sentinel. These are the terminals' own answers, which tmux merely recognises: **Identifies**.
- **Features** are a hand list of what tmux will *send* the terminal for its own redraws, with no version and no date;
  a `version` field exists and no entry sets it. A `terminal-features` default credits every `xterm*` termtype with
  clipboard, cursor colour and style, focus and title — Apple Terminal and Warp included, which honour no OSC 52
  (measured). iTerm2's list lacks focus. `extkeys` is xterm's modifyOtherKeys, not the kitty protocol. **Not usable.**

### chafa `chafa-term-db.c`

`github.com/hpjansson/chafa` at `6c19a0fa476cd49530dffe96814732d3e86a3047` (2026-11-15). LGPL-3.0-or-later: facts only,
no code.

- **Environment fingerprints** by hand (`TERM`, `TERM_PROGRAM`, `KITTY_PID`, `GHOSTTY_BIN_DIR`, `WEZTERM_EXECUTABLE`,
  `KONSOLE_VERSION`, `VTE_VERSION`, `TERMINAL_NAME=contour`, `MLTERM`, `EAT_SHELL_INTEGRATION_DIR`, …), three version
  gates, no dates. Variables are inherited by a terminal started from another, and `ComSpec` names Windows, not the
  terminal. **Identifies**, weighed as the environment always is (`TerminalHost.hostProgram`).
- **Capabilities**: OSC 8 is assumed for every terminal but the Hurd console, Apple Terminal included, which follows no
  link (measured). **Not usable.**

### notcurses

`github.com/dankamongmen/notcurses` at `365ad53bd92aa3960269f358f59b87d1b0b1ad49` (2026-12-05). Apache-2.0
(`COPYRIGHT`).

- **Identification** by XTVERSION prefixes, XTGETTCAP `TN`, and DA3 ids (`~VTE`, `~KDE`, `~~TY`, `FOOT`): the terminals'
  answers. **Identifies.** (Its `TN=xterm-256color` → XTerm rule is wrong for iTerm2, which answers exactly that.)
- **Quirks** by hand, some version-gated (kitty, foot, xterm, mintty, alacritty, screen, WezTerm), `TERMINALS.md` from
  one Debian workstation with no versions. It corroborates TUI's measurement that Apple Terminal (and Konsole) do not
  consume DECRQM's `$p`. **Informational.**

### The hand lists

| Source | Fetched | Licence | Method and failure modes |
|---|---|---|---|
| termstandard/colors | `39e7c43d`, 2026-11-22 | Unlicense | Hand list of truecolor, mostly unversioned; down-conversion is a separate section but "supports" is asserted, not tested; shells listed as terminals. |
| Alhadis/OSC8-Adoption | `fc83301f`, 2026-11-04 | CC0 | Hand list from pull requests, often "since vX"; tested by a `printf` and a look, on the primary screen; parsed is not told from clickable; absence is ambiguous (Apple Terminal, Warp, conhost unmentioned). Warp's links work only off the alternate screen, which no list can say. |
| arewesixelyet | `5e77ae20`, 2026-10-13 | none stated: facts only | Statuses from documentation and trackers, some with version cutoffs; build and settings flags (tmux `--enable-sixel`, VS Code `enableImages`) hide the default. |
| kitty keyboard adopters (`docs/keyboard-protocol.rst`) | `c5c46c5ae6d7`, 2026-12-07 | GPL-3.0: facts only | Links without versions; partial implementations admitted. |
| contour `synchronized-output.md` | `6adc5717cd2a`, 2026-12-05; table unchanged since 2023-06-18 | Apache-2.0 | Hand table mixing "planned" and shipped; Ghostty absent, Windows Terminal "not yet" (it answers 2026, measured). |
| terminal-unicode-core | `64f53851`, 2025-11-02 | none stated | Defines mode 2027; lists no adopters. |

## Where a source disagrees with TUI's measurement

The best evidence of each source's error modes. "TUI" is the survey's measurement.

| Feature | Terminal | Source says | TUI measured | What it shows |
|---|---|---|---|---|
| DA1, XTVERSION | Apple Terminal, iTerm2, Ghostty, Warp, VTE, Windows Terminal, xterm.js | ucs-detect: the same strings (later versions) | identity table | Agreement: replies are reliable |
| DECRQM 2026 | Warp | ucs-detect: no modes at all | answers `reset` | A sticky timeout drops every mode |
| DECRQM 2026 | GNOME Terminal | ucs-detect (VTE 0.84): 4 | `0` (VTE 0.80) | Both "unsupported"; 0 and 4 alike |
| DECRQM 2027 | Windows Terminal | ucs-detect: 3 | permanently set | Agreement |
| DECRQM | Apple Terminal | notcurses: does not consume `$p` | leaks the final byte | Agreement (a hand note) |
| ZWJ widths | Apple Terminal | ucs-detect 0/1445, terminfo.dev width 8 | paints 2, reserves the decomposed width | DSR is not paint; no repair follows |
| ZWJ widths | xterm.js | VS Code: 10/1445 (ucs-detect), width 6 (terminfo.dev) | composes, with the graphemes addon | The width model is the page's, not the name's |
| Skin tones | iTerm2 | ucs-detect: 5/5 | detaches on BMP bases | Base + modifier never tested |
| VS-15 | Ghostty | ucs-detect: the only pass | compensated for VS-15 glyphs | "Pass" is `wcwidth`'s, not TUI's claim |
| Curly, dotted, dashed | Warp | site: ✓ (no version); repo v0.2026.11.18: no | plain line (v0.2026.10.14) | The site is stale; the repo agrees |
| Curly, dotted, dashed | Apple Terminal | repo 2.15 (macOS 26): yes | 455.1 (macOS 15): `4:3` paints a background colour | **Unresolved**: a new version or a false positive |
| Strikethrough, underline colour | Apple Terminal | site: ✓; repo 2.15: no | not drawn, ignored | The site is stale; the repo agrees |
| Double underline | Warp | repo: no (as `21`) | `21` no, `4:2` yes | Agreement on `21`; TUI sends `4:2` |
| OSC 52 | Apple Terminal, Warp | tmux: clipboard (`xterm*`); terminfo.dev: no | unsupported | tmux's list is not the terminal's |
| OSC 52 | iTerm2 | terminfo.dev 3.6.11: no | undetermined (a setting) | A default is not a capability |
| OSC 8 | Apple Terminal | chafa: yes | no | A blanket assumption |
| OSC 8 | Warp | OSC8-Adoption: unlisted | no on the alternate screen | Screen-dependent; lists cannot say |
| Sync 2026 | Windows Terminal | contour: "not yet" | recognised | Stale |
| Kitty keyboard | xterm.js | terminfo.dev library 6.0.0: no; VS Code: yes | listed | Headless lags the app |
| Truecolor | Apple Terminal | notcurses "no RGB", chafa 256, termstandard "since macOS 26", terminfo.dev 2.15 yes | not measured | Hand lists disagree by version |

## Width repairs: none from second-hand data

No source measures what a repair needs. Every second-hand width is a DSR advance or one cursor width, and TUI's
models need four numbers (survey, "Four numbers, not one"): advance, landing, ink and reserve, and on Apple Terminal a
stored width no cursor move repairs. A DSR number says a terminal *diverges*; it never says which treatment works —
Apple Terminal's ZWJ rows fail by DSR, and every cursor-move repair of them measured worse than software
decomposition. Pass/fail is judged against `wcwidth`, not TUI's claims; base + modifier is untested; and the runs
mostly drew Unifont under Xvfb, so a font or a platform can change the answer.

**The one narrow case that could be argued, left off pending the owner.** A single code point with no composition
(a lone regional indicator, say) whose DSR advance is *less* than TUI's claim. DSR measures the advance directly, and
a CUF up to the claim keeps the row aligned whatever the glyph paints (a narrow paint costs a blank cell, not a
shear). It is safe only if the advance is right for *this* terminal: the same version and platform, and a width table
that does not follow the font (iTerm2's and Apple Terminal's do). ucs-detect records the measured advance of each
failure, so the case could be imported. But a wrong advance makes the CUF itself the shear, the runs drew Unifont
under Xvfb, and Ghostty and Warp were run on Linux where TUI measured them on macOS; so it stays off. **No
second-hand entry carries a width repair, and a test of the generated table refuses one.**

## Measure first-hand next

- Apple Terminal 2.15 (macOS 26): `line_style_card.py`, to settle the curly-underline conflict and its colon parsing.
- Warp's DECRQM answers per mode, and kitty's, with `identity_probe.py`.
- The terminals ucs-detect and terminfo.dev both cover that TUI does not: kitty, foot, Alacritty, Konsole, xterm,
  mintty. WezTerm, Rio and Contour (and Tabby) had the core probe set on 2026-12-06 (survey, "Measured, not
  modelled"); what they still lack is a pixel record, which any width repair would need.
