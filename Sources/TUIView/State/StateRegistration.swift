//  🖥️ TUI — A Terminal UI framework for Swift
//  StateRegistration.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Environment Registration

/// Publishes the active environment during a composite view's `body` evaluation
/// so `@Environment` resolves against it.
///
/// `@State` no longer self-hydrates here: it binds to its view's *own* render
/// identity in `renderToBuffer` / `measureChild` (see
/// `SlotPlan.prepareProperties(of:identity:storage:environment:isMeasuring:)`), not by construction order in
/// an enclosing scope.
package enum StateRegistration {
    /// The environment of the `body` currently being evaluated, or `nil`
    /// outside one.
    ///
    /// This is a **fallback**, not the mechanism. `@Environment` resolves
    /// primarily from a per-view reference box that the property walk
    /// (`PropertyWalk`) fills immediately before `body` —
    /// the equivalent of SwiftUI updating a `DynamicProperty` before its view's
    /// body runs, and what makes an `@Environment` read work inside a captured
    /// closure. This value covers only the paths that publish an environment
    /// without running that resolution — `App.body`'s, where a read the walk
    /// cannot reach looks here — and `@FocusState` reaching for a
    /// `FocusManager` before a `.focused` modifier has wired one.
    ///
    /// It is a `@TaskLocal` rather than a mutable global because the scoping is
    /// what the render pipeline actually wants — a value that exists for the
    /// duration of one `body` evaluation and nests — and because a global
    /// cannot express that safely under concurrency. Rendering is
    /// single-threaded on the run loop, so this is not fixing a production
    /// race; it removes one that the *tests* could hit, since suites run in
    /// parallel and more than one of them publishes an environment. A task
    /// local is per-task, so no test can write into another's scope.
    ///
    /// Only readable directly; publish it with ``withHydration(context:_:)`` or
    /// ``withHydration(environment:_:)``.
    package static var activeEnvironment: EnvironmentValues? { published?.environment }

    /// ``activeEnvironment``'s task local, which has to be `Sendable`. An
    /// environment is not, as SwiftUI's is explicitly not, for what it holds may
    /// not be: a key's value is the app's, of any type.
    ///
    /// `@unchecked` for exactly the scope below, which is synchronous: the value
    /// is read by the code `block` runs, on this thread, unless `block` makes a
    /// `Task`, which inherits the task local, and reads it on another thread.
    /// Such a read only copies out the key's value, which the view that wrote it
    /// handed to the environment. Nothing narrower exists: a lock will not hand
    /// a non-`Sendable` value out, and a main-actor static cannot be read by
    /// ``Environment/wrappedValue``, which is not isolated, without trapping.
    private struct PublishedEnvironment: @unchecked Sendable {  // swiftlint:disable:this concurrency_escape
        let environment: EnvironmentValues?
    }

    @TaskLocal private static var published: PublishedEnvironment?

    // Decisions B-DYNVFIX-3, option (c), the owner's ruling of 2026-10-26.
    /// The view an event's handler, a gesture's callback or a `.task` is
    /// running for, while it runs: what an `@Environment` inside a class
    /// property several views hold reads by — the environment of the holder
    /// that view is in (``ObjectHub/environment(dispatchedFrom:)``), so a
    /// sheet's Done calls the sheet's `dismiss`, not the page's. `nil`
    /// elsewhere — a body, a timer, a detached task — where the object reads
    /// its primary holder's at rest, as before.
    ///
    /// Bound with ``dispatching(from:_:)``. A `@TaskLocal`, so a `Task` made
    /// inside the scope carries it; a detached task, GCD and a `Timer` do not.
    @TaskLocal package static var dispatchingIdentity: ViewIdentity?

    /// Runs `body` as dispatched from `identity`'s view
    /// (``dispatchingIdentity``); as is, for `nil`.
    package static func dispatching<R>(from identity: ViewIdentity?, _ body: () -> R) -> R {
        guard let identity else { return body() }
        return $dispatchingIdentity.withValue(identity, operation: body)
    }

    /// Evaluates `block` with `context`'s environment published as
    /// ``activeEnvironment``. Needed whenever `view.body` is evaluated outside
    /// the normal `renderToBuffer` dispatch (e.g. in `measureChild`). The name
    /// is retained for its existing call sites.
    ///
    /// Nesting works by construction: an inner scope shadows an outer one and
    /// the outer value is restored when it returns.
    package static func withHydration<R>(context: RenderContext, _ block: () -> R) -> R {
        withHydration(environment: context.environment, block)
    }

    /// The environment-only form, for publishers that have no `RenderContext` —
    /// `App.body`, and tests exercising the fallback directly.
    package static func withHydration<R>(
        environment: EnvironmentValues?, _ block: () -> R
    ) -> R {
        $published.withValue(PublishedEnvironment(environment: environment), operation: block)
    }

    // Probe: Tools/SwiftUIProbes/Swift runtime layouts/stamp.out.
    /// The render pass under way where this is read, a serial of
    /// ``StateStorage/currentPass``'s, or `0` outside every pass: what each
    /// `@State` notes when it is made (``StateBacking/createdIn``).
    ///
    /// Bound from a pass's beginning to its end by whatever draws it
    /// (``StateStorage/inRenderPass(_:)``): the run loop, a snapshot render,
    /// the test harnesses' frames. Not around input dispatch, a task or a
    /// timer, so a `@State` made there notes `0`. A render no pass is bound
    /// around makes every `@State` note `0` too, and an object made there
    /// with a view value is then taken for one made before the pass.
    ///
    /// A task local, not a global the storage writes: a `@State` can be made
    /// on any thread, and a pass's binding must not reach another task's —
    /// the tests draw in parallel. Reading it costs a `@State`'s construction
    /// 4.5 to 7.7 ns over a 92 ns `init` (measured in isolation, arm64 `-O`).
    @TaskLocal package static var renderPass: UInt32 = 0
}
