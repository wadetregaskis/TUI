//  🖥️ TUI — A Terminal UI framework for Swift
//  ImageDemoLayout.swift
//
//  The shape of an image demo page — the picture and its controls side by
//  side — and the status bar it carries.
//
//  Side by side rather than stacked because of what the controls are FOR: you
//  change one and look at the picture. A strip above the image took its height
//  from the picture and grew every time a knob was added, and the vertical
//  space it took was the space the picture wanted most; a column takes width,
//  of which a terminal running an image demo has plenty.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUI

/// A picture, and the pane of controls that drives it.
struct ImageDemoLayout<Content: View>: View {
    @Binding var settings: ImageDemoSettings
    @ViewBuilder let content: Content
    /// The page, as a focus scope: the control pane prefers the focus in it.
    @Namespace private var page

    /// How wide the control pane is, borders included. Wide enough for the
    /// widest row it holds (the block-resolution radio row) *with* the
    /// scrollbar the pane grows on a short terminal, and no wider — every
    /// column past that is one the picture does not get.
    ///
    /// That row is five options wide now rather than four
    /// (`fine solid coarse ramp braille`), which measures 47 columns with its
    /// indent; 47 + two borders + the scrollbar is 51 — measured, with the scrollbar present.
    private static var paneWidth: Int { 51 }

    var body: some View {
        HStack(alignment: .top, spacing: 1) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            // A box rather than a `Divider` (which would draw a vertical rule
            // here, across the row): the border does the separating, and a box
            // reads as a pane.
            // The focus starts here rather than on the first control in the
            // tree, the picture's combo box: a focused text field takes every
            // bare character, and the status bar's knobs (`c`, `m`, `p`, …)
            // are bare characters. Tab or a click reaches the field.
            ImageRenderingControls(settings: $settings)
                .prefersDefaultFocus(in: page)
                .padding(.horizontal, 1)
                .border(.palette.border)
                .frame(width: Self.paneWidth)
        }
        .focusScope(page)
    }
}

// The two image pages became one on 2026-10-27.
/// The status bar the image page carries: the same knobs the pane holds, on
/// single keys, because a demo of an image renderer is a thing you want to
/// flick through without leaving the picture.
///
/// Written once when there were two image pages, a file one and a URL one,
/// which had drifted — the file page grew the tone cycler and the URL page did
/// not. They are one page now.
enum ImageDemoStatusBar {
    @MainActor
    static func items(
        settings: Binding<ImageDemoSettings>, zoom: Binding<Double>, back: LocalizedStringKey
    ) -> [any StatusBarItemProtocol] {
        var items: [any StatusBarItemProtocol] = [
            StatusBarItem(shortcut: Shortcut.escape, label: back),
            // c|C — lowercase cycles forward, uppercase cycles backward. The
            // "C" item is hidden so the bar shows a single entry with the
            // dual-key indicator. Either draws the picture in the charset it
            // reaches, as choosing one in the pane does.
            StatusBarItem(
                shortcut: "c|C",
                label: ImageDemoHelpers.charsetLabel(settings.wrappedValue.charset),
                key: .character("c")
            ) {
                settings.wrappedValue.draw(
                    in: ImageDemoSettings.cycled(settings.wrappedValue.charset, by: 1))
            },
            StatusBarItem(
                shortcut: "C", label: "", key: .character("C"), displayInStatusBar: false
            ) {
                settings.wrappedValue.draw(
                    in: ImageDemoSettings.cycled(settings.wrappedValue.charset, by: -1))
            },
        ]
        // s toggles shape-aware glyph matching (no-op for custom ramps, which
        // carry no shape calibration). Not there while the terminal draws
        // pixels: there are no glyphs to match.
        if settings.wrappedValue.drawsGlyphs {
            items.append(
                StatusBarItem(
                    shortcut: "s",
                    label: ImageDemoHelpers.switchLabel(
                        "component.imageStatus.shape", isOn: settings.wrappedValue.shapeAware)
                ) {
                    if ImageDemoHelpers.usesShape(settings.wrappedValue.charset) {
                        settings.wrappedValue.shapeAware.toggle()
                    }
                })
        }
        return items + pictureItems(settings: settings, zoom: zoom)
    }

