# Terminal Support

See what works in which terminal, test your own, and know what to do about tmux and ssh.

## Overview

Your app runs in any modern terminal, with the same code. Terminals don't all have the same abilities, so TUI works out what each can do when your app starts, and uses the best it can. Most of the time, you don't need to do anything.

This page is for when you want to know what your users will see.

## What differs between terminals

| Terminal | Mouse | Pictures in real pixels | Keyboard protocol | Colours |
|---|---|---|---|---|
| Ghostty | Yes | Yes | Yes | Millions |
| iTerm2 | Yes, see below | Yes | Yes | Millions |
| Warp | Yes | Yes, whole pictures only | Yes | Millions |
| Apple's Terminal | Yes, see below | No, text characters | No | 256 |
| GNOME Terminal | Yes | No, text characters | No | Millions |
| Windows Terminal | Yes | Yes, through Sixel | Yes, from version 1.25 | Millions |
| The Windows console (conhost) | Yes | No, text characters | No | Millions |
| tmux | Passed on | No, text characters | No | Millions |
| A web browser, through xterm.js | Yes | No, text characters | Yes | Millions |

- **Mouse** means clicks, drags and the scroll wheel. Every control also works from the keyboard, so nothing depends on it.
- **Pictures** are drawn in real pixels where the terminal has the Kitty graphics protocol or, failing that, Sixel, and as coloured text characters everywhere else. Either way, an ``Image`` takes up the same cells.
- **Keyboard protocol** is the Kitty keyboard protocol, a newer way for a terminal to report keys. With it, an app can tell Control-I from Tab and Control-Shift-Z from Control-Z, and hear a key being released. Without it, those keys arrive looking the same, so a shortcut on one of them may never fire.
- **Colours** that a terminal can't show are replaced by the nearest it can. Fine gradients show steps at 256 colours.
- **A web browser** is the terminal of a WebAssembly build of your app, on a page that TUI provides: see <doc:RunningInABrowser>.
- **Windows Terminal and the Windows console** are where an app built for Windows runs: <doc:RunningOnWindows> says what else differs on Windows, from the keys Windows Terminal keeps for itself to the mouse.

Two terminals keep some of the mouse for themselves:

- **iTerm2** opens its own menu on a right-click unless you change that in its Pointer settings. A ``View/contextMenu(menuItems:)`` also opens on a Control-click for this reason.
- **Apple's Terminal** scrolls its own history on Shift and the scroll wheel, so an app never sees it. Use a trackpad's sideways swipe to scroll sideways.

The Windows console, the window a program opens where Windows Terminal isn't the default, is the oldest of these, and does less:

- **Emoji are monochrome**, and a family or a skin tone is drawn as its parts, side by side. TUI lays them out that way there, so nothing after them moves.
- **Key symbols are spelled out**, `Ctrl-Q` rather than `⌃Q`, because none of the fonts it offers has them.
- **Arrows are an older shape** in Consolas, which has no `◀` or `▶`: a stepper's and a slider's are `◄` and `►`. In a font that has them, Cascadia Mono among them, they're drawn as everywhere else.
- **Shapes are coarser** in its default font, Consolas, which has none of the quarter blocks that shapes and canvases are drawn with. TUI asks the console which font it is using, and where it has none of them it rounds a shape's corners in whole cells and draws a canvas in half blocks. Choose Cascadia Mono in the window's Properties, under Font, for the finer shapes: TUI notices the change and redraws. A ``CanvasGrain/quadrants`` canvas or a ``SpinnerStyle/blockWedge`` spinner still draws in quarter blocks, which show as boxes in Consolas.

A few more things depend on the terminal, and fall back quietly where it can't:

