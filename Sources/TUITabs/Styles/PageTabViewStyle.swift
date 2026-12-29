//  🖥️ TUI — A Terminal UI framework for Swift
//  PageTabViewStyle.swift
//
//  The paging tab view style, `.page`, and the style of the row of dots it
//  shows the pages by, `.indexViewStyle(.page)`.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// MARK: - The paging style

/// A tab view style that shows its tabs as pages, one at a time, with a row of
/// dots beneath them that marks the page on screen.
///
/// ```swift
/// TabView(selection: $step) {
///     Tab(value: 0) { Text("Welcome") }
///     Tab(value: 1) { Text("Pick a palette") }
///     Tab(value: 2) { Text("All done") }
/// }
/// .tabViewStyle(.page)
/// ```
///
/// There is no strip of titles: the dots, `● ○ ○`, are the whole index. Tab
/// to the dots, and ← and → turn the page, stepping over a disabled tab and
/// stopping at the first and the last.
///
/// The arrows turn the page from inside it too. The controls on a page are
/// Tab stops of their own, and one that uses ← and →, such as a text field or
/// a slider, keeps them; from one that doesn't, such as a button, they turn
/// the page, and the focus moves to the first control on the new one. This
/// is how a keyboard turns the pages when the dots are hidden. Where a page
/// has nothing to focus, the tab view itself is the Tab stop, and its dots
/// show over the page's bottom row while it has the focus.
///
/// The page turns at once, as a tab view's tab does: a terminal has no finger
/// to follow, so there is no slide.
///
/// The dots sit on the row below the pages, rather than over the bottom of
/// the page on screen, so they never hide a line of it. How they are drawn is
/// ``View/indexViewStyle(_:)``'s to say.
///
/// `Equatable` for the reason given under ``TabViewStyle``.
nonisolated public struct PageTabViewStyle: TabViewStyle, Equatable, Sendable {
    /// When the row of dots is shown.
    public struct IndexDisplayMode: Equatable, Sendable {
        /// The modes, as a value a `switch` can read.
        enum Mode: Equatable, Sendable {
            case automatic, always, never
        }

        let mode: Mode

        /// Shows the dots when there is more than one page.
        public static let automatic = Self(mode: .automatic)

        /// Shows the dots always, even for a single page.
        public static let always = Self(mode: .always)

        /// Never shows the dots. The pages still turn with ← and → from a
        /// control on the page that doesn't use them, and from the tab view
        /// itself where the page has nothing to focus.
        public static let never = Self(mode: .never)
    }

    /// When the row of dots is shown.
    let indexDisplayMode: IndexDisplayMode

    /// Creates a paging tab view style.
    ///
    /// - Parameter indexDisplayMode: When to show the row of dots that marks
    ///   the page on screen.
    public init(indexDisplayMode: IndexDisplayMode = .automatic) {
        self.indexDisplayMode = indexDisplayMode
    }

    /// Whether the dots are shown for `pages` pages.
    func showsIndex(pages: Int) -> Bool {
        switch indexDisplayMode.mode {
        case .automatic: pages > 1
        case .always: true
        case .never: false
        }
    }
}

extension TabViewStyle where Self == PageTabViewStyle {
    /// A tab view style that shows one page at a time, with a row of dots
    /// beneath that marks which.
    public static var page: PageTabViewStyle { PageTabViewStyle() }

    /// A tab view style that shows one page at a time, its row of dots shown
    /// as `indexDisplayMode` says.
    ///
    /// - Parameter indexDisplayMode: When to show the row of dots.
    public static func page(indexDisplayMode: PageTabViewStyle.IndexDisplayMode) -> PageTabViewStyle {
        PageTabViewStyle(indexDisplayMode: indexDisplayMode)
    }
}

// MARK: - The index's style

