//  🖥️ TUI — A Terminal UI framework for Swift
//  NavigationStack+Screens.swift
//
//  What a navigation stack draws its pushed screens in.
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
}
