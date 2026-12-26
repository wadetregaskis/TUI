# Architecture

> For TUI's developers. This page was a DocC article until 2026-12-07, when the owner moved the material on TUI's internals out of the user documentation (ruling D8, 2026-12-06). What an app author needs from it is in the public articles: [New to SwiftUI](<../../Sources/TUI/TUI.docc/Articles/NewToSwiftUI.md>) and [Keyboard Shortcuts, "How a Key Finds Its Handler"](<../../Sources/TUI/TUI.docc/Articles/KeyboardShortcuts.md#how-a-key-finds-its-handler>).

Understand the layer model and rendering pipeline of TUI.

## Overview

You don't need this page to write an app: it's for contributors, and for the curious. In short, your app describes its screen as a tree of views, each made from its state (see [New to SwiftUI](<../../Sources/TUI/TUI.docc/Articles/NewToSwiftUI.md>)). TUI reads the keyboard and mouse, runs the code your views gave it for each event, and when that changes some state, asks the affected views for their contents again, works out where everything goes, and writes only the changed cells to the terminal.

TUI is structured in six layers, each building on the one below. This clean separation makes the framework easy to extend and maintain.

## Layer Model

### 1. App Layer

The `App` protocol is the entry point. It defines one or more scenes that make up your application. The internal `AppRunner` manages the main run loop, terminal setup, signal handling, and event dispatching.

```
@main → App → AppRunner → Main Loop
```

### 2. View Layer

Every UI component conforms to the `View` protocol. Views are composed declaratively using `ViewBuilder`, which supports:

- Single and multiple child views, as many as you like
- Conditionals (`if`, `if-else`, `if let`)
- Loops (`for-in` via `ForEach`)

Built-in views include:

- **Content**: `Text`, `Image`, `Label`, `Spinner`, `Divider`, `EmptyView`, `LocalizedString`, `ProgressView`, `Gauge`
- **Interactive controls**: `Button`, `ButtonRow`, `TextField`, `SecureField`, `TextEditor`, `Toggle`, `Slider`, `Stepper`, `RadioButtonGroup`, `Menu`, `Picker`, `DatePicker`, `ColorPicker`, `Link` (plus combo-box behaviour via `.textInputSuggestions` on `TextField`)
- **Containers**: `Card`, `Panel`, `AlertPanel`, `Dialog`, `NavigationSplitView`, `TabView`, `ContentUnavailableView`, `StatusBar`, `Form`, `LabeledContent`
- **Data collections**: `List`, `Table`, `Section`
- **Layout & scrolling**: `VStack`, `HStack`, `ZStack`, `LazyVStack`, `LazyHStack`, `Group`, `ViewThatFits`, `Spacer`, `ForEach`, `ScrollView`

### 3. Layout Layer

Layout containers use a two-pass system to distribute space among children:

1. **Measure**: Each child is proposed a size (`ProposedViewSize`) and returns a `ViewSize` with flexibility flags
2. **Render**: The parent distributes remaining space among flexible children and renders each with its final allocation

This enables spacers, flexible text fields, and proportional sizing. See [Layout System](<../../Sources/TUI/TUI.docc/Articles/LayoutSystem.md>) for details.

### 4. Modifier Layer

Buffer modifiers implement the `BufferModifier` protocol (SwiftUI-style `ViewModifier`s compose views instead, and render as ordinary composite views). Buffer modifiers operate in two phases: `adjustContext(_:)` modifies the `RenderContext` before children render (e.g. setting environment values), and `modify(buffer:context:)` transforms the rendered `FrameBuffer` (e.g. adding padding, borders, backgrounds).

```swift
Text("Hello")
    .padding(1)
    .border(style: .rounded)
    .frame(width: 40)
```

### 5. State & Environment Layer

- **`State`**: Mutable per-view state that triggers re-renders
- **`Binding`**: Two-way connection to a value owned elsewhere
- **`EnvironmentValues`**: Values propagated down the view tree
- **`AppStorage`**: Persistent key-value storage, matching SwiftUI's `UserDefaults` backing. The default backend is `UserDefaultsStorage` on Apple platforms (the preferences domain — `~/Library/Preferences/<bundle-id-or-executable>.plist`) and `JSONFileStorage` on Linux (`$XDG_CONFIG_HOME/<App>` or `~/.config/<App>`, since Foundation's `UserDefaults` doesn't reliably persist there) and Windows (`%APPDATA%\<App>`). Either backend can be set explicitly, and setting `TUI_CONFIG_DIR` makes storage file-backed under that directory on every platform (see [Environment Variables](<../../Sources/TUI/TUI.docc/Articles/EnvironmentVariables.md>)).
- **`SceneStorage`**: Per-window state that comes back when the app runs again — kept per terminal session (window, tab or pane), in the same store as `AppStorage`. See [State Management, "SceneStorage"](<../../Sources/TUI/TUI.docc/Articles/StateManagement.md#scenestorage>).
- **`@Observable` models**: Classes whose properties redraw the views that read them. See [State Management, "Observable"](<../../Sources/TUI/TUI.docc/Articles/StateManagement.md#observable>).
- **Notifications**: `NotificationService` queues the toasts the scene draws; post with `NotificationService.current.post(_:)`. See [Modals, Sheets, and Alerts, "Notifications"](<../../Sources/TUI/TUI.docc/Articles/Presentation.md#notifications>).

### 6. Rendering Layer

The rendering pipeline converts the view tree into terminal output:

1. **View tree traversal**: Each view produces a `FrameBuffer`
2. **Modifier application**: Modifiers transform buffers
3. **ANSI rendering**: The `ANSIRenderer` converts colours and styles to escape codes
4. **Terminal output**: The `FrameBuffer` lines are written to the terminal

## Event Loop

`AppRunner` initialises all subsystems (Terminal, AppState, StatusBarState, WindowChromeState, FocusManager, ThemeManager x2, TUIContext), creates InputHandler and RenderLoop, installs POSIX signal handlers (on Windows, the console's control handler), sets up the terminal (alternate screen, raw mode, mouse tracking), registers state and focus observers, and performs an initial render before entering the main loop. CursorTimer (50 ms) — the one animation timer, behind the cursor's blink, every focus indicator's breath and every spinner alike, on two clocks that differ only in whether moving the focus restarts them — is demand-driven: started only while a rendered frame actually consumed it (an animating `Spinner`, a focused `TextField` caret) and stopped otherwise, so a static screen drives no animation at all.

Rendering is **demand-driven and frame-capped**, not a fixed-rate poll. With nothing pending and nothing animating, the loop blocks in `await stdinArrival.waitForArrival(...)` until woken — by terminal input, a render request, or a signal — so a static screen does zero renders and consumes no CPU. When work is pending it renders at most once per frame interval (`App.maxFrameRate`, default 60 FPS), coalescing a burst of requests into a single frame. Each iteration checks `shouldShutdown` (set by SIGINT or SIGTERM) and the in-app dismiss flag, consumes the resize flag to invalidate the diff cache if SIGWINCH fired, drains up to 128 pending terminal events (keys and mouse) and dispatches each — keys through five handler layers, mouse through the hit-test dispatcher — then renders if a frame is due and the frame-rate cap has cleared. A control's action ends the drain: the loop leaves what is behind it unread until a frame has drawn the action, so a `.disabled` the action wrote stops a press read right behind it, as in SwiftUI. The wait is a real suspension point, so it releases the main actor and lets `Task`, `MainActor.run`, and `DispatchQueue.main` work run between frames. Signals arrive as ordinary libdispatch events: `SignalManager` monitors SIGWINCH (resize), SIGINT/SIGTERM (graceful shutdown) and SIGTSTP/SIGCONT (job control) with `DispatchSource.makeSignalSource` on the main queue, and each source's handler sets its flag and `wake()`s the idle-blocked loop. Other asynchronous render triggers (animation deadlines, @State changes, focus changes) feed back into the render decision via `appState.needsRender`, which also `wake()`s the loop.

![Flowchart of the TUI demand-driven event loop: after subsystems are initialised the loop checks shouldShutdown; if not shutting down it consumes the resize flag (invalidating the diff cache on SIGWINCH), drains up to 128 key and mouse events per frame and dispatches them (keys through five layers plus the ESC pre-route and semantic-shortcut stages, mouse through hit-testing), renders at most once per App.maxFrameRate when a frame is due, then blocks until woken by input, a render request, or a signal before looping again. When shouldShutdown is true it cleans up and exits.](<Diagrams/architecture-event-loop.svg>)

Input dispatch uses a first-consumer-wins model. Ahead of every layer comes the **focus path**: the `onKeyPress` handlers on the views that contain the focused control, outermost first, as SwiftUI asks them. Then, while part of the screen is selected with the mouse, Layer -1 takes the copy key and Escape (copy, clear), and while the keyboard carries a drag (⌃R on a focused `.draggable`) the carry keys move, drop or put it back. Layer 0 and Layer 3 are mutually exclusive: when a text input element (TextField/SecureField/TextEditor) is focused, Layer 0 runs and Layer 3 is skipped; otherwise Layer 0 is skipped and Layer 3 runs. The one key a focused text input is not offered is an Emacs editing chord an app's `.keyboardShortcut` is registered on, which goes on down the chain for Layer 3.5 to fire (see [Keyboard Shortcuts](<../../Sources/TUI/TUI.docc/Articles/KeyboardShortcuts.md>)). Both use `focusManager.dispatchKeyEvent()`, which first delegates to the focused element, then handles ⇥/⇧⇥ navigation, then arrow key fallback. Further stages refine this: when an open drop-down has claimed Escape, ESC is pre-routed through the focus system before Layer 1 so the surface closes instead of a page-level handler firing; Layer 0.5 then offers the key to a drag in flight, so arrows and paging scroll whatever the pointer is over rather than moving the focused control; Layer 2.5 gives an open menu's type-select the characters after the view handlers; and between Layer 3 and Layer 4 a semantic-shortcut stage (Layer 3.5) fires the default button on Return and the cancel button on Escape, à la SwiftUI's `.keyboardShortcut(.defaultAction / .cancelAction)`. Layer 4, the default bindings, holds ⌃Q (quit), undo and redo, ⌃Z where nothing binds it (suspend), F1 (the list of shortcuts), the help key that reveals the focused control's tooltip (with ⌥, or ⇧F1, every tooltip), and `t` (theme) and `a` (appearance), which fire only while the status bar shows the theme or appearance item and no modal holds the input.

![Flowchart of the keyboard dispatch: a hasTextInputFocus check gates Layer 0 (Text Input via focusManager.dispatchKeyEvent for TextField/SecureField/TextEditor), except that an editing chord the focused control gives up to an app shortcut registered on it skips Layer 0 and continues down the chain. Without text focus, an ESC-claimed-by-an-open-surface check pre-routes Escape through the focus system so an open drop-down closes before any page-level handler; otherwise Escape goes to the exit command (.onExitCommand) of a view holding the focus. Layer 0.5 Drag Navigators (while a drag is in flight, arrows and paging scroll whatever the pointer is over). Layer 1 Status Bar Items (statusBar.handleKeyEvent). Layer 2 View Handlers (keyEventDispatcher.dispatch, deepest view first; .refreshable offers ⌃R to the focused control before it refreshes). A second hasTextInputFocus check skips Layer 3 if text input was focused. Layer 3 Focus System (focusManager.dispatchKeyEvent: focused element delegation, Tab/Shift+Tab, arrow key fallback). Layer 3.5 Semantic Shortcuts (Return fires the default button, Escape the cancel button, and a key-equivalent .keyboardShortcut fires on its key). Layer 4 Default Bindings (⌃Q quit, undo and redo, ⌃Z suspend, F1 shortcut list, the tooltip help key, and t theme and a appearance only while the status bar shows those items and no modal grabs input). Not drawn: the onKeyPress focus path ahead of every layer, Layer -1 (copy or clear a screen selection), the keyboard-carried drag, and Layer 2.5 (an open menu's type-select). Unmatched events ring the terminal's bell.](<../../Sources/TUI/TUI.docc/Resources/keyboard-event-dispatch.svg>)

## Focus System

The `FocusManager` manages keyboard navigation between interactive elements. Views register as focusable, and the user navigates with ⇥/⇧⇥ or arrow keys.
