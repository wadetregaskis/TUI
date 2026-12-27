# Opacity as composition

> **Full history:** This document is the live architectural reference for how TUI composites opacity, translucent colours, blend modes, and frosted materials. For the full chronological build log, measurements, and section-by-section record (§1–§125), see [Opacity as composition (build log)](<../Historical/Colour and styling/Opacity as composition (build log).md>).

## 1. Core model: deferred regions, not eager fading

A view with `.opacity(_:)` or a translucent colour cannot fade itself when it renders, because it does not know what lies underneath it. Guessing the app's page background works over empty space and fails over any painted sibling (`ZStack`, `.background`, `.overlay`, or a list row's fill).

Instead, every view renders its cells with their full colours and records one or more `OpacityRegion` claims alongside the `FrameBuffer`'s lines (`Sources/TUICore/Rendering/OpacityRegion.swift`). Each layout combining operation shifts those rectangles in the buffer's coordinates—just like `AnimatedCellRun` and `HitTestRegion`—until the buffer reaches a site that knows what is behind it (a `ZStack`, `.overlay`, `.background`, `Layout`, modal veil, or the screen root). At that point the claim is resolved against the real backdrop.

### `OpacityRegion` fields

| Field | Role |
|---|---|
| `offsetX`, `offsetY`, `width`, `height` | Claim rectangle in the buffer's own cell coordinates. |
| `opacity` | Layer presence (`0...1`). When `cycle` is present, this holds the exact phase (`cycle.phases[step]`) at which the lines were drawn. |
| `inkOpacity` | Additional alpha on the foreground ink (`Color.opacity(_:)` as a foreground), multiplied with `opacity` during colour blending but **excluded** from the glyph contest. |
| `fieldOpacity` | Additional alpha on the background field (`Color.opacity(_:)` as a background or colour view), multiplied with `opacity`. |
| `cycle` | Optional `OpacityCycle` carrying all phases of a repeating fade so the resolver can emit replayable `AnimatedCellRun`s without re-rendering every tick. |
| `fieldUnderContent` | Distinguishes a painter's translucent field (`.background`, list row fill) from content fades drawn on top of it (§105). |
| `blendMode` | `BlendMode` for `View.blendMode(_:)` / `ShapeStyle.blendMode(_:)` (`.normal` unless set; any non-normal mode is a claim even at opacity `1`, §110). |
| `frost` | Optional `OpacityRegion.Frost` for materials (`Paint.frosted`): drops underlying glyphs and averages neighbouring backdrop colours before applying the material's tint (§111). |
| `blendsInLinearLight` | Marked on claims resolved inside `drawingGroup(opaque:colorMode:)` with `.linear` or `.extendedLinear` (§113). |

---

## 2. Three-channel composition and the glyph contest

TUI uses the **stylised three-channel model** (§6a, §10):

> **Colours blend at every alpha; only the choice of glyph needs a decision, and only where two glyphs genuinely contest the cell.**

1. **Three independent alpha channels.**
   - **Layer (`opacity`)**: how present the layer as a whole is. Scales both ink and field blending, and governs the glyph contest.
   - **Ink (`inkOpacity`)**: how faint a foreground colour is. Fades ink toward the cell's field without making the glyph disappear (`Text("x").foregroundStyle(.red.opacity(0.3))` stays drawn, just faint).
   - **Field (`fieldOpacity`)**: how translucent a painted background colour is. Blends the field toward what is behind without weakening ink drawn over it.
2. **Each channel blends with its own counterpart** (§10, §11). Ink blends toward the resolved backdrop ink/field as appropriate; field blends toward the destination field.
3. **The ½ rule for glyph contests.**
   - Over a **blank** destination cell, a source glyph draws at any positive alpha (except when ink snaps to an unreported terminal background; see §3).
   - When **two non-blank glyphs** occupy the same cell, the source glyph wins when effective layer `opacity >= 0.5`; below `0.5`, the destination glyph remains and colours still blend.
   - A transparent ink (`inkOpacity == 0`) keeps its glyph slot semantics consistent (§12); a layer at `opacity == 1` is still tracked as a claim where needed to shadow earlier claims (§9.7).
