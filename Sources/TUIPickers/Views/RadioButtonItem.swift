//  🖥️ TUI — A Terminal UI framework for Swift
//  RadioButtonItem.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation

// MARK: - Radio Button Orientation

/// Defines the layout direction of a radio button group.
public enum RadioButtonOrientation: Sendable {
    /// Items stacked vertically (default).
    case vertical

    /// Items arranged horizontally.
    case horizontal
}

// MARK: - Radio Button Item

/// A single option in a radio button group: a value, a label, and — optionally
/// — the controls that configure *that* option.
///
/// ```swift
/// RadioButtonGroup(selection: $colour) {
///     RadioButtonItem(.trueColor, "True colour")
///     RadioButtonItem(.greys, "Greys") {
///         Slider(value: $levels, in: 2...16, step: 1) { Text("Levels: \(levels)") }
///     }
/// }
/// ```
///
/// ```
///   ◯ True colour
///   ● Greys
///     Levels: 4  ├──●─────────┤
/// ```
///
/// ## What the content is for
///
/// An option that takes a parameter — how many greys, which two colours, how
/// wide — has nowhere sensible to put it but under the option it belongs to.
/// Putting it beside the group instead leaves the reader to work out which
/// option it configures, and putting each parameterised option in a group of
/// its own (the other way to draw this) costs the arrow keys that walk the
/// options.
///
/// The content is indented to start under the label, so it reads as part of the
/// option rather than as the next one.
///
/// ## Only the selected option's content is live
///
/// A group disables every unselected option's content, exactly as it would be
/// disabled by ``View/disabled(_:)`` — greyed, and not a focus stop. That is
/// what makes the keyboard convention unambiguous: whatever is reachable below
/// the group belongs to the option that is actually chosen. See
/// ``RadioButtonGroup`` for the keys.
public struct RadioButtonItem<Value: Hashable> {
    /// The value associated with this option.
    let value: Value

    /// The label view builder.
    let labelBuilder: @MainActor () -> AnyView

    /// Builds the option's own controls, shown under it — `nil` for an option
    /// that takes no parameters. Called only while the group renders, like any
    /// other view builder.
    let contentBuilder: (@MainActor () -> AnyView)?

    /// Whether this option alone cannot be chosen (``disabled(_:)``).
    private(set) var isDisabled = false

    /// This option, drawn greyed and not to be chosen, where the rest of its
    /// group can be — as a SwiftUI picker's option is by
    /// `.selectionDisabled(_:)` on its view. The arrows pass over it, and a click or Return on it chooses
    /// nothing; it stays chosen if it already was.
    ///
    /// - Parameter disabled: Whether the option is disabled.
    /// - Returns: The option, disabled or not.
    public func disabled(_ disabled: Bool = true) -> Self {
        var copy = self
        copy.isDisabled = isDisabled || disabled
        return copy
    }

    /// Creates a radio button item with a view label.
    ///
    /// - Parameters:
    ///   - value: The value for this option.
    ///   - label: A view builder closure that returns the label.
    @MainActor
    public init<Label: View>(
        _ value: Value,
        @ViewBuilder label: @escaping () -> Label
    ) {
        self.value = value
        self.labelBuilder = { AnyView(label()) }
        self.contentBuilder = nil
    }

    /// Creates a radio button item with a view label and controls of its own.
    ///
    /// Parameter order follows `DisclosureGroup(content:label:)`, which this is
    /// the option-list shape of.
    ///
    /// - Parameters:
    ///   - value: The value for this option.
    ///   - content: The controls that configure this option, shown under it.
    ///   - label: A view builder closure that returns the label.
    @MainActor
    public init<Content: View, Label: View>(
        _ value: Value,
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder label: @escaping () -> Label
    ) {
        self.value = value
        self.labelBuilder = { AnyView(label()) }
        self.contentBuilder = { AnyView(content()) }
    }

    /// Creates a radio button item with a localised label.
    ///
    /// A string **literal** binds here, so it is a lookup key — see
    /// ``LocalizedStringKey``.
    ///
    /// - Parameters:
    ///   - value: The value for this option.
    ///   - labelKey: The key for the label text.
    @MainActor
    public init(
        _ value: Value,
        _ labelKey: LocalizedStringKey
    ) {
        self.init(value) { Text(labelKey) }
    }

    /// Creates a radio button item with a localised label and controls of its
    /// own, shown under it.
    ///
    /// - Parameters:
    ///   - value: The value for this option.
    ///   - labelKey: The key for the label text.
    ///   - content: The controls that configure this option.
    @MainActor
    public init<Content: View>(
        _ value: Value,
        _ labelKey: LocalizedStringKey,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.init(value, content: content) { Text(labelKey) }
    }

    /// Creates a radio button item with a string label, displayed as written.
    ///
    /// Generic over `StringProtocol` rather than taking a concrete `String`,
    /// which is what keeps a *literal* binding to the key overload above — see
    /// ``LocalizedStringKey``. Only the label is a key: `value` is what the
    /// option stands for, not text anyone reads.
    ///
    /// - Parameters:
    ///   - value: The value for this option.
    ///   - label: The label text.
    @MainActor
    @_disfavoredOverload
    public init<S: StringProtocol>(
        _ value: Value,
        _ label: S
    ) {
        self.value = value
        // Flattened to a `String` here rather than inside the closure. The
        // builder escapes — it is called later, while the group renders — so
        // what it captures is stored, and storing a `String` is what this held
        // before and what `Text` is built from anyway. Nothing generic outlives
        // the call.
        let text = String(label)
        self.labelBuilder = { AnyView(Text(text)) }
        self.contentBuilder = nil
    }

