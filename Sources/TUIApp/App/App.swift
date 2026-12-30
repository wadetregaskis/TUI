//  🖥️ TUI — A Terminal UI framework for Swift
//  App.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIChrome
import TUIFoundation

// MARK: - App Protocol

/// The base protocol for TUI applications.
///
/// `App` is the entry point for every TUI application,
/// similar to `App` in SwiftUI.
///
/// # Example
///
/// ```swift
/// @main
/// struct MyApp: App {
///     var body: some Scene {
///         WindowGroup {
///             ContentView()
///         }
///     }
/// }
/// ```
@preconcurrency @MainActor
public protocol App {
    /// The type of the main scene.
    associatedtype Body: Scene

    /// The main scene of the app.
    @SceneBuilder
    var body: Body { get }

    /// Initialises the app.
    init()

    /// The maximum render frame rate, in frames per second.
    ///
    /// Rendering is demand-driven: the app renders only when something changes,
    /// and never more often than this. A static screen (no animation, no input)
    /// renders nothing at all. Raise it for smoother animation, lower it to cap
    /// CPU while something is animating. Default: 60.
    var maxFrameRate: Int { get }

    /// What the app does when it is launched where it can't draw: stdout or
    /// stdin isn't a terminal, or `TERM` is `dumb`.
    ///
    /// Called in place of the app's interface, before the app is created, so
    /// the terminal has seen nothing. The default prints one line to stderr
    /// and exits with status 1 (``NoTerminal/reportFailure()``).
    ///
    /// Implement it where running without a terminal is an alternate way of
    /// using the app: print a report, draw a view once with
    /// ``renderOnce(output:content:)``, read stdin. Return an exit status, or
    /// ``NoTerminal/Outcome/drawOnControllingTerminal`` to run as usual on the
    /// process's controlling terminal, as `fzf` does in a pipeline. See
    /// ``NoTerminal``.
    ///
    /// Not asked in WebAssembly, whose host hands the program a stream of bytes
    /// and draws them itself.
    ///
    /// - Parameter situation: What is missing, and why.
    /// - Returns: What happens next.
    static func runWithoutTerminal(_ situation: NoTerminal) async -> NoTerminal.Outcome
}

extension App {
    /// The maximum render frame rate (frames per second). Default 60; override
    /// `maxFrameRate` on your `App` to change it.
    public var maxFrameRate: Int { 60 }

    /// Says what is wrong on stderr, and fails.
    public static func runWithoutTerminal(_ situation: NoTerminal) async -> NoTerminal.Outcome {
        situation.reportFailure()
    }

    /// Starts the app.
    ///
    /// This method is called by the `@main` attribute and starts
    /// the main run loop of the application, unless it has no terminal to draw
    /// on (``runWithoutTerminal(_:)``).
    ///
    /// `main()` is `async` so the run loop can suspend once per frame
    /// (via `Task.sleep`) instead of blocking the thread. Each suspension
    /// releases the main actor, so work scheduled with `Task { @MainActor }`,
    /// `MainActor.run`, or `DispatchQueue.main` runs interleaved with
    /// rendering — rather than being starved until the app exits.
    @MainActor
    public static func main() async {
        await settleTerminal()
        let app = Self()
        let runner = AppRunner<Self>(app: app)
        await runner.run()
    }

    /// Runs this app, as ``main()`` runs one it makes with `init()`.
    ///
    /// For a program that works out what its app needs before starting it, such
    /// as from its command line: it makes the app with those values, and they
    /// reach `body` as stored properties, with no global to carry them.
    ///
    /// ```swift
    /// struct Viewer: App {
    ///     var path = "."
    ///
    ///     var body: some Scene {
    ///         WindowGroup { FileList(path: path) }
    ///     }
    /// }
    ///
    /// await Viewer(path: chosenPath).run()
    /// ```
    ///
    /// Returns when the app quits. Without a terminal it asks
    /// ``runWithoutTerminal(_:)``, as ``main()`` does, although here the app
    /// already exists. Not part of SwiftUI, whose apps are started only by the
    /// system.
    @MainActor
    public func run() async {
        await Self.settleTerminal()
        let runner = AppRunner<Self>(app: self)
        await runner.run()
    }
}

// MARK: - Having a terminal

extension App {
    /// Returns once standard input and output are a terminal to draw on, or
    /// has the app say what it does without one, and ends the process.
    ///
    /// wasip1's stdio is no terminal to `isatty`, whatever its host draws with.
    @MainActor
    private static func settleTerminal() async {
        #if !canImport(WASILibc)
            guard let situation = NoTerminal.current() else { return }
            switch await runWithoutTerminal(situation) {
            case .exit(let status):
                exit(status)
            case .drawOnControllingTerminal:
                guard situation.pointStandardStreamsAtControllingTerminal() else {
                    guard case .exit(let status) = situation.reportFailure() else { return }
                    exit(status)
                }
            }
        #endif
    }
}
