//  🖥️ TUI — A Terminal UI framework for Swift
//  CompileCorpusHandlerValues.swift
//
//  SwiftUI source that hands a handler taking a main-actor closure a closure
//  VALUE: a stored `() -> Void`, a parameter, a `@MainActor () -> Void`.
//  `compile_corpus.sh` compiles it as far as SIL, where region isolation's
//  diagnostics are made, in the Swift 5 and the Swift 6 language modes, and
//  in Swift 6 with main-actor default isolation, each time with warnings as
//  errors, because SwiftUI accepts every line here without a word in all
//  three (checked against the macOS 26.2 SDK).
//
//  SwiftUI declares these parameters `@MainActor () -> Void` in a module
//  built in the Swift 5 language mode, where that type is not `Sendable`. A
//  module built in the Swift 6 mode makes the same spelling `Sendable`, so a
//  plain closure value no longer converts to it: an error in Swift 6, a
//  warning in Swift 5. TUI takes a value through a hidden twin of each such
//  API (`Button+PlainActions.swift` says how they rank), and the closure
//  LITERALS at the end check that the twins never take one: a literal must
//  still be the main actor's, wherever it is written.
//
//  A literal title must still be a key looked up, with a value as with a
//  literal action: the compiler can't see that, so
//  `BuildingViewsAnywhereTests` checks it.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUI

// MARK: - In a view's body

struct CorpusHandlerValuesView: View {
    let title: String
    let closure: () -> Void
    let mainActorClosure: @MainActor () -> Void
    let hover: (Bool) -> Void
    let phase: (HoverPhase) -> Void

    var body: some View {
        VStack {
            Button(title, action: closure)
            Button(title, role: .destructive, action: closure)
            Button(title, systemImage: "star", action: closure)
            Button(title, systemImage: "star", role: .destructive, action: closure)
            Button("Save", action: closure)
            Button("Delete", role: .destructive, action: closure)
            Button("Star", systemImage: "star", action: closure)
            Button("Star", systemImage: "star", role: .destructive, action: closure)
            Button(action: closure) { Text("Label") }
            Button(role: .cancel, action: closure) { Text("Label") }
            Button(role: .cancel, action: closure)
            Button(title, action: mainActorClosure)
            Button("Save", action: mainActorClosure)
            Button(action: mainActorClosure) { Text("Label") }
            Menu(title, content: { Text("Item") }, primaryAction: closure)
            Text("Hover").onHover(perform: hover)
            Text("Hover").onContinuousHover(perform: phase)
            Text("Hover").onContinuousHover(coordinateSpace: .global, perform: phase)
            Text("Hover").onContinuousHover(coordinateSpace: .named("grid"), perform: phase)
        }
        .onAppear {
            withAnimation(.default, {}, completion: closure)
            var transaction = Transaction()
            transaction.addAnimationCompletion(closure)
        }
    }
}

// MARK: - In a main-actor function

@MainActor func corpusHandlerValuesOnMainActor(
    title: String, closure: @escaping () -> Void, hover: @escaping (Bool) -> Void,
    phase: @escaping (HoverPhase) -> Void
) -> some View {
    VStack {
        Button(title, action: closure)
        Button(title, role: .destructive, action: closure)
        Button(title, systemImage: "star", action: closure)
        Button(title, systemImage: "star", role: .destructive, action: closure)
        Button("Save", action: closure)
        Button(action: closure) { Text("Label") }
        Text("Hover").onHover(perform: hover)
        Text("Hover").onContinuousHover(perform: phase)
        Text("Hover").onContinuousHover(coordinateSpace: .global, perform: phase)
    }
}

// MARK: - In a nonisolated function

