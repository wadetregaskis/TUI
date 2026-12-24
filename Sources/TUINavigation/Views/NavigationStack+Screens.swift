//  🖥️ TUI — A Terminal UI framework for Swift
//  NavigationStack+Screens.swift
//
//  What a navigation stack draws its pushed screens in, and the drawing of
//  the ones another screen covers.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

extension _NavigationStackCore {
    /// `context`, the stack's own, as the screen at `depth` is drawn in it:
    /// under the bar, with its place on the path and the way back.
    func contextOfScreen(depth: Int, in context: RenderContext) -> RenderContext {
        var screenContext = context.withAvailableSize(
            width: max(0, context.availableWidth),
            height: max(0, context.availableHeight - NavigationBar.height))
        setScreenEnvironment(of: &screenContext, depth: depth, stack: context)
        return screenContext
    }

    /// Sets what a pushed screen reads of the stack it is on: measured as well
    /// as drawn. The screen a view destination pushes is one value for as long
    /// as its link is, so whatever its body was last evaluated in is what its
    /// `@Environment` reads in an action. Measured without this, by a stack
    /// around the navigation stack, its button's `dismiss()` was the window's.
    func setScreenEnvironment(of screen: inout RenderContext, depth: Int, stack context: RenderContext) {
        // Escape and `\.dismiss` both mean "go back" from inside a pushed
        // screen, which is what SwiftUI's dismiss does in a stack.
        // One box for the stack's life, kept at its identity, not in the
        // coordinator, which its action holds: a new action each render
        // differed from the last on every frame, and every memo in a pushed
        // screen keyed by its environment missed on every frame
        // (`presentationDismissAction`).
        let coordinator = coordinator
        screen.environment.dismiss = presentationDismissAction(
            context: context, propertyIndex: StateStorage.StateKey.navigationStackDismissIndex
        ) {
            coordinator.pop()
        }
        screen.environment.navigationScreenDepth = depth
    }

    // Measured: `Tools/SwiftUIProbes/Covered navigation root (NAV-HIDDEN)/covered-middle.out`,
    // cases E and F. Built as option (a) of the report's decision, 2026-12-22.
    /// Draws the screens between the root and the one on top off-screen, as
    /// the covered root is drawn, each at the identity it had on top: for
    /// their bodies, and nothing they draw.
    ///
    /// SwiftUI runs a covered screen's body when what it reads changes,
    /// wherever it is on the path, and rebuilds the screen over it from what
    /// that body declares. These screens were kept (their state retained) but
    /// not drawn, so nothing they declared was declared again: a view a link
    /// on a pushed screen pushed, or its `navigationDestination(isPresented:)`
    /// or `(item:)`, went on showing the values it was built from when it was
    /// opened, and a `navigationDestination(for:)` there kept the values its
    /// closure captured. The same code on the root followed at once.
    ///
    /// Root first, so each screen is built by a destination declared this
    /// frame, or by one that still stands. A screen nothing has changed for is
    /// left alone (`NavigationCoordinator.renderCovered`), so a still stack
    /// costs what its top screen does, however deep it is.
    func renderCoveredScreens(_ elements: [AnyHashable], context: RenderContext) {
        for depth in 1..<max(1, elements.count) {
            let screen = contextOfScreen(depth: depth, in: context)
                .withChildIdentity(type: NavigationScreen.self, index: depth)
            // Asked on every frame, for a value: it runs no body.
            let declared = observingBodyClosure(of: Self.self, context: screen) {
                coordinator.declared(for: elements[depth - 1], atDepth: depth)
            }
            guard let declared else {
                coordinator.recordTitle("", atDepth: depth, buried: true)
                continue
            }
            coordinator.renderCovered(
                declared.view, declaration: declared.declaration, depth: depth, at: screen
            ) { hidden in _ = TUIView.renderToBuffer(declared.view, context: hidden) }
        }
    }
}
