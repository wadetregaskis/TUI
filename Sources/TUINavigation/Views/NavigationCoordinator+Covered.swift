//  🖥️ TUI — A Terminal UI framework for Swift
//  NavigationCoordinator+Covered.swift
//
//  A stack's screens under the one on top: rendered off-screen, for what their
//  bodies declare, on the frames where that can have changed.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

extension NavigationCoordinator {
    /// The journal kind of what a covered screen published.
    private static var publishedKind: EffectJournal.Kind { EffectJournal.Kind("navigation.coveredScreen") }

    /// The screen for `value`, pushed at `depth`, and which declaration made
    /// it; `nil` when nothing claims the value's type.
    ///
    /// What was kept of the screen is let go first, where what makes it now
    /// is not what made it last and the two screens are not the same
    /// (`RenderContext.noteScreenRemade`).
    ///
    /// - Parameters:
    ///   - value: The value on the path.
    ///   - depth: The screen's place on the path, the root's being `0`.
    ///   - place: The screen's own context.
    func screen(
        for value: AnyHashable, atDepth depth: Int, at place: RenderContext
    ) -> (view: AnyView, declaration: UInt64)? {
        let made = RenderObservation.observingBodyClosure(of: NavigationCoordinator.self, context: place) {
            declared(for: value, atDepth: depth)
        }
        guard !place.isMeasuring else { return made }
        let last = madeScreens[depth]
        madeScreens[depth] = made.map { MadeScreen(view: $0.view, declaration: $0.declaration, path: pathSerial) }
        if let last, let made, last.declaration != made.declaration || last.path != pathSerial {
            place.noteScreenRemade(from: last.view, to: made.view)
        }
        return made
    }

    /// Renders the covered screen at `depth` off-screen, for its body and
    /// nothing it draws, unless nothing it was rendered from has changed since
    /// it last was (`RenderContext.keepingCoveredScreen`).
    ///
    /// Isolated from focus and key events exactly as a modal's backdrop is. Its
    /// buffer (and with it every hit-test region) is dropped, so nothing on it
    /// can be reached; what survives is its `@State`, which `endRenderPass`
    /// would otherwise prune the moment it stopped rendering, and the
    /// destinations it declares.
    ///
    /// `withThrowawayFrameDemand` because the buffer is dropped WHOLE. A
    /// covered screen that read the pulse phase, or asked the scheduler for a
    /// lattice, went on driving the loop at its own rate from behind the
    /// screen covering it — the isolation covers every channel by which the
    /// invisible screen could reach the USER, and left it the two by which it
    /// reached the CLOCK.
    ///
    /// Its lazy containers draw none of their rows meanwhile, keeping their
    /// state for the pop (`isCoveredByPushedScreen`).
    ///
    /// - Parameters:
    ///   - view: The screen's view.
    ///   - declaration: Which declaration made it (``screen(for:atDepth:at:)``),
    ///     or `nil` for the root.
    ///   - depth: The screen's place on the path, the root's being `0`.
    ///   - place: The screen's own context: where it is, and what it is drawn
    ///     in, on top.
    ///   - draw: Draws it, in that context hidden.
    func renderCovered(
        _ view: AnyView, declaration: UInt64?, depth: Int, at place: RenderContext, draw: (RenderContext) -> Void
    ) {
        place.keepingCoveredScreen(view, declaration: declaration, path: pathSerial) {
            var backdrop = place.isolatedForBackground()
            backdrop.environment.isCoveredByPushedScreen = true
            // Collect the screen's title while it renders: the bar draws for
            // the screen on top, so nothing else sees a covered one's name.
            let preferences = backdrop.environment.preferenceStorage
            preferences?.push()
            let mayRest = backdrop.withThrowawayFrameDemand { hidden in
                draw(hidden)
                return hidden.environment.volatileReadTracker?.mayRestWhileCovered ?? false
            }
            // A pushed screen's zoom is its own, not the stack's above.
            let published = preferences?.pop { if depth > 0 { $0.removeValue(for: NavigationZoomKey.self) } }
            // The title stays recorded while the path stands, and a path that
            // moved renders the screen. The preference stack is rebuilt each
            // pass, so what the screen published above the stack is said again
            // on every frame the render is left out.
            recordTitle(published?[NavigationTitleKey.self] ?? "", atDepth: depth, buried: true)
            if let published, let journal = place.recordingEffectJournal {
                journal.append(
                    EffectJournal.Entry(
                        kind: Self.publishedKind, channelToken: place.environment.keyChannelToken
                    ) { served in
                        let preferences = served.environment.preferenceStorage
                        preferences?.push()
                        preferences?.pop { $0 = published }
                    })
            }
            return mayRest
        }
    }
}
