# Inside the App Lifecycle

> For TUI's developers. This page was a DocC article until 2026-12-07, when the owner moved the material on TUI's internals out of the user documentation (ruling D8, 2026-12-06). What an app author needs from it is in the public articles: [Scenes, Phases and Quitting](<../../Sources/TUI/TUI.docc/Articles/ScenesAndQuitting.md>) and [Keyboard Shortcuts](<../../Sources/TUI/TUI.docc/Articles/KeyboardShortcuts.md>).

How TUI starts an app, runs its loop, handles signals and keys, and shuts it down.

## Overview

This page describes what the framework does for you. You don't need it to write an app: [Scenes, Phases and Quitting](<../../Sources/TUI/TUI.docc/Articles/ScenesAndQuitting.md>) has
what you do need.

What you'll see: the app takes over the whole terminal while it runs, and puts it back as it was when it quits, or
when you suspend it with Control-Z (on macOS and Linux; Windows has no suspending). Control-Q quits, and Control-\\
asks first, or quits an app that has stopped responding. Everything below is how that works, for contributors and
the curious. Windows does the same things by its own means, which "On Windows", below, sets out.

## Starting Up

`App.main()` makes an instance of your app with its parameterless `init()`, creates an internal `AppRunner` that owns all the subsystems, and calls `run()` to enter the main loop:

```
@main → App.main() → Self() → AppRunner → run()
```

### Subsystem Initialisation

