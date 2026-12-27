# Testing Your App

Run your views in a unit test: press keys, click, move a clock by hand, and read the screen.

## Overview

Here is a view and a complete test of it:

```swift
import Testing
import TUI
import TUITesting

struct Counter: View {
    @State private var count = 0

    var body: some View {
        VStack {
            Text("Count: \(count)")
            Button("Add") { count += 1 }
        }
    }
}

@MainActor
@Test func addCounts() {
    let app = TestApp(width: 40, height: 10) { Counter() }
    #expect(app.screen.contains("Count: 0"))

    app.press(.space)

    #expect(app.screen.contains("Count: 1"))
}
```

To run it, add the `TUITesting` product to your test target, and nothing else needs to change. Your app's own target
does not depend on it, so a shipping app carries none of it:

```swift
.testTarget(
    name: "MyAppTests",
    dependencies: [
        "MyApp",
        .product(name: "TUITesting", package: "TUI"),
    ]
)
```

``TestApp`` runs what a running app runs: the render loop, the focus system and the input chain. `@State` lasts from
frame to frame, `.onAppear` and `.task` run, a key goes to the control with the focus, and a click goes to whatever
the last frame drew at that cell. Only the terminal is missing, so a test needs none, and runs on macOS, Linux and Windows.

`TestApp` must be used on the main actor, so mark your test or its suite `@MainActor`. It works the same way in XCTest
and Swift Testing, and depends on neither. It needs no `@testable`: write that only where a test reaches into your own
app. The rest of this page shows each thing it does.

### Running a view or an app

Give it a view, as above, or your whole app:

```swift
let app = TestApp(MyApp(), width: 100, height: 30)
```

A view starts at the top-left corner of the screen, so its first row is `lines[0]`. A whole app is laid out as in a
terminal, its bars included, and a `WindowGroup` centres what is smaller than the window.

The first frame is drawn the first time you read the screen or act, and every action draws the frames it causes before
it returns. There is nothing to flush and nothing to wait for, unless the work is your own: see
<doc:TestingYourApp#Work-that-takes-real-time>.

An `@AppStorage` or `@SceneStorage` with no store of its own uses one in memory, which belongs to that `TestApp`. A
test leaves nothing in your preferences, and one test's settings are not the next one's. A `TestApp` runs in no terminal
session, so `@SceneStorage` keeps only the last saved value.

A `TestApp` has an undo manager, as a running app does: `@Environment(\.undoManager)` reads it, ⌃Z and the other undo
keys undo through it, the status bar shows its undo and redo items, and a `DocumentGroup` empties it when New or Open
replaces the document. ``TestApp/undoManager`` is the same one, for a test to ask what is left to undo.

### Reading the screen

``TestApp/screen`` is a ``TestScreen``, a value holding what is on screen at that moment. A failing `#expect` on it
prints the whole screen.

```swift
app.screen.contains("Count: 1")      // Whether it shows anywhere, all on one row.
app.screen.lines[0]                  // One row, as plain text with no trailing spaces.
app.screen.line(containing: "Count") // The first row that shows it.
app.screen.text                      // All of it, for comparing the whole.
app.screen.location(of: "Add")       // The cell it starts at, as a CellPoint.
app.screen.locations(of: "Add")      // Every place it shows.
app.screen.styledLines               // The rows with their escape codes.
app.screen.style(of: "Add")          // What its first cell is drawn in: colours, bold, underline.
```

To ask what has the keyboard focus, read ``TestApp/focusedID``. Name the controls you care about with `.focusID(_:)`:

```swift
Button("Add") { count += 1 }.focusID("add")
```

```swift
#expect(app.focusedID == "add")
```

``TestApp/windowTitle`` is the title the app has given the terminal's window, which is not on the screen: a
`DocumentGroup` window's document name, with "Edited" while it has unsaved changes.

```swift
#expect(app.windowTitle == "Notes.txt — Edited")
```

A copy the app makes — a text field's ⌃C, a `.copyable` view's, a command that calls `\.copyToClipboard` — goes to
no real clipboard. ``TestApp/clipboard`` is the text it last copied:

```swift
app.press(.character("c"), modifiers: .control)
#expect(app.clipboard == "Hello")
```

