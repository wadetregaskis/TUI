//  🖥️ TUI — A Terminal UI framework for Swift
//  DatePickerStyle.swift
//
//  How a DatePicker draws — SwiftUI's open style protocol and its built-in
//  styles.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

// MARK: - Configuration

/// The properties of a date picker.
public struct DatePickerStyleConfiguration {
    /// A type-erased label of a date picker.
    nonisolated public struct Label: View {
        let content: AnyView

        @MainActor public var body: some View { content }
    }

    /// A description of the date picker.
    public let label: Label

    /// The date value being displayed and selected.
    @Binding public var selection: Date

    /// The oldest selectable date, or `nil` for none.
    public var minimumDate: Date?

    /// The most recent selectable date, or `nil` for none.
    public var maximumDate: Date?

    /// The date components the user is able to view and edit.
    public var displayedComponents: DatePickerComponents

    /// The bounds as the picker's core takes them.
    var range: ClosedRange<Date>? {
        guard minimumDate != nil || maximumDate != nil else { return nil }
        return (minimumDate ?? .distantPast)...(maximumDate ?? .distantFuture)
    }
}

// MARK: - Protocol

/// A look and a set of keys for date pickers, which you can give every date
/// picker in a part of your interface at once.
@preconcurrency @MainActor
public protocol DatePickerStyle {
    /// The type of view this style draws a date picker as.
    associatedtype Body: View

    /// Draws one date picker in this style.
    ///
    /// - Parameter configuration: The date picker's label, selection, range
    ///   and components.
    @MainActor @ViewBuilder
    func makeBody(configuration: Configuration) -> Body

    /// What this style is given to draw a date picker with.
    typealias Configuration = DatePickerStyleConfiguration
}

extension DatePickerStyle {
    /// This style's body, type-erased — opening the existential the
    /// environment holds.
    @MainActor
    func makeAnyBody(configuration: Configuration) -> AnyView {
        AnyView(makeBody(configuration: configuration))
    }
}

/// A built-in style the date picker draws itself, with its focus id and
/// disabled state, rather than through a body.
nonisolated protocol BuiltInDatePickerStyle: DatePickerStyle {}

/// The label and the editable field — what every field-shaped built-in draws.
struct _DatePickerField: View {
    let configuration: DatePickerStyleConfiguration
    var focusID: String?
    var isDisabled = false

    /// Whether this is a `.stepperField` picker, whose stepper
    /// ``View/datePickerShowsStepper(_:)`` can draw.
    var isStepperField = false

    /// What Return and a click on the field also do — a `.compact` picker's
    /// calendar opening — or `nil`.
    var onActivate: (() -> Void)?

    var body: some View {
        // `_CollapsingLabel` rather than the label and a stack gap: it is the
        // same "label, one separating space, or nothing at all" unit `Picker`,
        // `Slider` and `Stepper` use, and it is where `.labelsHidden()` is
        // honoured. Spacing 0 because the unit carries its own space.
        _LabelledControlRow {
            HStack(spacing: 0) {
                _CollapsingLabel(label: configuration.label, controlDisabled: isDisabled)
                _DatePickerCore(
                    selection: configuration.$selection, range: configuration.range,
                    displayedComponents: configuration.displayedComponents, focusID: focusID,
                    isDisabled: isDisabled, isStepperField: isStepperField, onActivate: onActivate)
            }
        }
    }
}

// MARK: - Built-in styles

/// The default style for date pickers: the editable field.
nonisolated public struct DefaultDatePickerStyle: BuiltInDatePickerStyle, Equatable, Sendable {
    /// Creates the default date picker style.
    public init() {}

    @MainActor public func makeBody(configuration: Configuration) -> some View {
        _DatePickerField(configuration: configuration)
    }
}

/// Shows the date as a row of components you edit in place.
///
/// Left and Right choose a component, Up and Down step it, and the mouse wheel
/// steps the component under the pointer.
nonisolated public struct FieldDatePickerStyle: BuiltInDatePickerStyle, Equatable, Sendable {
    /// Creates a field date picker style.
    public init() {}

    @MainActor public func makeBody(configuration: Configuration) -> some View {
        _DatePickerField(configuration: configuration)
    }
}

/// Shows the date as a row of components you edit in place, with an optional
/// stepper beside it for the chosen component.
///
/// The field steps its selected component with Up and Down, and the wheel the
/// component under the pointer, which is the stepper's job. The stepper itself
/// — `▲▼` after the field, each a click target — is drawn only where
/// ``View/datePickerShowsStepper(_:)`` asks for it: it costs three columns.
nonisolated public struct StepperFieldDatePickerStyle: BuiltInDatePickerStyle, Equatable, Sendable {
    /// Creates a stepper field date picker style.
    public init() {}

    @MainActor public func makeBody(configuration: Configuration) -> some View {
        _DatePickerField(configuration: configuration, isStepperField: true)
    }
}

