//  🖥️ TUI — A Terminal UI framework for Swift
//  SceneOwnCommands.swift
//
//  What the standard groups hold before an app changes them: the commands a
//  terminal app has.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIApp
import TUIFoundation

// Probes: `Tools/SwiftUIProbes/The menu bar (O13)/menus.swift` (the scene's
// own commands) and `Tools/SwiftUIProbes/The menu bar (O13)/toolbarId.out`
// (Customize Toolbar… only with `ToolbarCommands`). Redraw: the owner's O-15
// (a), 2026-11-21. Customize Toolbar… in the menu bar: owner ruling
// CUSTOMIZE-CHORD, 2026-10-29 (no chord of its own).
/// The scene's own commands — what TUI puts in the standard groups before
/// an app's ``CommandGroup`` adds to or replaces them, as a `WindowGroup`'s own
/// are on macOS (measured on macOS 15.8:
/// the app's menu holds About and Quit, the Edit menu Undo, Redo, Cut, Copy and
/// Paste). `commandsRemoved()` takes them away, as there. The View menu's
/// settings are TUI's own: a SwiftUI app takes such settings from the system's.
/// They are the settings panel's, item for item, so an app with a menu bar and no panel
/// key, or a panel and no menu bar, offers all of them either way.
///
/// Each does what a key does — the menu bar is a way to them, never the only
/// one — and shows that key, without binding it again
/// (`View.keyboardShortcutHint(_:)`):
///
/// | Group | Item | What choosing it does | Key shown |
/// |---|---|---|---|
/// | `appInfo` | About *app* | an alert naming the app, with its version, credits and copyright where the scene states them (`Scene.aboutPanel`) or its Info.plist has them | — |
/// | `appSettings` | Settings… | presents the settings panel (`openSettings`): the `Settings` scene's tabs, then TUI's own; in every app whose panel has a tab | the scene's key: ⌘, unless the `Settings` scene's `.keyboardShortcut` says otherwise |
/// | `appTermination` | Quit *app* | quits as the quit key does, after the menu closes | `Scene.quitShortcut(_:)` |
/// | `undoRedo` | Undo, Redo | the app's `UndoManager`; disabled with nothing to undo or redo | the scene's undo and redo keys |
/// | `pasteboard` | Cut, Copy, Paste | what ⌘X, ⌘C and ⌘V do in the focused view, after the menu closes, and nothing else those keys may do | the same, through `commandKey`, unless an app shortcut has it |
/// | `help` | Keyboard Shortcuts; Show Tooltips; Show All Tooltips | the list of the keys in force, unless the scene turned it off (`Scene.keyboardShortcutOverlayDisabled`); whether tooltips show at all; every tooltip on the screen at once (`TooltipState`); the last two only once the app has shown a view with help, and each disabled where no view on the screen has any | F1, unless an app shortcut has it; —; ⌥ and the help key (⌥?), and Shift-F1, the chain's last resort, where Option does not arrive |
/// | `accessibility` | Palette ▸, Border Style ▸, Control Style ▸; Tooltips ▸, Terminal ▸, Text Cursor ▸, Focus and Keys ▸, Pointer ▸, Scrolling ▸; Differentiate Without Color; Reduce Motion; Reduce Transparency; Increase Contrast; Terminal Cursor Follows Focus ▸ | the first three submenus choose as the settings panel's View tab does (`DisplayChoices`), left out where the commands offer them (`DisplayCommands`); each other item turns its setting on or off, or chooses its value, for the rest of the run, over the system's setting, the `TUI_*` variable and the scene's modifiers (`ViewPreferenceOverrides`), checked while it is on; saved for the program's next runs. The settings panel's own, less what the app excludes (`Scene.builtInSettings(excluding:)`) | — |
/// | (its own, after `accessibility`) | Redraw | the whole screen written again by the frame after the menu closes, for a screen something else wrote over (`ScreenRedraw`) | F5, unless an app shortcut has it |
/// | `toolbar` | Customize Toolbar… | opens the customisation panel of the page's customisable toolbar (`toolbar(id:content:)`), as its right-click does; only while the page shows one, and not where the commands offer it themselves (`ToolbarCommands`) | — |
/// | `saveItem` | Close; Close All | closes the window in front; every window that may close but the one at the back; each disabled where it would close nothing (the Window menu's rule) | ⌘W; ⌥⌘W — a focused text field keeps Ctrl-W, its word rubout |
/// | `windowArrangement` | Close Window | closes the window in front; disabled where the person may not: the last, one whose content disabled its dismissal, one showing a sheet | Escape |
/// | `windowList` | each open window, the one in front checked | brings it to the front | — |
/// | `singleWindowList` | each `Window` scene | opens it, or brings its window to the front | its `.keyboardShortcut`, if it states one |
///
/// Customize Toolbar… is TUI's: macOS's View menu offers it only with
/// `ToolbarCommands` (measured on macOS 15.8), leaving the
/// toolbar's context menu as the way there. Here the keyboard reaches that
/// menu only while one of the bar's items has the focus (Shift+F10), so the
/// menu bar is the keyboard's way to the panel wherever a page shows a
/// customisable toolbar. The panel has no key of its own.
///
/// The Window menu's three groups are filled only for an app that can have
/// more than one window open — more than one window scene, or a window group
/// `openWindow` or a key opens more windows of: one with a single window has
/// nothing to list.
/// The scenes' keys — Settings…'s ⌘, and any a scene's `.keyboardShortcut`
/// states — are bound by the scene presenter, menu bar or none, through
/// `commandKey`.
///
/// The keys pressed "after the menu closes" go once the frame that closed it
/// has given the page its focus back (``KeysAfterFrame``): a menu holds the
/// focus and the keyboard while it is open, and these act on the focused view.
/// Quit presses no key — through the whole chain, the quit key reached the
/// focused view first, and a focused text field typed it — but asks for the
/// quit the key asks for: through the status bar, where it may be confirmed
/// first or not allowed at all, as with the key.
@MainActor
struct SceneOwnCommands {
    /// Shows the About alert.
    let showAbout: () -> Void

