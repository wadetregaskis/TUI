//  🖥️ TUI — A Terminal UI framework for Swift
//  TypeSelectValueReading+Views.swift
//
//  The views besides texts and rows of them whose type-select line is read
//  off their values (TYPESELECT-REST): a label, a symbol, a column whose
//  first line is a row of them, and the modifiers that draw their content's
//  words unchanged.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// MARK: - A label

@MainActor extension Label: TypeSelectLineReading {
    /// The label's line where its style draws it as TUI's own label styles
    /// do (``DefaultLabelStyle``, ``TitleAndIconLabelStyle``,
    /// ``TitleOnlyLabelStyle``): its icon, the environment's icon-to-title gap
    /// and its title side by side (`_IconAndTitle`), or its title alone where
    /// the icon shows nothing (``Label/body``). Read where its title is a
    /// `Text` and its icon a symbol or a `Text`, each one line, laid out
    /// beside each other at their own widths; a title or icon of any other
    /// view, and a style of the app's own, are drawn.
    ///
    /// The icon's tint and the decorations it is spared draw no other words.
    func typeSelectLine(context: RenderContext, into pieces: inout [TypeSelectLine.Piece]) -> TypeSelectLine.Extent? {
        let environment = context.environment
        let style = environment.labelStyleChain.style
        let titleOnly = style is TitleOnlyLabelStyle
        guard titleOnly || style is DefaultLabelStyle || style is TitleAndIconLabelStyle,
            let title = title as? Text
        else { return nil }
        let showsIcon =
            !titleOnly && iconIsVisible
            && !_SymbolIcon.drawsNothing(asIcon: icon, drawingSymbols: environment.drawsSFSymbols)
        guard showsIcon else { return title.typeSelectLine(context: context, into: &pieces) }
        guard let iconExtent = typeSelectIconLine(context: context, into: &pieces) else { return nil }
        let gap = pieces.count
        pieces.append(.words(""))
        guard let titleExtent = title.typeSelectLine(context: context, into: &pieces) else { return nil }
        // `HStack(spacing:)`'s one gap, charged between two views that draw.
        let spacing = max(0, environment.labelIconToTitleSpacing)
        let charged = iconExtent.width > 0 && titleExtent.width > 0 ? spacing : 0
        pieces[gap] = .words(String.spaces(charged))
        return TypeSelectLine.Extent(width: iconExtent.width + charged + titleExtent.width, fills: false)
    }

    /// The icon's line, in the frame of the reserved width where the
    /// environment reserves one (`labelReservedIconWidth`): the icon at its
    /// leading edge, and blanks to its width.
    private func typeSelectIconLine(
        context: RenderContext, into pieces: inout [TypeSelectLine.Piece]
    ) -> TypeSelectLine.Extent? {
        let line: TypeSelectLine.Extent?
        switch icon {
        case let symbol as _SymbolIcon: line = symbol.typeSelectLine(context: context, into: &pieces)
        case let image as Image: line = image.typeSelectLine(context: context, into: &pieces)
        case let text as Text: line = text.typeSelectLine(context: context, into: &pieces)
        default: return nil
        }
        guard let line, let reserved = context.environment.labelReservedIconWidth else { return line }
        // An icon wider than its frame is cut by it.
        let width = max(0, reserved)
        guard line.width <= width else { return nil }
        pieces.append(.words(String.spaces(width - line.width)))
        return TypeSelectLine.Extent(width: width, fills: false)
    }
}

// MARK: - A symbol

