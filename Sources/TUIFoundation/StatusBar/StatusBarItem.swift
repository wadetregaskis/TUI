//  🖥️ TUI — A Terminal UI framework for Swift
//  StatusBarItem.swift
//
//  Status bar supporting types: items, protocol, builder, order, alignment,
//  style, shortcut symbols, and system items.
//
//  Created by LAYERED.work
//  License: MIT

import TUIView

// MARK: - Status Bar Alignment

// Not public (owner, 2026-12-28): nothing public takes one, and only TUI's tests set it (``StatusBarState/alignment``).
// It can come back with a modifier, once an app wants its bar aligned otherwise.
/// The horizontal alignment of items within the status bar.
package enum StatusBarAlignment: Sendable {
    /// Items are aligned to the left (leading edge).
    case leading

    /// Items are aligned to the right (trailing edge).
    case trailing

    /// Items are centred horizontally.
    case center

    /// Items are evenly distributed across the full width.
    case justified
}

// MARK: - Status Bar Item Order

/// Defines the display order of status bar items.
///
/// Items are sorted by their order value (ascending). Lower values appear first (left).
/// System items appear on the right side with high order values.
///
/// # Order Ranges
///
/// - `0-99`: Reserved for leading items
/// - `100-899`: User-defined items (default: 500)
/// - `900-999`: Reserved for system items (quit, help, theme) on the right
///
/// # System Item Layout (from right edge)
///
/// ```
/// [user items...] [⌃Q quit] [? help] [t theme]
/// ```
///
/// # Example
///
/// ```swift
/// // Custom item appears on the left (before system items)
/// StatusBarItem(shortcut: "s", label: "save", order: .default)
/// ```
public struct StatusBarItemOrder: Comparable, Sendable {
    /// The numeric sort value (lower values appear first).
    public let value: Int

    /// Creates a status bar item order with the given sort value.
    ///
    /// - Parameter value: The numeric sort value.
    public init(_ value: Int) {
        self.value = value
    }

    // Not `<`: an explicit `<` is one more overload in every `a < b` an importer type-checks (Q-API-1, 2026-12-13).
    /// Compares two orders by their numeric value.
    @_implements(Comparable, <(_:_:))
    public static func _isLess(_ lhs: Self, _ rhs: Self) -> Bool {
        lhs.value < rhs.value
    }

    // MARK: - User Item Orders

    /// Default order for user-defined items (appears on the left).
    public static let `default` = Self(500)

    /// Order for items that should appear early (leftmost user items).
    public static let early = Self(100)

    /// Order for items that should appear late (rightmost user items, before system items).
    public static let late = Self(800)

    // MARK: - System Item Orders (right side)

    /// Order for the quit item (leftmost of system items).
    /// Appears as: `[...user items] [⌃Q quit] [a appearance] [t theme]`
    /// The two common keys the status bar carries by default, ahead of the
    /// app-wide ones: they change meaning with the focus, so they read best
    /// nearest the page's own items.
    public static let escapeKey = Self(850)

    /// F6, to a toast's buttons, while a toast has one: before the common
    /// keys, as it is about the page's surroundings rather than its focus.
    package static let notifications = Self(845)

    /// F7, which moves the focus while the focused view keeps Tab: beside
    /// F6, the other key that moves the focus somewhere Tab does not.
    package static let focusKey = Self(840)

    /// See ``escapeKey``.
    public static let returnKey = Self(860)

    /// The app's undo, shown while there is a step to undo: a choice of
    /// `.statusBarSystemItems(undo:)`.
    public static let undo = Self(870)

    /// The app's redo, beside ``undo``.
    public static let redo = Self(875)

    public static let quit = Self(900)

    /// Order for the appearance item (middle system item).
    public static let appearance = Self(910)

    /// Order for the theme item (rightmost).
    public static let theme = Self(920)
}

// MARK: - Status Bar Item Protocol

/// A protocol for items that can be displayed in a status bar.
///
/// Implement this protocol to create custom status bar items.
/// The default `StatusBarItem` already conforms to this protocol.
public protocol StatusBarItemProtocol {
    /// The unique identifier for this item.
    var id: String { get }

