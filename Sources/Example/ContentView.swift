//  🖥️ TUI — A Terminal UI framework for Swift
//  ContentView.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUI

// MARK: - Demo Page Enum

/// The available demo pages in the example app.
enum DemoPage: Int, CaseIterable {
    case menu
    case textStyles
    case colors
    case containers
    case overlays
    case layout
    case buttons
    case toggles
    case textInput
    case radioButtons
    case spinners
    case lists
    case tables
    case scrollView
    case sliders
    case steppers
    case splitView
    case images
    case emoji
    case pickers
    case progress
    case mouse
    case theme
    case emptyState
    case tabViews
    case forms
    case statePersistence
    case lifecycle
    case preferences
    case focus
    case menus
    case navigation
    case animation
    case layering
    case help
    case shapes
    case terminal
    case files

    // The browser demo that sets this: `Tools/Web/site/index.html`.
    /// The page to open on, so a demo page can be inspected without navigating
    /// to it: `Example --page emoji`, or `TUI_EXAMPLE_PAGE=emoji Example`.
    ///
    /// Verifying a rendering defect means looking at the page that shows it, on
    /// each terminal, and the terminals cannot always be typed into (a remote
    /// session, a screen-reading harness, an automation tier that permits
    /// clicks but not keystrokes). Landing directly on the page removes the
    /// navigation from the test. The variable is for where there is no command
    /// line to add a flag to: the browser demo sets it from its start-page
    /// picker.
    static let launchPage: Self = launchPage(
        arguments: CommandLine.arguments, environment: ProcessInfo.processInfo.environment)

    // Flags beat variables: `Environment variables for developing TUI.md`.
    /// The page `--page NAME` among `arguments` names, or else the one
    /// `TUI_EXAMPLE_PAGE` in `environment` names; the menu when neither names
    /// a page.
    ///
    /// The flag beats the variable, as Stress's flags beat its variables. A
    /// flag naming no page
    /// opens the menu rather than falling through to the variable: the flag is
    /// what was typed last, so it is what was meant, and it was a mistake.
    static func launchPage(arguments: [String], environment: [String: String]) -> Self {
        var remaining = arguments.dropFirst().makeIterator()
        while let argument = remaining.next() {
            guard argument == "--page", let name = remaining.next() else { continue }
            return named(name) ?? .menu
        }
        guard let name = environment["TUI_EXAMPLE_PAGE"] else { return .menu }
        return named(name) ?? .menu
    }

    // `Tools/Web/build.sh` reads these names from this enum's source.
    /// The page whose case name is `name`, in any case: `tabViews` or
    /// `tabviews`. Nil when none is.
    ///
    /// Matched by case NAME rather than raw value: the raw value is the Int the
    /// menu is ordered by, which would make a name depend on where a page sits
    /// in the list. The browser demo's build reads the same names from this
    /// enum's source for its start-page picker.
    static func named(_ name: String) -> Self? {
        let wanted = name.lowercased()
        return allCases.first { String(describing: $0).lowercased() == wanted }
    }
}

// MARK: - App-wide styling

/// App-wide styling toggles edited on the Theme page and applied to every page,
/// demonstrating the styling cascade: a tint (accent override), uppercase
/// section headers (a `.chrome` role), and bold button text (a `.control`
/// scope).
struct ExampleStyling: Equatable {
    var tint: Color?
    var uppercaseSectionHeaders = false
    var boldButtons = false
    /// Whether the app leaves TUI's tooltip settings out of the settings panel
    /// and the View menu, with `Scene.builtInSettings(excluding:)`: what an app
    /// does with a setting that doesn't suit it.
    var excludesTooltipSettings = false
    /// The app-wide checkbox glyph style (`.unicode`, `.emoji`, or `.ascii`),
    /// applied to every Toggle / RadioButton in the app via `.toggleCharacterSet(_:)`.
    /// Starts at the terminal-adaptive default (emoji under Terminal.app,
    /// unicode elsewhere); the Theme page's picker overrides it.
    var toggleCharacterSet: ToggleCharacterSet = .automatic
    /// A user-built border, edited on the Theme page. When non-nil it overrides
    /// the built-in border the app has chosen for the whole app; nil falls back
    /// to the built-in appearance (F3/the appearance picker).
    var customBorder: BorderStyle?
    /// How the window's bars frame themselves, edited on the Theme page and
    /// applied with `Scene.windowToolbarStyle(_:)`: `.expanded` boxes them (the
    /// default), `.unified` rules them, `.unifiedCompact` draws neither.
    var toolbarStyle: ExampleToolbarStyle = .expanded
    /// How controls draw their faces, edited on the Theme page and in View ▸
    /// Control Style and applied at the scene, so the window's bars follow:
    /// `.automatic`, filled, by default.
    var controlStyle: ControlStyle = .automatic
    /// Where scrolling views draw their indicators, edited on the Theme page and
    /// applied at the scene: in room of their own (the framework's default, so
    /// the picker starts on it), or over the content's edge while the pointer
    /// is over the view.
    var scrollIndicatorPlacement: ScrollIndicatorPlacement = .besideContent

