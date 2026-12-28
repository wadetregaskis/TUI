//  🖥️ TUI — A Terminal UI framework for Swift
//  LocalizationKeys.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Localization Keys

/// Type-safe localisation keys for all framework strings.
///
/// Provides compile-time safety and IDE autocomplete for all localised strings
/// in the framework. Keys are organised by category matching the JSON structure.
///
/// # Example
///
/// ```swift
/// Text(localized: LocalizationKey.Button.ok)
/// Text(localized: LocalizationKey.Error.notFound)
/// ```
///
/// Pass the key itself, not its `rawValue`: the typed overloads read it as one
/// of TUI's own words, which an app's `Localizable.strings` does not
/// change, while a `String` is read as the app's own key — so
/// `Text(localized: LocalizationKey.Button.ok.rawValue)` shows an app's
/// `"button.ok"` from `Localizable.strings` where TUI's OK is meant (see
/// ``LocalizationService``).
public enum LocalizationKey {
    /// Button labels and actions
    public enum Button: String {
        case ok = "button.ok"
        case cancel = "button.cancel"
        case yes = "button.yes"
        case no = "button.no"
        case save = "button.save"
        case delete = "button.delete"
        case close = "button.close"
        case apply = "button.apply"
        case reset = "button.reset"
        case submit = "button.submit"
        case search = "button.search"
        case clear = "button.clear"
        case add = "button.add"
        case remove = "button.remove"
        case edit = "button.edit"
        case done = "button.done"
        case next = "button.next"
        case previous = "button.previous"
        case back = "button.back"
        case forward = "button.forward"
        case refresh = "button.refresh"
        case rename = "button.rename"
        case paste = "button.paste"
        /// The screen selection's context-menu item.
        case copy = "button.copy"
        case replace = "button.replace"
        case create = "button.create"
        case replaceAll = "button.replaceAll"
    }

    /// Label and field names
    /// `CaseIterable` for the same reason as ``StatusBar``: so the consistency
    /// tests enumerate the group rather than restating it.
    public enum Label: String, CaseIterable {
        case search = "label.search"
        case name = "label.name"
        case description = "label.description"
        case value = "label.value"
        case status = "label.status"
        case error = "label.error"
        case warning = "label.warning"
        case info = "label.info"
        case success = "label.success"
        case loading = "label.loading"
        case empty = "label.empty"
        case none = "label.none"
        case page = "label.page"
        case item = "label.item"
        case items = "label.items"
        case total = "label.total"
        case from = "label.from"
        case to = "label.to"
        case gradient = "label.gradient"
        /// What an empty `List` or `Table` shows by default.
        case noItems = "label.noItems"
        /// `ToneCurveEditorPanel`'s readout caption.
        case position = "label.position"
        // `ColorPickerPanel`'s nine semantic roles; the other four are above.
        case foreground = "label.foreground"
        case secondary = "label.secondary"
        case accent = "label.accent"
        case border = "label.border"
        case background = "label.background"

        // `ContentUnavailableView.search`'s prose. Framework text, so it is
        // keyed here rather than written as a `Text` literal: a literal IS
        // looked up, but under the key "No Results", which is prose and so can
        // collide with an app's own — the reason every framework key is
        // dot-separated.
        case noResults = "label.noResults"
        /// Carries the query as `%@`, so a translation can move it.
        case noResultsFor = "label.noResultsFor"
        // Decisions DRAG-SELECTION.
        /// A selection's drag preview, under the grabbed row: how many more rows
        /// it carries, as `%@`.
        case dragMore = "label.dragMore"
        case noResultsHint = "label.noResultsHint"
        /// The default title of `dialogSuppressionToggle(isSuppressed:)`.
        case suppressDialog = "label.suppressDialog"
        case find = "label.find"
        case replaceWith = "label.replaceWith"
        /// The find bar's options: whether case matters, and where a match stands.
        case ignoreCase = "label.ignoreCase"
        case findContains = "label.findContains"
        case findStartsWith = "label.findStartsWith"
        case findFullWord = "label.findFullWord"
        case findEndsWith = "label.findEndsWith"
        /// A table's column menu: the item that hides the column it was opened
        /// on, its title as `%@`.
        case hideColumn = "label.hideColumn"
        /// A table's menus: the submenu that copies rows in a form of the
        /// reader's choosing, and its items.
        case copyAs = "label.copyAs"
        case copyAsPlainText = "label.copyAsPlainText"
        case copyAsTabSeparated = "label.copyAsTabSeparated"
        case copyAsCSV = "label.copyAsCSV"
        case copyAsMarkdown = "label.copyAsMarkdown"
        /// A toolbar's sidebar button, while the sidebar is hidden: its help.
        case showSidebar = "label.showSidebar"
        /// A toolbar's sidebar button, while the sidebar shows: its help.
        case hideSidebar = "label.hideSidebar"
        /// A toolbar's inspector button, while the inspector is hidden: its help.
        case showInspector = "label.showInspector"
        /// A toolbar's inspector button, while the inspector shows: its help.
        case hideInspector = "label.hideInspector"
        /// The menu bar's View ▸ Show Toolbar, while the top bar is hidden.
        case showToolbar = "label.showToolbar"
        /// The menu bar's View ▸ Hide Toolbar.
        case hideToolbar = "label.hideToolbar"
        /// A toolbar's content-column button, while a three-column split
        /// view's content column is hidden: its help.
        case showContentColumn = "label.showContentColumn"
        /// A toolbar's content-column button, while the content column shows:
        /// its help.
        case hideContentColumn = "label.hideContentColumn"
        /// A toolbar's panel button a label named, while the panel is hidden:
        /// its help, the name as `%@`.
        case showNamedPanel = "label.showNamedPanel"
        /// A toolbar's panel button a label named, while the panel shows: its
        /// help, the name as `%@`.
        case hideNamedPanel = "label.hideNamedPanel"
        /// A toolbar's context menu, and the menu bar's View menu: the item
        /// that opens the customisation panel.
        case customizeToolbar = "label.customizeToolbar"
        /// The toolbar customisation panel: the title of the label style
        /// choice, as macOS's "Show:".
        case toolbarShow = "label.toolbarShow"
        /// The toolbar customisation panel: `ToolbarLabelStyle.titleAndIcon`.
        case iconAndText = "label.iconAndText"
        /// The toolbar customisation panel: `ToolbarLabelStyle.iconOnly`.
        case iconOnly = "label.iconOnly"
        /// The toolbar customisation panel: `ToolbarLabelStyle.titleOnly`.
        case textOnly = "label.textOnly"
    }