    /// The shortcut key(s) to display (e.g., "q", "↑↓", "⎋").
    var shortcut: String { get }

    /// A short description (one word, e.g., "quit", "nav", "close").
    var label: String { get }

    /// The key event that triggers this item's action.
    ///
    /// Return nil if the item is purely informational (no action).
    var triggerKey: Key? { get }

    /// The display order of this item.
    ///
    /// Items are sorted by order (ascending). Lower values appear first.
    var order: StatusBarItemOrder { get }

    /// Whether the item does something: its key and a click on it call
    /// ``execute()``.
    ///
    /// By default, an item with a ``triggerKey`` does.
    var hasAction: Bool { get }

    /// Whether this item matches a given key event.
    ///
    /// Override this for complex matching (e.g., arrow keys).
    func matches(_ event: KeyEvent) -> Bool

    /// Executes the item's action, if it has one.
    ///
    /// Called by the keyboard handler when the trigger key fires
    /// and by the mouse-click handler when the item is clicked.
    /// Default no-op so informational-only conformers don't need
    /// to implement it.
    func execute()

    /// Whether this item should appear in the rendered status
    /// bar. Items that bind a key purely for the keyboard
    /// dispatch path (e.g. a Shift-variant of an existing
    /// shortcut, surfaced visually as "c|C" by its sibling) can
    /// return `false` to stay invisible while still firing on
    /// the keyboard.
    var displayInStatusBar: Bool { get }
}

// Default implementations
extension StatusBarItemProtocol {
    /// Default order for user-defined items.
    public var order: StatusBarItemOrder { .default }

    /// An item with a trigger key does something when it is pressed.
    public var hasAction: Bool { triggerKey != nil }

    /// Whether this item's trigger key matches the given key event.
    ///
    /// Returns `false` if the item has no trigger key (informational only).
    ///
    /// - Parameter event: The key event to match against.
    /// - Returns: `true` if the event matches this item's trigger key.
    public func matches(_ event: KeyEvent) -> Bool {
        guard let trigger = triggerKey else { return false }
        return event.key == trigger
    }

    /// Default `execute()` is a no-op so informational-only
    /// conformers don't need to override.
    public func execute() {}

    /// Default: items are shown in the status bar.
    public var displayInStatusBar: Bool { true }
}

// MARK: - Status Bar Item

/// A status bar item displaying a shortcut and its description.
///
/// # Example
///
/// ```swift
/// StatusBarItem(shortcut: "q", label: "quit") {
///     app.quit()
/// }
///
/// StatusBarItem(shortcut: "↑↓", label: "nav", key: .up) // Info only, no action
///
/// // With custom order
/// StatusBarItem(shortcut: "s", label: "save", order: .early) {
///     save()
/// }
///
/// // On or off: its state's mark is drawn, and its key or a click flips it
/// StatusBarItem(shortcut: "w", label: "wrap", isOn: $wrapsLines)
///
/// // Shown, dimmed, and not to be chosen now
/// StatusBarItem(shortcut: "r", label: "run") { run() }
///     .disabled(isRunning)
/// ```
public struct StatusBarItem: StatusBarItemProtocol, Identifiable {
    /// The unique identifier for this item.
    public let id: String

    /// The shortcut key(s) displayed to the user (e.g. `"q"`, `"↑↓"`).
    public let shortcut: String

    /// The descriptive label shown next to the shortcut (e.g. `"quit"`, `"nav"`).
    public let label: String

    /// The key that triggers this item's action, or `nil` for informational items.
    public let triggerKey: Key?

    /// The sort order controlling horizontal position in the status bar.
    public let order: StatusBarItemOrder

    /// Whether this item should appear in the rendered status
    /// bar. Hidden items still fire on their trigger key — used
    /// to bind a Shift-variant of a visible shortcut without
    /// adding a separate row to the bar.
    public let displayInStatusBar: Bool

    /// Whether the item can be used: `false` for one shown as disabled
    /// (``disabled(_:)``), whose key and a click on it do nothing.
    public private(set) var isEnabled = true

    /// What an item that is on or off shows and flips
    /// (``init(shortcut:label:key:order:displayInStatusBar:isOn:)-(_,LocalizedStringKey,_,_,_,_)``);
    /// `nil` for any other. The binding and not its value, so that a bar drawn
    /// after the value has changed draws what it is then, whether or not the
    /// view that declares the item has been drawn again.
    private var state: Binding<Bool>?