``TestApp/copiedPicture`` is the picture, as PNG data, if the last copy had one:

```swift
try app.click("Copy Chart as Image")
#expect(app.copiedPicture != nil)
```

### Pressing keys and typing

```swift
app.press(.down)
app.press(.tab, modifiers: .shift)
app.press(.down, times: 3)
app.press(.character("k"), modifiers: .control)
app.type("Ada Lovelace")
```

A key goes where a keypress goes: to the control with the focus, then what holds it, then the app's shortcuts.
``TestApp/press(_:modifiers:times:)`` returns whether anything took the key.

A shortcut declared the SwiftUI way, like `.keyboardShortcut("s")`, is a ⌘ shortcut, which fires in a terminal on the
key standing in for ⌘. That's Control unless your app says otherwise with `.commandKey(_:)`, so press it with
`modifiers: .control`.

To paste, press ``Key/paste(_:)``: `app.press(.paste("copied text"))`.

### Clicking, scrolling and dragging

Name what you mean by the text on screen, or give a cell:

```swift
try app.click("Save")
try app.click("Item", button: .right)
try app.hover(over: "Help")
try app.scroll(.down, by: 3, over: "Inbox")
try app.drag(from: "Report.pdf", to: "Archive")

app.click(at: CellPoint(x: 4, y: 0))
app.hover(at: CellPoint(x: 4, y: 0))
app.scroll(.down, by: 3)
```

The forms that take text throw when the screen does not show it. Mark the test `throws`, and it fails on that line with
a message that shows the screen. A click lands on the middle of the text. When the text shows more than once, the
first place is used, reading from the top: find the one you mean with ``TestScreen/locations(of:)`` and use the form
that takes a cell.

A click is a press, a frame, a release and a frame. Two clicks in one place with no time between them are a double
click, as they would be for a person. To make them two clicks, move the clock between them.

As in a terminal, the pointer's moves arrive only if the app has asked to hear of them, which `.onHover`,
`.onContinuousHover`, `.onMouseEvent` and `.help` do. ``TestApp/mouseReporting`` is what the app has asked the terminal to report, so a
test can check that a view asks for what it needs:

```swift
#expect(app.mouseReporting.motion)
```

``TestApp/pointerStyle`` is the pointer's shape where it rests, as the app last asked the terminal to show it: a
view's ``View/pointerStyle(_:)``, or a control's own, such as the I-beam over a text field. A running app sends a shape
only to a terminal that sets one, so it's `nil` until ``TestApp/terminalCapabilities`` supports `.pointerShapes`:

```swift
app.terminalCapabilities = TerminalCapabilities(supported: .pointerShapes, unsupported: [])
app.hover(at: CellPoint(x: 5, y: 2))
#expect(app.pointerStyle == .rectSelection)
```

For what these cannot say, such as a button held down while the clock moves (a long press), deliver the
``MouseEvent`` yourself with ``TestApp/mouse(_:)``.

### Resizing and quitting

``TestApp/resize(width:height:)`` changes the terminal's size, as dragging its window would, and draws what that causes.
``TestApp/hasRequestedQuit`` says whether the app asked to quit, by its quit key, its Quit menu item or its last window
closing. ⌃\\, the user's quit key, asks first, as in a running app, and a second ⌃\\ quits. A test has no process to
end, so the app carries on drawing:

```swift
app.resize(width: 60, height: 20)
app.press(.character("q"), modifiers: .control)
#expect(app.hasRequestedQuit)
```

### The terminal's window and what the terminal can do

``TestApp/reportFocus(_:)`` reports the terminal's window losing or gaining the focus, as a terminal does when the
person switches to another window and back: `\.scenePhase` goes `.inactive` and `\.appearsActive` `false`, and back,
as in a running app, so a game that pauses when its window goes to the back can be tested.
``TestApp/terminalCapabilities`` is what the terminal can do, feature by feature, every feature undetermined until a
test says otherwise. Set it before the first look or action and it is the terminal the app starts in, as `.onAppear`
reads it; a keyboard feature such as key releases is then also one the terminal reports, though the events are the
test's to send:

