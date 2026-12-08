//  🖥️ TUI — A Terminal UI framework for Swift
//  GraphicalDatePickerStyle.swift
//
//  The graphical date picker: a month calendar to pick the day from, and the
//  time field under it when the picker shows the time.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

/// A date picker style that displays an interactive calendar.
///
/// ```
///  ◀   October 2026   ▶
///  Mo Tu We Th Fr Sa Su
///            1  2  3  4
///   5  6  7  8  9 10 11
///   …
/// ```
///
/// One focus stop. Left and Right move the selection a day, Up and Down a
/// week, Page Up and Page Down a month, Home and End to the month's first and
/// last day; a click picks a day, and ◀ and ▶ turn the month shown. The
/// selection keeps its time of day and stays within the picker's range, whose
/// days outside it are dimmed. A picker that shows the time has the hour and
/// minute field under the calendar; SwiftUI draws a clock there.
nonisolated public struct GraphicalDatePickerStyle: BuiltInDatePickerStyle, Equatable, Sendable {
    /// Creates a graphical date picker style.
    public init() {}

    @MainActor public func makeBody(configuration: Configuration) -> some View {
        _GraphicalDatePicker(configuration: configuration)
    }
}

extension DatePickerStyle where Self == GraphicalDatePickerStyle {
    /// A date picker style that displays an interactive calendar.
    public static var graphical: GraphicalDatePickerStyle { GraphicalDatePickerStyle() }
}

/// The calendar, its label above it, and the time field under it.
struct _GraphicalDatePicker: View {
    let configuration: DatePickerStyleConfiguration
    var focusID: String?
    var isDisabled = false

    var body: some View {
        let components = configuration.displayedComponents
        // The label names the calendar, or the time where there is none
        // (`_LabelledControlRow`).
        _LabelledControlRow {
            VStack(alignment: .leading, spacing: 0) {
                _CollapsingLabel(label: configuration.label, controlDisabled: isDisabled)
                if components.contains(.date) {
                    _DatePickerCalendarCore(
                        selection: configuration.$selection, range: configuration.range,
                        focusID: focusID, isDisabled: isDisabled)
                }
                if components.contains(.hourAndMinute) {
                    _DatePickerCore(
                        selection: configuration.$selection, range: configuration.range,
                        displayedComponents: .hourAndMinute, focusID: nil, isDisabled: isDisabled)
                }
            }
        }
    }
}

// MARK: - Handler

/// The calendar's focus stop: moves the selection by day, week and month, and
/// keeps the month shown.
final class _DatePickerCalendarHandler: PersistedFocusable {
    var focusID: String

    /// ``PersistedFocusable``: answers to `focusID` from now on.
    func repoint(focusID: String) { self.focusID = focusID }

    var canBeFocused = true
    var selection: Binding<Date>
    var range: ClosedRange<Date>?
    var calendar: Calendar

    /// What Return does: a `.compact` picker's calendar closes. `nil` — Return
    /// goes on to the page — for a `.graphical` picker's. Re-set every render.
    var onReturn: (() -> Void)?

    /// The first day of the month shown, which ◀ and ▶ turn without moving the
    /// selection; a selection moved into another month, by this calendar or by
    /// anything else (`followSelection()`), brings it along.
    var displayedMonth: Date

    init(focusID: String, selection: Binding<Date>, range: ClosedRange<Date>?, calendar: Calendar) {
        self.focusID = focusID
        self.selection = selection
        self.range = range
        self.calendar = calendar
        self.displayedMonth = Self.startOfMonth(selection.wrappedValue, in: calendar)
    }

