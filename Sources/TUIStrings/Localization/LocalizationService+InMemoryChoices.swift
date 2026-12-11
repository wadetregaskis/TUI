//  🖥️ TUI — A Terminal UI framework for Swift
//  LocalizationService+InMemoryChoices.swift
//
//  A language chosen while a test's app runs is kept in memory, not written
//  to the config directory of the process running the tests.
//
//  Created by Wade Tregaskis
//  License: MIT

import Synchronization
import TUICore

// MARK: - Choices Kept in Memory

extension LocalizationService {
    // Hunt TOOLS-4: a test's language choice leaked into every later run.
    /// Keeps the languages chosen from here on (``setLanguage(_:)``) in
    /// memory, until as many ``stopKeepingChoicesInMemory()`` calls: what a
    /// `TestApp` holds for its life.
    ///
    /// A choice is persisted to the app's own config directory, named after
    /// the process, which under a test runner is the runner's
    /// (`~/Library/Application Support/swiftpm-testing-helper/language`): a
    /// file shared by every package's tests on the machine, read back by every
    /// later run as the stored preference, ahead of the environment. So an
    /// app under test whose language picker was clicked chose German for
    /// every test run after it. Held, a choice moves the
    /// language as before and writes nothing. A directory this service was
    /// told to persist into (`withPersistence(redirectedTo:_:)`, a test's own
    /// service) is still written.
    package func keepChoicesInMemory() {
        memoryHolds.add(1, ordering: .relaxed)
    }

    /// Ends one ``keepChoicesInMemory()``.
    package func stopKeepingChoicesInMemory() {
        memoryHolds.subtract(1, ordering: .relaxed)
    }

    /// How many languages `app` has chosen with ``setLanguage(_:)`` in its
    /// work (`AmbientApp`): its events, frames and the tasks they start. What
    /// a `TestApp` compares with the count when it was made, to tell a
    /// language its app chose, which it then speaks, from the one it speaks
    /// unless told. Only its own app's: a choice another test makes, in
    /// another app or none, moves nothing on this one's screen.
    package func languageChoices(madeIn app: any AppRenderState) -> Int {
        choicesByApp.withLock { $0[ObjectIdentifier(app)] ?? 0 }
    }

    /// Counts a choice against the app whose work made it, if any.
    func noteChoice() {
        guard let app = AmbientApp.renderState else { return }
        choicesByApp.withLock { $0[ObjectIdentifier(app), default: 0] &+= 1 }
    }

    /// Drops the recorded choice count when an app instance tears down.
    package func forgetChoices(madeIn app: any AppRenderState) {
        choicesByApp.withLock { _ = $0.removeValue(forKey: ObjectIdentifier(app)) }
    }
}