/// A specification for how the index of a paging view is drawn: the row of
/// dots beneath a ``TabView`` in the ``PageTabViewStyle``.
///
/// Set it with ``View/indexViewStyle(_:)``. TUI has one, ``page``.
///
/// Like TUI's other style protocols this one has no requirements, and the
/// framework reads a style off its type: a type of the app's own draws as
/// ``page``.
@preconcurrency @MainActor
public protocol IndexViewStyle {}

/// The index of a paging view as a row of dots, `● ○ ○`, one for each page,
/// the page on screen filled.
///
/// Its background is a chip of the tab view's own surface behind the dots,
/// shown as ``BackgroundDisplayMode`` says.
///
/// `Equatable` for the reason given under ``TabViewStyle``.
nonisolated public struct PageIndexViewStyle: IndexViewStyle, Equatable, Sendable {
    /// When the dots are drawn on a background of their own.
    public struct BackgroundDisplayMode: Equatable, Sendable {
        /// The modes, as a value a `switch` can read.
        enum Mode: Equatable, Sendable {
            case automatic, interactive, always, never
        }

        let mode: Mode

        /// As ``interactive``.
        public static let automatic = Self(mode: .automatic)

        /// A background while the dots have the focus, and none otherwise.
        public static let interactive = Self(mode: .interactive)

        /// A background always.
        public static let always = Self(mode: .always)

        /// No background: the dots on whatever is behind them.
        public static let never = Self(mode: .never)
    }

    /// When the dots are drawn on a background of their own.
    let backgroundDisplayMode: BackgroundDisplayMode

    /// Creates a page index view style.
    ///
    /// - Parameter backgroundDisplayMode: When to draw the dots on a
    ///   background of their own.
    public init(backgroundDisplayMode: BackgroundDisplayMode = .automatic) {
        self.backgroundDisplayMode = backgroundDisplayMode
    }

    /// Whether the dots are drawn on their background, while they have the
    /// focus or not.
    func drawsBackground(isFocused: Bool) -> Bool {
        switch backgroundDisplayMode.mode {
        case .automatic, .interactive: isFocused
        case .always: true
        case .never: false
        }
    }
}

extension IndexViewStyle where Self == PageIndexViewStyle {
    /// An index drawn as a row of dots, its background shown while it has
    /// the focus.
    public static var page: PageIndexViewStyle { PageIndexViewStyle() }

    /// An index drawn as a row of dots, its background shown as
    /// `backgroundDisplayMode` says.
    ///
    /// - Parameter backgroundDisplayMode: When to draw the dots on a
    ///   background of their own.
    public static func page(backgroundDisplayMode: PageIndexViewStyle.BackgroundDisplayMode) -> PageIndexViewStyle {
        PageIndexViewStyle(backgroundDisplayMode: backgroundDisplayMode)
    }
}

// MARK: - Environment

extension EnvironmentValues {
    /// Environment key for the index view style.
    private struct IndexViewStyleKey: EnvironmentKey {
        static var defaultValue: PageIndexViewStyle { PageIndexViewStyle() }
    }

    /// How the paging tab views here draw their index: a ``PageIndexViewStyle``,
    /// the only one TUI draws, which a style of the app's own reads as.
    var pageIndexViewStyle: PageIndexViewStyle {
        get { self[IndexViewStyleKey.self] }
        set { self[IndexViewStyleKey.self] = newValue }
    }
}

extension View {
    /// Sets the style for the index views within this view: the row of dots
    /// beneath a ``TabView`` in the ``PageTabViewStyle``.
    ///
    /// ```swift
    /// TabView { … }
    ///     .tabViewStyle(.page)
    ///     .indexViewStyle(.page(backgroundDisplayMode: .always))
    /// ```
    ///
    /// - Parameter style: The style to apply.
    /// - Returns: A view whose paging tab views draw their index in `style`.
    nonisolated public func indexViewStyle<S: IndexViewStyle>(_ style: S) -> some View {
        environment(\.pageIndexViewStyle, (style as? PageIndexViewStyle) ?? PageIndexViewStyle())
    }
}