```swift
let app = TestApp { Game() }
app.terminalCapabilities = TerminalCapabilities(supported: .keyReleases, unsupported: [])
app.press(.left)
app.press(KeyEvent(key: .left, phase: .release))
app.reportFocus(false)
#expect(app.screen.contains("Paused"))
```

What the app sends the terminal beyond its cells isn't on the screen either. ``TestApp/terminalProgress`` is the progress
its views state with `.terminalProgress(_:)`, for the terminal to show on its tab, or `nil` while none states one.
``TestApp/desktopNotifications`` lists the toasts posted on the desktop too, oldest first: one posted with
`desktop: .whenInactive` lands there only while the window is in the background, as ``TestApp/reportFocus(_:)`` puts
it. Nothing reaches the desktop of the machine the test runs on.

```swift
app.reportFocus(false)
app.press(.character("s"), modifiers: .control)    // Starts a scan.
#expect(app.terminalProgress == .indeterminate)
```

### Moving time

The clock stands still until you move it, or wait (see "Work that takes real time" below), so nothing depends on how
fast the machine is:

```swift
Button("Open") {
    withAnimation(.linear(duration: 1)) { isOpen = true }
}
```

```swift
app.press(.enter)
app.advance(by: .milliseconds(500))    // Half way through the animation.
app.advance(by: .milliseconds(500))    // Finished.
```

``TestApp/advance(by:)`` draws every frame the app asks for on the way, as a running app would, and takes no real time
beyond drawing them. A second of animation is sixty frames; an hour with nothing animating is one. Animations and
transitions move on this clock, as do a `TimelineView`, a long press, a tooltip's delay, a blinking cursor and the
pause after which type select starts a new prefix.

A `TimelineView` shows ``TestApp/date``, which you can set for a test of a particular day. ``TestApp/elapsed`` is how
much time has passed.

A toast lives on this clock too. Each `TestApp` draws a queue of its own, so tests running at once never see each
other's: a toast posted through `@Environment(\.notificationService)` fades in from the instant it is posted, and has
gone once the clock has passed its fades and its duration, three seconds unless the post gives another. While it
fades, what is under it shows through, entirely on the frame it is posted on, so read it once its fade-in (0.2 s) has
passed:

```swift
app.press(.enter)                      // The view posts "Saved".
app.advance(by: .milliseconds(500))
#expect(app.screen.contains("Saved"))
app.advance(by: .seconds(4))
#expect(!app.screen.contains("Saved"))
```

A post through `NotificationService.current` goes to the process's queue, which no `TestApp` draws. Post through the
environment what a test should see.

### Work that takes real time

Your own async work runs on its own time, and a task on the main actor only gets its turn when the test suspends. So
make the test `async`, and wait for what the work does:

```swift
struct Loader: View {
    @State private var name = "…"

    var body: some View {
        Text("Hello, \(name)").task { name = await loadName() }
    }
}

@MainActor
@Test func loadsTheName() async throws {
    let app = TestApp { Loader() }
    try await app.wait(for: "Hello, Ada")
}
```

``TestApp/wait(for:timeout:)`` returns as soon as the screen shows the text. ``TestApp/wait(until:timeout:)`` waits for a
condition of your own. The timeout defaults to 15 seconds — long enough to stay out of the way of slow runs, short enough
to end a test that would otherwise hang — and a test that passes takes only as long as the work does.

While it waits, the clock moves on a frame (1/60 s) each time it looks again, never ahead of the machine's clock, as a
running app's does, so a toast the work posts fades in and an animation it starts plays. How far the clock has gone by the end depends on how long the
work took, so a test that times something afterwards starts from ``TestApp/elapsed``, not from where it was before the
wait.

A `Task.sleep` in a `.task` sleeps on the machine's clock, and ``TestApp/advance(by:)`` cannot hurry it. If a test should
not have to wait through it, have the view sleep on a clock it is given, the real one in your app and a
``TestClock`` in the test:

```swift
struct Ticker<C: Clock<Duration>>: View {
    let clock: C
    @State private var ticks = 0

    var body: some View {
        Text("Ticks: \(ticks)").task {
            while (try? await clock.sleep(for: .seconds(1))) != nil { ticks += 1 }
        }
    }
}

@MainActor
@Test func ticks() async throws {
    let clock = TestClock()
    let app = TestApp { Ticker(clock: clock) }
    try await app.wait(until: { clock.sleepers == 1 })

    clock.advance(by: .seconds(1))

    try await app.wait(for: "Ticks: 1")
}
```

