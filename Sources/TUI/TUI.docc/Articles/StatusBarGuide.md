# Status Bar

Show the keyboard shortcuts in force, in the window's bottom bar.

## Overview

The status bar is a line of key hints: the shortcuts in force and what each does. It is a view the app places: put a ``StatusBar`` in the window's bottom bar.

```swift
ContentView()
    .toolbar {
        ToolbarItem(placement: .bottomBar) { StatusBar() }
    }
```

Every bar is opt-in: an app that places no `StatusBar()` shows no line of hints, and the content takes every row. The keys work either way — an item's action fires on its key with no bar on screen, and ⌃Q quits.

The line updates every frame. It takes no row while it has nothing to show: no active user items and no visible system items.

Its bar is framed in the scene's window toolbar style — see ``WindowToolbarStyle`` — which the top bar shares. It defaults to a box: the line boxed like a container view.

## Defining Status Bar Items

Use the `statusBarItems` modifier on your views to register shortcuts:

```swift
VStack {
    Text("My App")
}
.statusBarItems {
    StatusBarItem(shortcut: "n", label: "new") {
        // handle "n" key press
    }
    StatusBarItem(shortcut: "d", label: "delete") {
        // handle "d" key press
    }
}
```

Items are registered per frame during rendering. When a view is removed from the tree, its items automatically disappear from the status bar.

### Items that are on or off

Give an item a binding in place of an action, and it shows whether the thing it names is on. Its key flips it, and so does a click:

```swift
struct LogPage: View {
    @State private var wrapsLines = true
    @State private var follows = false
    let isReplaying: Bool

    var body: some View {
        LogView(wrapsLines: wrapsLines, follows: follows)
            .statusBarItems {
                StatusBarItem(shortcut: "w", label: "wrap", isOn: $wrapsLines)
                StatusBarItem(shortcut: "f", label: "follow", isOn: $follows)
                    .disabled(isReplaying)
            }
    }
}
```

```
W ■ wrap  F □ follow
```

The marks are those a `Toggle` has in a menu, so ``View/toggleCharacterSet(_:)`` changes both. Name what is on or off, "wrap", and let the mark say which.

### Disabled items

`disabled(_:)` on any item, on or off or neither, shows it dimmed. An item that's on or off still shows its state, so it can say "on, and not yours to change now". Neither its key nor a click does anything, and the key isn't passed on to whatever else uses it. The list of shortcuts on F1 leaves the item out.

## Shortcut Display Symbols

Use ``Shortcut`` to keep displayed shortcut symbols consistent. A key's
constant is the symbol a macOS menu draws for it, from the same formatter as
``KeyboardShortcut/displayString``, so the bar and a menu name a key the same
way:

| Symbol | Constant | Description |
|--------|----------|-------------|
| `⎋` | `Shortcut.escape` | Escape |
| `↩` | `Shortcut.enter` | Return |
| `⇥` | `Shortcut.tab` | Tab |
| `⇧⇥` | `Shortcut.shiftTab` | Shift-Tab |
| `⌫` | `Shortcut.backspace` | Delete (backspace) |
| `⌦` | `Shortcut.delete` | Forward Delete |
| `Space` | `Shortcut.space` | The space bar, named in the app's language |
| `↖` | `Shortcut.home` | Home |
| `↘` | `Shortcut.end` | End |
| `⇞` | `Shortcut.pageUp` | Page Up |
| `⇟` | `Shortcut.pageDown` | Page Down |
| `↑` | `Shortcut.arrowUp` | Arrow up |
| `↓` | `Shortcut.arrowDown` | Arrow down |
| `←` | `Shortcut.arrowLeft` | Arrow left |
| `→` | `Shortcut.arrowRight` | Arrow right |
| `↑↓` | `Shortcut.arrowsUpDown` | Vertical arrows |
| `←→` | `Shortcut.arrowsLeftRight` | Horizontal arrows |
| `↑↓←→` | `Shortcut.arrowsAll` | All arrows |
| `⌃` | `Shortcut.control` | Control modifier |
| `⌥` | `Shortcut.option` | Option (Alt) modifier |
| `⇧` | `Shortcut.shift` | Shift modifier |
| `⌘` | `Shortcut.command` | Command modifier |

