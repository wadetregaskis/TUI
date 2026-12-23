//  🖥️ TUI — A Terminal UI framework for Swift
//  WindowedRowFade+Lines.swift
//
//  The glides of a container that composes its rows as lines rather than
//  drawing each as a picture: a `List`, a `Table` (owner ruling WINDOWED-GLIDE
//  b, 2026-12-06). Such a container knows where each row is only on screen —
//  its window is a row index and the lines scrolled off that row, with no
//  line of the row's own in its content to place it by, as a lazy stack has —
//  so a row's glide is kept as how far it is drawn off its place, not as the
//  place: a scroll, which moves every row on screen alike, leaves a glide
//  where it was among the rows, and a row's glide is started only by how far
//  it moved among them.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

extension WindowedRowFade {
    /// How many lines each of `rows` is drawn below its place on this frame
    /// (above where negative), `0` at its place, or `nil` where every one of
    /// them is at its place — nearly every frame: a row the frame of an
    /// animated change moved among the rows glides there from where it was,
    /// as a lazy stack's does (``place(of:x:y:)``), and lands on it.
    ///
    /// Each row is its identity and the line its first line falls on among
    /// the container's row lines, the lines scrolled off above counted
    /// (negative). Every row the container drew must have been told of first
    /// (``presence(of:x:y:drawsSomething:key:)``); this keeps its line for
    /// the next frame.
    ///
    /// The rows on screen moved by the window — a scroll, or the top-row hold
    /// keeping the rows on screen where they were as rows came above them —
    /// moved alike, and glide by none of it. Unless the window is at the top
    /// on both frames, which nothing scrolled, or kept the same first row at
    /// the same line, the first row drawn on both frames is taken to have
    /// moved only with the window: the rest glide by how far they moved
    /// beside it. A row the window did not draw last frame that the change
    /// brought on screen glides in by as much as the nearest row drawn on both
    /// frames moved (the one before it, else the one after), from past the
    /// window's edge, as SwiftUI's do; where that row did not move, it is
    /// placed directly.
    package mutating func lineGlides(of rows: [(identity: ViewIdentity, top: Int)]) -> [Int]? {
        guard !rows.isEmpty else { return nil }
        keepLines(of: rows)
        guard hasPast, glideAnimation != nil || !record.gliding.isEmpty else { return nil }
        // An animated scroll: every frame of it animates, and nothing moves
        // among the rows.
        if record.gliding.isEmpty, movedOnlyWithWindow(rows) { return nil }
        let shift = lineWindowShift(rows)
        let entering = glideAnimation == nil ? nil : enteringMoves(rows, windowShift: shift)
        let glides = rows.indices.map {
            lineGlide(of: rows[$0].identity, top: rows[$0].top, windowShift: shift, entering: entering?[$0])
        }
        return glides.contains { $0 != 0 } ? glides : nil
    }

    /// How far each of `rows` that the window did not draw last frame moved
    /// with the change, if it came on screen with it: as far as the nearest
    /// row drawn on both frames did, the one before it, else the one after,
    /// moved with the window by `windowShift`; `nil` for every other row, and
    /// all of them where no row was drawn on both frames. A row the change put
    /// in fades in where it is, and moved nowhere.
    private mutating func enteringMoves(
        _ rows: [(identity: ViewIdentity, top: Int)], windowShift: Int
    ) -> [Int?]? {
        var survivors = [Int?](repeating: nil, count: rows.count)
        var any = false
        for (index, row) in rows.enumerated() {
            guard let was = placeDrawnLastFrame(of: row.identity) else { continue }
            survivors[index] = was.y + windowShift - row.top
            any = true
        }
        guard any else { return nil }
        var moved = [Int?](repeating: nil, count: rows.count)
        var before: Int?
        for index in rows.indices {
            if let survivor = survivors[index] {
                before = survivor
                continue
            }
            let identity = rows[index].identity
            guard !record.arriving.contains(identity), !record.gliding.contains(identity) else { continue }
            moved[index] = before ?? survivors[index...].lazy.compactMap { $0 }.first
        }
        return moved
    }

    /// Writes this frame's line of each of `rows` into the rows drawn. They
    /// were told of in the order they come in, nearly always, so they are
    /// matched in step, and looked up by identity only past where they part.
    private mutating func keepLines(of rows: [(identity: ViewIdentity, top: Int)]) {
        var next = 0
        var place: [ViewIdentity: Int]?
        for index in drawn.indices {
            let identity = drawn[index].row.identity
            if place == nil, next < rows.count, rows[next].identity == identity {
                drawn[index].y = rows[next].top
                next += 1
                continue
            }
            if place == nil {
                var built: [ViewIdentity: Int] = [:]
                built.reserveCapacity(rows.count)
                for row in rows where built[row.identity] == nil { built[row.identity] = row.top }
                place = built
            }
            if let top = place?[identity] { drawn[index].y = top }
        }
    }

