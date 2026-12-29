# Scenes, Phases and Quitting

Say what your app shows, notice when it is suspended or loses focus, end it cleanly, and decide what it does with no terminal.

## Overview

An app is a type that conforms to ``App``, marked `@main`. Its `body` lists the app's scenes, and each scene holds
views:

```swift
import TUI

@main
struct Notes: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    var body: some View {
        Text("Hello, TUI!")
    }
}
```

TUI does the rest. It takes over the terminal when the app starts, draws the scene whenever something changes, and
hands the terminal back as it found it when the app ends. Most apps need nothing more than this.

## Scenes

``WindowGroup`` is the scene almost every app starts with: its content fills the terminal.

A terminal shows one surface, so any other scene appears over the first when something asks for it:

| Scene | What it is | How it opens |
|---|---|---|
| ``Window`` | A second screen, by its identifier | ``EnvironmentValues/openWindow`` |
| ``Settings`` | The app's settings: the first tabs of the settings panel, a sheet, before TUI's own (<doc:BuiltInSettings>) | F2, ``EnvironmentValues/openSettings``, a ``SettingsLink``, or the menu bar's Settings… (⌃, under the default command key); see <doc:BuiltInSettings#The-Settings-Panel> |

```swift
@main
struct Notes: App {
    var body: some Scene {
        WindowGroup { ContentView() }
        Window("Connection Doctor", id: "doctor") { DoctorView() }
    }
}

struct ContentView: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Check the connection") { openWindow(id: "doctor") }
    }
}

struct DoctorView: View {
    var body: some View { Text("All good") }
}
```

A `WindowGroup` that presents a value opens with `openWindow(value:)`, and ``EnvironmentValues/dismissWindow`` closes a
window again, by its identifier or from inside it.

### Restoring a scene

What a person was doing in a window, such as the tab they had open or where they had scrolled to, can come back when
they run the app again: keep it in ``SceneStorage``. TUI keeps it per terminal window, tab or pane, so two windows
running the app each come back to their own place. <doc:StateManagement#SceneStorage> has the details.

## Knowing the Scene's Phase

Read `scenePhase` from the environment to learn what the scene is doing, and use `onChange(of:)` to act when it
changes:

```swift
struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Text("Notes")
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { reloadFromDisk() }
            }
    }

    func reloadFromDisk() {}
}
```

| Phase | What it means in a terminal | Can you rely on it? |
|---|---|---|
| ``ScenePhase/active`` | The app is running and taking input | Yes |
| ``ScenePhase/inactive`` | The terminal window, tab or pane lost focus | No: many terminals never say |
| ``ScenePhase/background`` | The app is suspended, and the shell has the terminal, or another program has it (a hand-off, the only way on Windows, which has no suspending) | Yes |

Coming back from ``ScenePhase/background`` is a good moment to look at files again, because anything may have
changed while the app was stopped.

Treat ``ScenePhase/inactive`` as a hint, and build nothing that depends on it. An app that loses focus stays on
screen, so spinners and progress bars go on animating. To draw your own view differently while it is inactive, read
``EnvironmentValues/appearsActive`` rather than the phase. ``ScenePhase`` has the details.

## Quitting

A person can quit your app from the keyboard: Control-Q quits, and Control-\\ asks first.
<doc:KeyboardShortcuts#Quitting> says what each does, how to change them, and how to keep them from working on some
screens.

If quitting now would lose something, say so, and every key asks first and names it:

```swift
struct UploadsView: View {
    let isUploading: Bool

    var body: some View {
        Text("Photos")
            .quitWarning("Uploading 6 photos", isActive: isUploading)
    }
}
```

Only a view that's drawn can warn, so put a warning for work that goes on behind every screen at the root of the
scene. A progress report shown with ``View/terminalProgress(_:)`` that is still going warns too, as "work in progress".

To choose when quitting asks, set `.quitConfirmation` on the scene. The default, `.automatic`, asks on Control-\\ and
otherwise only with a warning active. `.always` asks for every quit, and `.whenWarned` only with a warning active, so
Control-\\ then quits at once:

```swift
@main
struct Notes: App {
    var body: some Scene {
        WindowGroup { ContentView() }
            .quitConfirmation(.always)
    }
}
```

To quit from your own code, call `dismiss` from the environment:

```swift
struct ContentView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button("Quit") { dismiss() }
    }
}
```

The same call does what you would expect wherever you write it. Inside a sheet, an alert or a pushed navigation
screen, it closes that and leaves the app running. It quits only where nothing encloses the view, without asking,
because your code has decided. The terminal is then restored, and `main()` returns.

