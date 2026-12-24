//  🖥️ TUI — A Terminal UI framework for Swift
//  _MenuBarCore.swift
//
//  The menu bar a scene's commands draw, on the window's top row.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIApp
import TUIFoundation

/// The menu bar: one row of menu titles, from the commands the scene declares,
/// each of which opens its menu.
///
/// The window's chrome host draws it on the top row, after the page and the
/// toolbars (`WindowChromeState.menuBar`), so it walks the commands — evaluating
/// the bodies of commands of the app's own type, with their `@FocusedValue`s —
/// after the page has published this frame's focused values.
///
/// **Opening a menu.** A press on a title — dragged down the menu and let go
/// on an item, it runs the item, as a Mac's menu bar does — F10, which walks
/// the titles with every menu closed (the bar mode,
/// ``walkTitles(_:over:state:titleIDs:sectionID:context:)``: a title's letter,
/// Down or Return opens its menu), or Alt and a title's letter where the
/// terminal sends Option as Meta (``MenuBarMnemonics``: one per title, no two
/// the same, underlined in the bar mode and while Option is held where the
/// terminal reports it). With a menu open, Left and
/// Right step to the menu beside it, F10 and Escape close it, and Alt and a
/// letter open that menu instead; and the pointer moved or dragged onto
/// another title opens its menu, as on a Mac
/// (``titleTracking(_:titles:state:context:)``). The open menu is a pop-up `Menu`'s:
/// the same rows, keys and highlight, hanging from its title over the whole
/// window. A keyboard-opened menu highlights its first enabled item, a
/// pointer-opened one nothing; Up on the first item goes back to the title,
/// the menu open with nothing highlighted, where Left and Right step along
/// the titles without entering the menus and Down enters again
/// (`presentMenuPopover`'s keys). The titles are not in the Tab ring: the bar is reached by its
/// keys and the pointer.
///
/// **Titles wider than the row.** The row scrolls to keep the open menu's
/// title, or the bar mode's highlight, in view, with « and » where titles are
/// hidden, a press on either opening the hidden title beside it
/// (``TitleScroll``). Every key that walks the titles reaches a hidden one.
///
/// **Shortcuts with every menu closed.** A command's keyboard shortcut works
/// whether its menu is open or not, as SwiftUI's do. A closed menu draws
/// nothing, so each frame the closed menus' items are rendered for their
/// registrations alone (`RenderContext.withRegistrationOnlyChannels()`): into
/// the live shortcut registry, below whatever the page registered on the same
/// key (`KeyboardShortcutRegistry.registeringCommands(_:)`), and into nothing
/// else — no focus, no click region, no status-bar item, no frame demand.
/// A `.disabled` command registers nothing, as a disabled button does not.
struct _MenuBarCore: View, Renderable {
    /// What the scene's commands modifiers gathered.
    let commands: SceneCommands

    /// Shows the app menu's About alert (``_MenuBar``).
    let showAbout: () -> Void

    /// StateStorage property indices. The bar is drawn at an identity of the
    /// chrome host's, where no composite content renders.
    private enum StateIndex {
        static let state = 0
    }

    var body: Never { fatalError("_MenuBarCore renders via Renderable") }

    /// The menu bar for `commands`, or `nil` where no modifier declared any:
    /// a scene that only takes commands away (`commandsRemoved()`) declares
    /// none, and has no menu bar.
    @MainActor
    static func menuBar(for commands: SceneCommands) -> AnyView? {
        let declares = commands.declarations.contains { ($0 as? CommandsDeclaration)?.commands != nil }
        return declares ? AnyView(_MenuBar(commands: commands)) : nil
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        guard !context.isMeasuring else { return FrameBuffer(lines: [""]) }
        let state = state(in: context)
        // Keep the box alive across the run loop's per-frame StateStorage GC.
        context.stateStorage?.markActive(context.identity)
        // Drawn as a backdrop — under a modal (`_WindowChromeHost.menuBarBuffer`)
        // — the bar is a picture of itself. Its keys and shortcuts go to the
        // backdrop's throwaway channels already; the mouse dispatcher is the
        // live one, so its open menu closes and its titles take no click, as
        // an inert toolbar item drops its regions (`_ToolbarEntryView`).
        let isInert = context.environment.drawsBackdrop
        if isInert { state.close() }
        let menus = resolvedMenus(context: context)
        // The open menu is held by its key, so one put in before it or taken
        // out leaves it open; one that is gone closes.
        state.adopt(menuKeys: menus.map(\.key))
        let titles = titleRow(
            menus, open: state.openMenu ?? state.highlightedTitle, walking: state.highlightedTitle != nil,
            context: context)
        let sectionID = "menubar-\(context.identity.path)"
        registerShortcuts(
            of: menus, named: titles.names, except: state.openMenu,
            openSectionID: !isInert && state.openMenu != nil ? sectionID : nil,
            dismiss: { [weak state] in state?.close() }, context: context)
        var buffer = FrameBuffer(lines: [titles.line])
        guard !isInert else { return buffer }
        let titleIDs = attachTitleRegions(to: &buffer, titles, state: state, context: context)
        if let open = state.openMenu {
            present(
                menus[open], at: open, over: &buffer, state: state,
                titles: titles, tracking: titleTracking(titleIDs, titles: titles, state: state, context: context),
                sectionID: sectionID, context: context)
        } else if state.highlightedTitle != nil {
            walkTitles(titles, over: &buffer, state: state, titleIDs: titleIDs, sectionID: sectionID, context: context)
        } else {
            // A menu just closed hands the focus back to the page.
            context.environment.focusManager?.deactivateSection(id: sectionID)
            attachOpeningKeys(titles, state: state, context: context)
        }
        return buffer
    }

