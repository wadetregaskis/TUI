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

extension TextFieldHandler {
    /// A left drag the field captured, held past an end of its content.
    struct EdgeDrag {
        /// The characters a tick takes the selection's head on by: back past
        /// the start, on past the end.
        let step: Int

        /// The press the drag is the gesture of. The repeat goes on only while
        /// the dispatcher holds it (``MouseEventDispatcher/leftPressHeld``).
        let press: MouseEventDispatcher.LeftPress

        /// When the next character is due, or `0` until a frame has seen the
        /// drag.
        var nextFireNanos: Int64 = 0
    }

    /// Notes a drag's report: held `step` past an end it starts the repeat, or
    /// keeps it at the tick that is due; over the content (`nil`) it ends it.
    func noteEdgeDrag(step: Int?, press: MouseEventDispatcher.LeftPress?) {
        guard let step, let press else {
            edgeDrag = nil
            return
        }
        let due = edgeDrag.flatMap { $0.press == press && $0.step == step ? $0.nextFireNanos : nil } ?? 0
        edgeDrag = EdgeDrag(step: step, press: press, nextFireNanos: due)
    }

    /// Takes the selection of a drag held past an end on by a character, on
    /// each tick of the scroll bars' auto-repeat; the field scrolls to the
    /// selection's head, as it does to any caret. Called by the render before
    /// the content is laid out, so the frame shows the character.
    @MainActor
    func driveEdgeDrag(context: RenderContext) {
        guard !context.isMeasuring, var edge = edgeDrag else { return }
        guard context.environment.mouseEventDispatcher?.leftPressHeld == edge.press else {
            edgeDrag = nil
            return
        }
        let ticks = ScrollbarRenderer.autoRepeatIntervalTicks
        let now = context.environment.frameNowNanos
        if edge.nextFireNanos == 0 {
            edge.nextFireNanos = AnimationClock.nanoseconds(ofRepeatTicks: ticks, afterStepAt: now)
        } else if now >= edge.nextFireNanos {
            let head = cursorPosition + edge.step
            // At the end of the text there is nothing to bring on: the repeat
            // stops until the pointer moves again.
            guard head >= 0, head <= text.wrappedValue.count else {
                edgeDrag = nil
                return
            }
            if !extendRun(to: head) { cursorPosition = head }
            publishSelection()
            edge.nextFireNanos = AnimationClock.nanoseconds(ofRepeatTicks: ticks, afterStepAt: now)
        }
        edgeDrag = edge
        context.requestAnimation(token: "textfield-edgedrag-\(context.identity.path)", frameTicks: ticks)
    }
}
