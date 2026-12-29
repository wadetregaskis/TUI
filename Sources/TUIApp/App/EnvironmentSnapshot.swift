//  🖥️ TUI — A Terminal UI framework for Swift
//  EnvironmentSnapshot.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation

// MARK: - Environment Snapshot

/// A snapshot of environment values that affect rendered output.
///
/// Used by `RenderLoop` to detect environment changes (theme, appearance)
/// between frames. When the snapshot differs from the previous frame, the
/// render cache is cleared so `EquatableView`-cached subtrees re-render
/// with the updated values.
///
/// Only tracks values that affect visual output — reference-type infrastructure
/// services (`FocusManager`, `ThemeManager`) are excluded.
///
/// Internal (not private) so tests can pin which values participate: a value
/// missing from here is a class of "changed but stale subtrees keep the old
/// look" bug, and it is invisible in headless single-render tests.
internal struct EnvironmentSnapshot: Equatable {
    /// The active palette, compared by value where it can be (`isSamePalette(as:)`).
    /// Its id was not enough: the Example's Theme page edits its palette in place
    /// under the preset's id, so an edit changed no field here and memoised
    /// subtrees kept drawing the colours from before it.
    let palette: ComparablePalette

    /// The active appearance, by value. Its identifier was not enough: an app
    /// may choose an appearance of its own under one of TUI's identifiers
    /// (`\.chooseAppearance`, `Scene.appearance(_:)`), with another border.
    let appearance: Appearance

    /// How controls draw their faces at the root: the control style manager
    /// (View ▸ Control Style ▸) changes it between frames with no view value
    /// changing, and a memoised subtree's buttons went on drawing the faces
    /// from before the change.
    let controlStyle: ControlStyle

    /// What the `.automatic` toggle character set resolves to this frame. Under tmux this
    /// CHANGES mid-run when a different client attaches; without it in the
    /// snapshot, `EquatableView`/`ForEach`-memoized subtrees kept serving
    /// buffers with the OLD glyphs, so the screen showed a mix — rows the user
    /// touched re-rendered in the new style while untouched rows stayed in the
    /// old one (observed live: iTerm2 attached to a running app and the default
    /// toggles stayed ■/□ while the answer had flipped to emoji).
    let resolvedAutomaticToggleCharacterSet: ToggleCharacterSet

    /// The frame's locale, republished from the app language each frame. A
    /// language switch re-renders — but the memoised subtrees compare by
    /// VALUE, and the view values (localisation keys) don't change with the
    /// language, so without this every `EquatableView`/`ForEach`-memoized row
    /// kept serving buffers in the OLD language: the same mixed-screen class
    /// as the toggle-glyph field above, in a different coat.
    let localeIdentifier: String

    /// The frame's scene phase, republished from the run loop each frame the way
    /// the locale is, and for the same reason: it changes between frames with no
    /// view value and no `@State` changing, so without it a memoised subtree that
    /// read `\.scenePhase` went on drawing the phase from before a suspend.
    let scenePhase: ScenePhase

    /// The terminal cell's height-to-width ratio, which the render loop reads
    /// from `TIOCGWINSZ` every frame and publishes at the root — before this
    /// snapshot is taken, which it was not. A change of cell moves it (a 7x16
    /// cell is 2.29, an 8x17 one 2.13), and nothing a memo keys on moves with
    /// it, so without it here a memoised row kept an ASCII picture sized, and a
    /// radial or angular ramp shaped, for the cell before the change, beside
    /// fresh rows drawn for the new one.
    let imageCellAspect: Double

    /// The terminal cell's size in pixels, published beside the aspect from the
    /// same `ioctl`, for the same reason: a picture transmitted to the
    /// terminal is resampled to it.
    let imageCellPixels: TerminalCellPixels

    /// The terminal cell's size in points, published beside the pixels, and
    /// for the same reason: an image that is not resizable takes its natural
    /// size from it.
    let imageCellPoints: TerminalCellPoints?

