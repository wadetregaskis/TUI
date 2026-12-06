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
    /// beside it. A row the window did not draw last frame is placed directly.
    package mutating func lineGlides(of rows: [(identity: ViewIdentity, top: Int)]) -> [Int]? {
        guard !rows.isEmpty else { return nil }
        keepLines(of: rows)
        guard hasPast, glideAnimation != nil || !record.gliding.isEmpty else { return nil }
        let shift = lineWindowShift(rows)
        let glides = rows.map { lineGlide(of: $0.identity, top: $0.top, windowShift: shift) }
        return glides.contains { $0 != 0 } ? glides : nil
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

    /// How far the rows on screen moved on this frame only because the window
    /// did (``lineGlides(of:)``).
    private mutating func lineWindowShift(_ rows: [(identity: ViewIdentity, top: Int)]) -> Int {
        guard let was = record.drawn.first, let first = rows.first else { return 0 }
        let atTop = first.top == 0 && drawn.first { $0.row.identity == first.identity }?.row.ordinal == 0
        if atTop, was.row.ordinal == 0, was.y == 0 { return 0 }
        if first.identity == was.row.identity, first.top == was.y { return 0 }
        for row in rows {
            if let place = placeDrawnLastFrame(of: row.identity) { return row.top - place.y }
        }
        return 0
    }

    /// How many lines the row at `identity`, whose first line is at `top`, is
    /// drawn off it on this frame.
    private mutating func lineGlide(of identity: ViewIdentity, top: Int, windowShift: Int) -> Int {
        let gliding = !record.gliding.isEmpty && record.gliding.contains(identity)
        guard let was = placeDrawnLastFrame(of: identity) else {
            if gliding { record.gliding.remove(identity) }
            return 0
        }
        // How far its place moved among the rows: where it was, moved with the
        // window, is where it is drawn first.
        let moved = was.y + windowShift - top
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
                storage.animations.settle(key, at: ChildPlacement(x: 0, y: off + moved).animatable, nowNanos: nowNanos)
            }
        } else {
            guard glideAnimation != nil, moved != 0 else { return 0 }
            storage.animations.settle(key, at: ChildPlacement(x: 0, y: moved).animatable, nowNanos: nowNanos)
            record.gliding.insert(identity)
        }
        guard let off = self.gliding(identity, to: ChildPlacement(x: 0, y: 0)) else { return 0 }
        linesGliding += 1
        return off.y
    }
}
