//  🖥️ TUI — A Terminal UI framework for Swift
//  KeyboardShortcutModifier.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

// MARK: - Keyboard Shortcut Modifier

/// Plants the claimable carrier ``View/keyboardShortcut(_:)`` offers to the
/// first control rendered under it.
///
/// A plain `environment(\.assignedKeyboardShortcut, …)` did this until the
/// registration became replayable, and it did two things this must not:
///
/// - **It stopped every memo below it storing.** `KeyboardShortcutAssignment` is
///   a per-frame claim box, not a value, so `RenderCache.noteAppliedEnvironment`
///   answered `.incomparable` for it and `EnvironmentModifier` — which is what
///   a plain `.environment(_:_:)` is, and which writes the flag
///   (EnvironmentModifier.swift) — set `hasUncomparableEnvironmentValue`
///   over the whole subtree. That is the right answer for a value a subtree
///   might draw from and nothing could compare; it is the wrong one here,
///   because the only reader is `Button`, and what a `Button` does with it —
///   register an action for the frame — is declared to the memo on its own
///   (`KeyboardShortcutRegistrar/declare(_:commandChord:repeats:standingInFor:title:action:carrier:context:)`). So the
///   carrier is assigned straight into the environment, as `.focusSection`
///   assigns its section, and the subtree keeps its cache.
/// - **It could not say where it was planted.** A registration may be replayed
///   only when the modifier carrying it sits INSIDE the memo that would store
///   it; planted above one, the carrier is still there to be claimed on a frame
///   the memo serves, and the memo's key — made of the view value below the
///   modifier — cannot see the shortcut change. So each plant stamps the carrier
///   with `RenderContext.effectRecordingDepth`, the memo nesting in force where
///   it was planted, which is what the registrar compares its own against.
///
/// Both walks plant: a measure pass registers nothing, but it needs the
/// shortcut to reserve the width the hint prints in, and one carrier serves the
/// frame's measure and its render (see ``KeyboardShortcutAssignment``).
nonisolated struct KeyboardShortcutModifier<Content: View>: View {
    /// The content view, whose first control claims the shortcut.
    let content: Content

    /// The claim box, built with the view value rather than per pass, so the
    /// measure and the render of one frame share it. `nil` for
    /// `.keyboardShortcut(nil)`, which leaves the environment as it found it.
    let assignment: KeyboardShortcutAssignment?

    /// Whether it plants the control's fallback
    /// (``View/keyboardShortcutFallback(_:)-(KeyboardShortcut?)``) rather than
    /// its shortcut: the same claim, in a slot of its own.
    var isFallback = false

    @MainActor var body: Never {
        fatalError("KeyboardShortcutModifier renders via Renderable")
    }

    /// The context the content renders or measures under: the carrier in the
    /// environment, stamped with the memo nesting it was planted at.
    @MainActor private func planting(into context: RenderContext) -> RenderContext {
        guard let assignment else { return context }
        assignment.planted(atEffectRecordingDepth: context.effectRecordingDepth)
        // `\.keyboardShortcut` reads the carrier's shortcut, so anything below
        // may draw from it — a button style emphasising the default button —
        // and a memo below keys on its own view value, which cannot see the
        // shortcut change. So the SHORTCUT is noted as an environment
        // modifier notes its value (the carrier box itself compares by
        // identity and is new every frame), and a change drops what was
        // cached below. Both walks, as `EnvironmentModifier` does: the measure
        // memo has the same blind spot.
        let keyPath: AnyKeyPath =
            isFallback ? \EnvironmentValues.keyboardShortcutFallback : \EnvironmentValues.keyboardShortcut
        if let cache = context.renderCache,
            case .changed = cache.noteAppliedEnvironment(
                assignment.shortcut, identity: context.identity, keyPath: keyPath,
                depth: context.environmentApplicationDepth)
        {
            cache.clearAffected(by: context.identity)
        }
        var planted = context
        if isFallback {
            planted.environment.assignedKeyboardShortcutFallback = assignment
        } else {
            planted.environment.assignedKeyboardShortcut = assignment
        }
        planted.environmentApplicationDepth += 1
        return planted
    }
}

// MARK: - Renderable

@MainActor extension KeyboardShortcutModifier: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        TUIView.renderToBuffer(content, context: planting(into: context))
    }
}

// MARK: - Layoutable

