//  🖥️ TUI — A Terminal UI framework for Swift
//  AnimationPage.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUI

/// `withAnimation` demo page.
///
/// Everything here is the SwiftUI-shaped API and nothing on the page computes
/// an offset, reads a clock, or names a frame:
/// - a view of the app's own conforming to `Animatable`
/// - `withAnimation` at the change, and `.animation(_:value:)` at the view
/// - one curve, editable at the top, driving every demo below it
/// - a fade that never ends, which costs no render passes at all
struct AnimationPage: View {

    // MARK: - The one animation, edited at the top of the page

    @State private var curve: Int = Curve.easeInOut.rawValue
    @State private var duration: Double = 0.6
    @State private var speed: Double = 1
    @State private var bounce: Double = 0.3
    @State private var p1x: Double = 0.42
    @State private var p1y: Double = 0
    @State private var p2x: Double = 0.58
    @State private var p2y: Double = 1

    // MARK: - What each demo is showing

    @State private var fraction: Double = 0.2
    @State private var isDimmed = false
    @State private var breathes = false
    @State private var breathingOpacity: Double = 1
    @State private var isWide = false
    @State private var isWarm = false
    @State private var showsPanel = false
    @State private var transition = 0
    @State private var space = PanelSpace.closesUp

    /// What happens to the space the panel in "Coming and going" takes.
    enum PanelSpace: Hashable, CaseIterable {
        /// Taken at once as it comes and given back at once as it goes, the
        /// page below gliding as the change animates while the panel plays its
        /// transition where it is: SwiftUI's stack, and the default.
        case closesUp
        /// Kept while the panel leaves, so the page below stands still under
        /// its removal and moves up once it has gone: `.transitionSpace(.held)`.
        case held
        /// Kept whether it is there or not, so nothing below ever moves.
        case kept

        var key: String {
            switch self {
            case .closesUp: "page.animation.space.closesUp"
            case .held: "page.animation.space.held"
            case .kept: "page.animation.reserveSpace"
            }
        }
    }

    /// The shapes a change can be given. Each is a family rather than a preset:
    /// the pace, the speed and — where it means anything — the springiness are
    /// the sliders below, so the same curve can be tried slow and lazy or fast
    /// and sharp without editing the page.
    private enum Curve: Int, CaseIterable {
        case easeInOut, linear, easeIn, easeOut, custom, spring

        var key: String {
            switch self {
            case .easeInOut: "page.animation.curve.easeInOut"
            case .linear: "page.animation.curve.linear"
            case .easeIn: "page.animation.curve.easeIn"
            case .easeOut: "page.animation.curve.easeOut"
            case .custom: "page.animation.curve.custom"
            case .spring: "page.animation.curve.spring"
            }
        }
    }

    private var selectedCurve: Curve { Curve(rawValue: curve) ?? .easeInOut }

    /// The page's animation, assembled from the controls above it.
    ///
    /// One computed property read by every demo — which is the point of the
    /// layout: the settings are not next to any one demo because they belong to
    /// all of them.
    private var animation: Animation {
        let base: Animation =
            switch selectedCurve {
            case .easeInOut: .easeInOut(duration: duration)
            case .linear: .linear(duration: duration)
            case .easeIn: .easeIn(duration: duration)
            case .easeOut: .easeOut(duration: duration)
            case .custom: .timingCurve(p1x, p1y, p2x, p2y, duration: duration)
            case .spring: .spring(duration: duration, bounce: bounce)
            }
        return speed == 1 ? base : base.speed(speed)
    }

    /// The transitions the panel can come and go with.
    static let transitions: [(key: String, transition: AnyTransition)] = [
        ("page.animation.transition.opacity", .opacity),
        ("page.animation.transition.slide", .slide),
        ("page.animation.transition.moveTop", .move(edge: .top)),
        ("page.animation.transition.scale", .scale),
        ("page.animation.transition.both", .move(edge: .leading).combined(with: .opacity)),
    ]

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 1) {
            settings
            AnimationChangeSection(fractionValue: fraction, fraction: $fraction, animation: animation)
                .equatable()
            AnimationAtTheViewSection(isDimmedValue: isDimmed, isDimmed: $isDimmed, animation: animation)
                .equatable()
            AnimationForeverSection(
                breathesValue: breathes, breathingOpacityValue: breathingOpacity,
                breathes: $breathes, breathingOpacity: $breathingOpacity, animation: animation)
                .equatable()
            AnimationModifiersSection(
                isWideValue: isWide, isWarmValue: isWarm,
                isWide: $isWide, isWarm: $isWarm, animation: animation)
                .equatable()
            // Grouped in an eager `VStack` from "Coming and going" downwards so
            // showing/hiding its panel (and expanding `MatchedGeometryDemo`'s
            // card) glides every section below it, while keeping `AnimatorsDemo`
            // unmounted until scrolled near view and skipping off-screen top
            // sections once scrolled down.
            VStack(alignment: .leading, spacing: 1) {
                AnimationComingAndGoingSection(
                    showsPanel: $showsPanel, transition: $transition, space: $space,
                    animation: animation)
                AnimatorsDemo()
                MatchedGeometryDemo(animation: animation)
                KeyboardHelpSection(shortcuts: [
                    "page.animation.help.tab",
                    "page.animation.help.activate",
                    "page.animation.help.arrows",
                ])
            }
        }
        .scrollableDemoPage()
        .navigationTitle("menu.item.animation")
        .navigationSubtitle("page.animation.subtitle")
    }

    // MARK: - Page-wide settings

    /// First on the page, and labelled as governing all of it — the previous
    /// layout put the curve picker between two demos, where it read as an
    /// option belonging to whichever one you were looking at.
    private var settings: some View {
        DemoSection("page.animation.section.settings") {
            VStack(alignment: .leading, spacing: 0) {
                Text("page.animation.settings.hint")
                    .foregroundStyle(.palette.foregroundSecondary)
                Picker("page.animation.curve.label", selection: $curve) {
                    ForEach(Curve.allCases, id: \.rawValue) { entry in
                        // `L(_:)`, not the key: a `Text` built from a String
                        // VARIABLE takes the disfavoured overload and is shown
                        // verbatim, so the raw key would appear on screen.
                        Text(L(entry.key)).tag(entry.rawValue)
                    }
                }
                // Side by side where the terminal is wide enough for two
                // readable tracks, stacked where it is not.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 3) {
                        AnimationPaceSliders(
                            durationValue: duration, speedValue: speed,
                            duration: $duration, speed: $speed
                        )
                        .equatable()
                        AnimationShapeSliders(
                            isSpring: selectedCurve == .spring,
                            isCustom: selectedCurve == .custom,
                            bounceValue: bounce, p1xValue: p1x, p1yValue: p1y, p2xValue: p2x, p2yValue: p2y,
                            bounce: $bounce, p1x: $p1x, p1y: $p1y, p2x: $p2x, p2y: $p2y
                        )
                        .equatable()
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        AnimationPaceSliders(
                            durationValue: duration, speedValue: speed,
                            duration: $duration, speed: $speed
                        )
                        .equatable()
                        AnimationShapeSliders(
                            isSpring: selectedCurve == .spring,
                            isCustom: selectedCurve == .custom,
                            bounceValue: bounce, p1xValue: p1x, p1yValue: p1y, p2xValue: p2x, p2yValue: p2y,
                            bounce: $bounce, p1x: $p1x, p1y: $p1y, p2x: $p2x, p2y: $p2y
                        )
                        .equatable()
                    }
                }
            }
        }
    }
}
