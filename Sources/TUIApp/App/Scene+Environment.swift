//  🖥️ TUI — A Terminal UI framework for Swift
//  Scene+Environment.swift
//
//  SwiftUI's scene-level environment modifiers: a value, an observable object
//  or a transform written on a `WindowGroup` reaches everything the scene
//  draws — its content and the app header and status bar outside it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import TUICore
import TUIFoundation
import TUIView

// MARK: - Public Modifiers

extension Scene {
    /// Writes one environment value for everything this scene draws: its
    /// windows' content, and the app header and status bar around it — mirrors
    /// SwiftUI's `Scene.environment(_:_:)`.
    ///
    /// - Parameters:
    ///   - keyPath: The ``EnvironmentValues`` property to set.
    ///   - value: The value to give it.
    /// - Returns: This scene, with `value` in its environment.
    public func environment<V>(_ keyPath: WritableKeyPath<EnvironmentValues, V>, _ value: V) -> some Scene {
        _EnvironmentScene(content: self, keyPath: keyPath) { $0[keyPath: keyPath] = value }
    }

    /// Places an observable object in the scene's environment — mirrors
    /// SwiftUI's `Scene.environment(_:)`.
    ///
    /// Descendants, the status bar's items among them, read it with
    /// `@Environment(MyModel.self)`. `nil` removes one placed further out.
    ///
    /// - Parameter object: The object to place, found again by its type, or
    ///   `nil` to remove an object of type `T` placed further out.
    /// - Returns: This scene, with `object` in its environment.
    public func environment<T: AnyObject & Observable>(_ object: T?) -> some Scene {
        _EnvironmentScene(content: self) { $0[observable: T.self] = object }
    }

    /// Changes an inherited environment value in place, for everything this
    /// scene draws — mirrors SwiftUI's `Scene.transformEnvironment(_:transform:)`.
    ///
    /// - Parameters:
    ///   - keyPath: The key path of the value to transform.
    ///   - transform: A function that changes the inherited value in place. It
    ///     runs once per frame, and so must be a pure function of the value.
    /// - Returns: A scene whose environment has the transformed value.
    public func transformEnvironment<V>(
        _ keyPath: WritableKeyPath<EnvironmentValues, V>,
        transform: @escaping (inout V) -> Void
    ) -> some Scene {
        _EnvironmentScene(content: self) { transform(&$0[keyPath: keyPath]) }
    }

    #if canImport(Darwin)
        /// Sets the store that ``AppStorage`` properties in this scene's views
        /// use when they name none — mirrors SwiftUI's
        /// `Scene.defaultAppStorage(_:)`.
        ///
        /// An `@AppStorage` that names no store reads and writes the one set
        /// nearest above it: a view's `defaultAppStorage(_:)` outweighs the
        /// scene's.
        ///
        /// - Parameter store: The `UserDefaults` that `@AppStorage` reads and
        ///   writes when it names no store of its own.
        /// - Returns: A scene whose `@AppStorage` properties use `store`.
        public func defaultAppStorage(_ store: UserDefaults) -> some Scene {
            let value = DefaultAppStorage(store)
            return _EnvironmentScene(content: self, store: value.store) { $0.defaultAppStorage = value }
        }
    #endif

    /// Sets the store that ``AppStorage`` properties in this scene's views use
    /// when they name none, given as a TUI ``StorageBackend``: the form
    /// available on every platform.
    ///
    /// The store is flushed when the app quits, as ``StorageDefaults/backend``
    /// is.
    ///
    /// - Parameter store: The store to use as the default for `AppStorage`.
    /// - Returns: A scene whose `@AppStorage` properties use `store`.
    public func defaultAppStorage(_ store: any StorageBackend) -> some Scene {
        let value = DefaultAppStorage(store)
        return _EnvironmentScene(content: self, store: store) { $0.defaultAppStorage = value }
    }
}

// MARK: - App-Wide Values

extension Scene {
    /// Sets an environment value that belongs to the app rather than to any
    /// one window, as the bundle's Info.plist does in SwiftUI: written on any
    /// scene, it reaches every window, and every presentation over one,
    /// whichever is in front. Where several scenes write it, the first in the
    /// order the body declares them wins, as the window the app opens at
    /// launch is the first; within one scene's chain, the write closest to
    /// the content, as with ``environment(_:_:)``. For a TUI modifier whose
    /// value is the app's: `aboutPanel(applicationName:…)`.
    package func appWideEnvironment<V>(_ keyPath: WritableKeyPath<EnvironmentValues, V>, _ value: V) -> some Scene {
        _EnvironmentScene(content: self, keyPath: keyPath, isAppWide: true) { $0[keyPath: keyPath] = value }
    }
}

// MARK: - Wrapper Scene

/// Framework-internal scene wrapper that writes into the frame's root
/// environment.
///
/// `RenderLoop` applies the write where it applies a scene's palette (see
/// ``SceneConfiguration/applyRootOverrides(to:)``), so a value set on a scene
/// reaches the content tree and the out-of-tree surfaces alike — a status bar
/// item reading `@Environment(Model.self)` finds the model a
/// `WindowGroup { … }.environment(model)` put there.
internal struct _EnvironmentScene<Content: Scene>: Scene {
    let content: Content
    /// The value `write` replaces, where it replaces one value
    /// (`.environment(_:_:)`); `nil` for any other write. A `var` with a
    /// default, so the memberwise initializer leaves it out for those.
    var keyPath: AnyKeyPath?
    /// Whether the value is the app's rather than this scene's windows'
    /// (``Scene/appWideEnvironment(_:_:)``).
    var isAppWide = false
    /// The store the write makes the scene's default
    /// (``Scene/defaultAppStorage(_:)``), which the app flushes as it quits;
    /// `nil` for any other write.
    var store: (any StorageBackend)?
    let write: (inout EnvironmentValues) -> Void

    /// A primitive scene: it renders through `SceneRenderable`.
    var body: Never { fatalError("_EnvironmentScene renders via SceneRenderable") }
}

extension _EnvironmentScene: ConfiguringScene {
    /// Queued after the writes of the scenes outside it, so the one closest to
    /// the content lands last and wins, as in a view's environment.
    func configure(_ configuration: inout SceneConfiguration) {
        if isAppWide {
            configuration.appWideEnvironmentWrites.append(write)
            return
        }
        configuration.environmentWrites.append(write)
        if let store { configuration.defaultStores.append(store) }
        if let keyPath { configuration.displayOptionsWritten.formUnion(SceneDisplayOptions(writing: keyPath)) }
    }

    var configuredContent: (any Scene)? { content }
}

extension _EnvironmentScene: SceneRenderable {
    /// The values are applied by `RenderLoop`; rendering forwards to the
    /// wrapped scene.
    func renderScene(context: RenderContext) -> FrameBuffer {
        content.renderSceneTree(context: context)
    }
}
