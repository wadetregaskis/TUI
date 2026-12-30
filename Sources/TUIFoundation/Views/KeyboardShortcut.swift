//  🖥️ TUI — A Terminal UI framework for Swift
//  KeyboardShortcut.swift
//
//  Created by Wade Tregaskis
//  License: MIT

// MARK: - KeyboardShortcut

/// A key a ``KeyboardShortcut`` is triggered by, mirroring SwiftUI's
/// `KeyEquivalent`.
///
/// Case matters, as it does in SwiftUI: `KeyEquivalent("A")` is not
/// `KeyEquivalent("a")`. A terminal sends a shifted printable as the shifted
/// *character* with no modifier bits (see `KeyEvent.parse`), so the case is all
/// there is of the Shift, and a ``KeyboardShortcut`` reads an uppercase key as
/// the Shift chord of its lowercase one — SwiftUI's reading of an uppercase
/// literal.
public struct KeyEquivalent: Hashable, Sendable, ExpressibleByExtendedGraphemeClusterLiteral {
    /// The character this equivalent stands for, as written.
    public var character: Character

    public init(_ character: Character) {
        self.character = character
    }

    /// A key literal is a single character, as in SwiftUI.
    public typealias ExtendedGraphemeClusterLiteralType = Character
    /// A key literal is a single character, as in SwiftUI.
    public typealias UnicodeScalarLiteralType = Character

    public init(extendedGraphemeClusterLiteral value: Character) {
        self.init(value)
    }

    /// The space bar.
    public static let space = Self(" ")

    // The non-printable keys, spelled the way SwiftUI spells them — same names,
    // same scalars. The arrows and navigation keys are AppKit's private-use
    // function-key block (`NSUpArrowFunctionKey` = U+F700 and its neighbours),
    // which is what SwiftUI's own `KeyEquivalent` uses; the rest are their
    // control characters. A terminal sends these as escape sequences rather
    // than as these scalars, so ``KeyboardShortcut/trigger(for:)`` maps a parsed
    // ``Key`` onto them — nothing ever types one of these characters directly.
    /// The up arrow.
    public static let upArrow = Self("\u{F700}")
    /// The down arrow.
    public static let downArrow = Self("\u{F701}")
    /// The left arrow.
    public static let leftArrow = Self("\u{F702}")
    /// The right arrow.
    public static let rightArrow = Self("\u{F703}")
    /// Page Up.
    public static let pageUp = Self("\u{F72C}")
    /// Page Down.
    public static let pageDown = Self("\u{F72D}")
    /// Home.
    public static let home = Self("\u{F729}")
    /// End.
    public static let end = Self("\u{F72B}")
    // AppKit's `NSInsertFunctionKey` and `NSBeginFunctionKey`, for which SwiftUI has no names.
    /// Insert, on a PC keyboard, and the numeric keypad's 0 with Num Lock off.
    ///
    /// TUI's own name for a key SwiftUI has none for. A press from the keypad
    /// has ``EventModifiers/numericPad`` among its modifiers, where the terminal
    /// reports that.
    public static let insert = Self("\u{F727}")
    /// The numeric keypad's 5 with Num Lock off, the key in the middle of its
    /// arrows.
    ///
    /// TUI's own name for a key SwiftUI has none for. Not every terminal sends
    /// anything for it.
    public static let begin = Self("\u{F72A}")
    /// Forward delete.
    public static let deleteForward = Self("\u{F728}")
    /// Backspace / delete-backwards.
    public static let delete = Self("\u{7F}")
    /// Return.
    public static let `return` = Self("\u{D}")
    /// Escape.
    public static let escape = Self("\u{1B}")
    /// Tab.
    public static let tab = Self("\u{9}")

    // REPLAY-EFFECTS (2026-11-29): an ASCII key folded by its code.
    /// This key in lower case, and whether that took a Shift away: what a
    /// shortcut matches on, since a terminal says Shift only by the case of the
    /// character it sends.
    ///
    /// An ASCII key is folded by its code: its case is A to Z, as
    /// `Character.isUppercase` says of it, without asking the Unicode tables,
    /// which also asked the OS version (availability checks) on every call. That was most of each shortcut's registration, made again on
    /// every frame a memo serves it: 0.8% of the main thread of `kitchensink`,
    /// whose split view registers its two sidebar chords every frame.
    var foldingCase: (key: Self, shifted: Bool) {
        if let ascii = character.asciiValue {
            guard ascii >= 0x41, ascii <= 0x5A else { return (self, false) }
            return (Self(Character(Unicode.Scalar(ascii | 0x20))), true)
        }
        guard character.isUppercase else { return (self, false) }
        return (Self(Character(character.lowercased())), true)
    }
}

