//  🖥️ TUI — A Terminal UI framework for Swift
//  SplitPaneRestoration.swift
//
//  A split view's divider positions kept in the window's scene storage, so
//  that the next launch of the app puts them back.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

// Measured: `Tools/SwiftUIProbes/Split view sizes across launches (SPLIT-SIZES)/`.
// A deliberate deviation from SwiftUI: the owner's ruling SPLIT-RESTORE-1,
// 2026-12-09 (F6 in Documentation/SwiftUI parity/Deliberate deviations from
// SwiftUI.md). Turned off with `View.splitViewRestoresSizes(false)`.
/// Where a split keeps the sizes the reader chose (``SplitPaneSizes/chosen``)
/// across launches: in the scene storage of the window it is drawn in, as an
/// `@SceneStorage` property of the app's would keep a value, under a key of
/// the split's identity.
///
/// SwiftUI on macOS keeps no split view's sizes across launches: it gives
/// its split views no autosave name and writes nothing for them in a window's
/// restorable state. TUI keeps them, as many Mac apps keep theirs with
/// `NSSplitView`'s autosave: an app built for a terminal is launched afresh
/// far more often than a Mac app's window is reopened.
struct SplitPaneRestoration {
    /// One arrangement's chosen sizes, as stored.
    struct Choice: Codable, Equatable {
        /// The layout (``_SplitViewCore/layout``) the sizes are for.
        var layout: Int
        /// The panes' sizes, first to last; their number is the arrangement's.
        var sizes: [Int]
    }

    /// The stored choices, through `@SceneStorage`'s own machinery: the
    /// window's namespace, the terminal session's copy and the last saved.
    private let storage: SceneStorage<[Choice]>

    /// The key the split at `identity` keeps its sizes under: a digest of its
    /// path, the same from launch to launch while the app's views are, and
    /// short whatever the depth of the split. A tab's value or a row's id in
    /// the path is spelled as it will be then
    /// (``IdentityKeyTable/launchStablePath(_:)``).
    @MainActor static func key(for identity: ViewIdentity) -> String {
        let path = AmbientApp.renderState?.identityKeyTable.launchStablePath(identity.path) ?? identity.path
        return "TUI.splitView." + path.stableDigest
    }

    /// Whether a split drawn in `environment` keeps its sizes across
    /// launches: where the app keeps its view state
    /// (``EnvironmentValues/keepsViewState``), unless the app turned it off
    /// (``View/splitViewRestoresSizes(_:)``).
    static func isOn(in environment: EnvironmentValues) -> Bool {
        environment.keepsViewState && environment.splitViewRestoresSizes
    }

    /// The restoration of the split drawn in `context`, or `nil` where it
    /// keeps nothing across launches (``isOn(in:)``).
    @MainActor init?(context: RenderContext) {
        guard Self.isOn(in: context.environment) else { return nil }
        storage = SceneStorage(key: Self.key(for: context.identity), defaultValue: [], store: nil)
        refresh(context.environment)
    }

    /// Points the storage at the window, the session and the store that
    /// `environment` names, as an `@SceneStorage` is pointed each time its
    /// view is drawn.
    func refresh(_ environment: EnvironmentValues) {
        storage.resolveEnvironment(environment)
    }

    /// The sizes kept from an earlier launch, by arrangement. A choice no
    /// split could have made — an empty one, or a pane under a cell — is
    /// left out.
    func kept() -> [SplitPaneSizes.Arrangement: [Int]] {
        var kept: [SplitPaneSizes.Arrangement: [Int]] = [:]
        for choice in storage.wrappedValue where !choice.sizes.isEmpty && choice.sizes.allSatisfy({ $0 >= 1 }) {
            kept[SplitPaneSizes.Arrangement(layout: choice.layout, count: choice.sizes.count)] = choice.sizes
        }
        return kept
    }

    /// Keeps `chosen` for the next launch.
    func keep(_ chosen: [SplitPaneSizes.Arrangement: [Int]]) {
        storage.wrappedValue = chosen
            .sorted { ($0.key.layout, $0.key.count) < ($1.key.layout, $1.key.count) }
            .map { Choice(layout: $0.key.layout, sizes: $0.value) }
    }
}
