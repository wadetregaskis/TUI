//  🖥️ TUI — A Terminal UI framework for Swift
//  Picker.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation

// MARK: - Picker Entry

/// A picker option whose tag has been resolved to the picker's concrete
/// selection-value type — or a divider between option groups, or the title a
/// `Section`'s header puts over its group.
enum _PickerEntry<SelectionValue: Hashable> {
    /// An option: the value selected when it is chosen, its label view,
    /// whether it cannot be chosen (`.selectionDisabled(_:)`), and any
    /// keyboard shortcut or shortcut hint written on the option.
    case option(
        tag: SelectionValue, label: AnyView, isDisabled: Bool = false,
        shortcut: SubviewKeyboardShortcut? = nil)

    /// A rule between option groups. Never selectable.
    case divider

    // Measured: `Tools/SwiftUIProbes/Picker sections/pickersection.swift`.
    /// A `Section`'s header, over its options: drawn by a drop-down as a title
    /// that is no option, as a macOS menu picker draws it — an
    /// `NSMenuItem.sectionHeader` after the separator, measured. Never
    /// selectable, and drawn by no other style.
    case title(AnyView)

    /// The option's tag, or `nil` for a divider.
    var tag: SelectionValue? {
        if case .option(let tag, _, _, _) = self { return tag }
        return nil
    }

    /// The option's label, or `nil` for a divider.
    var label: AnyView? {
        if case .option(_, let label, _, _) = self { return label }
        return nil
    }

    /// Whether this is an option that cannot be chosen.
    var isDisabled: Bool {
        if case .option(_, _, let isDisabled, _) = self { return isDisabled }
        return false
    }
}

// MARK: - Picker

/// A control for selecting one value from a set of mutually exclusive
/// options.
///
/// Each option is a view tagged with the value it represents, using the
/// ``View/tag(_:includeOptional:)`` modifier. The tag type must match the picker's
/// `selection` binding. A `ForEach` row with no tag of its own is tagged with
/// its element's `id`.
///
/// Options are found wherever SwiftUI finds them: inside a view of your own, a
/// `Group`, an `AnyView` or an `if`, and with modifiers written after the tag.
/// Each `Section` is a group of options, set apart from the rest by a rule in
/// a drop-down, as a ``Divider`` among them is.
///
/// ```swift
/// @State private var theme: Theme = .light
///
/// Picker("Theme", selection: $theme) {
///     Text("Light").tag(Theme.light)
///     Text("Dark").tag(Theme.dark)
///     Text("System").tag(Theme.system)
/// }
/// ```
///
/// ## Styles
///
/// The presentation is controlled by ``View/pickerStyle(_:)``:
///
/// - ``MenuPickerStyle`` (and the default ``DefaultPickerStyle``) collapse
///   the picker to a pop-up button — the current value and a `▾` on a bordered
///   button's face, `( Apple ▾ )`, which follows the ``Appearance``, the
///   ``ControlSize`` and the ``ButtonBorderShape`` as a button's does — that
///   opens a drop-down list of options.
/// - ``InlinePickerStyle`` and ``RadioGroupPickerStyle`` present the options
///   inline as a radio-button group.
/// - ``NavigationLinkPickerStyle`` draws one row, the label and the current
///   value, that pushes the options onto the enclosing ``NavigationStack``.
/// - ``SegmentedPickerStyle`` and ``PalettePickerStyle`` draw the options as
///   the segments of one control, `▐ S │ M │ L ▌`, which follows the
///   ``ControlSize`` as a button's face does on one row: `▐S│M│L▌` at
///   `.small`, `S│M│L` at `.mini`.
///
/// ## Opening the drop-down from code
///
/// Every initialiser takes an optional `isPresented:` binding, after
/// `selection:`. It is TUI's own: SwiftUI's `Picker` has no such parameter,
/// and one written without it behaves as SwiftUI's does.
///
/// ```swift
/// @State private var isChoosingTheme = false
///
/// Picker("Theme", selection: $theme, isPresented: $isChoosingTheme) {
///     Text("Light").tag(Theme.light)
///     Text("Dark").tag(Theme.dark)
/// }
/// Button("Choose Theme…") { isChoosingTheme = true }
/// ```
///
/// Setting the binding to `true` opens the pop-up picker's drop-down, with the
/// keyboard, wherever the focus is: the arrow keys, type select, Return and
/// Escape are the drop-down's until it closes. Choosing an option, Escape, Tab
/// or a click outside closes it and sets the binding to `false`, and so does
/// setting it to `false` yourself. Opening the drop-down by hand sets it to
/// `true`. A picker that is disabled or has no options doesn't open, and sets
/// the binding back to `false`.
///
/// Only the pop-up (menu) style has a drop-down. A picker of any other style,
/// and one written in a ``Menu``, ignores the binding and never writes it.
///
/// ## Keyboard
///
/// The picker is focusable with Tab. For a menu picker, Enter or Space opens
/// the drop-down (the arrow keys move focus between controls, matching
/// SwiftUI, rather than opening it); once open, the arrow keys move the
/// highlight, typing an option's first characters moves it to that option
/// (type select, as in a `List`), Enter or Space commits the highlighted
/// option, and Escape closes without changing the selection. For an inline picker, the arrow keys move
/// between options and Enter or Space selects. A navigation-link picker is a link: Enter or Space opens
/// its options, the arrow keys move among them, Enter or Space chooses one and comes back, and Escape
/// comes back without changing the selection. A segmented or palette picker is
/// one stop too: Left and Right move a cursor among the segments, wrapping at
/// the ends, and Enter or Space chooses the segment under it.
public struct Picker<Label: View, SelectionValue: Hashable, Content: View> {
    /// A binding to the selected value.
    let selection: Binding<SelectionValue>