    /// Creates a radio button item with a string label, displayed as written,
    /// and controls of its own shown under it.
    ///
    /// Generic over `StringProtocol` for the same reason as the label-only
    /// overload above — see ``LocalizedStringKey``.
    ///
    /// - Parameters:
    ///   - value: The value for this option.
    ///   - label: The label text.
    ///   - content: The controls that configure this option.
    @MainActor
    @_disfavoredOverload
    public init<Content: View, S: StringProtocol>(
        _ value: Value,
        _ label: S,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.value = value
        let text = String(label)  // see the label-only overload above
        self.labelBuilder = { AnyView(Text(text)) }
        self.contentBuilder = { AnyView(content()) }
    }
}

// MARK: - Radio Button Group Builder

/// A result builder that constructs arrays of radio button items for use in ``RadioButtonGroup``.
///
/// `RadioButtonGroupBuilder` enables the declarative syntax for defining multiple
/// options within a ``RadioButtonGroup``. You don't use this type directly; instead,
/// the `@RadioButtonGroupBuilder` attribute is applied to the trailing closure of
/// ``RadioButtonGroup/init(selection:orientation:isDisabled:builder:)``.
///
/// ## Overview
///
/// When you write:
///
/// ```swift
/// RadioButtonGroup(selection: $choice) {
///     RadioButtonItem(.option1, "First Option")
///     RadioButtonItem(.option2, "Second Option")
///     RadioButtonItem(.option3, "Third Option")
/// }
/// ```
///
/// The `@RadioButtonGroupBuilder` attribute transforms this closure into an array
/// of ``RadioButtonItem`` instances that the group can render and manage.
///
/// ## Supported Control Flow
///
/// The builder supports:
/// - Multiple item expressions
/// - `if`/`else` conditionals
/// - `if let` optional binding
/// - `for`...`in` loops
///
/// They mix freely, and the items come out in the order they are written:
///
/// ```swift
/// RadioButtonGroup(selection: $format) {
///     RadioButtonItem("plain", "Plain text")
///     if showsRichText {
///         RadioButtonItem("rich", "Rich text")
///     } else {
///         RadioButtonItem("html", "Web page")
///     }
///     if let recent = recentFormat {
///         RadioButtonItem(recent, "Last used")
///     }
///     for name in customFormats {
///         RadioButtonItem(name, name)
///     }
/// }
/// ```
///
/// Every statement contributes a list of items — one item for an item, none or
/// some for an `if` or a loop — and the block joins the lists, as
/// `StatusBarItemBuilder` does. TUI's own API: SwiftUI has no radio group of
/// this shape (its radio buttons are `Picker` with `.pickerStyle(.radioGroup)`,
/// on macOS), so there is no SwiftUI builder for it to match.
@resultBuilder
public enum RadioButtonGroupBuilder<Value: Hashable> {
    /// Joins the items of each statement in the block, in written order.
    ///
    /// The builder's entry point: every `RadioButtonGroup { … }` produces one
    /// call to this. Each argument is one statement's items: a single item
    /// (``buildExpression(_:)``), or what an `if` or a loop produced. Taking
    /// the items themselves, as this once did, left an `if` or a `for` —
    /// whose result is a list — with nowhere to go, so neither compiled.
    public static func buildBlock(_ components: [RadioButtonItem<Value>]...) -> [RadioButtonItem<Value>] {
        components.flatMap { $0 }
    }

    /// Makes an item written in the block a list of one, so it joins the
    /// lists an `if` or a loop makes.
    public static func buildExpression(_ item: RadioButtonItem<Value>) -> [RadioButtonItem<Value>] {
        [item]
    }

    /// Supplies the empty list for an `if` with no `else` that did not run.
    ///
    /// What makes `if showAdvanced { RadioButtonItem(…) }` legal: the absent
    /// branch contributes no items rather than failing to type-check.
    public static func buildOptional(_ items: [RadioButtonItem<Value>]?) -> [RadioButtonItem<Value>] {
        items ?? []
    }

    /// Takes the `if` branch of an `if`/`else`.
    ///
    /// Paired with ``buildEither(second:)``; both arms of a conditional
    /// already produce the same type here, so neither erases anything.
    public static func buildEither(first items: [RadioButtonItem<Value>]) -> [RadioButtonItem<Value>] {
        items
    }

    /// Takes the `else` branch of an `if`/`else`. See ``buildEither(first:)``.
    public static func buildEither(second items: [RadioButtonItem<Value>]) -> [RadioButtonItem<Value>] {
        items
    }

    /// Flattens the per-iteration groups a `for`…`in` loop produces into one
    /// list, so a loop over a data array reads as the items it generates.
    public static func buildArray(_ itemGroups: [[RadioButtonItem<Value>]]) -> [RadioButtonItem<Value>] {
        itemGroups.flatMap { $0 }
    }
}