`AppRunner.init()` creates and wires the core subsystems: Terminal, AppState, StatusBarState, FocusManager, TUIContext (containing LifecycleManager, KeyEventDispatcher, PreferenceStorage, StateStorage, and RenderCache, and holding the AppState, which is the app's own — there is no process-wide one), and two ThemeManagers (palette and appearance). `run()` then creates the remaining runtime components: InputHandler, RenderLoop, and CursorTimer (50 ms) — the one animation timer, behind two clocks: the focus-relative one the cursor's blink and every focus indicator's breath read, and the monotonic one every spinner and indeterminate bar reads.

![Diagram showing subsystem initialization: @main calls App.main(), which creates the app instance via Self(), then AppRunner.init() creates Terminal, AppState, StatusBarState, WindowChromeState, FocusManager, TUIContext with 5 children (LifecycleManager, KeyEventDispatcher, PreferenceStorage, StateStorage, RenderCache), and two ThemeManagers.](<Diagrams/lifecycle-subsystem-init.svg>)

![Diagram showing run() creating InputHandler, RenderLoop, and CursorTimer (50ms).](<Diagrams/lifecycle-run-creates.svg>)

The `AppRunner` is the sole owner of all subsystems. Dependencies flow through constructor injection and `RenderContext`.

## Terminal Setup

Before any of this, the app checks it has a terminal to draw on: `App.main()` asks `App.runWithoutTerminal(_:)` what to do instead when stdout or stdin isn't a terminal, or `TERM` is `dumb`. By default that prints one line to stderr and exits with status 1, before the app is created and with nothing sent to the terminal. See "Running Without a Terminal" in [Scenes, Phases and Quitting](<../../Sources/TUI/TUI.docc/Articles/ScenesAndQuitting.md>). WebAssembly skips the check: its stdio is no terminal to `isatty`, whatever its host draws with.

Before the main loop starts, `run()` prepares the terminal:

| Step | What | Why |
|------|------|-----|
| 1 | Arm the signal sources | Observe SIGINT and SIGTERM (`kill`), resize (SIGWINCH) and job control (SIGTSTP / SIGCONT), and ignore SIGPIPE |
| 2 | Enter alternate screen | Preserve the user's existing terminal content |
| 3 | Hide cursor | Avoid cursor flicker during rendering |
| 4 | Enable raw mode | Disable line buffering and echo, and every signal character but the quit key, ⌃\\; turn on bracketed paste (so a paste arrives as one piece) and focus reports (mode 1004, which the scene phase follows) |
| 4a | Ask the terminal what it is and what it can do | Name the host where the environment did not, then ask whether it draws pictures, how many pixels make a point, and what colours it paints (its foreground, background and, outside tmux, its sixteen ANSI colours), so the first frame is drawn with them |
| 4b | Ask about the kitty keyboard protocol | Where the terminal speaks it, push its flags, so key releases, repeats, modifier keys alone, Caps Lock and the keypad are reported (`EnvironmentValues.terminalCapabilities`' keyboard features); one round trip where it does not |
| 4c | Start reading the machine's settings | Reduce Motion and the other accessibility settings, read again each time the terminal regains the focus; under tmux, install hooks so a client attaching or changing its theme is noticed |
| 4d | Turn on mouse tracking | Standard tracking to start with, so clicks are reported from the first frame; from then on each frame applies what the scene's `MouseSupport` and its views ask for |
| 5 | Register state observer | `AppState` changes set `appState.needsRender` and `wake()` the loop, once a pass however many there are (`RenderRequestWake`) |
| 6 | Register focus observer | Focus changes restart the breath (so the newly focused control is at its brightest) and trigger re-renders |
| 7 | Prepare the animation clock | CursorTimer (50 ms), started on demand only while a rendered frame consumes it |
| 8 | Render first frame | Show the initial UI immediately |

### Raw Mode

In raw mode, the terminal delivers every keystroke immediately without waiting for Enter. TUI configures:

- **No echo**: typed characters are not displayed
- **No canonical mode**: input is byte-by-byte, not line-by-line
- **Every signal character off but the quit key**: ⌃C and ⌃Z arrive as keys, not as SIGINT and SIGTSTP. ⌃C copies a selection, and goes nowhere unless something of the app's takes it; ⌃Z is the app's undo by default, and suspends the app from Layer 4 where the app's undo keys leave it out (`Scene.undoShortcuts(_:)`). Signals themselves stay on, as the user had them, for the one character left: the user's quit key, ⌃\\, which the driver still turns into `SIGQUIT` (see the key table below)
- **Non-blocking reads**: input is drained without blocking; when nothing is pending the loop sleeps until woken rather than polling on a fixed timeout (see Main Loop)

The original terminal settings are saved and restored during cleanup.

## Main Loop

`AppRunner.run()` is `async` and **demand-driven**, not a fixed-rate poll. With nothing pending and nothing animating, the loop blocks in `await stdinArrival.waitForArrival(...)` until it is woken — by terminal input, a render request, or a signal (SIGWINCH / SIGINT / SIGTERM / SIGTSTP / SIGCONT arrive via libdispatch signal sources, whose main-queue handlers wake the loop) — so a static screen renders zero frames and uses no CPU. One wake draws nothing: while a view's `.terminalProgress(_:)` bar is up on a terminal that draws one, the loop wakes every five seconds to send it to the terminal again, because a terminal may take a bar no program has updated for a while for one left behind, and goes back to sleep without a frame (not under tmux, which keeps the bar itself). When work is pending it renders at most once per frame interval (`App.maxFrameRate`, default 60 FPS), coalescing a burst of requests into a single frame. Deciding *when* a frame is due is `FramePacer`'s whole job: it holds the cap, whether a frame is owed, and the soonest instant any live animation grid next fires, and folds them into one target for the loop to wait on — so a frame owed at an instant the cap could not serve is rendered as soon as the cap clears rather than dropped, and the loop waits once per render rather than waking to find nothing due. The wait is kept to the moment (`PreciseSleep`): `Task.sleep` comes back up to half its length late on a Mac, which coalesces timers, and up to two 15.6 ms ticks late on Windows, and a frame due every 16.7 ms came every 20. The wait is a real suspension point, so it releases the main actor and lets `Task`, `MainActor.run`, and `DispatchQueue.main` work run between frames. The loop runs until shutdown:

![Flowchart of the main loop: run() performs terminal setup, registers observers, prepares timers, renders the first frame, then loops checking shouldShutdown, consuming the resize flag to invalidate the diff cache, rendering at most once per frame interval when a render is pending, draining key and mouse events and dispatching them, and otherwise blocking until woken by input, a render request, or a signal. On shouldShutdown, cleanup restores the terminal and exits.](<Diagrams/lifecycle-main-loop.svg>)

### Presses that arrive together

Input bunches: over ssh, during a slow frame, when a key repeats faster than the frame rate. The loop handles everything waiting before it draws, so a hundred typed characters or sixty arrow keys cost one frame. A control's action is the exception. The loop stops reading after it, draws, and carries on from the next event, so this works as it does in SwiftUI, however quickly the second press follows:

```swift
Button("Save") {
    isSaving = true
    Task { await model.save(); isSaving = false }
}
.disabled(isSaving)
```

What stops the reading is a `Button` however it is pressed, a `Toggle`, a `Link`, a tap, a `.keyboardShortcut`, a menu's row, `onSubmit`, a status-bar item's action and a row's primary action. Typing, arrow keys, moving the focus, scrolling, a drag, a paste and a `Stepper`'s or a `Slider`'s change of value do not. The frame waits for `App.maxFrameRate` like any other, and nothing is dropped: the rest follows in order. A `Task` the action started runs up to its first suspension before the frame, so a `.disabled` it writes first counts too.

A key held on a button that stays enabled gets a frame per press. If frames are slower than the repeat, the loop falls behind, and after a quarter of a second it stops drawing between actions until it has caught up, so the action stops within a frame or so of that after the key is released.

A quit ends the reading for good: ⌃Q, the Quit of a confirmation dialog, a menu's Quit, a top-level `dismiss()` from a key handler, and SIGINT or SIGTERM. Nothing read behind it is handled, so a Return typed after ⌃Q does not run the focused button's action, and the loop leaves without drawing another frame; what is left is dropped with the rest of the type-ahead as the terminal is handed back.

### Re-render Triggers

Several sources cause a new frame to be rendered. Each sets state the loop checks and `wake()`s the loop if it is currently idle-blocked. The app state's requests share one wake a pass: the loop marks them served just before it reads them, so a request it has read wakes nothing, and one made after (a body writing its state as the frame draws, a task's write) wakes it for the next pass. The two clocks' ticks of one timer wake are one pass, not two. The sources:

| Trigger | Path | Main loop check |
|---------|------|-----------------|
| SIGWINCH | Dispatch signal source sets the resize flag + wakes the loop | `consumeResizeFlag()` |
| @State mutation | `AppState.setNeedsRender()` sets the flag; observer wakes the loop | `appState.needsRender` |
| CursorTimer (while active) | Calls `appState.setNeedsAnimationTick(_:)`, naming the clock | `consumePendingAnimationClocks()` |
| Focus change | Calls `appState.setNeedsRender()` | `appState.needsRender` |

A clock tick is the one that is not simply a render request. It records which
clock ticked, and the loop first tries to serve it from the frame already on
screen — see [Render Cycle](<Render cycle.md>) — rendering only when some view would build a
different picture from the new phase.

The rest set boolean flags and wake the loop; the actual rendering always happens in the main loop — a signal source's handler never renders directly.

## Signal Handling

`SignalManager` arms six libdispatch signal sources, and changes a seventh signal's disposition without watching it at all:

| Signal | Trigger | Effect |
|--------|---------|--------|
| `SIGINT` | `kill -INT` (in raw mode ⌃C is a key, not this signal) | Sets a shutdown flag → main loop exits |
| `SIGTERM` | `kill` | The same shutdown flag, so the terminal-restore teardown still runs |
| `SIGHUP` | The terminal closed: its window shut, or its connection dropped | The same shutdown flag (`HangUpWatch`). Only where nothing else has the signal: an app's own handler, and the `SIG_IGN` that `nohup` starts a program with, stay. It often comes twice, from the system and from the shell, so after one it stays ignored once the loop is gone, while the app does what follows `run()`. Its source is on a queue of its own: a main actor that does not answer for ten seconds has hung, with no terminal left to stop it from, and the process ends by the signal's default action |
| `SIGWINCH` | Terminal resize | Sets a re-render flag → next iteration re-renders |
| `SIGTSTP` | `kill -TSTP` (in raw mode ⌃Z is a key, not this signal) | Sets a suspend flag. The default stop action is suppressed on purpose: stopping the moment the signal lands would strand the user's shell in raw mode on the alternate screen, so the loop hands the terminal back and only then stops for real, the app alone (by `SIGSTOP`), as whoever sent the signal can continue it. The suspend key asks for the same suspend without the signal, and stops more: see below |
| `SIGCONT` | `fg`, after an *external* `SIGSTOP` | Sets a flag the loop takes the terminal back on: nothing was handed back, and the shell had the terminal, in raw mode with every mode on, while the process slept, and may have changed them. Once in the foreground the loop turns raw mode off and makes it again from the shell's termios, asserts every mode and pushes the kitty flags again, as a ⌃Z resume does, deletes its pictures to send them again (the shell may have cleared the screen, which frees them on some terminals), and repaints, without leaving the alternate screen. A suspend's own stop and a hand-off pause this source while they last, so the `fg` that ends them does not do this a second time |
| `SIGPIPE` | A clipboard helper or a pty reader that went away mid-write | No source at all: `SIG_IGN`, process-wide. Nothing wants to *observe* it, only to survive it, so the write returns `EPIPE` instead of killing the app mid-raw-mode |

**The suspend key stops the whole foreground process group**, as the terminal's own ⌃Z does in a shell: once the terminal is handed back, the app puts `SIGTSTP` at its default action and sends it to its process group (`kill(0, SIGTSTP)`). So a wrapper the app runs under, which waits for it without seeing it stop (`sh -c`, `make run`, `git` running the app as `$EDITOR`), stops with it, and the job-control shell above sees its job stop and prints its prompt; `fg` continues every process in the group, children the app started in its own group included. Stopping the app alone left that shell waiting on the wrapper, with no prompt, until a second ⌃Z. Where the app's group is orphaned, as when it is the terminal's own command (`xterm -e app`, `ssh -t host app`) and no shell could continue it, the kernel discards that stop (POSIX), and the app takes the terminal back at once and runs on. The `SIGTSTP` and `SIGCONT` sources are paused across the stop, so nothing of it is left pending after. An app continued by `bg`, which may not touch the terminal, stops itself again the same way, alone, until `fg` puts it in the foreground.

These are not C signal handlers, and that is the point: libdispatch delivers each signal as an ordinary queued event on the main queue, so each handler is normal main-actor code that sets a plain stored property and wakes the loop. No async-signal-safe restriction, no self-pipe, and no `nonisolated(unsafe)` flags to read torn. The main loop drains the flags each iteration and acts accordingly.

The signals that end the process with nothing run on the way out are the exception, because a queued event would never be read: a crash (`SIGSEGV`, `SIGABRT` and the rest), the terminations nothing handles (`SIGUSR1`, `SIGALRM`, …; `SIGHUP` too, outside the run loop), and `SIGQUIT` — ⌃\\ at a hung app, and `kill -QUIT` (see the key table). `FatalSignalTerminalRestore` takes them with a C handler that writes what the terminal is owed from a buffer filled in advance, puts the shell's termios back, and lets the signal do what it does. A crash leaves the alternate screen up, with its report on it. `SIGQUIT` (⌃\\, or `kill -QUIT`) is the user's quit, not a crash: it leaves the terminal as a quit does — the images the app put in it deleted, the alternate screen left, the cursor shown, every mode off — and ends by its default action, the shell's `Quit: 3`, without the Swift runtime's crash report. It runs nothing else of `cleanup()` (below): no focus is lost; a setting stored a moment before — persistence saves asynchronously — can go with the process, since a flush is no async-signal-safe call; and under tmux the client hooks stay installed until their next firing removes them, as after a crash (removing them forks tmux). Where the input chain reads ⌃\\ and quits on it, a second press while the dialog is up, the settings are flushed before the signal is sent. And `kill -QUIT` no longer gets the Swift runtime's crash report, a backtrace, out of a running app: it quits it. `kill -ABRT` still does — an abort is a crash, handed on to the runtime's reporter (its threads as `SWIFT_BACKTRACE` sets them), with the alternate screen left up and the report on it.

### On Windows

Windows has no signals, termios or job control, so the console layer does the same work with the console's own
calls (`WindowsConsole.swift`, `SignalManager+Windows.swift`, `FatalSignalTerminalRestore+Windows.swift`), and
everything above it, the loop included, is unchanged:

- **Raw mode** is the console's input and output modes: line input, echo, processing and Quick Edit off, virtual
  terminal input and output on, UTF-8 both ways. Keys, mouse reports, pastes and the terminal's replies then arrive as
  the bytes a POSIX terminal sends. ⌃C, ⌃Z and ⌃\\ are keys, as above; ⌃\\ always reaches the input chain, which
  asks or quits as on POSIX, as no driver turns it into a signal; so
  a hung app, which reads no keys, quits by Ctrl-Break instead.
- **Input and resizes** come from one thread reading the console's records, since libdispatch can't watch a console
  handle: a key's characters, and a resize as a `WINDOW_BUFFER_SIZE_EVENT` in place of `SIGWINCH`.
- **Shutdown**: `SetConsoleCtrlHandler` takes ⌃C sent from outside, Ctrl-Break and the window's close, each setting
  the shutdown flag as `SIGINT` and `SIGTERM` do. A logoff or a shutdown reaches a process that has loaded
  `user32.dll` only as a window message, so a hidden window of its own answers `WM_QUERYENDSESSION` and
  `WM_ENDSESSION` and gives the teardown up to five seconds.
- **Ctrl-Break** quits at once, even a hung app, as ⌃\\ does on POSIX: the console raises it on a thread of its own,
  whatever the main thread is doing, which pays the quit's debt and ends the process with `STATUS_CONTROL_C_EXIT`. So
  the stall watchdog and the quit key's watch are left out.
- **A crash** is caught by the unhandled-exception filter, which pays the same debt as a fatal signal's handler and
  puts the console's modes back.
- **No suspend.** Nothing stops a Windows process from its console, so ⌃Z is only a key, and `ScenePhase.background`
  comes with a hand-off, never a suspend.

## Key Event Dispatch

When the terminal delivers a key event, the `InputHandler` dispatches it through five layers, after the focus path below, plus four refinements: an ESC pre-route before Layer 1 when an open drop-down has claimed Escape, the mid-drag Layer 0.5, an open menu's type select (Layer 2.5), and a semantic-shortcut stage — Layer 3.5 — between Layers 3 and 4. Layer 0 and Layer 3 are mutually exclusive based on `focusManager.hasTextInputFocus`:

### Chords: a modified key does only what claims it

A key held with Control or ⌘, or with Option on a key that types nothing (`KeyEvent.holdsCommandModifier`), never does
the plain key's action where nothing claims it: the owner's ruling MODKEY-1 (2026-12-09). It goes down the same
layers, but three of them screen it. The focus system offers it to one of TUI's own controls (`CommandChordScreening`,
which every `PersistedFocusable` is) only where the control takes the chord (`takesCommandChord(_:)`), and moves no
focus and scrolls no page for it, but for ⌃⇥ and ⌃⇧⇥, which it claims: they move the focus as on macOS. The key dispatcher (Layer 2) asks only the handlers registered with
`hearsCommandChords`: an app's `onKeyEvent`, `.refreshable`'s ⌃R, the copy and paste chords and the menu bar's mode.
The drag carry and the drag navigators let it go by. An app's own `Focusable`, the focus path's `onKeyPress` handlers
and the keyboard shortcuts match the chord as they always did. A ⌘ chord still takes its own short route
(`dispatchCommandChord(_:)`), and ⌃↩ its layered one, which no longer ends as Return.