4. **Painter fields vs content claims (§105).**
   - A `.background` or row fill shares cells with its content. Marking its claim with `fieldUnderContent` lets the compositor blend the painter's field against the backdrop first, then composite the content's own fades over that result—preventing a content fade from darkening the background fill or a translucent fill from washing out an opaque badge inside it.
5. **Claim precedence (§13).**
   - When multiple regions cover the same cell, claims are folded rather than dropped by first-match-wins, preserving nested opacity products and propagating an outer repeating fade's cycle into inner claims (§119).

---

## 3. Non-RGB fallbacks and reverse video

Three colours have no known RGB triple: `Color.default` (always), and `.terminalForeground` / `.terminalBackground` until the host terminal reports them via OSC 10/11. Standard 16-colour ANSI slots also have host-defined RGB.

- **`Color.blendEnds` (§75).** All four colour-blending helpers (`lerp`, `interpolate`, `opacity(_:over:)`, `compositing(_:over:)`) route through `Color.blendEnds`. Two RGB endpoints mix normally; a semantic endpoint returns `from`; when either endpoint lacks RGB, the blend snaps at the midpoint rather than inventing bogus RGB.
- **Unreported terminal page suppression (§76).** When a blended cell's ink resolves to `.terminalBackground` (with no RGB) on a `.terminalBackground` field, the cell is cleared to a space rather than emitting SGR 39 (which would draw the glyph at full strength in the terminal's default foreground).
- **No false breathing on unmeasurable colours (§79).** When a pulse's endpoints cannot interpolate smoothly because one lacks RGB, the animation holds steady rather than blinking harshly between two unblended ends.
- **Reverse-video emphasis (`Palette.emphasisFill(over:)`, §86, §89).** Focus fills that normally tint the page (`List`/`Table` cursor rows, menu highlight bars, text selections, and `DatePicker` active components) fall back to SGR 7 reverse video—with the palette's ink and page stated beside it and restated after resets—whenever the accent or page lacks RGB.

---

## 4. Breathing runs and pulse-pair claim invariants

Repeating animations (focus borders, button caps, scrollbars, toggle brackets, switch tracks, and repeating `.opacity` fades) replay as pre-built `AnimatedCellRun` frames without triggering SwiftUI body re-evaluations on every tick. Because a static `OpacityRegion` cannot carry a different alpha per replay frame, every breathing control obeys two invariants:

1. **Both ends of a pulse pair must spend (or carry) alpha consistently (§21, §29, §44, §58).**
   - Early bugs had the dim end of a breath composited opaque over the page while the bright end kept raw translucent accent alpha (`Palette.accentPulse`, `BorderRenderer.breathEnds`, `AnimatedColor.activeSection`, `ButtonCapCycle`, scrollbar `pulseLift`, and `SwitchTrackBreath`). Both ends must resolve against the same stated ground so every frame in the run agrees on its claims.
   - `Color.compositing(_:over:)` drops the source colour's own alpha unless explicitly carried; helpers that lift or separate colours must preserve alpha consistently across all branches (§44).
2. **Static sub-elements inside a breathing control still claim (§57).**
   - In a breathing bracketed `Toggle`, the brackets cycle between two opaque spent ends while the inner mark/knob stays constant across frames. `IndicatorCycle.claims(at:)` emits the drawn frame's claims (asserted in debug builds to match across all phases) rather than withholding claims whenever a run exists.
