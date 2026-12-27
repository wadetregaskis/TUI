//  🖥️ TUI — A Terminal UI framework for Swift
//  Divider.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Divider

/// A visual separator between views.
///
/// `Divider` draws across the *minor* axis of the stack containing it, as
/// SwiftUI's does: a horizontal rule in a column, a vertical one in a row,
/// and horizontal anywhere that is not a stack. It draws in the palette's
/// border colour by default — a separator is chrome, not content — and
/// honours ``View/foregroundStyle(_:)-(S)`` when one is set.
///
/// # Example
///
/// ```swift
/// VStack {
///     Text("Section 1")
///     Divider()
///     Text("Section 2")
/// }
/// // Result:
/// // Section 1
/// // ─────────────
/// // Section 2
///
/// HStack {
///     Text("left")
///     Divider()
///     Text("right")
/// }
/// // Result:
/// // left │ right
/// ```
nonisolated public struct Divider: View, Equatable {
    /// The character used for the line, or `nil` to pick one from the axis of
    /// the enclosing stack.
    var character: Character?

    /// Creates a divider.
    ///
    /// It draws across the *minor* axis of the stack containing it, as
    /// SwiftUI's does: a horizontal `─` rule in a `VStack` (and anywhere that
    /// is not a stack), a vertical `│` one in an `HStack`.
    public init() {
        self.character = nil
    }

    /// Creates a divider with a custom character.
    ///
    /// The character is used whichever way the divider ends up drawing, since
    /// the caller has named a specific glyph; only ``init()`` picks one from
    /// the axis.
    ///
    /// A glyph two cells wide (an ideograph, most emoji) draws a vertical rule
    /// two cells wide, and a horizontal rule of as many glyphs as fit, a cell
    /// left blank where one does not. A glyph that takes no cell (a lone
    /// combining mark) cannot draw a rule, and the axis's own is drawn instead.
    ///
    /// - Parameter character: The character for the separator line.
    public init(character: Character) {
        self.character = character
    }

    @MainActor public var body: Never {
        fatalError("Divider is a primitive view")
    }
}

// MARK: - Divider Rendering

@MainActor extension Divider: Renderable, Layoutable {
    /// Whether this divider is a vertical rule, i.e. sits in a row.
    ///
    /// SwiftUI: "When contained in a stack, the divider extends across the
    /// minor axis of the stack, or horizontally when not in a stack." The
    /// minor axis of an `HStack` is the vertical one.
    private func isVertical(in context: RenderContext) -> Bool {
        context.environment.containerAxis == .horizontal
    }

    /// The glyph the rule is drawn in and the cells each one takes: the stated
    /// character, counted in cells and not as one character, or the axis's own
    /// rule where none was stated or the stated one takes no cell.
    private func drawnGlyph(vertical: Bool) -> (glyph: Character, cells: Int) {
        let rule: Character = vertical ? "│" : "─"
        guard let character else { return (rule, 1) }
        let cells: Int = character.terminalWidth
        return cells > 0 ? (character, cells) : (rule, 1)
    }

    public func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        // One cell across, flexible along the stack's minor axis so it spans
        // the row or column. In a row it must NOT be width-flexible: a
        // width-flexible child absorbs the row's whole slack, which pushed
        // the divider's siblings to the two ends.
        // Natural: one cell across either way, and which way is an environment
        // question (the enclosing stack's axis), not a question of budget.
        // A vertical rule is as wide as its glyph: two cells for a wide one.
        let vertical = isVertical(in: context)
        return (vertical
            ? ViewSize.flexibleHeight(width: drawnGlyph(vertical: true).cells, minHeight: 1)
            : ViewSize.flexibleWidth(minWidth: 1, height: 1))
            .declaringNaturalSize()
    }

    public func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // A closed menu's separator or a lazy stack's focus-walk probe:
        // a divider never registers a shortcut or a focus stop.
        if context.isFocusWalkProbe || context.environment.rendersForRegistrationsOnly { return FrameBuffer() }
        let paint = context.environment.foregroundStyle
        let rule = drawnRule(in: paint, context: context)
        // A shadowed foreground style casts its shadows from the rule drawn in
        // it (``ShapeStyle/shadow(_:)``).
        guard let paint else { return rule }
        return rule.castingShadows(of: paint, context: context, owner: Divider.self)
    }

    /// The rule, in `paint`'s colour — the foreground style's — or the
    /// palette's border.
    private func drawnRule(in paint: Paint?, context: RenderContext) -> FrameBuffer {
        let vertical = isVertical(in: context)
        let (glyph, cells) = drawnGlyph(vertical: vertical)
        // A separator is chrome, not content: it defaults to the palette's
        // muted border colour (matching SwiftUI's grey rule and the rules
        // containers draw), rather than shouting in the body-text colour. A
        // `.foregroundStyle(_:)` on or above it takes precedence.
        let palette = context.environment.palette
        let color = (paint?.representative ?? palette.border).resolve(with: palette)
        // The bytes state the opaque spelling and the alpha travels as a claim:
        // `foregroundStyle(.gray.opacity(0.5))` on a rule, or a theme whose
        // `border` role is faded. The rule is a single run of one colour, so its
        // claim is one rectangle over exactly the cells just drawn.
        if vertical {
            let height = max(1, context.availableHeight)
            let cell = ANSIRenderer.colorize(String(glyph), foreground: color.opaqueSpelling)
            var buffer = FrameBuffer(lines: Array(repeating: cell, count: height))
            buffer.opacityRegions = OpacityRegion.claim(
                width: cells, height: height, ink: color).map { [$0] } ?? []
            return buffer
        }
        // Clamped like the vertical branch above: `String(repeating:count:)`
        // requires a non-negative count, and the offered width can be negative
        // — a caller's `.frame(width: available - labelWidth)` on a terminal
        // too narrow for the label. A rule with no cells to draw draws none.
        // As many glyphs as fit whole — a count of cells is not a count of
        // glyphs once one takes two — and a blank for the cell left over.
        let width = max(0, context.availableWidth)
        let count: Int = width / cells
        let line = String(repeating: glyph, count: count)
        var buffer = FrameBuffer(
            text: ANSIRenderer.colorize(line, foreground: color.opaqueSpelling) + String.spaces(width - count * cells))
        buffer.opacityRegions = OpacityRegion.claim(
            width: count * cells, height: 1, ink: color).map { [$0] } ?? []
        return buffer
    }
}