    /// The knobs that shape the picture itself, glyphs or pixels: its colours,
    /// tones, dithering and zoom.
    @MainActor
    private static func pictureItems(
        settings: Binding<ImageDemoSettings>, zoom: Binding<Double>
    ) -> [any StatusBarItemProtocol] {
        [
            StatusBarItem(
                shortcut: "m|M", label: settings.wrappedValue.colourLabel, key: .character("m")
            ) {
                settings.wrappedValue.colour = ImageDemoSettings.cycled(
                    settings.wrappedValue.colour, by: 1)
            },
            StatusBarItem(
                shortcut: "M", label: "", key: .character("M"), displayInStatusBar: false
            ) {
                settings.wrappedValue.colour = ImageDemoSettings.cycled(
                    settings.wrappedValue.colour, by: -1)
            },
            // A transfer curve, not a palette: it says what the tones BECOME
            // and keeps every one of them, which is why an inversion here is a
            // negative rather than a two-colour image.
            StatusBarItem(
                shortcut: "t|T", label: settings.wrappedValue.toneLabel, key: .character("t")
            ) {
                settings.wrappedValue.tone = ImageDemoSettings.cycled(
                    settings.wrappedValue.tone, by: 1)
            },
            StatusBarItem(
                shortcut: "T", label: "", key: .character("T"), displayInStatusBar: false
            ) {
                settings.wrappedValue.tone = ImageDemoSettings.cycled(
                    settings.wrappedValue.tone, by: -1)
            },
            // d is a binary toggle — a Shift variant would be a no-op, so no
            // "D" partner.
            StatusBarItem(
                shortcut: "d",
                label: ImageDemoHelpers.switchLabel(
                    "component.imageStatus.dither", isOn: settings.wrappedValue.dithering)
            ) {
                settings.wrappedValue.dithering.toggle()
            },
            // +/- zoom. "=" is a hidden synonym for "+" (no Shift needed). At
            // zoom 1 the image fits the viewport; zooming in reveals the
            // scrollbars.
            StatusBarItem(
                shortcut: "+|-", label: ImageDemoHelpers.zoomLabel(zoom.wrappedValue),
                key: .character("+")
            ) {
                zoom.wrappedValue = ImageDemoHelpers.zoomedIn(zoom.wrappedValue)
            },
            StatusBarItem(
                shortcut: "=", label: "", key: .character("="), displayInStatusBar: false
            ) {
                zoom.wrappedValue = ImageDemoHelpers.zoomedIn(zoom.wrappedValue)
            },
            StatusBarItem(
                shortcut: "-", label: "", key: .character("-"), displayInStatusBar: false
            ) {
                zoom.wrappedValue = ImageDemoHelpers.zoomedOut(zoom.wrappedValue)
            },
        ]
    }
}

extension View {
    /// Applies an ``ImageDemoSettings`` to an image.
    ///
    /// One place, so no picture the page shows can be given a different subset
    /// of it — which happened while there were two pages: the URL page never
    /// applied a tone curve at all.
    func imageDemoSettings(_ settings: ImageDemoSettings) -> some View {
        self
            .imageCharacterSet(settings.characterSet)
            .imageShapeAware(settings.shapeAware)
            .imageColorMode(settings.colorMode)
            // Mono's two colours. Stated always, not only while "Theme colours"
            // is off: an `if` here would give the image a different identity on
            // every flip, dropping its loaded phase and decoding the file again.
            // On, they are the theme's own foreground and background, which is
            // what an unstated style means, so nothing changes. Every `Text` in
            // the page's scope states its own style.
            .foregroundStyle(settings.monoInk)
            .backgroundStyle(settings.monoPaper)
            .imageToneCurve(settings.toneCurve)
            .imageDithering(settings.ditheringMode)
            .imagePosterization(levels: settings.posterizes ? settings.posterizationLevels : nil)
            .imageSupersampling(settings.supersampling == 0 ? nil : settings.supersampling)
            .imageEdgeThreshold(settings.edgeLines ? settings.edgeThreshold : nil)
            .imageEdgeContrast(settings.edgeContrast ? settings.edgeContrastAmount : 0)
            .imageInkThreshold(settings.isBraille && settings.statesInkThreshold ? settings.inkThreshold : nil)
            .imageAdjustments(settings.adjustments)
            // Last, and orthogonal to every line above it: those choose how a
            // picture becomes CHARACTERS, and this chooses whether it becomes
            // characters at all.
            .terminalGraphics(settings.terminalGraphics)
    }
}
