//  🖥️ TUI — A Terminal UI framework for Swift
//  SplitViewRestoresSizes.swift
//
//  Whether split views and inspectors keep the sizes the reader chose from one
//  launch of the app to the next.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

extension EnvironmentValues {
    private struct SplitViewRestoresSizesKey: EnvironmentKey {
        static let defaultValue = true
    }

    /// Whether a split view or an inspector here keeps the sizes the reader
    /// chose from one launch to the next. `true` unless an app says otherwise
    /// with ``View/splitViewRestoresSizes(_:)``.
    var splitViewRestoresSizes: Bool {
        get { self[SplitViewRestoresSizesKey.self] }
        set { self[SplitViewRestoresSizesKey.self] = newValue }
    }
}

extension View {
    // A deliberate deviation from SwiftUI, which keeps a split's sizes only
    // while the app runs: the owner's ruling SPLIT-RESTORE-1, 2026-12-09
    // (F6 in Documentation/SwiftUI parity/Deliberate deviations from
    // SwiftUI.md). This modifier is the way back to SwiftUI's behaviour.
    /// Sets whether the split views and inspectors in this view keep their
    /// sizes from one launch of the app to the next.
    ///
    /// Where the person moves the divider of an ``HSplitView``, a
    /// ``VSplitView`` or an inspector, TUI keeps the sizes in the window's
    /// scene storage, beside your `@SceneStorage` values, and puts them back
    /// the next time the app runs. Pass `false` and the splits in this view
    /// start afresh at each launch: nothing is read from the scene storage
    /// for them, and nothing is written. The sizes the person chooses are
    /// still kept while the app runs.
    ///
    /// Write it on one split view, or on a view that holds several:
    ///
    /// ```swift
    /// HSplitView {
    ///     Outline()
    ///     Editor()
    /// }
    /// .splitViewRestoresSizes(false)   // starts even, every launch
    /// ```
    ///
    /// - Note: **Differs from SwiftUI**: SwiftUI keeps a split view's and an
    ///   inspector's sizes only while the app runs. TUI keeps them across
    ///   launches unless you pass `false` here (see
    ///   <doc:DifferencesFromSwiftUI>).
    ///
    /// - Parameter restores: Whether the splits keep their sizes across
    ///   launches (default `true`).
    /// - Returns: A view whose splits follow the setting.
    nonisolated public func splitViewRestoresSizes(_ restores: Bool = true) -> some View {
        environment(\.splitViewRestoresSizes, restores)
    }
}