    /// The action to perform when the shortcut is triggered.
    private let action: (() -> Void)?

    /// Whether a key can fire the item: `false` for one that only names a
    /// key bound elsewhere in the input chain (see
    /// ``init(id:naming:label:order:action:)``), and `true` for every item
    /// made through the public initialisers.
    let matchesKeys: Bool

    /// Whether a held key's repeats run the action again: `true` unless the
    /// framework says otherwise — a presentation's ESC item while Escape
    /// presses a cancel button that does not repeat
    /// (`DismissalGate.escapeRepeats`). A repeat that does not run it is
    /// still taken, as the keyboard-shortcut registry takes one.
    package var repeats = true

    /// Creates a status bar item with a localised label and an action.
    ///
    /// A string **literal** binds here, so it is a lookup key — see
    /// ``LocalizedStringKey``. Only `label` is: `shortcut` is the key *glyph*
    /// (`"q"`, `"⎋"`, `"⌃Q"`), which the item also derives its trigger key and
    /// identity from. ``Shortcut`` names the keys as every other key TUI
    /// names is named.
    ///
    /// - Parameters:
    ///   - shortcut: The shortcut key(s) to display.
    ///   - labelKey: The key for a short description (one word).
    ///   - key: The key that triggers the action (derived from shortcut if not provided).
    ///   - order: The display order (default: `.default`).
    ///   - displayInStatusBar: Whether the item is rendered in the status bar
    ///     (default: `true`).
    ///   - action: The action to perform.
    public init(
        shortcut: String,
        label labelKey: LocalizedStringKey,
        key: Key? = nil,
        order: StatusBarItemOrder = .default,
        displayInStatusBar: Bool = true,
        action: (() -> Void)? = nil
    ) {
        self.init(
            shortcut: shortcut,
            label: labelKey.localized,
            key: key,
            order: order,
            displayInStatusBar: displayInStatusBar,
            action: action
        )
    }

    /// Creates a status bar item with an action, labelled as written.
    ///
    /// - Parameters:
    ///   - shortcut: The shortcut key(s) to display.
    ///   - label: A short description (one word).
    ///   - key: The key that triggers the action (derived from shortcut if not provided).
    ///   - order: The display order (default: `.default`).
    ///   - displayInStatusBar: Whether the item is rendered in
    ///     the status bar (default: `true`). Use `false` to bind
    ///     a key without displaying a separate row — useful for
    ///     Shift-variants whose display is already covered by a
    ///     sibling item like `"c|C"`.
    ///   - action: The action to perform.
    ///
    /// Generic over `StringProtocol` rather than taking a concrete `String`,
    /// which is what keeps a *literal* binding to the key overload above — see
    /// ``LocalizedStringKey``.
    @_disfavoredOverload
    public init<S: StringProtocol>(
        shortcut: String,
        label: S,
        key: Key? = nil,
        order: StatusBarItemOrder = .default,
        displayInStatusBar: Bool = true,
        action: (() -> Void)? = nil
    ) {
        // Identity is the shortcut alone, NOT shortcut + label.
        // Status-bar items often render dynamic labels (e.g.
        // "Color: ANSI 16" → "Color: ANSI 256" after the action
        // cycles a value), and the hover state machine is
        // identity-based — `statusBarState.hoveredItemID` is set
        // on .entered and compared against `item.id` on the
        // next render. If id included the label, the post-
        // action render would compute a fresh id ("c|C-Color:
        // ANSI 256") that no longer matches the stored
        // hoveredItemID ("c|C-Color: ANSI 16"), and the hover
        // underline would silently drop until the user moved
        // the cursor out and back in. Shortcut is the right
        // stable key — at most one visible status-bar item
        // exists per shortcut (StatusBar dedupes by shortcut
        // when merging user and system items).
        self.id = shortcut
        self.shortcut = shortcut
        self.label = String(label)
        self.order = order
        self.displayInStatusBar = displayInStatusBar
        self.action = action
        self.matchesKeys = true

        // Derive trigger key from shortcut if not explicitly provided
        if let explicitKey = key {
            self.triggerKey = explicitKey
        } else if let mappedKey = Self.keyFromShortcut(shortcut) {
            // First try to map special symbols to keys
            self.triggerKey = mappedKey
        } else if shortcut.count == 1, let char = shortcut.first {
            // Single character becomes a character key
            self.triggerKey = .character(char)
        } else {
            self.triggerKey = nil
        }
    }