    /// The picker's option content.
    let content: Content

    /// The picker's label, shown as a heading above the options.
    let label: Label

    /// The unique focus identifier, or `nil` to auto-generate one.
    var focusID: String?

    /// Whether the picker is disabled.
    var isDisabled: Bool

    /// What a menu-style picker shows as its current value, in place of the
    /// selected option's label — SwiftUI's `currentValueLabel:`. Other styles
    /// show every option, the current one marked, and have no use for it.
    var currentValueLabel: AnyView?

    /// Whether the drop-down is open, where the app keeps that
    /// (`isPresented:`), or `nil`. The pop-up (menu) presentation's alone:
    /// handed to its core and to nothing else the picker draws.
    var isPresented: Binding<Bool>?

    /// `Picker(sources:)` over values that disagree: no option is marked.
    var isMixed = false

    /// `Picker(sources:)` over an empty collection: there is no selection to
    /// read at all, so the body draws the label and an empty, disabled control
    /// and builds nothing that would ask for one.
    var hasNoSources = false

    /// The active picker style, resolved from the environment.
    @Environment(\.pickerStyle) private var pickerStyle

    /// Whether a radio-group picker lays out in a row — see
    /// ``View/horizontalRadioGroupLayout()``.
    @Environment(\.horizontalRadioGroupLayout) private var horizontalLayout

    /// Creates a picker with a custom label.
    ///
    /// `isPresented` opens and closes a pop-up picker's drop-down from code:
    /// see "Opening the drop-down from code" in ``Picker``.
    ///
    /// - Parameters:
    ///   - selection: A binding to the selected value.
    ///   - isPresented: A binding to whether the drop-down is open, or `nil` to
    ///     leave that to the picker. Only the pop-up (menu) style has a
    ///     drop-down: the other styles ignore it. TUI's own: SwiftUI has no
    ///     such parameter.
    ///   - content: A view builder of options, each carrying a ``View/tag(_:includeOptional:)``.
    ///   - label: A view builder for the picker's label.
    public init(
        selection: Binding<SelectionValue>,
        isPresented: Binding<Bool>? = nil,
        @ViewBuilder content: () -> Content,
        @ViewBuilder label: () -> Label
    ) {
        self.selection = selection
        self.content = content()
        self.label = label()
        self.focusID = nil
        self.isDisabled = false
        self.currentValueLabel = nil
        self.isPresented = isPresented
    }

    /// The content and behavior of this view.
    @MainActor @ViewBuilder public var body: some View {
        // The options are read where the picker is drawn, from its content's
        // members (`_PickerOptionsReader`): a body has no context to resolve
        // them in. The environment's style and layout are read here, in the
        // body, and handed to the build.
        let style = pickerStyle
        let horizontal = horizontalLayout
        // Tag the picker subtree so its label/option Text resolves
        // `.control(.picker)` style entries (`.style(.control(.picker)) { … }`).
        _PickerOptionsReader<SelectionValue, Content, _>(content: content) { entries, inPopUpMenu in
            pickerBody(entries: entries, style: style, horizontal: horizontal, inPopUpMenu: inPopUpMenu)
        }
        .environment(\.controlKind, .picker)
    }

