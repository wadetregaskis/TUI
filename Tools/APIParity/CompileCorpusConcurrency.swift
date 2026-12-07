//  🖥️ TUI — A Terminal UI framework for Swift
//  CompileCorpusConcurrency.swift
//
//  SwiftUI source whose compiling depends on the ISOLATION and `Sendable`
//  shape of the protocols an app conforms to, type-checked in the Swift 6
//  language mode (where a `Sendable` or isolation mismatch is an error, not
//  the warning `CompileCorpus.swift`'s Swift 5 mode would make of it), and
//  again with `-default-isolation MainActor`, the setting a new Xcode project
//  starts with. `compile_corpus.sh` runs both.
//
//  Each snippet is written as it would be against SwiftUI, and compiles
//  there in both modes (checked against the macOS 26.2 SDK).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUI

// MARK: - Styles holding what is not Sendable

/// A model an app shares between its views: a plain class, not `Sendable`.
final class CorpusConcurrencyModel {
    var count = 0
    var title = "Model"
}

/// The style protocols are main-actor protocols, not `Sendable` ones, as
/// SwiftUI's are, so a style may hold the app's model or a closure.
struct CorpusModelButtonStyle: ButtonStyle {
    let model: CorpusConcurrencyModel

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(model.count > 0 ? 1 : 0.5)
    }
}

struct CorpusModelPrimitiveButtonStyle: PrimitiveButtonStyle {
    let model: CorpusConcurrencyModel

    func makeBody(configuration: Configuration) -> some View {
        Button(action: {
            model.count += 1
            configuration.trigger()
        }) {
            configuration.label
        }
    }
}

struct CorpusModelToggleStyle: ToggleStyle {
    let model: CorpusConcurrencyModel

    func makeBody(configuration: Configuration) -> some View {
        HStack {
            Text(model.title)
            configuration.label
        }
    }
}

struct CorpusClosureLabelStyle: LabelStyle {
    let decorate: (String) -> String

    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.icon
            Text(decorate("label"))
            configuration.title
        }
    }
}

struct CorpusModelProgressViewStyle: ProgressViewStyle {
    let model: CorpusConcurrencyModel

    func makeBody(configuration: Configuration) -> some View {
        Text("\(model.count): \(configuration.fractionCompleted ?? 0)")
    }
}

struct CorpusModelGroupBoxStyle: GroupBoxStyle {
    let model: CorpusConcurrencyModel

    func makeBody(configuration: Configuration) -> some View {
        VStack {
            Text(model.title)
            configuration.label
            configuration.content
        }
    }
}

struct CorpusModelLabeledContentStyle: LabeledContentStyle {
    let model: CorpusConcurrencyModel

    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Text(model.title)
            configuration.content
        }
    }
}

struct CorpusModelDisclosureGroupStyle: DisclosureGroupStyle {
    let model: CorpusConcurrencyModel

    func makeBody(configuration: Configuration) -> some View {
        VStack {
            Button(model.title) { configuration.isExpanded.toggle() }
            configuration.label
            if configuration.isExpanded { configuration.content }
        }
    }
}

struct CorpusModelGaugeStyle: GaugeStyle {
    let model: CorpusConcurrencyModel

    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Text("\(model.count) \(configuration.value)")
        }
    }
}

struct CorpusModelFormStyle: FormStyle {
    let model: CorpusConcurrencyModel

    func makeBody(configuration: Configuration) -> some View {
        VStack {
            Text(model.title)
            configuration.content
        }
    }
}

struct CorpusModelMenuStyle: MenuStyle {
    let model: CorpusConcurrencyModel

    func makeBody(configuration: Configuration) -> some View {
        Menu(configuration).opacity(model.count > 0 ? 1 : 0.5)
    }
}

struct CorpusModelControlGroupStyle: ControlGroupStyle {
    let model: CorpusConcurrencyModel

    func makeBody(configuration: Configuration) -> some View {
        HStack {
            Text(model.title)
            configuration.content
        }
    }
}

/// Applied as SwiftUI applies them, from a view's body.
struct CorpusStylesWithAModel: View {
    let model: CorpusConcurrencyModel
    @State private var isOn = false

