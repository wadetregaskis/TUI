//  🖥️ TUI — A Terminal UI framework for Swift
//  ContainerViewCore+Glide.swift
//
//  A bordered box resized under an animation, drawn at a size gliding from
//  the old one to the new in whole cells (`RenderContext.glidingSize`), while
//  its frame is the new size from the frame of the change. Growing, it draws
//  smaller than its frame, and what it holds past its rule is not drawn.
//  Shrinking, it draws past its frame, over what came before it and under
//  what comes after, as a stack's gliding children are drawn; and what was
//  inside it and is now past its rule, a view leaving where it was, is cut
//  at the rule. What it carried past its old outline is drawn as it was.
//
//  Created by Wade Tregaskis
//  License: MIT

extension _ContainerViewCore {
    /// What a bordered box draws on a frame it glides on: its body cut or
    /// padded to the rows its presented size has, the inner width that size
    /// has, and the size it lays itself out at, the canvas it is drawn onto.
    struct GlidingDrawing {
        var body: FrameBuffer
        var innerWidth: Int
        var width: Int
        var height: Int
    }

    /// How a bordered box whose body is `body`, its footer `footer`, `innerWidth`
    /// wide between its walls, is drawn on this frame, or `nil` where it is
    /// drawn at its size, as on every frame nothing resizes it.
    func glidingDrawing(
        body: FrameBuffer, footer: FrameBuffer?, innerWidth: Int, context: RenderContext
    ) -> GlidingDrawing? {
        // A sheet's own box: a presentation sizes itself by rules of its
        // own, which A-FB16-1 leaves alone until the owner rules on them.
        guard context.environment.sheetDetentHeight == nil, context.environment.sheetProposedWidth == nil else {
            return nil
        }
        let footerRows = footer.map { $0.isEmpty ? 0 : $0.height + (style.showFooterSeparator ? 1 : 0) } ?? 0
        let width = innerWidth + 2
        let height = body.height + footerRows + 2
        guard let presented = context.glidingSize(width: width, height: height) else { return nil }
        let inner = max(0, presented.width - 2)
        // The footer stays whole against the bottom rule; the body takes
        // the difference.
        let rows = max(0, body.height + presented.height - height)
        var drawn = body
        if inner < drawn.width || rows < drawn.height {
            drawn = drawn.clamped(toWidth: min(inner, drawn.width), height: min(rows, drawn.height))
        }
        if rows > drawn.height {
            drawn.lines.append(contentsOf: repeatElement(String.spaces(drawn.width), count: rows - drawn.height))
        }
        // What lay inside the box where the glide started and lies past its
        // rule now, in the body's cells: below the rows it has, and beside
        // the columns.
        let fromRows = body.height + presented.fromHeight - height
        let fromInner = presented.fromWidth - 2
        let across = max(fromInner, inner)
        drawn.coverOverflow(underRects: [
            (x: 0, y: rows, width: across, height: fromRows - rows),
            (x: inner, y: 0, width: fromInner - inner, height: max(fromRows, rows)),
        ])
        return GlidingDrawing(body: drawn, innerWidth: inner, width: width, height: height)
    }

    /// `assembled` as the box hands it back: never bigger than the space it
    /// was given, its interior filed as a selection scope where it keeps a
    /// selection inside. On a frame it glides on (`glide`), the interior is
    /// the one drawn, and the box is placed on a canvas the size it lays
    /// itself out at, what reaches past the canvas drawn past it in the
    /// stacking order (``FrameBuffer/layered(_:width:height:splitsOverhang:wakeToken:context:)``).
    func finished(
        _ assembled: FrameBuffer, gliding glide: GlidingDrawing?, hasBorder: Bool, context: RenderContext
    ) -> FrameBuffer {
        var drawn = glide == nil
            ? assembled.clamped(toWidth: context.availableWidth, height: context.availableHeight) : assembled
        if hasBorder, style.keepsSelectionInside { fileInterior(of: &drawn, context: context) }
        guard let glide else { return drawn }
        return FrameBuffer.layered(
            [(drawn, 0, 0)], width: min(glide.width, max(0, context.availableWidth)),
            height: min(glide.height, max(0, context.availableHeight)), splitsOverhang: true,
            wakeToken: "border-glide-\(context.identity.path)", context: context)
    }
}
