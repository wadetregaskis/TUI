//  🖥️ TUI — A Terminal UI framework for Swift
//  PresentationBackgroundProviding.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// MARK: - The trait

/// Content that has named its presentation's background.
@MainActor
package protocol PresentationBackgroundProviding {
    /// `view`, with the background behind it.
    func presentationBackground<V: View>(behind view: V) -> AnyView
}

extension PresentationTraits {
    /// `view` with the background `content` named for its presentation, if it
    /// named one.
    @MainActor
    static func withBackground<V: View>(_ view: V, from content: any View) -> AnyView? {
        outermost(PresentationBackgroundProviding.self, of: content)?
            .presentationBackground(behind: view)
    }
}
