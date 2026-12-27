# TUI's Own Settings

What a person can change in every TUI app, and how to keep a setting out of yours.

## Overview

Every app has a settings panel, on F2, with or without a `Settings` scene of its own. After your tabs come TUI's four:
View, Input, Scrolling and Accessibility. The menu bar's View menu offers the same settings, for an app that has one.
They're for the person running the app: how the text cursor looks, how far the wheel scrolls, whether things move.

You don't have to do anything for them to work. A change takes effect at once and is saved, for this app or for every
TUI app the person runs. What your code states still wins over what was saved, so an app that has made up its mind looks
as you meant it to, until someone changes it while it's running.

This article covers the settings panel, lists TUI's built-in settings, and explains how to exclude or replace them.
<doc:StateManagement#Settings-for-This-Program-and-All-Programs> says which value wins when several places disagree, and
where settings are kept.

## The Settings Panel

F2 opens the settings panel in every app, with or without a menu bar. ``EnvironmentValues/openSettings``, a
``SettingsLink`` and the menu bar's Settings… item open it too.

### Adding your app's tabs

Declare a ``Settings`` scene to put your app's own tabs first, before a divider and TUI's four tabs (View, Input,
Scrolling and Accessibility). A `TabView` of `Tab`s becomes one tab each — whether written directly in `Settings` or in
a view's body (`Settings { SettingsView() }`), with modifiers on it applying to each tab. Any other content becomes a
single tab named after the app:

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

Build your tabs from `Form`, `Section`, `Toggle`, `Picker` and `Stepper`, as TUI's are, and they look alike. Your
settings persist however you store them, usually with `@AppStorage`. Settings are app-wide: nothing deeper in the view
tree adds to them.

### Persistence and the View menu

TUI's built-in settings win for the rest of the run over the system's settings, the `TUI_*` variables and your scene's
modifiers, and are kept for the program's next run, where those win over them. Each setting has a box before it saying
whether this program keeps it, and **Settings for All Programs…** switches TUI's tabs to the person's settings for every
TUI program, until **Done** (see <doc:StateManagement#Settings-for-This-Program-and-All-Programs>).

The menu bar's View menu offers everything in TUI's tabs, most of it in a submenu for each group, and the two change the
same choices so they always agree: an app may show a menu bar and no settings panel, or the other way round, and lose
nothing. A display option your scene states itself (such as `.palette(_:)`) is disabled in both, and the panel says why
underneath it, unless you hand your state to ``DisplayCommands``, whose bindings the panel then writes into too.

### Navigation

The tab strip is a segmented control: ← and → move along it and Space chooses. Tab moves into the active tab, and the
arrow and paging keys scroll a tab too tall for the terminal while the strip stays put. Escape, F2 or Done closes the
panel.

### Panel shortcut precedence

**F2 and ⌃, are yours if you bind them.** F2 is answered in the event chain's last layer (as F1 is; see
<doc:KeyboardShortcuts#Framework-Shortcuts>), so anything of yours on it comes first. `⌃,` is the `Settings` scene's
key, which a shortcut of your window's on the same chord comes before, and which the scene's `.keyboardShortcut(_:)`
moves. `⌃,` arrives only where the terminal speaks the kitty keyboard protocol and never on Windows Terminal (which
keeps `⌃,` for its own settings), so the menu bar's Settings… and the F1 shortcut list name `⌃,` only there (by
``KeyboardShortcut/isDeliverableInTerminal``) and show F2 elsewhere.

Move F2, or remove it, at the scene:

```swift
WindowGroup { EditorView() }
    .settingsPanelKey(.f3)      // or nil for no key: Settings… still opens it
```

## The Settings

Each has a name in the settings files, which is also the name it's kept under for one app, after `TUISettings.`. The
values are written as they are in `defaults.json`, the default first. A number may be anything in its range: the panel
offers a few that suit most people, and shows one you've written by hand among them.

### View

| Setting | Name in the file | Values |
|---|---|---|
| Palette | `palette` | `"green"`, `"amber"`, `"red"`, `"violet"`, `"blue"`, `"white"`, or another built-in ``Palette``'s `id` |
| Border Style | `borderStyle` | `"rounded"`, `"line"`, `"doubleLine"`, `"heavy"`, `"braille"`, `"braille2"`, `"block"`, `"blank"` |
| Control Style | `controlStyle` | `"automatic"`, `"block"`, `"lines"`, `"braille"` to `"braille4"`, `"blank"` |
| Show Tooltips | `tooltipTrigger` | `"automatic"` (on hover), `"onFocus"` (on hover, and on the control with the focus), `"never"` |
| Tooltips: Delay | `tooltipDelay` | `0.6` seconds. 0 to 60 |
| Tooltips: Show Them In | `tooltipStyle` | `"popover"` (a bubble), `"statusBar"` |
| High-Resolution Pictures | `pictures` | `true`. `false` draws pictures in characters, even where the terminal has pixels |
| Links the Terminal Can Open | `terminalLinks` | `true`. `false` leaves links to the app: the terminal isn't told of them |
| Alert Sound | `alertSound` | `true`. `false` never rings the terminal's bell |
| Desktop Notifications | `desktopNotifications` | `true`. `false` shows them in the app only. A request for attention rings the bell |

### Input