`Shortcut` defines how the item is displayed. If you do not pass `key:`, `StatusBarItem` derives a trigger key from the shortcut string where possible:

- Symbol shortcuts (`⎋`, `↩`, `⇥`) map to their corresponding ``Key`` values
- Single-character shortcuts (`"q"`, `"y"`) map to `.character(thatChar)`
- Arrow combinations (`"↑↓"`) match **both** individual arrow keys
- Multi-character non-symbol strings are informational only (no trigger key)

```swift
// Automatic: shortcut "q" triggers on Key.character("q")
StatusBarItem(shortcut: "q", label: "quit") { quit() }

// Explicit: override the trigger key
StatusBarItem(shortcut: Shortcut.enter, label: "select", key: .enter) { select() }

// Informational: no action, no trigger
StatusBarItem(shortcut: Shortcut.arrowsUpDown, label: "nav")
```

A few more helpers and letters:

```swift
// Control and a key, named as a shortcut is: "⌃C"
Shortcut.ctrl("c")

// Join symbols: "↑↓"
Shortcut.combine(Shortcut.arrowUp, Shortcut.arrowDown)

// Range display: "1-9"
Shortcut.range("1", "9")
```

| Constant | Value |
|----------|-------|
| `Shortcut.quit` | `⌃Q` |
| `Shortcut.yes` | `y` |
| `Shortcut.no` | `n` |
| `Shortcut.cancel` | `c` |
| `Shortcut.ok` | `o` |

### One-letter keys

An item's `shortcut` string is the key it binds in the bar's own vocabulary, where the case is the Shift: `"n"` is n and `"N"` is Shift-N. The bar draws a one-letter key the way a macOS menu draws it, as every other key TUI names is drawn — `N new` for `"n"`, `⇧N new` for `"N"`, and `Y yes` — so the bar reads the same as `⌃Z undo` beside it. The string still binds the key and names the item. An app whose users read keys as terminal programs write them (`n new`, as `htop` and `less` do) sets ``KeyLetterCase/asTyped`` with ``View/keyLetterCase(_:)``, which draws a letter pressed alone in lower case. A key that needs Shift is drawn with `⇧` either way, never as a bare capital, so the case never has to say whether Shift is held:

```swift
ContentView()
    .keyLetterCase(.asTyped)   // n new, ⇧N new, y yes, ⌃Z undo
```

A key of anything but one letter — `1-9`, `c|C`, `↑↓`, `?` — is drawn as written either way. The setting is not the bar's alone: a menu's shortcut column and the list of shortcuts on F1 draw their keys in it too, the F1 list in the case in force where the bar is. Set on the scene (`WindowGroup { … }.environment(\.keyLetterCase, .asTyped)`), it reaches all of them, the menu bar included.

### Keys written by name

The symbols are drawn in the terminal's font, and a font with no glyph for them draws a box. The bar follows ``EnvironmentValues/keyNotation``: when the user sets `TUI_KEY_SYMBOLS=0` or chooses View ▸ Spell Out Keys, or the app asks with ``Scene/keyNotation(_:)``, every key in the bar is written by name, `⌃Q` as `Ctrl-Q` and `⎋` as `Esc`. See ``KeyNotation``.

### Bare letters beside a list or table

While a list or table has the focus, its type select takes every printable character but Space, so an item with an action on a bare letter doesn't fire there, and the bar leaves it out. An item with no action stays, as a hint. To keep a command on a bare letter while a list or table has the focus, take the key with an `onKeyPress` on the list or table, which hears it ahead of type select, as SwiftUI's does, and keep the item as its hint:

```swift
Table(processes, selection: $selection) { … }
    .onKeyPress("k") {
        kill(selection)
        return .handled
    }
    .statusBarItems {
        StatusBarItem(shortcut: "k", label: "kill")   // no action: the hint
    }
```

Or turn the list's or table's type select off with ``View/typeSelectDisabled(_:)``: the item with an action on a bare letter then fires and shows while it has the focus, as it does anywhere else.

See <doc:ListAndTable> ("Keyboard Navigation").

## Context Stack

Status bar items use a **context stack**. Context-specific items can temporarily replace global items, for example while a dialog is visible:

