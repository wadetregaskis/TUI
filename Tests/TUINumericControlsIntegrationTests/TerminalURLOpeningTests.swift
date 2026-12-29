//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalURLOpeningTests.swift
//
//  `OpenURLAction`'s system opener runs on the machine the APPLICATION is on.
//  Over ssh that is the server: either headless, where the launch is a silent
//  no-op, or somebody's desktop, where the URL lands in front of a person who
//  did not ask for it. The framework cannot tell which — `SSH_*` is reliable
//  when present and proves nothing when absent, and a multiplexer session
//  outlives the hop that started it — so it declines by default.
//
//  These pin the default, the two ways of changing it and which opener an
//  action reaches. What an app's scene says, frame by frame, is in
//  `SceneOpensURLsTests`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
@testable import TUITerminalHost
@testable import TUITestSupport

/// The ladder is asked on its inputs, so nothing here is set for the process.
@MainActor
@Suite("Opening a URL is off unless something says this machine is the user's")
struct TerminalURLOpeningTests {

    /// The ladder, asked with `TUI_OPEN_URLS` set to `value` or unset.
    private static func answer(app: Bool?, environment value: String?) -> Bool {
        let person = URLOpeningChoice.person(environment: value.map { ["TUI_OPEN_URLS": $0] } ?? [:])
        return URLOpeningChoice(app: app, person: person).opens
    }

    /// An environment whose context's opener lets no link through, holding
    /// `action`.
    private static func shut(_ action: OpenURLAction) -> EnvironmentValues {
        var environment = EnvironmentValues()
        environment.urlOpener = GatedURLOpener(InMemoryURLOpener())
        environment.openURL = action
        return environment
    }

    @Test("The default is off")
    func defaultIsOff() {
        #expect(!Self.answer(app: nil, environment: nil))
    }

    @Test("An app can turn it on, and off again")
    func overrideWins() {
        #expect(Self.answer(app: true, environment: nil))
        #expect(!Self.answer(app: false, environment: nil))
    }

    /// The doc promised this and the code could not deliver it: the `"0"`
    /// arm sat behind the app's answer, where nothing ever reached it.
    @Test("TUI_OPEN_URLS=0 is a kill switch, even against an app that turned it on")
    func environmentZeroWins() {
        #expect(!Self.answer(app: true, environment: "0"))
        #expect(!Self.answer(app: nil, environment: "0"))
    }

    @Test("TUI_OPEN_URLS=1 answers for the user only where the app has not answered")
    func environmentOneIsAnOptIn() {
        #expect(Self.answer(app: nil, environment: "1"))
        #expect(!Self.answer(app: false, environment: "1"))
        #expect(!Self.answer(app: nil, environment: nil))
    }

    #if !os(WASI)  // Exit tests need a child process, which WASI cannot start.
        /// A running app's loop is given what the person's variable says, and with it
        /// the environment its views read. An exit test, because it is the process's
        /// variable that is read. Nothing is drawn, and no terminal is asked anything.
        @Test("The app's runner reads TUI_OPEN_URLS for its loop")
        func runnerReadsTheVariable() async {
            await #expect(processExitsWith: .success) {
                await MainActor.run {
                    for (value, expected) in [("0", false), ("1", true), ("yes", nil), (nil, nil)] as [(String?, Bool?)] {
                        ProcessWideState.setEnvironment("TUI_OPEN_URLS", to: value)
                        let loop = AppRunner(app: FocusStillApp(), appState: AppState()).makeRenderLoop()
                        #expect(loop.urlOpeningRequested == expected, "\(String(describing: value))")
                        #expect(loop.buildEnvironment().opensURLs == (expected ?? false))
                    }
                }
            }
        }
    #endif

    /// A handler that does the work itself is NOT gated. What is gated is only
    /// the framework launching a process on the user's behalf; an app that
    /// knows how it wants to open a URL was never the risk.
    @Test("A handler that handles the URL itself still runs where links may not open")
    func customHandlerIsNotGated() {
        let sink = OpenedURL()
        let action = Self.shut(OpenURLAction { sink.url = $0 }).openURL
        action(URL(string: "https://swift.org")!)
        #expect(sink.url?.absoluteString == "https://swift.org")
    }

    /// The completion form reports what happened: a handler that handled it
    /// is a yes, one that discarded it a no, and a deferral to the system
    /// opener a no while links may not open, because nothing was started.
    @Test("The completion form reports whether the URL could be opened")
    func completionReportsAcceptance() {
        let url = URL(string: "https://swift.org")!
        var answers: [Bool] = []
        Self.shut(OpenURLAction { _ in .handled }).openURL(url) { answers.append($0) }
        Self.shut(OpenURLAction { _ in .discarded }).openURL(url) { answers.append($0) }
        Self.shut(OpenURLAction { _ in .systemAction(prefersInApp: true) }).openURL(url) { answers.append($0) }
        #expect(answers == [true, false, false] as [Bool])
    }

    @Test("Preferring an in-app browser still runs the handler")
    func prefersInAppRunsTheHandler() {
        let sink = OpenedURL()
        OpenURLAction { sink.url = $0 }(URL(string: "https://swift.org")!, prefersInApp: true)
        #expect(sink.url?.absoluteString == "https://swift.org")
    }

    private final class OpenedURL: @unchecked Sendable {
        var url: URL?
    }
}

