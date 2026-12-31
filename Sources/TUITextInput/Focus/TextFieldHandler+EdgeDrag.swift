//  🖥️ TUI — A Terminal UI framework for Swift
//  TextFieldHandler+EdgeDrag.swift
//
//  A drag selection held past either end of a field on one line carries on
//  into the text out of sight there, a character at a time, as a text
//  editor's does by rows (`TextEditor+EdgeDrag.swift`).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

/// Repeat clock shared by `TextField` and `TextEditor` while a left drag is
/// held past an edge of the control.
struct EdgeDragRepeater<Payload> {
    /// Control-specific drag state replayed on each auto-repeat tick.
    var payload: Payload

    /// The press the drag is the gesture of. The repeat goes on only while
    /// the dispatcher holds it (`MouseEventDispatcher.leftPressHeld`): the
    /// release ends it, and so does a newer press, which says this one's
    /// release was lost.
    let press: MouseEventDispatcher.LeftPress

    /// When the next step is due, or `0` until a frame has seen the drag.
    var nextFireNanos: Int64 = 0

    /// Starts or updates an edge-drag repeater, keeping `nextFireNanos` when
    /// the same press continues and `keepDue` holds.
    static func noting(
        _ existing: Self?, payload: Payload, press: MouseEventDispatcher.LeftPress,
        keepDue: (Payload) -> Bool = { _ in true }
    ) -> Self {
        let due = existing.flatMap { $0.press == press && keepDue($0.payload) ? $0.nextFireNanos : nil } ?? 0
        return Self(payload: payload, press: press, nextFireNanos: due)
    }

    /// Drives one render pass of the repeat, returning the updated repeater or
    /// `nil` once the press ends or `advance` reports there is nowhere further
    /// to go. Callers skip measure passes so pending repeats are preserved.
    @MainActor
    mutating func step(
        context: RenderContext, token: String, advance: (Payload) -> Bool
    ) -> Self? {
        guard context.environment.mouseEventDispatcher?.leftPressHeld == press else { return nil }
        let ticks = ScrollbarRenderer.autoRepeatIntervalTicks
        let now = context.environment.frameNowNanos
        if nextFireNanos == 0 {
            nextFireNanos = AnimationClock.nanoseconds(ofRepeatTicks: ticks, afterStepAt: now)
        } else if now >= nextFireNanos {
            guard advance(payload) else { return nil }
            nextFireNanos = AnimationClock.nanoseconds(ofRepeatTicks: ticks, afterStepAt: now)
        }
        context.requestAnimation(token: token, frameTicks: ticks)
        return self
    }
}

extension TextFieldHandler {
    /// Notes a drag's report: held `step` past an end it starts the repeat, or
    /// keeps it at the tick that is due; over the content (`nil`) it ends it.
    func noteEdgeDrag(step: Int?, press: MouseEventDispatcher.LeftPress?) {
        guard let step, let press else {
            edgeDrag = nil
            return
        }
        edgeDrag = EdgeDragRepeater.noting(edgeDrag, payload: step, press: press) { $0 == step }
    }

    /// Takes the selection of a drag held past an end on by a character, on
    /// each tick of the scroll bars' auto-repeat; the field scrolls to the
    /// selection's head, as it does to any caret. Called by the render before
    /// the content is laid out, so the frame shows the character.
    @MainActor
    func driveEdgeDrag(context: RenderContext) {
        guard !context.isMeasuring, var edge = edgeDrag else { return }
        edgeDrag = edge.step(context: context, token: "textfield-edgedrag-\(context.identity.path)") { step in
            let head = cursorPosition + step
            // At the end of the text there is nothing to bring on: the repeat
            // stops until the pointer moves again.
            guard head >= 0, head <= text.wrappedValue.count else { return false }
            if !extendRun(to: head) { cursorPosition = head }
            publishSelection()
            return true
        }
    }
}