    /// Creates a status bar item that is on or off, with a localised label.
    ///
    /// The bar draws the item's state between its key and its label, with the
    /// marks a toggle has in a menu (``View/toggleCharacterSet(_:)``): `W ■ wrap`
    /// on, `W □ wrap` off. Its key flips the binding, as does a click on it; a
    /// held key flips it once.
    ///
    /// ```swift
    /// @State private var wrapsLines = true
    ///
    /// LogView(wrapsLines: wrapsLines)
    ///     .statusBarItems {
    ///         StatusBarItem(shortcut: "w", label: "wrap", isOn: $wrapsLines)
    ///     }
    /// ```
    ///
    /// - Parameters:
    ///   - shortcut: The shortcut key(s) to display.
    ///   - labelKey: The key for a short description (one word) of what is on
    ///     or off: "wrap", which the mark completes, rather than "wrap on".
    ///   - key: The key that flips it (derived from shortcut if not provided).
    ///   - order: The display order (default: `.default`).
    ///   - displayInStatusBar: Whether the item is rendered in the status bar
    ///     (default: `true`).
    ///   - isOn: The state it shows and flips.
    public init(
        shortcut: String,
        label labelKey: LocalizedStringKey,
        key: Key? = nil,
        order: StatusBarItemOrder = .default,
        displayInStatusBar: Bool = true,
        isOn: Binding<Bool>
    ) {
        self.init(
            shortcut: shortcut, label: labelKey.localized, key: key, order: order,
            displayInStatusBar: displayInStatusBar, isOn: isOn)
    }

    /// Creates a status bar item that is on or off, labelled as written.
    ///
    /// - Parameters:
    ///   - shortcut: The shortcut key(s) to display.
    ///   - label: A short description (one word) of what is on or off.
    ///   - key: The key that flips it (derived from shortcut if not provided).
    ///   - order: The display order (default: `.default`).
    ///   - displayInStatusBar: Whether the item is rendered in the status bar
    ///     (default: `true`).
    ///   - isOn: The state it shows and flips.
    ///
    /// Generic over `StringProtocol` for the same reason as
    /// ``init(shortcut:label:key:order:displayInStatusBar:action:)-(_,S,_,_,_,_)``.
    @_disfavoredOverload
    public init<S: StringProtocol>(
        shortcut: String,
        label: S,
        key: Key? = nil,
        order: StatusBarItemOrder = .default,
        displayInStatusBar: Bool = true,
        isOn: Binding<Bool>
    ) {
        self.init(
            shortcut: shortcut, label: label, key: key, order: order, displayInStatusBar: displayInStatusBar,
            action: { isOn.wrappedValue.toggle() })
        self.state = isOn
        // Two states: a key held down would leave it at whichever it stopped on.
        self.repeats = false
    }

    /// Creates an informational status bar item (no action) with a localised
    /// label.
    ///
    /// A string **literal** binds here, so it is a lookup key — see
    /// ``LocalizedStringKey``.
    ///
    /// - Parameters:
    ///   - shortcut: The shortcut key(s) to display.
    ///   - labelKey: The key for a short description.
    ///   - order: The display order (default: `.default`).
    public init(
        shortcut: String, label labelKey: LocalizedStringKey,
        order: StatusBarItemOrder = .default
    ) {
        self.init(shortcut: shortcut, label: labelKey.localized, order: order)
    }

    /// Creates an informational status bar item (no action), labelled as
    /// written.
    ///
    /// - Parameters:
    ///   - shortcut: The shortcut key(s) to display.
    ///   - label: A short description.
    ///   - order: The display order (default: `.default`).
    ///
    /// Generic over `StringProtocol` for the same reason as
    /// ``init(shortcut:label:key:order:displayInStatusBar:action:)-(_,S,_,_,_,_)``.
    @_disfavoredOverload
    public init<S: StringProtocol>(
        shortcut: String, label: S, order: StatusBarItemOrder = .default
    ) {
        self.init(
            shortcut: shortcut, label: label, key: nil, order: order,
            displayInStatusBar: true, action: nil)
    }