```swift
Dialog(title: "Confirm") {
    Text("Delete file?")
} footer: {
    ButtonRow {
        Button("Delete") { delete() }
        Button("Cancel") { cancel() }
    }
}
.statusBarItems(context: "confirm-dialog") {
    StatusBarItem(shortcut: "y", label: "yes") { delete() }
    StatusBarItem(shortcut: "n", label: "no") { cancel() }
}
```

The topmost context replaces global user items in the display. System items remain visible unless a user item uses the same shortcut string.

### Items in a focus section

Items declared inside a ``View/focusSection(_:)`` are added to those of the sections around it while the focus is in it, and a child's item wins over a parent's on the same shortcut. Pass ``StatusBarItemComposition/replace`` to show the section's items alone while it has the focus:

```swift
SettingsView()
    .focusSection("settings")
    .statusBarItems(.replace) {
        StatusBarItem(shortcut: Shortcut.escape, label: "close")
    }
```

An item's `order:` places it in the bar (``StatusBarItemOrder``, lower first), and `displayInStatusBar: false` binds its key without drawing it, for a Shift variant that a sibling such as `"c|C"` already names.

## System Items

TUI adds these items of its own:

| Key | Label | Action | Shown by default |
|-----|-------|--------|------------------|
| `⌃Q` | Quit | Exit the application | Yes |
| `a` | Appearance | Cycle to next border appearance | No |
| `t` | Theme | Cycle to next colour theme | No |
| `⎋` | *(what claimed it)* | None — informational | Yes, while something claims the key |
| `↩` | *(what claimed it)* | None — informational | Yes, while something claims the key |
| Undo's key | undo | Undo the last step | Yes, while there is a step to undo |
| Redo's key | redo | Redo the step undone | Yes, while there is a step to redo |
| `F6` | notification | Move the focus to a toast | Yes, while a toast is up and the focus is elsewhere, unless the app has a shortcut on F6 |
| `F7` | next | Move the focus on, as Tab does | Yes, while the focused view keeps Tab for itself and F7 moves the focus |

These appear on the right side of the status bar, drawn `⌃Q quit`, `A appearance` and `T theme` (see One-letter keys). Appearance, theme, Escape and Return are controlled by ``View/statusBarSystemItems(theme:appearance:returnKey:escapeKey:)``. Undo and redo are controlled by ``StatusBarState/showUndoItems``, and ``StatusBarState/showSystemItems`` removes every item in the table, quit included.

Turn them on and off with that modifier, which holds while its view is on screen: on the app's root view it holds for the whole app, and on one page, for that page. Or set them on the state directly, which holds wherever no view on screen uses the modifier. You read the state from the environment as `@Environment(\.statusBar)`. It's `nil` outside a running app:

```swift
statusBar?.showSystemItems = false      // Hide all system items
statusBar?.showThemeItem = true         // Show theme cycling (also enables the `t` binding)
statusBar?.showAppearanceItem = true    // Show appearance cycling (also enables the `a` binding)
```

### The two common keys

Return and Escape are the only keys the bar carries on their own account. They are common enough, and special enough, to be worth a permanent place — and unlike the rest, what they do changes with the focus, so a page cannot label them once and be right.

So the question is split. **Whether** the bar carries them is the app's decision, made once with the modifier above. **What they say** is the focused view's, published each render: a `Button` says "activate" (or "choose", in a menu), a `Toggle` says "toggle", a closed pop-up says "open menu", a `TextField` with an `onSubmit` says "submit", a list row says "select" — or "open", where the list has a row action.

An entry appears only while something has said what its key does. Nothing said, nothing shown: a slider does nothing with Return, so on a page whose focus is a slider there is no Return entry at all. The bar cannot know what an undeclared `onKeyEvent` closure would do with a key, so it does not guess — a key that works without saying so is a silence, which is better than an entry for a key that will do nothing.

Both entries are **informational**: they carry no action, so they display and do not intercept. Turning one off is a display decision and changes nothing about what the key does.