### The Focus Path: SwiftUI's onKeyPress

Before any layer, the `onKeyPress` handlers on the views that contain the focused control are asked, outermost first, until one answers `.handled` — SwiftUI's order. Being focus-gated, they may come before even a focused text input. Skipped while an open drop-down grabs the keyboard or a drag is in flight.

### Layer 0: Text Input (conditional)

When a text input element (TextField/SecureField/TextEditor) is focused, `focusManager.dispatchKeyEvent()` runs first. This ensures printable characters, backspace, delete, arrows, home, end, and enter reach the text field before any other layer. Only keys the text field does not consume (Escape, Tab, unhandled ⌃ chords) fall through.

While a drop-down is open without the focus (a pop-up `Picker` opened by its `isPresented:` binding, whose keys are a Layer 2 handler on the section it grabs), the text input waits: it is offered a key after Layer 2, so the drop-down has the arrows, typed letters and Return, and the text input only what the drop-down leaves, Tab and F7 (`KeyEventDispatcher.grabIsAheadOfTextInput`).

One key is not offered to the text input at all: an Emacs editing chord that an app's `.keyboardShortcut` is registered on, such as ⌃F under an app's ⌘F. It goes on down the chain as a chord the text input does not bind would, and Layer 3.5 fires the shortcut. See [Keyboard Shortcuts](<../../Sources/TUI/TUI.docc/Articles/KeyboardShortcuts.md>) for which chords give way.

