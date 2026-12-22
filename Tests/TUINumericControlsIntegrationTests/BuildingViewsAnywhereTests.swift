//  🖥️ TUI — A Terminal UI framework for Swift
//  BuildingViewsAnywhereTests.swift
//
//  A view is a value, built anywhere, as in SwiftUI; `body` and drawing stay on
//  the main actor. Every helper here is nonisolated, so that this file compiling
//  is itself the check on the isolation of what it names.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing
import TUICore
@testable import TUIGestures
import TUILists
import TUINavigation
import TUINumericControls
import TUIPresentation
import TUIStrings
import TUITesting
import TUITextInput

@testable import TUIFoundation
@testable import TUITestSupport

// MARK: - Free functions

private func row(_ title: String, count: Int) -> some View {
    HStack {
        Text(title)
        Spacer()
        Text(verbatim: "\(count)")
    }
    .padding(.horizontal, 1)
}

private func commonModifiers() -> some View {
    Text("x").padding().border(.red).hidden().id(1).frame(width: 3).background(.red).opacity(0.5).disabled(true).bold()
}

private func controls(_ on: Binding<Bool>, _ text: Binding<String>, _ value: Binding<Double>) -> some View {
    VStack {
        Toggle("t", isOn: on)
        TextField("n", text: text)
        Slider(value: value, in: 0...1)
        Label("l", systemImage: "star")
        Section("s") { Text("x") }
        ScrollView { Text("y") }
        Group { Text("z") }
        AnyView(Text("a"))
        Divider()
        Spacer()
    }
}

private func containers(_ items: [Int]) -> some View {
    VStack {
        ForEach(items, id: \.self) { Text(verbatim: "\($0)") }
        List(items, id: \.self) { Text(verbatim: "\($0)") }
        NavigationStack { Text("n").navigationTitle("t") }
    }
}

private func presentation(_ isPresented: Binding<Bool>) -> some View {
    Text("x")
        .sheet(isPresented: isPresented) { Text("s") }
        .alert("a", isPresented: isPresented) { Button("ok") {} }
}

private func handlers(_ value: Int, _ action: @escaping () -> Void) -> some View {
    Text("x")
        .onChange(of: value) { _, _ in action() }
        .onAppear(perform: action)
        .onTapGesture(perform: action)
        .task {}
        .gesture(TapGesture().onEnded { action() })
}

private func erased(_ isCompact: Bool) -> AnyView {
    if isCompact {
        return AnyView(Text("Compact"))
    }
    return AnyView(VStack { Text("Full"); Text("Layout") })
}

private enum Helpers {
    static func titled(_ title: String) -> some View {
        VStack { Text(title).bold() }
    }
}

private final class NotOnTheMainActor {
    func view() -> some View { Text("x").foregroundStyle(.red) }
}

private actor OwnActor {
    func text() -> Text { Text("from an actor") }
}

// MARK: - A button's action

@MainActor
private final class Counter {
    var count = 0
    func increment() { count += 1 }
}

private func button(_ counter: Counter) -> Button {
    Button("Add") { counter.increment() }
}

private func buttonTitled(_ title: String, _ counter: Counter) -> Button {
    Button(title) { counter.increment() }
}

private func button(action: @escaping () -> Void) -> Button {
    Button("Add", action: action)
}

/// Buttons with a `String` title and an action that is a plain closure VALUE,
/// as SwiftUI takes them: each form whose `String` title used to refuse one.
private func titledButtons(_ titles: [String], action: @escaping () -> Void) -> some View {
    VStack {
        Button(titles[0], action: action)
        Button(titles[1], role: .destructive, action: action)
        Button(titles[2], systemImage: "star", action: action)
        Button(titles[3], systemImage: "star", role: .destructive, action: action)
    }
}