    // Pop-up menu form measured: `Tools/SwiftUIProbes/Menu items and alert
    // buttons/pickers.out`, and a palette's row, which that probe could not see,
    // `Tools/SwiftUIProbes/Control groups in menus/groups.out`. A radio group
    // shows its selection there: deviation W16.
    /// The label sits to the LEFT of the control, on the same line, and an
    /// empty label reserves nothing at all — SwiftUI parity, measured on macOS
    /// by hosting real `Picker`s in an `NSHostingView` and capturing the drawn
    /// AppKit controls:
    ///
    /// ```
    /// Picker("Theme", …)                    ->  "Theme  [ Dark ⌄ ]"
    /// Picker("", …)                         ->  "[ Dark ⌄ ]"
    /// Picker("Theme", …).pickerStyle(.radioGroup)
    ///                                       ->  "Theme  ( ) Light"
    ///                                          "       (•) Dark"
    /// ```
    ///
    /// Note the radio group: the label is TOP-aligned against the first option,
    /// not centred on the group — hence `alignment: .top`, which is also what a
    /// one-line menu picker needs.
    ///
    /// `_CollapsingLabel` is the same inline label Stepper and Slider use; it
    /// supplies the separating space and collapses when blank, which is why
    /// this is an `HStack(spacing: 0)`.
    ///
    /// Written in a pop-up menu (`inPopUpMenu`), a picker is no control but
    /// its options as the menu's rows, as SwiftUI's is (measured on macOS 15.8): a
    /// submenu titled by its label, the selected option checked — or, as an
    /// `.inline` picker, its label as the title of a section of its options in
    /// the menu itself, or, as a `.palette` picker, one row of its options side
    /// by side with no title, the selected one in the accent. A radio-group picker draws inline too, its selected
    /// option checked. macOS has no menu form for one: it draws the label and
    /// an empty row as disabled items, then the options enabled and none
    /// checked, which shows no selection.
    @ViewBuilder @MainActor private func pickerBody(
        entries: [_PickerEntry<SelectionValue>], style: any PickerStyle, horizontal: Bool, inPopUpMenu: Bool
    ) -> some View {
        if inPopUpMenu {
            let rows = _PickerMenuRows(
                entries: hasNoSources ? [] : entries, selection: selection, isMixed: isMixed,
                isDisabled: isDisabled || hasNoSources, isPalette: style is PalettePickerStyle)
            if Self.isMenuSection(style) {
                _PickerInlineMenuSection(label: label, rows: rows)
            } else if style is PalettePickerStyle {
                rows
            } else {
                _MenuSubmenuRow(label: label, items: rows)
            }
        } else if hasNoSources {
            HStack(alignment: .top, spacing: 0) {
                _CollapsingLabel(label: label, controlDisabled: true)
                Text(verbatim: "—").foregroundStyle(.palette.foregroundTertiary)
            }
        } else if style is NavigationLinkPickerStyle {
            _PickerNavigationLinkRow(
                label: label, entries: entries, selection: selection, isMixed: isMixed, isDisabled: isDisabled)
        } else if style.resolvesToSegments {
            _LabelledControlRow {
                HStack(alignment: .top, spacing: 0) {
                    _CollapsingLabel(label: label, controlDisabled: isDisabled)
                    _PickerSegmentsCore(
                        entries: entries, selection: selection, isPalette: style is PalettePickerStyle,
                        focusID: focusID, isDisabled: isDisabled, isMixed: isMixed)
                }
            }
        } else if style.resolvesToMenu {
            _LabelledControlRow {
                HStack(alignment: .top, spacing: 0) {
                    // On the face's text row, as a Mac's form puts a pop-up's
                    // label: its middle row where a large control size makes
                    // it three rows tall.
                    _CollapsingLabel(label: label, controlDisabled: isDisabled, besideControlFace: true)
                    _PickerMenuCore(
                        entries: entries,
                        selection: selection,
                        focusID: focusID,
                        isDisabled: isDisabled,
                        currentValueLabel: currentValueLabel,
                        isMixed: isMixed,
                        isPresented: isPresented
                    )
                }
            }
        } else {
            _LabelledControlRow {
                HStack(alignment: .top, spacing: 0) {
                    _CollapsingLabel(label: label, controlDisabled: isDisabled)
                    radioGroup(entries: entries, horizontal: horizontal)
                }
            }
        }
    }

    /// Whether a picker of `style` in a pop-up menu is its options inline, as
    /// a section of the menu — an `.inline` or a radio-group one — rather
    /// than a submenu. The one rule the drawing and the menu's separators
    /// (``drawsAsMenuSection(in:)``) both go by.
    @MainActor static func isMenuSection(_ style: any PickerStyle) -> Bool {
        // A navigation-link picker opens its options elsewhere: in a menu,
        // that is a submenu.
        !(style.resolvesToMenu || style.resolvesToSegments || style is NavigationLinkPickerStyle)
    }