    /// Whether the scene's commands offer Customize Toolbar… themselves
    /// (``ToolbarCommands``), so the toolbar group has none of its own.
    let commandsOfferCustomizeToolbar: Bool

    /// Whether the scene's commands offer Palette, Border Style and Control
    /// Style themselves (``DisplayCommands``), so the View menu's own are
    /// left out.
    let commandsOfferDisplayChoices: Bool

    /// What `group` holds before an edit, where the bar renders in `context`;
    /// `nil` for a group TUI leaves empty.
    func items(for group: CommandGroupPlacement.Group, context: RenderContext) -> CommandItems? {
        let environment = context.environment
        let keys = environment.keysAfterFrame
        let service = LocalizationService.shared
        switch group {
        case .appInfo:
            return Self.items("about") { Button(environment.resolvedAboutPanel.aboutTitle) { showAbout() } }
        case .appSettings:
            return settingsItems(environment)
        case .windowArrangement, .windowList, .singleWindowList:
            return environment.scenePresenter.flatMap {
                windowItems(group, presenter: $0, appName: environment.resolvedAboutPanel.name, environment: environment)
            }
        case .saveItem:
            return environment.scenePresenter.flatMap(closeItems)
        case .appTermination:
            let quit = environment.statusBar?.quitShortcut ?? .ctrlQ
            let title = LocalizedStringKey.substituting(
                [environment.resolvedAboutPanel.name], into: service.string(for: LocalizationKey.Menu.quitApp))
            return Self.items("quit") {
                Button(title) { keys?.quit() }
                    .keyboardShortcutHint(quit.keyboardShortcut)
            }
        case .undoRedo:
            return undoItems(environment)
        case .help:
            return helpItems(environment)
        case .toolbar:
            return customizeToolbarItems(environment)
        case .accessibility:
            return preferenceItems(environment)
        case .redraw:
            return redrawItems(environment)
        case .pasteboard:
            return Self.items("pasteboard") {
                editing("x", title: service.string(for: LocalizationKey.Menu.cut), environment)
                editing("c", title: service.string(for: LocalizationKey.Button.copy), environment)
                editing("v", title: service.string(for: LocalizationKey.Button.paste), environment)
            }
        default:
            return nil
        }
    }

    /// Settings…, presenting the settings panel, showing its key: SwiftUI's
    /// automatic item, which every app has here, its panel having TUI's tabs
    /// with or without a `Settings` scene; none where the app hid them all.
    private func settingsItems(_ environment: EnvironmentValues) -> CommandItems? {
        let openSettings = environment.openSettings
        guard openSettings.isAvailable else { return nil }
        let title = LocalizationService.shared.string(for: LocalizationKey.Menu.settings)
        // The `Settings` scene's key — ⌘, unless its `.keyboardShortcut` says
        // otherwise — which the presenter binds, menu bar or none; or, where
        // the terminal cannot send it (⌃, without the kitty keyboard
        // protocol), the panel's key, F2, which it can.
        let shortcut = environment.scenePresenter?.settingsMenuShortcut(in: environment)
        return Self.items("settings") {
            Button(title) { openSettings() }
                .keyboardShortcutHint(shortcut)
        }
    }

