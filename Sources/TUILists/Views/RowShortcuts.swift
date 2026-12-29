//  🖥️ TUI — A Terminal UI framework for Swift
//  RowShortcuts.swift
//
//  The customisable keyboard bindings of a `List` / `Table` — one table, since
//  the two share one handler and one behaviour set. An app that wants them to
//  differ scopes the modifier, which is what environment values are for.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

// MARK: - Row Action

/// A keyboard-driven operation on the rows of a ``List`` or ``Table``.
///
/// The actions with *chord* bindings, not the structural keys: arrows, Home/End
/// and Page Up/Down navigate, Return activates, and those are the control's
/// grammar rather than shortcuts to be rebound.
///
/// This enum may gain cases in any release, as lists learn new operations. Give
/// a `switch` over it a `default:`, unless you want the compiler to stop at each
/// new one.
public enum RowAction: Hashable, CaseIterable, Sendable {
    // The owner's ruling HE-LISTESC (2026-12-05); Deliberate deviations from
    // SwiftUI, V12.
    /// Select every selectable row, or, when every one is selected already,
    /// deselect them all (multi-selection lists only). A row under
    /// `.selectionDisabled()` is not counted.
    ///
    /// - Note: The toggle is TUI's: macOS's ⌘A, which this stands in for, only
    ///   selects.
    case selectAll

    // The owner's ruling HE-LISTESC (2026-12-05); Deliberate deviations from
    // SwiftUI, V12.
    /// Deselect every row (multi-selection lists only).
    ///
    /// - Note: TUI's own: SwiftUI has no key that deselects all, and Escape,
    ///   which once cleared a selection here, keeps it and goes on, as
    ///   SwiftUI's does.
    case deselectAll

    /// Turn extend-selection mode on or off, so the arrow keys grow the
    /// selection without a modifier the terminal may not report.
    case extendSelection

    /// Pick the focused row up, or put it down where it now is — a reorder
    /// driven from the keyboard, for lists that take `onMove`.
    case pickUpRow

    /// Drop the row being carried at the slot it is showing.
    case placeRow

    /// Abandon the move and put the row back where it was picked up.
    case cancelMove

    /// Move the focused row one place up, with no mode to enter or leave.
    case moveRowUp

    /// Move the focused row one place down.
    case moveRowDown

    /// Send the focused row to the top of the list.
    case moveRowToTop

    /// Send the focused row to the bottom.
    case moveRowToBottom

    /// Move the focused row up by a screenful.
    case moveRowPageUp

    /// Move the focused row down by a screenful.
    case moveRowPageDown

    /// Sort by the next sortable column, wrapping — the keyboard route to a
    /// ``Table`` header click. Inert in a ``List``, and in a ``Table`` with no
    /// `sortOrder` binding, which is exactly when no header takes a click
    /// either.
    case sortNextColumn

    /// Sort by the previous sortable column, wrapping: ``sortNextColumn`` the
    /// other way. Inert where it is.
    case sortPreviousColumn

    /// Reverse the direction of a ``Table``'s primary sort — the keyboard route
    /// to clicking the header it is already sorted by.
    case reverseSortOrder

    /// Pick a ``Table``'s column to customise, or put it down: the keyboard
    /// route to the header's gestures, on a table bound to a
    /// ``TableColumnCustomization``. While a column is picked, ←/→ choose
    /// another, `<`/`>` move it, `-`/`+` resize it, Return opens the column
    /// menu on it, and Escape lets it go. Inert in a ``List``, and in a table
    /// with no customisation binding.
    case customizeColumns

    /// Reveal the cursor row's leading swipe actions
    /// (``View/swipeActions(edge:allowsFullSwipe:content:)``); revealed, the
    /// same chord again is the full swipe. Inert on a row with none.
    case revealLeadingSwipeActions

    /// Reveal the cursor row's trailing swipe actions; revealed, the same
    /// chord again is the full swipe. Inert on a row with none.
    case revealTrailingSwipeActions

