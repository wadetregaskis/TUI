//  🖥️ TUI — A Terminal UI framework for Swift
//  DatePickerHandler.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUICore
import TUIFoundation

// MARK: - Date Picker Handler

/// The focus/keyboard behaviour behind ``DatePicker``, persisted across renders
/// so the active component and any half-typed digits survive re-render.
///
/// Left/Right move between components; Up/Down adjust the active component ±1
/// and Page Up/Down by its coarse step (``DateFieldModel/pageStep(_:)``);
/// Home/End send it to the ends of its own range; typing digits sets it and
/// auto-advances when full, a year only once it is whole (``heldYear``). Tab and Escape are not consumed, so focus can
/// leave the control; nor is Enter, except by a `.compact` picker, whose Enter
/// opens its calendar. All calendar math is delegated to the value-type
/// ``DateFieldModel``.
final class DatePickerHandler: PersistedFocusable {
    var focusID: String

    /// ``PersistedFocusable``: answers to `focusID` from now on.
    func repoint(focusID: String) { self.focusID = focusID }

    var canBeFocused: Bool
    var selection: Binding<Date>
    var model: DateFieldModel

    // SwiftUI's picker, shown with a date before its range, writes nothing:
    // `Tools/SwiftUIProbes/Date picker out of its range/pickerrange.swift`
    // (hosted in no window).
    /// The date the field shows, and the one an edit starts from: the bound
    /// date, held within the `in:` range.
    ///
    /// Read, never written back. The field used to write the held date to the
    /// binding as it drew, and again when it took the focus. Under the common
    /// `in: Date()...`, whose bound is later at every evaluation, each frame
    /// wrote, each write asked for another frame, and the app's date crept
    /// forward with the clock while the picker was merely on screen. Only an
    /// edit writes, as in SwiftUI, and it starts from what the field shows.
    var shownDate: Date { model.clamp(selection.wrappedValue) }

    /// The index (into `model.orderedKinds()`) of the component being edited.
    ///
    /// Moving it abandons any digits half-typed into the component it leaves,
    /// whoever moves it — the keys, the wheel, a click — so the next digit
    /// starts a fresh number in the new one. A click wrote it directly and
    /// left the buffer, so "2" into the year, a click on the month and "5"
    /// made the month 25. Writing the same index (the render's clamp) keeps
    /// the digits.
    var activeIndex = 0 {
        didSet { if activeIndex != oldValue { digitBuffer = "" } }
    }

    /// What Return does on this field, if anything: a `.compact` picker opens
    /// its calendar. Re-set by every render.
    var onActivate: (() -> Void)?

    /// Digits typed into the active component before it auto-advances. All but
    /// a year's are written to the date as they come.
    private var digitBuffer = "" {
        didSet {
            if digitBuffer.isEmpty {
                typingBase = nil
                lastTypedDate = nil
            }
        }
    }

    /// The date as it was before the first of the ``digitBuffer``'s digits:
    /// what each partial value is applied to, so only the component being
    /// typed changes. Applied to the date the previous digit wrote instead,
    /// the first digit of a day damaged it for the second: "31" in a month of
    /// 30 days, or a range's floor taken for the date.
    /// `nil` while no digits are pending.
    private var typingBase: Date?

    /// The bound date right after the most recent digit, used to
    /// detect external `selection` mutations that should reset `digitBuffer`
    /// and discard the stale `typingBase`.
    private var lastTypedDate: Date?

    /// The digits of a year not yet whole, as its field shows them (`0020`
    /// after "20"), or `nil` where none are held.
    ///
    /// Held, not written: "20" on the way to "2027" is no year the person
    /// means, and written, it was the date of a field left there.
    var heldYear: String? {
        guard !digitBuffer.isEmpty, activeKind == .year, digitBuffer.count < yearDigits else { return nil }
        return String(repeating: "0", count: max(0, model.width(.year) - digitBuffer.count)) + digitBuffer
    }

    /// How many digits make a year whole: as many as the year being replaced
    /// has, up to the field's four. So a Gregorian year takes four and one of
    /// an era that is young yet, Reiwa 8, is written from the first.
    private var yearDigits: Int {
        let year = String(model.value(.year, of: typingBase ?? shownDate))
        return min(model.width(.year), year.count)
    }

    init(focusID: String, selection: Binding<Date>, model: DateFieldModel, canBeFocused: Bool = true) {
        self.focusID = focusID
        self.selection = selection
        self.model = model
        self.canBeFocused = canBeFocused
    }

    /// The editable components, in order.
    var kinds: [DateFieldModel.Kind] { model.orderedKinds() }