    /// View ▸ Customize Toolbar…, while the page shows a customisable toolbar
    /// and the commands do not offer it themselves: ``ToolbarCommands``' item.
    private func customizeToolbarItems(_ environment: EnvironmentValues) -> CommandItems? {
        guard !commandsOfferCustomizeToolbar, let chrome = environment.windowChrome,
            !chrome.customizableToolbars.isEmpty
        else { return nil }
        return Self.items("customize-toolbar") { CustomizeToolbarCommand.item(chrome) }
    }

    // The owner (2026-11-08): "a way to enable or disable them … in the View
    // menu … by default"; and (2026-11-10) "Full redundancy" with the settings
    // panel.
    /// View ▸ TUI's own settings: the palette, the border style and the
    /// control style (``DisplayChoices``), unless the commands offer them
    /// themselves (``DisplayCommands``); then a submenu for each group of the
    /// rest (``SettingsSection/submenus``); then the accessibility settings,
    /// in the menu itself, where someone who needs one finds it. Each shows
    /// what is in force, and a choice holds for the rest of the run, whatever
    /// layer decided it before, and is saved for the program
    /// (``ViewPreferenceOverrides``). The settings panel's own, from the same
    /// model, less the ones the app excludes. None outside a running app,
    /// which has no choices to hold.
    private func preferenceItems(_ environment: EnvironmentValues) -> CommandItems? {
        guard let overrides = environment.viewPreferenceOverrides else { return nil }
        let displayOptions = commandsOfferDisplayChoices
            ? [] : DisplayOption.allCases.filter { !overrides.excluded.contains(.display($0)) }
        // Read here, where the environment is the frame's: a submenu's items
        // are made as it opens.
        let controls = { (settings: [UserSetting]) in
            ForEach(overrides.offered(settings), id: \.self) { setting in
                SettingControl(setting: setting, value: setting.value(in: environment)) {
                    environment.chooseSetting(setting, $0)
                }
            }
        }
        let submenus = SettingsSection.submenus.compactMap { submenu in
            submenu.keeping { !overrides.offered($0.settings).isEmpty }
        }
        let choices = displayOptions.isEmpty ? nil : DisplayChoices(environment: environment)
        return Self.items("view-preferences", hasHelp: choices?.saysWhyInHelp == true) {
            if let choices {
                Section { ForEach(displayOptions, id: \.self) { choices.menuPicker($0) } }
            }
            Section {
                ForEach(submenus, id: \.title) { submenu in
                    // What a `Menu` written in a menu draws, without linking
                    // the module it is in.
                    _MenuSubmenuRow(
                        label: Text(verbatim: LocalizationService.shared.string(for: submenu.title)),
                        items: ForEach(submenu.sections, id: \.self) { section in
                            Section { controls(section.settings) }
                        })
                }
            }
            Section { controls(SettingsSection.accessibility.settings) }
        }
    }

    // The owner's O-15 (a), 2026-11-21.
    /// View ▸ Redraw: the whole screen written again by the frame after the
    /// menu closes, as F5 does (`ScreenRedraw`). Showing F5, unless an app shortcut has it: the key is then
    /// the app's, and the item still redraws. None outside a running app.
    private func redrawItems(_ environment: EnvironmentValues) -> CommandItems? {
        guard let keys = environment.keysAfterFrame else { return nil }
        // Asked of the last frame, as F1 is below: these items are made before
        // the app's register their keys.
        let appHasKey = environment.keyboardShortcutRegistry?.appHeldLastFrame(KeyEvent(key: ScreenRedraw.key)) ?? false
        return Self.items("redraw") {
            Button(LocalizationService.shared.string(for: LocalizationKey.Menu.redraw)) { keys.redraw() }
                .keyboardShortcutHint(appHasKey ? nil : ScreenRedraw.shortcut)
            if keys.keepsOutput {
                Button(LocalizationService.shared.string(for: LocalizationKey.Menu.output)) { keys.showOutput() }
            }
        }
    }