@MainActor extension KeyboardShortcutModifier: Layoutable {
    /// Behaviour-only decorator — it renders `content` unchanged. Forwarding the
    /// measure keeps it off `measureChild`'s render-to-measure fallback and lets
    /// the wrapped view's flexibility propagate, exactly as `KeyEventModifier`
    /// does.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: planting(into: context))
    }
}

// MARK: - Registration

/// The one registration a control's `.keyboardShortcut` makes, shared by the
/// live render and by a value memo replaying it — see `EffectJournal`.
enum KeyboardShortcutRegistrar {
    /// The journal kind of a keyboard-shortcut registration.
    static let kind = EffectJournal.Kind("keyboardShortcut")

    // The fallback where the terminal delivers it: the owner, 2026-11-19.
    /// Claims the shortcut a `.keyboardShortcut` above offers, for the control
    /// rendering at `context`, and registers `action` for it — what every
    /// control with a primary action does with one: a `Button`, and a `Toggle`,
    /// as SwiftUI's shortcuts "activate a button or toggle".
    ///
    /// `.command` is not a key a terminal can report, so the shortcut is
    /// resolved to whatever stands in for it here (`.commandKey(_:)`) — the one
    /// place that both holds the environment and knows the shortcut. Resolved
    /// on EVERY pass, because a button hands it to its style so a menu row can
    /// print its hint (as AppKit draws a menu item's key equivalent), and a
    /// measure that didn't see the hint would size the menu too narrow for the
    /// render to fit it.
    ///
    /// Registration, though, is per-frame presence: the registry is emptied
    /// before every walk, so a control whose subtree was served from a value
    /// memo has to register again or its key equivalent is dead while it is
    /// still on screen. Declared to any value-memoizing ancestor either way
    /// (``declare(_:commandChord:repeats:standingInFor:title:action:carrier:context:)``).
    ///
    /// A hint (``View/keyboardShortcutHint(_:)``) binds nothing, but its key is
    /// in force under the control's name all the same, which it notes in the
    /// same place, and which a replay must note again.
    ///
    /// A fallback (``View/keyboardShortcutFallback(_:)-(KeyboardShortcut?)``)
    /// is claimed and bound the same way, beside the shortcut, and listed only
    /// where the shortcut is not.
    ///
    /// - Parameters:
    ///   - action: What the shortcut does: the control's primary action.
    ///   - isDisabled: Whether the control is disabled, which claims nothing:
    ///     it binds no key and lists none, but still names the key it would
    ///     have, as a disabled menu item on macOS goes on showing its own. The
    ///     offer stands, for an enabled control further along.
    ///   - repeats: Whether a held key's repeats run the action again.
    ///   - title: What the control is called, for the list of what is in force.
    ///   - context: Where the control renders.
    /// - Returns: The key to name beside the control, as resolved here: the
    ///   shortcut where the terminal sends it as itself, else the fallback
    ///   where it does (``KeyboardReporting/delivers(_:)``); `nil` where neither, where none was offered, or
    ///   another control claimed them. An enabled control's stay bound either
    ///   way: a person may have rebound the terminal's own key.
    @MainActor
    @discardableResult
    static func claim(
        action: @escaping () -> Void, isDisabled: Bool, repeats: Bool, title: @escaping () -> String,
        context: RenderContext
    ) -> KeyboardShortcut? {
        guard context.environment.claimsKeyboardShortcuts else { return nil }
        let environment = context.environment
        let shortcut: KeyboardShortcut?
        let fallback: KeyboardShortcut?
        if isDisabled {
            shortcut = named(environment.assignedKeyboardShortcut, context: context)
            fallback = named(environment.assignedKeyboardShortcutFallback, context: context)
        } else {
            shortcut = claim(
                environment.assignedKeyboardShortcut, standingInFor: nil, action: action, repeats: repeats,
                title: title, context: context)
            fallback = claim(
                environment.assignedKeyboardShortcutFallback, standingInFor: shortcut?.trigger, action: action,
                repeats: repeats, title: title, context: context)
        }
        return [shortcut, fallback].lazy.compactMap(\.self).first(where: environment.keyboardReporting.delivers)
    }

    /// The shortcut `assignment` offers, as resolved for the disabled control
    /// at `context` to name: nothing is claimed, registered or listed.
    @MainActor
    private static func named(_ assignment: KeyboardShortcutAssignment?, context: RenderContext) -> KeyboardShortcut? {
        assignment?.named(by: context.identity, isMeasuring: context.isMeasuring)?
            .resolved(commandKey: context.environment.commandKey)
    }