    /// What TUI binds this action to out of the box.
    ///
    /// Control chords throughout, and deliberately: `Ctrl`+letter is not a
    /// modifier *report* that a terminal may or may not forward, it is a
    /// distinct byte in the C0 range that every terminal has sent since ASCII.
    /// Bare keys are left free for an app's own use (and for row type-ahead).
    public var defaultShortcuts: Set<KeyboardShortcut> {
        switch self {
        case .selectAll: return [KeyboardShortcut("a", modifiers: .control)]
        // Shift on Control-A, which arrives as itself only where Shift on a
        // Control letter does: under the kitty keyboard protocol, and not in
        // Windows Terminal, which keeps ⌃⇧A for its own select all
        // (`TerminalClient.keptChords`). A legacy encoding sends it as ⌃A's
        // byte, 0x01, so there it is ``selectAll``, which deselects a list
        // whose every row is selected: the route that works everywhere.
        case .deselectAll: return [KeyboardShortcut("a", modifiers: [.control, .shift])]
        case .extendSelection: return [KeyboardShortcut("v", modifiers: .control)]
        // "reorder". Ctrl-R is free: it collides with nothing in TUI and
        // with no C0 key (unlike Ctrl-M, which IS Return).
        case .pickUpRow: return [KeyboardShortcut("r", modifiers: .control)]
        // Return and Escape, but only while a row is actually in hand — the
        // one place this control's grammar changes, and the status bar says so.
        case .placeRow: return [.defaultAction]
        case .cancelMove: return [.cancelAction]
        // The editor convention (VS Code's ⌥↑/↓, Xcode's ⌘⌥[/]) as far as a
        // terminal allows it — and it does NOT allow it everywhere: Apple
        // Terminal sends bare ESC[A/B for Up/Down and drops the modifier, so
        // this chord is undeliverable there. That is why it is an accelerator
        // and ``pickUpRow`` is the feature: the mode needs no modifiers at all.
        //
        // TWO chords each, because neither one works everywhere. macOS itself
        // eats ⌃↑/⌃↓ (Mission Control / Application Windows) before any
        // terminal sees them, so on a stock Mac they are dead — but they are
        // the natural binding on Linux, where nothing intercepts them. Option
        // is what macOS leaves alone, and the parser reads it from both the
        // ESC-prefixed and the xterm `;3` forms; Apple Terminal needs "Use
        // Option as Meta key" turned on, and even then strips modifiers from
        // Up/Down specifically. Hence ``pickUpRow``, which needs no modifier
        // at all, remains the route that always works.
        case .moveRowUp:
            return [
                KeyboardShortcut(.upArrow, modifiers: .control),
                KeyboardShortcut(.upArrow, modifiers: .option),
            ]
        case .moveRowDown:
            return [
                KeyboardShortcut(.downArrow, modifiers: .control),
                KeyboardShortcut(.downArrow, modifiers: .option),
            ]
        // Home/End/Page keep their modifiers in more terminals than the arrows
        // do, so these have one binding each.
        case .moveRowToTop: return [KeyboardShortcut(.home, modifiers: .option)]
        case .moveRowToBottom: return [KeyboardShortcut(.end, modifiers: .option)]
        case .moveRowPageUp: return [KeyboardShortcut(.pageUp, modifiers: .option)]
        case .moveRowPageDown: return [KeyboardShortcut(.pageDown, modifiers: .option)]
        // Two Control LETTERS, not one chord with Shift on it: Ctrl+Shift+S is
        // the same byte (0x13) as Ctrl-S in every terminal without
        // modifyOtherKeys, so a shifted variant is not deliverable anywhere it
        // matters. Ctrl-S is safe to claim because raw mode clears IXON
        // (`Terminal.swift`), so it never reaches the driver as XOFF — and
        // Ctrl-D is not EOF for the same reason (ICANON is cleared beside it).
        // S for "sort", D for "direction".
        case .sortNextColumn: return [KeyboardShortcut("s", modifiers: .control)]
        // With Shift, where the terminal tells it from Ctrl-S (the kitty
        // keyboard protocol): elsewhere it arrives as Ctrl-S, which goes on.
        case .sortPreviousColumn: return [KeyboardShortcut("s", modifiers: [.control, .shift])]
        case .reverseSortOrder: return [KeyboardShortcut("d", modifiers: .control)]
        // K for "kolumn": C is spoken for, and K is free of every C0 alias.
        case .customizeColumns: return [KeyboardShortcut("k", modifiers: .control)]
        // A swipe toward the edge revealed: ⇧→ slides the row right, showing
        // what is at its leading edge (owner, 2026-10-26, A48). Shift because
        // Control on the arrows is macOS's and Option on them folds outlines;
        // ⌃L and ⌃T where a terminal drops Shift on the arrows (L for
        // "leading", T for "trailing"; both free of every C0 alias).
        case .revealLeadingSwipeActions:
            return [KeyboardShortcut(.rightArrow, modifiers: .shift), KeyboardShortcut("l", modifiers: .control)]
        case .revealTrailingSwipeActions:
            return [KeyboardShortcut(.leftArrow, modifiers: .shift), KeyboardShortcut("t", modifiers: .control)]
        }
    }
}

