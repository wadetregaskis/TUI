//  🖥️ TUI — A Terminal UI framework for Swift
//  OverlayScene.swift
//
//  The scenes presented over the window in front rather than as windows of
//  their own — a `Settings` scene's sheet, an alert scene — and the view that
//  presents them there.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// MARK: - Overlay Scenes

/// A scene the presenter shows over the window in front rather than as a
/// window of its own: TUIScenes' `Settings`, whose tabs are the settings
/// panel's first (``SettingsPanel``), and `AlertScene`, an alert.
///
/// Opaque to this module, which cannot see the presentations they are drawn
/// with: an alert scene hands over the view that presents it — an empty view
/// carrying the presentation modifier — which the presenter draws beside the
/// window's content (``_SceneOverlayHost``), as a `.sheet` written on a view in
/// the page presents over the whole page; a `Settings` scene hands over its
/// tabs, which the panel draws.
package protocol OverlayScene: Scene {
    /// Whether it is a `Settings` scene, whose tabs the settings panel shows
    /// (``settingsTabs(in:)``) and which draws nothing of its own.
    var isSettings: Bool { get }

    /// A `Settings` scene's tabs: one for each of a `TabView`'s tabs — written
    /// in the scene, or in the body of a view of the app's own, which is
    /// evaluated at `walk` — or one, named after the app, for any other
    /// content. Empty for any other scene.
    @MainActor
    func settingsTabs(in walk: RenderContext) -> [SettingsTab]

    /// Whether the overlay scene is actively presenting over the window this frame.
    @MainActor
    var isPresenting: Bool { get }

    /// The view that presents the scene, in `presenter`'s app: an empty view
    /// whose presentation modifier is bound to the scene's own state (an alert
    /// scene's binding). Not asked of a `Settings` scene.
    @MainActor
    func overlay(in presenter: ScenePresenter) -> AnyView
}

extension OverlayScene {
    /// None: the scene is no `Settings` scene.
    package func settingsTabs(in walk: RenderContext) -> [SettingsTab] { [] }

    /// Default: not actively presenting unless the scene says so.
    package var isPresenting: Bool { false }
}

/// One overlay scene, as the presenter shows it this frame: its view and what
/// its modifiers state, keyed by its place in the body.
package struct SceneOverlay {
    /// The scene's place in the body: what its view's state is kept under.
    let key: String

    /// What the scene's modifiers state, applied to its view alone.
    let configuration: SceneConfiguration

    /// The view that presents it.
    let view: AnyView

    /// Whether this overlay is currently presenting over the window content.
    let isPresenting: Bool

    init(key: String, configuration: SceneConfiguration, view: AnyView, isPresenting: Bool = true) {
        self.key = key
        self.configuration = configuration
        self.view = view
        self.isPresenting = isPresenting
    }
}

/// The overlay scenes a window presents this frame, by reference: carried down
/// the scene tree to the window scene that draws them, and taken off there, so
/// no view's environment holds it.
@MainActor
final class SceneOverlayList: Equatable {
    let overlays: [SceneOverlay]

    init(_ overlays: [SceneOverlay]) {
        self.overlays = overlays
    }

    nonisolated static func == (lhs: SceneOverlayList, rhs: SceneOverlayList) -> Bool {
        lhs === rhs
    }
}

private struct SceneOverlaysKey: EnvironmentKey {
    static let defaultValue: SceneOverlayList? = nil
}

extension EnvironmentValues {
    /// The overlay scenes the window being drawn presents — the window in
    /// front's — or `nil`.
    var sceneOverlays: SceneOverlayList? {
        get { self[SceneOverlaysKey.self] }
        set { self[SceneOverlaysKey.self] = newValue }
    }
}

// MARK: - Presenting Them

/// The window's content with the overlay scenes' views drawn beside it: the
/// content at its own identity, as it is drawn with none, and each overlay's
/// view at an identity of its own under it, in the scene's own environment,
/// its presentation layers handed up with the content's for the window to
/// composite over its content area.
///
/// Beside the content rather than around it, so a scene's statements (an alert
/// scene's `.dialogSeverity`) reach its presentation and not the window, and
/// the content keeps its identity whether or not an overlay scene is declared.
/// A presentation that holds the keyboard isolates the content as one written
/// on a view in the page does: its focus section is active and marked modal,
/// it grabs the key dispatcher, and the compositor's dimming drops the page's
/// regions.
struct _SceneOverlayHost<Content: View>: View, Renderable, Layoutable {
    let content: Content
    let overlays: [SceneOverlay]

    var body: Never { fatalError("_SceneOverlayHost renders via Renderable") }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        guard !context.isMeasuring else { return TUIView.renderToBuffer(content, context: context) }
        var overlayLayers = FrameBuffer().overlays
        let hasPresenting = overlays.contains(where: \.isPresenting)
        // Render non-presenting overlays before content so dismissal teardown
        // (e.g. AlertPresentationModifier releasing its modal section) runs
        // before content renders.
        for overlay in overlays where !overlay.isPresenting {
            var overlayContext = context.withChildIdentity(erasedType: SceneOverlayMarker.self, key: overlay.key)
            overlay.configuration.applyRootOverrides(to: &overlayContext.environment)
            let presented = TUIView.renderToBuffer(overlay.view, context: overlayContext)
            overlayLayers.append(contentsOf: presented.overlays)
        }
        let contentContext = hasPresenting ? context.isolatedForBackground() : context
        var buffer = TUIView.renderToBuffer(content, context: contentContext)
        buffer.overlays.append(contentsOf: overlayLayers)
        for overlay in overlays where overlay.isPresenting {
            var overlayContext = context.withChildIdentity(erasedType: SceneOverlayMarker.self, key: overlay.key)
            overlay.configuration.applyRootOverrides(to: &overlayContext.environment)
            let presented = TUIView.renderToBuffer(overlay.view, context: overlayContext)
            buffer.overlays.append(contentsOf: presented.overlays)
        }
        return buffer
    }

    /// Transparent: it measures as its content, the overlays being presented
    /// over it.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}

/// The type an overlay scene's view's identity is keyed under.
private enum SceneOverlayMarker {}