3. **Repeating `.opacity` fades (§6b, §119, §125).**
   - A repeating fade builds one resolved row per phase once, propagating its cycle to inner claims (§119), and caches those phase frames beside the root's resolved row cache (`§115`, `§125`) keyed on the row's line, claims, and folded runs (omitting the instant's phase alpha when cycles share length and clock).
4. **Live verification (§68).**
   - Debug builds arm an emitter assertion that traps on any unclaimed translucent colour reaching ANSI output. Running the Example app with `TUI_EXAMPLE_PALETTE_ALPHA=0.5` fades all non-ground semantic colours to smoke-test every control's claim coverage.

---

## 5. Blend modes, materials, modals, pictures, and fast paths

- **Blend modes (§110, §122).** `View.blendMode(_:)` and `VisualEffect.blendMode(_:)` attach a `BlendMode` to an `OpacityRegion` at opacity `1`; `ShapeStyle.blendMode(_:)` wraps the paint in `Paint.blended` and marks painted cells via `FrameBuffer.castingShadows(of:context:owner:)`. Both `layerFades` and painter resolution treat any non-normal blend mode as depending on what is behind it (§122).
- **Frosted materials (§111).** `Paint.frosted(.color(surface), frost)` carries `OpacityRegion.Frost` on the material's translucent field claim. At resolution, underlying glyphs are dropped and each cell averages a neighbourhood box of backdrop colours (scaled by material thickness) before laying the material's tint over it. Reduced transparency disables frosting.
- **Modal veil (§112).** `FrameBuffer.veiledAsBackdrop(by:surface:palette:)` resolves the underlying page's own fades first, then applies a single `FrameBuffer.modalVeilOpacity` (½) region over nothing toward `overlayBackground`—preserving all glyphs, borders, charts, and half-block images while visibly deactivating the page.
- **Linear-light drawing groups (§113).** `drawingGroup(opaque:colorMode:)` marks claims spent inside the group with `blendsInLinearLight` for `.linear` and `.extendedLinear`, decoding and re-encoding sRGB in `Color.blending(_:at:over:linearLight:)`.
- **Glyphs over terminal pictures (§124).** When a faded cell lands over a Kitty/Sixel picture, `FrameBuffer.overPicture` respects layer and ink alpha rather than forcing the glyph at full strength or replacing the picture with a flat average block at opacity `0`.
- **Performance fast paths (§114, §115–§117, §123, §125).**
  - `FrameBuffer.foldingBlendedLayers` folds stacks of plain full-canvas opaque-24-bit layers directly in cell arrays without per-layer ANSI round-trips (§114).
  - The screen root drops claims that the terminal's page background already answers by itself (such as empty canvas cells whose field is left to the page), avoiding full-row rebuilds (§123).
  - Resolved rows and repeating-fade frames are cached across unchanged frames (`OpacityRowReuse`, §115–§117, §125).

---

## 6. Index of code-cited build log sections

Code comments and tests frequently cite specific `§` numbers. All live in [Opacity as composition (build log)](<../Historical/Colour and styling/Opacity as composition (build log).md>):

| Section | Topic |
|---|---|
| `§6a`, `§6b` | Stylised composition model and why it wins over full cell compositing; repeating fade runs. |
| `§9.7`, `§10` | Refined three-channel blend rules and glyph contest ½ rule; why `α = 1` still matters. |
| `§21`, `§29`, `§44` | Pulse-pair alpha consistency across `.tint`, borders, active sections, button caps, and scrollbars. |
| `§57`, `§58` | Breathing bracketed `Toggle` mark claims (`IndicatorCycle.claims(at:)`) and `SwitchTrackBreath` ends. |
| `§68` | Faded-palette live sweep (`TUI_EXAMPLE_PALETTE_ALPHA=0.5`) and debug emitter trap. |
| `§75`, `§76`, `§79` | `Color.blendEnds` for non-RGB/terminal colours, unreported-page glyph suppression, steady hold on unmeasurable breaths. |
| `§86`, `§89` | Reverse-video fallback (`Palette.emphasisFill(over:)`) for list/table cursor rows and `DatePicker` components. |
| `§105` | Separating painter fields (`fieldUnderContent`) from content claims. |
| `§110`–`§113` | Blend modes, frosted materials, modal veil, and linear-light `drawingGroup`. |
| `§114`–`§125` | Cell-level layer folding, row/fade-frame reuse, nested repeating fades, page-answered claims, and glyphs over pictures. |