// MARK: - Row Shortcuts

/// The row shortcuts in force for a subtree — TUI's, with an app's changes
/// on top.
///
/// ```swift
/// List(selection: $selection) { … }
///     .rowShortcuts([
///         .extendSelection: [.init("e")],           // Ctrl-E instead of Ctrl-V
///         .selectAll: .default.and(.init("g")),     // Ctrl-A *and* Ctrl-G
///         .deselectAll: .unbound,                   // no Ctrl-Shift-A
///     ])
/// ```
///
/// An action that isn't mentioned keeps its defaults, so an override never has
/// to restate the rest of the table. See ``ShortcutSet`` for the four things a
/// value can say.
///
/// ## One chord, two actions
///
/// An override that names a chord one of TUI's defaults holds takes it: the
/// default yields, and that is not a mistake.
///
/// Two overrides that name the same chord are a mistake, because only one
/// action can answer a key. The chord is what a shortcut stands for, not how
/// it is written: `KeyboardShortcut("e")` (⌘E) and Ctrl-E are one chord where ⌘
/// stands for Control. A debug build stops with an assertion failure. A
/// release build reports it once, and the action declared first in
/// ``RowAction`` keeps the chord, whatever order the dictionary was written in.
/// The other action keeps the rest of its bindings.
///
/// Either way, ``shortcuts(for:commandKey:)`` and ``hint(for:commandKey:)`` list
/// only the chords an action keeps. A default that yielded, or an override that
/// lost, is not advertised for a key that now reaches another action.
public struct RowShortcuts: Hashable, Sendable {
    /// The app's changes, by action. Empty for the stock table.
    public let overrides: [RowAction: ShortcutSet]

    /// TUI's own bindings, unchanged.
    public static let `default` = Self()

    public init(_ overrides: [RowAction: ShortcutSet] = [:]) {
        self.overrides = overrides
    }

    /// The keys that reach `action`, each once, in ``KeyboardShortcut``'s own
    /// order so every caller that lists them — a help section, a status-bar
    /// hint — agrees.
    ///
    /// Only chords a key press would actually dispatch to `action` are listed,
    /// so nothing advertises a key that does something else. A chord the action
    /// names but does not get is left out: one an override took from this
    /// action's defaults, and one this action's override lost to another's (see
    /// "One chord, two actions"). Asking does not report such a clash; a list
    /// reports it when it builds the table it dispatches through.
    ///
    /// - Parameters:
    ///   - action: The row action whose bound keys are wanted.
    ///   - commandKey: What ⌘ stands in for here; a shortcut written
    ///     the SwiftUI way (`KeyboardShortcut("g")`, i.e. ⌘G) is resolved
    ///     through it, exactly as a `Button`'s shortcut is.
    public func shortcuts(
        for action: RowAction, commandKey: CommandKeyBinding = .control
    ) -> [KeyboardShortcut] {
        boundShortcuts(for: action, commandKey: commandKey)
    }

    /// The chord to *show* for `action` when there is only room for one — the
    /// framework's own binding if it still reaches `action`, else the first in
    /// order. Chosen from ``shortcuts(for:commandKey:)``, so it is never a key
    /// that reaches another action.
    ///
    /// Adding an alias should not quietly rename the hint the user has learned.
    ///
    /// Whatever the terminal can send: ``hint(for:on:commandKey:)`` names only
    /// a key that arrives.
    public func hint(
        for action: RowAction, commandKey: CommandKeyBinding = .control
    ) -> String? {
        hint(for: action, among: shortcuts(for: action, commandKey: commandKey), commandKey: commandKey)
    }

    /// The chord to *show* for `action` on a terminal whose keyboard is as
    /// `terminal` says (an app passes its `\.terminalCapabilities`; a keyboard
    /// feature not known to be supported counts as missing): as
    /// ``hint(for:commandKey:)`` chooses, but among the keys such a terminal
    /// sends as themselves, so a key it would turn into another (⌃⇧T arrives
    /// as ⌃T in a legacy encoding), or one the terminal keeps for a binding
    /// of its own (Windows Terminal's ⌃⇧A, its select all), is passed over
    /// for one that works; `nil` where none does. The rest stay bound.
    ///
    /// - Note: TUI-specific, as the table is; undo's is
    ///   `UndoShortcuts.hint(for:on:commandKey:)`.
    public func hint(
        for action: RowAction, on terminal: TerminalCapabilities, commandKey: CommandKeyBinding = .control
    ) -> String? {
        let reporting = KeyboardReporting(terminal)
        let shortcuts = shortcuts(for: action, commandKey: commandKey).filter(reporting.delivers)
        return hint(for: action, among: shortcuts, commandKey: commandKey)
    }