    /// Whether every one of `rows` drawn last frame too moved by just what the
    /// window did (``lineWindowShift(_:)``), so none glides: the frames of an
    /// animated scroll, which ask on every frame. Answered without a table of
    /// last frame's places — the rows drawn on both frames are one run of each
    /// frame's rows, in the same order, and the few outside it new — and
    /// `false`, for the full answer, wherever they are not.
    private func movedOnlyWithWindow(_ rows: [(identity: ViewIdentity, top: Int)]) -> Bool {
        let old = record.drawn
        guard !old.isEmpty, !rows.isEmpty else { return old.isEmpty }
        // Where the run starts: the first row drawn now among the old rows'
        // first few, or the first old row among the first few drawn now.
        var start: (now: Int, was: Int)?
        if let was = old.prefix(rows.count).firstIndex(where: { $0.row.identity == rows[0].identity }) {
            start = (0, was)
        } else if let now = rows.prefix(old.count).firstIndex(where: { $0.identity == old[0].row.identity }) {
            start = (now, 0)
        }
        // On a scroll one end of the rows always stays: past that, the full answer.
        guard let start else { return false }
        let moved = rows[start.now].top - old[start.was].y
        guard moved == (windowStayed(rows) ? 0 : moved) else { return false }
        var now = start.now
        var was = start.was
        while now < rows.count, was < old.count {
            guard rows[now].identity == old[was].row.identity, rows[now].top - old[was].y == moved else {
                return false
            }
            now += 1
            was += 1
        }
        // The rows drawn now outside the run came in at its ends — unless one
        // was drawn last frame too, somewhere else: a few at most on a scroll,
        // each looked for among the old rows.
        guard start.now + (rows.count - now) <= 8 else { return false }
        func wasDrawn(_ row: (identity: ViewIdentity, top: Int)) -> Bool {
            old.contains { $0.row.identity == row.identity }
        }
        return !rows[..<start.now].contains(where: wasDrawn) && !rows[now...].contains(where: wasDrawn)
    }

    /// Whether the window is at the top on both frames, or kept the same
    /// first row at the same line: moved by nothing (``lineWindowShift(_:)``).
    private func windowStayed(_ rows: [(identity: ViewIdentity, top: Int)]) -> Bool {
        guard let was = record.drawn.first, let first = rows.first else { return true }
        let atTop = first.top == 0 && drawn.first { $0.row.identity == first.identity }?.row.ordinal == 0
        if atTop, was.row.ordinal == 0, was.y == 0 { return true }
        return first.identity == was.row.identity && first.top == was.y
    }

    /// How far the rows on screen moved on this frame only because the window
    /// did (``lineGlides(of:)``).
    private mutating func lineWindowShift(_ rows: [(identity: ViewIdentity, top: Int)]) -> Int {
        if windowStayed(rows) { return 0 }
        for row in rows {
            if let place = placeDrawnLastFrame(of: row.identity) { return row.top - place.y }
        }
        return 0
    }

    /// How many lines the row at `identity`, whose first line is at `top`, is
    /// drawn off it on this frame.
    ///
    /// `entering` is how far it moved where the window did not draw it last
    /// frame and it came on screen with the change (``enteringMoves(_:windowShift:)``).
    private mutating func lineGlide(of identity: ViewIdentity, top: Int, windowShift: Int, entering: Int?) -> Int {
        let gliding = !record.gliding.isEmpty && record.gliding.contains(identity)
        let moved: Int
        if let was = placeDrawnLastFrame(of: identity) {
            // How far its place moved among the rows: where it was, moved with
            // the window, is where it is drawn first.
            moved = was.y + windowShift - top
        } else if !gliding, let entering {
            moved = entering
        } else {
            if gliding { record.gliding.remove(identity) }
            return 0
        }
        let key = glideKey(identity)
        if gliding {
            if moved != 0 {
                // Moved again part-way: on from where it is drawn, under this
                // frame's animation, or to its place at once without one.
                guard glideAnimation != nil else {
                    record.gliding.remove(identity)
                    return 0
                }
                let off =
                    storage.animations.presentedValue(
                        at: key, as: AnimatablePair<Double, Double>.self, nowNanos: nowNanos
                    ).map { ChildPlacement($0).y } ?? 0
                storage.animations.restart(key, at: ChildPlacement(x: 0, y: off + moved).animatable, nowNanos: nowNanos)
            }
        } else {
            guard glideAnimation != nil, moved != 0 else { return 0 }
            storage.animations.restart(key, at: ChildPlacement(x: 0, y: moved).animatable, nowNanos: nowNanos)
            record.gliding.insert(identity)
        }
        guard let off = self.gliding(identity, to: ChildPlacement(x: 0, y: 0)) else { return 0 }
        linesGliding += 1
        return off.y
    }
}