    static func startOfMonth(_ date: Date, in calendar: Calendar) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? date
    }

    func handleKeyEvent(_ event: KeyEvent) -> Bool {
        let current = selection.wrappedValue
        switch event.key {
        case .left: select(calendar.date(byAdding: .day, value: -1, to: current))
        case .right: select(calendar.date(byAdding: .day, value: 1, to: current))
        case .up: select(calendar.date(byAdding: .day, value: -7, to: current))
        case .down: select(calendar.date(byAdding: .day, value: 7, to: current))
        case .pageUp: select(calendar.date(byAdding: .month, value: -1, to: current))
        case .pageDown: select(calendar.date(byAdding: .month, value: 1, to: current))
        case .enter:
            guard let onReturn else { return false }
            onReturn()
        case .home: select(calendar.dateInterval(of: .month, for: current)?.start.keepingTime(of: current, in: calendar))
        case .end:
            let last = calendar.dateInterval(of: .month, for: current).flatMap {
                calendar.date(byAdding: .day, value: -1, to: $0.end)
            }
            select(last?.keepingTime(of: current, in: calendar))
        default: return false
        }
        return true
    }

    /// Selects `date`, clamped to the range, and shows its month.
    func select(_ date: Date?) {
        guard let date else { return }
        let clamped = range.map { min(max(date, $0.lowerBound), $0.upperBound) } ?? date
        selection.wrappedValue = clamped
        displayedMonth = Self.startOfMonth(clamped, in: calendar)
        // Seen: a ◀ or ▶ before the next frame turns from here, not back to it.
        lastSeenSelection = clamped
    }

    /// Picks `day` of the month shown, keeping the selection's time of day.
    func pick(day: Date) {
        select(day.keepingTime(of: selection.wrappedValue, in: calendar))
    }

    /// Shows the month `delta` months from the one shown.
    func turn(by delta: Int) {
        if let month = calendar.date(byAdding: .month, value: delta, to: displayedMonth) {
            displayedMonth = month
        }
    }

    /// The selection the last frame drew, or this calendar last chose.
    private var lastSeenSelection: Date?

    /// Shows the selection's month when something other than this calendar
    /// moved it since the last frame — a date field beside it, or the app — as
    /// SwiftUI's calendar follows its binding. Without it the calendar went on
    /// showing a month the selected day was not in. A month turned by ◀ and ▶
    /// is kept while the selection stays where it was. Called every frame.
    func followSelection() {
        let current = selection.wrappedValue
        defer { lastSeenSelection = current }
        guard let lastSeenSelection, lastSeenSelection != current else { return }
        displayedMonth = Self.startOfMonth(current, in: calendar)
    }
}

extension Date {
    /// This date's day with `other`'s time of day.
    func keepingTime(of other: Date, in calendar: Calendar) -> Date {
        let time = calendar.dateComponents([.hour, .minute, .second, .nanosecond], from: other)
        var day = calendar.dateComponents([.era, .year, .month, .day], from: self)
        day.hour = time.hour
        day.minute = time.minute
        day.second = time.second
        day.nanosecond = time.nanosecond
        return calendar.date(from: day) ?? self
    }
}

// MARK: - Core

/// `StateStorage` property indices for ``_DatePickerCalendarCore``.
private enum DatePickerCalendarStateIndex {
    static let focusID = 0
    static let handler = 1
    /// Whether a calendar that takes the focus as it appears has taken it.
    static let hasTakenFocus = 2
    /// The calendar's undo (``ControlValueUndo``): a run of moves is one step.
    static let undo = 3
}

/// Draws the month shown and registers the calendar's focus stop and click
/// targets.
struct _DatePickerCalendarCore: View, Renderable, Layoutable {
    let selection: Binding<Date>
    let range: ClosedRange<Date>?
    let focusID: String?
    let isDisabled: Bool

    /// What Return does on the calendar, if anything — a `.compact` picker's
    /// closes it.
    var onReturn: (() -> Void)?

    /// Whether the calendar takes the focus the first time it is drawn — a
    /// `.compact` picker's, which appears in a popover because the keys asked
    /// for it, and whose popover would otherwise wait for a first key to find
    /// it. Each opening draws it anew, so each takes the focus.
    var takesFocusOnAppear = false

    var body: Never {
        fatalError("_DatePickerCalendarCore renders via Renderable")
    }

    private typealias StateIndex = DatePickerCalendarStateIndex

    /// Seven days of three cells, and a header, the weekday row and six weeks —
    /// six whatever the month, so turning it never changes the height.
    static let width = 21
    static let height = 8

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        ViewSize.fixed(Self.width, Self.height)
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        var calendar = context.environment.calendar
        calendar.timeZone = context.environment.timeZone
        // The names, the first weekday and the weekend are `\.locale`'s, as
        // SwiftUI's calendar's are whatever `\.calendar`'s own locale says: its
        // picker takes `\.calendar` with the locale replaced (measured,
        // `Tools/SwiftUIProbes/Calendar and clock locales (H-74)/calendar.out`).
        // The setter keeps a first weekday set on the calendar explicitly, as
        // SwiftUI's does. Not "the calendar's locale unless it is the system's":
        // SwiftUI never asks, and an app asking for the system's language in a
        // subtree of another would not be told apart.
        calendar.locale = context.environment.locale
        let isDisabled = self.isDisabled || !context.environment.isEnabled
        let persistedFocusID = FocusRegistration.persistFocusID(
            context: context, explicitFocusID: focusID, defaultPrefix: "calendar",
            propertyIndex: StateIndex.focusID)
        let handler = handler(focusID: persistedFocusID, calendar: calendar, context: context)
        handler.canBeFocused = !isDisabled
        FocusRegistration.register(context: context, handler: handler, focusID: persistedFocusID)
        if takesFocusOnAppear, !isDisabled {
            takeFocusOnce(focusID: persistedFocusID, context: context)
        }
        let isFocused = context.indicatesFocus(
            FocusRegistration.isFocused(context: context, focusID: persistedFocusID))