### Layer 0.5: Drag Navigators

While something is in hand, the arrow and paging keys scroll whatever the pointer is over — how you reach a drop destination that is off screen without letting go. This has to beat every layer below it, all of which would otherwise spend the key on the focused control: a page-level `onKeyEvent` returning to the menu, or the source list moving its own selection. It declines unless a drag is actually in flight *and* the pointer is over something that drag could land in.

### Layer 1: Status Bar Items

`StatusBarState` checks if any status bar item matches the key. Items can match single characters, special keys (Escape, Enter), or arrow keys. If a match is found, the item's action runs and dispatch stops. While a list, a table or an open `Picker` drop-down holds the focus, its type select takes every bare character, so an item on one is left out of the bar and matches nothing.

### Layer 2: View-Registered Handlers

The `KeyEventDispatcher` iterates handlers registered via `onKeyEvent()` modifiers: in reverse order (newest first). If a handler returns `true`, dispatch stops.

### Layer 2.5: An Open Menu's Type Select

An open pop-up menu holds the keyboard without holding the focus, so its type select is asked here, after its own keys (Layer 2) declined a typed character: the character moves the highlight to the row whose title it starts, in whichever menu or submenu the keys are in. It follows a focused list's rule (Layer 3): it takes every character type select takes, whether or not a row answers to it, so no bare-key binding below hears one — not a row's key equivalent, the quit key or the help key.