/// The same forms with a literal title, which must still be a key looked up.
private func keyedButtons(action: @escaping () -> Void) -> some View {
    VStack {
        Button("test.handler-values.open", action: action)
        Button("test.handler-values.delete", role: .destructive, action: action)
        Button("test.handler-values.star", systemImage: "star", action: action)
        Button("test.handler-values.remove", systemImage: "star", role: .destructive, action: action)
    }
}

/// Buttons with a key, a role or a label and an action that is a plain closure
/// VALUE, which each takes through its `@isolated(any)` twin.
private func keyedValueButtons(action: @escaping () -> Void) -> some View {
    VStack {
        Button("Open", action: action)
        Button("Delete", role: .destructive, action: action)
        Button(role: .cancel, action: action)
        Button(action: action) { Text("Labelled") }
        Button(role: .destructive, action: action) { Text("Removing") }
        Button("Star", systemImage: "star", action: action)
        Button("Trash", systemImage: "trash", role: .destructive, action: action)
    }
}

/// Every form given an `@isolated(any)` value: how a `@MainActor` method or
/// closure from a module built in the Swift 5 language mode reaches them.
private func isolatedValueButtons(action: @escaping @isolated(any) () -> Void) -> [Button] {
    [
        Button("Open", action: action),
        Button("Delete", role: .destructive, action: action),
        Button(role: .cancel, action: action),
        Button(action: action) { Text("Labelled") },
        Button(role: .destructive, action: action) { Text("Removing") },
        Button("Star", systemImage: "star", action: action),
        Button("Trash", systemImage: "trash", role: .destructive, action: action),
        Button(String("Open"), action: action),
        Button(String("Delete"), role: .destructive, action: action),
        Button(String("Star"), systemImage: "star", action: action),
        Button(String("Trash"), systemImage: "trash", role: .destructive, action: action),
    ]
}

/// Whether each press of the buttons above ran on the main actor: asked of
/// `MainActorCheck`, which answers on every platform (WebAssembly has no
/// `Thread` to ask).
private final class PressIsolation {
    var onMainActor: [Bool] = []
}

/// What the hover actions and completions under test heard, and whether on
/// the main actor.
private final class HoverIsolation {
    var events: [String] = []
}

/// A type that isn't `Sendable` (it holds a `PressIsolation`), handing its own
/// `@MainActor` method to buttons with a literal title.
private struct NonSendableActions {
    let presses: PressIsolation

    @MainActor func press() {
        presses.onMainActor.append(MainActorCheck.isCurrent)
    }

    @MainActor func buttons() -> some View {
        VStack {
            Button("test.handler-values.method", action: press)
            Button("test.handler-values.method-role", role: .destructive, action: press)
        }
    }
}

/// An actor of an app's own, for an action isolated to it.
@globalActor
private actor PressActor {
    static let shared = PressActor()
}

private func elsewhereButton(_ title: String, action: @escaping @PressActor () -> Void) -> Button {
    Button(title, action: action)
}

/// The forms with a key, a role or a label, given an action isolated to
/// another actor.
private func elsewhereButtons(action: @escaping @PressActor () -> Void) -> [Button] {
    [
        Button("Elsewhere", action: action),
        Button("Elsewhere", role: .destructive, action: action),
        Button(role: .cancel, action: action),
        Button(action: action) { Text("Elsewhere") },
        Button("Elsewhere", systemImage: "star", action: action),
    ]
}

// MARK: - A view of one's own

private struct Titled<Content: View> {
    let title: String
    let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }
}

extension Titled: View {
    var body: some View {
        VStack {
            Text(title)
            content
        }
    }
}

private func ownView() -> some View {
    Titled(title: "T") { Text("x") }
}

// MARK: - Tests

@MainActor
@Suite("Views built off the main actor")
struct BuildingViewsAnywhereTests {
    private func drawn(_ view: some View) -> String {
        renderToBuffer(view, context: makeRenderContext(width: 40, height: 10)).lines.joined(separator: "\n").stripped
    }

