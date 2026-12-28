//  🖥️ TUI — A Terminal UI framework for Swift
//  CommandGroupPlacement.swift
//
//  The standard groups of the menu bar's standard menus, which a
//  `CommandGroup` adds to or replaces.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// MARK: - Command Group Placement

// Probe: `Tools/SwiftUIProbes/The menu bar (O13)/menus.swift`.
/// The standard groups of the standard menus, which a ``CommandGroup`` adds to
/// or replaces — mirrors SwiftUI's `CommandGroupPlacement`.
///
/// No menu shows a placement's name. Each belongs to one of the standard
/// menus, as on macOS: the app's menu, File, Edit, Format, View, Window and Help. A
/// menu shows its groups in the order below, each set off from the next by a
/// separator, and a standard menu with nothing in any of its groups is not
/// drawn.
///
/// What each group holds before an app changes it is TUI's: the commands a
/// terminal app has — About and Quit in the app's menu, Undo, Redo, Cut, Copy
/// and Paste in the Edit menu, each doing what its key does — and, in the View
/// menu, the accessibility and display preferences (``accessibility``). A
/// single-window `WindowGroup` scene has no documents, no windows to arrange
/// and no services menu, so the other groups start empty (a `DocumentGroup`
/// adds File commands to ``newItem`` and ``saveItem``, and multi-window scenes
/// add Close and window-list commands), and an app fills or replaces any group
/// with ``CommandGroup``.
/// `commandsRemoved()` takes TUI's away.
public struct CommandGroupPlacement: Hashable, Sendable {
    /// Which group: also the order of the groups across the menu bar.
    let group: Group

    /// The groups, in the order the menu bar shows them.
    enum Group: Int, CaseIterable, Comparable, Sendable {
        case appInfo, appSettings, systemServices, appVisibility, appTermination
        case newItem, saveItem, importExport, printItem
        case undoRedo, pasteboard, textEditing
        case textFormatting
        case toolbar, sidebar, accessibility
        /// View ▸ Redraw: TUI's, at the View menu's foot, with no placement
        /// of its own (``SceneOwnCommands``).
        case redraw
        case windowSize, windowArrangement, windowList, singleWindowList
        case help

        static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

        /// The standard menu the group is in.
        var menu: StandardMenu {
            switch self {
            case .appInfo, .appSettings, .systemServices, .appVisibility, .appTermination: .app
            case .newItem, .saveItem, .importExport, .printItem: .file
            case .undoRedo, .pasteboard, .textEditing: .edit
            case .textFormatting: .format
            case .toolbar, .sidebar, .accessibility, .redraw: .view
            case .windowSize, .windowArrangement, .windowList, .singleWindowList: .window
            case .help: .help
            }
        }
    }

    init(_ group: Group) {
        self.group = group
    }

    /// The group for commands that tell people about the app itself, such as
    /// its version or its licence.
    ///
    /// By default, this group includes "About" the app, an alert with the
    /// app's name and, where it is bundled with one, its version.
    public static let appInfo = Self(.appInfo)

    /// The group for commands that open the app's settings.
    ///
    /// By default, this group includes "Settings…" (⌘, unless the scene's
    /// `.keyboardShortcut` says otherwise), which presents the app's
    /// `Settings` scene, where the app declares one.
    public static let appSettings = Self(.appSettings)

    /// The group for commands that other apps offer this one, which macOS calls
    /// Services.
    ///
    /// Empty by default: a terminal app has no Services menu.
    public static let systemServices = Self(.systemServices)

    /// The group for commands that hide and show apps.
    ///
    /// Empty by default: hiding apps is the terminal's business.
    public static let appVisibility = Self(.appVisibility)

    /// The group for commands that quit the app.
    ///
    /// By default, this group includes "Quit" the app, which quits as the
    /// app's quit key does (Control-Q unless the scene moved it with
    /// `quitShortcut(_:)`) once the menu has closed — so it quits exactly when the key
    /// would, whatever has the focus.
    public static let appTermination = Self(.appTermination)

    /// The group for commands that make new documents or open existing ones.
    ///
    /// Empty by default.
    public static let newItem = Self(.newItem)

    /// The group for commands that save documents and close windows.
    ///
    /// By default, for an app that can have more than one window open, this
    /// group includes "Close" (⌘W), closing the window in front, and "Close
    /// All" (⌥⌘W), closing every window that may close but the one at the
    /// back. A focused text field keeps Ctrl-W, the stand-in for ⌘W, as its
    /// word rubout.
    public static let saveItem = Self(.saveItem)

    /// The group for commands that bring data in from, or send it out to,
    /// formats other than the app's own.
    ///
    /// Empty by default.
    public static let importExport = Self(.importExport)

    /// The group for commands that print what the app shows.
    ///
    /// Empty by default.
    public static let printItem = Self(.printItem)