    /// Builds the radio-button group used for the inline / radio-group
    /// styles, reusing ``RadioButtonGroup`` rather than duplicating its
    /// focus and keyboard machinery. Dividers only make sense in a drop-down
    /// list, so they are skipped here.
    @MainActor private func radioGroup(
        entries: [_PickerEntry<SelectionValue>], horizontal: Bool
    ) -> RadioButtonGroup<SelectionValue> {
        let items = entries.compactMap { entry -> RadioButtonItem<SelectionValue>? in
            guard case .option(let tag, let label, let isDisabled, _) = entry else { return nil }
            return RadioButtonItem(tag) { label }.disabled(isDisabled)
        }
        let group = RadioButtonGroup(
            selection: selection, orientation: horizontal ? .horizontal : .vertical, items: items)
        var identified = focusID.map { group.focusID($0) } ?? group
        identified.isMixed = isMixed
        return identified.disabled(isDisabled)
    }
}
extension Picker: View {}

// MARK: - In a Menu

/// An `.inline` (or radio-group) picker in a pop-up menu is a section of the
/// menu, which places its separators as it places a `Section`'s
/// (``MenuSectionDrawing``): asked in the context the picker is drawn in, so
/// the style and the menu it reads are the ones its body will.
@MainActor extension Picker: MenuSectionDrawing {
    package func drawsAsMenuSection(in context: RenderContext) -> Bool {
        context.environment.isInPopUpMenu && Self.isMenuSection(context.environment.pickerStyle)
    }
}

/// And its options are rows of that menu that keep a column for the check
/// beside the selected one, so every item's label starts after one
/// (``MenuMarkDrawing``).
@MainActor extension Picker: MenuMarkDrawing {
    package func menuMarkWidth(in context: RenderContext) -> Int? {
        drawsAsMenuSection(in: context) ? DropdownMenu.selectedMarkerWidth : nil
    }
}

// MARK: - Convenience Initializer

extension Picker where Label == Text {
    /// Creates a picker with a localized label.
    ///
    /// A string **literal** binds here, so it is a lookup key — see
    /// ``LocalizedStringKey``.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the picker's label.
    ///   - selection: A binding to the selected value.
    ///   - isPresented: A binding to whether the drop-down is open, or `nil` to
    ///     leave that to the picker. Only the pop-up (menu) style has a
    ///     drop-down: the other styles ignore it. TUI's own: SwiftUI has no
    ///     such parameter.
    ///   - content: A view builder of options, each carrying a ``View/tag(_:includeOptional:)``.
    public init(
        _ titleKey: LocalizedStringKey,
        selection: Binding<SelectionValue>,
        isPresented: Binding<Bool>? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.init(selection: selection, isPresented: isPresented, content: content, label: { Text(titleKey) })
    }

    /// Creates a picker with a text label, displayed as written.
    ///
    /// Generic over `StringProtocol`, which is both SwiftUI's own spelling and
    /// what keeps a *literal* binding to the key overload above — see
    /// ``LocalizedStringKey`` for why the concrete-`String` spelling does not.
    ///
    /// - Parameters:
    ///   - title: The picker's label text.
    ///   - selection: A binding to the selected value.
    ///   - isPresented: A binding to whether the drop-down is open, or `nil` to
    ///     leave that to the picker. Only the pop-up (menu) style has a
    ///     drop-down: the other styles ignore it. TUI's own: SwiftUI has no
    ///     such parameter.
    ///   - content: A view builder of options, each carrying a ``View/tag(_:includeOptional:)``.
    @_disfavoredOverload
    public init<S: StringProtocol>(
        _ title: S,
        selection: Binding<SelectionValue>,
        isPresented: Binding<Bool>? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.init(selection: selection, isPresented: isPresented, content: content, label: { Text(title) })
    }
}

// MARK: - Picker Convenience Modifiers

extension Picker {
    /// Creates a disabled version of this picker.
    ///
    /// As with `View.disabled(_:)`, what the picker draws of yours sees it:
    /// its label reads `\.isEnabled` as `false`.
    ///
    /// - Parameter disabled: Whether the picker is disabled.
    /// - Returns: A new picker with the disabled state.
    public func disabled(_ disabled: Bool = true) -> Picker {
        var copy = self
        copy.isDisabled = isDisabled || disabled
        return copy
    }

    /// Sets a custom focus identifier for this picker.
    ///
    /// - Parameter id: The unique focus identifier.
    /// - Returns: A picker with the specified focus identifier.
    public func focusID(_ id: String) -> Picker {
        var copy = self
        copy.focusID = id
        return copy
    }
}

// MARK: - Environment without reflection

@MainActor extension Picker: ResolvesOwnEnvironment {
    package func resolveOwnEnvironment(_ environment: EnvironmentValues) {
        _pickerStyle.resolveEnvironment(environment)
        _horizontalLayout.resolveEnvironment(environment)
    }
}