    @Test("What a free function builds draws as it would in a body")
    func freeFunction() {
        #expect(drawn(row("Apples", count: 3)).contains("Apples"))
        #expect(drawn(row("Apples", count: 3)).contains("3"))
        #expect(drawn(erased(true)).contains("Compact"))
        #expect(drawn(Helpers.titled("Heading")).contains("Heading"))
        #expect(drawn(ownView()).contains("T"))
        _ = commonModifiers()
        _ = controls(.constant(true), .constant(""), .constant(0))
        _ = containers([1])
        _ = presentation(.constant(false))
        _ = handlers(1) {}
        _ = NotOnTheMainActor().view()
    }

    @Test("A Text crosses from a detached task and from an actor")
    func crossing() async {
        let detached = await Task.detached { Text("from a task") }.value
        #expect(drawn(detached).contains("from a task"))
        let fromActor = await OwnActor().text()
        #expect(drawn(fromActor).contains("from an actor"))
    }

    @Test("A static Text is shared across isolation")
    func staticText() {
        enum Titles { static let title = Text("static") }
        #expect(drawn(Titles.title).contains("static"))
    }

    @Test("A button built in a free function runs its action on a press")
    func pressing() {
        let counter = Counter()
        button(counter).action()
        buttonTitled("Add", counter).action()
        #expect(counter.count == 2)
        var ran = false
        button { ran = true }.action()
        #expect(ran)
    }

    @Test("A plain closure value given to a button with a String title runs on the main actor when pressed")
    func plainActionValue() throws {
        let presses = PressIsolation()
        let titles = ["Open", "Delete", "Star", "Remove"]
        let app = TestApp(width: 40, height: 8) {
            titledButtons(titles) { presses.onMainActor.append(MainActorCheck.isCurrent) }
        }
        for title in titles {
            try app.click(title)
        }
        #expect(presses.onMainActor == [true, true, true, true] as [Bool], "\(app.screen)")
    }

    @Test("A literal title given with a plain closure value is still a key looked up")
    func keyWithPlainActionValue() {
        let words = [
            "test.handler-values.open": "Opened word", "test.handler-values.delete": "Deleted word",
            "test.handler-values.star": "Starred word", "test.handler-values.remove": "Removed word",
        ]
        // Keys no other test draws or registers.
        LocalizationService.shared.register(translations: [LocalizationService.shared.stringLanguage: words])
        let drawing = drawn(keyedButtons {})
        for (key, word) in words {
            #expect(drawing.contains(word), "\(key) not looked up:\n\(drawing)")
        }
    }

    @Test("A plain closure value given to a button with a key, a role or a label runs on the main actor when pressed")
    func plainActionValueKeyed() throws {
        let presses = PressIsolation()
        let titles = ["Open", "Delete", "Cancel", "Labelled", "Removing", "Star", "Trash"]
        let app = TestApp(width: 40, height: 40) {
            keyedValueButtons { presses.onMainActor.append(MainActorCheck.isCurrent) }
        }
        for title in titles {
            try app.click(title)
        }
        #expect(presses.onMainActor == titles.map { _ in true }, "\(app.screen)")
    }

    @Test("A main-actor action that reaches a button's twin runs on the main actor, at once")
    func mainActorActionThroughTwin() {
        let presses = PressIsolation()
        let buttons = isolatedValueButtons { @MainActor in presses.onMainActor.append(MainActorCheck.isCurrent) }
        for button in buttons {
            button.action()
        }
        // Checked before anything is awaited: a hop to the main actor would
        // leave this empty.
        #expect(presses.onMainActor == buttons.map { _ in true })
    }

    @Test("A main-actor method of a type that isn't Sendable, given with a literal title, is a key looked up")
    func nonSendableMethodKeyed() throws {
        let words = ["test.handler-values.method": "Method word", "test.handler-values.method-role": "Role word"]
        // Keys no other test draws or registers. In English, the language a
        // `TestApp` speaks, not the process's: run alone on a machine whose
        // first language was en-AU, keys registered in that one were never
        // read, and only a test that set the process's language to English
        // earlier in the run hid it.
        LocalizationService.shared.register(translations: ["en": words])
        let presses = PressIsolation()
        let app = TestApp(width: 40, height: 12) {
            NonSendableActions(presses: presses).buttons()
        }
        try app.click("Method word")
        try app.click("Role word")
        #expect(presses.onMainActor == [true, true], "\(app.screen)")
    }

