//  🖥️ TUI — A Terminal UI framework for Swift
//  _ChannelEditor.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation

// MARK: - Stateful channel editor

/// The sliders + editable read-outs for one colour model's channels.
///
/// Colour models other than RGB are *over-determined*: many channel
/// combinations map to the same RGB (any CMYK with `K=100` is black; a grey is
/// `K` alone or equal `C/M/Y`; hue is undefined on a desaturated colour).
/// Reading the channels back out of the stored colour on every edit therefore
/// re-canonicalises them — raising `K` zeroes `C/M/Y`, adjusting one of `C/M/Y`
/// shifts the derived `K` instead, and hue is lost. To let each channel be
/// edited independently this view holds the channel values in `@State` and
/// converts them to a colour one-way (``ColorPickerPanel/color(from:mode:)``);
/// it re-seeds from `selection` only when the colour changes from *outside* (a
/// different tab or the host app), detected by comparing against the colour it
/// last produced.
///
/// Per-tab `@State` lifecycle does the rest: ``TabView`` renders each tab under
/// its own identity, so leaving a tab prunes this editor's state and re-entering
/// re-seeds the canonical channels for the current colour.
struct _ChannelEditor: View {
    let mode: ColorPickerPanel.Mode
    let selection: Binding<Color>
    var focusScope = ""

    // Two @State, in declaration order: [0] the live channel values, [1] the
    // colour we last pushed — so our own write-back isn't mistaken for an
    // external change by the `onChange` below.
    @State private var channels: [Double]
    @State private var lastProduced: Color

    init(mode: ColorPickerPanel.Mode, selection: Binding<Color>, focusScope: String = "") {
        self.mode = mode
        self.selection = selection
        self.focusScope = focusScope
        let color = selection.wrappedValue
        _channels = State(wrappedValue: mode.channels.indices.map {
            ColorPickerPanel.channelValue(of: color, mode: mode, index: $0)
        })
        _lastProduced = State(wrappedValue: color)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(mode.channels.enumerated()), id: \.offset) { index, spec in
                // Structural focus IDs (panel identity + model + channel index +
                // representation): unique per picker instance, never derived from data.
                _ChannelRow(
                    label: spec.label, idBase: "\(focusScope)/\(mode.rawValue)-\(index)",
                    binding: channelBinding(index), range: 0...spec.upperBound)
            }
        }
        .onChange(of: selection.wrappedValue) { _, new in
            // Re-seed only on an external change — never on our own write-back,
            // which would re-canonicalise the channels and undo the whole point.
            //
            // Compared by OPAQUE SPELLING, so a change that moved only the alpha
            // is not one: opacity is edited in its own row, none of these channels
            // describes it, and re-seeding for it would re-canonicalise an
            // over-determined model on every drag of the opacity slider — CMYK's
            // C/M/Y snapping away under a raised K, a desaturated colour losing
            // its hue. Exactly the class of bug the held channels exist to
            // prevent, arriving through a control that has nothing to do with them.
            guard new.opaqueSpelling != lastProduced.opaqueSpelling else {
                lastProduced = new
                return
            }
            channels = mode.channels.indices.map {
                ColorPickerPanel.channelValue(of: new, mode: mode, index: $0)
            }
            lastProduced = new
        }
    }

    /// A `Double` binding onto channel `index`: reads/writes the held `@State`
    /// and, on write, pushes the *full* channel set to `selection`.
    private func channelBinding(_ index: Int) -> Binding<Double> {
        Binding(
            get: { channels.indices.contains(index) ? channels[index] : 0 },
            set: { newValue in
                guard channels.indices.contains(index) else { return }
                channels[index] = newValue
                selection.wrappedValue = ColorPickerPanel.color(from: channels, mode: mode)
                // Read BACK, rather than recording what was sent: `selection` is
                // the alpha-preserving transform, so what lands is not what was
                // written, and a `lastProduced` holding the pre-transform value
                // would read every one of our own edits as external.
                lastProduced = selection.wrappedValue
            })
    }
}