// Which ⌘ chords each terminal keeps: `Documentation/Terminals/Terminal
// compatibility survey.md`.
/// The modifier keys a shortcut requires.
///
/// TUI-specific reality: a terminal reports Control, Option/Alt and Shift.
/// Command is reported only where the terminal speaks the kitty keyboard
/// protocol, and only on a chord the terminal does not keep for itself, which
/// differs from terminal to terminal. Caps Lock and the numeric pad are
/// reported only under that protocol too
/// (``EnvironmentValues/terminalCapabilities``). So a shortcut declared with
/// ``command`` fires on the key that stands in for ⌘ here
/// (``View/commandKey(_:)``, Control by default), and on a real ⌘ only where
/// the app asks for that (``View/keyboardShortcutsMatchCommand(_:)``).
///
/// The raw values are SwiftUI's, so a set stored as its `rawValue` reads back
/// the same under either framework.
public struct EventModifiers: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    /// The Caps Lock key.
    ///
    /// In a ``KeyPress``'s modifiers while Caps Lock is on, where the terminal
    /// speaks the kitty keyboard protocol
    /// (``TerminalCapabilities/Feature/capsLock``); and seen by
    /// ``View/onModifierKeysChanged(mask:initial:_:)`` when it is toggled
    /// there. In a terminal's legacy encodings it is never reported: a letter
    /// typed under Caps Lock arrives as the uppercase character, which is to
    /// say as Shift and that letter. A keyboard shortcut ignores it, as
    /// AppKit's key equivalents do, and one that requires it can never fire.
    public static let capsLock = Self(rawValue: 1 << 0)
    /// The Shift key.
    public static let shift = Self(rawValue: 1 << 1)
    /// The Control key.
    ///
    /// By default a shortcut declared with ``command`` also responds to Control
    /// unless the app changes ``View/commandKey(_:)`` or asks for a real ⌘ via
    /// ``View/keyboardShortcutsMatchCommand(_:)``.
    public static let control = Self(rawValue: 1 << 2)
    /// The Option (Alt) key.
    public static let option = Self(rawValue: 1 << 3)
    /// The Command key (⌘).
    ///
    /// Reported only where the terminal speaks the kitty keyboard protocol:
    /// in a ``KeyPress``'s modifiers on a ⌘ chord the terminal lets through,
    /// and, held on its own, to ``View/onModifierKeysChanged(mask:initial:_:)``.
    /// A legacy encoding never sends a ⌘ chord. See the type documentation for
    /// what a shortcut declared with it fires on.
    public static let command = Self(rawValue: 1 << 4)
    /// Any key on the numeric keypad.
    ///
    /// In a ``KeyPress``'s modifiers for a keypad key, where the terminal
    /// speaks the kitty keyboard protocol
    /// (``TerminalCapabilities/Feature/numericPad``). Not set on the arrow keys,
    /// which macOS also counts as the numeric pad. In a terminal's legacy
    /// encodings a keypad digit arrives as the digit, so it is never
    /// reported. A keyboard shortcut ignores it, and one that requires it can
    /// never fire.
    public static let numericPad = Self(rawValue: 1 << 5)
    /// All six modifier flags combined: ``capsLock``, ``shift``, ``control``, ``option``, ``command``, and ``numericPad``.
    public static let all: Self = [.capsLock, .shift, .control, .option, .command, .numericPad]

    /// The modifiers a terminal actually reports on `event`: Control, Option
    /// and Shift, and Command, Caps Lock and the numeric pad where it speaks
    /// the kitty keyboard protocol.
    init(_ event: KeyEvent) {
        var result: Self = []
        if event.ctrl { result.insert(.control) }
        if event.alt { result.insert(.option) }
        if event.shift { result.insert(.shift) }
        if event.command { result.insert(.command) }
        if event.capsLock { result.insert(.capsLock) }
        if event.numericPad { result.insert(.numericPad) }
        self = result
    }

    /// The modifiers held on a key that are chords rather than states: a
    /// keyboard shortcut matches on these alone, as AppKit's key equivalents
    /// ignore Caps Lock and the keypad.
    var chordModifiers: Self {
        subtracting([.capsLock, .numericPad])
    }
}

/// A keyboard shortcut a control can adopt, mirroring SwiftUI's
/// `KeyboardShortcut`: either a key equivalent (``init(_:modifiers:)``) or one
/// of the two semantic roles.
///
/// Attach with ``View/keyboardShortcut(_:)-(KeyboardShortcut)``:
///
/// ```swift
/// Dialog("Sign in") {
///     TextField("User", text: $user)
///     SecureField("Password", text: $pass)
/// } footer: {
///     Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
///     Button("Sign in") { signIn() }.keyboardShortcut(.defaultAction)
/// }
/// ```
///
/// ``defaultAction`` makes its button the *default button*: Return/Enter
/// activates it whenever the focused control doesn't handle the key itself.
/// A multi-line ``TextEditor`` (Return inserts a newline), a list with a row
/// activation, or a focused `Button` all keep their Return — the default
/// fires only when the key falls through, macOS responder-chain style. A
/// ``TextField`` *without* an `onSubmit` handler lets Return fall through, so
/// pressing Return in a dialog's field triggers the default button.
///
/// > Note: A terminal never reports the Command key, so SwiftUI's default
/// > `modifiers: .command` is remapped at registration to whatever
/// > ``EnvironmentValues/commandKey`` says stands in for it here — see
/// > ``CommandKeyBinding``. Under the default, Control, ⌘F is Ctrl-F, which is
/// > also a text control's Emacs chord for forward a character. The shortcut
/// > wins such a chord from a focused text control; see <doc:KeyboardShortcuts>.
///
/// Shortcuts sort the same way wherever they are listed: the semantic roles
/// first, then chords by key and then by modifiers, so a letter's plain,
/// Control and Option forms stay together.
public struct KeyboardShortcut: Hashable, Sendable {
    /// What activates this shortcut.
    ///
    /// `@usableFromInline` for the `@inlinable`
    /// ``ShortcutTable/triggerTable(commandKey:onClash:)``, whose keys these are.
    @usableFromInline
    package enum Trigger: Hashable, Sendable {
        case defaultAction
        case cancelAction
        case key(KeyEquivalent, EventModifiers)
    }

