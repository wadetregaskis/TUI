//  🖥️ TUI — A Terminal UI framework for Swift
//  _PickerMenuHandler.swift
//
//  The focus and keyboard half of a menu-style `Picker`, split from the
//  rendering half so each stays readable: `_PickerMenuCore` draws the collapsed
//  control and the open drop-down, and this decides what the keys do.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

/// The focus and keyboard handler for a menu-style ``Picker``.
///
/// Persisted across renders via `StateStorage` so the open/closed state and
/// the highlighted option survive re-rendering. While closed, Enter, Space,
/// or Down opens the drop-down; while open, the arrow keys move the
/// highlight, Enter or Space commits it, and Escape closes without changing
/// the selection. A typed character, while open, moves the highlight to the
/// option it starts.
final class _PickerMenuHandler: PersistedFocusable {
    var focusID: String

    /// ``PersistedFocusable``: answers to `focusID` from now on.
    func repoint(focusID: String) { self.focusID = focusID }

    var selection: Binding<AnyHashable>

    /// The options' values, in order (``adopt(itemValues:disabled:)``).
    private(set) var itemValues: [AnyHashable]

    /// The options that cannot be chosen: `.selectionDisabled(_:)`.
    private(set) var disabledIndices: Set<Int> = []

    /// The options that can, which are all the ``highlight`` counts.
    private var choosable: [Int]

    var canBeFocused: Bool

    /// Whether the drop-down list is currently expanded — drawn, which is what
    /// the dispatcher takes it to mean: never left `true` with no options,
    /// which the render closes (`_PickerMenuCore.resolveHandler`).
    var isOpen: Bool = false {
        didSet {
            guard oldValue != isOpen else { return }
            lastBoundPresented = isOpen
            if let presentedBinding, presentedBinding.wrappedValue != isOpen {
                presentedBinding.wrappedValue = isOpen
            }
        }
    }

    /// The picker's `isPresented:` binding, as of the latest render pass.
    var presentedBinding: Binding<Bool>?

    /// The last value synced with ``presentedBinding``.
    var lastBoundPresented: Bool?

    /// The highlighted option while the drop-down is open, and every gesture
    /// that moves it — shared with the pop-up `Menu` and the combo box, so all
    /// three answer the same key with the same movement. See
    /// ``MenuHighlight/pickerDropDown()`` for why this one wraps and the others
    /// do not.
    let highlight = MenuHighlight.pickerDropDown()

    /// The highlighted option's index among all of them. `nil` only where none
    /// can be chosen: the list is all there is in a drop-down, so something in
    /// it is always current.
    var highlightedIndex: Int? {
        get { highlight.ordinal.flatMap { choosable.indices.contains($0) ? choosable[$0] : nil } }
        set { highlight.move(to: newValue.flatMap { choosable.firstIndex(of: $0) }) }
    }

    /// How many options a Shift-accelerated Up/Down jumps in the open drop-down.
    /// Synced from `environment.shiftStepMultiplier` during render (default 5);
    /// a plain arrow moves one. See ``View/shiftStepMultiplier(_:)``.
    var shiftStepMultiplier: Int = 5

    /// Each option's label as drawn, by option ordinal, synced by the render.
    var drawnOptionLabels: [String] = [] {
        didSet { titles = nil }
    }

    /// What a typed prefix finds an option by (``TypeSelectBuffer/title(ofDrawn:)``),
    /// by option ordinal: made from ``drawnOptionLabels`` on the first typed
    /// character after a render rather than by every render, open or closed,
    /// which stripped every label of a closed picker each frame for nothing.
    var optionTexts: [String] {
        if let titles { return titles }
        let made = drawnOptionLabels.map(TypeSelectBuffer.title(ofDrawn:))
        titles = made
        return made
    }

    private var titles: [String]?

    /// What has been typed to find an option, while the drop-down is open.
    private var typeSelected = TypeSelectBuffer()

    /// Takes, during render, for event time, whether a typed character finds
    /// an option (``EnvironmentValues/isTypeSelectEnabled``) and the clock a
    /// pause between two is measured on (`TypeSelectBuffer.sync(with:)`).
    func syncTypeSelect(with environment: EnvironmentValues) {
        typeSelected.sync(with: environment)
    }

    /// The drop-down's vertical scroll, when the option list is taller than the
    /// menu can show. `extent` = option count, `viewportHeight` = visible rows,
    /// `scrollOffset` = first visible option. Drives the menu's scrollbar (the
    /// shared ``ScrollbarRenderer`` machinery) and its wheel.
    let menuScroll = ScrollAxis()

    init(
        focusID: String,
        selection: Binding<AnyHashable>,
        itemValues: [AnyHashable],
        canBeFocused: Bool
    ) {
        self.focusID = focusID
        self.selection = selection
        self.itemValues = itemValues
        self.canBeFocused = canBeFocused
        choosable = Array(itemValues.indices)
        highlight.adopt(count: choosable.count)
        highlightSelection()
    }

