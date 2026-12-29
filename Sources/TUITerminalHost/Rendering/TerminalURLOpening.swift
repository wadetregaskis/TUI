//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalURLOpening.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Synchronization
import TUICore

// MARK: - The running app's opener

/// Where a running app's URL opener is found by an action no context reached.
package enum TerminalURLOpening {
    /// The opener of the app this process is running, for an action no
    /// environment handed one: an ``OpenURLAction`` the app made itself
    /// (`OpenURLAction { … }`) and calls directly.
    ///
    /// SwiftUI's `systemAction` "asks the system to open the original URL",
    /// with no condition on where the action came from, and before the opener
    /// was injected such an action did launch one. An action read from an
    /// environment carries that environment's opener
    /// (``EnvironmentValues/urlOpener``); a hand-made one has none, and is
    /// called from wherever the app calls it — a button's action, a `Task`, a
    /// `DispatchQueue.main` block — so the one thing that reaches all of them
    /// is the process. Without this it would answer `false` and launch nothing
    /// in a running app with opening on: a silent no-op.
    ///
    /// The app's run loop publishes its context's opener as it starts, and
    /// withdraws it when the run ends (`AppRunner.run()`). It carries the app's
    /// answer to whether links may open (``GatedURLOpener/isOn``), so a
    /// hand-made action is let through exactly where the app's others are.
    /// Nothing else writes it, so outside a running app it is `nil`, and a
    /// headless run, a snapshot or a test still launches nothing. Not a
    /// singleton: the framework creates nothing here; the value is the
    /// running context's own opener, published for the callers no context
    /// reaches. An action that carries an opener uses that one first.
    ///
    /// Behind a lock: it holds a reference and is written twice. Read only when
    /// a deferral reaches the opener, never per frame.
    package static var runLoopOpener: GatedURLOpener? {
        get { runLoopOpenerStore.withLock { $0 } }
        set { runLoopOpenerStore.withLock { $0 = newValue } }
    }

    private static let runLoopOpenerStore = Lock<GatedURLOpener?>(initialState: nil)
}

// MARK: - This machine's opener

/// This machine's URL opener, as ``OpenURLAction`` reaches it when a handler
/// defers to the system (``OpenURLAction/Result/systemAction``) and
/// ``GatedURLOpener/isOn`` lets it.
///
/// Declared here and implemented above: the app's run loop installs the one
/// that launches `open` or `xdg-open` (`SystemURLOpener`, a subprocess, which
/// belongs with the run loop's other POSIX code) into the ``TUIContext`` it
/// creates, and every other context — a headless run's, a snapshot's, a
/// test's — gets an ``InMemoryURLOpener``, so nothing but a running app ever
/// launches a browser. The environment carries the context's opener
/// (``EnvironmentValues/urlOpener``), and an action read from it carries it
/// on, so a URL opened from an event handler, long after the render, still
/// reaches the context that drew the link.
package protocol URLOpenerBackend: Sendable {
    /// Hands `url` to the opener, answering whether it took it.
    func open(_ url: URL) -> Bool
}

/// A URL opener that launches nothing and keeps what it was handed: what a
/// context gets unless the app's run loop installs this machine's
/// (``URLOpenerBackend``).
///
/// One per context, so two contexts in one process — a test suite — keep
/// their URLs apart.
package final class InMemoryURLOpener: URLOpenerBackend {
    private let urls = Lock<[URL]>(initialState: [])

    /// An opener that has been handed nothing. Spelled out because the
    /// implicit initialiser is internal, and every context TUIFoundation
    /// makes holds one.
    package init() {}

    /// Every URL handed over, oldest first.
    var opened: [URL] { urls.withLock { $0 } }

    /// Keeps `url`, and answers that it was taken.
    package func open(_ url: URL) -> Bool {
        urls.withLock { $0.append(url) }
        return true
    }
}

// MARK: - Whether links may be handed to it

/// A context's URL opener, and whether links may be handed to it at all.
///
/// One object for the life of the context. Every ``OpenURLAction`` read from
/// the context's environment holds it, and so does the running app's
/// (``TerminalURLOpening/runLoopOpener``), so whether a link may open is asked
/// as it is opened, whenever and wherever the action was read: in a view's
/// body, or in the app's, which is evaluated before its scenes have said.
package final class GatedURLOpener: Sendable {
    /// What opens a URL, where ``isOn`` lets one through.
    package let backend: any URLOpenerBackend

    /// Whether links may open: the frame's `\.opensURLs`, which the render loop
    /// keeps here (`RenderLoop.adoptScenes`). `false` until it has.
    ///
    /// Atomic, as an action may be called from any thread.
    package var isOn: Bool {
        get { _isOn.load(ordering: .relaxed) }
        set { _isOn.store(newValue, ordering: .relaxed) }
    }

    /// ``isOn``'s storage: private, under the `package` accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary").
    private let _isOn: Atomic<Bool>

    package init(_ backend: any URLOpenerBackend, isOn: Bool = false) {
        self.backend = backend
        self._isOn = Atomic(isOn)
    }

    /// Hands `url` to ``backend`` where links may open, answering whether it
    /// was taken.
    package func open(_ url: URL) -> Bool {
        isOn && backend.open(url)
    }
}

// ## Why nobody saying anything means no
//
// The opener runs `/usr/bin/open` or `xdg-open` ON THE MACHINE THE APP IS
// RUNNING ON. Locally that is the user's own browser and is exactly right. Over
// ssh it is the server's, and a server is either headless, where the launch is a
// silent no-op, or somebody's desktop, where the URL lands in a browser in front
// of a person who did not ask for it and stays in their history.
//
// And TUI cannot tell which it is. `SSH_CONNECTION`, `SSH_TTY` and `SSH_CLIENT`
// are reliable when PRESENT and prove nothing when absent: they are gone under
// `sudo` and `su`, and a tmux, screen or zellij session started before the hop, or
// reattached after it, carries the environment of whenever it began. No query asks
// a terminal which machine it is on. The two wrong answers do not cost the same:
// guessing local when remote sends somebody's URL to a machine they are not at, and
// guessing remote when local costs a copy and paste. A `Link` is not silent as a
// result: it carries an OSC 8 hyperlink where the terminal honours one, and
// activating it shows the destination to read and copy (``LinkDisplay``).
/// What the app and the person each say about opening links on the computer the
/// app runs on, and what that comes to.
package struct URLOpeningChoice: Equatable, Sendable {
    /// What the app says (`Scene.opensURLs(_:)`), or `nil` where it says nothing.
    package var app: Bool?

    /// What the person running it says (`TUI_OPEN_URLS`), or `nil` where they
    /// say nothing.
    package var person: Bool?

    package init(app: Bool? = nil, person: Bool? = nil) {
        self.app = app
        self.person = person
    }

    /// Whether links may open: the person's no, then the app's answer, then the
    /// person's yes, then no.
    package var opens: Bool {
        // The person's no first, ahead of the app's own answer: they are saying
        // "not on this machine", and the app cannot know better, being the one
        // party here that does not know where it is running.
        if person == false { return false }
        // Their yes answers only where the app has not: an app that said no had a
        // reason, and opening a browser is the one direction to err away from.
        return app ?? person ?? false
    }

    /// What `TUI_OPEN_URLS` says in `environment`: no for `0`, yes for `1`, and
    /// nothing for any other value.
    package static func person(environment: [String: String]) -> Bool? {
        switch environment["TUI_OPEN_URLS"] {
        case "0": false
        case "1": true
        default: nil
        }
    }
}