    /// Border appearance names, as shown in a settings screen.
    ///
    /// ``Appearance/name`` is the identifier capitalised, which is right for a
    /// `Cyclable`'s identity and wrong for a label — see
    /// ``Appearance/localizedName``.
    public enum Appearance: String {
        case rounded = "appearance.rounded"
        case line = "appearance.line"
        case doubleLine = "appearance.doubleLine"
        case heavy = "appearance.heavy"
        case braille = "appearance.braille"
        case braille2 = "appearance.braille2"
        case block = "appearance.block"
        case blank = "appearance.blank"
    }

    /// Control style names (``ControlStyle/name``), as the menu bar's View ▸
    /// Control Style ▸ shows them. Internal to the package, as the file
    /// panel's words are: the names are read through `ControlStyle.name`.
    package enum ControlStyle: String, CaseIterable {
        case automatic = "controlStyle.automatic"
        case block = "controlStyle.block"
        case lines = "controlStyle.lines"
        case braille = "controlStyle.braille"
        case braille2 = "controlStyle.braille2"
        case braille3 = "controlStyle.braille3"
        case braille4 = "controlStyle.braille4"
        case blank = "controlStyle.blank"
    }

    /// Error messages
    public enum Error: String {
        case invalidInput = "error.invalid_input"
        case requiredField = "error.required_field"
        case notFound = "error.not_found"
        case accessDenied = "error.access_denied"
        case networkError = "error.network_error"
        case unknown = "error.unknown"
        case invalidFormat = "error.invalid_format"
        case operationFailed = "error.operation_failed"
        case timeout = "error.timeout"
        case fileNotFound = "error.file_not_found"
        case permissionDenied = "error.permission_denied"
    }

    /// Placeholder text for input fields
    public enum Placeholder: String {
        case search = "placeholder.search"
        case enterText = "placeholder.enter_text"
        case enterValue = "placeholder.enter_value"
        case selectOption = "placeholder.select_option"
        case enterName = "placeholder.enter_name"
        case chooseFile = "placeholder.choose_file"
    }