### Layer 2.75: The Help Key in a List or a Table

A focused list or table takes every bare character for type select, so the help key is asked about here, before it: `TooltipState.showsHelpAheadOfTypeSelect(for:focusManager:screen:)` takes it where the row the keyboard is on has something to show, or its tooltip is showing. Part-way through a typed prefix, and on a row with nothing to show, it declines, and type select has the key.

### Layer 3: Focus System (conditional)

Skipped when text input has focus (Layer 0 already ran). Otherwise, `focusManager.dispatchKeyEvent()` first delegates to the focused element's `handleKeyEvent()`, then offers what it declined to SwiftUI's move, exit and delete commands on the views containing it (innermost first — Layer 0 does the same for a text input), then handles ⇥/⇧⇥ for focus cycling, then arrow keys as section navigation fallback — unless an app `.keyboardShortcut` is on the arrow, which Layer 3.5 then fires.

### Layer 3.5: Semantic Shortcut Actions

If the focused control let the key fall through, an app's `.keyboardShortcut` fires: Return the default button and Escape the cancel button — à la SwiftUI's `.keyboardShortcut(.defaultAction)` / `.keyboardShortcut(.cancelAction)` — and any other key equivalent on its key. A chord Layer 0 did not offer a focused text control, because it is an editing command that gives way to an app shortcut registered on it, arrives here too. So does an arrow, bare or with any modifier, Shift included, that the focused control let go and an app shortcut is registered on: the focus system gives it up rather than move the focus with it.

### Layer 4: Default Bindings

Built-in key bindings that apply when no handler consumed the event, and the one key no layer sees. This is a selection; [Keyboard Shortcuts, "Default Bindings"](<../../Sources/TUI/TUI.docc/Articles/KeyboardShortcuts.md#default-bindings>) lists every key TUI binds, the help, settings and menu keys among them:

| Key | Action | Condition |
|-----|--------|-----------|
| ⌃Q | Quit application | `statusBar.isQuitAllowed` — offered even behind a modal, as its escape hatch |
| Undo, redo | The app's undo manager's undo and redo, on the scene's `UndoShortcuts`: by default ⌃Z, ⌃- and ⌃/ undo, ⌃Y, ⌃⇧Z, ⌃_ and ⌥_ redo (a focused text control takes ⌃Y first, to yank) | Always, after the app's own shortcuts; a bound key is taken whether or not there is a step |
| ⌃Z | Suspend the app (not on Windows, which has no job control) | Only where the undo keys leave it out (`.undoShortcuts([.undo: …])`). Raw mode turns `^Z` off as a signal character, so the driver never turns it into SIGTSTP; reaching layer 4 unbound means no view claimed it (a focused text field's or editor's undo wins), so the app suspends, stopping its whole foreground process group as the terminal's own ⌃Z would (see Signal Handling above) |
| F1 | Show or take down the list of keyboard shortcuts | Unless the scene turned it off (`keyboardShortcutOverlayDisabled()`); not while an open drop-down holds the keyboard |
| `t` / `T` | Cycle to next palette | `statusBar.showThemeItem` (off by default), and no transient surface has grabbed input |
| `a` / `A` | Cycle to next appearance | `statusBar.showAppearanceItem` (off by default), and no transient surface has grabbed input — otherwise `a` would restyle the app from behind a modal the user cannot see the controls for |
| ⌃\\ | Asks whether to quit (`QuitConfirmation`), and at a second press while that's up quits; quits even when the app hangs | Unless the app binds it, or a chord its byte may stand for (below) |

**⌃Q quits at once; ⌃\\ asks first.** ⌃Q asks too while a view drawn states a `quitWarning(_:isActive:)` or a running `terminalProgress(_:)`, and always under `.quitConfirmation(.always)`. `.quitConfirmation(.whenWarned)` stops ⌃\\ asking unless a warning is active. The dialog is an alert over the window in front; Return stays, and Tab then Return quits, with an ordinary teardown and status 0.

**⌃\\ quits, even when the app hangs — unless the app binds it.** Raw mode keeps the line discipline's signals on with every signal character turned off but the quit key, so ⌃C and ⌃Z are keys. While ⌃\\ is to ask first, the app turns that one off too, as of its first frame: the driver's signal goes to every process in the foreground group at the press, and can't ask. So the app reads the key. A thread of its own, the quit key's watch (`UnreadQuitKeyWatch`), reads what the main loop has left unread for two seconds into a hold the loop reads next, so nothing is lost or reordered, and if the key is in it, by its byte or its kitty keyboard protocol report and not inside a bracketed paste, sends `SIGQUIT` to the process group, which leaves the terminal as a quit does (see Signal Handling above). It costs the loop a lock on each read of stdin, and nothing while input is read. It takes no other lock, so a main thread hung in a write to a terminal that isn't reading is quit too. A user who turned the quit key off (`stty quit undef`) or moved it keeps their setting. Where nothing is to ask (`.whenWarned`, no warning active), the driver keeps the key and turns it into `SIGQUIT` before the app sees it, from a bracketed paste too, as in a shell.

An app's own binding overrides the quit. While the app declares one on ⌃\\ — a `.keyboardShortcut` (a menu item's among them), an `onKeyPress` on the key on the path to the focused view, the status bar's quit key or an item, an undo key — or, in the terminal's legacy encoding, on ⌃4, ⌃| or ⌃⇧\\, for which some terminals send ⌃\\'s byte (measured per chord for Apple Terminal, iTerm2, Warp and Ghostty on 2026-10-06 — Apple Terminal for ⌃⇧\\ only, Ghostty for ⌃4 only, iTerm2 and Warp for both — and assumed of a terminal not measured), the driver's quit is masked, the watch stands down, and the byte reaches the chain as ⌃\\: asked after every frame, the line discipline set only when the answer changes. The app's bindings have it first — an unbound one tried as ⌃4, ⌃| and ⌃⇧\\ in turn on the bindings declared for them (a handler that hears every key hears it once, as ⌃\\), a ⌃\\ binding winning over a ⌃4 one, since the bytes are the same — and where none takes it the chain asks or quits. A handler that hears every key (`onKeyEvent`, `onKeyPress(phases:action:)`) cannot be read without running it, so it does not count; nor does an `onKeyPress` on a set of characters, which asks for typed text, not chords (`.decimalDigits` would otherwise claim ⌃4), nor one on a key for a Control chord the key does not name: `onKeyPress("|")` counts for ⌃|, but a PIN field's `onKeyPress(keys:)` on the digits does not count for ⌃4, though it hears ⌃4 (its keys match without Control). The price: while such a binding is on screen, a hung app does not quit by ⌃\\; `kill -QUIT` from another shell still ends it.

