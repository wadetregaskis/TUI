//  🖥️ TUI — A Terminal UI framework for Swift
//  Scene+OpensURLs.swift
//
//  Letting an app open links on the computer it runs on.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// The owner's API-SUPPORT (2026-12-28, option 1): in place of the process-wide
// `TerminalClient.urlOpeningSupport`. App-wide rather than the front window's, as
// the quit key is, because which computer the app runs on is the same for every
// window, and an `OpenURLAction` the app makes itself belongs to none.
extension Scene {
    /// Lets this app open links with the computer's own opener, such as in the
    /// person's web browser.
    ///
    /// ```swift
    /// WindowGroup { ReaderView() }
    ///     .opensURLs()
    /// ```
    ///
    /// Links don't open unless you say so, because the opener is the one on the
    /// computer the app runs on. Over ssh that's the far computer, and TUI can't
    /// tell. So write this in an app that people run on the computer they're at,
    /// or pass on what a flag of yours says:
    ///
    /// ```swift
    /// WindowGroup { ReaderView() }
    ///     .opensURLs(CommandLine.arguments.contains("--open-links"))
    /// ```
    ///
    /// The person running the app has a say too, with the `TUI_OPEN_URLS`
    /// environment variable. `0` means no link opens, whatever the app says. `1`
    /// lets links open in an app that says nothing, but not in one that says
    /// `false`. To leave the choice to them, leave this modifier out.
    ///
    /// With opening off, a ``Link`` still shows where it goes, and the terminal
    /// can still open it if it knows about links. An ``OpenURLAction`` that opens
    /// links its own way isn't affected. A view reads the answer, the app's and
    /// the person's together, from `\.opensURLs`.
    ///
    /// It's the app's answer, so written on any scene it counts for every window,
    /// and where several scenes write it the first one's counts. It can change as
    /// the app runs. In a test, nothing opens whatever it says.
    ///
    /// TUI-specific: a Mac app is always on the computer in front of the person.
    ///
    /// - Parameter opens: Whether links may open. The default is `true`.
    /// - Returns: A scene whose app opens links, or doesn't.
    public func opensURLs(_ opens: Bool = true) -> some Scene {
        _EnvironmentScene(content: self, isAppWide: true) { $0.urlOpening.app = opens }
    }
}