A page that wants Escape (or Return) to do something of its own publishes an ordinary user item for it. That wins the shortcut dedup, keeps its action — and an Escape item is still renamed in place while a presented surface claims the key, so "⎋ back" reads "⎋ close popover" for as long as the popover is up. A Return item of the page's own keeps its label whatever has the focus, with an action or without one: the page is what says what Return does there, as a table whose primary action edits a row says "↩ edit" where the table alone would say "↩ open". A page that wants the focused view's verb declares no Return item, and the bar's own says it.

A sheet's Escape is the sheet's. Items its content declares with `.statusBarItems` are added to the sheet's own "⎋ dismiss" (or "⎋ cancel", where Escape presses the content's cancel button), never put in its place, so a page's "⎋ back" declared around the view presenting the sheet does not answer Escape while the sheet is up. Content that declares an Escape item of its own keeps it: that item answers the key instead.

### Overriding `⌃Q quit`

A user-defined status bar item named by the quit key, with an action, takes the quit key for that view context:

```swift
EditorView()
    .statusBarItems {
        StatusBarItem(shortcut: Shortcut.quit, label: "close") {
            closeEditor()
        }
    }
```

This works because status bar items with actions are handled before the default quit binding. The item takes the built-in `⌃Q quit` item's place in the bar, and every key press the quit key quits on runs its action instead. It's named by the quit key as the bar draws it, so an app that moves the quit key (below) names its item with `statusBar.quitShortcut.shortcutSymbol`: under ``QuitShortcut/q`` an item named `"q"` takes both `q` and Shift-Q, as the quit does, and an item named `Shortcut.quit` is an item for ⌃Q, which no longer quits.

The item replaces the quit key only, and only while its view context holds the bar: the menu bar's Quit still quits, and so does ⌃Q while a sheet is up. To ask before quitting rather than replace the quit, put `dismissalConfirmationDialog` on the app's top-level content, which asks for every one of them.

### Changing the global quit shortcut

Change the built-in quit key through ``StatusBarState/quitShortcut``:

```swift
struct ContentView: View {
    @Environment(\.statusBar) private var statusBar

    var body: some View {
        MainView()
            .task {
                statusBar?.quitShortcut = .escape
            }
    }
}
```

Available presets include ``QuitShortcut/ctrlQ``, the default, ``QuitShortcut/q``, ``QuitShortcut/escape`` and ``QuitShortcut/ctrlC``. You can also create a fully custom ``QuitShortcut``.

### Hiding the status bar completely

Register no user items, and set ``StatusBarState/showSystemItems`` to `false`:

```swift
statusBar?.showSystemItems = false
```

The modifier alone isn't enough: `.statusBarSystemItems(returnKey: false, escapeKey: false)` turns off the items it names, but `⌃Q quit` and the undo and redo items stay.

When there are no active items left, `StatusBar()` takes no row, and a bottom bar holding nothing else is not drawn — except while a tooltip is showing, which is the default presentation of `.help(_:)`: the bottom bar then takes the rows the tooltip needs, above any items, and is drawn for the tooltip alone when there is nothing else in it.

## Bar Styles

The bottom bar is framed in the scene's window toolbar style, which the top bar shares — SwiftUI's `windowToolbarStyle(_:)` on the scene:

- **`.automatic`, `.expanded`**: Items inside a bordered container (the default)
- **`.unified`**: Items in a single line under a full-width rule, which the top bar mirrors below its content
- **`.unifiedCompact`**: Items alone, no rule and no border

```swift
WindowGroup { ContentView() }
    .windowToolbarStyle(.unifiedCompact)
```

## How It Fits Together

The status bar system has three parts:

- **``StatusBarState``**: Manages the item stack and event handling
- **``StatusBarItem``**: A single shortcut entry (key + label + action)
- **``StatusBar``**: The view you place in the window's bottom bar to display the active items

## When the Items Do Not Fit

Items never touch and none is ever cut. A row too narrow closes the gaps between them to one column, then leaves out whole items from the end, the quit item last of all, and blank when not even that fits. An item left out loses only its hint: its key still works, and flips an item that is on or off. An item's mark goes with its label, never without it.

## Event Dispatch Priority

Status bar items are dispatched in **Layer 1** of the key event pipeline: they take priority over view-registered handlers and default bindings. <doc:KeyboardShortcuts#How-a-Key-Finds-Its-Handler> has the whole order.