    /// The key the user presses, with ``modifiers``, to activate the shortcut —
    /// as written: `"A"` stays `"A"`, which the shortcut reads as Shift-A.
    public var key: KeyEquivalent

    /// The modifier keys held with ``key``, as written. A `.command` here is the
    /// Command that SwiftUI source names; what stands in for it in a terminal is
    /// decided where the shortcut registers (see ``CommandKeyBinding``).
    public var modifiers: EventModifiers

    /// How the shortcut takes part in keyboard localisation. Recorded and
    /// compared; it changes nothing a terminal does — see ``Localization``.
    public var localization: Localization

    /// What activates this shortcut: ``key`` and ``modifiers`` in the one
    /// spelling an incoming event is matched against.
    ///
    /// `@usableFromInline` for the `@inlinable`
    /// ``ShortcutTable/triggerTable(commandKey:onClash:)``, which calls it; not
    /// `@inlinable` itself, as it calls the private `normalised(_:_:)`.
    @usableFromInline
    package var trigger: Trigger { Self.normalised(key, modifiers) }

    /// The default button: Return/Enter activates it when the focused control
    /// lets the key fall through. As in SwiftUI, it is Return with no
    /// modifiers, and equal to `KeyboardShortcut(.return, modifiers: [])`.
    public static let defaultAction = Self(.return, modifiers: [])

    /// The cancel button: Escape activates it when nothing closer to the user
    /// (an open drop-down, an app-level back binding) consumes the key first.
    /// Escape with no modifiers.
    public static let cancelAction = Self(.escape, modifiers: [])

    /// A key equivalent, à la SwiftUI's `KeyboardShortcut(_:modifiers:)`.
    ///
    /// The default is SwiftUI's `.command`, which a terminal never reports —
    /// so a TUI shortcut is almost always written with `modifiers: []`, a bare
    /// key. That is the form a terminal menu wants anyway: "press 1 for the
    /// first item".
    public init(_ key: KeyEquivalent, modifiers: EventModifiers = .command) {
        self.init(key, modifiers: modifiers, localization: .automatic)
    }

    /// A key equivalent with a localisation strategy, à la SwiftUI's
    /// `KeyboardShortcut(_:modifiers:localization:)`.
    ///
    /// - Parameters:
    ///   - key: The key, as for ``init(_:modifiers:)``.
    ///   - modifiers: The modifiers, as for ``init(_:modifiers:)``.
    ///   - localization: How the shortcut takes part in keyboard localisation;
    ///     see ``Localization`` for what that means in a terminal.
    public init(_ key: KeyEquivalent, modifiers: EventModifiers = .command, localization: Localization) {
        self.key = key
        self.modifiers = modifiers
        self.localization = localization
    }

    /// What a key and modifiers trigger, in the one spelling an incoming event
    /// is matched against.
    ///
    /// - An uppercase key IS the Shift chord of its lowercase one (see
    ///   ``KeyEquivalent``): `("A", [])` and `("a", [.shift])` are one trigger.
    /// - The spelled-out forms of the two semantic roles ARE those roles —
    ///   SwiftUI defines `.defaultAction` as unmodified Return and
    ///   `.cancelAction` as unmodified Escape. An incoming bare Return/Escape
    ///   event resolves to the role before the key table
    ///   (see ``trigger(for:)``), so an un-normalised `.key(.return, [])`
    ///   could never fire: registered, listed, and permanently dead.
    private static func normalised(_ key: KeyEquivalent, _ modifiers: EventModifiers) -> Trigger {
        let (key, shifted) = key.foldingCase
        let modifiers = shifted ? modifiers.union(.shift) : modifiers
        guard modifiers.isEmpty else { return .key(key, modifiers) }
        if key == .return { return .defaultAction }
        if key == .escape { return .cancelAction }
        return .key(key, modifiers)
    }

    /// This shortcut with ``EventModifiers/command`` replaced per `binding`,
    /// ready to register. Non-command shortcuts pass through untouched.
    ///
    /// `@usableFromInline` for the `@inlinable`
    /// ``ShortcutTable/triggerTable(commandKey:onClash:)``, which calls it.
    @usableFromInline
    package func resolved(commandKey binding: CommandKeyBinding) -> Self? {
        guard modifiers.contains(.command) else { return self }
        var resolved = self
        resolved.modifiers.remove(.command)
        switch binding {
        case .unavailable: return nil
        case .control: resolved.modifiers.insert(.control)
        case .option: resolved.modifiers.insert(.option)
        // A `.bare` stand-in can strip ⌘⏎ / ⌘⎋ down to the semantic roles' own
        // keys, which `trigger` then reads as those roles.
        case .bare: break
        }
        return resolved
    }