        let palette = context.environment.palette
        let month = handler.displayedMonth
        let legibility = context.environment.legibilityWeight
        var lines = [
            header(
                month: month, isFocused: isFocused, legibility: legibility, calendar: calendar, palette: palette,
                spelling: context.textSpelling)
        ]
        // The weekdays and the days are all text, so under a bold legibility
        // weight each line of them is drawn a tier heavier, whole.
        var grid = [weekdayRow(calendar: calendar, palette: palette, spelling: context.textSpelling)]
        let days = monthGrid(month: month, calendar: calendar)
        var marks = DayMarks(
            selection: selection.wrappedValue, range: range, today: context.liveFrameDate, calendar: calendar,
            pastDays: context.environment.datePickerDistinguishesPastDays)
        let selectedFill = isDisabled ? palette.foregroundTertiary : palette.accent
        marks.reversesSelection =
            ColorDepth.current == .noColor
            || context.drawsAsResting(selectedFill.opaqueSpelling, palette.background.opaqueSpelling)
        let weekend = weekendColumns(days, calendar: calendar, environment: context.environment)
        for week in 0..<6 {
            grid.append(
                (0..<7).map { column in
                    dayCell(
                        days[week * 7 + column], isWeekend: weekend[column], isDisabled: isDisabled, marks: marks,
                        calendar: calendar, palette: palette)
                }.joined())
        }
        lines += legibility.drawsPlainBold ? grid.map(ANSIRenderer.applyPersistentBold) : grid
        var buffer = FrameBuffer(lines: lines)
        if !isDisabled, !context.isMeasuring {
            attachMouseHandler(to: &buffer, handler: handler, days: days, focusID: persistedFocusID, context: context)
        }
        return buffer
    }

    /// Focuses the calendar on the first frame that draws it, and never again
    /// while it stays drawn.
    private func takeFocusOnce(focusID: String, context: RenderContext) {
        guard !context.isMeasuring, let storage = context.stateStorage,
            let focusManager = context.environment.focusManager
        else { return }
        // A side effect of drawing, which a memo serving this frame must not skip.
        context.environment.volatileReadTracker?.recordRenderSideEffect()
        let taken: StateBox<Bool> = storage.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.hasTakenFocus),
            default: false)
        guard !taken.value else { return }
        taken.value = true
        focusManager.focus(id: focusID)
    }

    private func handler(
        focusID: String, calendar: Calendar, context: RenderContext
    ) -> _DatePickerCalendarHandler {
        let box: StateBox<_DatePickerCalendarHandler> = context.stateStorage!.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.handler),
            default: _DatePickerCalendarHandler(
                focusID: focusID, selection: selection, range: range, calendar: calendar))
        let handler = box.value
        // Every field the view declares, every frame: a persisted handler keeps
        // the values of the frame that made it otherwise.
        // A person's picks are steps in the app's undo manager, a run of moves
        // one step, as the grids of a colour picker make them.
        handler.selection = context.undoable(selection, coalescing: true, propertyIndex: StateIndex.undo)
        handler.range = range
        handler.calendar = calendar
        handler.onReturn = onReturn
        handler.followSelection()
        return handler
    }

    // MARK: Drawing

    /// ` ◀   October 2026   ▶`: the month centred between the two arrows, spelled
    /// as a `Text` would be (`spelling`), since it is drawn here.
    private func header(
        month: Date, isFocused: Bool, legibility: LegibilityWeight?, calendar: Calendar, palette: any Palette,
        spelling: TextSpelling
    ) -> String {
        let title = TextTransliteration.spelled(
            CalendarMonthTitle.title(of: month, calendar: calendar, locale: calendar.locale ?? .current), as: spelling)
        // Cut and centred in cells, not characters: "2026年10月" is eight
        // characters and ten cells.
        let inner = Self.width - 4
        let (fitted, fittedWidth) = title.ansiAwarePrefixWithWidth(visibleCount: inner)
        let left = (inner - fittedWidth) / 2
        let titleText = String.spaces(left) + fitted
            + String.spaces(inner - left - fittedWidth)
        let arrow = (isFocused ? palette.accent : palette.foregroundSecondary).opaqueSpelling
        return ANSIRenderer.colorize(" \(TerminalSymbols.leftArrow)", foreground: arrow)
            + ANSIRenderer.colorize(
                titleText, foreground: palette.foreground.opaqueSpelling,
                bold: legibility.applied(bold: isFocused, faint: false).bold)
            + ANSIRenderer.colorize("\(TerminalSymbols.rightArrow) ", foreground: arrow)
    }

    /// The weekday initials, starting on the calendar's first weekday, spelled
    /// as `spelling` says before they are cut to two cells.
    ///
    /// Cut and padded in cells, not characters, so each column is the day
    /// grid's three: "日" is one character and two cells. Where the cut short
    /// symbols do not tell the days apart, the very short ones are used:
    /// Chinese "周日" and "周一" both cut to "周", where the very short ones are
    /// "日" and "一". English "Mon" and "Tue" cut to "Mo" and "Tu" and stay.
    private func weekdayRow(calendar: Calendar, palette: any Palette, spelling: TextSpelling) -> String {
        let veryShort: [String] = calendar.veryShortStandaloneWeekdaySymbols
        let symbols: [String] = veryShort.isEmpty
            ? calendar.shortWeekdaySymbols : calendar.shortStandaloneWeekdaySymbols
        let first: Int = calendar.firstWeekday - 1
        let count: Int = symbols.count
        func initials(_ names: [String]) -> [(initial: String, width: Int)] {
            (0..<7).map { (offset: Int) -> (initial: String, width: Int) in
                let name: String = TextTransliteration.spelled(names[(first + offset) % names.count], as: spelling)
                let (initial, width) = name.ansiAwarePrefixWithWidth(visibleCount: 2)
                return (initial, width)
            }
        }
        var cut = initials(symbols)
        if Set(cut.map(\.initial)).count < cut.count, veryShort.count == count {
            cut = initials(veryShort)
        }
        let cells: [String] = cut.map { " " + $0.initial + String.spaces(2 - $0.width) }
        let text: String = cells.joined()
        return ANSIRenderer.colorize(text, foreground: palette.foregroundTertiary.opaqueSpelling)
    }

    /// The 42 cells of six weeks, starting on the week of the month's first
    /// day; `nil` for a cell outside the month.
    private func monthGrid(month: Date, calendar: Calendar) -> [Date?] {
        let weekday = calendar.component(.weekday, from: month)
        let leading = (weekday - calendar.firstWeekday + 7) % 7
        let count = calendar.range(of: .day, in: .month, for: month)?.count ?? 30
        return (0..<42).map { cell in
            let day = cell - leading
            guard day >= 0, day < count else { return nil }
            return calendar.date(byAdding: .day, value: day, to: month)
        }
    }

    /// Which of the grid's seven columns are the weekend's days, by
    /// `\.locale` (the calendar is given it) — all `false` where the environment does not ask
    /// (``EnvironmentValues/datePickerDistinguishesWeekends``). Asked once a
    /// column, of any day in it: a column is one weekday.
    private func weekendColumns(_ days: [Date?], calendar: Calendar, environment: EnvironmentValues) -> [Bool] {
        guard environment.datePickerDistinguishesWeekends else { return Array(repeating: false, count: 7) }
        return (0..<7).map { column in
            let day = stride(from: column, to: days.count, by: 7).lazy.compactMap { days[$0] }.first
            return day.map(calendar.isDateInWeekend) ?? false
        }
    }

    // Profiled 2026-10-26: `Calendar.compare` and `dateInterval(of:for:)`
    // 5.4–5.5% of a frame of the Stress `pickers` scenario.
    /// The days a cell is compared with, each reduced to the start of its day
    /// once a frame rather than once a cell: the selected day, today, and the
    /// first day in range.
    ///
    /// Asked of each of 42 cells, `isDate(_:inSameDayAs:)`, `isDateInToday(_:)`
    /// and `startOfDay(for:)` on the range were five calendar computations a
    /// cell, every frame a calendar was drawn. Two dates are in the same day exactly when their days start
    /// at the same instant, so a cell now costs one `startOfDay(for:)`.
    private struct DayMarks {
        let selected: Date
        let today: Date
        /// The range's first day's start, and its last instant as given.
        let range: (start: Date, end: Date)?
        /// Whether a day before today is drawn faint
        /// (``EnvironmentValues/datePickerDistinguishesPastDays``).
        let pastDays: Bool
        /// Whether the selected day is reversed rather than filled: its fill
        /// draws as the page where there is no colour, or where the terminal's
        /// depth rounds it onto the page, and no cell then said which day was
        /// chosen, nor where the arrows had moved it.
        var reversesSelection = false

        /// - Parameter now: The frame's date (`RenderContext.liveFrameDate`),
        ///   as a `TimelineView` reads it: the wall clock in a running app,
        ///   and a `TestApp`'s `date` in a test. Read off the machine's clock,
        ///   a test's picture of a fixed month changed on the days the real
        ///   date fell in it.
        init(selection: Date, range: ClosedRange<Date>?, today now: Date, calendar: Calendar, pastDays: Bool) {
            selected = calendar.startOfDay(for: selection)
            today = calendar.startOfDay(for: now)
            self.range = range.map { (calendar.startOfDay(for: $0.lowerBound), $0.upperBound) }
            self.pastDays = pastDays
        }
    }

    // See `Colour-only cues audit (2026-11)`.
    /// One day: its number in three cells, the selected day in the accent
    /// (reversed where that fill would not show, `DayMarks.reversesSelection`),
    /// today in the accent's ink and bold, a day out of range dimmed, the
    /// weekend's in the secondary text colour, and a day gone by faint where
    /// asked.
    ///
    /// Today is bold as well as in the accent because the accent alone was a
    /// difference of hue, which colour-vision deficiency loses, and at no
    /// colour it was no difference at all.
    private func dayCell(
        _ day: Date?, isWeekend: Bool, isDisabled: Bool, marks: DayMarks, calendar: Calendar, palette: any Palette
    ) -> String {
        guard let day else { return "   " }
        let number = calendar.component(.day, from: day)
        let text = (number < 10 ? "  " : " ") + String(number)
        let inRange = marks.range.map { range in day >= range.start && day <= range.end } ?? true
        let dayStart = calendar.startOfDay(for: day)
        if dayStart == marks.selected {
            if marks.reversesSelection {
                // The palette's pair beside the 7, never a bare one, which
                // would exchange whatever colours a reset left in force.
                var style = TextStyle()
                style.isInverted = true
                style.foregroundColor = palette.foreground.opaqueSpelling
                style.backgroundColor = palette.background.opaqueSpelling
                return " " + ANSIRenderer.render(String(text.dropFirst()), with: style.resolved(with: palette))
            }
            let fill = isDisabled ? palette.foregroundTertiary : palette.accent
            return " " + ANSIRenderer.colorize(
                String(text.dropFirst()), foreground: palette.background.opaqueSpelling,
                background: fill.opaqueSpelling)
        }
        guard inRange, !isDisabled else {
            return ANSIRenderer.colorize(text, foreground: palette.foregroundTertiary.opaqueSpelling)
        }
        let isToday = dayStart == marks.today
        let ink: Color = isToday ? palette.accent : isWeekend ? palette.foregroundSecondary : palette.foreground
        return ANSIRenderer.colorize(
            text, foreground: ink.opaqueSpelling, bold: isToday, faint: marks.pastDays && dayStart < marks.today)
    }

    // MARK: Mouse

    /// Clicks on ◀ and ▶ turn the month; a click on a day in range picks it.
    private func attachMouseHandler(
        to buffer: inout FrameBuffer, handler: _DatePickerCalendarHandler, days: [Date?], focusID: String,
        context: RenderContext
    ) {
        guard let dispatcher = context.environment.mouseEventDispatcher else { return }
        let focusManager = context.environment.focusManager
        let range = self.range
        let calendar = handler.calendar
        let handlerID = dispatcher.register(in: context) { event in
            guard event.button == .left, event.phase == .released else {
                return event.button == .left && event.phase == .pressed
            }
            focusManager?.focus(id: focusID)
            if event.y == 0 {
                if event.x <= 2 { handler.turn(by: -1) }
                if event.x >= Self.width - 3 { handler.turn(by: 1) }
                return true
            }
            guard event.y >= 2, event.x >= 0, event.x < Self.width else { return true }
            let cell = (event.y - 2) * 7 + event.x / 3
            guard days.indices.contains(cell), let day = days[cell] else { return true }
            if let range, day < calendar.startOfDay(for: range.lowerBound) || day > range.upperBound {
                return true
            }
            handler.pick(day: day)
            return true
        }
        // A click: a release off the calendar picks nothing (decisions B89).
        dispatcher.fileClickRecognizer(.plain, for: handlerID, in: context)
        buffer.hitTestRegions.append(
            HitTestRegion(
                offsetX: 0, offsetY: 0, width: Self.width, height: Self.height,
                handlerID: handlerID, focusID: focusID))
    }
}