    /// The persisted state, or a throwaway one outside a running app (no
    /// StateStorage: nothing then opens).
    private func state(in context: RenderContext) -> MenuBarState {
        guard let storage = context.stateStorage else { return MenuBarState() }
        let box: StateBox<MenuBarState> = storage.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.state),
            default: MenuBarState())
        return box.value
    }

    // MARK: The menus

    /// The bar's menus this frame: every declaration's commands walked, in
    /// the order the modifiers stand from the inside out, over the scene's own
    /// commands unless a modifier took them away.
    private func resolvedMenus(context: RenderContext) -> [ResolvedCommandMenu] {
        var collector = CommandsCollector(
            environment: context.environment, storage: context.stateStorage,
            identity: context.identity.child(type: Self.self), observingAt: context)
        for (index, declaration) in commands.declarations.enumerated() {
            guard let commands = (declaration as? CommandsDeclaration)?.commands else { continue }
            collector.step(index, commands)
        }
        // The app's state its `DisplayCommands` chooses into, for the settings
        // panel's View tab to choose into too (`ViewPreferenceOverrides`).
        if !context.isMeasuring {
            context.environment.viewPreferenceOverrides?.displayBindings = collector.displayBindings
        }
        // At the place a closed menu's items render to register their keys
        // (`registerShortcuts`), so what a look at them evaluates is theirs.
        let makesNoRows = { (items: CommandItems, menuKey: String) in
            items.makesNoRows(under: context.withChildIdentity(erasedType: _CommandMenuItems.self, key: menuKey))
        }
        guard commands.includesSceneCommands else { return collector.resolvedMenus(makesNoRows: makesNoRows) }
        let own = SceneOwnCommands(
            showAbout: showAbout, commandsOfferCustomizeToolbar: collector.offersCustomizeToolbar,
            commandsOfferDisplayChoices: collector.offersDisplayChoices)
        return collector.resolvedMenus(defaults: { own.items(for: $0, context: context) }, makesNoRows: makesNoRows)
    }

    /// The open menu, presented as a pop-up `Menu`'s is, hanging from its
    /// title: its first row's text under the title's.
    private func present(
        _ menu: ResolvedCommandMenu, at index: Int, over buffer: inout FrameBuffer,
        state: MenuBarState, titles: TitleRow, tracking: MenuBackdropPassThrough?, sectionID: String,
        context: RenderContext
    ) {
        var presenter = context
        let count = titles.columns.count
        presenter.environment.menuBarStep = MenuBarStep { [weak state] offset, entersMenu in
            state?.step(offset, among: count, withSelection: entersMenu)
        }
        func presentMenu(over target: inout FrameBuffer) {
            presentMenuPopover(
                items: _CommandMenuItems(groups: menu.groups), over: &target, controller: state.controller,
                sectionID: sectionID, itemsIndex: index,
                anchor: MenuAnchor(x: max(0, titles.columns[index] - 1), y: 1, controlHeight: 1),
                dismiss: { [weak state] in state?.close() }, passThrough: tracking, context: presenter)
        }
        if let registry = context.environment.keyboardShortcutRegistry {
            registry.registeringCommands {
                registry.currentCommandMenu = titles.names[index]
                defer { registry.currentCommandMenu = nil }
                presentMenu(over: &buffer)
            }
        } else {
            presentMenu(over: &buffer)
        }
        attachOpenMenuKeys(titles, state: state, sectionID: sectionID, context: context)
    }

    // MARK: The shortcuts

    /// Registers the key equivalents of `menus`' items but the open one's,
    /// which registers as it draws, each menu rendered at an identity of its
    /// own for its registrations alone, and listed under its title (`names`:
    /// ``KeyboardShortcutRegistry/currentCommandMenu``).
    private func registerShortcuts(
        of menus: [ResolvedCommandMenu], named names: [String], except open: Int?,
        openSectionID: String?, dismiss: @escaping () -> Void, context: RenderContext
    ) {
        guard let registry = context.environment.keyboardShortcutRegistry else { return }
        context.withThrowawayFrameDemand { quiet in
            var unseen = quiet.withRegistrationOnlyChannels()
            if let openSectionID {
                unseen.environment.activeFocusSectionID = openSectionID
                unseen.environment.dismissMenu = DismissMenuAction(action: dismiss)
            }
            // Tall enough for every row: a row a column had no room for would
            // never render, and never register its key.
            unseen.availableHeight = Self.registrationCanvasHeight
            unseen.hasExplicitHeight = false
            registry.registeringCommands {
                defer { registry.currentCommandMenu = nil }
                for (index, menu) in menus.enumerated() where index != open {
                    registry.currentCommandMenu = names[index]
                    _ = TUIView.renderToBuffer(
                        _CommandMenuItems(groups: menu.groups),
                        context: unseen.withChildIdentity(erasedType: _CommandMenuItems.self, key: menu.key))
                }
            }
        }
    }

    /// How tall a canvas the closed menus' items are rendered on.
    private static let registrationCanvasHeight = 4096

    /// How wide a canvas each title is drawn on (``line(_:at:)``).
    private static let titleCanvasWidth = 1024
}