| Setting | Name in the file | Values |
|---|---|---|
| Text Cursor: Shape | `textCursorShape` | `"block"`, `"bar"`, `"underscore"` |
| Text Cursor: Animation | `textCursorAnimation` | `"pulse"`, `"blink"`, `"none"` |
| Text Cursor: Speed | `textCursorSpeed` | `1`. 0.1 to 10 times as fast |
| Breathing Focus | `focusBreathing` | `true`. `false` keeps the highlight on the focused control still |
| Breathing Speed | `focusBreathingSpeed` | `1`. 0.1 to 10 times as fast |
| Spell Out Keys | `spelledOutKeys` | `false`. `true` writes Ctrl-Shift-Z, not symbols |
| Focus Follows Pointer | `focusFollowsPointer` | `false`, `true` |
| Arrows Follow Layout | `arrowsFollowLayout` | `false`. With `true`, an arrow key goes to the nearest control that way |
| Double-Click Within | `doubleClickInterval` | `0.4` seconds, or the computer's own setting. 0.1 to 5 |
| Spring-Loading Delay | `springLoadingDelay` | `0.5` seconds, or the computer's own setting. 0.1 to 10 |

### Scrolling

| Setting | Name in the file | Values |
|---|---|---|
| Show Scroll Bars | `scrollBarsShown` | `"whenNeeded"` (beside the content, while there's more), `"onHoverOrFocus"`, `"always"`, `"never"` |
| Show Them As | `scrollIndicatorStyle` | `"scrollbar"`, `"text"` (lines saying how much more there is) |
| Click in Scroll Bar Goes To | `scrollBarClick` | `"page"` (the next page, towards the click), `"jump"` (the spot clicked) |
| Wide Scroll Bars | `wideScrollBars` | `false`. `true` makes them two cells wide, an easier target |
| Scroller Shows How Much Is Visible | `proportionalScrollThumb` | `true`. `false` keeps the scroller one cell long |
| Arrow Buttons | `scrollBarArrows` | `"single"` (one at each end), `"none"`, `"double"` (both at each end) |
| Lines for Each Wheel Step | `wheelScrollLines` | `3`. 1 to 50 |
| Smooth Scrolling with Keys | `smoothKeyScrolling` | `false`. With `true`, Page Down and the rest glide |

### Accessibility

| Setting | Name in the file | Values |
|---|---|---|
| Differentiate Without Colour | `differentiateWithoutColor` | The computer's own setting, else `false` |
| Reduce Motion | `reduceMotion` | As above |
| Reduce Transparency | `reduceTransparency` | As above |
| Increase Contrast | `increaseContrast` | As above |
| Terminal Cursor Follows Focus | `textCursorFollowsFocus` | `"off"`, `"shown"`, `"hidden"` (moved there, but not drawn): for a screen reader or a magnifier |

**Restore Defaults**, at the foot of each tab, gives back what that tab has set for this app. What's set for all programs
stays, and shows again.

## Leaving a Setting Out

Now and then a setting doesn't suit an app. A game drawn for one palette looks wrong in another, and a drawing app may
need the wheel for something else. Leave it out by name:

```swift
@main
struct MazeApp: App {
    var body: some Scene {
        WindowGroup { MazeView() }
            .builtInSettings(excluding: [.palette, .borderStyle, .wheelScrollLines])
    }
}
```

An excluded setting isn't in the panel, nor in the View menu. What someone saved for it, in this app or for all programs,
isn't used here either, so your app looks the way you left it for everyone. Nothing they saved is lost: other apps still
use it, and so does yours if a later version offers the setting again.

Two things aren't the person's saved settings, and still count: a `TUI_*` variable set for the launch, and the computer's
own setting, such as Reduce Motion in System Settings.

``BuiltInSetting`` has a name for each setting above (matching its name in the file, except `.highResolutionPictures` for `pictures`), and will have more as TUI adds settings. New ones are offered in
your app unless you leave them out. The statement is for the whole app, whichever scene makes it, and several add up.

### Hiding or replacing TUI's tabs

To hide or replace a whole built-in tab, use ``Scene/builtInSettingsTab(_:visibility:)`` or
``Scene/builtInSettingsTab(_:content:)`` on each tab you want to change:

```swift
WindowGroup { EditorView() }
    .builtInSettingsTab(.view, visibility: .hidden)
    .builtInSettingsTab(.accessibility) { MyAccessibilitySettings() }
```

Hiding a tab only removes it from the panel: what was saved still applies. (Use `.builtInSettings(excluding:)` when you
also want to ignore saved values for a specific setting.)

Tab visibility and replacement modifiers are app-wide, read from any scene: the `Settings` scene's statement wins, then
the window scenes' in the order you declare them. With no tabs at all, F2 does nothing and the menu bar has no
Settings….

> Important: Think twice before you leave out a setting that helps someone use your app at all: anything in the
> Accessibility tab, and Wide Scroll Bars, Breathing Focus, Spell Out Keys, Double-Click Within and the text cursor's
> shape and animation. A person who can't tell your colours apart, or who feels ill when things move, can't work around it.
> If the setting shows up a fault in your app, mend the fault. Leave the setting out only where it truly can't apply, such
> as Reduce Transparency in an app that has nothing see-through.

## Reading a Setting

A setting reaches your views as the environment value it changes, so a control of your own can follow it as TUI's do:
``EnvironmentValues/accessibilityReduceMotion``, ``EnvironmentValues/scrollbarClickBehavior``,
``EnvironmentValues/textCursorStyle``, ``EnvironmentValues/tooltipDelay``. A view that sets the value for its own part of
the app, with `.textCursor(.bar)` say, decides it there.

## Topics

- ``Settings``
- ``SettingsLink``
- ``EnvironmentValues/openSettings``
- ``Scene/settingsPanelKey(_:)``
- ``DisplayCommands``
- ``BuiltInSetting``
- ``Scene/builtInSettings(excluding:)``
- ``BuiltInSettingsTab``
- ``Scene/builtInSettingsTab(_:visibility:)``
- ``Scene/builtInSettingsTab(_:content:)``
