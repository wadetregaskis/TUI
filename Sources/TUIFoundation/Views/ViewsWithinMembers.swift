//  🖥️ TUI — A Terminal UI framework for Swift
//  ViewsWithinMembers.swift
//
//  How a container that reads its content rather than drawing it — a dialog's
//  buttons, the titles of a control group's — looks into each member for the
//  control it is.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

/// What a visit to a view on the way into a member says to do next
/// (``View/forEachViewWithinMembers(in:carrying:visit:)``).
package enum ViewWithinStep {
    /// Look at the view inside this one.
    case goIn
    /// This is the view looked for, or one not to look into.
    case stop
}

extension View {
    /// Visits each member of this content (`SubviewGroup.groups(of:in:)`) and the views
    /// inside it, from the outside in, until `visit` says to stop: a modifier's
    /// content, a `ForEach` row behind its memo, what an `AnyView` erases, and the
    /// body of a view of the app's own — so a control is found wherever in the
    /// builder it was written, a view whose whole body is that control included.
    /// Not into a container: the views in a stack are not the member.
    ///
    /// - Parameters:
    ///   - content: The builder's content.
    ///   - scope: The context it is resolved in.
    ///   - carried: What the visits to one member hand from a view to the one
    ///     inside it: what its modifiers said. Each member starts from this.
    ///   - visit: Told each view, the context it is laid out in, and what is
    ///     carried to it.
    package func forEachViewWithinMembers<Carried>(
        in scope: RenderContext, carrying carried: Carried,
        visit: (any View, RenderContext, inout Carried) -> ViewWithinStep
    ) {
        for group in SubviewGroup.groups(of: self, in: scope) {
            for member in group.members {
                // The context each modifier passed on the way in hands its
                // content, for what it publishes (`\.isEnabled`). A throwaway walk,
                // with no render cache: an environment modifier notes the value it
                // sets for the caches below, compared once a pass, so a note made
                // here would answer for the drawn walk's; and nothing it passes is
                // memoised.
                var walk = member.child.renderContext(under: scope)
                walk.renderCache = nil
                walk.environment.renderCache = nil
                var current = member.memberView
                var carried = carried
                while visit(current, walk, &carried) == .goIn {
                    if let wrapper = current as? any SingleContentWrapper {
                        walk = wrapper.wrappedContentContext(walk) ?? walk
                        current = wrapper.wrappedContent
                    } else if let row = current as? any _ValueMemoWrapping {
                        // A `ForEach` row of an equatable element, memoized.
                        current = row.memoizedContent
                    } else if let erased = current as? AnyView {
                        current = erased.erasedView
                    } else {
                        // Its body reads what it reads under observation, as drawing
                        // it would, so a change to it asks for a frame: with the
                        // cache back.
                        var evaluating = walk
                        evaluating.renderCache = scope.renderCache
                        evaluating.environment.renderCache = scope.environment.renderCache
                        guard let body = CompositeBody(of: current, in: evaluating) else { break }
                        current = body.view
                        walk.identity = body.scope.identity
                    }
                }
            }
        }
    }
}

/// The body of a view of the app's own, evaluated in the context it is drawn
/// in, and the context its body is drawn in: what a walk looking for a view
/// looks through to find it. `nil` for a primitive, for a provider of
/// children, and where there is no state storage to bind the view's `@State`.
@MainActor
struct CompositeBody {
    let view: any View
    let scope: RenderContext

    init?<V: View>(of view: V, in scope: RenderContext) {
        guard V.Body.self != Never.self, !(V.self is any Renderable.Type), !(V.self is any ChildViewProvider.Type),
            scope.stateStorage != nil
        else { return nil }
        self.view = RenderWalk.evaluateCompositeBody(of: view, context: scope)
        self.scope = scope.withChildIdentity(type: V.Body.self)
    }
}