    /// Claims the shortcut `assignment` carries for the control rendering at
    /// `context`, and registers `action` for it, as the fallback of the
    /// shortcut on `standingInFor` where there is one: what ``claim(action:isDisabled:repeats:title:context:)``
    /// does with each of a control's two carriers.
    @MainActor
    private static func claim(
        _ assignment: KeyboardShortcutAssignment?, standingInFor shortcut: KeyboardShortcut.Trigger?,
        action: @escaping () -> Void, repeats: Bool, title: @escaping () -> String, context: RenderContext
    ) -> KeyboardShortcut? {
        guard let assignment, let claimed = assignment.claim(by: context.identity, isMeasuring: context.isMeasuring)
        else { return nil }
        let resolved = claimed.resolved(commandKey: context.environment.commandKey)
        // The shortcut as written too, where the app asked for a real ⌘ to
        // fire it (`.keyboardShortcutsMatchCommand()`); `nil` by default.
        let commandChord = claimed.commandChord(matching: context.environment.keyboardShortcutsMatchCommand)
        if let resolved, !context.isMeasuring {
            let binding = assignment.registers ? action : nil
            if register(
                resolved, commandChord: commandChord, repeats: repeats, standingInFor: shortcut, title: title,
                action: binding, context: context)
            {
                declare(
                    resolved, commandChord: commandChord, repeats: repeats, standingInFor: shortcut, title: title,
                    action: binding, carrier: assignment, context: context)
            }
        }
        return resolved
    }

    /// What a control is called: its `words`, or else what its `label` reads,
    /// drawn only if the list of what is in force asks. Drawn as a measure is, so
    /// that drawing it then, between frames, registers nothing.
    @MainActor
    static func title<Label: View>(words: String, label: Label?, context: RenderContext) -> () -> String {
        guard words.isEmpty, let label else { return { words } }
        var reading = context
        reading.isMeasuring = true
        reading.environment.rendersForRegistrationsOnly = false
        if reading.availableWidth <= 0 { reading.availableWidth = max(80, context.environment.terminalWidth) }
        if reading.availableHeight <= 0 { reading.availableHeight = max(24, context.environment.overlayContentHeight) }
        reading.hasExplicitWidth = false
        reading.hasExplicitHeight = false
        return {
            MainActor.assumeIsolated {
                TUIView.renderToBuffer(label, context: reading).lines.map(\.stripped)
                    .joined(separator: " ").trimmingCharacters(in: .whitespaces)
            }
        }
    }

    /// Registers `action` for `shortcut` with `context`'s shortcut registry,
    /// reporting whether there was one.
    ///
    /// It looks the registry up in `context` rather than taking one, so a replay
    /// registers into the registry of the frame that serves it — the registry is
    /// emptied before every walk (`KeyboardShortcutRegistry.beginRenderPass`),
    /// and a `.dimmed()` subtree or the page beneath a modal is handed a
    /// throwaway one.
    ///
    /// - Parameter repeats: Whether a held key's repeats run the action again
    ///   (``ButtonRepeatBehavior/enabled``); see
    ///   ``KeyboardShortcutRegistry/register(_:commandChord:repeats:action:)``,
    ///   which takes `commandChord` too.
    /// - Parameter standingInFor: The shortcut this one is the fallback of
    ///   (``KeyboardShortcutRegistry/register(_:commandChord:repeats:section:standingInFor:title:action:)``).
    /// - Parameter action: What it does, or `nil` for a hint, which only notes
    ///   the key.
    /// - Returns: `false` outside a running app, where there is no registry and
    ///   nothing was registered — so the caller declares nothing either.
    @MainActor
    @discardableResult
    static func register(
        _ shortcut: KeyboardShortcut, commandChord: KeyboardShortcut? = nil, repeats: Bool = true,
        standingInFor: KeyboardShortcut.Trigger? = nil, title: @escaping () -> String, action: (() -> Void)?,
        context: RenderContext
    ) -> Bool {
        guard let registry = context.environment.keyboardShortcutRegistry else { return false }
        let section = context.environment.shortcutSectionID
        if let action {
            registry.register(
                shortcut, commandChord: commandChord, repeats: repeats, section: section, standingInFor: standingInFor,
                title: title, action: action)
        } else {
            registry.noteHint(shortcut, title: title, section: section)
        }
        return true
    }