    // Owner's ruling B63-CTRLJ: Ctrl-J's LF is read as Ctrl-J.
    // Owner's rule of 2026-10-06: a ⌃\ nothing takes still quits. The terminals'
    // 0x1C chords are the owner's readings of 2026-10-06.
    /// Whether every terminal can deliver this shortcut.
    ///
    /// `false` for a shortcut that needs a modifier a shortcut can never match
    /// on — ``EventModifiers/command`` (until `resolved(commandKey:)` replaces
    /// it), which no terminal reports with a key, and
    /// ``EventModifiers/capsLock`` and ``EventModifiers/numericPad``, which
    /// shortcuts ignore wherever they are reported.
    ///
    /// `false` too for the Control combinations the C0 range spends on other keys:
    /// Ctrl-H is Backspace, Ctrl-I is Tab, Ctrl-M is Return, Ctrl-[ is
    /// Escape — `KeyEvent.parse` matches those *before* the Ctrl-letter range,
    /// so in a terminal's legacy encodings they never arrive as a modified
    /// letter. Ctrl-J does: its byte is LF, which Return never sends in raw
    /// mode, so TUI reads it as the chord. Where the terminal speaks the kitty keyboard
    /// protocol they do arrive, and such a shortcut fires
    /// (``TerminalCapabilities/Feature/disambiguatedKeys``); this answers for every
    /// terminal, so it stays `false`. Consult it
    /// after `resolved(commandKey:)` — that is where a ⌘ shortcut becomes a
    /// Control one and can collide.
    ///
    /// Ctrl-C and Ctrl-Z are deliverable. A cooked terminal turns them into
    /// SIGINT and SIGTSTP, but TUI's raw mode turns both off as signal
    /// characters, so they arrive as keys like any other Control letter.
    /// Ctrl-Z is the app's undo by default (``UndoCommand/defaultShortcuts``),
    /// and a shortcut of the app's on it comes before that; layer 4 re-raises
    /// Ctrl-Z as SIGTSTP only when nothing before it claimed the key and the
    /// app's undo keys leave it out.
    ///
    /// `Ctrl-\` (`⌃\`) is deliverable, though it is the user's quit key, the
    /// one signal character raw mode leaves live, which the terminal driver
    /// turns into SIGQUIT before the app reads it — what lets it quit an app
    /// that has hung. While the app registers a shortcut on it (or a key
    /// handler declared for it) the driver's quit is masked, so the key
    /// arrives and fires; a ⌃\ nothing takes still quits, by the signal
    /// the driver would have raised. Under the kitty keyboard protocol it
    /// arrives as a report, with the same result.
    /// The price: while the app binds it, a hung app does not quit by ⌃\\.
    ///
    /// Not so the chords some terminals send its byte, 0x1C, for: Ctrl-4 and
    /// Ctrl-| (Ctrl-Shift-\\). iTerm2 and Warp send it for both, Ghostty for
    /// Ctrl-4 and Apple Terminal for Ctrl-Shift-\\ (Apple Terminal sends nothing
    /// at all for Ctrl-4), and xterm,
    /// VTE (GNOME Terminal and its kin), Konsole and the Linux console for
    /// both by their tables of the legacy encoding (not measured). There
    /// nothing in the byte says which key sent it, as nothing tells Ctrl-H
    /// from Backspace. TUI reads it as ⌃\\,
    /// and offers it as Ctrl-4, Ctrl-| and Ctrl-Shift-\ in turn, to the
    /// bindings declared for them, where no binding takes ⌃\\, so a ⌘4
    /// shortcut under `.commandKey(.control)`
    /// DOES fire on those terminals — unless the app binds ⌃\ too, which then
    /// wins. Under the kitty keyboard protocol, and on a terminal measured to
    /// send the chord apart (Ghostty's Ctrl-Shift-\\), it arrives as itself
    /// and fires.
    /// Since that holds only some of the time, these answer `false`.
    ///
    /// Nor is any other Control chord a legacy encoding has no byte of its
    /// own for. Its Control chords are the C0 bytes, one for each letter and
    /// for `\`, minus (0x1F, `^_`) and a few more TUI does not read, and a C0
    /// byte has no case: Ctrl-Shift-S arrives as Ctrl-S, and fires a ⌃S
    /// binding instead. A digit or other punctuation held with Control
    /// arrives as the plain character (xterm's Ctrl-1), as another key
    /// (its Ctrl-3 is Escape, its Ctrl-/ is Ctrl-minus's 0x1F) or as nothing
    /// (Ctrl-comma; xterm's tables and the survey's "The settings panel's
    /// keys", not measured key by key). Return, Tab, Escape, Backspace and
    /// space are C0 bytes themselves, which drop Control and Shift, but for
    /// Shift-Tab's own sequence. And Shift held on a character that is not a
    /// letter is lost: Shift-1 types `!`, which is the key a terminal sends.
    /// Under the kitty keyboard protocol most of these arrive as themselves
    /// (``TerminalCapabilities/Feature/disambiguatedKeys``), but not on every
    /// terminal, so they answer `false`. The keys a terminal sends as an
    /// escape sequence — the arrows, the paging keys, the function keys —
    /// answer `true` with any of the modifiers a terminal reports.
    public var isDeliverableInTerminal: Bool {
        guard case .key(let key, let modifiers) = trigger else { return true }
        guard modifiers.isDisjoint(with: Self.unreportedModifiers) else { return false }
        let (folded, upperCase) = key.foldingCase
        let character = folded.character
        let shifted = modifiers.contains(.shift) || upperCase
        if Self.controlByteKeys.contains(character) {
            if modifiers.contains(.control) { return false }
            return !shifted || character == KeyEquivalent.tab.character
        }
        // An escape-sequence key: the private-use scalars AppKit names them by.
        if let scalar = character.unicodeScalars.first, (0xF700...0xF8FF).contains(scalar.value) { return true }
        if shifted, !character.isLetter { return false }
        guard modifiers.contains(.control) else { return true }
        return !shifted && Self.controlChordKeys.contains(character)
    }