@MainActor extension _SymbolIcon: TypeSelectLineReading {
    /// The symbol's glyph as its ``body`` draws it, a `Text` of it — nothing
    /// where the symbol does not draw. A glyph effect draws the glyph as it
    /// plays, but not in a measure, which type select's drawing is: read
    /// there, and where no effect is set.
    func typeSelectLine(context: RenderContext, into pieces: inout [TypeSelectLine.Piece]) -> TypeSelectLine.Extent? {
        let environment = context.environment
        guard SFSymbol.draws(named: name, drawingSymbols: environment.drawsSFSymbols) else {
            // `Text(verbatim: "")`: no cells, and no gap beside it.
            pieces.append(.words(""))
            return TypeSelectLine.Extent(width: 0, fills: false)
        }
        #if canImport(Symbols)
            guard context.isMeasuring || environment.symbolGlyphEffect == nil else { return nil }
        #endif
        return Text(verbatim: Self.glyph(for: name, variants: environment.symbolVariants))
            .typeSelectLine(context: context, into: &pieces)
    }
}

@MainActor extension Image: TypeSelectLineReading {
    /// A symbol's line (``_SymbolIcon``), which is what its ``body`` draws; a
    /// picture's is drawn.
    func typeSelectLine(context: RenderContext, into pieces: inout [TypeSelectLine.Piece]) -> TypeSelectLine.Extent? {
        guard case .symbol(let name) = content else { return nil }
        return _SymbolIcon(name: name).typeSelectLine(context: context, into: &pieces)
    }
}

// MARK: - A column

@MainActor extension _VStackCore: TypeSelectLineReading {
    /// The column's first line, where it draws every child whole, each one
    /// line: then its first child is its first line, at the column's
    /// alignment, which the trimming takes off. Read where every child is a
    /// view whose line is known, none wider than the column's width, and all
    /// of them, with the column's gaps, as tall as the height offered or
    /// less, so each is dealt its own line (`dealtHeights`). A spacer, a
    /// child of no width — which may be dealt no line — and a lazy or
    /// windowed column are drawn.
    ///
    /// Its width is its widest child's, which is not this line's: a row of
    /// a column is drawn (``TypeSelectLine/Extent/isColumn``).
    func typeSelectLine(context: RenderContext, into pieces: inout [TypeSelectLine.Piece]) -> TypeSelectLine.Extent? {
        guard overflow == .clip, spacing >= 0, !isLazyContainer else { return nil }
        let children = resolveChildViews(from: content, context: context)
        guard !children.isEmpty, children.count + spacing * (children.count - 1) <= context.availableHeight
        else { return nil }
        // The later children's lines are read only to know each is one line,
        // and fits.
        var later: [TypeSelectLine.Piece] = []
        var first: TypeSelectLine.Extent?
        for child in children {
            guard !child.isDeparting, !child.isSpacer else { return nil }
            let childContext = child.renderContext(under: context)
            let line: TypeSelectLine.Extent?
            if first == nil {
                line = TUIFoundation.typeSelectLine(of: child.wrappedView, context: childContext, into: &pieces)
            } else {
                later.removeAll(keepingCapacity: true)
                line = TUIFoundation.typeSelectLine(of: child.wrappedView, context: childContext, into: &later)
            }
            guard let line, !line.isColumn, line.width > 0, line.width <= context.availableWidth else { return nil }
            if first == nil { first = line }
        }
        guard let first else { return nil }
        return TypeSelectLine.Extent(width: first.width, fills: first.fills, isColumn: true)
    }
}

// MARK: - Modifiers that draw their content's words

@MainActor extension BadgeModifier: TypeSelectLineReading {
    /// Its content's line: the badge is a value in the environment, which a
    /// list draws at the row's trailing edge, not in its content.
    func typeSelectLine(context: RenderContext, into pieces: inout [TypeSelectLine.Piece]) -> TypeSelectLine.Extent? {
        TUIFoundation.typeSelectLine(of: content, context: badgeContext(context), into: &pieces)
    }
}

@MainActor extension _SwipeActionsView: TypeSelectLineReading {
    /// Its content's line, in a measure, which draws its content alone: the
    /// actions are drawn over the row only as it is swiped.
    func typeSelectLine(context: RenderContext, into pieces: inout [TypeSelectLine.Piece]) -> TypeSelectLine.Extent? {
        guard context.isMeasuring else { return nil }
        return TUIFoundation.typeSelectLine(of: content, context: context, into: &pieces)
    }
}