    /// The words of the open and save panels TUIFilePanels draws for
    /// `fileImporter`, `fileExporter` and `fileMover`. Internal to the package:
    /// they are the panel's own words, not an app's to reuse.
    package enum FilePanel: String, CaseIterable {
        /// An open panel's title and confirmation button.
        case open = "filePanel.open"
        /// The toggle that lists the files a folder hides.
        case showHiddenFiles = "filePanel.showHiddenFiles"
        /// The button, and the sheet's title, that make a folder in the folder shown.
        case newFolder = "filePanel.newFolder"
        /// The New Folder sheet's label, over the name field.
        case newFolderName = "filePanel.newFolderName"
        /// The name the New Folder sheet offers.
        case untitledFolder = "filePanel.untitledFolder"
        /// What the sheet says when a folder cannot be made for a reason of the
        /// system's, which follows it, the folder's name as `%@`.
        case newFolderFailed = "filePanel.newFolderFailed"
        /// What the sheet says when the folder holds that name already, as `%@`.
        case newFolderNameTaken = "filePanel.newFolderNameTaken"
        /// What the sheet says when the user may not make a folder here.
        case newFolderNoPermission = "filePanel.newFolderNoPermission"
        /// What the sheet says of a name that cannot be used, as `%@`.
        case newFolderBadName = "filePanel.newFolderBadName"
        /// The status bar's word for the key that makes a folder.
        case statusNewFolder = "filePanel.status.newFolder"
        /// The path bar's button to the folder above.
        case enclosingFolder = "filePanel.enclosingFolder"
        /// The Size column's title.
        case columnSize = "filePanel.column.size"
        /// The Date Modified column's title.
        case columnDateModified = "filePanel.column.dateModified"
        /// The Kind column's title.
        case columnKind = "filePanel.column.kind"
        /// A folder's kind, where the system gives none.
        case kindFolder = "filePanel.kind.folder"
        /// A file's kind, where neither the system nor the type gives one.
        case kindDocument = "filePanel.kind.document"
        /// Said while a folder is being read.
        case loading = "filePanel.loading"
        /// Said for a folder with nothing to list.
        case emptyFolder = "filePanel.emptyFolder"
        /// Said for a folder that cannot be read, its name as `%@`.
        case unreadableFolder = "filePanel.unreadableFolder"
        /// The status bar's word for the key to the folder above.
        case statusEnclosingFolder = "filePanel.status.enclosingFolder"
        /// The status bar's word for the key to the home folder.
        case statusHome = "filePanel.status.home"
        /// A mover's title and confirmation button.
        case move = "filePanel.move"
        /// The name field's label, where `fileExporterFilenameLabel(_:)` gives none.
        case saveAs = "filePanel.saveAs"
        /// The name a save panel offers where neither the caller nor the item gives one.
        case untitled = "filePanel.untitled"
        /// The replace alert's title, the item's name as `%@`.
        case replaceTitle = "filePanel.replaceTitle"
        /// The replace alert's message, the folder's name as `%@`.
        case replaceMessage = "filePanel.replaceMessage"
        /// The go-to field's label, and its placeholder.
        case goTo = "filePanel.goTo"
        /// The status bar's word for the key that opens the go-to field.
        case statusGoTo = "filePanel.status.goTo"
        /// An open panel's type pop-up's label.
        case typeShow = "filePanel.type.show"
        /// A save panel's type pop-up's label.
        case typeFormat = "filePanel.type.format"
        /// The type pop-up's choice of every type the caller allows.
        case typeSupported = "filePanel.type.supported"
        /// The type pop-up's choice of every file, whatever its type.
        case typeAllFiles = "filePanel.type.allFiles"
        /// The view switcher's list view.
        case viewList = "filePanel.view.list"
        /// The view switcher's column view.
        case viewColumns = "filePanel.view.columns"
        /// The notice a panel shows when it browses another machine than the
        /// user's, that machine's name as `%@`.
        case remoteNotice = "filePanel.remoteNotice"
        /// The button that opens the preview when it is hidden.
        case showPreview = "filePanel.showPreview"
        /// The button that closes the preview when it is shown.
        case hidePreview = "filePanel.hidePreview"
        /// The list view's preview pane while no one item is selected.
        case noSelection = "filePanel.noSelection"
        /// The status bar's word for the chord that opens and closes the preview.
        case statusPreview = "filePanel.status.preview"
        /// The status bar's word for the chords that choose the view.
        case statusView = "filePanel.status.view"
        /// Shown below a truncated text preview, with the remaining byte count as `%@`.
        case previewMore = "filePanel.previewMore"
    }