- **Notifications.** A toast is drawn in the app, in every terminal. One posted to the desktop as well (<doc:Presentation#Notifications>) goes through the terminal where it posts notifications. Where it doesn't, this machine posts it itself, with `osascript` on macOS or `notify-send` on Linux, but only when TUI can tell you're at this machine, so never over ssh, or under tmux attached from elsewhere. `TUI_NOTIFICATIONS` and `TUI_SYSTEM_NOTIFICATIONS` change that. On Windows neither terminal posts one and there's nothing for the machine to post it with, so it's the toast alone.
- **Progress.** A ``View/terminalProgress(_:)`` report shows in the terminal's own tab or window where the terminal has a place for it. `TUI_PROGRESS` turns that off or on.
- **The pointer's shape.** ``View/pointerStyle(_:)``, and the I-beam over a text field, change the pointer where the terminal lets an app do so. `TUI_POINTER_SHAPES` turns that off or on.

<doc:EnvironmentVariables> describes each variable.

A terminal that isn't in the table will probably work well too. TUI asks each terminal at launch whether it has pictures and the keyboard protocol, so those two follow whatever it can do. It also asks a terminal it knows can be asked safely which of its modes it recognises, such as synchronised output, and takes it at its word unless TUI has seen that terminal answer wrongly; `TerminalClientQuirks` shows the answers.

Some terminals TUI hasn't tested itself, such as foot, kitty, Alacritty, Konsole and xterm, are described by other projects that have. TUI recognises those, and takes from what they say only the underline shapes and colours, where it judged their tests sound. It treats them otherwise as any terminal it can't name, fixing nothing it hasn't seen go wrong itself. `TerminalClientQuirks` shows such a terminal as known second hand. A few more, Contour, Rio, Tabby and WezTerm, TUI has asked its own questions of but not yet watched draw: it names them, and fixes nothing there either.

## Test your terminal

To see what your terminal can do, run the demo app from a checkout of TUI:

```
git clone https://github.com/wadetregaskis/TUI.git
cd TUI
swift run Example
```

Then go through these in the demo, or in your own app:

1. Click a button and turn the scroll wheel over a list. If nothing happens, see <doc:Troubleshooting>.
2. Open a page with a picture. A smooth photo means real pixels. Visible blocks of colour mean text characters.
3. Press Option-Left in a text field. If the caret doesn't jump a word, see "Option keys" below.
4. Check that borders line up and emoji don't push the text after them out of place.

`swift run TerminalClientQuirks`, also in the checkout, shows which terminal TUI thinks it's in, and how it worked that out.

Your app can ask the same questions at runtime, through ``EnvironmentValues/terminalCapabilities``:

```swift
struct PictureNote: View {
    @Environment(\.terminalCapabilities) private var terminal

    var body: some View {
        if terminal.status(of: .pictures) == .unsupported {
            Text("Pictures are drawn in text characters here.")
        }
    }
}
```

A feature can be supported, unsupported or undetermined. Undetermined means that nobody has found out yet, so don't tell someone their terminal can't do it.

## Option keys

Most Mac terminals type a special character when you press Option with a letter, unless you tell them not to. So Option-Left, Option-Backspace and the other Option shortcuts that text controls use can need a setting in the terminal:

- **Apple's Terminal:** turn on **Use Option as Meta Key** in Settings → Profiles → Keyboard.
- **iTerm2:** set the Option key to **Esc+** in the profile's Keys settings.

If your app has shortcuts of its own, prefer Control, which reaches the app in every terminal.

## tmux

TUI works under tmux with no settings. It recognises tmux and draws correctly for it. A few things differ from running directly in the terminal:

- **Mouse:** clicks, drags and the wheel reach the app, with tmux's `mouse` option on or off. If they don't, see <doc:Troubleshooting>.
- **Pictures:** they're always drawn in text characters, because tmux doesn't pass real pixels on.
- **Image sizes:** tmux doesn't say how big a cell is, so an image that isn't `.resizable()` fits the space it's offered, rather than taking its natural size. Write `.resizable().scaledToFit()` and give it a frame to look the same everywhere.
- **Keyboard protocol:** it's off, so the keys it would tell apart arrive looking the same.
- **Clipboard:** for a copy to reach your computer's clipboard, add `set -g set-clipboard on` to your `tmux.conf`. At tmux's default setting, the terminal's clipboard isn't written.

## ssh

Over ssh, your app runs on the remote machine and draws in the terminal in front of you. Most things work as they do locally, but remember which machine is which:

- **Files:** ``View/fileImporter(isPresented:allowedContentTypes:onCompletion:)`` and its relatives browse the remote machine.
- **Clipboard:** a copy reaches your computer's clipboard only if your terminal accepts it through the terminal connection. When it can't, the status bar says so.
- **Colours:** ssh passes on `TERM` but not `COLORTERM`, so an app may use fewer colours than your terminal has. If colours look coarse, set `COLORTERM=truecolor` on the remote machine.
- **Which terminal it is:** ssh doesn't pass on `TERM_PROGRAM` either. TUI asks the terminal itself, as it does at every launch, which identifies the terminals in the table above. If emoji or borders still look out of line, name it yourself: `TUI_TERM_PROGRAM=ghostty`.

## Advanced: overriding what TUI decides

Environment variables settle a question without asking the terminal. Set them when running the app, or in a shell profile. They're mostly useful for checking how your app looks somewhere else:

```
TUI_GRAPHICS=0 swift run MyApp
```

That draws pictures in text characters. `TUI_TERM_PROGRAM=ghostty` says which terminal this is, and `NO_COLOR=1` takes out the colour. <doc:EnvironmentVariables> lists them all, and says which setting wins when your code says something different.

To turn off real pixels for part of an app, because a blocky look is part of the design, write `.terminalGraphics(false)` around those views. For the whole app, write `.environment(\.terminalGraphics, false)` on the scene. Either covers images, gradients, canvases and the hairlines between a list's rows.

## Without colour

An app draws without colour under `NO_COLOR`, among others, and where the terminal has none.

Without colour, a control says with an attribute what it would have said in colour. The focus is reverse video, on a button's face, a checkbox's label, a slider's arrows or a list's cursor row, and a scroll bar's thumb turns solid. Disabled is faint, and so is a text field's prompt. Nothing breathes except a text cursor's blink and a list's cursor row, so a focused control doesn't wake the app, and an indeterminate `ProgressView` that only changes colour sweeps instead. A gradient drawn as a picture goes back to cells and a list's hairlines go, since each is a colour sent as a picture. An ``Image`` keeps its pixels where the terminal draws pictures, since it's the app's content rather than its colouring. In text characters it's drawn in shades, without colour.

The same cues are drawn over the colours when the person asks for cues that don't rest on colour alone: macOS's Differentiate without colour, read when they're at the machine the app runs on, `TUI_DIFFERENTIATE_WITHOUT_COLOR=1`, or View ▸ Differentiate Without Colour in an app with a menu bar, which wins over both until the app quits. The focus is then reverse video and a disabled control faint at any colour depth, a `Table` marks its selected rows with `●`, a radio button keeps its `●` for the selected option, and a circular `Gauge` draws the lit part of its ring in heavy lines. Your own views can read the same setting as `accessibilityDifferentiateWithoutColor`.

## See Also

- <doc:EnvironmentVariables>
- <doc:RunningInABrowser>
- <doc:RunningOnWindows>
- <doc:MouseAndGestures>
- <doc:KeyboardShortcuts>
- ``TerminalCapabilities``
- ``ColorDepth``