    /// The keys a legacy encoding sends as a C0 byte of their own — Return,
    /// Tab, Escape, Backspace (DEL, or BS) and space — which no modifier but
    /// Option survives, and Shift only on Tab, whose Shift-Tab is a sequence.
    private static let controlByteKeys: Set<Character> = [
        KeyEquivalent.return.character, KeyEquivalent.tab.character, KeyEquivalent.escape.character,
        KeyEquivalent.delete.character, KeyEquivalent.space.character,
    ]

    // Owner's ruling B63-CTRLJ: Ctrl-J's LF is read as Ctrl-J.
    /// The keys whose Control chord a legacy encoding sends as a byte TUI
    /// reads as that chord: the letters but H, I and M (Backspace, Tab and
    /// Return; Ctrl-J's LF is read as Ctrl-J), `\`
    /// (0x1C) and minus (0x1F). Not `[`, which is Escape, nor `4` and `|`,
    /// which some terminals send as ⌃\\'s 0x1C.
    private static let controlChordKeys = Set("abcdefgjklnopqrstuvwxyz\\-")

    /// The modifiers a shortcut that needs one cannot fire on everywhere: ⌘,
    /// which only the kitty keyboard protocol reports with a key, and only
    /// where the terminal lets the chord through, and the two states
    /// shortcuts ignore.
    private static let unreportedModifiers: EventModifiers = [.command, .capsLock, .numericPad]

    /// The trigger `event` would fire, or `nil` for a key no shortcut can name.
    ///
    /// The one place a `KeyEvent` becomes a shortcut key, because the Shift rule
    /// is easy to get wrong and expensive to get wrong twice: Shift comes from
    /// the CASE, not from `event.shift`. A terminal sends a shifted printable as
    /// the shifted character with no modifier bits, so trusting the flag would
    /// make `("a", [.shift])` permanently dead and let `("a", [])` fire for "A".
    package static func trigger(for event: KeyEvent) -> Trigger? {
        let modifiers = EventModifiers(event).chordModifiers
        switch event.key {
        // A BARE Return or Escape is the semantic role — the default button,
        // the cancel button. Held with a modifier it is an ordinary key
        // equivalent, so `⌥⏎` can be bound without disturbing either role.
        case .enter where modifiers.isEmpty:
            return .defaultAction
        case .escape where modifiers.isEmpty:
            return .cancelAction
        case .character(let character):
            let (key, shifted) = KeyEquivalent(character).foldingCase
            var modifiers = modifiers
            modifiers.remove(.shift)
            if shifted { modifiers.insert(.shift) }
            return .key(key, modifiers)
        default:
            // The non-printable keys, via the table below. Pasted text is not
            // a key, and maps to nothing.
            return equivalents[event.key].map { .key($0, modifiers) }
        }
    }

    /// A parsed ``Key`` as the ``KeyEquivalent`` that stands for it. A terminal
    /// sends these as escape sequences, never as the scalars themselves, so this
    /// is the only way one is ever produced. Read backwards, it is how a
    /// shortcut's key is named (`Key.init(_:)`).
    ///
    /// F1 to F20 stand as AppKit's function-key block (`NSF1FunctionKey` is
    /// U+F704), which is how SwiftUI source names them, having no constants
    /// for them: `KeyEquivalent("\u{F704}")` is F1.
    static let equivalents: [Key: KeyEquivalent] = {
        var table: [Key: KeyEquivalent] = [
            .enter: .return, .escape: .escape, .tab: .tab, .space: .space,
            .up: .upArrow, .down: .downArrow, .left: .leftArrow, .right: .rightArrow,
            .pageUp: .pageUp, .pageDown: .pageDown, .home: .home, .end: .end,
            .backspace: .delete, .delete: .deleteForward, .insert: .insert, .begin: .begin,
        ]
        let functionKeys: [Key] = [
            .f1, .f2, .f3, .f4, .f5, .f6, .f7, .f8, .f9, .f10,
            .f11, .f12, .f13, .f14, .f15, .f16, .f17, .f18, .f19, .f20,
        ]
        for (offset, functionKey) in functionKeys.enumerated() {
            if let scalar = Unicode.Scalar(UInt32(0xF704 + offset)) {
                table[functionKey] = KeyEquivalent(Character(scalar))
            }
        }
        return table
    }()