/// The system opener is injected (`URLOpenerBackend`): only the app's run loop
/// installs the one that launches `open`/`xdg-open`, every other context keeps
/// what it is handed in memory, and an action carries the opener of the
/// environment it was read from to wherever it is called.
@MainActor
@Suite("Opening a URL: the injected opener")
struct URLOpenerBackendTests {
    @Test("A context's opener is in memory unless the app's run loop installs the system's")
    func contextOpenerDefaultsToMemory() {
        #expect(TUIContext().urlOpener.backend is InMemoryURLOpener)
        #expect(TUIContext(urlOpener: SystemURLOpener()).urlOpener.backend is SystemURLOpener)
        #expect(!TUIContext().urlOpener.isOn, "until a frame says otherwise")
    }

    /// The one line that lets a running app's links open: the runner builds
    /// its context with this machine's opener. Built with the default instead,
    /// every link in every app would hand its URL to memory and launch nothing,
    /// whatever the setting — and nothing else in the suite would notice.
    @Test("The app's runner gives its context this machine's URL opener")
    func runnerInstallsTheSystemOpener() {
        // `Terminal.init()` only reserves a buffer, so this touches no TTY.
        let runner = AppRunner(app: FocusStillApp(), appState: AppState())
        #expect(runner.tuiContext.urlOpener.backend is SystemURLOpener)
    }

    /// The action is read at render and called from an event handler, where no
    /// environment is in reach — so it must carry the opener itself, a custom
    /// handler's included, since a custom one may defer to the system.
    @Test("An action read from an environment carries that environment's opener, a custom one's too")
    func actionCarriesTheEnvironmentsOpener() {
        let opener = GatedURLOpener(InMemoryURLOpener())
        var environment = EnvironmentValues()
        environment.urlOpener = opener
        #expect(environment.openURL.systemOpener === opener)

        environment.openURL = OpenURLAction { _ in .systemAction }
        #expect(environment.openURL.systemOpener === opener)

        #expect(EnvironmentValues().openURL.systemOpener == nil, "no context, no opener")
    }

    @Test("A context's services publish its opener")
    func servicesPublishTheOpener() {
        let tui = TUIContext()
        var environment = EnvironmentValues()
        environment.applyRuntimeServices(from: tui)
        #expect(environment.urlOpener === tui.urlOpener)
    }

    /// Whether links may open is asked as one is opened, not when the action was
    /// read: an action a view, a task or the app's body holds goes by the latest
    /// answer.
    @Test("A deferral reaches the environment's opener where links may open, as of the call; with no opener, nothing")
    func deferralGoesByTheLatestAnswer() {
        let url = URL(string: "https://example.invalid/tui-test")!
        let opener = InMemoryURLOpener()
        let gated = GatedURLOpener(opener)
        var environment = EnvironmentValues()
        environment.urlOpener = gated
        let action = environment.openURL
        var answers: [Bool] = []
        action(url) { answers.append($0) }
        gated.isOn = true
        action(url) { answers.append($0) }
        #expect(opener.opened == [url])
        gated.isOn = false
        action(url) { answers.append($0) }

        EnvironmentValues().openURL(url) { answers.append($0) }
        #expect(answers == [false, true, false, false])
        #expect(opener.opened == [url] as [URL], "the bare environment's action reached no opener")
    }

