//  🖥️ TUI — A Terminal UI framework for Swift
//  ButtonRepeatBehavior.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Repeat behaviour

/// Whether holding a button down performs its action again and again.
///
/// A button can be held three ways, as in SwiftUI: the mouse, its keyboard
/// shortcut, and Return or Space while it has the focus. Under ``enabled``
/// each repeats the action; under ``automatic`` and ``disabled`` each acts
/// once.
///
/// **The keyboard half needs the terminal to report repeats.** A terminal in
/// its legacy key encodings resends a held key at its own autorepeat rate and
/// reports no release, and each copy is indistinguishable from a fresh press —
/// so there a held Return, Space or shortcut acts again with every copy,
/// whatever the behaviour. Where the terminal speaks the kitty keyboard
/// protocol, which TUI turns on wherever the terminal answers its query, a
/// repeat is reported as one, and the behaviour holds: ``enabled`` acts on the
/// press and on each repeat, at the terminal's own key-repeat rate; the other
/// two act on the press alone. ``EnvironmentValues/terminalCapabilities``'
/// ``TerminalCapabilities/Feature/keyRepeats`` says which is the case. The mouse half
/// works on every terminal that reports clicks.
public struct ButtonRepeatBehavior: Hashable, Sendable {
    private enum Kind: Hashable, Sendable { case automatic, enabled, disabled }
    private let kind: Kind

    /// The automatic repeat behaviour: a button acts once — on the mouse's
    /// release, and on a key's press.
    public static let automatic = Self(kind: .automatic)

    /// Repeat is enabled: holding the mouse button on a button performs its
    /// action at once, then at the auto-repeat cadence until the release; a
    /// held key performs it on the press and on each of the key's repeats.
    public static let enabled = Self(kind: .enabled)

    /// Repeat is disabled: a button acts once however long it is held —
    /// by the keyboard, only where the terminal reports repeats (see the
    /// type's discussion).
    public static let disabled = Self(kind: .disabled)
}

extension EnvironmentValues {
    private struct ButtonRepeatBehaviorKey: EnvironmentKey {
        static let defaultValue = ButtonRepeatBehavior.automatic
    }

    /// Whether buttons in this environment repeatedly trigger their actions on
    /// prolonged interactions — set with ``View/buttonRepeatBehavior(_:)``.
    public internal(set) var buttonRepeatBehavior: ButtonRepeatBehavior {
        get { self[ButtonRepeatBehaviorKey.self] }
        set { self[ButtonRepeatBehaviorKey.self] = newValue }
    }
}

extension View {
    /// Chooses whether a button in this view acts again and again while it is
    /// held down, or only once.
    ///
    /// ```swift
    /// Button("+") { count += 1 }
    ///     .buttonRepeatBehavior(.enabled)
    /// ```
    ///
    /// With `.enabled`, pressing and holding the mouse on the button performs
    /// its action at once and then at the auto-repeat cadence until the
    /// release, as a ``Stepper``'s arrows do, and holding Return, Space or
    /// the button's keyboard shortcut performs it on the press and on each
    /// repeat of the key. Otherwise each acts once.
    ///
    /// The keyboard half needs a terminal that reports a held key's repeats as
    /// repeats: one speaking the kitty keyboard protocol
    /// (``TerminalCapabilities/Feature/keyRepeats``). A terminal in its legacy
    /// encodings sends each repeat as another press, so there a held key acts
    /// again and again under every behaviour, `.disabled` included.
    ///
    /// - Parameter behavior: The repeat behaviour.
    /// - Returns: A view whose buttons repeat, or do not, as `behavior` says.
    nonisolated public func buttonRepeatBehavior(_ behavior: ButtonRepeatBehavior) -> some View {
        environment(\.buttonRepeatBehavior, behavior)
    }
}