    /// Menu items and sections
    public enum Menu: String, CaseIterable {
        case file = "menu.file"
        case edit = "menu.edit"
        case view = "menu.view"
        case help = "menu.help"
        /// The menu bar's Format menu (`CommandGroupPlacement.textFormatting`).
        case format = "menu.format"
        /// The menu bar's Window menu.
        case window = "menu.window"
        /// The menu bar's About item: `%@` is the app's name.
        case about = "menu.about"
        /// The menu bar's Quit item: `%@` is the app's name.
        case quitApp = "menu.quitApp"
        /// The About alert's version line: `%@` is the app's bundle version.
        case aboutVersion = "menu.aboutVersion"
        /// The menu bar's Settings… item, and `SettingsLink`'s default label.
        case settings = "menu.settings"
        /// The menu bar's Window ▸ Close Window: the window in front, when another
        /// is open behind it.
        case closeWindow = "menu.closeWindow"
        /// The menu bar's File ▸ Close (⌘W): the window in front, when another
        /// is open behind it.
        case close = "menu.close"
        /// The menu bar's File ▸ Close All (⌥⌘W): every window that may close
        /// but the one at the back.
        case closeAll = "menu.closeAll"
        /// A `WindowVisibilityToggle`'s default label while its window is not in
        /// front: `%@` is the window's title.
        case showWindow = "menu.showWindow"
        /// A `WindowVisibilityToggle`'s default label while its window is in
        /// front: `%@` is the window's title.
        case hideWindow = "menu.hideWindow"
        /// The menu bar's Edit ▸ Find… (`TextEditingCommands`).
        case find = "menu.find"
        /// The menu bar's Edit ▸ Find Next (`TextEditingCommands`).
        case findNext = "menu.findNext"
        /// The menu bar's Help ▸ Show Tooltips: whether tooltips show at all.
        case showTooltips = "menu.showTooltips"
        /// The menu bar's Help ▸ Show All Tooltips: every tooltip on the screen.
        case showAllTooltips = "menu.showAllTooltips"
        /// The same item while every tooltip shows.
        case hideAllTooltips = "menu.hideAllTooltips"
        /// The menu bar's View menu: the no-colour cues drawn over the colours
        /// (`accessibilityDifferentiateWithoutColor`), a check.
        case differentiateWithoutColor = "menu.differentiateWithoutColor"
        /// The menu bar's View menu: less motion (`accessibilityReduceMotion`), a check.
        case reduceMotion = "menu.reduceMotion"
        /// The menu bar's View menu: less transparency
        /// (`accessibilityReduceTransparency`), a check.
        case reduceTransparency = "menu.reduceTransparency"
        /// The menu bar's View menu: more contrast (`colorSchemeContrast`), a check.
        case increaseContrast = "menu.increaseContrast"
        /// The menu bar's View menu: whether the focus breathes (`focusBreathes`), a check.
        case focusBreathing = "menu.focusBreathing"
        /// The menu bar's View menu: keys written by name (`keyNotation`), a check.
        case spelledOutKeys = "menu.spelledOutKeys"
        /// The menu bar's View menu: whether the focus follows the pointer, a check.
        case focusFollowsPointer = "menu.focusFollowsPointer"
        /// The menu bar's View menu and the settings panel: whether an arrow
        /// goes to the nearest control that way (`arrowFocus`), a check.
        case arrowsFollowLayout = "menu.arrowsFollowLayout"
        /// The list of keyboard shortcuts: the section of what the page binds.
        case shortcutsOnThisScreen = "menu.shortcutsOnThisScreen"
        /// The list of keyboard shortcuts: the status bar's section.
        case shortcutsStatusBar = "menu.shortcutsStatusBar"
        /// The list of keyboard shortcuts: the section of TUI's own keys.
        case shortcutsGeneral = "menu.shortcutsGeneral"
        /// The list of keyboard shortcuts: what Tab does.
        case shortcutsNextControl = "menu.shortcutsNextControl"
        /// The list of keyboard shortcuts: what Shift-Tab does.
        case shortcutsPreviousControl = "menu.shortcutsPreviousControl"
        /// The list of keyboard shortcuts: what F10 does.
        case shortcutsMenuBar = "menu.shortcutsMenuBar"
        /// The list of keyboard shortcuts: what the help key does.
        case shortcutsShowTooltip = "menu.shortcutsShowTooltip"
        /// The list of keyboard shortcuts: a section's heading again, at the
        /// top of the column it carries on into (`%@` is the heading).
        case shortcutsContinued = "menu.shortcutsContinued"
        /// The list of keyboard shortcuts: what ⇧F10 does.
        case shortcutsContextMenu = "menu.shortcutsContextMenu"
        /// The list of keyboard shortcuts: what the paging keys do.
        case shortcutsScroll = "menu.shortcutsScroll"
        /// The list of keyboard shortcuts: what ⇧← and ⇧→ do in a table whose
        /// columns don't fit.
        case shortcutsScrollSideways = "menu.shortcutsScrollSideways"
        /// The list of keyboard shortcuts: what F6 goes to.
        case shortcutsNotifications = "menu.shortcutsNotifications"
        /// The list of keyboard shortcuts: ⌃Z, which hands the terminal back
        /// to the shell until the app is resumed.
        case shortcutsSuspend = "menu.shortcutsSuspend"
        /// The menu bar's Help ▸ Keyboard Shortcuts, and the heading of the list it shows.
        case keyboardShortcuts = "menu.keyboardShortcuts"
        /// The title of the menu bar's last menu, holding those the bar has
        /// no room for, beside the titles that fit.
        case overflow = "menu.overflow"
        /// The same menu's title where it holds every menu.
        case overflowAll = "menu.overflowAll"
        /// The menu bar's View ▸ Redraw (F5): every row of the screen written
        /// again, for a screen something else wrote over.
        case redraw = "menu.redraw"
        /// The menu bar's View ▸ Message Log…: the sheet of what the app wrote to
        /// standard output and standard error while TUI kept it off the screen.
        case output = "menu.output"
        /// The Message Log sheet's title.
        case outputTitle = "menu.outputTitle"
        /// The Message Log sheet with nothing in it yet.
        case outputEmpty = "menu.outputEmpty"
        /// The toast saying the app wrote to standard error (`%@` is how many
        /// lines so far).
        case outputErrorLines = "menu.outputErrorLines"
        /// The toast's button that shows the Message Log sheet.
        case outputShow = "menu.outputShow"
        /// The settings panel's name (F2), which its tab strip is labelled with.
        case settingsPanel = "menu.settingsPanel"
        /// The settings panel's Accessibility tab.
        case accessibility = "menu.accessibility"
        /// The menu bar's View ▸ Palette ▸ (`DisplayCommands`).
        case palette = "menu.palette"
        /// The menu bar's View ▸ Border Style ▸ (`DisplayCommands`).
        case borderStyle = "menu.borderStyle"
        /// The menu bar's View ▸ Control Style ▸ (`DisplayCommands`).
        case controlStyle = "menu.controlStyle"
        /// The help of one of `DisplayCommands`' submenus while the scene sets
        /// what it would choose, so a choice would show nothing.
        case displaySetByApp = "menu.displaySetByApp"
        /// The settings panel's button that turns TUI's tabs to the person's
        /// settings for all programs.
        case settingsForAllPrograms = "menu.settingsForAllPrograms"
        /// The settings panel's title while it shows the settings for all
        /// programs.
        case settingsForAllProgramsTitle = "menu.settingsForAllProgramsTitle"
        /// The line at the top of TUI's tabs saying what a ticked box means
        /// for this program.
        case keptForThisProgramHint = "menu.keptForThisProgramHint"
        /// The same, for all programs.
        case setForAllProgramsHint = "menu.setForAllProgramsHint"
        /// The name of a setting's box for this program.
        case keepForThisProgram = "menu.keepForThisProgram"
        /// The name of a setting's box for all programs.
        case setForAllPrograms = "menu.setForAllPrograms"
        case new = "menu.new"
        case open = "menu.open"
        case save = "menu.save"
        case exit = "menu.exit"
        /// The Undo command, before the action's name.
        case undo = "menu.undo"
        /// The Redo command, before the action's name.
        case redo = "menu.redo"
        /// A link's context menu: open its destination in the client's browser
        /// when URL opening is enabled.
        case openLink = "menu.openLink"
        /// A link's context menu: show its destination, in the popover
        /// activating it raises.
        case showLink = "menu.showLink"
        /// A link's context menu: copy its destination.
        case copyLink = "menu.copyLink"
        /// A link's context menu: copy the words it shows, where they are not
        /// its destination.
        case copyLinkLabel = "menu.copyLinkLabel"
        /// A link's context menu: copy it as a Markdown link.
        case copyLinkAsMarkdown = "menu.copyLinkAsMarkdown"
        /// An image's context menu: copy the loaded picture as PNG.
        case copyImage = "menu.copyImage"
        /// A text field's or editor's context menu: cut the selection.
        case cut = "menu.cut"
        /// A text field's or editor's context menu: select all the text.
        case selectAll = "menu.selectAll"
        /// A text field's or editor's context menu: insert the text the last
        /// kill (Ctrl-K) removed, as Ctrl-Y does.
        case yank = "menu.yank"
    }