    /// The chord → action map the key handler dispatches through, built once
    /// per render rather than scanned per keystroke.
    ///
    /// Two overrides on one chord are reported through `onClash`, and the action
    /// ``RowAction`` declares first keeps the chord. The default report is a
    /// soft trap: an assertion failure in a debug build, a report once per
    /// distinct message in a release build. The parameter exists so a test can
    /// see the clash without a debug build stopping.
    func lookup(
        commandKey: CommandKeyBinding, onClash report: (String) -> Void = { SoftTrap.report($0) }
    ) -> RowShortcutLookup {
        RowShortcutLookup(byTrigger: triggerTable(commandKey: commandKey, onClash: report))
    }
}

/// The table's rules are ``ShortcutTable``'s, kept there for every table of its kind.
extension RowShortcuts: ShortcutTable {
    // `@usableFromInline`, as a requirement of the `@usableFromInline`
    // `ShortcutTable` must be.
    @usableFromInline
    package static var modifierName: String { "rowShortcuts" }
}

extension RowAction: ShortcutTableAction {}

/// The resolved chord → action map, captured by the key handler at render time
/// (the environment is out of reach when the key actually arrives).
struct RowShortcutLookup: Sendable {
    private let byTrigger: [KeyboardShortcut.Trigger: RowAction]

    init(byTrigger: [KeyboardShortcut.Trigger: RowAction] = [:]) {
        self.byTrigger = byTrigger
    }

    /// The stock table, for a handler that never had a render to capture one
    /// (tests, and the frame before the first render).
    static let `default` = RowShortcuts.default.lookup(commandKey: .control)

    /// The action `event` triggers, if any, and whether Shift was riding along
    /// as an accelerator rather than as part of the binding.
    ///
    /// Shift is looked up first as part of the chord, so an app CAN bind
    /// something to it explicitly; only if that finds nothing is it stripped
    /// and retried. That is what makes Option+Shift+↑ mean "the Option+↑ move,
    /// several rows at a time" without every move action needing a second
    /// binding — the same shape the arrow keys already use for the cursor.
    func action(for event: KeyEvent) -> (action: RowAction, accelerated: Bool)? {
        if let exact = KeyboardShortcut.trigger(for: event).flatMap(action(for:)) {
            return (exact, false)
        }
        guard event.shift else { return nil }
        let unshifted = KeyEvent(key: event.key, ctrl: event.ctrl, alt: event.alt)
        return KeyboardShortcut.trigger(for: unshifted).flatMap(action(for:))
            .map { ($0, true) }
    }

    /// The action a resolved chord dispatches to, exactly, with no Shift
    /// accelerator: what `RowShortcuts.shortcuts(for:commandKey:)` asks to decide
    /// whether a chord is worth listing.
    func action(for trigger: KeyboardShortcut.Trigger) -> RowAction? {
        byTrigger[trigger]
    }
}

// MARK: - Environment

extension EnvironmentValues {
    private struct RowShortcutsKey: EnvironmentKey {
        static let defaultValue = RowShortcuts.default
    }

    /// The row shortcuts in force — see ``RowShortcuts``.
    public var rowShortcuts: RowShortcuts {
        get { self[RowShortcutsKey.self] }
        set { self[RowShortcutsKey.self] = newValue }
    }
}

extension View {
    /// Rebinds the keyboard shortcuts of every `List` and `Table` in this
    /// subtree.
    ///
    /// Actions not mentioned keep their defaults. A nested call *replaces* the
    /// overrides an enclosing one set (environment values cascade by
    /// replacement, as everywhere else), which is why ``ShortcutSet/default``
    /// exists: an inner scope can put one action back the way TUI ships it
    /// without knowing what that is.
    ///
    /// An override may take a chord from one of TUI's defaults. Two overrides
    /// on the same chord are a mistake: see ``RowShortcuts`` for what happens.
    ///
    /// ```swift
    /// page.rowShortcuts([.extendSelection: [.init("e")]])
    /// ```
    ///
    /// - Parameter overrides: The actions to change, and what to bind them to.
    /// - Returns: A view whose lists and tables use those bindings.
    nonisolated public func rowShortcuts(_ overrides: [RowAction: ShortcutSet]) -> some View {
        environment(\.rowShortcuts, RowShortcuts(overrides))
    }
}
