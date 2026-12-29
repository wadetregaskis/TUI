//  🖥️ TUI — A Terminal UI framework for Swift
//  ListSeparatorStyle.swift
//
//  What a list's separators look like, and so what they cost: a rule line of
//  its own, or a hairline that takes no row (decisions A-D6L-2).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

// MARK: - The look

/// How the separators of the lists below are drawn — a TUI-only choice beside
/// SwiftUI's ``View/listRowSeparator(_:edges:)`` family, which says WHETHER a
/// separator shows and in which colour, and is untouched by this.
///
/// SwiftUI has no such choice because a window has no rows to spend: its
/// separator is a hairline between two rows and costs nothing. In a terminal a
/// line drawn with cells is a whole row, which doubles a list of one-line rows.
/// A terminal that draws Kitty graphics pictures outside its cell grid can draw
/// the hairline instead, a pixel or two thick on the boundary between two rows,
/// at no cost in rows; others cannot. A hairline is a picture, so
/// ``View/terminalGraphics(_:)`` with `false`, on the list or above it, leaves
/// that terminal's lists as any other's.
///
/// ```swift
/// List(items) { item in
///     Text(item.name)
/// }
/// .listSeparatorStyle(.line)   // a rule line of its own, on every terminal
/// ```
///
/// What `.automatic` visibility means follows from the look:
///
/// | Look | Separator `.automatic` | `.visible` |
/// |---|---|---|
/// | `.hairline` | shown, as SwiftUI's default: under `.automatic`, `.inset`, `.bordered`, `.plain` and `.surface`; hidden under `.sidebar`, `.insetGrouped` and `.grouped` | a hairline |
/// | `.line` | hidden: no built-in style spends a row on one unasked | a rule line of its own |
///
/// So by default (`.automatic`), a list on a terminal that draws hairlines —
/// such as Ghostty — has SwiftUI's separators and the density of one without
/// them, and a list anywhere else looks as it always has.
public enum ListSeparatorStyle: Sendable, Equatable {
    /// A hairline where the terminal draws one, a rule line elsewhere.
    /// The default.
    case automatic
    /// A faint `─` rule on a line of its own, below the row it separates —
    /// what every terminal can draw, at the price of a row.
    case line
    /// A line a pixel or two thick along the top of the next row, which takes
    /// no row on any terminal and is drawn only where the terminal can draw
    /// it — on any other, the rows simply have no line between them.
    case hairline
}

extension EnvironmentValues {
    private struct ListSeparatorStyleKey: EnvironmentKey {
        static let defaultValue = ListSeparatorStyle.automatic
    }

    /// How the separators of the lists in this subtree are drawn. Set via
    /// ``View/listSeparatorStyle(_:)``.
    public var listSeparatorStyle: ListSeparatorStyle {
        get { self[ListSeparatorStyleKey.self] }
        set { self[ListSeparatorStyleKey.self] = newValue }
    }

    /// Whether a hairline can be drawn in this subtree on the terminal in front
    /// of the app (``KittyGraphics/isHairlineSupported``).
    ///
    /// A hairline is a picture in the border's colour, so there is none where
    /// the subtree has the terminal's pictures off (`.terminalGraphics(false)`),
    /// nor at ``ColorDepth/noColor``, where, like a gradient's picture, it is
    /// colour that nobody asked for.
    var canDrawListHairlines: Bool {
        KittyGraphics.isHairlineSupported && terminalGraphics && ColorDepth.current > .noColor
    }

    /// Whether the separators of the lists in this subtree are hairlines, which
    /// take no row, rather than rule lines: `.automatic` is a hairline wherever
    /// one can be drawn (``canDrawListHairlines``).
    var listSeparatorsAreHairlines: Bool {
        switch listSeparatorStyle {
        case .automatic: canDrawListHairlines
        case .line: false
        case .hairline: true
        }
    }

    /// Whether a separator left `.automatic` shows in the lists in this
    /// subtree: only under a hairline look, and then as SwiftUI's default
    /// does — in every style but `.sidebar` and the grouped two,
    /// `.insetGrouped` and `.grouped` (``ListSeparatorStyle``).
    var listSeparatorsShowByDefault: Bool {
        guard listSeparatorsAreHairlines else { return false }
        let style = listStyle
        return !(style is SidebarListStyle || style.isGrouped)
    }
}

// MARK: - The modifier

extension View {
    /// Sets how the separators of the lists in this view are drawn: a
    /// hairline that takes no row, where the terminal can draw one, or a rule
    /// line of its own.
    ///
    /// A TUI-only modifier. SwiftUI's separator modifiers say whether a
    /// separator shows and in which colour; this says what one costs. See
    /// ``ListSeparatorStyle`` for what each look draws, and what `.automatic`
    /// visibility means under it.
    ///
    /// Written on a `List`, or above one, it applies to every row and section
    /// separator of the lists below.
    ///
    /// - Parameter style: The look. The default is `.automatic`.
    nonisolated public func listSeparatorStyle(_ style: ListSeparatorStyle) -> some View {
        environment(\.listSeparatorStyle, style)
    }
}
