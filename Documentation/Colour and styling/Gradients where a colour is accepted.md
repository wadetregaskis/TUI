# Gradients where a colour is accepted

> **Full history:** This document is the live architectural reference for `ShapeStyle`, `Paint`, gradient resolution, colour-space interpolation, and extents in TUI. For the full chronological design, measurements, and build log (§1–§23), see [Gradients where a colour is accepted (build log)](<../Historical/Colour and styling/Gradients where a colour is accepted (build log).md>).

## 1. Architecture: `ShapeStyle` and concrete `Paint`

TUI adopts SwiftUI's `ShapeStyle` protocol (`Sources/TUIFoundation/Styling/ShapeStyle.swift`) and resolves every style into a concrete `Equatable`, `Sendable` struct, `Paint` (`Sources/TUIFoundation/Styling/Paint.swift`), before drawing. What it holds is the package enum `Paint.Kind`, so a new kind of paint breaks no app's `switch`; an app sees only `Paint(_:)`, `representative` and `solid`:

| `Paint.Kind` case | Represents |
|---|---|
| `.color(Color)` | A single solid colour. |
| `.gradient(GradientPaint)` | A `Gradient` plus its geometry (`LinearGradient`, `RadialGradient`, `EllipticalGradient`, `AngularGradient`). |
| `.mesh(MeshPaint)` | A `MeshGradient` (Coons patches, smoothed colours, animatable). |
| `.shadowed(Paint, ShadowStyle)` | Any paint carrying one or more `ShapeStyle.shadow(_:)` casts. |
| `.blended(Paint, BlendMode)` | Any paint carrying `ShapeStyle.blendMode(_:)`, marked on painted cells as an `OpacityRegion` blend claim. |
| `.frosted(Paint, OpacityRegion.Frost)` | A material's paint, carrying its frost claim on translucent fields. |
| `.image(ImagePaintSource)` | An `ImagePaint` tiled and sampled cell by cell. |

### Why `Paint` is a concrete type, not `any ShapeStyle`

1. **Render-memo soundness.** `ShapeStyle` does not refine `Equatable`. Storing `any ShapeStyle` in `EnvironmentValues` would return `.incomparable` at `RenderCache.noteAppliedEnvironment`, permanently deadening that environment slot's change detection. A concrete `Equatable` type makes `.incomparable` unreachable by construction.
2. **Single environment slot.** Solid colours, gradients, mesh gradients, image paints, shadows, and blend modes all share `EnvironmentValues.foregroundStyle` and `EnvironmentValues.backgroundStyle`, so an inner `.foregroundStyle(.red)` cleanly overrides an outer `.foregroundStyle(gradient)` with no cross-key precedence ambiguity.
3. **Zero cost when unused.** Non-color cases are `indirect`, keeping `Paint` small; views with no gradient pay a single tag check and no sampler allocation.

---

## 2. Gradient resolution and extents

### Per-leaf default (SwiftUI parity)

Measured against SwiftUI, `.foregroundStyle(gradient)` resolves **per leaf, over each leaf's whole layout block** (not per line and not across sibling views):

- Adjacent `Text` views each run the full ramp independently across their own bounds, even through `.frame` or `.padding`.
- A multi-line `Text` resolves against its whole text block's width and height—a short first line ends at its fraction of the block's width.
- A `Label` is two leaves (icon and title), each running its own ramp; `Text + Text` concatenation is one leaf.
- A bare `Gradient` used as a style is a vertical top-to-bottom linear gradient; `Color.gradient` is a subtle vertical shade ramp of that colour.
- `ShapeStyle.in(_:)` fixes the ramp's **scale** while re-anchoring at each leaf's origin, matching SwiftUI.

### Subtree spanning (`.gradientExtent(.subtree)`)

SwiftUI has no modifier to span one foreground gradient across a set of interactive controls without duplicating views or sacrificing hit-testing (`gradient.mask(content)`). TUI provides an explicit, opt-in modifier, `View.gradientExtent(_:)` (`Sources/TUIFoundation/Modifiers/GradientExtentModifier.swift`), with two modes:

- `.leaf` *(default)* — SwiftUI behaviour: each leaf runs the full ramp across its own box.
- `.subtree` — One ramp spans the subtree, propagated downward via `gradientContentFrame` (no post-pass over rendered buffers).

#### Container participation under `.subtree`