    var body: some View {
        VStack {
            Button("Count") { model.count += 1 }
                .buttonStyle(CorpusModelButtonStyle(model: model))
            Button("Trigger") {}
                .buttonStyle(CorpusModelPrimitiveButtonStyle(model: model))
            Toggle("On", isOn: $isOn)
                .toggleStyle(CorpusModelToggleStyle(model: model))
            Label("Title", systemImage: "star")
                .labelStyle(CorpusClosureLabelStyle { $0.uppercased() })
            ProgressView(value: 0.5)
                .progressViewStyle(CorpusModelProgressViewStyle(model: model))
            GroupBox("Box") { Text("inside") }
                .groupBoxStyle(CorpusModelGroupBoxStyle(model: model))
            LabeledContent("Name", value: "value")
                .labeledContentStyle(CorpusModelLabeledContentStyle(model: model))
            DisclosureGroup("More") { Text("detail") }
                .disclosureGroupStyle(CorpusModelDisclosureGroupStyle(model: model))
            Gauge(value: 0.5) { Text("Level") }
                .gaugeStyle(CorpusModelGaugeStyle(model: model))
            Form { Text("row") }
                .formStyle(CorpusModelFormStyle(model: model))
            Menu("Actions") { Button("One") {} }
                .menuStyle(CorpusModelMenuStyle(model: model))
            ControlGroup { Button("A") {} }
                .controlGroupStyle(CorpusModelControlGroupStyle(model: model))
        }
    }
}

// MARK: - Layout

/// `Layout` is nonisolated and `Sendable`, as SwiftUI's is: a layout of plain
/// values compiles in either isolation mode, measuring and placing its
/// subviews through their proxies.
struct CorpusDiagonal: Layout {
    var gap = 0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> ViewSize {
        subviews.reduce(ViewSize.zero) { total, subview in
            let size = subview.sizeThatFits(.unspecified)
            return ViewSize(width: total.width + size.width + gap, height: total.height + size.height)
        }
    }

    func placeSubviews(in bounds: CellRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var origin = bounds.origin
        for subview in subviews {
            subview.place(at: origin, proposal: .unspecified)
            let size = subview.dimensions(in: .unspecified)
            origin.x += size.width + gap
            origin.y += size.height
        }
    }
}

/// Generic code over a layout needs no isolation of its own.
nonisolated func corpusSendLayout<L: Layout>(_ layout: L) -> any Sendable { layout }

/// Main-actor state an app's layout might read.
@MainActor final class CorpusLayoutSettings {
    static let shared = CorpusLayoutSettings()
    var gap = 1
}

/// A layout reads main-actor state as SwiftUI's must: by asserting the main
/// actor it is always called on. (A plain read is refused by both, in either
/// isolation mode, because the layout's requirements are nonisolated.)
struct CorpusMainActorReadingLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> ViewSize {
        let gap = MainActor.assumeIsolated { CorpusLayoutSettings.shared.gap }
        return ViewSize(width: subviews.count * gap, height: 1)
    }

    func placeSubviews(in bounds: CellRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {}
}

/// Or by being handed it, from a body, which is main-actor isolated.
struct CorpusLayoutsInABody: View {
    var body: some View {
        VStack {
            CorpusDiagonal(gap: CorpusLayoutSettings.shared.gap) {
                Text("one")
                Text("two")
            }
            CorpusMainActorReadingLayout {
                Text("three")
            }
            AnyLayout(CorpusDiagonal()) {
                Text("four")
            }
        }
    }
}

// MARK: - Animatable and keyframes

/// `Animatable` is nonisolated, as SwiftUI's is: arithmetic over animatable
/// data needs no actor.
nonisolated func corpusDoubled<A: Animatable>(_ value: A) -> A.AnimatableData {
    value.animatableData + value.animatableData
}

/// A view that animates a value of its own. Its `animatableData` is
/// `nonisolated`, as SwiftUI's must be in the Swift 6 language mode: the
/// view is main-actor isolated and the requirement is not.
struct CorpusAnimatedBar: View, Animatable {
    var fraction: Double

    nonisolated var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    var body: some View {
        Text(String(repeating: "#", count: Int(fraction * 10)))
    }
}

/// Or the conformance can be the main actor's: `@MainActor Animatable`.
struct CorpusMainActorAnimatedBar: View, @MainActor Animatable {
    var fraction: Double

    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    var body: some View {
        Text(String(repeating: "=", count: Int(fraction * 10)))
    }
}

/// Keyframes built in nonisolated code.
nonisolated func corpusTrack() -> some Keyframes<Double> {
    KeyframeTrack {
        LinearKeyframe(1.0, duration: 0.2)
        CubicKeyframe(0.5, duration: 0.3)
    }
}