Where the terminal speaks the kitty keyboard protocol it sends ⌃\\ as a key report instead of the byte the driver acts on; the input chain offers it to the app's bindings, as any key, and asks or raises the signal itself where none takes it. A hung app reads no report; the quit key's watch reads it, while it is to ask first. Where it isn't, a thread of its own, the stall watchdog (`StallWatchdog`), watches for input the loop leaves unread: after 1.5 s it pops the protocol's flags, the terminal sends keys in its legacy encoding again, and the next ⌃\\ is the byte the driver quits on. So there a hung app quits at the second ⌃\\, about two seconds after the first; the first report is never read. A loop that was only slow — a frame that took two seconds — pushes the flags back at its next read, and the keys typed across read right in either encoding. The watchdog costs the loop one store an iteration and each write to the terminal a lock, which the pop is written under, so it never lands inside a frame; a main thread hung inside a write (a terminal not reading) leaves it waiting, and nothing is popped. It is armed only while popping can help: not while the quit key asks first, nor while it is off, nor while the app declares a binding that the legacy encoding the pop puts the terminal in would mask the quit for — ⌃\\, or ⌃4, ⌃| or ⌃⇧\\ where they may share its byte, though under the protocol those three leave the driver's quit live, since after a pop the user's ⌃4 would be the driver's 0x1C and quit the app — nor during a suspend.

## Render Pipeline

Each frame follows 12 steps inside `RenderLoop.render()`:

| Step | What |
|------|------|
| 1 | Clear per-frame state (key handlers, preferences, focus, status bar items, toolbar items) |
| 2 | Begin lifecycle, state, and cache tracking |
| 3 | Build `EnvironmentValues` from subsystem state |
| 4 | Create `RenderContext` with layout constraints |
| 5 | Evaluate `app.body` → its scenes (`WindowGroup`, `Settings`, …) |
| 6 | Render the scene — the view tree, framed by the window's bars — → `FrameBuffer` |
| 7 | Build terminal-ready output lines |
| 8 | Begin buffered frame (`Terminal.beginFrame()`) |
| 9 | Diff and write only the changed lines of the frame |
| 10 | Keep the frame, so an animation tick can patch it without a render |
| 11 | Flush entire frame in one `write()` syscall (`Terminal.endFrame()`) |
| 12 | End lifecycle tracking (fires `onDisappear` for removed views) |

Steps 8–11 are the output optimisation layer: line-level diffing reduces writes by ~94% for static UIs, and frame buffering reduces syscalls from ~40+ to exactly 1.

> For full details on each step, see [Render Cycle](<Render cycle.md>).

## Handing the Terminal to Another Program

An app runs `$EDITOR`, a pager or `git commit` through `EnvironmentValues.handOffTerminal`. Called with a program, `HandOffTerminalAction.callAsFunction(running:arguments:)`, it starts the program with the terminal handed to it, waits for it to end, takes the terminal back, and returns how it ended:

```swift
@Environment(\.handOffTerminal) private var handOffTerminal

Button("Edit in $EDITOR") {
    // The shell splits the editor's own arguments (`code --wait`), as git does.
    let ended = try? handOffTerminal(
        running: .path("/bin/sh"),
        arguments: ["-c", "${VISUAL:-${EDITOR:-vi}} \"$1\"", "sh", path]
    )
    if ended == .exit(0) { reload(path) }
}
```