    /// Tells a value-memoizing ancestor what this registration was: whether it
    /// must decline to store the subtree, or may store it and make the
    /// registration again on every hit.
    ///
    /// The registry is rebuilt every pass, so a served subtree that did not
    /// register again would leave its button's key equivalent dead while the
    /// button is still on screen — which is why this declared a plain render
    /// side effect, and why no memo holding a shortcut-bearing `Button` could
    /// store at all. Registering again reproduces it exactly: the last
    /// registration on a trigger wins, and a replay happens where the subtree
    /// would have rendered, so the frame ends with the same action on the same
    /// trigger whether the subtree rendered or was served.
    ///
    /// **Except when the carrier was planted above the memo**, which is the one
    /// case that keeps declining. The modifier offers its shortcut to the first
    /// control that renders under it, and on a served frame no control renders
    /// under it at all: the offer would stand unclaimed while the replay
    /// registered anyway, so a sibling rendered after the memo could take a
    /// shortcut that belongs to the button inside it. The key cannot rule that
    /// out either — it is made of the view value BELOW the modifier, so a
    /// changed shortcut above it is invisible.
    ///
    /// Nesting is answered conservatively: the comparison is against the
    /// INNERMOST recording memo, so a carrier planted between two nested memos
    /// declines for both, rather than only for the inner one it sits above.
    @MainActor
    static func declare(
        _ shortcut: KeyboardShortcut, commandChord: KeyboardShortcut? = nil, repeats: Bool = true,
        standingInFor: KeyboardShortcut.Trigger? = nil, title: @escaping () -> String, action: (() -> Void)?,
        carrier: KeyboardShortcutAssignment, context: RenderContext
    ) {
        let tracker = context.environment.volatileReadTracker
        guard carrier.isPlanted(insideMemoAtDepth: context.effectRecordingDepth) else {
            tracker?.recordRenderSideEffect()
            return
        }
        tracker?.recordReplayableEffect()
        guard let journal = context.recordingEffectJournal else { return }
        // Built only while a memo records, so the live path allocates no second
        // closure. The RESOLVED shortcut is captured, not the declared one: the
        // stand-in for `.command` comes from the environment where the button
        // rendered, and a change to it clears the entry the ordinary way.
        journal.append(
            EffectJournal.Entry(
                kind: kind, channelToken: context.environment.keyChannelToken
            ) { replay in
                register(
                    shortcut, commandChord: commandChord, repeats: repeats, standingInFor: standingInFor, title: title,
                    action: action, context: replay)
            })
    }
}

// MARK: - Seeing Through the Wrapper (the READ direction)

/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it.
@MainActor extension KeyboardShortcutModifier: SingleContentWrapper {
    var wrappedContent: Content { content }

    /// Its content's context: the shortcut it plants (``SingleContentWrapper/wrappedContentContext(_:)``).
    func wrappedContentContext(_ context: RenderContext) -> RenderContext? { planting(into: context) }
}

/// A shortcut written on multi-view content —
/// `HStack { Group { Button("A") { … }; Button("B") { … } }.keyboardShortcut("k") }`
/// — leaves the members side by side, and is still the one shortcut: every
/// copy plants the same claim box (``KeyboardShortcutAssignment``), so the
/// first control among all the members claims it, as the first control in the
/// content drawn whole does.
@MainActor extension KeyboardShortcutModifier: ContentRewrapping {
    func rewrapping<V: View>(_ view: V) -> any View {
        KeyboardShortcutModifier<V>(content: view, assignment: assignment, isFallback: isFallback)
    }
}

/// Body deliberately empty: ``ContentRewrapping`` has the whole implementation.
@MainActor extension KeyboardShortcutModifier: ChildViewProvider where Content: ChildViewProvider {}
/// Body deliberately empty: ``ContentRewrapping`` has the whole implementation.
@MainActor extension KeyboardShortcutModifier: GridRowProviding where Content: GridRowProviding {}

// Measured: `Tools/SwiftUIProbes/Form rows`.
/// A shortcut written on a form's button — `Button("Save") { … }
/// .keyboardShortcut(.defaultAction)` — goes around the row the form lays out,
/// which keeps its place, as SwiftUI's form keeps it (measured).
@MainActor extension KeyboardShortcutModifier: FormRowRewrapping {
    func rewrappingFormRow<V: View>(_ row: V) -> any View {
        KeyboardShortcutModifier<V>(content: row, assignment: assignment, isFallback: isFallback)
    }
}

