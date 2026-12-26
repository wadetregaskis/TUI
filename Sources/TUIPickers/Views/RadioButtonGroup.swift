//  🖥️ TUI — A Terminal UI framework for Swift
//  RadioButtonGroup.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation

// MARK: - Radio Button Group

/// An interactive radio button group for single-selection from multiple options.
///
/// Radio buttons can be arranged vertically or horizontally. The group is a
/// single Tab stop; arrow keys move between options and Enter or Space selects.
/// For standard SwiftUI radio lists, prefer ``Picker`` with
/// ``RadioGroupPickerStyle``; use `RadioButtonGroup` when options carry their
/// own nested controls (``RadioButtonItem``).
///
/// ## Rendering
///
/// Vertical layout:
/// ```
/// ◯ Option 1
/// ● Option 2  (selected)
/// ◯ Option 3
/// ```
///
/// Horizontal layout:
/// ```
/// ◯ Option 1  ● Option 2  ◯ Option 3
/// ```
///
/// # Basic Example
///
/// ```swift
/// @State var selection: String = "option1"
///
/// RadioButtonGroup(selection: $selection) {
///     RadioButtonItem("option1") { Text("First Choice") }
///     RadioButtonItem("option2") { Text("Second Choice") }
///     RadioButtonItem("option3") { Text("Third Choice") }
/// }
/// ```
///
/// ## Options that carry their own controls
///
/// An option that takes a parameter can carry the control for it — see
/// ``RadioButtonItem``. The control is drawn under its option, indented to the
/// label, and it is live only while that option is the selection:
///
/// ```
///   ◯ True colour
///   ● Greys
///     Levels: 4  ├──●─────────┤     ← live
///   ◯ Sampled
///     Colours: 8 ├────●───────┤     ← drawn, disabled
/// ```
///
/// Every option's content is DRAWN whether or not it is selected, so the rows
/// an option occupies do not move as the selection does — a list that
/// rearranged itself while you arrowed down it would be unusable. What changes
/// is whether the content is enabled.
///
/// ## From the keyboard
///
/// The same shape as ``DisclosureGroup`` and ``OutlineGroup``, which is what a
/// group of options with things inside them is: **along** the group's axis to
/// move between siblings, **Right** to go in, **Left** to come back out.
///
/// - The group is ONE Tab stop, however many options it has. **Up** and
///   **Down** walk a vertical group, **Left** and **Right** a horizontal one;
///   **Home**, **End** and **Page** jump to its ends, and Shift accelerates the
///   on-axis arrow. **Return** or **Space** selects the option under the
///   cursor.
/// - **Right** (on a vertical group) steps out of the options and into the
///   selected option's controls, because those are the only controls in the
///   group that are enabled — an unselected option's are not focus stops at
///   all, so there is never a question of which option you have stepped into.
///   **Tab** does the same thing.
/// - **Left** comes back to the options — as ordinary focus movement, so a
///   control that wants Left for itself (a `Slider`, a `TextField`) keeps it
///   and **Shift-Tab** is the way back out of that one.
/// - The cross-axis arrow still leaves a group whose options carry nothing, as
///   it always has: there is nothing in that direction to step into, so the key
///   goes back to being focus movement. See
///   ``View/radioButtonGroupEdgeBehavior(_:)`` for what the ON-axis arrow does
///   at the first and last option.
nonisolated public struct RadioButtonGroup<Value: Hashable>: View {
    /// The binding to the selected value.
    let selection: Binding<Value>

    /// The items in the group.
    let items: [RadioButtonItem<Value>]

    /// The layout orientation.
    let orientation: RadioButtonOrientation

    /// The unique focus identifier for the group.
    /// Auto-generated if not provided, but must be stable across renders.
    var focusID: String?

    /// Whether the group is disabled.
    var isDisabled: Bool

    /// Whether the selection stands for values that disagree, so no option is
    /// marked — set by `Picker(sources:)`.
    var isMixed = false

    /// Creates a radio button group with items and a selection binding.
    ///
    /// - Parameters:
    ///   - selection: A binding to the selected value.
    ///   - orientation: The layout orientation (default: `.vertical`).
    ///   - isDisabled: Whether the group is disabled (default: false).
    ///   - builder: A builder closure that returns radio button items.
    public init(
        selection: Binding<Value>,
        orientation: RadioButtonOrientation = .vertical,
        isDisabled: Bool = false,
        @RadioButtonGroupBuilder<Value> builder: () -> [RadioButtonItem<Value>]
    ) {
        self.selection = selection
        self.items = builder()
        self.orientation = orientation
        self.focusID = nil
        self.isDisabled = isDisabled
    }

    /// Creates a radio button group from a pre-built array of items.
    ///
    /// - Parameters:
    ///   - selection: A binding to the selected value.
    ///   - orientation: The layout direction (default: .vertical).
    ///   - isDisabled: Whether the group is disabled (default: false).
    ///   - items: The radio button items to display.
    public init(
        selection: Binding<Value>,
        orientation: RadioButtonOrientation = .vertical,
        isDisabled: Bool = false,
        items: [RadioButtonItem<Value>]
    ) {
        self.selection = selection
        self.items = items
        self.orientation = orientation
        self.focusID = nil
        self.isDisabled = isDisabled
    }

    @MainActor public var body: some View {
        _RadioButtonGroupCore(
            selection: selection,
            items: items,
            orientation: orientation,
            focusID: focusID,
            isDisabled: isDisabled,
            isMixed: isMixed
        )
    }
}

// MARK: - Radio Button Group Convenience Modifiers

extension RadioButtonGroup {
    /// Creates a disabled version of this radio button group.
    ///
    /// - Parameter disabled: Whether the group is disabled.
    /// - Returns: A new group with the disabled state.
    public func disabled(_ disabled: Bool = true) -> RadioButtonGroup<Value> {
        var newGroup = self
        newGroup.isDisabled = isDisabled || disabled
        return newGroup
    }

    /// Sets a custom focus identifier for this radio button group.
    ///
    /// - Parameter id: The unique focus identifier.
    /// - Returns: A group with the specified focus identifier.
    public func focusID(_ id: String) -> RadioButtonGroup<Value> {
        var copy = self
        copy.focusID = id
        return copy
    }
}

@MainActor extension RadioButtonGroup: FormControlRow {}
