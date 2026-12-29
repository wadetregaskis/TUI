//  🖥️ TUI — A Terminal UI framework for Swift
//  ButtonStyle+Guides.swift
//
//  A button's text baselines, answered by its style: a built-in face's from
//  the rows it draws above and below its label, a style of the app's own from
//  its body, asked as any view is.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

extension ButtonStyle {
    /// The explicit value ``makeBuffer(configuration:context:)``'s body has
    /// for `query`'s guide, laid out at `dimensions` in `context`, or `nil`
    /// when it has none.
    ///
    /// The body is asked as any view is, at the identity it is drawn at.
    /// Asked only for a text baseline, the one kind of guide a button
    /// reports. `configuration` is built only for a body whose type may
    /// answer: most bodies of an app's own hold no guide at all.
    @MainActor
    func makeGuide(
        _ query: AlignmentGuideQuery, in dimensions: ViewDimensions, context: RenderContext,
        configuration: () -> Configuration
    ) -> Double? {
        guard query.kind.mayBeReported(by: Body.self) else { return nil }
        let body = RenderObservation.observingStyleBody(of: Self.self, kind: .styleMeasure, context: context) {
            makeBody(configuration: configuration())
        }
        return query.explicitValue(of: body, in: dimensions, context: context)
    }
}

extension PrimitiveButtonStyle {
    /// The explicit value ``makeBuffer(configuration:context:)``'s body has
    /// for `query`'s guide, laid out at `dimensions` in `context`, or `nil`
    /// when it has none: the body asked as any view is.
    @MainActor
    func makeGuide(
        _ query: AlignmentGuideQuery, configuration: Configuration, in dimensions: ViewDimensions,
        context: RenderContext
    ) -> Double? {
        guard query.kind.mayBeReported(by: Body.self) else { return nil }
        let body = RenderObservation.observingStyleBody(of: Self.self, kind: .styleMeasure, context: context) {
            makeBody(configuration: configuration)
        }
        return query.explicitValue(of: body, in: dimensions, context: context)
    }
}

// MARK: - A Built-in Face

@MainActor extension _ButtonStyleBody {
    /// A built-in face may report a text baseline: its label's row, below the
    /// rows a three-row face draws above it.
    static var _providesAlignmentGuide: Bool { true }
}

@MainActor extension _ButtonStyleBody: GuideReaching {
    /// A face reports its text baselines and nothing else.
    package static func mayReportGuide(_ kind: GuideKind) -> Bool { kind == .textBaseline }
}

@MainActor extension _ButtonStyleBody: AlignmentGuideQuerying {
    /// The face's text baselines: its label's first row and its last, where
    /// the face draws rows above and below the label (a ``ControlSize/large``
    /// or ``ControlSize/extraLarge`` one). `nil` for a face of one row and a
    /// plain label, whose label's rows are the button's own and whose
    /// baselines are the default ones, and for every other guide.
    ///
    /// As SwiftUI lines a large button's label up with the text beside it in
    /// a row aligned on `.firstTextBaseline`, not its face's top edge.
    func explicitGuide(
        _ query: AlignmentGuideQuery, in dimensions: ViewDimensions, context: RenderContext
    ) -> Double? {
        guard case .vertical(let guide) = query else { return nil }
        let appearance = sized(in: context).appearance
        guard !appearance.isPlain else { return nil }
        let rows = appearance.edges.rows
        let above = (rows - 1) / 2
        guard above > 0 else { return nil }
        switch guide {
        case .firstTextBaseline: return Double(above)
        case .lastTextBaseline: return Double(max(above, dimensions.height - 1 - (rows - 1 - above)))
        default: return nil
        }
    }
}
