//  🖥️ TUI — A Terminal UI framework for Swift
//  AnimationPageSections.swift
//
//  Child views of `AnimationPage`, each its own composite boundary so the
//  plain-body memo serves untouched sections in O(1) while `AnimatorsDemo`
//  steps on screen.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUI

// MARK: - Curve Sliders

/// How fast, in the two independent senses SwiftUI gives them: `duration` is
/// the curve's own length, written into the curve itself (`.easeInOut(duration:)`);
/// `speed` is a multiplier applied over the top of a finished animation (`.speed(_:)`).
struct AnimationPaceSliders: View, Equatable {
    let durationValue: Double
    let speedValue: Double
    @Binding var duration: Double
    @Binding var speed: Double

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.durationValue == rhs.durationValue && lhs.speedValue == rhs.speedValue
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Slider(value: $duration, in: 0.1...2.5, step: 0.05) {
                Text("\(L("page.animation.duration")) \(durationValue.formatted(.number.precision(.fractionLength(2))))s")
                    .foregroundStyle(.palette.foregroundSecondary)
            }
            Slider(value: $speed, in: 0.25...4, step: 0.25) {
                Text(
                    "\(L("page.animation.speed")) \(speedValue.formatted(.number.precision(.fractionLength(2))))× → "
                        + "\((durationValue / speedValue).formatted(.number.precision(.fractionLength(2))))s"
                )
                .foregroundStyle(.palette.foregroundSecondary)
            }
        }
    }
}

/// What the curve is shaped like. Only one of these means anything at a time,
/// so the other is disabled rather than hidden.
struct AnimationShapeSliders: View, Equatable {
    let isSpring: Bool
    let isCustom: Bool
    let bounceValue: Double
    let p1xValue: Double
    let p1yValue: Double
    let p2xValue: Double
    let p2yValue: Double
    @Binding var bounce: Double
    @Binding var p1x: Double
    @Binding var p1y: Double
    @Binding var p2x: Double
    @Binding var p2y: Double

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        // A guard's conditions, not one `&&` chain: each is type-checked on
        // its own, and seven `==` in one expression were too many.
        guard lhs.isSpring == rhs.isSpring,
            lhs.isCustom == rhs.isCustom,
            lhs.bounceValue == rhs.bounceValue,
            lhs.p1xValue == rhs.p1xValue,
            lhs.p1yValue == rhs.p1yValue,
            lhs.p2xValue == rhs.p2xValue,
            lhs.p2yValue == rhs.p2yValue
        else { return false }
        return true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Slider(value: $bounce, in: -0.5...0.9, step: 0.05) {
                Text("\(L("page.animation.bounce")) \(bounceValue.formatted(.number.precision(.fractionLength(2))))")
                    .foregroundStyle(.palette.foregroundSecondary)
            }
            .disabled(!isSpring)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 2) {
                    controlPoint($p1x, "p1x")
                    controlPoint($p1y, "p1y")
                    controlPoint($p2x, "p2x")
                    controlPoint($p2y, "p2y")
                }
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 2) {
                        controlPoint($p1x, "p1x")
                        controlPoint($p1y, "p1y")
                    }
                    HStack(spacing: 2) {
                        controlPoint($p2x, "p2x")
                        controlPoint($p2y, "p2y")
                    }
                }
                VStack(alignment: .leading, spacing: 0) {
                    controlPoint($p1x, "p1x")
                    controlPoint($p1y, "p1y")
                    controlPoint($p2x, "p2x")
                    controlPoint($p2y, "p2y")
                }
            }
            .disabled(!isCustom)
        }
    }

    private func controlPoint(_ value: Binding<Double>, _ name: String) -> some View {
        Slider(value: value, in: 0...1, step: 0.02) {
            Text(name).foregroundStyle(.palette.foregroundSecondary)
        }
    }
}

// MARK: - Demo Sections

struct AnimationChangeSection: View, Equatable {
    let fractionValue: Double
    @Binding var fraction: Double
    let animation: Animation

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.fractionValue == rhs.fractionValue && lhs.animation == rhs.animation
    }

    private static let sliderChrome = (leading: 2, trailing: 3, valueField: 4)

    private static func reading(_ fraction: Double) -> String {
        "\(Int(clamping: (min(1, max(0, fraction)) * 100).rounded()))%"
    }

    private var animatedFraction: Binding<Double> {
        Binding(
            get: { fraction },
            set: { newValue in withAnimation(animation) { fraction = newValue } })
    }

    var body: some View {
        DemoSection("page.animation.section.change") {
            VStack(alignment: .leading, spacing: 1) {
                Text("page.animation.change.hint")
                    .foregroundStyle(.palette.foregroundSecondary)
                GeometryReader { proxy in
                    let chrome = Self.sliderChrome
                    let track = max(
                        4,
                        proxy.size.width - chrome.leading - chrome.trailing - chrome.valueField)
                    HStack(spacing: 0) {
                        Text(verbatim: String(repeating: " ", count: chrome.leading))
                        AnimatedBar(fraction: fraction, width: track)
                        Text(verbatim: String(repeating: " ", count: chrome.trailing))
                        Text(verbatim: Self.reading(fraction)).dim()
                    }
                }
                .frame(height: 1)
                Slider(value: animatedFraction, in: 0...1, step: 0.01)
                HStack(spacing: 2) {
                    Button("page.animation.button.empty") {
                        withAnimation(animation) { fraction = 0 }
                    }
                    Button("page.animation.button.half") {
                        withAnimation(animation) { fraction = 0.5 }
                    }
                    Button("page.animation.button.full") {
                        withAnimation(animation) { fraction = 1 }
                    }
                    Button("page.animation.button.snap") {
                        fraction = fraction > 0.5 ? 0 : 1
                    }
                }
                .frame(maxWidth: .infinity, alignment: .center)
            }
        }
    }
}

