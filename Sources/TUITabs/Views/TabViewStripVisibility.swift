//  🖥️ TUI — A Terminal UI framework for Swift
//  TabViewStripVisibility.swift
//
//  A strip the selected tab's content hides: `.toolbar(.hidden, for: .tabBar)`
//  on a view in the tab, gathered as the tab draws and adopted a frame later.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

extension _TabViewCore {
    /// How this core draws: the style's look, but with no strip — the
    /// selected tab's content alone, as beside a sidebar — while that content
    /// hides the strip.
    func stripLook(_ context: RenderContext) -> _TabStripLook {
        let look = context.environment.tabStripLook
        switch look {
        case .compact, .bordered: return stripHidden(context) ? .sidebar : look
        case .sidebar, .page: return look
        }
    }

    /// Whether the selected tab's content hid the strip, on the last walk
    /// that drew it.
    private func stripHidden(_ context: RenderContext) -> Bool {
        stripHiddenBox(context)?.value ?? false
    }

    /// Where ``stripHidden(_:)`` is kept: a slot of this core's own, so a
    /// change to it is a change to the tab view, which draws again.
    private func stripHiddenBox(_ context: RenderContext) -> StateBox<Bool>? {
        context.stateStorage?.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: TabViewStateIndex.stripHidden),
            default: false)
    }

    /// Where the selected tab's content states the strip's visibility: one
    /// object for the life of the tab view, so its content's environment
    /// holds the same value on every walk.
    func stripStatements(_ context: RenderContext) -> TabBarVisibilityStatements? {
        context.stateStorage?.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: TabViewStateIndex.stripStatements),
            default: TabBarVisibilityStatements(in: context.environment)
        ).value
    }

    /// Adopts what the selected tab's content stated on this walk for the
    /// next frame: the strip is laid out before the content that hides it
    /// draws, so a change is drawn a frame later, as a change to the
    /// window's bars is. Writing the slot asks for that frame.
    ///
    /// Only for a style that has a strip to hide: beside a sidebar, and over
    /// pages, there is none.
    func adoptStripVisibility(_ statements: TabBarVisibilityStatements, context: RenderContext) {
        switch context.environment.tabStripLook {
        case .compact, .bordered: break
        case .sidebar, .page: return
        }
        let hidden = statements.declared == .hidden
        guard let box = stripHiddenBox(context), box.value != hidden else { return }
        box.value = hidden
    }
}