    /// The words of a `DocumentGroup` that the menu and the file panels do not
    /// already have. Internal to the package, as ``FilePanel``'s are.
    package enum Document: String, CaseIterable {
        /// File ▸ Open…, and the button on a viewer's page with no document.
        case open = "document.open"
        /// File ▸ Save As….
        case saveAs = "document.saveAs"
        /// The answer to ``saveChanges`` that loses the changes.
        case dontSave = "document.dontSave"
        /// What a window's title says after the name of an edited document.
        case edited = "document.edited"
        /// A viewer's page with no document.
        case none = "document.none"
        /// The alert's title when a document cannot be written, its name as `%@`.
        case saveFailed = "document.saveFailed"
        /// The alert's title when a document cannot be read, its name as `%@`.
        case openFailed = "document.openFailed"
        /// What the alert about a failed save adds to the reason, where it
        /// offers Save As…: that the changes are in no file, and can go to
        /// another.
        case saveFailedSuggestion = "document.saveFailedSuggestion"
        /// The title of the question before unsaved changes go: short, since a
        /// dialog clips its title to its box, where the document's name would go.
        case unsavedChanges = "document.unsavedChanges"
        /// The question before unsaved changes go, the document's name as `%@`.
        case saveChanges = "document.saveChanges"
        /// What the question adds.
        case changesLost = "document.changesLost"
        /// The title of the question before a save writes over a file that
        /// another program has changed: short, as ``unsavedChanges`` is.
        case fileChanged = "document.fileChanged"
        /// That question, the document's name as `%@`.
        case fileChangedMessage = "document.fileChangedMessage"
        /// The answer to it that writes over the file.
        case saveAnyway = "document.saveAnyway"
        /// The title of the question about a save that cannot keep the
        /// file's format: short, as ``unsavedChanges`` is.
        case formatChange = "document.formatChange"
        /// That question where the file can be written over in another
        /// format: the document's name as `%1$@`, its format as `%2$@` and
        /// the other as `%3$@`.
        case formatChangeMessage = "document.formatChangeMessage"
        /// That question where it can only be saved elsewhere: the name as
        /// `%1$@` and its format as `%2$@`.
        case formatUnwritableMessage = "document.formatUnwritableMessage"
        /// The answer that writes over the file in the other format.
        case replaceFile = "document.replaceFile"
        /// That question for a document the app itself converted, whose Save
        /// writes a file beside the original: the document's name as `%1$@`,
        /// its new format as `%2$@` and the new file's name as `%3$@`.
        case formatConvertedMessage = "document.formatConvertedMessage"
        /// And where the new format's extension is the file's own, so the
        /// save is over the file or elsewhere: the name as `%1$@`, the
        /// file's format as `%2$@` and the document's as `%3$@`.
        case formatConvertedInPlaceMessage = "document.formatConvertedInPlaceMessage"
        /// The title of the question about the file a converted document
        /// left behind: short, as ``unsavedChanges`` is.
        case oldFile = "document.oldFile"
        /// That question: the old file's name as `%1$@`, the new one's as
        /// `%2$@`.
        case oldFileMessage = "document.oldFileMessage"
        /// The answer that leaves the old file where it is.
        case keepFile = "document.keepFile"
        /// The answer that moves it to the Trash.
        case moveToTrash = "document.moveToTrash"
        /// The title of the alert when it could not be moved there, the
        /// file's name as `%@`.
        case trashFailed = "document.trashFailed"
    }