> Tip: Prefer `dismiss()` to `exit(0)`. TUI still restores the terminal after `exit(0)`, but the rest of the shutdown
> does not run, so a setting stored a moment before may not reach the disk.

## Running Without a Terminal

An app needs a terminal to draw on. If stdout or stdin isn't one, as in `myapp > out.txt`, `myapp | grep x`,
`myapp < /dev/null` or a CI step, or if `TERM` is `dumb`, the app prints one line to stderr saying so and exits with status
1. No escape codes go down the pipe.

Where running that way makes sense for your app, implement ``App/runWithoutTerminal(_:)``. It's called in place of the
interface, and is told what's missing and why (``NoTerminal``). Return an exit status:

```swift
@main
struct Inventory: App {
    var body: some Scene { WindowGroup { Text("Stock") } }

    static func runWithoutTerminal(_ situation: NoTerminal) async -> NoTerminal.Outcome {
        // `inventory > stock.txt` gets the same data, as a report.
        guard situation.lacksOutput else { return situation.reportFailure() }
        renderOnce { Text("12 apples") }
        return 0
    }
}
```

``renderOnce(output:content:)`` draws a view once from the line the cursor is on, and works with or without an ``App``.
When stdout isn't a terminal it writes plain text, unless you pass `output: .escapeSequences` or whoever runs the program
sets `TUI_FORCE_ESCAPES=1`, `FORCE_COLOR=1` or `CLICOLOR_FORCE=1`.

``renderOnceToString(width:height:output:colorDepth:content:)`` returns the same rows as a string instead, for a test,
a log, or a table inside a larger output of your own. It writes plain text unless you ask for `output: .escapeSequences`,
and takes the width, the height and the colour depth as parameters rather than from the terminal:

```swift
let report = renderOnceToString(width: 60) { StockTable(items: items) }
```

A tool like `fzf`, which reads its data from a pipe and draws on the terminal anyway, returns
``NoTerminal/Outcome/drawOnControllingTerminal``. The app then runs as usual on the process's controlling terminal, and
the pipes stay reachable as ``NoTerminal/pipedInput`` and ``NoTerminal/pipedOutput``. Read and write those rather than
using `readLine()` or `print`, which now reach the terminal.

## Starting an App Yourself

`@main` on an ``App`` makes it with `init()`, which takes no values. If your program works something out first, write
your own entry point, make the app with those values and call ``App/run()``. It returns when the app quits. The values
reach `body` as stored properties, with no global to carry them:

```swift
struct Viewer: App {
    var path = "."

    var body: some Scene {
        WindowGroup { FileList(path: path) }
    }
}

// main.swift
let path = CommandLine.arguments.dropFirst().first ?? "."
await Viewer(path: path).run()
```

Parse the command line before starting the app, and not in the app's `init()`. `App.main()` checks for a terminal before
it makes the app, so `myapp --help | less` would never reach a parser there.

### Finishing up

What follows `run()` happens as your app ends, so it's the place to save what people were working on. `run()` returns
whichever way the app was asked to quit: a key or a menu item, your own code, `kill`, or the terminal closing, as when
somebody shuts its window or an ssh connection drops.

```swift
await Viewer(path: path).run()
await library.save()
```

Once the terminal has closed there's nobody to ask and nothing to print to, so save without questions. And don't rely on
this alone for work that matters: a crash, a power cut or `kill -KILL` skips it.

After the terminal closes, an app too busy to answer for ten seconds is ended where it stands, since nobody could stop
it any other way. If your app handles `SIGHUP` itself, TUI leaves the signal to you.

### With swift-argument-parser

TUI doesn't parse arguments and doesn't need swift-argument-parser. If you want it, depend on it in your own package and
start the app from your command:

```swift
import ArgumentParser
import TUI

@main
struct ViewerCommand: AsyncParsableCommand {
    @Option(help: "The folder to show.")
    var path = "."

    func run() async {
        await Viewer(path: path).run()
    }
}
```

`--help`, `--version` and a mistake are handled before the app starts, with the terminal untouched, even down a pipe.

A flag that sets something TUI also reads from an environment variable is covered by
<doc:EnvironmentVariables#Command-line-flags>.

## Handing the Terminal to Another Program

To run `$EDITOR`, a pager or `git commit` from your app, read ``EnvironmentValues/handOffTerminal`` from the environment and call it with the program. The program has the terminal until it ends, your scene is ``ScenePhase/background`` meanwhile, and then your app takes the terminal back and carries on where it was. The terminal's own settings, echo and line editing among them, are put back as they were before the program ran, even if it crashed. ``HandOffTerminalAction`` has an example.

## See Also

- <doc:KeyboardShortcuts>
- <doc:ShippingAnApp>