    /// The printable form of this shortcut — what a menu row prints in its
    /// shortcut column. The status bar writes its undo and redo hints this way
    /// too, but for a letter held with nothing but Shift, which it writes in
    /// the case the key types (`u`, `U` for Shift-U), as its own items are
    /// written.
    ///
    /// Drawn as a macOS menu draws a key equivalent: the modifiers in the order
    /// ⌃ ⌥ ⇧ ⌘, then the key, a letter in upper case — `⌃S`, `⌃⇧Z` (Control-
    /// Shift-Z), `⌥_`, `⌥↑`, `⇟`, `⌘?`. An upper-case key is its Shift chord, so
    /// `KeyboardShortcut("Z", modifiers: .control)` is `⌃⇧Z` too. See
    /// `KeySymbols` for every key's symbol and how they were measured.
    ///
    /// The semantic roles are their keys, as they are in SwiftUI, where
    /// ``defaultAction`` is unmodified Return and ``cancelAction`` unmodified
    /// Escape: `↩` and `⎋`, as a macOS menu draws an item whose key equivalent
    /// is Return or Escape, and as the shortcut overlay names them. So a menu
    /// item bound to a bare Return or Escape shows its key.
    ///
    /// Call it on a *resolved* shortcut (see `resolved(commandKey:)`), whose
    /// `.command` has been replaced by the key that stands in for it here: ⌘
    /// is drawn only where a shortcut still holds it.
    ///
    /// TUI-specific: SwiftUI has no printable form of a shortcut, AppKit
    /// drawing a menu item's key equivalent itself.
    public var displayString: String {
        KeySymbols.trigger(trigger)
    }
}

// MARK: - Command key

/// How ``EventModifiers/command`` is delivered in a terminal, which cannot
/// report the Command key itself.
///
/// The point is portability: the same `View` source should run under SwiftUI
/// and under TUI, and SwiftUI source says `⌘S`. Rather than making every
/// shared shortcut spell out a terminal-specific modifier, an app states once —
/// at its root — which key stands in for Command here.
///
/// ```swift
/// WindowGroup { RootView() }
///     .commandKey(.control)     // ⌘S is Ctrl-S in the terminal
/// ```
///
/// TUI-specific: SwiftUI has no equivalent, because on its platforms the
/// question does not arise.
public enum CommandKeyBinding: Sendable, Hashable {
    /// Control. The default, and the only modifier every terminal reports for
    /// letters — but it collides with the C0 range; see
    /// ``KeyboardShortcut/isDeliverableInTerminal``.
    case control

    // Which terminals send Option as Meta: `Documentation/Terminals/Terminal
    // compatibility survey.md`.
    /// Option / Alt. Reported as an ESC prefix or the high bit, and only when
    /// the terminal is configured for it (Apple Terminal composes accented
    /// characters instead unless "Use Option as Meta key" is on), so this is
    /// the less reliable choice.
    case option

    /// The bare key, no modifier. Closest to how a TUI usually binds commands,
    /// and the most collision-prone: `⌘Q` becomes plain "q".
    case bare

    /// `.command` shortcuts simply do not fire. Pick this to be certain
    /// nothing is silently rebound.
    case unavailable
}

extension EnvironmentValues {
    // Module split step A3: `@usableFromInline` for the `@inlinable` accessor.
    /// `@usableFromInline`, so internal rather than `private`, with its default: the
    /// `@inlinable` accessor reads it.
    @usableFromInline
    struct CommandKeyBindingKey: EnvironmentKey {
        @usableFromInline static let defaultValue = CommandKeyBinding.control
    }

    /// Which terminal modifier stands in for Command — see
    /// ``CommandKeyBinding``. Defaults to ``CommandKeyBinding/control``.
    @inlinable
    public var commandKey: CommandKeyBinding {
        get { self[CommandKeyBindingKey.self] }
        set { self[CommandKeyBindingKey.self] = newValue }
    }
}

extension View {
    /// Chooses which terminal modifier stands in for Command in this subtree,
    /// so SwiftUI source written with `⌘` shortcuts works unchanged.
    ///
    /// - Parameter binding: The stand-in; see ``CommandKeyBinding``.
    /// - Returns: A view whose `.command` shortcuts bind to `binding`.
    nonisolated public func commandKey(_ binding: CommandKeyBinding) -> some View {
        environment(\.commandKey, binding)
    }
}

// MARK: - A real Command key

extension EnvironmentValues {
    /// `@usableFromInline`, with its default, for the `@inlinable` accessor, as
    /// ``CommandKeyBindingKey`` is.
    @usableFromInline
    struct KeyboardShortcutsMatchCommandKey: EnvironmentKey {
        @usableFromInline static let defaultValue = false
    }

    /// Whether a shortcut written with ⌘ also fires on a real ⌘, where the
    /// terminal reports one — see ``View/keyboardShortcutsMatchCommand(_:)``.
    /// `false` by default.
    @inlinable
    public var keyboardShortcutsMatchCommand: Bool {
        get { self[KeyboardShortcutsMatchCommandKey.self] }
        set { self[KeyboardShortcutsMatchCommandKey.self] = newValue }
    }
}