    /// Dialog titles and messages
    public enum Dialog: String {
        case confirm = "dialog.confirm"
        case deleteConfirmation = "dialog.delete_confirmation"
        case unsavedChanges = "dialog.unsaved_changes"
        case overwriteConfirmation = "dialog.overwrite_confirmation"
        case exitConfirmation = "dialog.exit_confirmation"
        case success = "dialog.success"
        case error = "dialog.error"
        /// The quit confirmation's title: `%@` is the app's name.
        case quitTitle = "dialog.quit_title"
        /// The quit confirmation's message with nothing in progress to name.
        case quitMessage = "dialog.quit_message"
        /// The quit confirmation's line before what would be lost.
        case quitInProgress = "dialog.quit_in_progress"
        /// The quit confirmation's button that quits.
        case quitAction = "dialog.quit_action"
        /// The quit confirmation's line for a key that quits if pressed again:
        /// `%@` is the key.
        case quitPressAgain = "dialog.quit_press_again"
        /// What the quit confirmation lists for a progress report with no
        /// words of its own (`View.terminalProgress(_:)`).
        case quitWorkInProgress = "dialog.quit_work_in_progress"
    }

    /// What an app with no terminal to draw on says on stderr (`NoTerminal`):
    /// the words after the program's name, so each starts as a clause does.
    package enum NoTerminal: String, CaseIterable {
        case noOutput = "noterminal.no_output"
        case noInput = "noterminal.no_input"
        case neither = "noterminal.neither"
        case dumbTerminal = "noterminal.dumb"
    }

    /// Validation messages
    public enum Validation: String {
        case emailInvalid = "validation.email_invalid"
        case passwordTooShort = "validation.password_too_short"
        case usernameTaken = "validation.username_taken"
        case fieldRequired = "validation.field_required"
    }

    /// Built-in status bar labels: the three standing items, and the verbs the
    /// framework publishes for the two common keys.
    ///
    /// The verbs are the framework's own words, not the app's — a focused
    /// `Toggle` says what Return does to it, a `NavigationStack` says what
    /// Escape does over it — so they belong here beside `quit`/`appearance`/
    /// `theme` rather than being spelled as literals at the sites that publish
    /// them. They were literals until they were not: a translated app showed
    /// "go back" and "close popover" in English next to a correctly translated
    /// "beenden".
    ///
    /// `CaseIterable` so the consistency tests can enumerate the group instead
    /// of restating it: the hand-written list they kept was already three
    /// entries out of date the moment this enum grew, and a key absent from
    /// that list is a key nothing checks.
    public enum StatusBar: String, CaseIterable {
        case quit = "statusbar.quit"
        case appearance = "statusbar.appearance"
        case theme = "statusbar.theme"
        /// The app's undo manager's undo, while it has a step to undo.
        case undo = "statusbar.undo"
        /// The app's undo manager's redo, while it has a step to redo.
        case redo = "statusbar.redo"

        // MARK: What Return does to the focused control

