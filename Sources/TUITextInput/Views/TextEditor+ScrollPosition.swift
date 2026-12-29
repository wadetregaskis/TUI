//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditor+ScrollPosition.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

/// The scroll position of a ``TextEditor``, in 0-based line numbers — a TUI
/// value with no SwiftUI counterpart.
///
/// Bind one to an editor with ``View/textEditorScrollPosition(_:)`` to read
/// which lines are currently on screen or to scroll the editor to a specific
/// line without moving the caret.
public struct TextEditorScrollPosition: Equatable, Sendable {
    /// The 0-based index of the first visible line at the top of the editor,
    /// or `nil` before the editor has rendered.
    public var topLine: Int?

    /// The 0-based half-open range of lines currently visible in the editor,
    /// or `nil` before the editor has rendered.
    public internal(set) var visibleLines: Range<Int>?

    /// Whether scrolling to ``topLine`` may scroll past the end of the text
    /// so a line in the final screenful can still sit at the top row.
    public var allowsOverscroll: Bool

    /// Bumped by ``scrollTo(line:allowsOverscroll:)`` so repeated requests to
    /// the same line still fire after the user scrolled away.
    var requestToken: UInt64 = 0

    /// Creates a scroll position for a ``TextEditor``.
    ///
    /// - Parameters:
    ///   - topLine: An optional initial 0-based line to show at the top.
    ///   - allowsOverscroll: Whether scrolling may go past the final line so
    ///     lines in the last screenful can sit at the top row.
    public init(topLine: Int? = nil, allowsOverscroll: Bool = false) {
        self.topLine = topLine
        self.visibleLines = nil
        self.allowsOverscroll = allowsOverscroll
    }

    /// Requests scrolling the editor so `line` (0-based) sits at the top of
    /// the viewport, leaving the caret where it is.
    ///
    /// - Parameters:
    ///   - line: The 0-based line index to bring to the top.
    ///   - allowsOverscroll: When `true`, allows scrolling past the final line
    ///     of text so lines in the last screenful can sit at the top row.
    public mutating func scrollTo(line: Int, allowsOverscroll: Bool = false) {
        self.topLine = max(0, line)
        self.allowsOverscroll = allowsOverscroll
        self.requestToken &+= 1
    }
}

extension View {
    /// Binds a ``TextEditor``'s scroll position so the app can read the
    /// visible lines and scroll to a line programmatically without moving the
    /// caret — a TUI modifier with no SwiftUI counterpart.
    ///
    /// ```swift
    /// @State private var scroll = TextEditorScrollPosition()
    ///
    /// TextEditor(text: $source)
    ///     .textEditorScrollPosition($scroll)
    /// ```
    ///
    /// - Parameter position: A binding to the editor's scroll position.
    /// - Returns: A view whose editors read and write `position`.
    nonisolated public func textEditorScrollPosition(_ position: Binding<TextEditorScrollPosition>) -> some View {
        environment(\.textEditorScrollPosition, position)
    }
}

extension EnvironmentValues {
    private struct TextEditorScrollPositionKey: EnvironmentKey {
        static let defaultValue: Binding<TextEditorScrollPosition>? = nil
    }

    /// The scroll position binding attached to a ``TextEditor`` via
    /// ``View/textEditorScrollPosition(_:)``.
    var textEditorScrollPosition: Binding<TextEditorScrollPosition>? {
        get { self[TextEditorScrollPositionKey.self] }
        set { self[TextEditorScrollPositionKey.self] = newValue }
    }
}

extension _TextEditorCore {
    /// Applies a programmatic scroll request from
    /// ``View/textEditorScrollPosition(_:)`` if the binding's `topLine` or
    /// `requestToken` changed since the editor last saw it.
    func applyScrollPositionRequest(
        to handler: TextEditorHandler, lineCount: Int, context: RenderContext
    ) {
        guard let binding = context.environment.textEditorScrollPosition else { return }
        let position = binding.wrappedValue
        guard let targetLine = position.topLine else { return }
        let isNewRequest =
            handler.lastScrollPosition == nil
            || handler.lastScrollPosition?.topLine != position.topLine
            || handler.lastScrollPosition?.requestToken != position.requestToken
        guard isNewRequest else { return }
        let clampedLine = max(0, min(targetLine, max(0, lineCount - 1)))
        handler.scrollLine = clampedLine
        handler.scrollRowInLine = 0
        handler.scrollBlankRows = 0
        handler.isWheelScrolled = true
        handler.allowsTopOverscroll = position.allowsOverscroll
        handler.lastScrollPosition = (position.topLine, position.requestToken)
    }

    /// Writes the rendered top line and visible line range back to
    /// ``View/textEditorScrollPosition(_:)`` when they changed.
    func reportScrollPosition(
        _ handler: TextEditorHandler, window: Window, height: Int, context: RenderContext
    ) {
        guard let binding = context.environment.textEditorScrollPosition else { return }
        context.environment.volatileReadTracker?.recordRenderSideEffect()
        let visible = visibleLines(window, handler: handler, height: height)
        let currentTop = visible.lowerBound
        var position = binding.wrappedValue
        if position.topLine != currentTop || position.visibleLines != visible {
            position.topLine = currentTop
            position.visibleLines = visible
            handler.lastScrollPosition = (position.topLine, position.requestToken)
            binding.wrappedValue = position
        } else {
            handler.lastScrollPosition = (position.topLine, position.requestToken)
        }
    }
}