- Containers know each child's **main-axis** offset before rendering it and propagate that offset downward; cross-axis offsets come from the child's measured size (exact wherever measure and render agree).
- Participating containers: `VStack`, `HStack`, `ZStack`, `LazyVStack`, `LazyHStack`, `ScrollView`, `Form`, `List`, `OutlineGroup`, `Grid`, `LazyVGrid`, `LazyHGrid`, and custom `Layout`s.
- `List` measures its first row to estimate total content extent without re-rendering rows; `Table` paints its own cells per row and acts as its own extent.
- Non-participating containers pass their own origin through unchanged (graceful degradation, never corruption).

---

## 3. Stop semantics, colour spaces, and sampling

### Stop rules (pinned by tests)

1. **Unsorted stops render as if sorted** (`red@0.8, blue@0.2` renders `blue → red`).
2. **Duplicate stop locations produce a hard edge** with no transition band between them.
3. **Out-of-range locations are not clamped** (stops at `-0.5` and `1.5` expose the `0.25...0.75` middle slice of the ramp).
4. **Palette roles in stops.** A stop referencing a semantic or palette colour resolves against the active environment palette at draw time.

### Colour-space interpolation

`Gradient.ColorSpace` provides `.device` (sRGB component interpolation) and `.perceptual` (OKLab interpolation via `Color.oklab` and Ottosson's inverse `Color.fromOKLab`, clamping out-of-gamut intermediates to sRGB).

- **SwiftUI default asymmetry is preserved:** a bare `Gradient` defaults to `.device`, whereas `Color.mix(with:by:in:)` defaults to `.perceptual`.
- **TUI addition:** `Gradient` stores its colour space directly (`init(stops:colorSpace:)`, `init(colors:colorSpace:)`), and `colorSpace(_:)` returns `AnyGradient` as in SwiftUI—allowing directional gradients (`LinearGradient`, etc.) to interpolate in `.perceptual` OKLab space without SwiftUI's `AnyGradient` restriction.

### Quantisation and non-finite geometry safety

- `RampSampler` quantises a ramp once per painted view (typically into a bounded table capped by `stepCeiling`) and answers per-cell lookups from that array, avoiding per-cell OKLab conversions.
- **Total arithmetic for caller-supplied `Double`s.** Public `UnitPoint`, `Angle`, and elliptical radius fractions are unvalidated `Double`s. Non-finite step counts (`NaN`, `±∞`, or `Int` overflow) cause `RampSampler.init?` to return `nil` (falling back to a flat fill), and per-cell indices clamp in `Double` *before* converting to `Int` so malformed geometry never traps.

---

## 4. Where a gradient cannot be painted (derived colours)

> **Rule:** A gradient is accepted wherever a colour is **painted**. Wherever a colour is **derived from** (contrast floors, hover/press lifts, button face/border/label chains, scrollbar separation, focus pulse ramps), it collapses to a stated representative.

- **`Paint.representative` / `Gradient.representative`** — the colour at `t = 0.5`, used for derivations, identity, and cache keys.
- **`Gradient.leastContrasting(against:)`** — evaluates contrast across the ramp (not just the endpoints, because endpoints straddling a mid-grey background can both pass while the midpoint hits 1:1 contrast).
- **`Palette` stays `Color`-only.** Its semantic roles feed dozens of colour derivations.
- **State-derived controls.** Controls whose indicator colour communicates state (such as `Toggle`'s on/off/hovered mark) keep their derived palette colours and do not sample an enclosing `.subtree` gradient.
- **`.tint(gradient)` on gauges and progress bars.** TUI paints a gradient tint along every `Gauge` and `ProgressView` track (`TrackFill`—across a bar so the fill uncovers the ramp, or around a ring from the start of the sweep), while falling back to `representative` wherever a colour must be derived from the tint.

---

## 5. Animation and interaction with composition

- **Animating gradients.** `Gradient` and its geometry wrappers conform to `Animatable`; stops align via slot mapping so animating between ramps with differing stop counts interpolates smoothly without abrupt jumps.
- **Translucent stops.** Stops with alpha `< 1` emit `OpacityRegion` claims so translucent gradients composite over whatever lies behind them (see [Opacity as composition](<Opacity as composition.md>)).
- **Masking and `sourceAtop`.** Both `gradient.mask(content)` and `.overlay(gradient.blendMode(.sourceAtop)).compositingGroup()` ink glyphs in the gradient through TUI's composition pipeline.