        /// A button on the page.
        case activate = "statusbar.activate"
        /// A row of an open menu, or an open drop-down's option.
        case choose = "statusbar.choose"
        /// A `Toggle`.
        case toggle = "statusbar.toggle"
        /// A list row that has an action of its own.
        case open = "statusbar.open"
        /// A list row that has not — Return settles the selection on it.
        case select = "statusbar.select"
        /// A text field the caller gave something to submit to.
        case submit = "statusbar.submit"
        /// A split view's ▶ edge column, which brings a hidden column back.
        case showColumn = "statusbar.showColumn"
        /// A split view's leftmost divider, whose ◀ hides the column to its left.
        case hideColumn = "statusbar.hideColumn"
        /// A toolbar's sidebar button, while the sidebar is hidden.
        case showSidebar = "statusbar.showSidebar"
        /// A toolbar's sidebar button, while the sidebar shows.
        case hideSidebar = "statusbar.hideSidebar"
        /// A toolbar's inspector button, while the inspector is hidden.
        case showInspector = "statusbar.showInspector"
        /// A toolbar's inspector button, or the divider before an inspector,
        /// while the inspector shows.
        case hideInspector = "statusbar.hideInspector"
        /// A toolbar's content-column button, while the content column is
        /// hidden.
        case showContentColumn = "statusbar.showContentColumn"
        /// A toolbar's content-column button, while the content column shows.
        case hideContentColumn = "statusbar.hideContentColumn"
        /// A control that shows a panel a toolbar item's label named, the name
        /// as `%@`.
        case showNamedPanel = "statusbar.showNamedPanel"
        /// A control that hides a panel a toolbar item's label named, the name
        /// as `%@`.
        case hideNamedPanel = "statusbar.hideNamedPanel"

        // MARK: What Escape does over a surface or a mode

        /// A modal or an alert.
        case dismiss = "statusbar.dismiss"
        /// A sheet's, cover's or popover's cancel button, which Escape presses
        /// in place of the presentation's own dismissal
        /// (`DismissalGate.escapePressesCancelButton`).
        case cancel = "statusbar.cancel"
        /// A pushed `NavigationStack` destination.
        case goBack = "statusbar.goBack"
        case closePopover = "statusbar.closePopover"
        case closeSuggestions = "statusbar.closeSuggestions"
        /// A window opened over another (`openWindow`), which Escape closes
        /// when nothing in it takes the key.
        case closeWindow = "statusbar.closeWindow"
        /// F6, which moves the focus to the newest notification with a button.
        case focusNotification = "statusbar.focusNotification"
        /// F7, which moves the focus to the next control while the focused
        /// one keeps Tab for itself.
        case focusNext = "statusbar.focusNext"
        /// A keyboard drag in progress.
        case cancelMove = "statusbar.cancelMove"
        /// A drag the keyboard carries, over a destination: what Return does.
        case dropCarried = "statusbar.dropCarried"
        case stopExtendingSelection = "statusbar.stopExtendingSelection"
        /// A table's column picked from the keyboard (Ctrl-K).
        case stopEditingColumns = "statusbar.stopEditingColumns"

        // MARK: What a sheet's Resize and Move stops' keys do

        /// The arrows on a sheet's Resize stop.
        case resize = "statusbar.resize"
        /// Home on a sheet's Resize stop, which puts it back at its own size.
        case resetSize = "statusbar.resetSize"
        /// The arrows on a sheet's Move stop.
        case move = "statusbar.move"
        /// Home on a sheet's Move stop, which puts it back in the middle.
        case centre = "statusbar.centre"

        // MARK: What became of a copy (`ClipboardWriter`)

        /// On the clipboard: written here while the user is here, or sent to a
        /// terminal that writes OSC 52 by default.
        case copied = "statusbar.copied"
        /// Sent by OSC 52 to a terminal that may not write it — a setting
        /// decides, or tmux passes it on. No terminal acknowledges one.
        case sentToTerminalClipboard = "statusbar.sentToTerminalClipboard"
        /// No route reaches the user's clipboard.
        case notCopiedNoClipboard = "statusbar.notCopiedNoClipboard"
        /// This machine's clipboard helper ran and failed.
        case notCopiedHelperFailed = "statusbar.notCopiedHelperFailed"
        /// The terminal drops an OSC 52 write this large, and this machine's
        /// clipboard is not the user's.
        case notCopiedTooLarge = "statusbar.notCopiedTooLarge"
        /// A paste chord found neither this machine's clipboard (it is not the
        /// user's) nor a copy of the app's own: the terminal's paste is the
        /// way in.
        case pasteWithTerminal = "statusbar.pasteWithTerminal"
        /// A paste chord found not this machine's clipboard (it is not known
        /// to be the user's) but the app's own latest copy, and pasted that:
        /// the user's own clipboard is the terminal's paste.
        case pastedAppCopy = "statusbar.pastedAppCopy"

        // MARK: The menu pair

        // A verb and a noun rather than four whole phrases, because the pair is
        // read as a pair — see ``MenuPresentationLabels``. The noun is
        // substituted with `%@`, so a translation places it wherever its
        // grammar wants ("%@ öffnen", "%@を開く") rather than being forced into
        // English word order.
        case openMenu = "statusbar.menu.open"
        case closeMenu = "statusbar.menu.close"
        case menuDropDown = "statusbar.menu.dropDown"
        case menuPopUp = "statusbar.menu.popUp"
    }