The program is `HandOffTerminalAction.Executable.path(_:)` or `HandOffTerminalAction.Executable.name(_:)`, a name looked up in `PATH` as a shell looks it up (`posix_spawnp`). It gets the app's environment and working directory, as `system(3)` gives them; a shell or `/usr/bin/env` gives it others. How it ended is a value, `HandOffTerminalAction.Termination`: `HandOffTerminalAction.Termination.exit(_:)` with its status, non-zero included, or `HandOffTerminalAction.Termination.uncaughtSignal(_:)` with the signal that ended it. What throws is a program that could not be started or waited for, `HandOffTerminalAction.LaunchError`, and `HandOffTerminalAction.LaunchError.unsupported` where no program can be started: on WebAssembly, which has no processes.

Called with a closure instead, the action runs it at once, on the main actor, while the other program has the terminal, and returns what the closure returns or throws what it throws: for several programs in turn, or one started some other way. The program form is the closure form with the spawn inside it, so what follows holds for both.

It is the ⌃Z round trip without the stop. On the way out the loop draws a frame at `ScenePhase.background` and hands the terminal back as a suspend does: the mouse mode off, the hairlines, pictures under text and window title taken back, every picture deleted from the terminal, the styling reset, raw mode off (the kitty keyboard protocol's flags popped, every input mode off, the shell's termios back), the cursor shown and the alternate screen left. Turning raw mode off disarms the two threads that watch the input for a hung loop, the stall watchdog and the quit key's watch, so nothing of the app's reads the other program's keys or writes to its screen; the loop itself reads nothing until the closure returns, which holds the main actor. A closure that runs the main run loop while it waits, as `Process.waitUntilExit()` does, runs none of the loop's work either, called from an action or from a `Task`: measured on macOS (H-59), where nothing was drawn and no frame traced while the program ran, and checked on every CI lane by `hand_off_smoke.py`. Input the driver had queued for the app is dropped by the change of termios, as for a suspend: it may hold reports in the app's encodings. What the app had read and not handled stays the app's, handled after.

While the closure runs, ⌃C, ⌃\\ and ⌃Z are signal characters again, sent to the whole foreground group, the app included. The app ignores `SIGINT` and `SIGQUIT`, as `system(3)` does while its child runs, and cancels `SIGINT`'s source, whose handler would otherwise shut the app down once the closure returned (on Darwin a kqueue source fires for an ignored signal too). `SIGTSTP` gets its default action and its source is cancelled too, so ⌃Z stops the app with a program in its process group, the shell gets the job back, and `fg` continues both, with no suspend of the app's own pending after. `SIGCONT`'s source is cancelled as well, so that `fg` leaves nothing pending either: the app takes the terminal back once, as the closure returns, not a second time for the continue. `SIGTERM` and `SIGWINCH` are watched as ever.

On the way back the signals are put back (each ignored once more first, which discards one still pending: on Linux a signal blocked on every thread waits, ignored or not), and the terminal is taken back as after an external stop, since the program may have left any mode in any state: once in the foreground, the termios handed over set again with `TCSAFLUSH`, which drops the input the program left unread (owner, TUI-HANDOFF-FLUSH (a), 2026-12-27: a second Return after `:wq` pressed the focused button; raw mode at launch and after a suspend is still set with `TCSANOW`, and keeps early keys; on Windows `FlushConsoleInputBuffer`, on the way out too, where POSIX has the hand-back's own flush), whatever the program left and however it ended, for the closure form and the program form alike (owner, TUI-HANDOFF-SETTINGS, 2026-12-27: a closure cannot say how its program ended, and one that died in raw mode left the shell with no echo at the quit; a deliberate `stty` made during the hand-off is undone with it; on Windows the console's modes and code pages as they were given back), raw mode made again from that, every mode asserted, the diff cache invalidated, and a frame drawn that reads the size again and writes every line, and sends every picture on screen again. A terminal with an image store per screen may free them with the alternate screen, so the app forgets the pictures it deleted rather than trust the terminal to have kept them; where it would have, that costs one transmission a picture.

A program started for the hand-off belongs in the app's process group, which is the terminal's foreground group, with every signal at its default, and the program form starts it so (`ForegroundProgram`, in TUIFoundation): `posix_spawn` with `POSIX_SPAWN_SETSIGDEF` and `POSIX_SPAWN_SETSIGMASK`, and `waitpid`. Foundation's `Process` starts its child in a group of its own (measured on macOS), where an editor that reads the keyboard is stopped by `SIGTTIN`; and a program spawned without the defaults inherits the signals the app ignores. The program form waits with `WUNTRACED`, so it sees its program stop: one that stops itself alone, as a program reading ⌃Z as a key may, is followed by a `SIGTSTP` the app sends its process group, so the shell sees the whole job stopped, a wrapper the app runs under (`sh -c`) included, and takes the terminal back, and `fg` continues both. (A stop it sees only after `fg` has continued both, because ⌃Z stopped the app too before it read the report, is not made again: `waitpid` with `WCONTINUED` says the program was continued, asked for at least 50 ms of the app running, since `fg` continues the job's processes one at a time and the app may run before the program is continued.) Through a closure TUI cannot see the program: ⌃Z stops one in another group, or one that stops itself alone, without the app, which waits on in the closure, and the terminal looks hung until the program is continued (`kill -CONT`) from elsewhere. Outside a running app — a headless or test app, a snapshot — the program is started and the closure runs, with no terminal to hand over; so does a call made inside the closure.

