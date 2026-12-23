//  🖥️ TUI — A Terminal UI framework for Swift
//  FocusStateTests.swift
//
//  The SwiftUI-shaped declarative focus API: `@FocusState`, `.focused(_:)`,
//  `.focused(_:equals:)`, `.defaultFocus(_:_:)`. Driven through the real render
//  path (the property walk + FocusManager), so the value↔focusID wiring and
//  the default-focus override are exercised end to end.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIFoundation
@testable import TUITestSupport
import TUITextInput
@testable import TUIView

// MARK: - Harness

private enum Field: Hashable { case name, email }

/// A reference cell so a test can capture a value produced inside a view body.
private final class Box<T> {
    var value: T
    init(_ value: T) { self.value = value }
}

@MainActor
@Suite("@FocusState declarative focus")
struct FocusStateTests {
    /// Renders `view` one frame with a real focus manager + storage, returning
    /// the manager so the test can inspect / drive focus.
    @discardableResult
    private func render<V: View>(
        _ view: V, tuiContext: TUIContext, focusManager: FocusManager
    ) -> FocusManager {
        var environment = EnvironmentValues()
        environment.focusManager = focusManager
        environment.applyRuntimeServices(from: tuiContext)
        let context = RenderContext(
            availableWidth: 40, availableHeight: 12,
            environment: environment, tuiContext: tuiContext)
        tuiContext.stateStorage.beginRenderPass()
        focusManager.beginRenderPass()
        _ = renderToBuffer(view, context: context)
        focusManager.endRenderPass()
        tuiContext.stateStorage.endRenderPass()
        return focusManager
    }

    // MARK: Bool binding

    private struct BoolHarness: View {
        @FocusState var active: Bool
        let binding: Box<FocusState<Bool>.Binding?>
        var body: some View {
            binding.value = $active
            return TextField("field", text: .constant("")).focused($active)
        }
    }