/// Shows the date as a short line of text that opens a calendar.
///
/// The field, which Return or a click on its date opens the graphical
/// calendar from, in a popover under it — as macOS's compact picker opens its
/// calendar overlay. The calendar picks the day, the field's own keys still
/// edit every component, and Return or Escape closes the calendar again. A
/// click on the time chooses that component and opens nothing, as macOS's
/// separate time field does; a picker that shows only the time has no
/// calendar to open.
nonisolated public struct CompactDatePickerStyle: BuiltInDatePickerStyle, Equatable, Sendable {
    /// Creates a compact date picker style.
    public init() {}

    @MainActor public func makeBody(configuration: Configuration) -> some View {
        _CompactDatePicker(configuration: configuration)
    }
}

/// Non-observable box holding whether a compact date picker's calendar popover
/// is open, so disabling the picker can close it in `body` without triggering
/// state-mutation diagnostics or breaking row memoisation.
@MainActor
private final class CalendarOpenBox {
    var isOpen = false
}

/// A `.compact` date picker: the field, and the graphical calendar in a
/// popover that Return or a click on the field opens.
struct _CompactDatePicker: View {
    let configuration: DatePickerStyleConfiguration
    var focusID: String?
    var isDisabled = false

    @Environment(\.isEnabled) private var isEnabled

    /// Whether the calendar is open, paired with a revision counter that drives
    /// re-renders when opened or closed by user interaction.
    @State private var openBox = CalendarOpenBox()
    @State private var openRevision = 0

    var body: some View {
        _ = openRevision
        let disabled = isDisabled || !isEnabled
        if disabled { openBox.isOpen = false }
        let box = openBox
        let revision = $openRevision
        let showsCalendar = Binding<Bool>(
            get: { !disabled && box.isOpen },
            set: { newValue in
                let clamped = !disabled && newValue
                guard box.isOpen != clamped else { return }
                box.isOpen = clamped
                revision.wrappedValue &+= 1
            })
        // Only a picker with a date to pick has a calendar to open.
        let opens = configuration.displayedComponents.contains(.date) && !disabled
        // `View.popover`'s presenter, told the presentation is this view's own
        // state, so a closed calendar costs a memo holding the picker nothing
        // (`ownsPresentation`): every picker of this style carries one.
        return PopoverPresentationModifier(
            content: _DatePickerField(
                configuration: configuration, focusID: focusID, isDisabled: disabled,
                onActivate: opens ? { showsCalendar.wrappedValue = true } : nil),
            isPresented: showsCalendar,
            // The keys go straight to the calendar as it opens, and its
            // Return closes it on the day it is on.
            popover: _DatePickerCalendarCore(
                selection: configuration.$selection, range: configuration.range, focusID: nil,
                isDisabled: disabled, onReturn: { showsCalendar.wrappedValue = false },
                takesFocusOnAppear: true),
            attachmentAnchor: .rect(.bounds), arrowEdge: .bottom, ownsPresentation: true)
    }
}

extension DatePickerStyle where Self == DefaultDatePickerStyle {
    /// The default style for date pickers.
    public static var automatic: DefaultDatePickerStyle { DefaultDatePickerStyle() }
}

extension DatePickerStyle where Self == FieldDatePickerStyle {
    /// Shows the date as a row of components you edit in place.
    public static var field: FieldDatePickerStyle { FieldDatePickerStyle() }
}

extension DatePickerStyle where Self == StepperFieldDatePickerStyle {
    /// Shows the date as a row of components you edit in place, with an
    /// optional stepper beside it.
    public static var stepperField: StepperFieldDatePickerStyle { StepperFieldDatePickerStyle() }
}

extension DatePickerStyle where Self == CompactDatePickerStyle {
    /// Shows the date as a short line of text that opens a calendar.
    public static var compact: CompactDatePickerStyle { CompactDatePickerStyle() }
}

// MARK: - Environment

extension EnvironmentValues {
    private struct DatePickerStyleKey: EnvironmentKey {
        static var defaultValue: any DatePickerStyle { DefaultDatePickerStyle() }
    }

    /// The style date pickers in this environment draw with.
    var datePickerStyle: any DatePickerStyle {
        get { self[DatePickerStyleKey.self] }
        set { self[DatePickerStyleKey.self] = newValue }
    }
}

extension View {
    /// Draws every date picker inside this view in `style`.
    ///
    /// - Parameter style: How to draw the date pickers.
    /// - Returns: A view whose date pickers use `style`.
    nonisolated public func datePickerStyle<S: DatePickerStyle>(_ style: S) -> some View {
        environment(\.datePickerStyle, style)
    }
}