    /// Whether to reduce motion: a scene's `.reduceMotion(_:)` can change it
    /// while the app runs, and a transition drawn before the change chose its
    /// effect by it.
    let accessibilityReduceMotion: Bool

    /// The terminal's size in cells, which the render loop reads every frame
    /// and publishes at the root, as `\.terminalWidth` and `\.terminalHeight`.
    /// A view in a frame of its own size — a card, a status line — is offered
    /// the same cells at every terminal size, so nothing a memo keys on moves
    /// on a resize; without these a memoised row that read the size went on
    /// drawing for the one before, beside fresh rows drawn for the new one.
    let terminalWidth: Int
    let terminalHeight: Int

    /// What the terminal does with what the app asks of it beyond the screen
    /// (`\.terminalFeatures`). Under tmux whether the progress bar shows
    /// CHANGES mid-run, as a client that draws one attaches or the last one
    /// detaches, with no view value changing; without it here a memoised view
    /// that drew its own progress where the terminal showed none went on
    /// drawing it, or not, as before the change.
    let terminalFeatures: TerminalFeatures

    /// What the terminal can do, feature by feature (`\.terminalCapabilities`).
    /// It changes mid-run with no view value changing — a key that shows
    /// Option is sent as Meta, a tmux client that draws the progress bar
    /// attaching — and without it here a memoised view that said the terminal
    /// lacked a feature went on saying so.
    let terminalCapabilities: TerminalCapabilities

    /// When tooltips appear, as the root publishes it: the Help menu's Show
    /// Tooltips and Show All Tooltips change it between frames with no view
    /// value changing, and a memoised subtree that drew its `help(_:)` views'
    /// panels, or did not, went on doing so as before the change.
    let tooltipTrigger: TooltipTrigger

    /// How many times TUI's own settings may have changed
    /// (``ViewPreferenceOverrides/generation``): a person's choice in the
    /// settings panel or the View menu — the text cursor's shape, wider scroll
    /// bars — changes values at the root with no view value changing, and a
    /// memoised subtree went on drawing the ones from before. The count rather
    /// than each value, so a setting added later is covered.
    let settingsGeneration: Int

    /// The keys that quit and that show help, as the scene states them
    /// (`Scene.quitShortcut(_:)`, `Scene.helpKey(_:)`): an app may move either as
    /// it runs, and a memoised view that names the key went on naming the last.
    let quitShortcut: ComparableQuitShortcut
    let helpKey: Key?

    /// Whether links open on this computer (`\.opensURLs`): an app may change
    /// its answer as it runs, and a memoised view that offered to open one, or
    /// did not, went on doing so.
    let opensURLs: Bool

    /// Creates a snapshot from fully-built environment values.
    @MainActor
    init(from environment: EnvironmentValues) {
        self.palette = ComparablePalette(environment.palette)
        self.appearance = environment.appearance
        self.controlStyle = environment.controlStyle
        self.resolvedAutomaticToggleCharacterSet = environment.resolvedAutomaticToggleCharacterSet
        self.localeIdentifier = environment.locale.identifier
        self.scenePhase = environment.scenePhase
        self.imageCellAspect = environment.imageCellAspect
        self.imageCellPixels = environment.imageCellPixels
        self.imageCellPoints = environment.imageCellPoints
        self.accessibilityReduceMotion = environment.accessibilityReduceMotion
        self.terminalWidth = environment.terminalWidth
        self.terminalHeight = environment.terminalHeight
        self.terminalFeatures = environment.terminalFeatures
        self.terminalCapabilities = environment.terminalCapabilities
        self.tooltipTrigger = environment.tooltipTrigger
        self.quitShortcut = ComparableQuitShortcut(environment.quitShortcut)
        self.helpKey = environment.helpKey
        self.opensURLs = environment.opensURLs
        self.settingsGeneration = environment.viewPreferenceOverrides?.generation ?? 0
    }
}