    /// Takes this render's options, the highlight going with its option: to
    /// the option's new place, or, its option gone or no longer to be chosen,
    /// to the one now there. The highlight was a place alone, so an option
    /// that arrived above the highlighted one put Return on its neighbour.
    func adopt(itemValues newValues: [AnyHashable], disabled: Set<Int> = []) {
        guard newValues != itemValues || disabled != disabledIndices else { return }
        let place = highlightedIndex
        let value = place.map { itemValues[$0] }
        itemValues = newValues
        disabledIndices = disabled
        choosable = newValues.indices.filter { !disabled.contains($0) }
        highlight.adopt(count: choosable.count)
        guard let place, let value else {
            highlightSelection()
            return
        }
        // Its own place first, for options that repeat a value.
        let isUnmoved = newValues.indices.contains(place) && newValues[place] == value
        let ordinal = choosable(nearest: isUnmoved ? place : newValues.firstIndex(of: value) ?? place)
        // Moved only if it has: a move has the drop-down scroll to it.
        if ordinal != highlight.ordinal { highlight.move(to: ordinal) }
    }

    /// Highlights the selection's option, as the drop-down opens, or the
    /// first where nothing is selected.
    func highlightSelection() {
        highlight.move(to: choosable(nearest: itemValues.firstIndex(of: selection.wrappedValue) ?? 0))
    }

    /// The place among the ``choosable`` of the option at `index`, or of the
    /// nearest after it that can be chosen, or the last that can.
    private func choosable(nearest index: Int) -> Int? {
        choosable.firstIndex { $0 >= index } ?? (choosable.isEmpty ? nil : choosable.count - 1)
    }

    /// Highlights the option the pointer is over, if it can be chosen.
    func point(at index: Int) {
        if let ordinal = choosable.firstIndex(of: index) { highlight.point(at: ordinal) }
    }

    func onFocusLost() {
        // Closing on focus loss keeps the drop-down from lingering over
        // unrelated content once the user tabs away.
        isOpen = false
        if itemValues.contains(selection.wrappedValue) { highlightSelection() }
    }

    func handleKeyEvent(_ event: KeyEvent) -> Bool {
        guard !itemValues.isEmpty else { return false }

        guard isOpen else {
            // Closed: only Enter/Space (or a click) open the drop-down —
            // matching SwiftUI. Tab and the arrow keys must fall through to
            // focus navigation.
            guard event.key == .enter || event.key == .space else { return false }
            highlightSelection()
            // A pointer resting over the drop-down takes no row until it moves.
            highlight.noteOpened(byKeyboard: true)
            isOpen = true
            return true
        }

        // The arrows and the jump keys, through the walk every menu in TUI
        // shares — Home/End/Page and Shift-accelerated Up/Down included, with a
        // page being a page of the SCROLLING drop-down rather than of the whole
        // option list.
        if highlight.handle(
            event, multiplier: shiftStepMultiplier,
            pageSize: max(1, menuScroll.viewportHeight))
        {
            return true
        }

        switch event.key {
        case .enter, .space:
            // Nothing to choose where every option is disabled.
            guard let highlightedIndex else { return true }
            selection.wrappedValue = itemValues[highlightedIndex]
            isOpen = false
            return true
        case .escape:
            isOpen = false
            return true
        case .tab, .f7:
            // Close, but let the focus system move on to the next view.
            isOpen = false
            return false
        default:
            // `.typeSelectDisabled()`: a character type select would have
            // taken goes on to the next handler, as though the drop-down
            // were not open — a page's bare shortcut, a status-bar item.
            if !typeSelected.isEnabled, TypeSelectBuffer.takes(event) { return false }
            // A typed character moves the highlight to the option it starts
            // (type select), as an open macOS pop-up button's menu does; no
            // bare-key binding hears it (`TypeSelectingFocusHandler`).
            if typeSelected.take(event),
                let match = TypeSelectBuffer.match(
                    typeSelected.prefix, count: choosable.count, current: highlight.ordinal,
                    text: { [choosable] in optionTexts.indices.contains(choosable[$0]) ? optionTexts[choosable[$0]] : nil })
            {
                highlight.move(to: match)
            }
            // While open the picker is modal: swallow everything else.
            return true
        }
    }
}

extension _PickerMenuHandler: TypeSelectingFocusHandler {
    /// Only while open: a closed picker takes no characters, so a bare-key
    /// binding still has them then. Nor an open one where
    /// `.typeSelectDisabled()` turned type select off.
    var takesTypedCharacters: Bool { isOpen && typeSelected.isEnabled }

    var isTypingPrefix: Bool { !typeSelected.burstHasEnded }
}
