# Measurement records

Written by a probe and never by hand. These are the evidence behind the
tables in `Documentation/Terminals/Terminal compatibility survey.md`. The doc explains what
the numbers *mean*; these say who measured what, when, and under which
conditions. Twenty-five kinds of file live here:

- **`width-corpus.json`** — the shared cluster corpus: every cluster the
  probes measure and the Swift tests ask about, one id per row, duplicated
  scalar-for-scalar in `TerminalWidthCorpus.swift` (a parity test pins the
  two). A measurement always answers a question something asks.
- **`<terminal>-<version>-<screen>.json`** — ADVANCE records
  (`advance_probe.py`): DSR cursor reports for the curated battery.
- **`<terminal>-<version>-<screen>-<rows>.json`** — PARTIAL advance records
  (`advance_probe.py --only PREFIX`): the same reports for the battery rows
  named `PREFIX…` and the two calibration rows, for rows added since a host's
  last full record, without re-taking the rest. `-chrome-emoji` holds a
  toast's style glyphs (2026-11-08), read by `ChromeGlyphAdvanceTests`;
  `-zerowidth` the zero-width characters a text input holds (ZWSP, BOM, soft
  hyphen, a lone combining mark; 2026-11-23, H-48), on both screens;
  `-vs16-ascii` U+FE0F on `1` `0` `#` `*` and `A`, without the keycap mark,
  with contrast rows (2026-12-14, Q-E), on both screens; `-vs16-base` U+FE0F on
  one-cell bases that are no emoji (a letter, `─`, a space, …; 2026-12-14), on
  both screens.
- **`tmux-<version>-alternate-vs16-base<-variant>.json`** — tmux's advances for
  every `vs16_` row (`advance_probe.py --only vs16_`, in a detached session):
  with tmux's defaults (no variant), with `variation-selector-always-wide off`
  (`-wide-off`), and inside a client attached from Apple Terminal
  (`-apple-client`). The variant is the run's only difference.
