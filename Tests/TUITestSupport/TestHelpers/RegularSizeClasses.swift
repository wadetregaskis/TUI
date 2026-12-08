//  🖥️ TUI — A Terminal UI framework for Swift
//  RegularSizeClasses.swift
//
//  The size classes follow the terminal's size: compact under 80 columns, or
//  under 24 rows for the vertical class (deviation E6). A test drawn in a small
//  terminal for room's sake, about something other than the size classes,
//  pins them regular with this, so its table keeps its columns, its split view
//  its sidebar and its sheet its place, as they had before the classes moved.
//
//  Created by Wade Tregaskis
//  License: MIT

// Built for tests only: a plain `swift build -c release` compiles this file empty (see TUITestSupport in Package.swift).
#if TUI_TEST_SUPPORT && canImport(Testing)

import TUIFoundation
import TUIView

extension View {
    /// This view with both size classes regular, whatever the terminal's size.
    nonisolated package func inRegularSizeClasses() -> some View {
        environment(\.horizontalSizeClass, .regular).environment(\.verticalSizeClass, .regular)
    }
}

#endif
