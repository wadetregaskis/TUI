//  🖥️ TUI — A Terminal UI framework for Swift
//  ViewArray.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore

// MARK: - ViewArray

/// A view that contains an array of identical views.
///
/// This type is used internally by `ViewBuilder` for for-in loops.
///
/// ```swift
/// ForEach(items) { item in
///     Text(item.name)
/// }
/// ```
///
/// - Important: This is framework infrastructure. Created automatically by
///   `@ViewBuilder` for array content. Do not instantiate directly.
nonisolated public struct ViewArray<Element: View>: View {
    /// The contained views.
    let elements: [Element]

    /// Creates a ViewArray from an array of views.
    ///
    /// - Parameter elements: The views this container holds.
    public init(_ elements: [Element]) {
        self.elements = elements
    }

    @MainActor public var body: Never {
        fatalError("ViewArray renders its children directly")
    }
}

// MARK: - ViewArray Rendering

@MainActor extension ViewArray: Renderable, ChildInfoProvider {
    public func renderToBuffer(context: RenderContext) -> FrameBuffer {
        FrameBuffer(verticallyStacking: childInfos(context: context).compactMap(\.buffer))
    }

    package func childInfos(context: RenderContext) -> [ChildInfo] {
        elements.enumerated().map { index, element in
            ChildInfo.make(
                for: element,
                context: context.withChildIdentity(type: type(of: element), index: index)
            )
        }
    }
}