    @Test("An action isolated to another actor runs there when a button with a key, a role or a label is pressed")
    func otherActorActionKeyed() async {
        let (presses, continuation) = AsyncStream.makeStream(of: Void.self)
        let buttons = elsewhereButtons {
            PressActor.shared.preconditionIsolated()
            continuation.yield()
        }
        for button in buttons {
            button.action()
        }
        var iterator = presses.makeAsyncIterator()
        for _ in buttons {
            #expect(await iterator.next() != nil)
        }
    }

    @Test("A main-actor hover action that reaches the hover's twin runs on the main actor, given the pointer")
    func mainActorHoverThroughTwin() throws {
        let heard = HoverIsolation()
        let hovered: @isolated(any) (Bool) -> Void = { @MainActor isHovered in
            heard.events.append("hover \(isHovered) \(MainActorCheck.isCurrent)")
        }
        let moved: @isolated(any) (HoverPhase) -> Void = { @MainActor phase in
            if case .active = phase { heard.events.append("moved \(MainActorCheck.isCurrent)") }
        }
        let movedGlobally: @isolated(any) (HoverPhase) -> Void = { @MainActor phase in
            if case .active = phase { heard.events.append("global \(MainActorCheck.isCurrent)") }
        }
        let app = TestApp(width: 40, height: 12) {
            VStack(spacing: 0) {
                Text("hovered").onHover(perform: hovered)
                Text("moved").onContinuousHover(perform: moved)
                Text("global").onContinuousHover(coordinateSpace: .global, perform: movedGlobally)
                Spacer()
            }
        }
        try app.hover(over: "hovered")
        try app.hover(over: "moved")
        try app.hover(over: "global")
        #expect(heard.events.contains("hover true true"), "\(heard.events)")
        #expect(heard.events.contains("hover false true"), "\(heard.events)")
        #expect(heard.events.contains("moved true"), "\(heard.events)")
        #expect(heard.events.contains("global true"), "\(heard.events)")
        #expect(heard.events.allSatisfy { $0.hasSuffix(" true") }, "each on the main actor: \(heard.events)")
    }

    @Test("A main-actor completion that reaches the completion's twin runs on the main actor, at once")
    func mainActorCompletionThroughTwin() {
        let heard = HoverIsolation()
        let completion: @isolated(any) () -> Void = { @MainActor in
            heard.events.append("completed \(MainActorCheck.isCurrent)")
        }
        // A body that changes nothing runs its completion as soon as it returns.
        withAnimation(.linear(duration: 1), {}, completion: completion)
        #expect(heard.events == ["completed true"])
    }

    @Test("An action isolated to another actor runs there when its button is pressed")
    func otherActorAction() async {
        let (presses, continuation) = AsyncStream.makeStream(of: Void.self)
        elsewhereButton("Elsewhere") {
            PressActor.shared.preconditionIsolated()
            continuation.yield()
        }.action()
        var iterator = presses.makeAsyncIterator()
        #expect(await iterator.next() != nil)
    }

    @Test("Many tasks making one keyed Text make equal ones")
    func concurrentKeys() async throws {
        let texts = await withTaskGroup(of: [Text].self) { group in
            for _ in 0..<8 {
                group.addTask {
                    (0..<200).map { _ in Text("the same key **bold**") }
                }
            }
            var all: [Text] = []
            for await made in group { all += made }
            return all
        }
        try #require(texts.count == 1_600)
        let drawings: Set<String> = Set(texts.map { drawn($0) })  // Typed, for the type checker.
        #expect(drawings.count == 1)
        #expect(texts.allSatisfy { $0 == texts[0] })
    }
}