    /// An item that names a key without binding it: it shows `shortcut`,
    /// performs `action` when clicked, and no key fires it.
    ///
    /// For a key the input chain matches somewhere else, by rules the bar's
    /// vocabulary cannot spell — the app's undo and redo
    /// (`StatusBarState.showUndoItems`), whose keys are chords of any kind
    /// an app chooses. Read as a shortcut, the name would bind a bare key: a
    /// name with an arrow in it matches the plain arrow, and a one-character
    /// name that character, at layer 1, ahead of every view.
    ///
    /// - Parameters:
    ///   - id: The item's identity, for the hover state: given rather than
    ///     taken from `shortcut`, which can be empty, or the same for two
    ///     items.
    ///   - shortcut: The key's name, shown and never matched.
    ///   - label: A short description, as written.
    ///   - order: The display order.
    ///   - action: What a click performs.
    init(
        id: String, naming shortcut: String, label: String, order: StatusBarItemOrder,
        action: @escaping () -> Void
    ) {
        self.id = id
        self.shortcut = shortcut
        self.label = label
        self.order = order
        self.displayInStatusBar = true
        self.action = action
        self.triggerKey = nil
        self.matchesKeys = false
    }

    /// Whether this item has an action to execute. A disabled one still has
    /// its action, and its key; ``execute()`` runs nothing.
    public var hasAction: Bool {
        action != nil
    }

    /// Whether an item that is on or off is on, as the bar would draw it now;
    /// `nil` for an item that is neither.
    public var isOn: Bool? { state?.wrappedValue }

    // R9 (2026-12-24). A disabled item keeps its key, rather than leaving it to
    // whatever else has it: a dimmed "Q quit" that quits would mislead.
    /// This item, disabled where `isDisabled` is `true`: the bar still shows
    /// it, dimmed, with its state if it is on or off, and neither its key nor a
    /// click on it does anything.
    ///
    /// For what the user should see but can't change now, where leaving the
    /// item out would hide its state or move the items beside it:
    ///
    /// ```swift
    /// StatusBarItem(shortcut: "f", label: "follow", isOn: $follows)
    ///     .disabled(isReplaying)
    /// ```
    ///
    /// The key is still the item's: it does nothing, rather than what the same
    /// key does elsewhere. F1's list of shortcuts, which names the keys that do
    /// something, leaves the item out.
    ///
    /// - Parameter isDisabled: Whether the item is disabled.
    /// - Returns: The item, disabled or not.
    public func disabled(_ isDisabled: Bool = true) -> Self {
        var item = self
        item.isEnabled = !isDisabled
        return item
    }
}

// MARK: - Public API

extension StatusBarItem {
    /// Executes the item's action, unless it is disabled.
    public func execute() {
        guard isEnabled else { return }
        if action != nil { AmbientApp.renderState?.noteControlActivated() }
        action?()
    }

    /// Override matching for special cases.
    ///
    /// The shortcut vocabulary spells BARE keys only — there is no "^a" — so
    /// an item on "a" means plain `a`, never Ctrl+A or Alt+A. Those chords
    /// belong to later dispatch layers (`.selectAll` row shortcuts,
    /// Ctrl/Option+arrow row moves), and status-bar items match at layer 1,
    /// ahead of them all: matching modifier-blind starved every later layer
    /// of its chords (an action-bearing "a" item swallowed a List's Ctrl+A).
    /// Shift is the one modifier a shortcut CAN spell — as an uppercase
    /// letter — so character triggers keep matching by case, and every other
    /// trigger requires the modifier-free chord (Shift+↑ is extend-selection,
    /// Shift+Tab is backtab; neither is the bare item).
    ///
    /// An item that only names a key bound elsewhere — the app's undo and
    /// redo — matches none.
    public func matches(_ event: KeyEvent) -> Bool {
        guard matchesKeys, Self.mayMatch(event) else { return false }

        // Handle arrow key combinations like "↑↓"
        if !event.shift {
            if shortcut.contains("↑") && event.key == .up { return true }
            if shortcut.contains("↓") && event.key == .down { return true }
            if shortcut.contains("←") && event.key == .left { return true }
            if shortcut.contains("→") && event.key == .right { return true }
        }

        // Standard matching
        guard let trigger = triggerKey else { return false }

        // For character keys, do case-sensitive matching
        // "n" only matches 'n', "N" only matches 'N' (Shift+n)
        if case .character(let triggerChar) = trigger,
            case .character(let eventChar) = event.key
        {
            return triggerChar == eventChar
        }

        return event.key == trigger && !event.shift
    }
}