    // The owner, 2026-10-29, replacing O9.
    /// File ▸ Close and Close All, for an app that can open more than one
    /// window: the window in front, and every window that may close but the
    /// one at the back, on ⌘W and ⌥⌘W, which the presenter binds. They come
    /// before a focused text field's Ctrl-W, the word rubout, as every Command
    /// chord does.
    private func closeItems(_ presenter: ScenePresenter) -> CommandItems? {
        guard presenter.opensSeveralWindows else { return nil }
        let service = LocalizationService.shared
        return Self.items("close") {
            Button(service.string(for: LocalizationKey.Menu.close)) { presenter.closeFrontWindow() }
                .keyboardShortcutHint(ScenePresenter.closeShortcut)
                .disabled(!presenter.canCloseFrontWindow)
            Button(service.string(for: LocalizationKey.Menu.closeAll)) { presenter.closeAllWindows() }
                .keyboardShortcutHint(ScenePresenter.closeAllShortcut)
                .disabled(presenter.windowsCloseAllCloses.isEmpty)
        }
    }

    /// The Window menu's groups: Close Window, the open windows and the
    /// `Window` scenes — for an app that can open more than one window. A
    /// scene's item names its key, or its fallback where the terminal cannot
    /// send that (``ScenePresenter/namedShortcut(_:fallback:in:)``), as read
    /// in `environment`.
    private func windowItems(
        _ group: CommandGroupPlacement.Group, presenter: ScenePresenter, appName: String,
        environment: EnvironmentValues
    ) -> CommandItems? {
        guard presenter.opensSeveralWindows else { return nil }
        switch group {
        case .windowArrangement:
            let title = LocalizationService.shared.string(for: LocalizationKey.Menu.closeWindow)
            return Self.items("close-window") {
                Button(title) { presenter.closeFrontWindow() }
                    .keyboardShortcutHint(KeyboardShortcut(.escape, modifiers: []))
                    .disabled(!presenter.canCloseFrontWindow)
            }
        case .windowList:
            let windows = presenter.listedWindows
            guard !windows.isEmpty else { return nil }
            return Self.items("window-list") {
                ForEach(windows, id: \.serial) { window in
                    Toggle(
                        window.title ?? appName,
                        isOn: Binding(
                            get: { window.isFront },
                            set: { if $0 { presenter.showWindow(window.serial) } }))
                }
            }
        case .singleWindowList:
            let scenes = presenter.listedScenes
            guard !scenes.isEmpty else { return nil }
            return Self.items("single-window-list") {
                ForEach(scenes, id: \.id) { scene in
                    Button(scene.title ?? scene.id) { presenter.openScene(scene.id) }
                        .keyboardShortcutHint(
                            ScenePresenter.namedShortcut(scene.shortcut, fallback: scene.fallback, in: environment))
                }
            }
        default:
            return nil
        }
    }

    /// Undo and Redo: the app's undo manager's, each disabled with no step to
    /// take, titled with the step's action name as macOS titles them.
    private func undoItems(_ environment: EnvironmentValues) -> CommandItems? {
        guard let undoManager = environment.undoManager else { return nil }
        let keys = environment.statusBar?.undoKeys
        // The key named follows the focus, as the status bar's does: a text
        // field's own ⌃Y yanks (FB9-REDO).
        let focus = environment.focusManager?.currentFocused as? any TextInputFocusHandler
        // TUI's titles rather than `undoMenuItemTitle`, on macOS too: these are
        // in the scene's language, which Foundation's `UndoManager` does not
        // know. Joined with the step's name as Foundation joins it.
        let service = LocalizationService.shared
        let undo = service.undoMenuTitle(forUndoActionName: undoManager.undoActionName)
        let redo = service.redoMenuTitle(forUndoActionName: undoManager.redoActionName)
        return Self.items("undo") {
            Button(undo) { _ = UndoCommand.undo.perform(on: undoManager) }
                .keyboardShortcutHint(keys?.shortcut(for: .undo, sparing: focus))
                .disabled(!undoManager.canUndo)
            Button(redo) { _ = UndoCommand.redo.perform(on: undoManager) }
                .keyboardShortcutHint(keys?.shortcut(for: .redo, sparing: focus))
                .disabled(!undoManager.canRedo)
        }
    }