    @Test("A Bool @FocusState reflects and drives its control's focus")
    func boolBinding() {
        let tui = TUIContext()
        let manager = FocusManager()
        let bindingBox = Box<FocusState<Bool>.Binding?>(nil)
        let view = BoolHarness(binding: bindingBox)

        render(view, tuiContext: tui, focusManager: manager)
        // The single field auto-focuses, so the bound Bool reads true.
        #expect(bindingBox.value?.wrappedValue == true, "the focused field reads true")

        // Set it false → focus is relinquished, and the next frames leave it so:
        // the app's resignation is honoured (owner ruling O-12 (a), 2026-11-21).
        bindingBox.value?.wrappedValue = false
        render(view, tuiContext: tui, focusManager: manager)
        render(view, tuiContext: tui, focusManager: manager)
        #expect(
            bindingBox.value?.wrappedValue == false,
            "the field does not take the focus back by itself")
        #expect(manager.currentFocusedID == nil)
    }

    // MARK: Optional binding

    private struct FieldHarness: View {
        @FocusState var field: Field?
        let binding: Box<FocusState<Field?>.Binding?>
        var applyDefault = false
        var priority: DefaultFocusEvaluationPriority = .automatic
        var body: some View {
            binding.value = $field
            return VStack {
                TextField("name", text: .constant("")).focused($field, equals: .name)
                TextField("email", text: .constant("")).focused($field, equals: .email)
            }
            .defaultFocus($field, applyDefault ? .email : .name, priority: priority)
        }
    }

    /// The default's target (`.email`) is only shown when `showEmail` is set.
    private struct ConditionalHarness: View {
        @FocusState var field: Field?
        let binding: Box<FocusState<Field?>.Binding?>
        let showEmail: Box<Bool>
        var body: some View {
            binding.value = $field
            return VStack {
                TextField("name", text: .constant("")).focused($field, equals: .name)
                if showEmail.value {
                    TextField("email", text: .constant("")).focused($field, equals: .email)
                }
            }
            .defaultFocus($field, .email)
        }
    }

    // MARK: - Focused as it appears

    /// The email field appears with `.onAppear { field = .email }`: the write
    /// is made before the field's `.focused` has registered (an `onAppear`
    /// runs before its content draws), while the name field holds the focus.
    private struct AppearingFocusHarness: View {
        @FocusState var field: Field?
        let binding: Box<FocusState<Field?>.Binding?>
        let showEmail: Box<Bool>
        var body: some View {
            binding.value = $field
            return VStack {
                TextField("name", text: .constant("")).focused($field, equals: .name)
                if showEmail.value {
                    VStack {
                        TextField("email", text: .constant("")).focused($field, equals: .email)
                    }
                    .onAppear { field = .email }
                }
            }
        }
    }

    @Test("A @FocusState set in onAppear focuses the control that appears with it")
    func focusedAsItAppears() {
        let tui = TUIContext()
        let manager = FocusManager()
        let bindingBox = Box<FocusState<Field?>.Binding?>(nil)
        let showEmail = Box(false)
        let view = AppearingFocusHarness(binding: bindingBox, showEmail: showEmail)
        render(view, tuiContext: tui, focusManager: manager)
        render(view, tuiContext: tui, focusManager: manager)
        #expect(bindingBox.value?.wrappedValue == .name)
        showEmail.value = true
        render(view, tuiContext: tui, focusManager: manager)
        render(view, tuiContext: tui, focusManager: manager)
        #expect(bindingBox.value?.wrappedValue == .email, "the write was dropped: no control was bound to it yet")
    }

    // MARK: - One target, not a whole subtree

    /// `.focused($binding, equals:)` names ONE focusable. Applied to a
    /// container it used to force its id on EVERY focusable below: both fields
    /// resolved the same focusID, `FocusSection.register` silently dropped the
    /// duplicate, and the second field was unreachable by Tab/arrows while both
    /// drew the focused affordance. Only the first focusable takes the offer now.
    private struct SharedAssignmentHarness: View {
        @FocusState var field: Field?
        let binding: Box<FocusState<Field?>.Binding?>
        var body: some View {
            binding.value = $field
            return HStack {
                TextField("user", text: .constant(""))
                TextField("pass", text: .constant(""))
            }
            .focused($field, equals: .name)
        }
    }

    @Test("A .focused applied to a container claims one focusable, not all of them")
    func assignmentIsClaimedOnce() {
        let tui = TUIContext()
        let manager = FocusManager()
        let view = SharedAssignmentHarness(binding: Box(nil))
        render(view, tuiContext: tui, focusManager: manager)

        let ids = manager.focusableIDs
        #expect(ids.count == 2, "both fields must be reachable, got \(ids)")
        #expect(Set(ids).count == 2, "…under DISTINCT ids, got \(ids)")
        #expect(
            ids.filter { $0.hasPrefix("focused-") }.count == 1,
            "exactly one field takes the assigned id, got \(ids)")
    }

    @Test("The claim is re-offered every frame, not spent once")
    func assignmentSurvivesReRender() {
        let tui = TUIContext()
        let manager = FocusManager()
        let view = SharedAssignmentHarness(binding: Box(nil))
        render(view, tuiContext: tui, focusManager: manager)
        let first = manager.focusableIDs.sorted()
        render(view, tuiContext: tui, focusManager: manager)
        #expect(
            manager.focusableIDs.sorted() == first,
            "the same control keeps the id across frames")
    }

    // MARK: - A dimmed backdrop is a picture, not the live page

    /// While a modal is up the page beneath re-renders through
    /// `isolatedForBackground()`, whose FocusManager is a throwaway. The
    /// `.focused` modifiers used to wire THAT into the page's
    /// `FocusStateStore` — and the store holds it WEAKLY, so it died with the
    /// frame. Event closures resolve the store's manager directly (the
    /// environment is out of reach outside a render), so every later
    /// `@FocusState` write — a modal button's action setting `focus = .email`
    /// to direct focus after dismissal — resolved nil and silently did nothing.
    @Test("A backdrop render does not steal the page's @FocusState wiring")
    func backdropDoesNotRewireTheStore() {
        let tui = TUIContext()
        let manager = FocusManager()
        let bindingBox = Box<FocusState<Field?>.Binding?>(nil)
        let view = FieldHarness(binding: bindingBox)

        // Live frame: the store wires to the real manager.
        render(view, tuiContext: tui, focusManager: manager)
        #expect(bindingBox.value != nil)

        let beforeBackdrop = manager.currentFocusedID
        #expect(beforeBackdrop != nil, "the live frame focused something to move away from")

        // A presented frame: the page is drawn as a dimmed backdrop. Scoped so
        // the throwaway manager's lifetime is the frame's, as it is in the app.
        do {
            var environment = EnvironmentValues()
            environment.focusManager = manager
            environment.applyRuntimeServices(from: tui)
            var context = RenderContext(
                availableWidth: 40, availableHeight: 12, environment: environment,
                tuiContext: tui)
            context = context.isolatedForBackground()
            tui.stateStorage.beginRenderPass()
            _ = renderToBuffer(view, context: context)
            tui.stateStorage.endRenderPass()
        }

        // The write a modal's action would make must still reach the REAL
        // manager and move focus to the other field.
        bindingBox.value?.wrappedValue = .email
        let after = manager.currentFocusedID ?? "nil"
        #expect(
            manager.currentFocusedID != beforeBackdrop,
            "a @FocusState write after a backdrop frame must still move focus (stuck on \(after))")
    }

    @Test("An optional @FocusState reports and moves focus between controls")
    func optionalBinding() {
        let tui = TUIContext()
        let manager = FocusManager()
        let bindingBox = Box<FocusState<Field?>.Binding?>(nil)
        let view = FieldHarness(binding: bindingBox)

        render(view, tuiContext: tui, focusManager: manager)
        // First bound field is the default focus → the optional reads .name.
        #expect(
            bindingBox.value?.wrappedValue == .name,
            "the first field holds focus, round-tripped through the optional value")

        // Move focus to .email via the binding.
        bindingBox.value?.wrappedValue = .email
        render(view, tuiContext: tui, focusManager: manager)
        #expect(bindingBox.value?.wrappedValue == .email, "setting the binding moved focus")

        // Setting nil relinquishes focus, and later frames do not give it back
        // to the first field (owner ruling O-12 (a), 2026-11-21).
        bindingBox.value?.wrappedValue = nil
        #expect(bindingBox.value?.wrappedValue == nil, "nil clears focus")
        render(view, tuiContext: tui, focusManager: manager)
        render(view, tuiContext: tui, focusManager: manager)
        #expect(bindingBox.value?.wrappedValue == nil, "nothing is focused until the user moves it")
    }

    @Test("defaultFocus picks the initial control, overriding the first-registrant default")
    func defaultFocusOverridesFirst() {
        let tui = TUIContext()
        let manager = FocusManager()
        let bindingBox = Box<FocusState<Field?>.Binding?>(nil)
        // .defaultFocus($field, .email): the SECOND field should hold the
        // initial focus, not the first-registered one.
        let view = FieldHarness(binding: bindingBox, applyDefault: true)

        render(view, tuiContext: tui, focusManager: manager)
        #expect(
            bindingBox.value?.wrappedValue == .email,
            "the .email field is the declared default focus")
    }

    @Test("defaultFocus applies once, then leaves the user in control")
    func defaultFocusAppliesOnce() {
        let tui = TUIContext()
        let manager = FocusManager()
        let bindingBox = Box<FocusState<Field?>.Binding?>(nil)
        let view = FieldHarness(binding: bindingBox, applyDefault: true)

        render(view, tuiContext: tui, focusManager: manager)
        #expect(bindingBox.value?.wrappedValue == .email)

        // The user moves focus to .name; a subsequent render must NOT drag it
        // back to the .email default.
        bindingBox.value?.wrappedValue = .name
        render(view, tuiContext: tui, focusManager: manager)
        #expect(
            bindingBox.value?.wrappedValue == .name,
            "the default focus is initial-only; it does not re-steal focus")
    }

    @Test("A default whose target appears on a later frame does not steal focus (finding 1/4)")
    func conditionalDefaultTargetDoesNotSteal() {
        let tui = TUIContext()
        let manager = FocusManager()
        let bindingBox = Box<FocusState<Field?>.Binding?>(nil)
        let showEmail = Box(false)
        let view = ConditionalHarness(binding: bindingBox, showEmail: showEmail)

        // Frame 1: the .email default target isn't shown yet, so the default
        // shot is spent and .name (the only focusable) auto-focuses.
        render(view, tuiContext: tui, focusManager: manager)
        #expect(bindingBox.value?.wrappedValue == .name, "the shown field auto-focuses")

        // The .email field appears on a later frame; the already-spent default
        // must NOT yank focus off .name.
        showEmail.value = true
        render(view, tuiContext: tui, focusManager: manager)
        #expect(
            bindingBox.value?.wrappedValue == .name,
            "a conditionally-appearing default target does not steal focus later")
    }

    @Test("defaultFocus re-applies when its focus scope disappears and reappears (finding 3)")
    func defaultFocusReAppliesOnScopeReappear() {
        let tui = TUIContext()
        let manager = FocusManager()
        let bindingBox = Box<FocusState<Field?>.Binding?>(nil)
        let view = FieldHarness(binding: bindingBox, applyDefault: true)

        render(view, tuiContext: tui, focusManager: manager)
        #expect(bindingBox.value?.wrappedValue == .email)

        // The user moves off the default, then the whole scope leaves the tree.
        bindingBox.value?.wrappedValue = .name
        render(Text("elsewhere"), tuiContext: tui, focusManager: manager)

        // Re-presenting the scope re-applies its default (not left "applied").
        render(view, tuiContext: tui, focusManager: manager)
        #expect(
            bindingBox.value?.wrappedValue == .email,
            "a re-presented scope's default focus applies again")
    }

    /// As SwiftUI does on macOS 15: `.userInitiated` re-applies nothing on a
    /// render, and Tab or a `@FocusState` write keeps the focus where it put it
    /// (`Tools/SwiftUIProbes/Default focus priority (H-70)/`; owner ruling
    /// O-13 (a), 2026-11-21).
    @Test(".userInitiated defaultFocus applies once, then leaves the user in control")
    func userInitiatedDefaultAppliesOnce() {
        let tui = TUIContext()
        let manager = FocusManager()
        let bindingBox = Box<FocusState<Field?>.Binding?>(nil)
        let view = FieldHarness(
            binding: bindingBox, applyDefault: true, priority: .userInitiated)

        render(view, tuiContext: tui, focusManager: manager)
        #expect(bindingBox.value?.wrappedValue == .email)

        // A write moves the focus to .name, and it stays there.
        bindingBox.value?.wrappedValue = .name
        render(view, tuiContext: tui, focusManager: manager)
        render(view, tuiContext: tui, focusManager: manager)
        #expect(
            bindingBox.value?.wrappedValue == .name,
            ".userInitiated does not take the focus back after a write")

        // Tab moves it on to .email and back to .name; each stays.
        manager.focusNext()
        render(view, tuiContext: tui, focusManager: manager)
        #expect(bindingBox.value?.wrappedValue == .email)
        manager.focusNext()
        render(view, tuiContext: tui, focusManager: manager)
        render(view, tuiContext: tui, focusManager: manager)
        #expect(
            bindingBox.value?.wrappedValue == .name,
            ".userInitiated does not take the focus back after Tab")
    }

    @Test("defaultFocus lands directly on its target — no transient focus on the wrong control (finding 6)")
    func defaultFocusDoesNotTransientlyFocusFirstControl() {
        let manager = FocusManager()
        let first = MockFocusable(id: "a")
        let target = MockFocusable(id: "b")

        // Simulate one render pass: .defaultFocus declares the value BEFORE the
        // controls register (it wraps them), then each .focused registers its
        // binding and its control.
        manager.beginRenderPass()
        manager.setDefaultFocusValue(AnyHashable(2), priority: .automatic, forStore: "s")
        manager.registerFocusBinding(store: "s", value: AnyHashable(1), focusID: "a")
        manager.register(first)
        manager.registerFocusBinding(store: "s", value: AnyHashable(2), focusID: "b")
        manager.register(target)
        manager.endRenderPass()

        #expect(target.focusReceivedCount == 1, "the default target receives focus")
        #expect(
            first.focusReceivedCount == 0,
            "the first control is never transiently focused (no spurious editing began/ended)")
        #expect(first.focusLostCount == 0)
    }

    // MARK: One value, several controls

    private struct SharedValueHarness: View {
        @FocusState var editing: Bool
        let binding: Box<FocusState<Bool>.Binding?>
        var firstDisabled = false
        var body: some View {
            binding.value = $editing
            return VStack {
                TextField("first", text: .constant("")).focusID("first").focused($editing).disabled(firstDisabled)
                TextField("last", text: .constant("")).focusID("last").focused($editing)
                TextField("other", text: .constant("")).focusID("other")
            }
        }
    }

    @Test("Two fields bound to one value: it is true while either has the focus")
    func sharedValue() {
        let (tui, manager) = (TUIContext(), FocusManager())
        let box = Box<FocusState<Bool>.Binding?>(nil)
        let view = SharedValueHarness(binding: box)
        func frame() { for _ in 0..<2 { render(view, tuiContext: tui, focusManager: manager) } }
        frame()
        for id in ["first", "last"] {
            manager.focus(id: id)
            frame()
            #expect(box.value?.wrappedValue == true, "\(id) has the focus")
            // Setting it to what it is leaves the focus where it is.
            box.value?.wrappedValue = true
            frame()
            #expect(manager.currentFocusedID == id)
            box.value?.wrappedValue = false
            frame()
            #expect(manager.currentFocusedID == nil, "\(id) resigned")
        }
        box.value?.wrappedValue = true
        frame()
        #expect(manager.currentFocusedID == "first", "the first of them takes it")
        manager.focus(id: "other")
        frame()
        #expect(box.value?.wrappedValue == false)
    }

    @Test("Set true, a value two fields share goes to the first that can be focused")
    func sharedValueSkipsDisabled() {
        let (tui, manager) = (TUIContext(), FocusManager())
        let box = Box<FocusState<Bool>.Binding?>(nil)
        let view = SharedValueHarness(binding: box, firstDisabled: true)
        render(view, tuiContext: tui, focusManager: manager)
        manager.focus(id: "other")
        render(view, tuiContext: tui, focusManager: manager)
        box.value?.wrappedValue = true
        render(view, tuiContext: tui, focusManager: manager)
        #expect(manager.currentFocusedID == "last")
    }

    // MARK: Passing a focus state down

    /// A child that binds its own fields to the parent's focus state, taken
    /// as a `@FocusState.Binding` — SwiftUI's way of passing one down.
    private struct ChildFields: View {
        @FocusState.Binding var field: Field?
        var body: some View {
            VStack {
                TextField("name", text: .constant("")).focused($field, equals: .name)
                TextField("email", text: .constant("")).focused($field, equals: .email)
            }
        }
    }

    private struct ParentHarness: View {
        @FocusState var field: Field?
        let binding: Box<FocusState<Field?>.Binding?>
        var body: some View {
            binding.value = $field
            return ChildFields(field: $field)
        }
    }

    @Test("A @FocusState.Binding in a child reads and moves the parent's focus state")
    func bindingPassedDown() {
        let tui = TUIContext()
        let manager = FocusManager()
        let binding = Box<FocusState<Field?>.Binding?>(nil)
        render(ParentHarness(binding: binding), tuiContext: tui, focusManager: manager)
        #expect(binding.value?.wrappedValue == .name, "the child's first field took the initial focus")

        binding.value?.wrappedValue = .email
        render(ParentHarness(binding: binding), tuiContext: tui, focusManager: manager)
        #expect(binding.value?.wrappedValue == .email, "the parent moved focus to the child's field")
    }
}

