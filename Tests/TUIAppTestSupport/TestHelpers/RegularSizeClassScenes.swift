//  🖥️ TUI — A Terminal UI framework for Swift
//  RegularSizeClassScenes.swift
//
//  `inRegularSizeClasses()` for a scene: what TUITestSupport's view modifier
//  of that name does for a view, for a test whose app's window group holds an
//  `if` or a `switch`, where a view modifier has nothing to hang on.
//
//  Created by Wade Tregaskis
//  License: MIT

// Built for tests only: a plain `swift build -c release` compiles this file empty (see TUITestSupport in Package.swift).
#if TUI_TEST_SUPPORT && canImport(Testing)

import TUIApp
import TUIFoundation

extension Scene {
    /// This scene with both size classes regular, whatever the terminal's size.
    package func inRegularSizeClasses() -> some Scene {
        environment(\.horizontalSizeClass, .regular).environment(\.verticalSizeClass, .regular)
    }
}

#endif