    /// Help ▸ Show Tooltips, a check: whether tooltips show at all; and Show
    /// All Tooltips (Hide All Tooltips while they show), every tooltip on the
    /// screen at once, showing the help key with Option, which does the same
    /// (`TooltipState.menuTrigger`). Each disabled while no view on the screen
    /// has help — Show All, too, while tooltips are off — except to take back
    /// what it chose: tooltips off, or all of them showing. Neither is there in
    /// an app that has shown no view with help (``TooltipState/offersMenuItems``),
    /// where nothing would ever enable them. None outside a
    /// running app, which has no tooltips. Before them, Keyboard Shortcuts, for
    /// a host or an app where F1 doesn't reach the list, which waits for the
    /// frame with the menu closed so as to list the page's keys.
    private func helpItems(_ environment: EnvironmentValues) -> CommandItems? {
        guard let tooltips = environment.tooltipState else { return nil }
        let service = LocalizationService.shared
        let keys = environment.keysAfterFrame
        let showsList = !environment.keyboardShortcutOverlayDisabled && keys != nil
        let f1 = KeyboardShortcut(KeyEquivalent("\u{F704}"), modifiers: [])
        let f1IsTheApps = environment.keyboardShortcutRegistry?.appHeldLastFrame(KeyEvent(key: .f1)) ?? false
        let offersTooltips = tooltips.offersMenuItems
        // No row at all: no group, and so no Help menu with nothing in it.
        guard showsList || offersTooltips else { return nil }
        let hasHelp = tooltips.hasHelpOnScreen
        let showsAll = tooltips.showsAllTooltips
        // Off, too, where the settings say never: turning it on then changes
        // the setting, or it would show nothing.
        let trigger = UserSetting.value(.tooltipTrigger)
        let isOff = !tooltips.showsTooltips || environment.viewPreferenceOverrides?.saved(trigger) == "never"
        let shows = Binding(
            get: { !isOff },
            set: { isOn in
                if isOn, environment.viewPreferenceOverrides?.saved(trigger) == "never" {
                    environment.chooseSetting(trigger, "automatic")
                }
                tooltips.showsTooltips = isOn
            })
        var showAllKey: KeyboardShortcut?
        if case .character(let character) = tooltips.helpKey {
            showAllKey = KeyboardShortcut(KeyEquivalent(character), modifiers: .option)
        }
        return Self.items("help") {
            if showsList {
                Button(service.string(for: LocalizationKey.Menu.keyboardShortcuts)) {
                    keys?.showKeyboardShortcutOverlay()
                }
                .keyboardShortcutHint(f1IsTheApps ? nil : f1)
            }
            if offersTooltips {
                Toggle(service.string(for: LocalizationKey.Menu.showTooltips), isOn: shows)
                    .disabled(!hasHelp && !isOff)
                Button(service.string(for: showsAll ? LocalizationKey.Menu.hideAllTooltips : .showAllTooltips)) {
                    tooltips.toggleShowsAllTooltips()
                }
                .keyboardShortcutHint(showAllKey)
                .disabled(!showsAll && (isOff || !hasHelp))
            }
        }
    }

    /// An item that does what ⌘ and `character` — through the scene's
    /// `commandKey` — ask of the focused view, once the menu has closed. It
    /// shows that key, unless an app shortcut has it: the key is then the
    /// app's, and the item still cuts, copies or pastes.
    private func editing(_ character: Character, title: String, _ environment: EnvironmentValues) -> some View {
        let shortcut = KeyboardShortcut(KeyEquivalent(character), modifiers: .command)
        let event = shortcut.keyEvent(commandKey: environment.commandKey)
        let keys = environment.keysAfterFrame
        // Asked of the last frame, as F1 is.
        let appHasKey = event.map { environment.keyboardShortcutRegistry?.appHeldLastFrame($0) ?? false } ?? false
        return Button(title) { event.map { keys?.edit($0) } }
            .keyboardShortcutHint(appHasKey ? nil : shortcut)
            .disabled(event == nil)
    }

    /// `content`, which makes a row at least, as a group's own items, keyed
    /// apart from every declaration's.
    ///
    /// They only name keys: a key TUI's own item shows is bound elsewhere.
    /// `hasHelp` says that one may have a `help` too, which is counted as it
    /// is drawn (``CommandItems/onlyNameKeys``).
    private static func items<Content: View>(
        _ key: String, hasHelp: Bool = false, @ViewBuilder _ content: () -> Content
    ) -> CommandItems {
        let content = content()
        return CommandItems(
            view: AnyView(content), children: { resolveChildViews(from: content, context: $0) }, key: "scene-" + key,
            areOwn: true, onlyNameKeys: !hasHelp)
    }
}