// MARK: - Two defaults, one focus

/// There is one `focusedID` for the app, so two live `.defaultFocus`
/// declarations cannot both be honoured — and which one wins must not depend on
/// the run.
///
/// It did. `resolvePendingDefaultFocus` applied every declaration in
/// `Dictionary` order, so the last one applied won outright, and `Dictionary`
/// order over `String` keys is seeded per process: the same app focused a
/// different control on different launches. The losers were not merely passed
/// over either — each was focused and then unfocused in turn, firing an
/// `onFocusReceived`/`onFocusLost` pair on a control the user never reached.
@MainActor
@Suite("Two default-focus declarations resolve deterministically")
struct DefaultFocusOrderTests {

    private enum Left: Hashable { case first, second }
    private enum Right: Hashable { case third, fourth }

    /// Two sibling views, each with its own `@FocusState` and its own default —
    /// the shape the defect was found in, and the one an app actually writes.
    ///
    /// Which one won is read back off the stores themselves rather than off a
    /// focus id: ids are path-derived, and the question is which CONTROL the
    /// user is on.
    private struct FirstPane: View {
        @FocusState var field: Left?
        let seen: Box<(left: Left?, right: Right?)>
        var body: some View {
            seen.value = (field, seen.value.right)
            return VStack {
                TextField("first", text: .constant("")).focused($field, equals: .first)
                TextField("second", text: .constant("")).focused($field, equals: .second)
            }
            .defaultFocus($field, .second)
        }
    }