nonisolated func corpusHandlerValuesNonisolated(
    title: String, closure: @escaping () -> Void, hover: @escaping (Bool) -> Void,
    phase: @escaping (HoverPhase) -> Void
) {
    _ = Button(title, action: closure)
    _ = Button(title, role: .destructive, action: closure)
    _ = Button(title, systemImage: "star", action: closure)
    _ = Button(title, systemImage: "star", role: .destructive, action: closure)
    _ = Button("Save", action: closure)
    _ = Button("Delete", role: .destructive, action: closure)
    _ = Button("Star", systemImage: "star", action: closure)
    _ = Button("Star", systemImage: "star", role: .destructive, action: closure)
    _ = Button(title.dropFirst(), action: closure)
    _ = Button(action: closure) { Text("Label") }
    _ = Button(role: .cancel, action: closure) { Text("Label") }
    _ = Text("Hover").onHover(perform: hover)
    _ = Text("Hover").onContinuousHover(perform: phase)
    _ = Text("Hover").onContinuousHover(coordinateSpace: .global, perform: phase)
    withAnimation(.default, {}, completion: closure)
    var transaction = Transaction()
    transaction.addAnimationCompletion(closure)
}

// MARK: - A main-actor type's own methods and closures

/// A `@MainActor` type handing its own method or closure to a handler, as
/// SwiftUI's `Menu` example does (`Button("Duplicate", action: duplicate)`).
/// In the Swift 5 language mode neither is `Sendable`, and TUI's `@MainActor`
/// parameters are, so these drew "converting non-Sendable function value to
/// '@MainActor @Sendable () -> Void' may introduce data races", where SwiftUI
/// says nothing.
@MainActor
struct CorpusHandlerMainActorValues: View {
    let title: String
    let mainActorClosure: @MainActor () -> Void
    let mainActorHover: @MainActor (Bool) -> Void
    let mainActorPhase: @MainActor (HoverPhase) -> Void
    func duplicate() {}
    func hovered(_ isHovered: Bool) {}
    func moved(_ phase: HoverPhase) {}

    var body: some View {
        VStack {
            Button("Duplicate", action: duplicate)
            Button(LocalizedStringKey(title), action: duplicate)
            Button(title, action: duplicate)
            Button("Delete", role: .destructive, action: duplicate)
            Button(title, role: .destructive, action: duplicate)
            Button(role: .cancel, action: duplicate)
            Button(action: duplicate) { Text("Label") }
            Button(role: .destructive, action: duplicate) { Text("Label") }
            Button("Star", systemImage: "star", action: duplicate)
            Button(title, systemImage: "star", action: duplicate)
            Button("Star", systemImage: "star", role: .destructive, action: duplicate)
            Button(title, systemImage: "star", role: .destructive, action: duplicate)
            Button("Duplicate", action: mainActorClosure)
            Button("Delete", role: .destructive, action: mainActorClosure)
            Button(role: .cancel, action: mainActorClosure)
            Button(action: mainActorClosure) { Text("Label") }
            Button(role: .destructive, action: mainActorClosure) { Text("Label") }
            Button("Star", systemImage: "star", action: mainActorClosure)
            Button("Star", systemImage: "star", role: .destructive, action: mainActorClosure)
            Text("Hover").onHover(perform: hovered)
            Text("Hover").onHover(perform: mainActorHover)
            Text("Hover").onContinuousHover(perform: moved)
            Text("Hover").onContinuousHover(coordinateSpace: .global, perform: moved)
            Text("Hover").onContinuousHover(coordinateSpace: .global, perform: mainActorPhase)
            single
            singleInSpace
        }
        .onAppear {
            withAnimation(.default, {}, completion: duplicate)
            withAnimation(.default, {}, completion: mainActorClosure)
            var transaction = Transaction()
            transaction.addAnimationCompletion(duplicate)
            transaction.addAnimationCompletion(criteria: .removed, mainActorClosure)
        }
    }

    // The same as statements and as a lone expression, where which overload a
    // value takes has differed from inside a view builder of several views.
    var single: some View {
        Text("Hover").onContinuousHover(perform: moved)
    }