// MARK: - Internal API

extension StatusBarItem {
    /// Whether an item could match `event` at all: a bare key, or one with
    /// Shift. The shortcut vocabulary spells no Control or Option chord
    /// (``matches(_:)``), so no item takes one by itself — the app's quit
    /// key's is taken for an item named by it, by the status bar
    /// (`StatusBarState.overridesQuit(_:)`) — and a question asked only about
    /// such chords — the user's quit key's — need not gather the items
    /// (`StatusBarState.takesAny(of:)`).
    static func mayMatch(_ event: KeyEvent) -> Bool {
        !event.ctrl && !event.alt
    }
}

// MARK: - Private Helpers

extension StatusBarItem {
    // The complexity is the shortcut-alias switch itself; multiple smaller
    // lookups would just fragment the table. Block-style suppression keeps
    // the doc comment attached to the declaration.
    // swiftlint:disable cyclomatic_complexity
    /// Maps common shortcut symbols to Key values.
    ///
    /// The space bar's name is a word in the app's language (``Shortcut/space``),
    /// so telling it apart is a lookup in the localisation tables, under their
    /// lock — and every item is built afresh each frame. So it is asked last,
    /// of a shortcut no fixed spelling claimed, and never of one printable
    /// ASCII character, which is that key whatever the space bar is called:
    /// the framework's own items (`⌃Q`, `a`, `t`, `⎋`, `↩`) and an app's
    /// one-key items never ask. In the switch, it was asked of every item that
    /// was not Escape, Return, Tab or a delete key.
    ///
    /// - Parameters:
    ///   - shortcut: What the item shows.
    ///   - spaceBarName: The space bar's name; a parameter so a test can see
    ///     whether it was asked.
    static func keyFromShortcut(
        _ shortcut: String, spaceBarName: () -> String = { KeySymbols.spaceBar }
    ) -> Key? {
        switch shortcut {
        // Special keys
        case Shortcut.escape, "esc", "escape":
            return .escape
        case Shortcut.enter, "enter", "return":
            return .enter
        case Shortcut.tab, "tab":
            return .tab
        case Shortcut.backspace, "backspace", "del":
            return .backspace
        case Shortcut.delete:
            return .delete
        case "space":
            return .space

        // Arrow keys
        case Shortcut.arrowUp:
            return .up
        case Shortcut.arrowDown:
            return .down
        case Shortcut.arrowLeft:
            return .left
        case Shortcut.arrowRight:
            return .right

        // Navigation keys
        case Shortcut.home:
            return .home
        case Shortcut.end:
            return .end
        case Shortcut.pageUp:
            return .pageUp
        case Shortcut.pageDown:
            return .pageDown

        // Function keys
        case Shortcut.f1:
            return .f1
        case Shortcut.f2:
            return .f2
        case Shortcut.f3:
            return .f3
        case Shortcut.f4:
            return .f4
        case Shortcut.f5:
            return .f5
        case Shortcut.f6:
            return .f6
        case Shortcut.f7:
            return .f7
        case Shortcut.f8:
            return .f8
        case Shortcut.f9:
            return .f9
        case Shortcut.f10:
            return .f10
        case Shortcut.f11:
            return .f11
        case Shortcut.f12:
            return .f12

        default:
            break
        }
        if shortcut.utf8.count == 1, let byte = shortcut.utf8.first, (0x21...0x7E).contains(byte) {
            return nil
        }
        return shortcut == spaceBarName() ? .space : nil
    }
    // swiftlint:enable cyclomatic_complexity
}