    /// The component currently being edited.
    var activeKind: DateFieldModel.Kind {
        let kinds = self.kinds
        return kinds[min(max(0, activeIndex), kinds.count - 1)]
    }

    func handleKeyEvent(_ event: KeyEvent) -> Bool {
        switch event.key {
        case .left:
            activeIndex = max(0, activeIndex - 1)
            digitBuffer = ""
            return true
        case .right:
            activeIndex = min(kinds.count - 1, activeIndex + 1)
            digitBuffer = ""
            return true
        case .up:
            selection.wrappedValue = model.adjusted(date: shownDate, kind: activeKind, by: 1)
            digitBuffer = ""
            return true
        case .down:
            selection.wrappedValue = model.adjusted(date: shownDate, kind: activeKind, by: -1)
            digitBuffer = ""
            return true
        case .pageUp:
            adjust(by: model.pageStep(activeKind))
            return true
        case .pageDown:
            adjust(by: -model.pageStep(activeKind))
            return true
        case .home:
            jump(to: \.lowerBound)
            return true
        case .end:
            jump(to: \.upperBound)
            return true
        case .enter:
            // A `.compact` picker's Return opens its calendar; any other
            // field's goes on to the page.
            guard let onActivate else { return false }
            digitBuffer = ""
            // The calendar takes the keys only once it is drawn: noted, so a
            // key read right behind this one waits for that frame and goes to
            // the calendar, not to this field, whose arrows change the date.
            AmbientApp.renderState?.noteControlActivated()
            onActivate()
            return true
        case .character(let character):
            // Not `where`-guarded: the digit test and the digit's VALUE are one
            // question, and asking it twice is what let the two answers drift.
            // A Control or Option chord on a digit is some other binding's.
            guard !event.ctrl, !event.alt, let digit = character.positionalDigitValue else { return false }
            typeDigit(digit)
            return true
        default:
            // Tab, Escape and everything else propagate so focus can leave.
            return false
        }
    }

    /// Moves the active component by `delta`, wrapping within the field exactly
    /// as Up/Down do — Page Up from December is March, not next year.
    ///
    /// Shared by Up/Down, Page Up/Down and the mouse wheel, so all three clear a
    /// half-typed digit the same way.
    func adjust(by delta: Int) {
        selection.wrappedValue = model.adjusted(date: shownDate, kind: activeKind, by: delta)
        digitBuffer = ""
    }

    /// Sends the active component to one end of its own range (Home/End), the
    /// same move `Slider`/`Stepper` make for those keys.
    private func jump(to bound: KeyPath<ClosedRange<Int>, Int>) {
        let kind = activeKind
        let shown = shownDate
        let bounds = model.fieldBounds(kind, of: shown)
        selection.wrappedValue = model.setting(date: shown, kind: kind, to: bounds[keyPath: bound])
        digitBuffer = ""
    }

    /// Updates the handler's model for a render pass and clears any in-flight
    /// partial digits if the active component kind, calendar, or bound date
    /// changed underneath them.
    func sync(model: DateFieldModel, currentDate: Date) {
        let previousKind = kinds.isEmpty ? nil : activeKind
        let calendarChanged = self.model.calendar != model.calendar
        self.model = model
        activeIndex = min(max(0, activeIndex), max(0, kinds.count - 1))
        let currentKind = kinds.isEmpty ? nil : activeKind
        if currentKind != previousKind || calendarChanged
            || (!digitBuffer.isEmpty && lastTypedDate != currentDate)
        {
            digitBuffer = ""
        }
    }

    private func typeDigit(_ digit: Int) {
        if !digitBuffer.isEmpty, let lastTypedDate, selection.wrappedValue != lastTypedDate {
            digitBuffer = ""
        }
        let base = typingBase ?? shownDate
        digitBuffer += String(digit)
        typingBase = base
        // Every character in the buffer is an ASCII digit that `String(digit)`
        // wrote, and the buffer is cleared once it reaches `model.width(kind)`,
        // so this parse can neither fail nor overflow.
        let raw = Int(digitBuffer) ?? 0
        let kind = activeKind
        if heldYear == nil { selection.wrappedValue = model.setting(date: base, kind: kind, to: raw) }
        lastTypedDate = selection.wrappedValue
        // Advance once the component is full (max digits typed).
        if digitBuffer.count >= model.width(kind) {
            digitBuffer = ""
            if activeIndex < kinds.count - 1 { activeIndex += 1 }
        }
    }

    func onFocusReceived() {
        digitBuffer = ""
    }

    func onFocusLost() {
        digitBuffer = ""
    }
}