    var singleInSpace: some View {
        Text("Hover").onContinuousHover(coordinateSpace: .global, perform: moved)
    }

    func statements() {
        _ = Button("Duplicate", action: duplicate)
        _ = Button(LocalizedStringKey(title), role: .destructive, action: duplicate)
        _ = Button(role: .cancel, action: mainActorClosure)
        _ = Button(action: duplicate) { Text("Label") }
        _ = Button(role: .destructive, action: duplicate) { Text("Label") }
        _ = Button("Star", systemImage: "star", action: duplicate)
        _ = Text("Hover").onHover(perform: hovered)
        _ = Text("Hover").onContinuousHover(perform: moved)
        _ = Text("Hover").onContinuousHover(perform: mainActorPhase)
        _ = Text("Hover").onContinuousHover(coordinateSpace: .global, perform: moved)
        _ = Text("Hover").onContinuousHover(coordinateSpace: .named("grid"), perform: mainActorPhase)
    }
}

/// A type that isn't `Sendable`, handing its own `@MainActor` method on.
struct CorpusHandlerNonSendableMethods {
    let box = CorpusHandlerBox()
    @MainActor func duplicate() {}

    @MainActor func view() -> some View {
        VStack {
            Button("Duplicate", action: duplicate)
            Button("Delete", role: .destructive, action: duplicate)
            Button(role: .cancel, action: duplicate)
            Button(action: duplicate) { Text("Label") }
            Button("Star", systemImage: "star", action: duplicate)
        }
    }
}

/// Neither `Sendable` nor isolated.
final class CorpusHandlerBox {
    var count = 0
}

// MARK: - A closure literal still runs on the main actor

/// Main-actor state, which only a main-actor closure may touch.
@MainActor final class CorpusHandlerModel {
    var count = 0
    var isHovered = false
    func add() { count += 1 }
}

/// Written anywhere, a closure literal given to one of these handlers is the
/// main actor's, so it may call the model, as in SwiftUI: the twins that take
/// a closure value never take a literal.
nonisolated func corpusHandlerLiterals(title: String, model: CorpusHandlerModel) {
    _ = Button(title) { model.add() }
    _ = Button(title, action: { model.add() })
    _ = Button("Add") { model.add() }
    _ = Button("Add", action: { model.add() })
    _ = Button(title, role: .destructive) { model.add() }
    _ = Button("Delete", role: .destructive) { model.add() }
    _ = Button(title, systemImage: "plus") { model.add() }
    _ = Button("Add", systemImage: "plus") { model.add() }
    _ = Button(title, systemImage: "plus", role: .destructive) { model.add() }
    _ = Button(action: { model.add() }, label: { Text("Add") })
    _ = Text("Hover").onHover { model.isHovered = $0 }
    _ = Text("Hover").onContinuousHover { _ in model.add() }
    _ = Text("Hover").onContinuousHover(coordinateSpace: .global) { _ in model.add() }
    _ = Text("Hover").onContinuousHover(coordinateSpace: .named("grid"), perform: { _ in model.add() })
    withAnimation(.default, {}, completion: { model.add() })
    withAnimation(.default) {} completion: { model.add() }
    var transaction = Transaction()
    transaction.addAnimationCompletion { model.add() }
}

/// The same inside a view builder of more than one view, where which overload
/// a closure takes has differed from a statement's.
nonisolated func corpusHandlerLiteralsInViewBuilder(title: String, model: CorpusHandlerModel) -> some View {
    VStack {
        Button(title) { model.add() }
        Button("Add", action: { model.add() })
        Button(role: .destructive) { model.add() } label: { Text("Delete") }
        Text("Hover").onHover { model.isHovered = $0 }
        Text("Hover").onContinuousHover { _ in model.add() }
        Text("Hover").onContinuousHover(coordinateSpace: .global) { _ in model.add() }
    }
}
