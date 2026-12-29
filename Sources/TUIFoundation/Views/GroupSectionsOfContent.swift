//  🖥️ TUI — A Terminal UI framework for Swift
//  GroupSectionsOfContent.swift
//
//  `Group(sections:transform:)`: a view's sections, handed to a custom
//  container. `ForEach(sections:content:)` is in `ForEachSectionCollection.swift`.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// MARK: - Group(sections:transform:)

@MainActor
extension Group {
    /// Makes a group whose content is built from another view's sections.
    ///
    /// `transform` receives `view`'s sections as a ``SectionCollection``: each
    /// ``Section`` among its members is one, and the members between them form
    /// implicit sections, so there is always at least one.
    ///
    /// ```swift
    /// Group(sections: content) { sections in
    ///     ForEach(sections) { section in
    ///         VStack(alignment: .leading) {
    ///             section.header
    ///             section.content
    ///         }
    ///     }
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - view: The view whose sections `transform` is handed.
    ///   - transform: Builds the group's content from those sections.
    public init<Base: View, Result: View>(
        sections view: Base,
        @ViewBuilder transform: @escaping (SectionCollection) -> Result
    ) where Content == GroupSectionsOfContent<Base, Result> {
        self.content = GroupSectionsOfContent(base: view, transform: transform)
    }
}

// MARK: - Group Sections Of Content

/// The content of a group built from another view's sections.
///
/// You don't use this type directly: ``Group/init(sections:transform:)``
/// creates it.
nonisolated public struct GroupSectionsOfContent<Sections: View, Content: View>: View {
    /// The view whose sections are handed to `transform`.
    let base: Sections

    /// Builds the content from the sections.
    let transform: (SectionCollection) -> Content

    @MainActor public var body: some View {
        _GroupSectionsCore(sections: self)
    }
}

@MainActor extension GroupSectionsOfContent: ChildViewProvider {
    /// The views `transform` builds, as the enclosing container's children —
    /// with the sections and the result in scopes of their own, for the reason
    /// ``GroupElementsOfContent`` gives.
    package func childViews(context: RenderContext) -> [ChildView] {
        let sections = SectionCollection(
            resolving: base, in: context.withChildIdentity(type: Sections.self, index: 0))
        let resultScope = context.withChildIdentity(type: Content.self, index: 1)
        // Observed, measuring too: a stack asks for these to measure, and the
        // transform is the result's body, deferred to here.
        let result = RenderObservation.observingBodyClosure(of: Self.self, context: resultScope, observesWhenMeasuring: true) {
            transform(sections)
        }
        return resolveChildViews(from: result, context: resultScope).map {
            $0.pinningIdentity(to: resultScope.identity)
        }
    }

    /// Remembered for the pass, as ``GroupElementsOfContent``'s are.
    package var childViewsAreWorthMemoising: Bool { true }
}

/// The transform's views stacked vertically, for where nothing above lays them
/// out.
private struct _GroupSectionsCore<Sections: View, Content: View>: View, Renderable, Layoutable {
    let sections: GroupSectionsOfContent<Sections, Content>

    var body: Never {
        fatalError("_GroupSectionsCore renders via Renderable")
    }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        ChildView.measureStackedVertically(
            resolveChildViews(from: sections, context: context), proposal: proposal, context: context)
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        ChildView.renderStackedVertically(resolveChildViews(from: sections, context: context), context: context)
    }
}