- **`tmux-<version>-alternate<-wide-off>.json`** — tmux's advances for the whole
  battery (`PROBE_ALT=1 advance_probe.py`, in a detached session) with its
  `variation-selector-always-wide` on (no variant; tmux's default) and off
  (`-wide-off`), the option as tmux answered it stamped in
  `tmux_variation_selector_always_wide` (2026-12-14, 3.8). The `vs16_more_`
  rows are the ones added for the option: ZWJ sequences carrying the selector,
  emoji-presentation bases with it, and the text-default modifier bases, bare
  and with it. Read by `TmuxVariationSelectorOptionTests`.
- **`tmux-<version>-alternate-vs16-ascii-card-<client>-client-wide-<on|off>.json`**
  — `vs16_ascii_card.py` run inside tmux, attached from Apple Terminal (`apple`)
  or Ghostty (`ghostty`), with the option on or off (stamped as above). The DSR
  columns are tmux's grid; what the client drew is read from the card, before
  and after `tmux refresh-client` (the survey's "tmux and U+FE0F").
- **`<terminal>-<version>-alternate-vs16-ascii-card.json`** — ROW-END records
  (`vs16_ascii_card.py`): the DSR column at the end of a row of three copies
  of each cluster between bars, drawn raw, with TUI's `ECH(2)` + `CUF(1)`,
  and followed by an absolute write; the paint is read from the card itself.
- **`<terminal>-<version>-<screen>-landing.json`** — LANDING records
  (`landing_probe.py` + `landing_analyze.py`): per corpus row, all four
  facts — advance (DSR), landing and ink (pixels), reserve (the wrap test).
  These are what `TerminalLedgerConformanceTests` checks every model
  against, and the known-divergence ledger lives beside that suite. A
  corpus row no landing record has yet measured must be listed in the
  suite's `awaitingLandingMeasurement` set, so its absence cannot read as
  a pass.
- **`<terminal>-<version>-scroll.json`** — MOVING A BAND (`scroll_region_probe.py`): per operation,
  the hypothesis the pixels matched, and how many cells each hypothesis got wrong; **`<terminal>-<version>-scroll-replay.json`**,
  the pixel differential of a session's frames at two levels; **`<terminal>-<version>-scroll-cpu.json`**, the terminal's
  CPU time over the same notches sent two ways; **`tmux-<version>-scroll.json`** (`tmux_scroll_probe.py`), the bytes tmux
  sends its client.
- **`<terminal>-<version>-hyperlinks.json`** — OSC 8 SAFETY records
  (`hyperlink_probe.py`): the DSR column after a known-width label wrapped
  in each spelling of the sequence, on both screen buffers, against the same
  label bare. These say whether emitting the sequence is safe, which is a
  different question from whether the host honours it — no query answers
  that second one, so the `honoured` field is filled in by a person or left
  saying so. Every file carries an `unknown_osc` row: a command number
  nothing implements, which is what makes a "swallowed" result a property of
  the host's OSC parser rather than of this one sequence.
- **`<terminal>-<version>-graphics.json`** — GRAPHICS-PROTOCOL records
  (`graphics_probe.py`): what the host advertises for Sixel, the iTerm2
  protocol and Kitty, plus the cursor deltas after being sent one of each. The
  deltas answer "is it safe to emit", which has a different answer per escape
  FAMILY on the same host; `rendered` is the human half and stays
  `unmeasured` until somebody looks at the card.
- **`<terminal>-<version>-placement.json`** — PLACEMENT records
  (`placement_probe.py`): one Kitty image transmitted and placed through
  Unicode placeholders — the mechanism TUI ships — with the host's reply
  to each command, the cursor advance over a placeholder row, and the
  human-filled `rendered`. These are what the graphics design rests on; the
  iTerm2 third-mark finding of 2026-09-03 came out of this probe.
- **`<terminal>-<version>-hairline.json`** — HAIRLINE records
  (`hairline_probe.py`): a Kitty CLASSIC placement used as a thin line on a
  row boundary, on the alternate screen. Each question carries its `auto`
  readings (every reply's code, cursor reports, the pixel-unit advances, the
  image-store model) and its `human` answers, which say "not asked" in an
  `--auto` run; `criteria` holds this host's half of each kill criterion.
  `acknowledgement_control` is the reply to a placement of an id never
  sent (`ENOENT` expected; an `OK` there voids the store readings), and
  `missed_fences` lists each DSR fence that timed out and whether the
  probe got back in step (a reading skipped meanwhile says `not read: out
  of step`).
  Only a run a person answered to the end replaces a record that holds a
  person's answers; any other run is written beside it, as
  `…-hairline-aborted.json` when it was stopped and `…-hairline-auto.json`
  when it ran `--auto` or went unanswered. Two so far, both answered to the
  end on 2026-10-08: Ghostty 1.3.1 and iTerm2 3.7.3.
- **`<terminal>-<version>-row-bytes.json`** — SHORTER SPELLINGS OF A ROW (`row_bytes_probe.py`): for each, whether it came
  out as the longer one beside it, and the cursor after each move. `-defbce` is GNU screen with `defbce on`.
- **`<terminal>-<version>-sixel-strips.json`** — A PICTURE IN STRIPS (`sixel_strip_probe.py`): the pixels in which each
  arrangement of strips differs from the picture whole, and what the host says of its registers and its cell.
- **`<terminal>-<version>-zero-width.json`** — CHARACTERS THAT SHOW NOTHING (`zero_width_probe.py`): the cells each takes
  past TUI's claim of none, whether a full row holding one wraps, and whether a right-to-left pair is reordered.
- **`<terminal>-<version>-title.json`** — WINDOW-TITLE records
  (`title_probe.py`): the DSR column after each title sequence TUI sends
  (`OSC 2`, the push and the pop of the title stack, a pop with nothing
  pushed, the report request) on both screens, and the title the host
  reports (`CSI 21 t`, or tmux's `#{pane_title}`) after a set, a push and a
  set, and a pop. The machine's name is recorded as `<hostname>`. Five so
  far: Apple Terminal 455.1, iTerm2 3.7.6 and Warp (none answers the report),
  tmux 3.7c, and GNOME Terminal 3.56.2; and from 2026-12-06 Contour 0.8.0.9335
  (which answers it), Rio 0.5.32, Tabby 1.0.238 and WezTerm 20240203.
- **`<terminal>-<version>-clipboard.json`** — OSC 52 records
  (`clipboard_probe.py`): whether the write printed anything (the cursor
  before and after), the host's DA1 and whether it lists `52`, whether each
  spelling (ST, BEL, an empty selector) reached the clipboard as the helper
  named in `read_back` read it, the largest copy that arrived intact (sizes
  stop at the first that does not), and whether the clipboard was put back.
  Inside tmux, `tmux` holds `set-clipboard` and
  whether tmux kept the write as a buffer; the two tmux runs are named by
  that option, `…-clipboard-on.json` and `…-clipboard-external.json`, and
  iTerm2's two by its "Applications in terminal may access clipboard"
  setting, `…-clipboard-off.json` and `…-clipboard-on.json`.
  Eight so far: Apple Terminal 455.1, iTerm2 3.7.6 twice, Warp,
  Ghostty 1.3.1, tmux 3.7c twice, and GNOME Terminal 3.56.2.
- **`keepers-<keeper>-<version>-…-passthrough.json`** — KEEPER PASSTHROUGH
  records (`keeper_passthrough_probe.py`): for each keeper and case — a bare
  OSC 52, the keeper's passthrough at several sizes and options — the bytes
  the window wrote and how many writes reached the scripted terminal whole.
  A record of what the keeper passes on, with no emulator involved. One so
  far: GNU screen 4.00.03 and tmux 3.7c, 2026-10-24.
- **`<terminal>-<version>-identity.json`** — IDENTITY records
  (`identity_probe.py`): the reply to each query a host could be identified
  by — DA1, DA2, DA3, XTVERSION, XTGETTCAP `TN` — and to the status report
  `CSI 5 n` TUI fences its exchanges with, and in `XTVERSION+DSR5` the
  replies to an XTVERSION with the status report behind it, in the order
  they arrived. Five
  so far: Apple Terminal 455.1, iTerm2 3.7.6, Warp, Ghostty
  1.3.1, and GNOME Terminal 3.56.2; and from 2026-12-06 Contour 0.8.0.9335,
  Rio 0.5.32, Tabby 1.0.238 and WezTerm 20240203, whose DA and XTVERSION
  replies are the fingerprints `Tools/TerminalProfiles/generate.py` reads.
- **`<terminal>-<version>-run.log`** — the console of one run of the core
  probe set (identity, advance on both screens, modes, sync, colours,
  hyperlinks, title) in one terminal, each probe's output and exit status in
  order: what the JSON records beside it were written by. Four so far, all
  2026-12-06: Contour, Rio, Tabby and WezTerm.
- **`<terminal>-<version>-m3m7.json`** — MODE 2031 and SGR 7 records
  (`osc_colour_probe.py` with `PROBE_SUITE=m3m7`): each step's request, the
  cursor before and after it, and every reply, DECRQM's and DECRQSS's
  among them. `python3 osc_colour_probe.py --summarise <file>` prints them
  a line per step. The colour queries' own records are not kept; this
  suite's are, since 2026-10-19. One so far: Ghostty 1.3.1.
- **`<terminal>-<version>-graphics-compression.json`** — DEFLATED
  TRANSMISSION records (`graphics_compression_probe.py`): the replies to
  the startup handshake's virtual placement and its deflated 32×32 block
  (`o=z`), and to the same hue ramp displayed raw and deflated. `rendered`
  is the human half — whether the two ramps drew the same — and says
  `unmeasured` until somebody fills it in. One so far, 2026-10-19: Ghostty
  1.3.1.

- **`<terminal>-<version>-progress.json`** — PROGRESS-BAR records
  (`progress_probe.py`): the DSR column after each progress report TUI
  sends (`OSC 9 ; 4` with each state, with and without a value, and the
  removal) on both screens, and, inside tmux, the pane's bar as tmux keeps it
  (`#{pane_pb_state}`, `#{pane_pb_progress}`) after each; with `--timeout`,
  the bar before and after a wait with nothing sent. Two so far:
  tmux 3.7c and GNOME Terminal 3.56.2.
- **`tmux-<version>-progress-forwarding.json`** — what tmux passes on to the
  terminal it is drawn in (`progress_probe.py --tmux-forwarding`): the probe
  plays that terminal, as a client with the `progressbar` feature and as one
  without, and records the progress reports, notifications (`OSC 9`) and bells
  that reached it from a pane sending each (a report twice running among
  them), and the features tmux lists for it (`#{client_termfeatures}`); and,
  under `late_attach`, what a client with the feature is handed when it
  attaches to a pane that put a bar up before it. tmux 3.7c, 2026-10-19.
- **`tmux-<version>-extended-keys.json`** — what a pane that asks for no key
  scheme receives under each `extended-keys` setting and format
  (`tmux_extended_keys_probe.py`): the probe plays tmux's terminal, types ⇧↩,
  ⌃↩, ⌃⇥, ⇧␣, ⌃⇧A and ⌃Q as modifyOtherKeys, as CSI u and as their legacy
  bytes, and records what reached the pane, and what tmux asked the terminal
  for. tmux 3.7c, 2026-11-23.
- **`tmux-3.7b-tonebases.json`** — the full Emoji_Modifier_Base sweep
  (`advance_probe.py --modifier-bases`): which of the 134 bases tmux merges
  with a following tone (70) and which it detaches (64). The source of
  `Character.tmuxMergedToneBases`, pinned row-for-row by
  `TmuxCompatibilityTests`.

## When a record is superseded — retire it, or keep it?

Both happen, and the reason is not "how old is it".

**An advance record for a superseded version stays.** `warpterminal-v0.2026.07.08.17.54-alternate.json`
is referenced by no test and describes a build nobody has installed, and it
stays anyway: it is the baseline the compatibility document's zero-drift claim
rests on. "The 2026-08-26 self-update reproduced every one of the 63 committed
rows exactly" is only checkable while both files are here. Delete it and that
sentence becomes something the reader has to take on trust, which is the
opposite of what this directory is for.

**A record the instrument got wrong goes.** The July *landing* record was
retired on 2026-08-28, when the probe was found to have been screenshotting
its own cursor inside the ink window (see the compatibility document's
"Measuring paint"). Its `ink` column contains values no terminal ever
produced, it cannot be re-measured — that build is gone — and a wrong number
with a provenance stamp is more dangerous than no number at all, because the
stamp is what makes it look trustworthy.

So the test is **is it wrong, or merely old**. Old is evidence. Wrong is a
trap, and the fact that it was written by a probe rather than by hand is
exactly why somebody would believe it.

**A re-run of the same version that reproduced every row replaced its
record.** Ghostty 1.3.1's two advance records were rewritten on 2026-10-19 by a
re-run on the same screens with mode 2027 set, as before: every row the old
records held came back the same (`pua_bmp_sf` under its corrected name,
`pua16_second`), and the battery had grown by fifteen rows on the primary
screen and eighty-two on the alternate. Nothing was lost — every number the old
files held is in the new ones, and the old files are in the history. Apple
Terminal 455.1's alternate-screen record was replaced the same way the same
day (all 74 old rows reproduced, 82 added). A re-run that differed, iTerm2
3.7.4's of 2026-10-13, was kept out of this directory instead until its cause
is known (the survey's "The drop-operation badge").

**A newer version's run sits beside the older one's**, whatever it found:
iTerm2 3.7.6, Warp v0.2026.09.30 and tmux 3.7c were measured on both screens on
2026-10-19 and their records added, the iTerm2 and Warp ones beside the
3.6.11 and v0.2026.08.26 records the models were built from. Where a newer
version moved, the survey says so under that host; a model follows the newer
record only once somebody has changed it to.

## Why the conditions are in the file

Twice now a measurement in this project has been recorded without the
precondition that made it valid, and both times the conclusion drawn from it
was wrong for a year:

- **Screen buffer.** iTerm2 and Warp advance some clusters differently on the
  primary and alternate screens. An early iTerm2 model was built from
  primary-screen readings and declared the host free of a quirk it has; the
  demo's closing brackets promptly painted into the glyphs.
- **DEC mode 2027.** Every Ghostty number was taken with grapheme clustering
  on — its default, so never wrong, but never checked. Resetting the mode moves
  six of eleven measured classes, and it persists across processes, so a probe
  can land in the other regime without anyone noticing.

So `stamp.screen` and `stamp.mode_2027_grapheme_clustering` are recorded on
every run, along with the date, OS, terminal version and the environment that
named the host. A record missing them is not a weaker record; it is an
uninterpretable one.

## What these numbers are, and are not

`advances` are **DSR cursor reports** — what the terminal *says* it did, and
that is ONE of a row's four facts. On Apple Terminal a ZWJ sequence reports
an advance of 5, 8 or 11 while the glyph composes into two cells — and an
earlier version of this note concluded from the paint that "the row does not
shear at all", which is FALSE: the advance governs wrapping, and a full-width
row budgeted at the painted 2 wraps (measured 2026-08-26). The paint governs
followers, the store governs later absolute writes, the reserve governs the
edge. An advance here that disagrees with TUI's width claim is a
hypothesis about rendering; confirm it with the wrap test plus
`landing_probe.py`/`treatment_card.py` — `visual_card.py` answers paint
only — before compensating. The project has reached a wrong conclusion from
a single fact in both directions.

## Adding a terminal

Run the probe, do not write the file:

```sh
cd Tools/TerminalProbes
PROBE_ALT=1 PROBE_OUT=data/<terminal>-<version>-alternate.json python3 advance_probe.py
```

`PROBE_ALT=1` measures the alternate screen, which is where TUI apps run and
what every model here is built from. A primary-screen record is welcome
alongside it — the difference between the two is itself a finding — but it is
not what the models use.

A new terminal's numbers are worth having even with no model written for it:
they are what a model would be built from, and until one exists the terminal
stays unidentified and its output is left alone, which is the correct
behaviour rather than a gap.

An advance record alone does not feed the conformance suite — that reads the
LANDING records. The full pipeline for a terminal that is getting a model:

```sh
cd Tools/TerminalProbes
PROBE_OUT=/tmp/landing.json PROBE_SHOT=/tmp/shot python3 landing_probe.py --wrap
python3 landing_analyze.py /tmp/landing.json \
    -o data/<terminal>-<version>-alternate-landing.json
```

then write the model from the record, and let
`TerminalLedgerConformanceTests` hold the two together.

## Windows Terminal and conhost (2026-11-16)

`windows-terminal-1.24.12741.0-*` and `conhost-10.0.26300-*` were taken on a
Windows 11 arm64 VM (build 26300) through `Tools/TerminalProbes/windows/`: the
probes themselves, unchanged, run in a new Windows Terminal window or a conhost
window by `drive.py`, with `termios`/`tty`/`select` standing in over the
console's modes. conhost has no version of its own; it is named for the Windows
build it shipped in.

- **advance** and **alternate**: `advance_probe.py`, both screens, identical row
  for row on each host.
- **identity**: `identity_probe.py`. Neither host answers XTVERSION or sets
  `TERM_PROGRAM`; Windows Terminal sets `WT_SESSION`. The `TERM` in the stamps
  (`xterm-256color`) is the launching shell's, inherited, not set by either host.
- **modes**: `decrqm_probe.py`, the sixteen modes TUI sets or asks about. In
  Windows Terminal, 1003, 1004, 1006 and 9001 read *set* before anything set
  them: the pseudo console between the app and Windows Terminal holds them on
  its own link (win32-input-mode, focus and the mouse), and that is what
  answers.
- **colours**: `osc_colour_probe.py`. **clipboard**: `clipboard_probe.py`, read
  back through `windows/clipboard.py`. **hyperlinks**, **sync**, **title**: their
  probes; the title probe cannot read a Windows window's title, so its `steps`
  are empty and only its leak rows say anything. **sixel** (Windows Terminal
  only, as conhost's DA1 has no 4): `sixel_probe.py`, its cards read from
  screenshots and described in the survey.

No landing record: `landing_analyze.py` needs Pillow, which the VM did not have.
Both hosts draw on a strict cell grid, and the survey says what a screenshot
showed of where they paint.