    /// The group for commands that undo and redo changes.
    ///
    /// By default, this group includes Undo and Redo, on the app's
    /// `UndoManager`, titled with the step's action name, each disabled with
    /// no step to take, and showing the scene's undo and redo keys
    /// (`Scene.undoShortcuts(_:)`).
    public static let undoRedo = Self(.undoRedo)

    /// The group for commands that cut, copy and paste the focused view's
    /// selection.
    ///
    /// By default, this group includes Cut, Copy and Paste, which do to the
    /// focused view what ⌘X, ⌘C and ⌘V — through the scene's `commandKey` —
    /// do: a text field's own cut, copy and paste, a view's `onCopyCommand`.
    /// They run no other command your app has on those keys. If one of yours
    /// is the app's Copy, put it in the menu by replacing this group.
    public static let pasteboard = Self(.pasteboard)

    /// The group for commands that change selected text, or search for text.
    ///
    /// Empty by default; ``TextEditingCommands`` adds Find… and Find Next.
    public static let textEditing = Self(.textEditing)

    /// The group for commands that restyle selected text, such as making it
    /// bold.
    ///
    /// Empty by default.
    public static let textFormatting = Self(.textFormatting)

    /// The group for commands that work on the toolbar.
    ///
    /// By default, while the page shows a customisable toolbar
    /// (`toolbar(id:content:)`), this group includes "Customise Toolbar…",
    /// which opens its customisation panel — the keyboard's way to it, which
    /// macOS leaves to ``ToolbarCommands``. ``ToolbarCommands`` adds Hide
    /// Toolbar and its own Customise Toolbar…, which takes the place of this
    /// one.
    public static let toolbar = Self(.toolbar)

    /// The group for commands that show or hide the sidebar, or switch
    /// full-screen mode on or off.
    ///
    /// Empty by default; ``SidebarCommands`` adds Show Sidebar and
    /// ``InspectorCommands`` Show Inspector.
    public static let sidebar = Self(.sidebar)

    /// The group for commands that adapt how the app is drawn and worked to
    /// the person using it — TUI-specific, with no SwiftUI counterpart: a
    /// SwiftUI app takes these from the system's settings.
    ///
    /// By default, this group includes what the settings panel's View and
    /// Accessibility tabs offer, in their order: the Palette, Border Style and
    /// Control Style submenus (unless ``DisplayCommands`` offers them), then a
    /// check for each of Breathing Focus, Spell Out Keys, Focus Follows
    /// Pointer, Arrows Follow Layout, Differentiate Without Colour, Reduce
    /// Motion, Reduce Transparency and Increase Contrast, showing whether it
    /// is on. Choosing one turns it on or off for the rest of the run, over
    /// the system's setting, the user's `TUI_*` variable and the scene's own
    /// modifiers (`Scene.reduceMotion(_:)` and the like); nothing is saved.
    /// The View menu's last group but TUI's Redraw (F5), which has no
    /// placement of its own and follows it. `CommandGroup(replacing:
    /// .accessibility) {}` takes them away, as it does any group's.
    public static let accessibility = Self(.accessibility)

    /// The group for commands that resize the window.
    ///
    /// Empty by default: the terminal sizes its window.
    public static let windowSize = Self(.windowSize)

    /// The group for commands that lay out all of the app's windows at once.
    ///
    /// By default, for an app that can have more than one window open, this
    /// group includes "Close Window", which closes the window in front when
    /// another is open behind it; empty for an app of one window.
    public static let windowArrangement = Self(.windowArrangement)

    /// The group that lists the open windows, so one can be brought to the
    /// front.
    ///
    /// By default, for an app that can have more than one window open, this
    /// group lists the open windows, the one in front checked; choosing one
    /// brings it to the front. Empty for an app of one window.
    public static let windowList = Self(.windowList)

    /// The group that lists the single windows the app declares, so one can be
    /// opened or brought to the front.
    ///
    /// By default, for an app that can have more than one window open, this
    /// group lists its `Window` scenes; choosing one opens it, or brings its
    /// window to the front.
    public static let singleWindowList = Self(.singleWindowList)

    /// The group for commands that offer help and documentation.
    ///
    /// Empty by default.
    public static let help = Self(.help)
}

// MARK: - The Standard Menus

/// The menu bar's standard menus, in the order the bar shows them; the app's
/// own menus (``CommandMenu``) go between View and Window, as SwiftUI puts
/// them.
enum StandardMenu: Int, CaseIterable, Comparable, Sendable {
    case app, file, edit, format, view, window, help

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    /// The groups the menu holds, in order.
    var groups: [CommandGroupPlacement.Group] {
        CommandGroupPlacement.Group.allCases.filter { $0.menu == self }
    }
}