extension View {
    // Owner's ruling B-D1K-1 (2026-10-23): a shortcut keeps to its stand-in by
    // default.
    /// Lets the shortcuts in this subtree that are written with ⌘ fire on a
    /// real ⌘ too, where the terminal reports one, as well as on the key that
    /// stands in for it (``commandKey(_:)``).
    ///
    /// A terminal reports ⌘ only under the kitty keyboard protocol, and only
    /// on a chord it does not keep for itself — kitty and Ghostty pass some ⌘
    /// chords on to the app; most terminals keep ⌘C, ⌘V and ⌘Q, and many
    /// keep more. So by default a shortcut keeps to its stand-in, Control
    /// unless the app chose another, and fires the same way on every terminal.
    /// With this on, `⌘S` fires on Control-S everywhere and on ⌘S where the
    /// terminal passes it; the stand-in is never switched off, so no shortcut
    /// becomes unreachable where a terminal keeps its ⌘ chord. Under ``CommandKeyBinding/unavailable``
    /// nothing fires, a real ⌘ included.
    ///
    /// Only the shortcuts of a `Button`, a `Toggle` and a scene
    /// (`.keyboardShortcut(_:)`). TUI's own bindings — undo and redo, the
    /// row keys, the copy, cut and paste commands, a split view's sidebar
    /// chords — keep to their stand-ins either way. `onKeyPress` sees a ⌘
    /// chord's `.command` either way too.
    ///
    /// ```swift
    /// WindowGroup { RootView() }
    ///     .keyboardShortcutsMatchCommand()   // ⌘S is ⌘S where the terminal sends it
    /// ```
    ///
    /// TUI-specific: SwiftUI has no equivalent, because on its platforms ⌘ is
    /// always reported.
    ///
    /// - Parameter matches: Whether a shortcut written with ⌘ fires on a real ⌘.
    /// - Returns: A view whose ⌘ shortcuts fire on a real ⌘ as well.
    nonisolated public func keyboardShortcutsMatchCommand(_ matches: Bool = true) -> some View {
        environment(\.keyboardShortcutsMatchCommand, matches)
    }
}

extension KeyboardShortcut {
    /// This shortcut as written, to register on its real-⌘ trigger beside the
    /// stand-in it resolves to: where it holds ⌘ and the environment asks for
    /// a real ⌘ to match (`matchesCommand`,
    /// ``EnvironmentValues/keyboardShortcutsMatchCommand``); `nil` otherwise.
    package func commandChord(matching matchesCommand: Bool) -> Self? {
        matchesCommand && modifiers.contains(.command) ? self : nil
    }
}

// MARK: - Localization

extension KeyboardShortcut {
    /// How a shortcut takes part in keyboard localisation — SwiftUI's
    /// `KeyboardShortcut.Localization`.
    ///
    /// On macOS, ``automatic`` remaps a shortcut whose character is hard to
    /// reach on the user's keyboard layout (`⌘[` becomes `⌘Ö` on a German one)
    /// and mirrors a directional one under a right-to-left layout;
    /// ``withoutMirroring`` remaps without mirroring, and ``custom`` does
    /// neither.
    ///
    /// A terminal does neither for any of them. It reports the CHARACTER a key
    /// typed, never the key's place on the keyboard, so a shortcut matches its
    /// character however the user's layout types it, and there is no layout to
    /// remap from; and TUI lays out left to right only (see
    /// ``EnvironmentValues/layoutDirection``), so nothing is mirrored. The value
    /// is recorded, compared and readable, and all three behave as ``custom``
    /// does.
    public struct Localization: Hashable, Sendable {
        /// The three strategies SwiftUI names.
        enum Style: Hashable, Sendable {
            case automatic, withoutMirroring, custom
        }

        let style: Style

        /// Remap to the layout's counterpart, and mirror under right-to-left.
        /// The default.
        public static let automatic = Self(style: .automatic)

        /// Remap, but do not mirror: for a shortcut whose direction is absolute,
        /// such as aligning text to the right.
        public static let withoutMirroring = Self(style: .withoutMirroring)

        /// Neither remap nor mirror: the app localises the shortcut itself.
        public static let custom = Self(style: .custom)
    }
}

// MARK: - View Extension

extension View {
    /// Assigns a keyboard shortcut to the wrapped control — a semantic role,
    /// ``KeyboardShortcut/defaultAction`` (Return/Enter) or
    /// ``KeyboardShortcut/cancelAction`` (Escape), or a key equivalent. Attach
    /// it directly to a single `Button`; see ``KeyboardShortcut`` for the
    /// fall-through rules.
    nonisolated public func keyboardShortcut(_ shortcut: KeyboardShortcut) -> some View {
        // Not `environment(\.assignedKeyboardShortcut, …)`: the carrier has to
        // know how deep in the value memos it was planted, and a subtree under
        // an uncomparable environment value can never be cached. See
        // `KeyboardShortcutModifier`.
        KeyboardShortcutModifier(content: self, assignment: KeyboardShortcutAssignment(shortcut))
    }

    /// Assigns a keyboard shortcut to the wrapped control, or — given `nil` —
    /// does nothing at all, as SwiftUI's does: a shortcut assigned further out
    /// still reaches the control.
    ///
    /// ```swift
    /// Button("Save") { save() }
    ///     .keyboardShortcut(isPrimary ? .defaultAction : nil)
    /// ```
    nonisolated public func keyboardShortcut(_ shortcut: KeyboardShortcut?) -> some View {
        KeyboardShortcutModifier(content: self, assignment: shortcut.map { KeyboardShortcutAssignment($0) })
    }

