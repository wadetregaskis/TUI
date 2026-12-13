//  🖥️ TUI — A Terminal UI framework for Swift
//  ContentMode.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - ContentMode

/// Whether content kept to its shape should sit wholly inside the space it is
/// given, or cover all of it.
///
/// Pass one to ``View/aspectRatio(_:contentMode:)`` to say how an image, or
/// any other view, grows or shrinks to its space without being stretched.
///
/// - ``fit``: The largest size that fits inside the space; there may be
///   empty cells beside it.
/// - ``fill``: The smallest size that covers the space; one side may spill
///   past it.
///
/// ## Usage
///
/// ```swift
/// Image(.file("photo.png"))
///     .aspectRatio(contentMode: .fit)
///
/// Image(.url("https://example.com/photo.png"))
///     .aspectRatio(16.0/9.0, contentMode: .fill)
/// ```
public enum ContentMode: Sendable, Equatable {
    /// Makes the content as large as it can be while still fitting inside
    /// the space on both axes, keeping its shape.
    case fit

    /// Makes the content just large enough to cover the space, keeping its
    /// shape, so it may run past the space on one axis.
    case fill
}
