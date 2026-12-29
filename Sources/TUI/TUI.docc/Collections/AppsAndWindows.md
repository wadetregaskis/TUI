# Apps and Windows

Define your app and its windows, and fill in their menu bar, toolbars and status bar.

## Topics

### Essentials

- <doc:BuildingYourFirstApp>
- <doc:ScenesAndQuitting>
- <doc:BuiltInSettings>
- <doc:StatusBarGuide>
- <doc:TerminalSupport>
- <doc:EnvironmentVariables>
- <doc:ShippingAnApp>
- <doc:RunningInABrowser>
- <doc:RunningOnWindows>
- <doc:TestingYourApp>

### Testing

- ``TestApp``
- ``TestScreen``
- ``TestClock``
- ``TestAppError``

### Apps and Scenes

- ``App``
- ``Scene``
- ``WindowGroup``
- ``ScenePhase``
- ``tuiVersion``

### The Terminal

- ``TerminalCapabilities``
- ``TerminalClient``

### Keyboard Shortcuts

- ``Scene/keyboardShortcutOverlayDisabled(_:)``

### Documents

- ``DocumentGroup``
- ``FileDocumentConfiguration``
- ``ReferenceFileDocumentConfiguration``
- ``ReferenceFileDocumentObject``
- ``DocumentConfiguration``
- ``NewDocumentAction``
- ``OpenDocumentAction``
- ``EnvironmentValues/documentConfiguration``
- ``EnvironmentValues/newDocument``
- ``EnvironmentValues/openDocument``

### Quitting

- ``QuitShortcut``
- ``Scene/quitShortcut(_:)``
- ``EnvironmentValues/quitShortcut``
- ``QuitConfirmation``
- ``Scene/quitConfirmation(_:)``
- ``View/quitWarning(_:isActive:)-(LocalizedStringKey,_)``
- ``View/quitWarning(_:isActive:)-(S,_)``

### Running Without a Terminal

- ``App/runWithoutTerminal(_:)``
- ``App/run()``
- ``NoTerminal``
- ``renderOnce(output:content:)``
- ``renderOnceToString(width:height:output:colorDepth:content:)``
- ``RenderOnceOutput``

### Documenting Environment Variables

- ``TUIEnvironmentVariables``
- ``TUIEnvironmentVariable``
- ``ManPageFormat``

### Windows

- ``Window``
- ``Settings``
- ``SettingsLink``
- ``BuiltInSetting``
- ``BuiltInSettingsTab``
- ``WindowVisibilityToggle``
- ``WindowInteractionBehavior``
- ``SceneBuilder``
- ``ScenePadding``
- ``PresentedWindowContent``
- ``DefaultSettingsLinkLabel``
- ``DefaultWindowVisibilityToggleLabel``
- ``TerminalProgress``

### Commands and the Menu Bar

- ``Commands``
- ``CommandsBuilder``
- ``CommandMenu``
- ``CommandGroup``
- ``CommandGroupPlacement``
- ``EmptyCommands``
- ``SidebarCommands``
- ``InspectorCommands``
- ``ToolbarCommands``
- ``TextEditingCommands``
- ``DisplayCommands``

### Toolbars

- ``CustomizableToolbarContent``
- ``ToolbarContent``
- ``ContentToolbarPlacement``
- ``DefaultToolbarItem``
- ``LabeledToolbarItemGroupContent``
- ``SpacerSizing``
- ``ToolbarContentBuilder``
- ``ToolbarCustomizationBehavior``
- ``ToolbarCustomizationOptions``
- ``ToolbarDefaultItemKind``
- ``ToolbarItem``
- ``ToolbarItemGroup``
- ``ToolbarItemPlacement``
- ``ToolbarPlacement``
- ``ToolbarRole``
- ``ToolbarSpacer``
- ``ToolbarTitleMenu``

### Status Bar

- ``StatusBar``
- ``StatusBarItem``
- ``StatusBarItemProtocol``
- ``ChromeStyle``
- ``StatusBarAlignment``
- ``Shortcut``
- ``StatusBarItemBuilder``
- ``StatusBarItemOrder``
- ``StatusBarItemComposition``

### Opening and Closing Things from Your Code

- ``OpenWindowAction``
- ``DismissWindowAction``
- ``DismissBehavior``
- ``OpenURLAction``
- ``Scene/opensURLs(_:)``
- ``EnvironmentValues/opensURLs``
- ``OpenSettingsAction``
- ``MenuActionDismissBehavior``
- ``RefreshIndicator``
- ``RequestAttentionAction``
- ``RingBellAction``
- ``EventClock``
- ``PostKeyEventAction``
- ``HandOffTerminalAction``