    /// The control styles the Example offers, each with its name's key.
    static let controlStyles: [(key: String, style: ControlStyle)] = [
        ("controlStyle.automatic", .automatic), ("controlStyle.block", .block),
        ("controlStyle.lines", .lines), ("controlStyle.braille", .braille),
        // Two dots thick, as the appearance list's "Thick Braille" is.
        ("controlStyle.thickBraille", .braille(thickness: 2)), ("controlStyle.blank", .blank),
    ]
}

/// The window toolbar styles the Theme page offers.
enum ExampleToolbarStyle: CaseIterable {
    case unified, expanded, unifiedCompact

    /// The style itself, erased: a scene's modifiers cannot be chosen with an
    /// `if`, so the scene takes the choice through
    /// `windowToolbarStyle(_: any WindowToolbarStyle)`.
    var style: any WindowToolbarStyle {
        switch self {
        case .unified: .unified
        case .expanded: .expanded
        case .unifiedCompact: .unifiedCompact
        }
    }
}

// MARK: - Content View (Page Router)

/// The main content view that switches between pages.
///
/// This view acts as a router, displaying the appropriate demo page
/// based on the current state. It uses `@State` for all reactive
/// properties — exactly like SwiftUI.
struct ContentView: View {
    /// The app-wide palette, owned by `ExampleApp` and applied to the scene.
    /// ⇧F2 loads the next preset into it; the Theme page edits it. Editing this
    /// re-themes every page (it drives the scene's `.palette`).
    @Binding var palette: CustomizablePalette
    /// App-wide styling toggles (tint, uppercase headers, bold buttons), edited on
    /// the Theme page and applied to every page via the styling cascade.
    @Binding var styling: ExampleStyling
    @State private var currentPage: DemoPage
    /// The main menu's last chosen entry — restored as the focused row when
    /// you come back to the menu, so navigation resumes where you left it.
    @State private var menuSelection: DemoPage = .textStyles
    /// Which built-in preset ⇧F2 last loaded — so ⇧F2 can cycle from there.
    @State private var presetIndex: Int = 0
    /// Lifecycle-demo counters, owned here so they survive leaving and
    /// re-entering the Lifecycle page (per-page `@State` resets on each visit,
    /// so the `.onAppear` / `.task` counts could never be seen to climb).
    @State private var lifecycle = LifecycleCounters()

    // Appearance (border style) is the other app-wide theme axis; cycling it
    // re-renders every page. (Palette lives in `palette` above, not here.)
    @Environment(\.chooseAppearance) private var chooseAppearance

    /// The app's quit key, which the Focus page chooses.
    @Binding private var quitKey: QuitShortcut

    /// - Parameter page: The page to open on: the one the command line or the
    ///   environment names (``DemoPage/launchPage``) unless a test names one.
    init(
        palette: Binding<CustomizablePalette>, styling: Binding<ExampleStyling>, quitKey: Binding<QuitShortcut>,
        page: DemoPage = .launchPage
    ) {
        self._palette = palette
        self._styling = styling
        self._quitKey = quitKey
        self._currentPage = State(initialValue: page)
    }