    #if !os(WASI)  // Exit tests need a child process, which WASI cannot start.
        /// SwiftUI's `systemAction` "asks the system to open the original URL",
        /// wherever the action came from. One the app made itself and calls
        /// directly carries no context's opener, so it defers to the running
        /// app's; with none published — no app running — it launches nothing. An
        /// action read from an environment still uses its own context's first.
        @Test("An action the app made itself reaches the running app's opener, where links may open")
        func handMadeActionReachesTheRunLoopOpener() async {
            await #expect(processExitsWith: .success) {
                await MainActor.run {
                    let url = URL(string: "https://example.invalid/tui-test")!
                    let action = OpenURLAction { _ in .systemAction }
                    var answers: [Bool] = []
                    action(url) { answers.append($0) }

                    let running = InMemoryURLOpener()
                    let gated = GatedURLOpener(running)
                    ProcessWideState.runLoopOpener = gated
                    action(url) { answers.append($0) }
                    gated.isOn = true
                    action(url) { answers.append($0) }
                    #expect(answers == [false, false, true], "no app running, one whose links stay shut, then one whose open")
                    #expect(running.opened == [url])

                    let own = InMemoryURLOpener()
                    var environment = EnvironmentValues()
                    environment.urlOpener = GatedURLOpener(own, isOn: true)
                    environment.openURL(url)
                    #expect(own.opened == [url], "a context's opener comes first")
                    #expect(running.opened == [url] as [URL])
                }
            }
        }
    #endif

    #if !os(WASI)  // Exit tests need a child process, which WASI cannot start.
        /// What the run loop publishes is its own context's opener: this
        /// machine's. No frame has let links open, so nothing is launched.
        @Test("The app's runner publishes its context's opener")
        func runnerPublishesItsOpener() async {
            await #expect(processExitsWith: .success) {
                await MainActor.run {
                    #expect(TerminalURLOpening.runLoopOpener == nil, "nothing running, nothing published")
                    ProcessWideState.publishURLOpener(of: AppRunner(app: FocusStillApp(), appState: AppState()))
                    #expect(TerminalURLOpening.runLoopOpener?.backend is SystemURLOpener)
                }
            }
        }
    #endif

    @Test("The Windows shell is handed only a URL with a scheme, never a bare name it would run as a program")
    func shellTargetNeedsAScheme() throws {
        #expect(SystemURLOpener.shellTarget(for: try #require(URL(string: "calc"))) == nil)
        #expect(SystemURLOpener.shellTarget(for: try #require(URL(string: "docs/readme"))) == nil)
        #expect(
            SystemURLOpener.shellTarget(for: try #require(URL(string: "https://example.com/a")))
                == "https://example.com/a")
        #expect(SystemURLOpener.shellTarget(for: try #require(URL(string: "mailto:a@example.com"))) != nil)
    }

    @Test(
        "open and xdg-open are never handed a link that starts with a dash, which they would read as an option",
        arguments: [
            ("-aCalculator", "./-aCalculator"),
            ("-bcom.apple.Terminal", "./-bcom.apple.Terminal"),
            ("--version", "./--version"),
            ("-f", "./-f"),
            ("notes-2026.txt", "notes-2026.txt"),
            ("https://example.com/-a", "https://example.com/-a"),
            ("file:///tmp/a.txt", "file:///tmp/a.txt"),
        ])
    func openerArgumentIsNeverAnOption(link: String, argument: String) throws {
        #expect(SystemURLOpener.openerArgument(for: try #require(URL(string: link))) == argument)
    }

    @Test("xdg-open is found on PATH, wherever it puts it; macOS's open at its own place")
    func openerIsFoundOnPath() {
        let environment = ["PATH": "/home/u/.local/bin:/usr/bin"]
        let local = "/home/u/.local/bin/xdg-open"
        #expect(SystemURLOpener.opener(environment: environment, exists: { $0 == local }) == local)
        #expect(SystemURLOpener.opener(environment: environment, exists: { _ in true }) == "/usr/bin/open")
        #expect(SystemURLOpener.opener(environment: [:], exists: { $0 == "/usr/bin/xdg-open" }) == nil, "no PATH")
    }
}