// MARK: - The Titles

extension _MenuBarCore {
    /// The bar's row of titles, and where each title is.
    struct TitleRow {
        /// The row, drawn.
        let line: String

        /// Each title's first column, the cell before its text.
        let columns: [Int]

        /// Each title's width, its cell on each side included.
        let widths: [Int]

        /// Each title's mnemonic, lowercased (``MenuBarMnemonics``); none for
        /// the app's menu.
        let mnemonics: [Character?]

        /// Each title's words.
        let names: [String]

        /// The « and » drawn where the titles are wider than the row, each
        /// standing for a hidden title (``TitleScroll``).
        var indicators: [Indicator] = []

        /// A « or a », in its column, and the hidden title a press on it
        /// opens: the last before the row's first, or the first after its
        /// last.
        struct Indicator: Equatable {
            let column: Int
            let target: Int
        }
    }

    // Reported by the owner, 2026-10-28, #38.
    /// Where each title is drawn: one identity per title, keyed by its place
    /// in the bar, and another for its underlined drawing
    /// (``MnemonicTitleLabel``).
    ///
    /// NOT one identity for the whole row. Whatever a view keeps at its
    /// identity — an animated value's record above all — was then shared by
    /// every title, so in a pass that carried an animation (any
    /// `withAnimation` on the page: the pass's transaction is the change's)
    /// each title animated from the one drawn before it at the same place.
    /// The trailing cell of `" Help "` stands in its column 5, and every title drew
    /// a blank there for that frame — the `E` of "Example" and the `o` of
    /// "Window" blinked out with each step of a `PhaseAnimator`.
    enum TitleLabel {}

    /// Where a title's drawing with its letter underlined is made: apart from
    /// its plain drawing (``TitleLabel``), which the same pass makes first.
    enum MnemonicTitleLabel {}

    /// The row of titles: each menu's with a cell on each side, one after
    /// another from the left edge, the app's menu in bold, as a menu bar's
    /// first title is, and the open menu's — or, `walking` the bar with every
    /// menu closed, the highlighted title's — in reverse. Where they are
    /// wider than the row, it scrolls to keep that title in view, with « and
    /// » where titles are hidden (``TitleScroll``). In the bar mode, and
    /// while Option is held where the terminal reports it
    /// (``showsMnemonics(_:)``), each title's letter is underlined.
    func titleRow(_ menus: [ResolvedCommandMenu], open: Int?, walking: Bool, context: RenderContext) -> TitleRow {
        let appName = context.environment.resolvedAboutPanel.name
        var drawn = menus.enumerated().map { index, menu in
            let title = title(of: menu, appName: appName)
            let place = context.withChildIdentity(type: TitleLabel.self, index: index)
            // A closed menu's, which is nearly every one at nearly every walk, is its name
            // with a plain cell on each side: put on here, as a stack of three texts a title was
            // most of what drawing the bar's row cost.
            guard index == open || context.environment.drawsBackdrop else { return " " + self.line(title, at: place) + " " }
            return self.line(chunk(title, open: index == open, context), at: place)
        }
        let names = drawn.map { $0.stripped.trimmingCharacters(in: .whitespaces) }
        let plain: [String?] = zip(menus, names).map { menu, name in
            // The app's menu has no letter (``MenuBarMnemonics``).
            if case .standard(.app) = menu.title { return nil }
            return name
        }
        let kept = MenuBarMnemonics.kept(by: context.environment.focusManager?.currentFocused)
        let mnemonics = MenuBarMnemonics.assign(plain, keeping: kept)
        if walking || showsMnemonics(context) {
            for (index, letter) in mnemonics.enumerated() {
                guard let letter, let title = plain[index], let parts = MenuBarMnemonics.split(title, at: letter)
                else { continue }
                let underlined = HStack(spacing: 0) {
                    Text(verbatim: parts.before)
                    Text(verbatim: parts.letter).underline()
                    Text(verbatim: parts.after)
                }
                drawn[index] = self.line(
                    chunk(underlined, open: index == open, context),
                    at: context.withChildIdentity(type: MnemonicTitleLabel.self, index: index))
            }
        }
        return laidOut(drawn, lit: open, width: context.availableWidth, mnemonics: mnemonics, names: names)
    }