    /// Shows `shortcut` as the wrapped control's key — the key a menu row
    /// prints at its trailing edge — without binding it: for a menu item whose
    /// key something else binds, and which does what that key does.
    ///
    /// ```swift
    /// CommandMenu("Node") {
    ///     Button("Delete Node") { deleteNode() }
    ///         .keyboardShortcutHint(KeyboardShortcut("d", modifiers: .control))
    /// }
    /// ```
    ///
    /// The key stays whoever's binds it — here a table's `onKeyPress`, which
    /// hears ⌃D only while the table has the focus, so a focused text field
    /// in one of its rows keeps ⌃D for deleting a character, as an app-wide
    /// `.keyboardShortcut` would not let it. The menu bar's standard items
    /// are such too: Undo's key is the scene's undo key, Copy's the focused
    /// view's ⌘C, Quit's the quit key. The F1 list of shortcuts names the
    /// item beside the key, as it does a bound one. `nil` shows none.
    ///
    /// TUI-specific: SwiftUI's menu items draw the key they are bound to, and
    /// nothing else. A terminal gives an app fewer keys, and the ones it gives
    /// are the text fields' Emacs keys too, so the place that binds a key and
    /// the menu that names it are more often apart.
    nonisolated public func keyboardShortcutHint(_ shortcut: KeyboardShortcut?) -> some View {
        KeyboardShortcutModifier(
            content: self, assignment: shortcut.map { KeyboardShortcutAssignment($0, registers: false) })
    }

    // Owner's rule of 2026-11-19: a key that does not work is not shown.
    /// Gives the wrapped control a second key, `shortcut`, for terminals that
    /// cannot send its ``keyboardShortcut(_:)-(KeyboardShortcut)``.
    ///
    /// ```swift
    /// Button("Show Preview") { showsPreview.toggle() }
    ///     .keyboardShortcut("p", modifiers: [.command, .shift])
    ///     .keyboardShortcutFallback("p", modifiers: [.command, .option])
    /// ```
    ///
    /// Both keys work wherever they arrive. A menu row, a button's label and
    /// F1's list of shortcuts name the shortcut where the terminal sends it as
    /// itself, and the fallback only where it does not: under a legacy
    /// encoding, which loses Shift on a Control letter (`⌃⇧P` arrives as
    /// `⌃P`), or in a terminal that keeps the chord for itself (Windows
    /// Terminal's command palette is `⌃⇧P`). Where neither arrives, none is
    /// named: a key that does not work is not shown, and one that does is shown
    /// in its place.
    ///
    /// Claimed as the shortcut is, by the first control rendered under it,
    /// and resolved through ``EnvironmentValues/commandKey`` the same way.
    /// `nil` adds none. A `Button` or a `Toggle` takes it, an alert's buttons
    /// among them; a scene has its own, `Scene.keyboardShortcutFallback(_:)`.
    ///
    /// TUI-specific: SwiftUI gives a control one shortcut, because on its
    /// platforms every chord arrives.
    nonisolated public func keyboardShortcutFallback(_ shortcut: KeyboardShortcut?) -> some View {
        KeyboardShortcutModifier(
            content: self, assignment: shortcut.map { KeyboardShortcutAssignment($0) }, isFallback: true)
    }

    /// Gives the wrapped control a second key, `key` with `modifiers`, for
    /// terminals that cannot send its shortcut — see
    /// ``View/keyboardShortcutFallback(_:)-(KeyboardShortcut?)``. `modifiers`
    /// defaults to `.command`, as ``keyboardShortcut(_:modifiers:)``'s does.
    nonisolated public func keyboardShortcutFallback(
        _ key: KeyEquivalent, modifiers: EventModifiers = .command
    ) -> some View {
        keyboardShortcutFallback(KeyboardShortcut(key, modifiers: modifiers))
    }

    /// Assigns a key-equivalent shortcut to the wrapped control — SwiftUI's
    /// `keyboardShortcut(_:modifiers:)`.
    ///
    /// ```swift
    /// Button("Text Styles") { page = .textStyles }
    ///     .keyboardShortcut("1", modifiers: [])
    /// ```
    ///
    /// `modifiers` defaults to SwiftUI's `.command`, which a terminal never
    /// reports — pass `[]` for the bare-key form a TUI actually wants. See
    /// ``EventModifiers``.
    nonisolated public func keyboardShortcut(
        _ key: KeyEquivalent, modifiers: EventModifiers = .command
    ) -> some View {
        keyboardShortcut(KeyboardShortcut(key, modifiers: modifiers))
    }

    /// Assigns a key-equivalent shortcut with a localisation strategy to the
    /// wrapped control — SwiftUI's `keyboardShortcut(_:modifiers:localization:)`.
    ///
    /// The strategy is recorded on the shortcut; a terminal remaps and mirrors
    /// nothing under any of them (see ``KeyboardShortcut/Localization``).
    nonisolated public func keyboardShortcut(
        _ key: KeyEquivalent, modifiers: EventModifiers = .command,
        localization: KeyboardShortcut.Localization
    ) -> some View {
        keyboardShortcut(KeyboardShortcut(key, modifiers: modifiers, localization: localization))
    }
}