    private struct SecondPane: View {
        @FocusState var field: Right?
        let seen: Box<(left: Left?, right: Right?)>
        var body: some View {
            seen.value = (seen.value.left, field)
            return VStack {
                TextField("third", text: .constant("")).focused($field, equals: .third)
                TextField("fourth", text: .constant("")).focused($field, equals: .fourth)
            }
            .defaultFocus($field, .fourth)
        }
    }

    private struct TwoStores: View {
        let seen: Box<(left: Left?, right: Right?)>
        var body: some View {
            VStack {
                FirstPane(seen: seen)
                SecondPane(seen: seen)
            }
        }
    }

    /// Two frames: the first declares and resolves the defaults, the second is
    /// where a body reads the resulting store values back.
    private func settledStores() -> (left: Left?, right: Right?) {
        let tui = TUIContext()
        let focus = FocusManager()
        let seen = Box<(left: Left?, right: Right?)>((nil, nil))
        var environment = EnvironmentValues()
        environment.focusManager = focus
        environment.applyRuntimeServices(from: tui)
        let context = RenderContext(
            availableWidth: 40, availableHeight: 16, environment: environment, tuiContext: tui)
        for _ in 0..<2 {
            tui.stateStorage.beginRenderPass()
            focus.beginRenderPass()
            _ = renderToBuffer(TwoStores(seen: seen), context: context)
            focus.endRenderPass()
            tui.stateStorage.endRenderPass()
        }
        return seen.value
    }

    /// The rule: `.userInitiated` first, then declaration order — so of two
    /// ordinary defaults the one declared EARLIER in the tree wins, which for
    /// two sibling panes is the first pane.
    @Test("The earlier declaration wins, and the later one does not steal it")
    func theEarlierDeclarationWins() {
        let settled = settledStores()
        #expect(settled.left == .second, "the earlier default did not land: \(settled)")
        #expect(settled.right == nil, "the later default stole the focus: \(settled)")
    }

    /// Ten managers in one process cannot see a per-process hash seed change, so
    /// this does not prove determinism ACROSS launches by itself — what proves
    /// that is the ordering rule above. This is the cheap guard that exactly one
    /// answer comes out, every time.
    @Test("The same tree focuses the same control every time")
    func theWinnerIsStable() {
        let winners = Set((0..<10).map { _ in "\(settledStores())" })
        #expect(winners.count == 1, "the winner moved between runs: \(winners)")
    }
}
