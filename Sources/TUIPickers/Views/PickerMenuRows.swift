//  🖥️ TUI — A Terminal UI framework for Swift
//  PickerMenuRows.swift
//
//  A `Picker` written in a pop-up menu: its options as rows of a menu, the
//  selected one checked — in a submenu, or inline — or, for a `.palette`
//  picker, as one row of them side by side, the selected one in the accent.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// Measured: `Tools/SwiftUIProbes/Menu items and alert buttons/pickers.out`,
// and a palette's row: `Tools/SwiftUIProbes/Control groups in menus/groups.out`.
/// A picker's options as rows of a menu: each a button that selects its
/// option, the selected one checked (✓) in a column every row keeps, a
/// `Divider` between groups and a section's header as a title over its
/// options — what a macOS menu draws a `Picker`'s options as, in a submenu or
/// inline (measured).
///
/// No option is checked where the selection matches none, or where the picker
/// shows several sources that disagree (`Picker(sources:)`). A disabled picker
/// draws its options disabled, as macOS's does: its submenu still opens. So is
/// an option that is `.selectionDisabled()`.
///
/// A `.palette` picker's options are one row of the menu instead, side by side
/// (``_MenuPaletteRow``), as macOS draws one there (measured): with no title,
/// each option showing its icon where it has one, and the selected one drawn
/// in the accent, as macOS tints it, rather than checked. Its dividers and
/// section titles are left out.
struct _PickerMenuRows<SelectionValue: Hashable>: View {
    let entries: [_PickerEntry<SelectionValue>]
    let selection: Binding<SelectionValue>
    let isMixed: Bool
    let isDisabled: Bool
    /// Whether the options are one row side by side: a `.palette` picker's.
    var isPalette = false

    @Environment(\.undoManager) private var undoManager
    @Environment(\.paletteSelectionEffect) private var selectionEffect
    @Environment(\.menuMarkColumn) private var menuMarkColumn
    @Environment(\.rendersForRegistrationsOnly) private var rendersForRegistrationsOnly
    @State private var undo = ControlValueUndo()

    @ViewBuilder var body: some View {
        if isPalette {
            _MenuPaletteRow(
                content: ForEach(optionIndices, id: \.self) { index in
                    cell(entries[index])
                }
            )
            .disabled(isDisabled)
        } else {
            // A stack round the loop: a `ForEach` resolves only where a
            // container asks it for its children.
            VStack(alignment: .leading, spacing: 0) {
                ForEach(entries.indices, id: \.self) { index in
                    row(entries[index])
                }
            }
            // Every option keeps the column its check is drawn in, and a
            // title over them starts past it, as a section's header does.
            .environment(\.menuMarkColumn, markColumn)
            .environment(\.menuRowHasMark, true)
            .disabled(isDisabled)
        }
    }

    /// The column the checks are drawn in: the menu's, where another of its
    /// items draws a wider mark.
    private var markColumn: Int { max(menuMarkColumn, DropdownMenu.selectedMarkerWidth) }

    /// The entries that are options, for a row of them side by side, which
    /// has no room for a divider or a title.
    private var optionIndices: [Int] {
        entries.indices.filter {
            if case .option = entries[$0] { return true }
            return false
        }
    }

    /// One option of a palette's row: the selected one in the accent, unless
    /// the picker's ``View/paletteSelectionEffect(_:)`` is `.custom`, and in
    /// its symbol variant where that names one.
    @ViewBuilder
    private func cell(_ entry: _PickerEntry<SelectionValue>) -> some View {
        if case .option(let tag, let label, let isDisabled, let shortcut) = entry {
            let selection = undo.binding(self.selection, coalescing: false, manager: undoManager)
            let isSelected = !isMixed && self.selection.wrappedValue == tag
            let button = Button {
                selection.wrappedValue = tag
            } label: {
                if isSelected {
                    if let variant = selectionEffect.selectedVariant {
                        label.symbolVariant(variant).foregroundStyle(.palette.accent)
                    } else if selectionEffect.drawsSelection {
                        label.foregroundStyle(.palette.accent)
                    } else {
                        label
                    }
                } else {
                    label
                }
            }
            .disabled(isDisabled)
            if let shortcut {
                if shortcut.registers {
                    button.keyboardShortcut(shortcut.shortcut)
                } else {
                    button.keyboardShortcutHint(shortcut.shortcut)
                }
            } else {
                button
            }
        }
    }

    @ViewBuilder
    private func row(_ entry: _PickerEntry<SelectionValue>) -> some View {
        switch entry {
        case .option(let tag, let label, let isDisabled, let shortcut):
            let selection = undo.binding(self.selection, coalescing: false, manager: undoManager)
            let isSelected = !isMixed && self.selection.wrappedValue == tag
            let button = Button {
                selection.wrappedValue = tag
            } label: {
                if rendersForRegistrationsOnly {
                    label
                } else {
                    HStack(spacing: 1) {
                        // Verbatim: a glyph, not display text.
                        Text(
                            verbatim: MenuMarkColumn.filling(
                                isSelected ? DropdownMenu.selectedMarker : "", column: markColumn))
                        label
                    }
                }
            }
            .disabled(isDisabled)
            if let shortcut {
                if shortcut.registers {
                    button.keyboardShortcut(shortcut.shortcut)
                } else {
                    button.keyboardShortcutHint(shortcut.shortcut)
                }
            } else {
                button
            }
        case .divider:
            Divider()
        case .title(let title):
            _MenuSectionHeader(header: title)
        }
    }
}

/// A picker drawn inline in a menu: its label as the title of a section that
/// holds its options, between separators — what a macOS menu draws an
/// `.inline` picker as (measured, `pickers.out`).
///
/// The separators are the menu's to place where it found the picker among its
/// items (``EnvironmentValues/menuPlacesSectionSeparators``): by a section's
/// rule, none at the menu's top or bottom and never two in a row
/// (``MenuSectionDrawing``). Where it could not, the picker draws its own.
///
/// Under `.labelsHidden()` the title is left out and the section is its
/// options alone, as a macOS menu draws one.
struct _PickerInlineMenuSection<Label: View, SelectionValue: Hashable>: View {
    let label: Label
    let rows: _PickerMenuRows<SelectionValue>

    @Environment(\.menuPlacesSectionSeparators) private var separatorsPlaced
    @Environment(\.controlLabelsAreHidden) private var labelsHidden
    @Environment(\.menuMarkColumn) private var menuMarkColumn

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !separatorsPlaced { Divider() }
            if !labelsHidden {
                // Past the column of checks its options keep, found by the
                // menu or not.
                _MenuSectionHeader(header: label)
                    .environment(\.menuMarkColumn, max(menuMarkColumn, DropdownMenu.selectedMarkerWidth))
            }
            rows
            if !separatorsPlaced { Divider() }
        }
    }
}