struct AnimationAtTheViewSection: View, Equatable {
    let isDimmedValue: Bool
    @Binding var isDimmed: Bool
    let animation: Animation

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.isDimmedValue == rhs.isDimmedValue && lhs.animation == rhs.animation
    }

    var body: some View {
        DemoSection("page.animation.section.atTheView") {
            VStack(alignment: .leading, spacing: 1) {
                Text("page.animation.atTheView.hint")
                    .foregroundStyle(.palette.foregroundSecondary)
                Toggle("page.animation.dim", isOn: $isDimmed)
                Text("page.animation.fadingText")
                    .opacity(isDimmed ? 0.25 : 1)
                    .animation(animation, value: isDimmed)
            }
        }
    }
}

struct AnimationForeverSection: View, Equatable {
    let breathesValue: Bool
    let breathingOpacityValue: Double
    @Binding var breathes: Bool
    @Binding var breathingOpacity: Double
    let animation: Animation

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.breathesValue == rhs.breathesValue
            && lhs.breathingOpacityValue == rhs.breathingOpacityValue
            && lhs.animation == rhs.animation
    }

    var body: some View {
        DemoSection("page.animation.section.forever") {
            VStack(alignment: .leading, spacing: 1) {
                Text("page.animation.forever.hint")
                    .foregroundStyle(.palette.foregroundSecondary)
                Toggle("page.animation.breathe", isOn: $breathes)
                    .onChange(of: breathes) { _, isOn in breathe(isOn) }
                Text("page.animation.breathingText")
                    .foregroundStyle(.palette.accent)
                    .opacity(breathingOpacity)
            }
        }
        // The page keeps its state while another is shown, but an animation
        // ends with the view it was moving: rest while away, and start again
        // on coming back.
        .onAppear { if breathes { breathe(true) } }
        .onDisappear { breathingOpacity = 1 }
    }

    private func breathe(_ isOn: Bool) {
        withAnimation(isOn ? animation.repeatForever(autoreverses: true) : nil) {
            breathingOpacity = isOn ? 0.2 : 1
        }
    }
}

struct AnimationModifiersSection: View, Equatable {
    let isWideValue: Bool
    let isWarmValue: Bool
    @Binding var isWide: Bool
    @Binding var isWarm: Bool
    let animation: Animation

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.isWideValue == rhs.isWideValue
            && lhs.isWarmValue == rhs.isWarmValue
            && lhs.animation == rhs.animation
    }

    var body: some View {
        DemoSection("page.animation.section.modifiers") {
            VStack(alignment: .leading, spacing: 1) {
                Text("page.animation.modifiers.hint")
                    .foregroundStyle(.palette.foregroundSecondary)
                HStack(spacing: 2) {
                    Button("page.animation.button.resize") {
                        withAnimation(animation) { isWide.toggle() }
                    }
                    Button("page.animation.button.recolour") {
                        withAnimation(animation) { isWarm.toggle() }
                    }
                }
                Text("page.animation.box")
                    .padding(.leading, isWide ? 6 : 1)
                    .frame(width: isWide ? 40 : 20)
                    .border(isWarm ? .palette.warning : .palette.border)
            }
        }
    }
}

struct AnimationComingAndGoingSection: View {
    @Binding var showsPanel: Bool
    @Binding var transition: Int
    @Binding var space: AnimationPage.PanelSpace
    let animation: Animation

    var body: some View {
        DemoSection("page.animation.section.transition") {
            VStack(alignment: .leading, spacing: 1) {
                Text("page.animation.transition.hint")
                    .foregroundStyle(.palette.foregroundSecondary)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 3) {
                        transitionPicker
                        transitionControls
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        transitionPicker
                        transitionControls
                    }
                }
                AnimationPage.panelSlot(
                    showsPanel: showsPanel, space: space,
                    transition: AnimationPage.transitions[transition].transition)
            }
            // Bordered, so the box is seen to close round the panel as it
            // goes, a row at a time, with the section below gliding up
            // against its rule.
            .padding(.horizontal, 1)
            .border()
        }
    }

    private var transitionPicker: some View {
        Picker("page.animation.transition.label", selection: $transition) {
            ForEach(Array(AnimationPage.transitions.enumerated()), id: \.offset) { entry in
                Text(L(entry.element.key)).tag(entry.offset)
            }
        }
    }

    private var transitionControls: some View {
        HStack(spacing: 2) {
            Button("page.animation.button.toggle") {
                withAnimation(animation) { showsPanel.toggle() }
            }
            Picker("page.animation.space", selection: $space) {
                ForEach(AnimationPage.PanelSpace.allCases, id: \.self) { choice in
                    Text(L(choice.key)).tag(choice)
                }
            }
        }
    }
}

// MARK: - An animatable view of the app's own

/// A bar whose fill is one continuous number.
private struct AnimatedBar: View, Animatable {
    var fraction: Double
    let width: Int

    nonisolated var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    var body: some View {
        let clamped = min(max(fraction, 0), 1)
        let filled = Int(clamping: (Double(width) * clamped).rounded())
        HStack(spacing: 0) {
            Text(String(repeating: "█", count: filled))
                .foregroundStyle(.palette.accent)
            Text(String(repeating: "░", count: width - filled))
                .foregroundStyle(.palette.border)
        }
    }
}
