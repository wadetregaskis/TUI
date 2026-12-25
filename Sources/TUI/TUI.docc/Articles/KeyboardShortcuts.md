# Keyboard Shortcuts

Give a control a shortcut, respond to key presses, and find out which key goes where.

## Overview

A terminal app has to work from the keyboard, so TUI does most of this for you: Tab moves between controls, and each control handles its own keys. Add a shortcut when you want a key to do something wherever the focus is, and a key handler when a view wants the keys themselves.

### Who Gets a Key

A terminal app always has something focused, so the focused view gets the first pick of every key, and the rest are
asked in this order:

1. **The focused view.** The `onKeyPress` handlers on the way to it, outermost first, then the control itself: a
   text field's typing, a list's arrows and type-select.
2. **Your shortcuts.** A `.keyboardShortcut` on a button or a command, wherever the focus is; and on an item of
   a `Menu`, while that menu is open or drawn in place (below).
3. **TUI's own keys.** Tab and F7 move the focus, F10 opens the menu bar, ⌃Q quits, and so on
   (<doc:KeyboardShortcuts#Default-Bindings>). A shortcut of yours on one of these keys comes first, and TUI says
   so where it matters: the status bar offers F7 while Tab is yours.

A text control's editing chords, such as ⌃F for a character forward, are TUI's own keys too, so a chord shortcut of
yours comes before them even while a text field has the focus
(<doc:KeyboardShortcuts#Your-Shortcuts-and-the-Editing-Chords>). A key nothing takes rings the terminal's bell.

On a Mac, a menu's key equivalent usually comes before the focused view. TUI asks the focused view first because a
terminal app is used from the keyboard, so the view you're in keeps the keys it uses.

## Giving a Control a Shortcut

A shortcut is a key that presses a button from anywhere on the screen, wherever the focus is. ``View/keyboardShortcut(_:modifiers:)`` works as it does in SwiftUI, where ⌘ is the Mac's Command key, the usual modifier for shortcuts there. Most terminals don't report ⌘, so a shortcut that SwiftUI would give to ⌘ answers to Control here:

```swift
Button("Save") { save() }
    .keyboardShortcut("s")                      // Control-S

Button("New") { addTask() }
    .keyboardShortcut("n", modifiers: .control) // Control-N, whatever `commandKey` says

Button("OK") { confirm() }
    .keyboardShortcut(.defaultAction)           // Return

Button("Cancel") { cancel() }
    .keyboardShortcut(.cancelAction)            // Escape
```

An item of a `Menu` is a button too, but it is only on the screen while its menu is open, and its shortcut works only then, as in SwiftUI: a closed pop-up menu's items hear no keys. For a key that should work from anywhere, give the shortcut to a button on the page, to a command in the menu bar (``Commands``), or to an item of a menu drawn in place with ``MenuStyle/inline``, whose items are always on the screen.

The shortcut works wherever the focus is, as long as the button is on screen and enabled. If the focused control uses the same key, the control gets it first, with one exception: see <doc:KeyboardShortcuts#Your-Shortcuts-and-the-Editing-Chords>.

To send ⌘ shortcuts to a different key, or to none, set ``EnvironmentValues/commandKey`` with `.commandKey(_:)`.

## Responding to Key Presses

For a view that wants keys of its own, use SwiftUI's
``View/onKeyPress(phases:action:)`` and its four siblings, which behave as they
do in SwiftUI on macOS (with one parameter of TUI's own, a `label` for the list
F1 shows; see <doc:KeyboardShortcuts#The-List-of-Shortcuts>):

- **The focus decides who hears a press.** A handler runs only while the focus
  is on its view or inside it. `Text("x").onKeyPress { … }` hears nothing
  until it is `.focusable()`; a handler on a container hears every press while
  any control inside it holds the focus.
- **Outermost first.** The handlers on the path to the focused control are
  asked from the outside in, and the first to return
  ``KeyPress/Result/handled`` stops the rest.
- **Before the focused control.** They are asked before the control itself —
  a focused ``TextField`` does not type a letter a handler took, and a handled
  Tab does not move the focus — and before your `.keyboardShortcut`s.

```swift
List(selection: $selection) { … }
    .onKeyPress(.space) {
        togglePlayback()
        return .handled
    }
    .onKeyPress(characters: .decimalDigits) { press in
        jump(to: Int(press.characters)!)
        return .handled
    }
```

What a terminal cannot say, ``KeyPress`` does not pretend to. Where the
terminal speaks the kitty keyboard protocol, which TUI turns on wherever
the terminal answers its query, the three phases are SwiftUI's: a press is
``KeyPress/Phases/down``, each auto-repeat ``KeyPress/Phases/repeat``, and the
release ``KeyPress/Phases/up``. In the legacy encodings a terminal sends a held
key's repeats as more presses and never sends a release, so every press is
`.down` (a `.down` or `.repeat` handler hears them all) and an `.up` handler
never runs. ``EnvironmentValues/terminalCapabilities`` says which
(``TerminalCapabilities/Feature/keyRepeats``,
``TerminalCapabilities/Feature/keyReleases``), for an app that wants to offer
a fallback. Its ``KeyPress/modifiers`` are the three a terminal
reports — Control, Option and Shift — and ⌘ (``EventModifiers/command``) on a
chord the kitty keyboard protocol lets through.

An open drop-down takes every key before the focus path does, as an open menu
does on macOS, and so does a drag in flight.

### Keys from another device

A device whose presses stand for keys, such as a gamepad's buttons, can send
them through the same chain with ``EnvironmentValues/postKeyEvent``, so each
goes where the key it stands for goes, by the rules above: the focus path's
`onKeyPress` handlers, then the focused control, then your shortcuts and TUI's
own keys. A modal holds a posted key as it holds a typed one.

```swift
@Environment(\.postKeyEvent) private var postKeyEvent

var body: some View {
    Game()
        .task {
            for await button in gamepad.buttons {
                postKeyEvent(KeyEvent(key: button.key, phase: button.isDown ? .press : .release))
            }
        }
}
```

A posted key's phase is delivered as posted, so a release reaches a
``KeyPress/Phases/up`` handler even where the terminal reports none: a pad that
says when its button comes up can hold a key where the keyboard cannot. A
posted key is delivered once the frame being drawn is on the screen, so it acts
on the focus the person can see. One posted from inside a key handler waits for
the next frame rather than running the chain from inside itself.
`FocusManager.dispatchKeyEvent(_:)` is not this: it is the focus system's layer
alone, and no `onKeyPress` handler hears what it dispatches.

### Refusing a key

When your view takes a key but can do nothing with it — an arrow at the end of
a track, a digit in a full field — ring the terminal's bell with
``EnvironmentValues/ringBell``, as TUI's own controls do when they turn input
away and as a Mac app's controls do with `NSSound.beep()`. Return
``KeyPress/Result/handled`` all the same, or the key goes on to its usual work:
an arrow moves the focus.

```swift
@Environment(\.ringBell) private var ringBell

track
    .focusable()
    .onKeyPress(.rightArrow) {
        if position == last { ringBell() } else { position += 1 }
        return .handled
    }
```

The bell rings with the next frame, once however many times it was rung since
the last. It says "no", nothing more: to tell the person that something they
were waiting for has finished, use ``EnvironmentValues/requestAttention``,
which posts a desktop notification where the terminal can.

SwiftUI's ``View/sensoryFeedback(_:trigger:)`` rings the same bell, for the two
kinds that say something went wrong, ``SensoryFeedback/error`` and
``SensoryFeedback/warning``, when its trigger changes; its `condition:` form
and the forms whose closure answers a kind or `nil` work as in SwiftUI. The
other kinds, such as `.success` and `.selection`, fail to compile: a terminal
cannot make them felt, and a bell would say the opposite.

### Move, exit and delete commands

``View/onMoveCommand(perform:)``, ``View/onExitCommand(perform:)`` and
``View/onDeleteCommand(perform:)`` ask the same path the other way round:
innermost first, and only once the focused control has let the key go. A
`List` keeps its arrows and a ``TextField`` its Backspace; an arrow, Escape or
Delete the control does not use becomes the command of the nearest view that
has one — before the focus system spends an arrow on moving the focus, and
before your `.keyboardShortcut`s, so an exit command takes Escape from a
cancel button. An exit command is asked ahead of the status bar's items and
the `.onKeyEvent` handlers around it as well: a page whose "⎋ back" is bound
to Escape keeps it only while the focus is outside every view with an exit
command.

On Apple platforms the copy, cut and paste commands —
`onCopyCommand(perform:)`, `onCutCommand(perform:)` and
`onPasteCommand(of:perform:)` — ride the same path. Their keys are SwiftUI's
⌘C, ⌘X and ⌘V resolved through ``EnvironmentValues/commandKey``, and a paste
is also the terminal's own bracketed paste. Only text crosses: a terminal's
clipboard holds a string.

## Handling a Key Wherever the Focus Is

To bind a key whatever holds the focus — a page's own shortcuts, a function
key, a paste — use the TUI-specific `.onKeyEvent()` modifier, which sees the
terminal's own ``KeyEvent``:

### Handle All Keys

```swift
Text("Press any key")
    .onKeyEvent { event in
        if event.key == .enter {
            doSomething()
            return true   // consumed: stops propagation
        }
        return false      // not consumed: passes to next handler
    }
```

### Handle Specific Keys

```swift
Text("Use arrow keys")
    .onKeyEvent(keys: [.up, .down]) { event in
        if event.key == .up { moveUp() }
        else { moveDown() }
        return true
    }
```

### Handle a Single Key

The single-key variant always consumes the event:

```swift
Text("Press Enter to continue")
    .onKeyEvent(.enter) {
        continueAction()
    }
```

### Handler Priority

Handlers are dispatched in **reverse registration order**, and they register in render order, outside in: a handler on a view inside another's gets the event first, and of two siblings the later one does. This means inner views can intercept events before outer views see them.

```swift
VStack {
    Text("Inner")
        .onKeyEvent(.enter) {
            // Gets the event FIRST
            print("inner enter")
        }
}
.onKeyEvent(.enter) {
    // Only reached if the inner handler did NOT consume it
    print("outer enter")
}
```

A key press that nothing takes — no handler, no control, no shortcut, no
status-bar item — rings the terminal's bell, as an unhandled key does on a
Mac. A release rings nothing.

> Important: All key handlers are re-registered every render frame. If a view is not rendered (e.g. behind a conditional), its handlers are not active.

This precedence holds inside memoized subtrees too. A `ForEach` row or an `.equatable()` view served from the render cache registers its handlers again at the place in the tree where it would have rendered, so they rank exactly as they would if it had rendered.

A `Button`'s own shortcut is registered again the same way, on one condition: the `keyboardShortcut(_:)` modifier has to be inside the memoized subtree, as it is when you write the button and its shortcut together. Planted above the boundary instead — `Button("Save") { … }.equatable().keyboardShortcut("s")` — the subtree goes on declining the cache, because the modifier offers its shortcut to the first control that renders *under* it and a served frame renders none.

## Default Bindings

These keys do something by themselves, once nothing else has taken them. All but `t` and `a` are on without configuration:

| Key | Action | Condition |
|-----|--------|-----------|
| ⌃Q | Quit application | Enabled by default; gated by ``QuitBehavior`` |
| Undo and redo | ``UndoCommand/defaultShortcuts``: ⌃Z, ⌃- and ⌃/ undo; ⌃Y, ⌃⇧Z, ⌃_ and ⌥_ redo | Always, after your shortcuts; set app-wide with ``Scene/undoShortcuts(_:)``. A bound key is taken whether or not there is a step, so ⌃Z with nothing to undo does nothing. A focused text field or editor takes ⌃Y first, as its yank |
| ⌃Z | Suspend the app, as the shell's `^Z` would: the whole foreground process group stops, a wrapper the app runs under included (not on Windows, which has no suspending) | Only where the undo keys leave it out, and only once no view has claimed the key, so a focused text field's or editor's undo wins |
| `?` | Show the focused view's `View.help(_:)` tooltip | Enabled by default; falls through when the focused view has no help text. Reachable behind a modal, unlike `t` and `a` |
| F1 (fn-F1 on a Mac keyboard) | Show the list of the shortcuts in force, or take it down | Enabled by default; see "The List of Shortcuts" below |
| F2 (fn-F2 on a Mac keyboard), or ⌃, | Open the settings panel, or close it | Enabled by default. ⌃, is the `Settings` scene's ⌘, through the command key, and arrives only under the kitty keyboard protocol, and never on Windows Terminal, which keeps it for its own settings; see "The Settings Panel" below |
| F5 (fn-F5 on a Mac keyboard) | Redraw the whole screen (View ▸ Redraw), for a screen something else wrote over | Enabled by default; anything of yours on F5 comes first, and the menu item then names no key. See "Redrawing the Screen" below |
| ⌥ with the help key (⌥?), or ⇧F1 | Show every tooltip on the screen at once, or hide them (Help ▸ Show All Tooltips) | Enabled by default. ⇧F1 is for a terminal that doesn't send Option; Apple Terminal sends neither by default, so there the menu item is the way |
| ⇧F10, or the PC keyboard's Menu key | Open the context menu of what has the focus, or close an open one | Where the focused view has a `.contextMenu`, or is a list, table or tab row with one. The Menu key arrives only under the kitty keyboard protocol |
| `t` / `T` | Cycle to next color theme | Opt-in: requires `statusBarSystemItems(theme: true)` (or `showThemeItem = true`) |
| `a` / `A` | Cycle to next appearance | Opt-in: requires `statusBarSystemItems(appearance: true)` (or `showAppearanceItem = true`); then active unless a modal surface has grabbed input |

One more key quits, after asking, where nothing takes it first: ⌃\\ (see "Quitting" below).

### The help key, and the one place it cannot reach

`?` toggles the tooltip for whatever holds the focus. It is settable —
`tooltipState.helpKey = .f1`, or `nil` to claim no key at all — and, like the quit key, an
app beats it at any earlier layer: a status-bar item with shortcut `"?"`, an
`.onKeyEvent`, or a `.keyboardShortcut(KeyboardShortcut("?", modifiers: []))`.

> Important: **A focused text control swallows `?`.** It is punctuation, and
> a focused ``TextField``, ``SecureField``, ``TextEditor`` or ``DatePicker`` has
> first refusal on every printable key, so inside one the question mark is
> typed and the help key never runs. That precedence is correct: a help key must not stop the reader typing a question mark. It is
> also a real gap, and the awkward part of it is that the controls whose help
> most needs explaining are exactly the ones the key cannot reach. Their
> tooltips are still available by hovering, and an app wanting a keyboard route
> inside a text field should move `helpKey` to something text input does not
> consume. (An F-key would not have this problem, and was declined for a
> different one: F-keys are frequently claimed system-wide, so they fail
> elsewhere and less visibly.)

### Quit Behavior

The ``QuitBehavior`` enum controls when the quit key is allowed to quit:

| Value | Behavior |
|-------|----------|
| `.always` | ⌃Q quits from any screen (default) |
| `.rootOnly` | ⌃Q only quits when no status bar context is pushed |

⌃\\ doesn't go by this: it asks, and then quits, whatever the value.

`.rootOnly` is useful for modal dialogs: push a status bar context for the dialog, and ⌃Q will be blocked until the user dismisses it:

```swift
Dialog(title: "Confirm") {
    Text("Are you sure?")
} footer: {
    ButtonRow {
        Button("Yes") { confirm() }
        Button("No") { cancel() }
    }
}
.statusBarItems(context: "confirm-dialog") {
    StatusBarItem(shortcut: "y", label: "yes")
    StatusBarItem(shortcut: "n", label: "no")
}
```

### Changing the built-in quit key

The default quit binding, ⌃Q, is configurable through ``StatusBarState/quitShortcut``. A bare `q`, ``QuitShortcut/q``, suits an app with nothing to type into; elsewhere a focused text field types the letter, and a focused list or an open menu searches for it, before the quit key is reached.

```swift
struct RootScreen: View {
    @Environment(\.statusBar) private var statusBar

    var body: some View {
        MainView()
            .task {
                statusBar?.quitShortcut = .q
            }
    }
}
```

The presets are ``QuitShortcut/ctrlQ``, ``QuitShortcut/q``, ``QuitShortcut/escape`` and ``QuitShortcut/ctrlC``, and you can make your own:

```swift
QuitShortcut(key: .f12, shortcutSymbol: Shortcut.f12, label: "exit")
```

This changes both the quit key and the item the status bar shows for it.
`.ctrlC` quits from a focused text field or editor too, unless text is
selected there: then ⌃C copies it. Nor does it quit while something on the
screen is selected with the mouse: then ⌃C copies that, ahead of every
other key handler (see <doc:SelectingText>).

### Quitting

| Key | Where nothing of yours takes it | On a hung app |
|-----|---------------------------------|---------------|
| ⌃Q, or whatever ``StatusBarState/quitShortcut`` is; the menu bar's Quit | Quits at once, unless a warning is active or the scene says `.always` | Nothing |
| ⌃\\ | Asks; a second while it's up quits at once | Quits, about two seconds later |
| `kill -QUIT`, `kill -INT`, `kill -TERM` from outside | Quits at once, never asks | `kill -QUIT` quits |

⌃C isn't one of them. It copies a selection, and where there's none and nothing of yours binds it, it goes nowhere.

The dialog is an alert whose Quit is destructive, so it has no default button and opens on Cancel: Return stays, as Escape does, and Quit is a Tab away. It says what
`quitWarning(_:isActive:)` said, for every view drawn that states one, and a ``View/terminalProgress(_:)`` still
going counts as one with no words of its own. ``Scene/quitConfirmation(_:)`` sets when it appears:

| Value | Behavior |
|-------|----------|
| `.automatic` | ⌃\\ asks. The quit key and the menu's Quit ask only with a warning active (default) |
| `.always` | They all ask |
| `.whenWarned` | They all ask with a warning active, and otherwise none does: ⌃\\ quits at once |

TUI looks at nothing else to decide whether something would be lost. It has no document type that knows it is unsaved, so
say so with a warning, or with
`dismissalConfirmationDialog`, whose question comes first. A
presentation that holds the quit keys (``View/presentationPreventsAppTermination(_:)``,
``View/dialogPreventsAppTermination(_:)``) holds ⌃Q too, and ⌃\\ asks over it. `dismiss()` at the top level
is your code's own way out, and asks only as a dismissal confirmation does. So does closing the last window, which only
code can do: a person can close a window only while another is open behind it.

### ⌃\\ quits a hung app, unless you bind it

⌃\\ is the way out when nothing else can be: when the app has hung. Raw mode leaves the terminal's line discipline one
signal character, the user's quit key, ⌃\\ unless they changed it; ⌃C and ⌃Z are turned off as signals and arrive as
keys. For as long as the quit key is to ask first, the app takes that one too, once its first frame is up: the driver
could not ask, and its signal reaches every process in the terminal's foreground group the moment the key is pressed,
children of the app included. So the byte reaches the input chain, and pasted text holding it is only text.

A thread of its own watches for a loop that has stopped reading. Input left unread for two seconds, it reads for the
loop, and looks for the key, as the byte or as a kitty keyboard protocol report. If it's there, the thread sends `SIGQUIT`
to the app's process group, as the driver would have, and the app leaves the terminal as a quit does: the alternate
screen left, the cursor shown, the shell's line discipline back. The shell then reports `Quit: 3`. If not, the keys wait
for the loop, in order, and a loop that was only slow finds them. So a frame of over two seconds on the main thread with a
⌃\\ in it quits too: from outside it looks the same.

A user who turned the quit key off with `stty quit undef` keeps it off. Under `.whenWarned` with no warning active
nothing asks, so the driver keeps the key as in a shell, and turns it into `SIGQUIT` before the app reads a byte, over ssh
too, pasted text included.

Your own binding on ⌃\\ wins. While your app declares one — a
`.keyboardShortcut` (a live sheet's too, whichever pane holds the focus,
though it fires, as any shortcut, only from its own), an `onKeyPress` on the
key on the path to the focused view, the status bar's quit key or an item,
an undo key — it has the key first, and a ⌃\\ none of your bindings takes still
goes on to ask. The same goes for
⌃4, ⌃| and ⌃⇧\\, for which some terminals send ⌃\\'s byte in their legacy
encoding — iTerm2 and Warp for both, Ghostty for ⌃4, Apple Terminal for ⌃⇧\\
(Apple Terminal sends nothing for ⌃4), and xterm, VTE,
Konsole and the Linux console for both by their tables (not measured; a
terminal not measured is assumed to) — where the terminal may: with a ⌘4 shortcut on
screen — ⌃4 under `.commandKey(.control)` — the byte
arrives as ⌃\\, and where nothing takes ⌃\\ it is offered as ⌃4, ⌃| and ⌃⇧\\
in turn to the bindings declared for them, so your ⌘4 fires — a handler that
hears every key hears the byte once, as ⌃\\. Bind both ⌃\\ and ⌃4 and the byte is ⌃\\'s: it
cannot be told apart. So ``KeyboardShortcut/isDeliverableInTerminal`` is
`true` for ⌃\\ and `false` for the other three.

TUI keeps no quit key back from you. Bind ⌃\\, the quit key and F10 (the menu bar, with its Quit) all to
something else, and nothing the person presses quits. Give them a Quit of your own, such as a menu item or a button
that calls `dismiss()` at the top level, where they'll find it: otherwise the only way out is to close the terminal
window.

Two things to know. A handler that hears every key — `onKeyEvent`,
`onKeyPress(phases:action:)` — cannot be read without running it, so it does
not count as a binding: it hears ⌃\\ on its way through while the app has the key,
and not at all while the driver does. Nor does an
`onKeyPress` on a set of characters count, which asks for typed text, not chords:
Control is not looked at, so a field's `.decimalDigits` would otherwise
claim ⌃4, and type a 4 for the user's ⌃\\. Nor does an `onKeyPress` on a key
count for a Control chord the key does not name: `onKeyPress("|")` counts for
⌃|, but a PIN field's `onKeyPress(keys:)` on "0"…"9" does not count for ⌃4,
though it hears a ⌃4 the terminal sends apart, since its keys match without
Control. And while
such a binding is on screen, a hung app does not quit by ⌃\\: that is the
backup your binding traded away. `kill -QUIT` from another shell still ends
it.

A terminal that speaks the kitty keyboard protocol sends ⌃\\ as a key report
rather than the byte the driver acts on. TUI offers that report to your
bindings first, as any key, and where none takes it, it asks, as the byte does. Under
`.whenWarned`, where nothing asks, it sends `SIGQUIT` itself, to the app's process group as
the driver would, and a hung app reads no report, so
TUI's stall watchdog pops the protocol's flags once input has waited
unread for 1.5 s: the next ⌃\\ reaches the driver as its byte and quits, so
there a hung app quits at the second ⌃\\. There ⌃4 and ⌃|
arrive as themselves, and a shortcut on them fires without masking the
driver's quit. But the watchdog's pop puts the terminal back in its legacy
encoding, where ⌃4 may be ⌃\\'s byte again, and the driver would quit your
app on the user's ⌃4 during a slow frame — so while a binding on ⌃4, ⌃| or
⌃⇧\\ is on screen there is no watchdog, and a hung app does not quit by ⌃\\
under the protocol either.

**On Windows** no driver turns ⌃\\ into a signal: it is always a key, which
your bindings have first and which otherwise asks, or quits, as above. A hung
app reads no keys, so there the way out is **Ctrl-Break**, which the console
delivers on a thread of its own whatever the app's main thread is doing: it
puts the console back as a quit does and ends the app at once, binding or no
binding. Windows Terminal also keeps some chords for its own bindings, which
never reach the app; TUI doesn't name them, as <doc:RunningOnWindows#Keys>
says.

### Overriding the quit key in a local view context

A user-defined status bar item named by the quit key, with an action, intercepts the key before the default quit binding runs:

```swift
EditorView()
    .statusBarItems {
        StatusBarItem(shortcut: Shortcut.quit, label: "close") {
            dismissEditor()
        }
    }
```

This is the correct way to repurpose ⌃Q for a specific screen, dialog, or focus section. The matching item takes every press the quit key quits on, so the built-in quit never runs. An app that moves the quit key names the item with `statusBar.quitShortcut.shortcutSymbol`. To ask before quitting instead, use `dismissalConfirmationDialog` on the top-level content; see <doc:StatusBarGuide>.

## Focus Navigation

The focused control is offered every key first. Whatever it doesn't use, these move the focus:

| Key | Action |
|-----|--------|
| ⇥ | Move focus to the next focusable element (wraps around) |
| ⇧⇥ | Move focus to the previous focusable element (wraps around) |
| ⌃⇥, ⌃⇧⇥ | The same, even out of a text editor that indents, where ⇥ indents |
| F7, ⇧F7 | The same, from anywhere: the way out of a view that keeps ⇥, in any terminal |
| Up / Left | Move to previous element in section (fallback) |
| Down / Right | Move to next element in section (fallback) |
| Page Up / Page Down, Home / End | Scroll the scroll view around the focus a page, or to its top or bottom (fallback) |
| ⇧← / ⇧→ | Scroll the scroll view around the focus sideways, where it scrolls that way (fallback) |
| F6 | Move to the newest toast, then to older ones, then back, unless your shortcut is on F6 (see <doc:Presentation#Notifications>) |

Some terminals never send ⌃⇥, so F7 is the way on that always works. While the focused view keeps Tab for itself, an
editor that indents, a view with an `onKeyPress` for Tab or an app's own shortcut on Tab, the status bar shows `F7 next`. A view that takes every
key with a bare `onKeyPress { }` can't be asked which keys it keeps; if it keeps Tab, give it a status-bar item for F7
of its own. On a Mac keyboard, F7 may need the fn key held, as F6 does.

An app's own shortcut comes before TUI's use of a key. An app that binds Tab, ⇧⇥, ⌃⇥, F7 or ⇧F7, with a
`.keyboardShortcut` or a menu command, keeps the key: it runs the app's action and leaves the focus where it is, as a
shortcut on an arrow does, and one on Page Up, Page Down, Home or End leaves the page where it is. The other keys still move the focus: bind Tab, and F7 moves on. A view on the way to the focus
with an `onKeyPress` for F7 has the key first, too. Where F7 does something else, the status bar doesn't show `F7 next`.

With `TUI_ARROW_FOCUS=geometric`, or Arrows Follow Layout in the settings panel (F2) or the View menu, an arrow moves instead to the nearest control on screen in its direction, and in Tab order only where there is none; Tab is unchanged, and the arrows stay inside the active focus section either way (see <doc:EnvironmentVariables>).

A focused `.draggable` view can be carried from the keyboard: ⌃R picks it up, Tab and the arrows move to a destination, Return drops it, and Escape or ⌃R again puts it back. See <doc:DragAndDrop>.

⌃R is also `.refreshable`'s key (SwiftUI's is ⌘R on a Mac, which a terminal cannot send). The focused control has it first: a reorderable list's or table's row pick-up, a `.draggable` view's carry. The refresh runs only when the focused control lets the key go, as the view nearest the focus answers first everywhere else. Your own shortcut on ⌃R comes before all of them: see <doc:KeyboardShortcuts#Your-Shortcuts-and-the-Editing-Chords>.

For more details, see <doc:FocusSystem>.

### A sheet's Resize and Move stops

A sheet ends its Tab order with two stops, Resize and then Move, which do from
the keyboard what dragging its border does (see <doc:Presentation>):

| Key | On Resize | On Move |
|-----|-----------|---------|
| ← / → | Narrower / wider | Left / right |
| ↑ / ↓ | Shorter / taller | Up / down |
| Shift with an arrow | Five cells at a time | Five cells at a time |
| Home | Back to the sheet's own size | Back to the centre |

## Your Shortcuts and the Editing Chords

A focused control is offered a key before your shortcuts are, so as a rule a focused control that uses a key
keeps it. The chords are the exception: a key held with Control, or with Option on a key that types nothing.

Under the default ``EnvironmentValues/commandKey`` of `.control`, a SwiftUI ⌘
shortcut arrives as a Control chord: `.keyboardShortcut("f")`, Find, is ⌃F.
⌃F is also an Emacs editing chord in ``TextField``, ``SecureField``, a
`.searchable` field and ``TextEditor``, where it moves the caret forward a
character. Under `.option`, ⌘B and ⌘F arrive as ⌥B and ⌥F,
readline's word motions, which every text control answers. The text controls
read those chords the way the macOS text system and readline do. A chord whose
modifiers reach no character (Control, Command) is your shortcut's first, as a
Mac menu's key equivalent comes before the text view; only a character a key
types, Option's and Shift-Option's included, goes to the text control first.
So **your shortcut wins them**. While a `.keyboardShortcut` is registered on
such a chord, the focused text control isn't offered it, and your button fires.

| Chord | What the text control does with it | With your shortcut on it |
|-------|------------------------------------|--------------------------|
| ⌃A, ⌃E | A field: start, end of the line, as Home and End do | Yours |
| ⌃A, ⌃E | `TextEditor`: start, end of the line; its Home and End go to the ends of the document | Yours |
| ⌥B, ⌥F | Back, forward a word, as ⌥← and ⌥→ do (a character in a `SecureField`); with Shift, a field extends its selection | Yours |
| ⌃⌥B, ⌃⌥F | A field: back, forward a word. `TextEditor`: back, forward a character | Yours |
| ⌃B, ⌃F | Back, forward a character | Yours |
| ⌃D | Delete forward | Yours |
| ⌃K, ⌃Y | Kill to the end of the line, yank it back (a `SecureField` keeps no kill to yank) | Yours |
| ⌃T | Transpose the characters around the caret | Yours |
| ⌃P, ⌃N | `TextEditor`: previous, next line | Yours |
| ⌃O | `TextEditor`: open a line after the caret | Yours |
| ⌃⌥A | Select all | Yours |
| ⌃C, ⌃X | Copy and cut the selection | The control's while text is selected; with nothing selected, yours. While a mouse selection is on the screen, ⌃C copies that instead, until the control takes a key, unless you have a shortcut on ⌘C |
| ⌃Z | Undo | The control's |
| ⌃V | Paste, in a field or a `TextEditor` | The control's |
| ⌃U | Kill to the start of the line, readline's `unix-line-discard`: in a field everything before the caret, in a vertical field or a `TextEditor` the caret's line; ⌃Y yanks it back (a `SecureField` keeps no kill to yank) | Yours |
| ⌃W | Kill the word before the caret, readline's `unix-word-rubout`, on the caret's line; ⌃Y yanks it back. A `SecureField` deletes one character, as its every word command goes one, and keeps no kill to yank | Yours |

Every editing chord gives way, even where it is the control's only key for
what it does (select-all, the editor's ⌃A and ⌃E): an app that binds the chord
chose to. Only the clipboard and undo chords stay the control's, because they
stand in for ⌘C, ⌘X, ⌘V and ⌘Z and are the very command those shortcuts would
ask the focused text to carry out; and copy and cut have nothing to act on
without a selection. Then ⌃C and ⌃X are not the control's at all: they
go on down the chain whether or not you have a shortcut on them, so your ⌘C
fires, and so does ``QuitShortcut/ctrlC``. ⌃Z never passes on: it is the
app's undo, which a focused text control's ⌃Z stands in for, and so it
stays the control's even in an app that has taken ⌃Z out of its undo keys
to make it suspend.

TUI's other controls give up every chord they bind in the same way. Under `.control`, a list's ⌃S is also your
⌘S, and your Save comes first, as a Mac's menu does:

| Chord | What TUI does with it | With your shortcut on it |
|-------|-----------------------|--------------------------|
| ⌃A, ⇧⌃A | A list or table: select all, deselect all | Yours |
| ⌃V | A list or table: extend the selection with the arrows | Yours |
| ⌃R | A list's or table's row, a tab, or a `.draggable` view: pick it up. Around them, `.refreshable`: refresh | Yours |
| ⌃S, ⇧⌃S, ⌃D | A table: sort by the next or previous column, reverse the sort | Yours |
| ⌃K | A table: pick a column to customise | Yours |
| ⌃L, ⌃T | A list's row: show its swipe actions | Yours |
| ⌥↑, ⌥↓, ⌥Home, ⌥End, ⌥Page Up, ⌥Page Down | A reorderable list's row: move it | Yours |

Their plain keys stay theirs: the arrows, with Shift or without, Return, Space and typing a row's name go to the
focused list whatever your shortcuts are, and so does a row shortcut you have moved to a plain key with
``View/rowShortcuts(_:)``.

TUI's own uses of a few more keys give way to your shortcut on them in the same way: F10, which lights the menu bar,
and F6, which moves to the toasts; Escape, where it would go back in a `NavigationStack` or close a window, to your
cancel button; Shift+F10, which opens a picture's Copy Image; and ⌘C and Escape, which copy and clear a selection made
on the screen with the pointer (but ⌘C is a toast's while the toast has the focus, and copies its text). The keys of something that holds the keyboard never do: an open menu's or drop-down's,
and those of a drag carried from the keyboard.

Only your shortcuts take a chord this way, and only one that is registered: an
enabled button on screen, not on a page behind a modal. A framework default,
such as the split view's sidebar chord above, never takes a key from the
focused control.

Nor does an `onKeyEvent` handler. A focused text control keeps its editing chords, and every key it types, from your
focus-blind key handlers: an `onKeyEvent` sees keys wherever the focus is, so
asking it first would let any handler on the page take typing away from a
field. SwiftUI's `onKeyPress` is the other way round, here as on macOS 15: a
handler on a view that contains the focused `TextField` sees even a plain
letter before the field does, and returning `.handled` takes it from the
field — which is safe because it only sees keys while the focus is inside its
view. So to take a chord from a focused text control, put an `onKeyPress` on
the control or a view around it, or give the chord a `.keyboardShortcut`.

A key the control lets go of does reach `onKeyEvent` handlers on its way, though: ⌃C and
⌃X with nothing selected, and an editing chord given up to your shortcut.
An `onKeyEvent` matches a key whatever its modifiers — as SwiftUI's
`onKeyPress` does, whose `onKeyPress("c")` also fires for ⌃C — so a page's
`.onKeyEvent(.character("c"))` runs on ⌃C from a field with nothing
selected, ahead of your ⌘C and of a `.ctrlC` quit. Where that is not what you
want, use the form whose handler takes the ``KeyEvent``, check its `ctrl`, and
return `false` to let the key go on.

A command bound that way, with an `onKeyPress` around a table whose rows hold
text fields, can still show its key in a menu. ``View/keyboardShortcutHint(_:)``
on the menu item shows the key beside it and binds nothing, so the key goes on
doing what the `onKeyPress` does, and a focused field keeps its own chord:

```swift
CommandMenu("Node") {
    Button("Delete Node") { deleteNode() }
        .keyboardShortcutHint(KeyboardShortcut("d", modifiers: .control))
}
```

SwiftUI has no such modifier: a menu item there shows the key it binds.

**A key is named only where the terminal sends it.** A menu item's key column,
the list of shortcuts (F1) and the file panel's status bar leave out a chord the
terminal cannot send as itself — ⌃⇧S, which a legacy encoding sends as ⌃S, or a
chord the terminal keeps for a binding of its own, as Windows Terminal keeps ⌃,
⌃- and ⌥⇧- — since pressing it would do something else, or nothing. The chord
stays bound, for a person who has rebound the terminal's key. Where a command has
another key that does arrive, that one is named instead: Settings… shows F2,
undo ⌃Z, and ``RowShortcuts/hint(for:on:commandKey:)`` picks a list row's key
the same way. So bind a command to a key every terminal sends where you can
(``KeyboardShortcut/isDeliverableInTerminal``); a Control chord on a shifted or
punctuation key goes unnamed outside the kitty keyboard protocol.

A control of your own can name its other key with
``View/keyboardShortcutFallback(_:)-(KeyboardShortcut?)``. Both keys are bound,
and the fallback is named wherever the shortcut is not:

```swift
Button("Show Preview") { showsPreview.toggle() }
    .keyboardShortcut("p", modifiers: [.command, .shift])    // ⌃⇧P
    .keyboardShortcutFallback("p", modifiers: [.command, .option])   // ⌥⌃P
```

A `Button` or a `Toggle` takes it, an alert's buttons among them. A scene's
key has one too, ``Scene/keyboardShortcutFallback(_:)``, which Settings… and a
`Window`'s item in the Window menu name the same way.

## Framework Shortcuts

A few controls bind keys of their own, the way SwiftUI's built-in menu items do.
``NavigationSplitView`` binds SwiftUI's sidebar chords, View ▸ Show Sidebar
(⌃⌘S) and Toggle Sidebar (⌥⌘S). A terminal cannot report ⌘, so they go through
``EnvironmentValues/commandKey`` like any other ⌘ shortcut: <kbd>⌃S</kbd> and
<kbd>⌥⌃S</kbd> under the default `.control`, nothing under `.unavailable`.

| Chord | Default keys | Action |
|-------|--------------|--------|
| ⌃⌘S | ⌃S (0x13) | Toggle the sidebar of the split view that holds the focus, else the first on screen |
| ⌥⌘S | ⌃⌥S (ESC 0x13, where Option sends ESC) | The same |

They work wherever the focus is, but they are the framework's, not yours, so
everything of yours on the same keys comes first:

- A `.keyboardShortcut` on the same keys wins, wherever its button renders. Under
  `.control`, your ⌘S *is* ⌃S, so a Save button takes ⌃S and the split
  view keeps ⌃⌥S.
- An `onKeyEvent` handler that consumes the key wins.
- A focused control that uses the key wins: a sortable ``Table`` sorts on
  ⌃S. A `TextField`, a `TextEditor` and a `List` do not use it, so the chord
  works while typing. That holds for every framework shortcut, including the
  text controls' own editing chords against a framework default. Only your
  own shortcuts can take one of those, as the next section describes.

A `.disabled()` split view ignores them.

## Redrawing the Screen

TUI writes only the cells that changed since its last frame, judged against
its own record of what it drew, not against the terminal. Anything else that
writes to the terminal — another program writing to the same terminal, the
terminal's own Clear command, or the app's own `print` where TUI isn't keeping
it (`TUI_CAPTURE_OUTPUT=0`, or under a debugger) — leaves text TUI believes
isn't there, and it stays until those cells change. F5, or View ▸ Redraw in an
app with a menu bar, throws that record away and writes every row again on the
next frame, as resizing the window does. The output TUI keeps is in View ▸ Message Log.

Most full-screen programs redraw on ⌃L, but in TUI ⌃L reveals a list row's
swipe actions where the terminal doesn't report Shift on the arrows. F5 means
refresh in browsers, file managers and Windows, and none of TUI's other keys
use it. It's a default binding, so an app that binds F5 has it, and the menu
item then shows no key.

## The List of Shortcuts

F1 shows a sheet listing the keys in force right now, and needs nothing from
you. Each comes from what the framework already knows, under a heading:

| Heading | What's listed |
|---------|---------------|
| On This Screen | Each `.keyboardShortcut` on a button or toggle the page draws, by its label, then each `onKeyPress` given a `label` |
| Each menu's title | The menu bar's commands, the scene's own included |
| Status Bar | Its items, those of `.statusBarItems` among them |
| General | TUI's own keys: F1, F2 and F5; Tab and F7, and with Shift, which move the focus; ⇧F10 where the focused view has a contextual menu; ⇞ and ⇟ on a page that scrolls; ⇧← and ⇧→ in a table whose columns don't fit; F6 while a notification is up; the help keys where a view on the screen has help; F10 with a menu bar; and Escape, undo, redo and the quit key where neither a menu nor the status bar names them |

A command with several keys has one row, its main key first and a dim `|` between them: `⇥ | F7  Next Control`. So has a status bar item
named by a pair of keys, such as `"c|C"`. Two commands that only share a name have a row each.

"In force" is meant strictly. A disabled control isn't listed, though a menu shows
its key, dimmed, on its item. A key the page and
a menu both bind is listed as the page's, and a key appears once. Over a sheet or
an alert, the list is what that presentation answers to. A handler that hears
keys for itself, `onKeyPress` or `onKeyEvent`, isn't listed: it's a closure, and
nothing can ask it what it answers to. Unless you say: an `onKeyPress` on a key
or a set of keys takes a `label`, TUI's own parameter, and is then listed by its
keys and its label while its view is on the screen, whether or not that view
holds the focus.

```swift
Board()
    .focusable()
    .onKeyPress(keys: [.leftArrow, .rightArrow], phases: .all, label: Text("Steer")) { press in
        steer(press)
        return .handled
    }
    .onKeyPress("f", label: Text("Fire")) {
        fire()
        return .handled
    }
```

The list then has `← →  Steer` and `F  Fire` under On This Screen, the keys
spelled as a shortcut's are, a handler's keys side by side in one row. The
label defaults to `nil`, which is SwiftUI's call and lists nothing, so code
written for SwiftUI is unchanged. The `onKeyPress` on a set of characters, and
the one that hears any key, take no label: they name no key the list could
show. Give the keys you want listed a handler of their own.

The list is a bordered dialog, centred, its sections side by side in as many
columns as the window is wide enough for: each section kept whole, short ones
sharing a column. Where that is too tall for the window, a long section carries
on into the next column under its heading again ("Edit (cont.)") rather than
scroll. It never scrolls sideways; a list still too tall, as in a window too
narrow for two columns, scrolls downwards, by the arrow and paging keys. Escape,
F1 or Done takes it down, and the page's shortcuts don't fire while it's up.
The menu bar's Help ▸ Keyboard Shortcuts shows it too.

**F1 is yours if you bind it.** The list is a default binding, in the chain's last
layer, so anything of yours on F1 comes first: `onKeyPress`, `onKeyEvent`, a
status-bar item, or a `.keyboardShortcut`, which names F1 as SwiftUI source does,
by AppKit's scalar (`KeyEquivalent("\u{F704}")`). The Help menu's item still shows
the list, and no longer claims the key.

To turn it off, F1 and the menu item alike:

```swift
WindowGroup { EditorView() }
    .keyboardShortcutOverlayDisabled()
```

F1 was chosen over ⇧F1 and ⌃F1 because those don't reach an app everywhere: Apple
Terminal sends nothing for ⇧F1, and macOS keeps ⌃F1 by default.

## The Settings Panel

F2 opens a small panel of settings in every app, with a menu bar or without
one. Its tabs are the app's own settings first, from its ``Settings`` scene,
then TUI's, after a divider:

| Tab | What it holds |
|-----|---------------|
| Your app's | A `TabView` of `Tab`s in your `Settings` scene becomes one tab each, whether written there or as the body of a view of your own (`Settings { SettingsView() }`), and modifiers on it apply to each tab; any other content becomes one tab, named after the app |
| View | The palette, the border style and the control style, then Breathing Focus, Spell Out Keys, Focus Follows Pointer and Arrows Follow Layout |
| Accessibility | Differentiate Without Colour, Reduce Motion, Reduce Transparency and Increase Contrast |

```swift
@main
struct EditorApp: App {
    var body: some Scene {
        WindowGroup { EditorView() }
        Settings {
            TabView {
                Tab("General", systemImage: "gear") { GeneralSettings() }
                Tab("Editing", systemImage: "pencil") { EditingSettings() }
            }
        }
    }
}
```

Build your tabs from `Form`, `Section`, `Toggle`, `Picker` and `Stepper`, as
TUI's are, and they look alike. Your settings persist however you store them,
usually with `@AppStorage`. TUI's win for the rest of the run over the
system's settings, the `TUI_*` variables and your scene's modifiers, and are
kept for the program's next run, where those win over them; each has a box
before it saying whether this program keeps it, and **Settings for All
Programs…** turns TUI's tabs to the person's settings for every TUI program,
until **Done** (see <doc:StateManagement#Settings-for-This-Program-and-All-Programs>).
The menu bar's View menu offers everything in TUI's tabs, most of it in a
submenu for each group, and the two change the same choices, so they always agree: an app
may show a menu bar and no settings panel, or the other way round, and lose
nothing. A display option your scene states itself (a `.palette(_:)`, say) is
disabled in both, and the panel says why under it, unless you hand your state
to ``DisplayCommands``, whose bindings the panel then chooses into too. Settings are app-wide: nothing deeper in the
view tree adds to them.

The tab strip is a segmented control: ← and → move along it and Space
chooses. Tab moves into the tab, and the arrow and paging keys scroll a tab too
tall for the terminal while the strip stays put. Escape, F2 or Done closes it.
``EnvironmentValues/openSettings``, a ``SettingsLink`` and the menu bar's
Settings… open it too, and with a menu bar the View menu still offers the same
choices.

**F2 and ⌃, are yours if you bind them.** F2 is answered in the chain's last
layer, as F1 is, so anything of yours on it comes first; ⌃, is the `Settings`
scene's key, which a shortcut of your window's on the same chord comes before,
and which the scene's `.keyboardShortcut(_:)` moves. ⌃, arrives only where the
terminal speaks the kitty keyboard protocol, so the menu bar's Settings… and the
list of shortcuts name it only there, by the rule
``KeyboardShortcut/isDeliverableInTerminal`` states, and not on Windows Terminal,
which keeps ⌃, for its own settings; elsewhere both show F2, the key the person
can press instead. Move F2, or take it away, at the scene:

```swift
WindowGroup { EditorView() }
    .settingsPanelKey(.f3)      // or nil for no key: Settings… still opens it
```

**Hide or replace TUI's tabs** if you have reason to, each on its own:

```swift
WindowGroup { EditorView() }
    .builtInSettingsTab(.view, visibility: .hidden)
    .builtInSettingsTab(.accessibility) { MyAccessibilitySettings() }
```

To take away one setting rather than a tab, and what was saved for it with it,
name it: `.builtInSettings(excluding: [.palette])`. <doc:BuiltInSettings> lists
the settings, and says when not to.

These are app-wide, read from any scene; the `Settings` scene's statement wins,
then the window scenes' in the order you declare them. With no tab at all, F2
does nothing and the menu bar has no Settings….

F2 was chosen to sit beside F1, TUI's other key.

## The Menu Bar's Keys

A scene that declares commands (`.commands { … }`, TUICommands) has a menu
bar on the window's top row, and each command's `.keyboardShortcut` works
whether its menu is open or not. A shortcut your page registers on the same
keys comes first, as a window's key equivalent comes before the menu bar's, and
so does a handler of your page's that takes F10 (`onKeyEvent`, `onKeyPress`), or
a `.keyboardShortcut` of yours on F10 itself (`KeyEquivalent("\u{F70D}")`). Then
F10 runs yours, F1's list doesn't name F10 for the menu bar, and a click or ⌥ with
a title's letter opens a menu.

| Key | With every menu closed | With a menu open |
|-----|------------------------|------------------|
| F10 (fn-F10 on a Mac keyboard) | lights the first title, opening nothing: the bar mode, below | closes it |
| ⌥ and a title's letter | opens that menu | opens that menu instead |
| ← → | — | the menu before or after, round the ends; → on an item with a submenu opens the submenu, and ← in a submenu goes back to its item |
| ↑ ↓, Return, Escape | — | as in any pop-up menu: move, choose, close; ↑ on the first item goes back to the title |

A menu the keyboard opens highlights its first enabled item, passing over
disabled items and dividers, as macOS does; one the pointer opens highlights
nothing. ↑ on the first item goes back to the menu's title: the menu stays
open with nothing highlighted, ← and → step to the menus beside it with
nothing highlighted in them either, so an item with a submenu doesn't catch →,
and ↓ enters the menu at its first item (↑ at its last). A pop-up `Menu`, a
context menu and a submenu stop at their first item instead, as macOS's do.

In the bar mode the keyboard walks the titles with every menu closed, and each
title's letter is underlined. ← and → light the title before or after, round
the ends; ↓, ↑, Return and Space open the lit title's menu, its first enabled
item highlighted; and a title's letter opens its menu, without ⌥. Escape, F10 and
any other key leave the bar mode, and the page doesn't hear the key, unless it
is a Control chord: that goes on once the mode is gone, as it goes past an
open menu, so a command's shortcut fires and ⌃Q quits.

A title's letter is its first that no title before it has taken, and failing
that the next of its own; the app's menu, first in the bar, has none, and F10
reaches it.

A click on a title opens its menu too, and the titles are not in the Tab ring.
⌥ and a letter arrive only where the terminal sends Option as Meta, so they are
framework defaults: your own ⌥ shortcut on the letter wins, and a focused text
field keeps the ⌥ chords it edits with. While a modal holds the input, the bar
is inert and no command's key fires.

Where the titles are wider than the terminal, the menus that don't fit go in one
last menu, "More »", as its submenus. In a very narrow terminal every menu is in
it, and it's called "Menu »". You do nothing for it, and every key above works on
it: ← and → walk to it, and → and ← go in and out of the menus it holds. ⌥ and a
hidden menu's letter open it with that menu open inside, and a hidden menu's
shortcuts work as they always do.

## Available Keys

The ``Key`` enum defines all keys that TUI can recognize from terminal input:

### Character Keys

Any printable character is represented as `.character(Character)`:

```swift
.onKeyEvent(Key.from("x")) {
    // handle "x" key
}
```

Uppercase detection: when a capital letter is typed, the resulting ``KeyEvent`` has `shift: true` set automatically.

### Special Keys

| Key | Description |
|-----|-------------|
| `.escape` | Escape key |
| `.enter` | Enter / Return |
| `.tab` | Tab |
| `.backspace` | Backspace / Delete backward |
| `.delete` | Forward delete |
| `.space` | Space |
| `.paste(String)` | Bulk text from a bracketed terminal paste |

### Arrow Keys

| Key | Description |
|-----|-------------|
| `.up` | Arrow up |
| `.down` | Arrow down |
| `.left` | Arrow left |
| `.right` | Arrow right |

### Navigation Keys

| Key | Description |
|-----|-------------|
| `.home` | Home |
| `.end` | End |
| `.pageUp` | Page Up |
| `.pageDown` | Page Down |

### Function Keys

| Key | Description |
|-----|-------------|
| `.f1` … `.f12` | Function keys F1 through F12 |
| `.f13` … `.f20` | VT220's extra function keys; Apple Terminal also sends them for ⇧F5 … ⇧F12 |
| `.menu` | The PC keyboard's Menu key, reported only under the kitty keyboard protocol |

A ``KeyboardShortcut`` names one by AppKit's function-key scalars, as SwiftUI
source does: `KeyEquivalent("\u{F704}")` is F1, and so on up to F20 at U+F717.

## Key Events and Modifiers

A ``KeyEvent`` combines a ``Key`` with modifier flags:

```swift
public struct KeyEvent {
    public let key: Key
    public let ctrl: Bool     // Ctrl modifier
    public let alt: Bool      // Alt / Option modifier
    public let shift: Bool    // Shift modifier
    public let command: Bool  // ⌘, under the kitty keyboard protocol only
}
```

The terminal encodes modifiers differently from GUI frameworks:

- **⌃-letter**: Detected from ASCII control codes (0x01–0x1A). For example, `⌃C` produces byte `0x03`.
- **⌥-key**: Detected from ESC prefix sequences (`ESC` followed by the key byte). An `ESC` and another byte that arrive together are one chord: Escape and then a key pressed so fast they share one read arrive as the Option chord, and an `ESC` with a byte that names no key (⌃], a broken character) is no event, not Escape. NUL is ⌃Space, so `ESC NUL` is ⌃⌥Space.
- **Shift**: Only auto-detected for uppercase letters. The terminal does not send distinct shift codes for most keys.
- **⌘**: Never sent in the legacy encodings. Under the kitty keyboard protocol a ⌘ chord the terminal does not keep for itself arrives as the protocol's Super modifier, and reaches only `onKeyPress` handlers and the shortcuts that ask for a real ⌘ (``View/keyboardShortcutsMatchCommand(_:)``), never anything that matches a bare key: ⌘K types nothing into a field.

### A modified key does only what asks for it

A key held with Control or ⌘, or with Option on a key that types nothing, is a
chord. It does only what something asks for by that chord: an `onKeyPress`
handler, a `.keyboardShortcut` with those modifiers, or a control that binds
it, such as a field's ⌥← or a list's ⌃R. The focus system claims ⌃⇥ and
⌃⇧⇥, which move the focus as on a Mac. Nothing takes a chord for the plain
key.
So ⌃↩ and ⌥↩ press no default button and submit no field (a vertical field
puts in a line break for them, as on a Mac), ⌃Space toggles no
switch, ⌥↓ moves no focus, and ⌥⎋ closes no sheet. On a Mac, too, ⌃↩, ⌥↩
and ⌘↩ press no default button and submit no field.

```swift
Button("Send") { send() }
    .keyboardShortcut(.return, modifiers: .control)   // ⌃↩ sends
Button("OK") { save() }
    .keyboardShortcut(.defaultAction)                 // ↩ saves; ⌃↩ never does
```

Some keys are not chords:

- **Shift**, and **Option on Space or a character**, still type. Where the
  terminal reports the text a key typed, the field gets that text: ⇧Space is a
  zero-width non-joiner on a Persian layout, and ⌥Space a no-break space on
  many. Where it reports none, the key types itself.
- **Caps Lock** and the numeric keypad are states, not modifiers: Return with
  Caps Lock on is Return.
- **⌃M, ⌃J, ⌃H, ⌃I and ⌃[** are what a terminal's legacy encoding sends for
  Return, newline, Backspace, Tab and Escape, and they still act as those
  keys. A terminal that sends a plain Return for ⌃↩ sends Return, and TUI
  can't tell the difference.

## Key Symbols

Every key TUI names on screen — a menu row's shortcut column, the status
bar's keys and its undo and redo hints, the ``Shortcut`` constants — is named
by one formatter, the way a macOS menu names a key equivalent: the modifiers
in the order ⌃ ⌥ ⇧ ⌘ (Control, Option, Shift, Command), then the key, a
letter in upper case. ``KeyboardShortcut/displayString`` is that name for a
shortcut, `KeyEvent.displayString` for a key as it arrived, and
``EventModifiers/displayString`` for a set of modifiers alone:

| Shortcut | Shown |
|----------|-------|
| `KeyboardShortcut("s", modifiers: .control)` | `⌃S` |
| `KeyboardShortcut("z", modifiers: [.control, .shift])` | `⌃⇧Z` |
| `KeyboardShortcut("Z", modifiers: .control)` | `⌃⇧Z` — an upper-case key is its Shift chord |
| `KeyboardShortcut("?", modifiers: .option)` | `⌥?` — punctuation as typed, with no ⇧ |
| `KeyboardShortcut(.upArrow, modifiers: .option)` | `⌥↑` |
| `KeyboardShortcut(.tab, modifiers: .shift)` | `⇧⇥` |

The keys that type nothing are macOS's symbols for them: ⎋ Escape, ↩ Return,
⇥ Tab, ⌫ Delete (backspace), ⌦ Forward Delete, ← → ↑ ↓, ↖ Home, ↘ End, ⇞ Page
Up, ⇟ Page Down. The function keys are `F1`…`F20`, and the space bar is named
in the app's language, as macOS names it: `Space`, `Leertaste`, `Espace`.
Command (⌘) is shown only by a shortcut that still holds it once
``EnvironmentValues/commandKey`` has resolved it, which is to say never under
the default: ⌘S is shown as the `⌃S` that fires it.

The status bar is the one place a letter is written otherwise. In the bar an
upper-case letter means Shift — an item on `"N"` is Shift-N — so the undo and
redo hints write a letter held with nothing but Shift in the case it types,
as the bar's own items are written: a redo on a bare u reads `u redo`, and one
on Shift-U `U redo`. A chord with ⌃, ⌥ or ⌘ in it is written as a menu
writes it there too (`⌃Z`, `⌃⇧Z`).

The symbols are drawn in the terminal's font. For a font with no glyph for
them, the user sets `TUI_KEY_SYMBOLS=0`, or the app asks with
`.keyNotation(.spelledOut)` on its scene, and the status bar and a menu's
shortcut column write the keys' names instead: `Ctrl-Shift-Z`, `Esc`,
`Shift-Tab` (see ``KeyNotation``). Text of your own that names a key follows
the same choice through ``KeyNotation/spelling(_:)``, which keeps a joiner
the text already has — `⇧-click` is `Shift-click`, `⌃+C` is `Ctrl+C` — and
joins a minus that is the key like any other key: `⌃-` is `Ctrl--`.

```swift
@Environment(\.keyNotation) private var keyNotation

var body: some View {
    Text("Save: " + keyNotation.spelling(save.displayString))
}
```

## How a Key Finds Its Handler

You rarely need the details of this section. They matter when two things want the same key.

TUI uses a layered event dispatch system. When a key is pressed, it passes through up to five main layers. The first layer that consumes the event wins: remaining layers are skipped. Layer 0 (text input) and Layer 3 (focus system) are mutually exclusive: when a text input element is focused, Layer 0 runs and Layer 3 is skipped. The one key Layer 0 does not offer the focused text control is an Emacs editing chord your own `.keyboardShortcut` is on; see <doc:KeyboardShortcuts#Your-Shortcuts-and-the-Editing-Chords>. A chord goes through the same layers, but only what binds it by its chord takes it; see <doc:KeyboardShortcuts#A-modified-key-does-only-what-asks-for-it>.

Before any of them comes the **focus path**: SwiftUI's `onKeyPress` handlers on the views that contain the focused control, asked outermost first. They come even before a focused text input, as they do in SwiftUI, which is safe only because they are focus-gated; see <doc:KeyboardShortcuts#Responding-to-Key-Presses>.

Four additional stages refine the layer sequence. When an open drop-down (e.g. a ``Picker`` menu) has claimed Escape for the frame, ESC is pre-routed through the focus system *before* Layer 1, so the surface closes instead of a page-level handler firing. Layer 0.5 then offers the key to a drag in flight, which is how you scroll to an off-screen destination without letting go — it has to beat every layer below, all of which would otherwise spend the key on the focused control. Layer 2.5 offers a typed character to an open pop-up menu's type select, which moves the highlight to the row whose title it starts. And between Layer 3 and Layer 4, a shortcut stage (Layer 3.5) fires your `.keyboardShortcut`s — the default button on Return and the cancel button on Escape, à la SwiftUI's `.keyboardShortcut(.defaultAction)` / `.keyboardShortcut(.cancelAction)`, and any other key equivalent on its key — when the focused control let the key fall through. An arrow the focused control let go reaches a shortcut on it before the focus system moves the focus with it: `Button("Next") { … }.keyboardShortcut(.rightArrow)` fires on its key, bare or with any modifier, Shift included. So does a shortcut on F7 or ⇧F7, which move the focus only where the app binds neither, and one on Page Up, Page Down, Home or End, which scroll the page only where the app doesn't bind them. And a chord one of TUI's focused controls binds, a list's ⌃A or a table's ⌃S, goes to your shortcut on it rather than to the control (<doc:KeyboardShortcuts#Your-Shortcuts-and-the-Editing-Chords>).

@Image(source: "keyboard-event-dispatch.svg", alt: "Flowchart of the keyboard dispatch: a hasTextInputFocus check gates Layer 0 (Text Input via focusManager.dispatchKeyEvent for TextField/SecureField/TextEditor), except that an editing chord the focused control gives up to an app shortcut registered on it skips Layer 0 and continues down the chain. Without text focus, an ESC-claimed-by-an-open-surface check pre-routes Escape through the focus system so an open drop-down closes before any page-level handler; otherwise Escape goes to the exit command (.onExitCommand) of a view holding the focus. Layer 0.5 Drag Navigators (while a drag is in flight, arrows and paging scroll whatever the pointer is over). Layer 1 Status Bar Items (statusBar.handleKeyEvent). Layer 2 View Handlers (keyEventDispatcher.dispatch, deepest view first; .refreshable offers ⌃R to the focused control before it refreshes; the refresh, F10 for the menu bar, F6 for the toasts and Escape going back in a NavigationStack or closing a window let a key go to an app shortcut on it). Layer 2.5, not drawn: an open menu's type select. A second hasTextInputFocus check skips Layer 3 if text input was focused. Layer 3 Focus System (focusManager.dispatchKeyEvent: focused element delegation, Tab/Shift+Tab, arrow key and paging fallback; an app's shortcut on the key goes first, a chord the focused control binds included). Layer 3.5 Semantic Shortcuts (Return fires the default button, Escape the cancel button, and a key-equivalent .keyboardShortcut fires on its key). Layer 4 Default Bindings (⌃Q quit always, undo and redo, the ⌃Z suspend, F1's list of shortcuts and the tooltip help key; t theme and a appearance gated while a modal grabs input). Unmatched events ring the terminal's bell.")

`⌃C` is an ordinary key here. A terminal normally turns it into SIGINT, but TUI's raw mode switches that off, so it reaches these layers as `c` held with Control like any other chord, and anything of yours can bind it: a ⌘C shortcut under the default ``EnvironmentValues/commandKey``, or ``QuitShortcut/ctrlC``. Where nothing does, it goes nowhere. `⌃Z` arrives the same way, and Layer 4 suspends the app on it only when nothing earlier claimed it (see <doc:KeyboardShortcuts#Default-Bindings>).

## Topics

### Input Types

- ``Key``
- ``KeyEvent``
- ``KeyNotation``
- ``QuitBehavior``

### Focus

- ``FocusReference``
- ``Focusable``

## See Also

- <doc:FocusSystem>
- <doc:StatusBarGuide>
- <doc:MouseAndGestures>
