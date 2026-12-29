//  🖥️ TUI — A Terminal UI framework for Swift
//  LinkDisplay.swift
//
//  Created by Wade Tregaskis
//  License: MIT

// MARK: - How a link shows where it goes

// Decisions B85: `.popover` leaves a text's link as it is.
/// How a ``Link``, or a link inside a ``Text``, reveals its destination.
///
/// A link in a terminal has a problem a link in a browser does not: **the
/// application cannot reliably open it.** `OpenURLAction` runs the system
/// opener on the machine the app is running on, which over ssh is the server —
/// the wrong browser, or on a headless box no browser at all. And a terminal
/// that honours OSC 8 opens a link only on a gesture it chooses (iTerm2:
/// ⌘-click), which a keyboard user never makes. So the destination has to be
/// something the user can *see and copy*, not only something the app promises
/// to act on.
///
/// This is the knob for that, because there is no single right answer:
/// showing every URL inline is noise on a page of prose, and hiding every URL
/// is a problem on a terminal that cannot linkify one.
///
/// A link inside a ``Text`` — an attributed string's `link`, a Markdown
/// `[label](url)` — honours the two URL modes too: its destination is written
/// after its label or in its place, in the link's own style, and the text's
/// measure counts it. ``popover`` leaves such a link as it is, since a text's
/// link is no control and has no popover to show.
///
/// TUI-specific. SwiftUI's `Link` has no equivalent, because a browser is
/// always exactly one process away.
public enum LinkDisplay: Sendable, Equatable, CaseIterable {
    /// The label alone; activating the link shows its URL in a popover. **The
    /// default.**
    ///
    /// The OSC 8 escape is emitted alongside it wherever the host honours one,
    /// so on those terminals the destination is also a hover or a ⌘-click
    /// away — but that is not this mode's doing and no mode turns it off (see
    /// ``View/terminalHyperlinks(_:)`` for that). The popover is
    /// what serves the keyboard, which no terminal gesture reaches.
    ///
    /// There WAS an `automatic` case that resolved to this one on a host
    /// without OSC 8 and to a "clean label" on one with it. It was deleted
    /// because those two are the same thing: the label is identical either
    /// way, the escape is emitted either way, and the popover is needed either
    /// way because a keyboard user never makes the terminal's gesture. A
    /// choice whose arms are indistinguishable is not a choice.
    case popover

    /// The label, then its URL in parentheses.
    ///
    /// For a page where the destination is part of what the reader is reading
    /// — a list of references, a diagnostic — and for terminals with their own
    /// URL detection, which linkify the visible text whether or not OSC 8 ever
    /// arrives.
    ///
    /// **Not a control.** With the destination on the row there is nothing
    /// left for activation to do — the reader can copy it, and a terminal
    /// that linkifies text or honours OSC 8 opens it on its own gesture — so
    /// the link takes no place in the Tab order and no click. It is a tinted,
    /// underlined, hyperlinked label; a page that wants it focusable or
    /// clickable adds `.focusable()`, `.onTapGesture` or `.onKeyEvent` to it,
    /// exactly as it would to a `Text`.
    case urlInParentheses

    /// The URL alone, in place of the label.
    ///
    /// The densest form, and the one to reach for when the URL *is* the
    /// content: a log line, a list of endpoints, anything the reader will copy
    /// rather than follow. Not a control, for the reason ``urlInParentheses``
    /// gives — the row already says everything activation could.
    case urlOnly
}

// MARK: - Environment

extension EnvironmentValues {
    private struct LinkDisplayKey: EnvironmentKey {
        static let defaultValue = LinkDisplay.popover
    }

    /// How a ``Link``, or a link inside a ``Text``, reveals its destination —
    /// see ``View/linkDisplay(_:)``.
    public var linkDisplay: LinkDisplay {
        get { self[LinkDisplayKey.self] }
        set { self[LinkDisplayKey.self] = newValue }
    }
}

extension View {
    /// Sets how every ``Link`` in this view's subtree, and every link inside a
    /// ``Text`` there, reveals its destination.
    ///
    /// ```swift
    /// ContentView()
    ///     .linkDisplay(.urlInParentheses)
    /// ```
    ///
    /// The default is ``LinkDisplay/popover``. See ``LinkDisplay`` for why
    /// this is a choice at all rather than a fixed behaviour.
    ///
    /// TUI-specific: SwiftUI has no counterpart, because there a link is
    /// always one process call from a browser.
    nonisolated public func linkDisplay(_ display: LinkDisplay) -> some View {
        environment(\.linkDisplay, display)
    }
}