    /// `name` with a cell on each side, in reverse if its menu is `open`.
    @ViewBuilder
    private func chunk(_ name: some View, open: Bool, _ context: RenderContext) -> some View {
        let chunk = HStack(spacing: 0) {
            Text(" ")
            name
            Text(" ")
        }
        let palette = context.environment.palette
        if open {
            chunk.foregroundStyle(palette.appHeaderBackground).background(palette.foreground)
        } else if context.environment.drawsBackdrop {
            // Under a modal the bar takes no key and no click: drawn as a
            // disabled control is, in the faint ink on its own ground, rather
            // than looking ready to use (the owner, 2026-10-28).
            chunk.foregroundStyle(
                palette.foreground.opacity(ViewConstants.disabledForeground, over: palette.appHeaderBackground))
        } else {
            chunk
        }
    }

    /// Whether the titles' letters are shown: while Option is held, where the
    /// terminal reports a modifier key held alone (the kitty keyboard
    /// protocol: `modifierKeyMonitor` is published only there). Elsewhere
    /// nothing says Option is down, and nothing is shown.
    ///
    /// Read each frame, so the bar asks for a frame when Option changes —
    /// and only Option: Shift, held for every capital typed, asks for none.
    private func showsMnemonics(_ context: RenderContext) -> Bool {
        guard let monitor = context.environment.modifierKeyMonitor else { return false }
        // Drawn from keys that change between frames with no state changing,
        // as a modifier key alternate is: no memo may keep it. An unkeyed
        // read, not a read of the pulse: that kept the animation clock
        // ticking, and every tick rendering the whole scene, in every app
        // with a menu bar on a terminal that reports Option held alone
        // (Ghostty, 2026-11-10). The change of Option asks for its frame.
        context.environment.volatileReadTracker?.recordUnkeyedRead()
        if !context.isMeasuring { monitor.noteDrawnFrom(.option) }
        return monitor.current.contains(.option)
    }

    /// `view` drawn on one line at its natural width, in `context` — an
    /// identity of the title's own (``TitleLabel``): on a canvas wider than
    /// any title rather than the bar's width, or a title wider than the
    /// terminal would come back cut to an ellipsis instead of whole, for the
    /// row to scroll to (``TitleScroll``).
    private func line(_ view: some View, at context: RenderContext) -> String {
        var lineContext = context
        lineContext.availableWidth = max(context.availableWidth, Self.titleCanvasWidth)
        lineContext.hasExplicitWidth = false
        return TUIView.renderToBuffer(view, context: lineContext).lines.first ?? ""
    }

    /// `menu`'s title, the app's menu titled `appName`.
    private func title(of menu: ResolvedCommandMenu, appName: String) -> Text {
        switch menu.title {
        case .standard(.app): Text(appName).bold()
        case .standard(let standard): Text(Self.name(of: standard, appName: appName))
        case .declared(let name): name
        }
    }

    /// A standard menu's name, in the app's language, the app's titled
    /// `appName` (``ResolvedAboutPanel/name``).
    static func name(of menu: StandardMenu, appName: String) -> String {
        let service = LocalizationService.shared
        switch menu {
        case .app: return appName
        case .file: return service.string(for: LocalizationKey.Menu.file)
        case .edit: return service.string(for: LocalizationKey.Menu.edit)
        case .format: return service.string(for: LocalizationKey.Menu.format)
        case .view: return service.string(for: LocalizationKey.Menu.view)
        case .window: return service.string(for: LocalizationKey.Menu.window)
        case .help: return service.string(for: LocalizationKey.Menu.help)
        }
    }
}