// MARK: - Read by a View That Draws the Control Itself

/// A wrapper that binds a keyboard shortcut to the control inside it, read by
/// a view that takes the control out from under its modifiers to draw it
/// itself — an alert, whose actions are drawn as the alert's buttons — and
/// puts the shortcut back on it there.
@MainActor
package protocol KeyboardShortcutBinding {
    /// The shortcut bound: `nil` for `.keyboardShortcut(nil)`, which leaves a
    /// shortcut written further out in force, for a hint, which binds
    /// nothing (``View/keyboardShortcutHint(_:)``), and for a fallback.
    var boundShortcut: KeyboardShortcut? { get }

    /// The fallback bound (``View/keyboardShortcutFallback(_:)-(KeyboardShortcut?)``):
    /// `nil` for `.keyboardShortcutFallback(nil)`, and for a shortcut.
    var boundFallback: KeyboardShortcut? { get }

    /// The hint stated (``View/keyboardShortcutHint(_:)``): `nil` for a bound
    /// shortcut or a fallback.
    var hintedShortcut: KeyboardShortcut? { get }
}

@MainActor extension KeyboardShortcutModifier: KeyboardShortcutBinding {
    package var boundShortcut: KeyboardShortcut? {
        guard let assignment, assignment.registers, !isFallback else { return nil }
        return assignment.shortcut
    }

    package var boundFallback: KeyboardShortcut? {
        guard let assignment, isFallback else { return nil }
        return assignment.shortcut
    }

    package var hintedShortcut: KeyboardShortcut? {
        guard let assignment, !assignment.registers, !isFallback else { return nil }
        return assignment.shortcut
    }
}

/// A keyboard shortcut or display-only shortcut hint read from a picker option's
/// `Subview` (``Subview/optionKeyboardShortcut``).
package struct SubviewKeyboardShortcut {
    package let shortcut: KeyboardShortcut
    package let registers: Bool

    package init(shortcut: KeyboardShortcut, registers: Bool) {
        self.shortcut = shortcut
        self.registers = registers
    }
}

extension Subview {
    /// The keyboard shortcut or display-only shortcut hint written on this
    /// member (`.keyboardShortcut(_:)` or `.keyboardShortcutHint(_:)`), read
    /// through any `SingleContentWrapper` modifiers such as `.tag(_:)`.
    @MainActor package var optionKeyboardShortcut: SubviewKeyboardShortcut? {
        var current = memberView
        while type(of: current) == AnyView.self, let erased = current as? AnyView { current = erased.erasedView }
        if !Self.mayCarryKeyboardShortcut(type(of: current)) {
            guard let memo = current as? any _ValueMemoWrapping, Self.mayCarryKeyboardShortcut(memo.memoizedContentType)
            else { return nil }
            current = memo.memoizedContent
        }
        var found: SubviewKeyboardShortcut?
        while true {
            if let binding = current as? any KeyboardShortcutBinding {
                if let bound = binding.boundShortcut {
                    found = SubviewKeyboardShortcut(shortcut: bound, registers: true)
                } else if let hinted = binding.hintedShortcut {
                    found = SubviewKeyboardShortcut(shortcut: hinted, registers: false)
                }
            }
            guard let wrapper = current as? any SingleContentWrapper else { return found }
            current = wrapper.wrappedContent
        }
    }
}

extension Subview {
    @MainActor
    private static func mayCarryKeyboardShortcut(_ type: any View.Type) -> Bool {
        var current = type
        while true {
            if current is any KeyboardShortcutBinding.Type { return true }
            guard let wrapper = current as? any SingleContentWrapper.Type else { return false }
            current = wrappedShortcutContentType(of: wrapper)
        }
    }

    @MainActor
    private static func wrappedShortcutContentType<Wrapper: SingleContentWrapper>(of _: Wrapper.Type) -> any View.Type {
        Wrapper.WrappedContent.self
    }
}

// MARK: - Removal Transitions

/// Draws its content unchanged, at its own identity, so a removal transition
/// written inside it plays — see `DrawsContentUnchanged`.
@MainActor extension KeyboardShortcutModifier: DrawsContentUnchanged {}