    /// The keys whose name is a word wherever TUI names a key (see
    /// `KeySymbols`): only the space bar, the one key macOS names in a menu
    /// rather than drawing a symbol for, in the words macOS uses. Internal: an
    /// app names a key through ``KeyboardShortcut/displayString``.
    package enum KeyName: String, CaseIterable {
        case space = "key.space"
    }

    /// The names of years and months in a span, for the platforms whose
    /// Foundation cannot spell them (`TimeSpan.tableUnitList`): a pattern per
    /// unit, width and CLDR plural category, `%@` standing for the count.
    /// Looked up by the locale's language, not the app's. Internal: they are
    /// the framework's own words for Foundation's, not an app's to reuse.
    enum TimeSpan: String, CaseIterable {
        case yearWideOne = "timeSpan.year.wide.one"
        case yearWideOther = "timeSpan.year.wide.other"
        case yearAbbreviatedOne = "timeSpan.year.abbreviated.one"
        case yearAbbreviatedOther = "timeSpan.year.abbreviated.other"
        case monthWideOne = "timeSpan.month.wide.one"
        case monthWideOther = "timeSpan.month.wide.other"
        case monthAbbreviatedOne = "timeSpan.month.abbreviated.one"
        case monthAbbreviatedOther = "timeSpan.month.abbreviated.other"
    }
}

extension LocalizationService {
    /// Retrieves a localised string for a typed key.
    ///
    /// # Example
    ///
    /// ```swift
    /// let okText = LocalizationService.shared.string(for: LocalizationKey.Button.ok)
    /// let errorText = LocalizationService.shared.string(for: LocalizationKey.Error.notFound)
    /// ```
    public func string(for key: LocalizationKey.Button) -> String {
        frameworkString(for: key.rawValue)
    }

    /// Retrieves a localised string for a label key.
    public func string(for key: LocalizationKey.Label) -> String {
        frameworkString(for: key.rawValue)
    }

    /// Retrieves a localised string for an error key.
    public func string(for key: LocalizationKey.Error) -> String {
        frameworkString(for: key.rawValue)
    }

    /// Retrieves a localised string for a placeholder key.
    public func string(for key: LocalizationKey.Placeholder) -> String {
        frameworkString(for: key.rawValue)
    }

    /// Retrieves a localised string for a file panel key.
    package func string(for key: LocalizationKey.FilePanel) -> String {
        frameworkString(for: key.rawValue)
    }

    /// Retrieves a localised string for a document scene's key.
    package func string(for key: LocalizationKey.Document) -> String {
        frameworkString(for: key.rawValue)
    }

    /// Retrieves a localised string for a menu key.
    public func string(for key: LocalizationKey.Menu) -> String {
        frameworkString(for: key.rawValue)
    }

    /// Retrieves a localised string for a dialog key.
    public func string(for key: LocalizationKey.Dialog) -> String {
        frameworkString(for: key.rawValue)
    }

    /// Retrieves a localised string for a missing-terminal message key.
    package func string(for key: LocalizationKey.NoTerminal) -> String {
        frameworkString(for: key.rawValue)
    }

    /// Retrieves a localised string for a key cap's word.
    package func string(for key: LocalizationKey.KeyName) -> String {
        frameworkString(for: key.rawValue)
    }

    /// Retrieves a localised string for a validation key.
    public func string(for key: LocalizationKey.Validation) -> String {
        frameworkString(for: key.rawValue)
    }

    /// Retrieves a localised string for a status bar key.
    public func string(for key: LocalizationKey.StatusBar) -> String {
        frameworkString(for: key.rawValue)
    }
}

// MARK: - Any of TUI's key families

/// One of TUI's typed keys, of whichever family: what a view that reads TUI's
/// word when it is drawn (`Text(localized:)`, `Button(localized:)`) takes,
/// rather than an overload per family.
package protocol FrameworkLocalizationKey: RawRepresentable<String> {}

@MainActor extension LocalizationKey.Button: FrameworkLocalizationKey {}
@MainActor extension LocalizationKey.Label: FrameworkLocalizationKey {}
extension LocalizationKey.Error: FrameworkLocalizationKey {}
extension LocalizationKey.Placeholder: FrameworkLocalizationKey {}
extension LocalizationKey.FilePanel: FrameworkLocalizationKey {}
extension LocalizationKey.Document: FrameworkLocalizationKey {}
@MainActor extension LocalizationKey.Menu: FrameworkLocalizationKey {}
@MainActor extension LocalizationKey.Dialog: FrameworkLocalizationKey {}
extension LocalizationKey.NoTerminal: FrameworkLocalizationKey {}
extension LocalizationKey.KeyName: FrameworkLocalizationKey {}
extension LocalizationKey.Validation: FrameworkLocalizationKey {}
@MainActor extension LocalizationKey.StatusBar: FrameworkLocalizationKey {}