A view's tasks are cancelled when its `TestApp` goes away, so a loop like that one does not run on into the next test.

### Comparing with a stored snapshot

A long screen can be easier to check by eye once, and then compare from then on:

```swift
try app.screen.compareToSnapshot("settings-page")
```

The snapshot is the screen's text, in `__Snapshots__/settings-page.txt` beside the test's source file, for you to commit.
The first run writes it and throws, so that you look at it. When a change is what you meant, run the tests with
`TUI_RECORD_SNAPSHOTS=1` in the environment to write them again. It holds wording and layout, not colour.

### What it does not do

- **It doesn't check what a terminal does with the output.** The screen is what TUI built for the terminal, row by row.
  A glyph a particular terminal draws too wide, or a key it doesn't send, won't show here.
- **It doesn't draw pictures.** An image sent with a terminal's graphics protocol isn't text on the screen. Read the
  screen inside `KittyGraphics.withSupport(true) { app.screen }` to see the cells a picture is placed over; the screen
  is drawn again for that, and drawn again without it the next time you read it outside.
- **Some terminal input is out of reach.** ``TestApp/press(_:times:)`` takes any ``KeyEvent``, but the chords a test can
  send aren't all ones a real terminal can: a legacy terminal sends no ⌘ chord, and most report few modifiers on a
  function key.
- **A few timers read the machine's clock.** A wheel's grace at the end of a scroll, and the repeat of a held key, use
  real time.
- **A view's own reading of the clock is real.** `Date()` in a `body` reads the machine's clock, not ``TestApp/date``.
- **A view notices a change the way it does in your app.** Make it through `@State` or an `@Observable` model. A plain
  variable that the content closure reads can go unnoticed by a part of the screen TUI has kept from an earlier frame.
- **`main` does not run.** `TestApp(MyApp())` runs your app's `body`, and the `init()` you called. If your app registers
  its translations in `main`, a `Text` shows its key in a test. Register them in the test, or in `init()`.
- **Colours are as the terminal is sent them.** ``TestScreen/style(at:)`` and ``TestScreen/style(of:)`` read a cell's
  colours as 24-bit components (a named colour as the theme draws it, not as `.red`), with its weight, slant,
  underline and strike; to test that a whole row changes, compare rows of ``TestScreen/styledLines``.
- **It draws in 24-bit colour, whatever the environment says.** `swift test` sets `NO_COLOR` whenever its output isn't a
  terminal, and `TERM` and `COLORTERM` differ from one machine to the next, so a running app's colours would differ from
  one run of a test to the next. To test fewer colours, wrap the test in `ColorDepth.withCurrent(.basic16) { … }`.
  Everything it does is drawn at that depth: the frames, and what a key or a click works out before the frame after it.
- **It draws for no terminal in particular.** A running app makes up for the terminal it is in, which `TERM_PROGRAM`
  names and tmux changes: a toggle is `⬛︎` in iTerm2 and `■` where TUI doesn't know the terminal, and a skin tone is
  left out where the terminal draws it apart. A `TestApp` draws for a terminal TUI knows nothing of, outside tmux, with
  you at the machine, so a test reads the same in iTerm2, inside tmux, over ssh and on CI. `TUI_PLAIN_TEXT` is the one
  thing it reads from the environment: a test run under it draws ASCII, as an app run under it would.
- **It speaks English.** A running app's words, and TUI's, are in the language its user's environment asks for, so an
  alert's Cancel is Abbrechen on a German machine. A `TestApp` speaks English unless you name a locale,
  `TestApp(locale: Locale(identifier: "de")) { … }`, and then reads the words in that language and writes numbers and
  dates as it does. A language your app chooses with `LocalizationService.setLanguage(_:)` in its own work takes over,
  as in a running app, and is kept in memory: a test leaves no language choice behind on the machine.

## Topics

### Running

- ``TestApp``
- ``TestScreen``
- ``TestClock``
- ``TestAppError``