    var body: some View {
        // Capture bindings for use in closures
        let pageSetter = $currentPage

        // Show current page based on state
        // Note: Background color is set by AppRunner using theme.background
        pageContent(for: currentPage, pageSetter: pageSetter)
            // Every page keeps what was entered on it while you visit another —
            // text typed, toggles set, a list's selection — for the session. The
            // pages that demonstrate persistence persist through their own
            // storage, across sessions; nothing else does.
            .keepsStateWhileHidden()
            // One column of breathing room down each side, on every page.
            // Applied here rather than in `scrollableDemoPage()` because only 22
            // of the 36 pages use that wrapper — a split view, a tab view and
            // the image page fill the viewport themselves — and a gutter that
            // appeared on two thirds of the app would read as a mistake.
            //
            // Unconditional, not fitted. A page holding a List or a Table fills
            // whatever width it is offered, and `ViewThatFits` now accepts a
            // candidate that fills the axis it is testing — so the padded
            // candidate would be taken at EVERY width, gutter and all, and the
            // unpadded one below it would be unreachable. A fit test that can
            // only ever answer yes is not a fit test. Two columns cost 1% of a
            // 200-column terminal and 5% of a 40-column one, and the
            // alternative is text against the bezel.
            .padding(.horizontal, 1)
            // App-wide styling from the Theme page: the scene's `.theme` handles
            // tint; these add chrome + control text styling across every page.
            // `nil` attributes mean "no override", so the toggles are off by default.
            .style(.chrome(.sectionHeader)) {
                $0.textCase = styling.uppercaseSectionHeaders ? .uppercase : nil
            }
            .style(.control(.button)) { $0.bold = styling.boldButtons ? true : nil }
            // App-wide checkbox glyphs: a local `.toggleCharacterSet` (e.g. the Toggle
            // page's side-by-side demo) still overrides this for its own subtree.
            .toggleCharacterSet(styling.toggleCharacterSet)
            // The app-wide border now flows from the scene: `main.swift` applies
            // `.appearance(...)` for the user-built custom border (or defers to
            // the choice F3 and the picker make), reaching the window's
            // bars as well as this content. A local `.appearance(_:)`
            // still overrides per view.
            .onKeyEvent { event in
                switch event.key {
                case .escape:
                    // ESC goes back to the menu from a sub-page. On the menu it
                    // does nothing — quitting is ⌃Q (no default ESC→quit binding),
                    // so we leave the event unconsumed rather than implying it exits.
                    if currentPage != .menu {
                        pageSetter.wrappedValue = .menu
                        return true  // Consumed
                    }
                    return false
                case .f2 where event.shift:
                    // Function keys are used (not a letter) so the shortcut
                    // works on EVERY page without colliding with TextField /
                    // SecureField input. Shifted: plain F2 is TUI's settings
                    // panel, which the app menu's Settings… names, and an
                    // app's own binding on it would come first and hide it.
                    nextPalette()
                    return true
                case .f3:
                    nextBorder()
                    return true
                default:
                    return false
                }
            }
            // The window's bars, declared once for every page — so they never
            // move as the pages change. The top bar's title slot shows the
            // page's own `.navigationTitle` (and `.navigationSubtitle`), with
            // the version beside it. It is customizable (`toolbar(id:)`), so
            // View ▸ Customize Toolbar…, or a right-click on the bar, lets the
            // reader add what ⇧F2 and F3 do as buttons, which start out of it.
            .toolbar(id: "example.main") {
                ToolbarItem(id: "palette", placement: .primaryAction) {
                    Button(L("commands.nextPalette")) { nextPalette() }
                }
                .defaultCustomization(.hidden)
                ToolbarItem(id: "border", placement: .primaryAction) {
                    Button(L("commands.nextBorder")) { nextBorder() }
                }
                .defaultCustomization(.hidden)
                ToolbarItem(id: "version", placement: .primaryAction) { DemoVersionInfo() }
            }
            // The bottom bar, the line of key hints: not customizable.
            .toolbar {
                ToolbarItem(placement: .bottomBar) { StatusBar() }
            }
            // What the menu bar's Go menu acts on (`ExampleCommands`): the
            // page, published for the scene, so the commands see it wherever
            // the focus is.
            .focusedSceneValue(\.examplePage, pageSetter)
    }

    /// Loads the next built-in preset into the app palette: ⇧F2, and the top
    /// bar's Next Palette button (View ▸ Customize Toolbar… adds it; View ▸
    /// Palette picks a preset by name).
    ///
    /// From the palette on SCREEN, not from this view's own cursor: the Theme
    /// page's picker changes the palette without touching `presetIndex`, after
    /// which ⇧F2 advanced from a stale cursor — a visible no-op, or a jump back.
    /// A customised palette matches no preset; then the cursor is the best
    /// answer left.
    private func nextPalette() {
        let current = PaletteRegistry.all.firstIndex { $0.id == palette.id } ?? presetIndex
        presetIndex = (current + 1) % PaletteRegistry.all.count
        palette = CustomizablePalette(from: PaletteRegistry.all[presetIndex])
    }

