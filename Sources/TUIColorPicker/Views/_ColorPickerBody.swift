//  🖥️ TUI — A Terminal UI framework for Swift
//  _ColorPickerBody.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUICore
import TUIFoundation
import TUIStyling
import TUITabs

// MARK: - Embeddable panel body

// Module split step C9b moved the tone-curve editor out to TUICurveEditors.
/// The colour panel's content — live preview plus the model tabs — free of
/// dialog chrome, so it can be embedded inside other editors (the
/// ``GradientEditorPanel`` hosts one to edit the selected gradient stop in
/// place, instead of nesting dialogs).
///
/// `package`: the tone-curve editor, which embeds one too, is
/// TUICurveEditors'.
package struct _ColorPickerBody {
    let selection: Binding<Color>

    // `Documentation/Colour and styling/Opacity as composition.md` §15.
    /// Whether the opacity row is offered. Defaulted on, because a gradient stop —
    /// the other editor that embeds this body — is exactly the place a translucent
    /// colour is worth editing.
    /// The tone-curve editor turns it off: a tone curve keeps each pixel's own alpha
    /// and ignores its stops'.
    var supportsOpacity: Bool = true

    package init(selection: Binding<Color>, supportsOpacity: Bool = true) {
        self.selection = selection
        self.supportsOpacity = supportsOpacity
    }

    private typealias Mode = ColorPickerPanel.Mode

    /// ``selection``, with every write keeping the alpha the colour already had.
    ///
    /// Each model tab rewrites the colour outright — `.rgb(…)`, `.hsl(…)`, a
    /// swatch's entry, a parsed hex — and every one of those spellings is opaque,
    /// so before this the first nudge of any channel silently deleted a
    /// translucent binding's alpha. One transform at the top rather than a repair
    /// at each of the six write sites, which is also the only shape in which a
    /// seventh cannot be forgotten.
    ///
    /// The division of labour it states: **the model tabs edit the colour, the
    /// opacity row edits the opacity.** That is why the semantic tab snapshots a
    /// palette role's RGB and leaves your alpha alone even when the role itself is
    /// translucent — picking a hue is not a statement about transparency.
    /// The two bindings, for the test that asserts they are orthogonal.
    @MainActor var colorOnlyForTests: Binding<Color> { colorOnly }
    @MainActor var alphaBindingForTests: Binding<Double> { alphaBinding }

    @MainActor private var colorOnly: Binding<Color> {
        Binding(
            get: { selection.wrappedValue },
            set: { new in
                var carried = new
                carried.alpha = selection.wrappedValue.alpha
                selection.wrappedValue = carried
            })
    }

    /// A 0–255 binding onto ``selection``'s alpha alone.
    ///
    /// No held state, unlike ``_ChannelEditor``'s channels: alpha is the one
    /// channel here that is not over-determined, so reading it back out of the
    /// colour is exact and there is nothing to re-canonicalise.
    @MainActor private var alphaBinding: Binding<Double> {
        Binding(
            get: { Double(selection.wrappedValue.alpha) },
            set: { new in
                var faded = selection.wrappedValue
                faded.alpha = new.isFinite ? UInt8.clampedByte(new) : 255
                selection.wrappedValue = faded
            })
    }

    /// Which tab is currently showing.
    @State private var mode: ColorPickerPanel.Mode = .rgb

    /// Resolves a semantic ``selection`` to concrete RGB for the read-out.
    @Environment(\.palette) private var palette

    /// The language a subtree's `\.locale` names, which the tabs' titles are
    /// read in.
    @Environment(\.stringLanguage) private var language

    /// A tab's title: TUI's word for it, in ``language``.
    @MainActor private func word(_ key: LocalizationKey.ColorPicker) -> String {
        colorPickerWord(key, in: language)
    }

    @MainActor @ViewBuilder package var body: some View {
        // Wrap in a scope reader so multiple colour pickers in the same render
        // pass get distinct focus IDs derived from this body's identity path,
        // without changing IDs when `_ChannelRow`'s `ViewThatFits` switches layouts.
        _ColorPickerFocusScope { scope in
            // Centre the preview and the tab view relative to each other (the tab
            // view is the widest, so the preview centres within it).
            VStack(alignment: .center, spacing: 1) {
                previewRow(scope: scope)
                // A TabView gives each model's editor its own identity, so a
                // slider's state can't leak across tabs (e.g. RGB's 0…255 bounds
                // vs HSL's 0…100). The compact style keeps the strip to one row
                // with no padding between the strip and the body; each editor
                // shares the active tab's surface, courtesy of the TabView.
                //
                // Each tab's content is wrapped (via `tabBody`) in a ScrollView so
                // a too-short terminal keeps the tall tabs (256-grid, Named, …)
                // reachable by scrolling rather than clipping them.
                TabView(selection: $mode) {
                    Tab("RGB", value: Mode.rgb) { tabBody { _ChannelEditor(mode: .rgb, selection: colorOnly, focusScope: scope) } }
                    Tab("HSL", value: Mode.hsl) { tabBody { _ChannelEditor(mode: .hsl, selection: colorOnly, focusScope: scope) } }
                    Tab("HSB", value: Mode.hsb) { tabBody { _ChannelEditor(mode: .hsb, selection: colorOnly, focusScope: scope) } }
                    Tab("CMYK", value: Mode.cmyk) { tabBody { _ChannelEditor(mode: .cmyk, selection: colorOnly, focusScope: scope) } }
                    Tab(word(.semantic), value: Mode.semantic) { tabBody { semanticEditor } }
                    Tab(word(.xterm256), value: Mode.palette256) { tabBody { _Palette256Editor(selection: colorOnly) } }
                    Tab(word(.greyscale), value: Mode.greyscale) {
                        // Only 8 columns, so there's room for larger 4×2 swatches.
                        tabBody {
                            _SwatchGridCore(
                                entries: SwatchPalettes.greyscale, columns: 8,
                                selection: colorOnly, cellWidth: 4, cellHeight: 2)
                        }
                    }
                    Tab(word(.named), value: Mode.named) {
                        tabBody { _NamedSwatchGrid(entries: SwatchPalettes.cssNamed, columns: 18, selection: colorOnly) }
                    }
                    Tab(word(.webSafe), value: Mode.webSafe) {
                        tabBody {
                            _SwatchGridCore(
                                entries: SwatchPalettes.webSafe, columns: 18,
                                selection: colorOnly, exactMatchOnly: true)
                        }
                    }
                    Tab(word(.crayons), value: Mode.crayons) {
                        // 8 columns like Greyscale — room for larger 4×2 swatches.
                        tabBody {
                            _NamedSwatchGrid(
                                entries: SwatchPalettes.crayons, columns: 8,
                                selection: colorOnly, exactMatchOnly: true,
                                cellWidth: 4, cellHeight: 2)
                        }
                    }
                }
                .tabViewStyle(.compact)
                // Many tabs: fold the header strip to the content width so the
                // dialog stays as narrow as its editors rather than being
                // stretched wide by a long single-row strip.
                .tabViewHeaderWrap(.toContentWidth)
                // These tabs have wildly different heights (3 slider rows vs the
                // tall swatch grids; the dialog body scrolls if it must), so
                // size the panel to the ACTIVE tab — the tallest-tab default
                // would pad the slim slider tabs out to the 256-grid's height.
                .tabViewContentSizing(.activeTab)
                if supportsOpacity { opacityRow(scope: scope) }
            }
        }
    }

    // `Documentation/Colour and styling/Opacity as composition.md` §27.
    /// The opacity row — one channel, below the tabs rather than inside any of
    /// them.
    ///
    /// Outside the `TabView` because alpha belongs to no colour model: RGB, HSL,
    /// HSB and CMYK each describe a colour and none of them describes how much of
    /// it there is. A fifth entry in ``ColorPickerPanel/Mode/channels`` would have
    /// put a different opacity slider on four tabs, each with its own `@State`,
    /// and made the value appear to change when you switched tab.
    ///
    /// What it edits is genuinely visible, which is the part a terminal might not
    /// have earned: the preview block above states its colour's opaque spelling
    /// and claims an ``OpacityRegion`` over its own cells, so dragging this fades
    /// the block toward the panel actually behind it. No checkerboard, no assumed
    /// backdrop.
    @MainActor private func opacityRow(scope: String) -> some View {
        HStack(spacing: 1) {
            Text(localized: LocalizationKey.ColorPicker.opacity).foregroundStyle(.palette.foregroundTertiary)
            _ChannelRow(label: "A", idBase: "\(scope)/alpha", binding: alphaBinding, range: 0...255)
        }
    }

    /// A tab's content, unwrapped.
    ///
    /// This used to add a per-tab `ScrollView`, because nothing else in the
    /// dialog could scroll — the body was clipped, so a scrollable tab was the
    /// only way to reach a tall grid at all. It only worked because `TabView`
    /// measures each tab with an explicit unbounded proposal, which is why
    /// scrolling existed inside a tab and nowhere else.
    ///
    /// The dialog now scrolls its own body with the title and footer pinned, so
    /// an inner ScrollView would only add a nested wheel-chaining boundary and a
    /// second focus stop for content that already scrolls. Kept as a seam so the
    /// call sites read unchanged.
    @ViewBuilder
    @MainActor private func tabBody<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
    }

    // MARK: Preview

    /// A large live swatch plus an editable hex field and the `rgb(…)` read-out.
    /// A semantic selection is resolved against the palette so the read-outs show
    /// its concrete value rather than blanks.
    @MainActor private func previewRow(scope: String) -> some View {
        let resolved = selection.wrappedValue.resolve(with: palette)
        let components = resolved.estimatedRGB
        return HStack(alignment: .center, spacing: 2) {
            // A large solid block of the current colour (10 wide × 5 tall).
            VStack(spacing: 0) {
                // Each row IS its colour, not an index into one. `ForEach`'s
                // value memo keys on the element, so `ForEach(0..<5)` with the
                // colour read from OUTSIDE the closure serves the buffer it
                // built the first time, whatever the sliders have done since —
                // the documented hole, and the same shape as
                // `SpinnersPage.catalogueColumns`. The preview stayed on the
                // colour the dialog opened with until a tab switch rebuilt the
                // subtree, which is exactly what "live editing" must not do.
                ForEach(Self.previewRows(resolved)) { row in
                    Text(String(repeating: "█", count: 10))
                        .foregroundStyle(row.color)
                        .background(row.color)
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                // Editable: type/paste a #RRGGBB (or RGB / #RGB) hex to set the
                // colour. Free-form while focused; only valid hex moves the colour.
                _EditableValueField(
                    focusID: "\(scope)/combined-hex", width: 10,
                    format: {
                        ColorPickerPanel.hexString(
                            selection.wrappedValue.resolve(with: palette).estimatedRGB)
                    },
                    // Through `colorOnly`: `#RRGGBB` names a colour and says
                    // nothing about opacity, so typing one must not silently
                    // make a half-transparent colour solid.
                    // swiftlint:disable:next framework_colour_literal - content: parsing the hex a person typed
                    commit: { if let color = Color.hex($0) { colorOnly.wrappedValue = color } })
                Text(ColorPickerPanel.rgbString(components))
                    .foregroundStyle(.palette.foregroundTertiary)
            }
        }
    }

    /// One line of the preview block: the colour it paints, and which line it
    /// is (so five of them are five rows rather than one).
    private struct PreviewRow: Identifiable, Equatable {
        let line: Int
        let color: Color

        /// The row is what its id says it is — which is what lets the value
        /// memo tell a changed row from an unchanged one.
        var id: String { "\(line)|\(color)" }

        static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    }

    /// The preview block's rows: ten cells wide, five tall, all one colour.
    ///
    /// Both the glyph and the background are the colour: the █ keeps it visible
    /// in terminals that do not paint a background behind spaces, and the
    /// matching background fills any hairline gaps a font leaves between the
    /// block glyphs — so it is solid either way.
    @MainActor private static func previewRows(_ color: Color) -> [PreviewRow] {
        (0..<5).map { PreviewRow(line: $0, color: color) }
    }

    // MARK: Semantic tab

    /// The palette roles offered on the semantic tab. Selecting one snapshots
    /// that role's *current concrete colour* into the selection.
    ///
    /// It deliberately does NOT store the `.semantic(role)` reference: when the
    /// edited colour is itself a palette slot (a theme editor), storing a
    /// reference makes the palette return a semantic colour from that slot, and
    /// any consumer that reads `palette.accent` directly (e.g. a button tint)
    /// then hands an unresolved semantic colour to the renderer, which traps. A
    /// palette must always yield concrete colours, so we resolve before storing.
    /// (`Color.palette.accent` already *is* `.semantic(.accent)`, so each entry
    /// still doubles as the swatch.)
    @MainActor private var semanticEditor: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(ColorPickerPanel.semanticColors, id: \.name) { entry in
                semanticRow(entry.name, entry.color)
            }
        }
    }

    /// A swatch + name row that selects the semantic colour; the active role is
    /// marked and uses the primary button style.
    @ViewBuilder
    @MainActor private func semanticRow(_ name: String, _ color: Color) -> some View {
        // Snapshot the role's current concrete value (resolve before storing) so
        // the selection — which may be a palette slot — never holds a semantic
        // reference. The swatch keeps the semantic colour: it resolves at render
        // and so always shows the role's live colour.
        let concrete = color.resolve(with: palette)
        let isSelected = selection.wrappedValue.resolve(with: palette) == concrete
        let name = LocalizationService.shared.frameworkReading(name, in: language).text
        HStack(spacing: 1) {
            Text("██").foregroundStyle(color)
            if isSelected {
                Button("● " + name) { colorOnly.wrappedValue = concrete }.buttonStyle(.borderedProminent)
            } else {
                Button("  " + name) { colorOnly.wrappedValue = concrete }.buttonStyle(.borderless)
            }
        }
    }
}
extension _ColorPickerBody: View {}

@MainActor extension _ColorPickerBody: ResolvesOwnEnvironment {
    package func resolveOwnEnvironment(_ environment: EnvironmentValues) {
        _palette.resolveEnvironment(environment)
        _language.resolveEnvironment(environment)
    }
}
