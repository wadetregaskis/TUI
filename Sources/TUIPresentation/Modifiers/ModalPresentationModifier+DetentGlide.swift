//  🖥️ TUI — A Terminal UI framework for Swift
//  ModalPresentationModifier+DetentGlide.swift
//
//  A modal sheet whose detent changes under an animation glides to its new
//  height a row at a time, as a bordered box glides to its new size
//  (`RenderContext.glidingSize`): its content is laid out at the height the
//  glide has reached on each frame, against the bottom edge it rests on.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

/// The owner a sheet's detent glide is keyed by: the presenter's identity,
/// below it this type.
private enum SheetDetentGlide {}

extension ModalPresentationModifier {
    // A-FB16-1 option 2 reaches a sheet's own box (owner, 2026-12-15,
    // Q1215-GLIDE-SHEET: "yes").
    /// The height a modal sheet at rest at `height` rows is drawn at on this
    /// frame, part of the way from the detent it had, or `nil` when it is
    /// drawn at `height`: on every frame but the ones it glides on.
    ///
    /// The glide is the box glide's, in rows: kept in the ``AnimationStore``,
    /// interrupted and merged as every animated value is, held still by reduce
    /// motion, and not started by a change nothing animates, such as a step of
    /// the grabber, or by the sheet's appearance. A live sheet is docked in
    /// rows its page is laid out short by, and does not glide.
    ///
    /// Keyed below the presenter's identity, so the glide is never the one of
    /// a bordered box drawn at that identity.
    @MainActor
    static func glidingDetentHeight(_ height: Int, context: RenderContext) -> Int? {
        var glide = context
        glide.identity = context.identity.child(erasedType: SheetDetentGlide.self, index: 0)
        return glide.glidingSize(width: 0, height: height)?.height
    }
}