    /// Cycles the border appearance globally: F3, `b` on the Containers page,
    /// and the top bar's Next Border Style button (View ▸ Border Style picks
    /// one by name). `@Environment` resolves correctly inside the handlers
    /// that call it.
    ///
    /// The Theme page's custom border is laid over the built-in ones, so it
    /// goes, as it does when that page's picker chooses one: under it a press
    /// changed nothing on the screen.
    private func nextBorder() {
        styling.customBorder = nil
        chooseAppearance.next()
    }

    /// Cycles the border appearance the other way: `B` on the Containers page.
    private func previousBorder() {
        styling.customBorder = nil
        chooseAppearance.previous()
    }

    @ViewBuilder
    // The complexity is one case per demo page — exactly what you'd
    // want to see when adding or removing a page; splitting fragments it.
    // swiftlint:disable:next cyclomatic_complexity
    private func pageContent(for page: DemoPage, pageSetter: Binding<DemoPage>) -> some View {
        // Pages are constructed directly per case. Their `@State` no longer
        // collides across pages: the framework binds each view's `@State` to its
        // own render identity (a conditional branch carries a distinct identity),
        // so the page switch keeps each page's state independent.
        switch page {
        case .menu:
            // The quick-jump shortcuts are the menu rows' own
            // `.keyboardShortcut`, and the menu lists each next to its title —
            // repeating them in the status bar would be noise.
            MainMenuPage(currentPage: $currentPage, menuSelection: $menuSelection)
                // No Return item of its own: the bar carries one by default,
                // labelled by whatever holds the focus — which on this page is
                // a menu row, so it reads "choose".
        case .textStyles:
            TextStylesPage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .colors:
            ColorsPage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .containers:
            // Its own footer: it carries the b / B border-style cycling.
            ContainersPage(nextBorder: nextBorder, previousBorder: previousBorder)
        case .overlays:
            OverlaysPage(onBack: { pageSetter.wrappedValue = .menu })
        case .layout:
            LayoutPage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .navigation:
            NavigationPage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .buttons:
            ButtonsPage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .toggles:
            TogglePage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .textInput:
            TextInputPage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .radioButtons:
            RadioButtonPage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .spinners:
            SpinnersPage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .lists:
            ListPage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .tables:
            TablePage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .scrollView:
            ScrollViewPage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .sliders:
            SliderPage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .steppers:
            StepperPage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .splitView:
            SplitViewPage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .images:
            ImagesPage()
        case .emoji:
            EmojiPage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .pickers:
            PickerPage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .progress:
            ProgressViewPage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .mouse:
            MousePage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .menus:
            MenusPage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .theme:
            ThemePage(palette: $palette, styling: $styling)
                .statusBarItems(subPageItems(pageSetter: pageSetter))
        case .emptyState:
            ContentUnavailablePage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .tabViews:
            TabViewPage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .forms:
            FormPage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .statePersistence:
            StatePersistencePage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .lifecycle:
            LifecyclePage(counters: $lifecycle).statusBarItems(subPageItems(pageSetter: pageSetter))
        case .preferences:
            PreferencesPage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .focus:
            FocusPage(quitKey: $quitKey).statusBarItems(subPageItems(pageSetter: pageSetter))
        case .animation:
            AnimationPage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .layering:
            LayeringPage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .help:
            HelpPage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .shapes:
            ShapesPage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .terminal:
            TerminalPage().statusBarItems(subPageItems(pageSetter: pageSetter))
        case .files:
            FilePanelsPage().statusBarItems(subPageItems(pageSetter: pageSetter))
        }
    }

    /// Common status bar items for sub-pages.
    private func subPageItems(pageSetter: Binding<DemoPage>) -> [any StatusBarItemProtocol] {
        [
            StatusBarItem(shortcut: Shortcut.escape, label: "status.back") { [pageSetter] in
                pageSetter.wrappedValue = .menu
            }
        ]
    }
}