On Windows the program is started in the app's console with `CreateProcessW`, which it shares as a POSIX program shares the app's process group, and waited for. A name is looked up as `CreateProcessW` looks it up, with `.exe` added where it has no extension, and there is no shell to split a command line: run `cmd.exe /c` for one. While it runs, the app takes ⌃C and Ctrl-Break and does nothing with them, as the console raises them in every process sharing it; the program has them. Windows has no signals, so it always ends with `HandOffTerminalAction.Termination.exit(_:)`: `0xC000013A` (`STATUS_CONTROL_C_EXIT`) where ⌃C or Ctrl-Break ended it. Nothing stops it, the app or the console.

## Cleanup

When the main loop exits: via SIGINT, SIGTERM or SIGHUP, the quit key, or programmatic shutdown: `cleanup()` restores the terminal:

| Step | What | Why |
|------|------|-----|
| 1 | Remove the tmux hooks | Under tmux only: the hooks installed at startup |
| 2 | Delete the app's pictures | A picture sent to the terminal stays in its memory while the terminal runs, which outlives the app |
| 3 | Hand the terminal back | Print the exit farewell, then disable raw mode (popping the kitty keyboard protocol's flags, if they were pushed, while the alternate screen they were pushed on is still up, and restoring the original settings), show the cursor and leave the alternate screen |
| 4 | Stop the signal sources | Nothing more to observe |
| 5 | Clear state observers | Remove `AppState` observer callbacks |
| 6 | Clear focus | Tell the focused element it lost focus (a field's last commit point), then remove all focus registrations |
| 7 | Reset TUIContext | Clear lifecycle, key handlers, and preferences |
| 8 | Flush stored settings | `@AppStorage` and `@SceneStorage` save in the background; this waits for the last save, so a setting changed just before quitting is kept |

The `Terminal` class also has a `deinit` safety net that disables raw mode if it was not explicitly restored.

A process that dies of a signal with no orderly way out — a trap, a bad access, an abort, and the quiet terminations nothing in TUI handles (`SIGUSR1` and the like, where the app has installed no handler of its own) — runs none of this. A handler for those signals pays what it can before passing the signal on: it pops the kitty keyboard protocol's flags if they are pushed, because they make every key an escape code, Return included, and would leave a shell that cannot be typed at; turns off the other input modes the app turned on; shows the cursor; and puts the shell's terminal settings back. It leaves the alternate screen up, with a crash's report on it. A suspend (⌃Z, where it suspends) pops the flags too, and the resume pushes them again.

## While It Runs

A few things happen between frames that no view asks for, each covered on its own page:

- **Notifications.** The scene draws the toasts `NotificationService` posts, and sends one to the desktop where it asks to be: through the terminal where the terminal posts notifications, else through this machine's own (`TUI_SYSTEM_NOTIFICATIONS`). See [Modals, Sheets, and Alerts](<../../Sources/TUI/TUI.docc/Articles/Presentation.md>).
- **Scene storage.** `@SceneStorage` values are kept per terminal session and saved as they change. See [State Management](<../../Sources/TUI/TUI.docc/Articles/StateManagement.md>).
- **Settings read again.** Each time the terminal regains the focus, the app reads the machine's accessibility settings again; and when the terminal says its colours changed, it asks for them again and repaints.
- **The settings panel's and the View menu's preferences.** Reduce Motion, Breathing Focus, Focus Follows Pointer, the text cursor, the scroll bars and the rest, in the settings panel (F2) and in the View menu of an app with a menu bar, override both the app's own setting and the environment variable until the app quits, and are kept for the app's next runs, beneath both. One the scene leaves out (`Scene.builtInSettings(excluding:)`) is neither offered nor, where it was saved, applied. The person's settings for all programs are read at launch and again each time the terminal regains the focus. See [State Management, "Settings for This Program and All Programs"](<../../Sources/TUI/TUI.docc/Articles/StateManagement.md#settings-for-this-program-and-all-programs>) and [Environment Variables](<../../Sources/TUI/TUI.docc/Articles/EnvironmentVariables.md>).

## Subsystem Dependency Graph

### Ownership

AppRunner creates and owns every subsystem. TUIContext acts as a secondary container for lifecycle, key dispatch, and preference storage.

![Ownership diagram showing AppRunner owning all subsystems: SignalManager, Terminal, AppState, StatusBarState, WindowChromeState, FocusManager, both ThemeManagers, TUIContext, InputHandler, RenderLoop, and CursorTimer. TUIContext contains LifecycleManager, KeyEventDispatcher, PreferenceStorage, StateStorage, and RenderCache. SignalManager sends SIGINT and SIGWINCH flags back to AppRunner.](<Diagrams/dep-graph-ownership.svg>)

### Runtime References

During each frame, RenderLoop and InputHandler reference shared subsystems to build the environment and dispatch key events.

![Runtime reference diagram showing RenderLoop writing output to Terminal, injecting environment values from StatusBarState, WindowChromeState, FocusManager, and both ThemeManagers, calling begin/end pass on LifecycleManager, StateStorage, and RenderCache, begin pass on PreferenceStorage, and clearing handlers on KeyEventDispatcher. InputHandler dispatches through Layer 0+3 FocusManager, Layer 1 StatusBarState, Layer 2 KeyEventDispatcher, and Layer 4 both ThemeManagers.](<Diagrams/dep-graph-references.svg>)
