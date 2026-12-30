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
/// (``titleTracking(_:state:context:)``). The open menu is a pop-up `Menu`'s:
/// the same rows, keys and highlight, hanging from its title over the whole
/// window. A keyboard-opened menu highlights its first enabled item, a
/// pointer-opened one nothing; Up on the first item goes back to the title,
/// the menu open with nothing highlighted, where Left and Right step along
/// the titles without entering the menus and Down enters again
/// (`MenuPopover.present`'s keys). The titles are not in the Tab ring: the bar is reached by its
/// keys and the pointer.
///
/// **Titles wider than the row.** The menus whose titles don't fit go in one
/// last menu, "More »", as its submenus (``MenuBarFit``,
/// ``overflowMenu(of:names:after:appName:)``): a menu of the bar's like the others,
/// which the arrows walk to. A hidden menu keeps its letter, which opens the
/// last menu with that submenu open.
///
/// **Shortcuts with every menu closed.** A command's keyboard shortcut works
/// whether its menu is open or not, as SwiftUI's do. A closed menu draws
/// nothing, so each frame the closed menus' items are rendered for their
/// registrations alone (`RenderContext.withRegistrationOnlyChannels()`), but
/// for those of TUI's own that bind no key (``CommandItems/onlyNameKeys``): into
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
        let titles = titleRow(menus, state: state, context: context)
        let sectionID = "menubar-\(context.identity.path)"
        // The open menu's items register as it draws: with the overflow menu
        // open, those of every menu in it.
        let drawn = state.openMenu.map { $0 == titles.overflowTitle ? $0..<menus.count : $0..<($0 + 1) }
        registerShortcuts(
            of: menus, named: titles.names, except: drawn ?? 0..<0,
            openSectionID: !isInert && state.openMenu != nil ? sectionID : nil,
            dismiss: { [weak state] in state?.close() }, context: context)
        var buffer = FrameBuffer(lines: [titles.line])
        guard !isInert else { return buffer }
        let titleIDs = attachTitleRegions(to: &buffer, titles, state: state, context: context)
        if let open = state.openMenu {
            present(
                titles.menus[open], at: open, over: &buffer, state: state,
                titles: titles, tracking: titleTracking(titleIDs, state: state, context: context),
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
        let column = max(0, titles.columns[index] - 1)
        state.controller.screenColumn = column
        func presentMenu(over target: inout FrameBuffer) {
            MenuPopover.present(
                items: _CommandMenuItems(groups: menu.groups), over: &target, controller: state.controller,
                sectionID: sectionID, itemsIndex: index,
                anchor: MenuAnchor(x: column, y: 1, controlHeight: 1),
                dismiss: { [weak state] in state?.close() }, passThrough: tracking, context: presenter)
        }
        if let registry = context.environment.keyboardShortcutRegistry {
            // The overflow menu's own rows bind nothing, and each submenu's
            // items are listed under its name.
            registry.registeringCommands {
                registry.namingCommandMenu(index == titles.overflowTitle ? nil : titles.names[index]) {
                    presentMenu(over: &buffer)
                }
            }
        } else {
            presentMenu(over: &buffer)
        }
        attachOpenMenuKeys(titles, state: state, sectionID: sectionID, context: context)
    }

    // MARK: The shortcuts

    /// Registers the key equivalents of `menus`' items but those `drawn` this
    /// frame, which register as they draw, each menu rendered at an identity of its
    /// own for its registrations alone, and listed under its title (`names`:
    /// ``KeyboardShortcutRegistry/currentCommandMenu``).
    ///
    /// The app's items are rendered in the frame, every one. Whether a key has
    /// a shortcut is asked before the next key comes (by the status bar, and to
    /// decide whether the terminal's driver keeps ⌃\), and an item of the
    /// app's own may keep state or start a task, which goes on while it's drawn.
    /// TUI's own items that only name a key do neither, and most of a menu bar
    /// is those: they are rendered when the list of shortcuts asks for the
    /// names, if it does (``KeyboardShortcutRegistry/leaveNamesOut(_:)``).
    private func registerShortcuts(
        of menus: [ResolvedCommandMenu], named names: [String], except drawn: Range<Int>,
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
            var leftOut: [LeftOut] = []
            registry.registeringCommands {
                defer { registry.currentCommandMenu = nil }
                for (index, menu) in menus.enumerated() where !drawn.contains(index) {
                    registry.currentCommandMenu = names[index]
                    let scope = unseen.withChildIdentity(erasedType: _CommandMenuItems.self, key: menu.key)
                    for items in menu.groups.joined() {
                        if registry.leavesNamesOut, items.onlyNameKeys {
                            leftOut.append(LeftOut(items: items, menuKey: menu.key, place: registry.placeForNames()))
                        } else {
                            _CommandMenuItems.register(items, in: scope)
                        }
                    }
                }
            }
            guard !leftOut.isEmpty else { return }
            registry.leaveNamesOut { [weak registry] in
                let context = unseen.outsideTheFrame()
                for left in leftOut {
                    let scope = context.withChildIdentity(erasedType: _CommandMenuItems.self, key: left.menuKey)
                    registry?.name(at: left.place) { _CommandMenuItems.register(left.items, in: scope) }
                }
            }
        }
    }

    /// Items a frame left out, since they only name keys, and where their names go.
    private struct LeftOut {
        let items: CommandItems
        /// The key of the menu they are in (``ResolvedCommandMenu/key``).
        let menuKey: String
        let place: KeyboardShortcutRegistry.Place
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

        /// The menu each title opens: the scene's, and, where the row has no
        /// room for them all, the overflow menu in place of those left out.
        let menus: [ResolvedCommandMenu]

        /// The mnemonic of each of the scene's menus, lowercased
        /// (``MenuBarMnemonics``), those with no title in the row included;
        /// none for the app's menu.
        let mnemonics: [Character?]

        /// The name of each of the scene's menus, likewise.
        let names: [String]

        /// The title the overflow menu is under, or `nil` where every menu has
        /// its own.
        let overflowTitle: Int?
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
    /// wider than the row, those that don't fit are left out, and the overflow
    /// menu's title comes last (``MenuBarFit``). In the bar mode, and
    /// while Option is held where the terminal reports it
    /// (``showsMnemonics(_:)``), each title's letter is underlined.
    ///
    /// Tells `state` which menus the row then has, before anything asks it
    /// which is open: the open menu is held by its key, so one put in before
    /// it or taken out leaves it open, and one that is gone closes, or that
    /// went into the overflow menu as the terminal narrowed.
    func titleRow(_ menus: [ResolvedCommandMenu], state: MenuBarState, context: RenderContext) -> TitleRow {
        let appName = context.environment.resolvedAboutPanel.name
        let lit = state.litKey
        var drawn = menus.enumerated().map { index, menu in
            let title = title(of: menu, appName: appName)
            let place = context.withChildIdentity(type: TitleLabel.self, index: index)
            // A closed menu's, which is nearly every one at nearly every walk, is its name
            // with a plain cell on each side: put on here, as a stack of three texts a title was
            // most of what drawing the bar's row cost.
            guard menu.key == lit || context.environment.drawsBackdrop else { return " " + self.line(title, at: place) + " " }
            return self.line(chunk(title, open: menu.key == lit, context), at: place)
        }
        let names = drawn.map { $0.stripped.trimmingCharacters(in: .whitespaces) }
        let plain: [String?] = zip(menus, names).map { menu, name in
            // The app's menu has no letter (``MenuBarMnemonics``).
            if case .standard(.app) = menu.title { return nil }
            return name
        }
        let kept = MenuBarMnemonics.kept(by: context.environment.focusManager?.currentFocused)
        let mnemonics = MenuBarMnemonics.assign(plain, keeping: kept)
        let widths = drawn.map(\.strippedLength)
        let fit = MenuBarFit(
            widths: widths,
            overflowWidths: { overflowLine($0, lit: false, context: context).strippedLength },
            width: context.availableWidth)
        var shown = Array(menus[..<fit.shown])
        if fit.overflow != nil {
            shown.append(
                overflowMenu(
                    of: Array(menus[fit.shown...]), names: Array(names[fit.shown...]), after: fit.shown,
                    appName: appName))
        }
        state.adopt(menuKeys: shown.map(\.key))
        if state.highlightedTitle != nil || showsMnemonics(context) {
            for (index, letter) in mnemonics[..<fit.shown].enumerated() {
                guard let letter, let title = plain[index], let parts = MenuBarMnemonics.split(title, at: letter)
                else { continue }
                let underlined = HStack(spacing: 0) {
                    Text(verbatim: parts.before)
                    Text(verbatim: parts.letter).underline()
                    Text(verbatim: parts.after)
                }
                drawn[index] = self.line(
                    chunk(underlined, open: menus[index].key == lit, context),
                    at: context.withChildIdentity(type: MnemonicTitleLabel.self, index: index))
            }
        }
        var line = drawn[..<fit.shown].joined()
        var cells = Array(widths[..<fit.shown])
        if let overflow = fit.overflow {
            // Drawn whole but in a row too narrow for its sign spelled in ASCII.
            let title = overflowLine(overflow, lit: lit == Self.overflowKey(after: fit.shown), context: context)
                .ansiAwarePrefixWithWidth(visibleCount: context.availableWidth - cells.reduce(0, +))
            line += title.prefix.leavesSGROpen ? title.prefix + ANSIRenderer.reset : title.prefix
            cells.append(title.visibleWidth)
        }
        let columns = cells.indices.map { cells[..<$0].reduce(0, +) }
        return TitleRow(
            line: line, columns: columns, widths: cells, menus: shown, mnemonics: mnemonics, names: names,
            overflowTitle: fit.overflow == nil ? nil : fit.shown)
    }

    /// `name` with a cell on each side, unless not `padded`, in reverse if its
    /// menu is `open`.
    @ViewBuilder
    func chunk(_ name: some View, open: Bool, padded: Bool = true, _ context: RenderContext) -> some View {
        let chunk = HStack(spacing: 0) {
            if padded { Text(" ") }
            name
            if padded { Text(" ") }
        }
        let palette = context.environment.palette
        if open {
            chunk.foregroundStyle(palette.appHeaderBackground).background(palette.foreground)
        } else if context.environment.drawsBackdrop {
            // Under a modal the bar takes no key and no click: drawn as a
            // disabled control is, in the faint ink on its own ground, rather
            // than looking ready to use (the owner, 2026-10-28).
            chunk.foregroundStyle(palette.disabled(palette.foreground, over: palette.appHeaderBackground))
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
    /// terminal would come back cut to an ellipsis and seem to fit
    /// (``MenuBarFit``).
    func line(_ view: some View, at context: RenderContext) -> String {
        var lineContext = context
        lineContext.availableWidth = max(context.availableWidth, Self.titleCanvasWidth)
        lineContext.hasExplicitWidth = false
        return TUIView.renderToBuffer(view, context: lineContext).lines.first ?? ""
    }

    /// `menu`'s title, the app's menu titled `appName`.
    func title(of menu: ResolvedCommandMenu, appName: String) -> Text {
        switch menu.title {
        case .standard(.app): Text(appName).bold()
        case .standard(let standard): Text(Self.name(of: standard, appName: appName))
        case .declared(let name): name
        // Titled by the room there is for it (``overflowLine(_:lit:context:)``).
        case .overflow: Text(verbatim: "»")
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
