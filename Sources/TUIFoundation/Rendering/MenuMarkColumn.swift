//  🖥️ TUI — A Terminal UI framework for Swift
//  MenuMarkColumn.swift
//
//  The column at a menu's leading edge that its marks are drawn in — a
//  toggle's ■ or □, a picker option's ✓ — so that every item's label starts
//  at one column, an item with no mark left blank where the mark would be.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// MARK: - The Views That Draw a Mark

// Owner, 2026-12-24 (S2): "I'd prefer the _labels_ be left-aligned."
/// A view whose row in a menu starts with a mark before its label: a
/// `Toggle`'s state, or the check beside the selected option of an `.inline`
/// `Picker` (TUIPickers).
///
/// A menu with such a view among its items keeps a column for the widest mark
/// (``EnvironmentValues/menuMarkColumn``), as a macOS menu keeps one for its
/// checkmarks. The menu finds the view among its items as it finds one it sets
/// off as a section (``MenuSectionDrawing``): under the wrappers round it that
/// say the context they lay it out in, in an `AnyView`, in a loop's row, and in
/// the body of a view of the app's own that is one view. Where it can't see it, the mark is
/// drawn where it stands and the other labels are not moved.
@MainActor
package protocol MenuMarkDrawing {
    /// The cells of the mark this view draws before its label, the blank after
    /// it apart, laid out in `context` — its own, every wrapper round it
    /// applied — or `nil` where it draws none there.
    func menuMarkWidth(in context: RenderContext) -> Int?
}

@MainActor extension Toggle: MenuMarkDrawing {
    /// In a pop-up menu, the state mark the toggle's row draws; in an inline
    /// one, where it is the ordinary control, the indicator of a built-in
    /// style, and nothing for a style that draws its own.
    package func menuMarkWidth(in context: RenderContext) -> Int? {
        let environment = context.environment
        let marks = environment.effectiveToggleCharacterSet
        let mark = max(
            context.spelled(marks.mark(isOn: true)).strippedLength, context.spelled(marks.mark(isOn: false)).strippedLength)
        if environment.menuRowSink != nil { return mark }
        let style = environment.toggleStyle
        if style is DefaultToggleStyle || style is CheckboxToggleStyle { return mark }
        return style is SwitchToggleStyle ? SwitchIndicatorGlyphs.width(in: environment) : nil
    }
}

// MARK: - Finding the Marks

extension _MenuSectionedItems {
    /// `rows`, the menu's, each told the width of the column of marks where
    /// one of them draws a mark (``MenuMarkDrawing``); as they are where none
    /// does, so a menu without marks is drawn as it always was.
    ///
    /// A row draws the column itself, inside its highlight
    /// (``EnvironmentValues/menuMarkColumn``). A line of plain text, which is
    /// no row, is set in by as much — not the heading of an inline menu
    /// (`isHeaded`), the lines before its first separator.
    func aligningLabels(_ rows: [ChildView], context: RenderContext) -> [ChildView] {
        // The types say whether there can be a mark at all.
        guard ChildKind.menuMark.mayBeHandedOver(byView: items) else { return rows }
        var column = 0
        for row in rows { column = max(column, row.menuMark(in: context) ?? 0) }
        guard column > 0 else { return rows }
        let telling = EnvironmentModifier(content: EmptyView(), keyPath: \.menuMarkColumn, value: column)
        let setIn = PaddingModifier(
            insets: EdgeInsets(top: 0, leading: MenuMarkColumn.lead(column), bottom: 0, trailing: 0))
        var isHeading = isHeaded
        return rows.map { row in
            if throughWrappers(row.wrappedView, as: Divider.self) != nil {
                isHeading = false
                return row
            }
            guard throughWrappers(row.wrappedView, as: Text.self) != nil else { return row.rewrapped(by: telling) }
            return isHeading ? row : row.modified(by: setIn)
        }
    }
}

extension ChildView {
    /// The width of the mark this child draws before its label
    /// (``MenuMarkDrawing``), found as ``menuSectionDrawing(of:in:)`` finds a view
    /// the menu sets off as a section, its type asked first for the same reason.
    fileprivate func menuMark(in context: RenderContext) -> Int? {
        guard wrappedView.typeMayDrawMark else { return nil }
        // The first view that could draw one says, whether or not it does.
        let answer = menuItem(in: context) { view, scope in
            (view as? any MenuMarkDrawing).map { $0.menuMarkWidth(in: scope) }
        }
        guard let width = answer else { return nil }
        return width
    }
}

extension View {
    /// Whether this view may draw a mark in a menu: the type gate's answer, the
    /// existential opened (an `AnyView` by what it erases, a loop's row by its row's
    /// type, so that no row of buttons is built to be asked).
    fileprivate var typeMayDrawMark: Bool {
        if let memo = self as? any _ValueMemoWrapping { return ChildKind.menuMark.mayBeHandedOver(by: memo.memoizedContentType) }
        return ChildKind.menuMark.mayBeHandedOver(byView: self)
    }
}

// MARK: - The Column

/// The arithmetic of a menu's column of marks.
package enum MenuMarkColumn {
    /// The cells before a label in a menu whose marks are `column` cells wide:
    /// the column and the blank after it, or none in a menu with no marks.
    package static func lead(_ column: Int) -> Int {
        column > 0 ? column + 1 : 0
    }

    /// `mark` with blanks after it to fill the column.
    package static func filling(_ mark: String, column: Int) -> String {
        mark + String.spaces(max(0, column - mark.strippedLength))
    }
}

extension EnvironmentValues {
    private struct MenuMarkColumnKey: EnvironmentKey {
        static let defaultValue = 0
    }

    /// The cells of the widest mark among the items of the menu this row is
    /// in, the blank after it apart: 0 in a menu with no marks, whose labels
    /// start at its rows' leading edge.
    ///
    /// Set by the menu on each of its rows, and stated afresh by each menu: a
    /// submenu's items have marks, or none, of their own.
    package var menuMarkColumn: Int {
        get { self[MenuMarkColumnKey.self] }
        set { self[MenuMarkColumnKey.self] = newValue }
    }

    private struct MenuRowHasMarkKey: EnvironmentKey {
        static let defaultValue = false
    }

    /// Whether the menu row below draws a mark of its own at the start of its
    /// label, filled to ``menuMarkColumn``, so the row adds no blank before it.
    package var menuRowHasMark: Bool {
        get { self[MenuRowHasMarkKey.self] }
        set { self[MenuRowHasMarkKey.self] = newValue }
    }
}

extension SwitchIndicatorGlyphs {
    /// The cells a switch takes in `environment`: its knob and the blank half
    /// of its track, and the caps or brackets round them.
    @MainActor static func width(in environment: EnvironmentValues) -> Int {
        let style = environment.effectiveToggleCharacterSet
        if !style.openBracket.isEmpty {
            return (style.openBracket + asciiKnob + " " + style.closeBracket).strippedLength
        }
        if let track = ControlEnds.SwitchTrack(in: environment) { return track.width }
        return knob(for: style).strippedLength + 1
    }
}
