# Render Cycle

> For TUI's developers. This page was a DocC article until 2026-12-07, when the owner moved the material on TUI's internals out of the user documentation (ruling D8, 2026-12-06). What an app author needs from it is in the public articles: [Keeping Your App Fast](<../../Sources/TUI/TUI.docc/Articles/KeepingYourAppFast.md>) and [State Management, "How Long State Lasts"](<../../Sources/TUI/TUI.docc/Articles/StateManagement.md#how-long-state-lasts>).

Understand how TUI turns your view tree into terminal output: one frame at a time.

## Overview

Read this when a view won't update, or to make a slow view cheaper. It uses SwiftUI's terms for what happens inside: [New to SwiftUI](<../../Sources/TUI/TUI.docc/Articles/NewToSwiftUI.md>) explains them, [Keeping Your App Fast](<../../Sources/TUI/TUI.docc/Articles/KeepingYourAppFast.md>) is the practical guide to speed, and [Troubleshooting](<../../Sources/TUI/TUI.docc/Articles/Troubleshooting.md>) covers common problems.

Every frame in TUI follows the same synchronous pipeline: **clear per-frame state → build environment → render the view tree → run the effects, walking the tree again while they wrote state → diff against previous frame → flush to terminal → track lifecycle**. Each frame evaluates `app.body` again and walks the view tree from the root, but not every body runs: a memoized subtree whose cached buffer is still valid (an `.equatable()` view, a `ForEach` row over an `Equatable` element, or a composite view of the app's own, compared by what it holds) is served from `RenderCache`, and nothing below it is visited (see ["Subtree Memoization"](#subtree-memoization)). Only **changed terminal lines** are written, and all writes are collected in a frame buffer and flushed as a **single `write()` syscall**.

## What Triggers a Frame

Several sources cause `RenderLoop` to produce a new frame. Most converge on two boolean checks in the main loop (`consumeResizeFlag()` and `appState.needsRender`):

| Trigger | Source | Mechanism |
|---------|--------|-----------|
| Terminal resize | `SIGWINCH` signal; on Windows, the console's `WINDOW_BUFFER_SIZE_EVENT` record | `SignalManager`'s dispatch signal source sets the resize flag; on Windows, the thread reading the console's records does |
| State mutation | `@State` property change | `AppState.setNeedsRender()` sets `needsRender`; the observer wakes the loop |
| Animation clock | `CursorTimer`, at whatever interval the last frame asked for | `AppState.setNeedsAnimationTick(_:)` records WHICH clock ticked — see below |
| Focus change | `FocusManager.onFocusChange` | Resets the pulse phase and calls `appState.setNeedsRender()` |
| A view still moving | An animated value, a view leaving, a view an `if` is fading in | After each pass `RenderLoop.keepAnimating` asks the animation scheduler for the next frame while any is in flight. The first two are asked of their stores; the fade-in says so as it draws, so one that was not drawn asks for nothing |

A clock tick is deliberately not a render request. It names the clock
(`AnimationClock.cursor`, and so on) and the loop then asks whether the frame
already on screen can be brought up to date without re-rendering: the clocks
that drive pre-rendered animated cell runs are advanced by `replayAnimations`,
which splices the new cells into the existing frame, and no render happens at
all. The question is per clock because the timer posts every clock on each
wake — a ticked clock the frame left no runs for is not a reason to render,
since nothing on screen moves with it. It falls back to a full render when some
view builds its appearance from a phase as it renders (which disqualifies every
clock at once), or when no clock that ticked has runs to advance; that is the
behaviour this replaced, so the fallback is always safe. A frame that renders
for any other reason drops the pending ticks: it supersedes them.

The rest converge on boolean flags that the main loop checks each iteration. The actual rendering always happens on the main thread: signal handlers never render directly.

## The Render Pipeline

Each call to `RenderLoop.render()` executes these steps in order:

![Diagram showing the 12-step render pipeline: Step 1 clear per-frame state (key handlers, preferences, focus, status bar items, toolbar items), Step 2 begin lifecycle/state/cache tracking, Step 3 build environment with all subsystem values and services, Step 4 create render context, Step 5 evaluate scene, Step 6 render the scene and its chrome, Step 7 build output lines, Step 8 begin buffered frame, Step 9 diff the frame, Step 10 keep the replay frame, Step 11 flush frame, Step 12 end tracking (lifecycle onDisappear, state GC, cache cleanup).](<Diagrams/render-cycle-pipeline.svg>)

### Step 1: Clear Per-Frame State

Five subsystems are reset at the start of every frame:

- **`KeyEventDispatcher`**: All key handlers are removed. Views re-register them during rendering via `onKeyEvent()` modifiers.
- **`PreferenceStorage`**: All preference callbacks are cleared and the stack is reset to a single empty `PreferenceValues`.
- **`FocusManager`**: All focus registrations are cleared. Focusable views re-register during rendering.
- **`StatusBarState`**: Section items are cleared. Views re-register them via `.statusBarItems()` modifiers.
- **`WindowChromeState`**: The toolbar items the last walk declared are cleared. Each `.toolbar` declares its items again as it renders; the rows each bar holds are kept, as last frame's answer.

Additionally, the `StatusBarState` receives a reference to the current `FocusManager` for section resolution.

This ensures that views which disappeared between frames don't leave stale handlers or registrations behind.

### Step 2: Begin Lifecycle and State Tracking

The `LifecycleManager` prepares for a new frame by clearing its `currentRenderTokens` set. The `StateStorage` clears its active identity set. The `RenderCache` begins a new render pass for cache hit/miss tracking. As views render, they add their tokens/identities to these sets. After rendering, the managers compare current and previous frames to detect which views appeared, disappeared, or had their state removed.

### Step 3: Build Environment

A fresh `EnvironmentValues` instance is assembled from the current subsystem state:

```swift
// Simplified from RenderLoop.buildEnvironment()
var env = EnvironmentValues()
env.statusBar           = statusBar
env.windowChrome        = windowChrome
env.focusManager        = focusManager
env.paletteManager      = paletteManager
env.palette             = paletteManager.currentPalette
env.appearanceManager   = appearanceManager
env.appearance          = appearanceManager.currentAppearance
env.notificationService = NotificationService.current
env.stateStorage         = tuiContext.stateStorage
env.lifecycle            = tuiContext.lifecycle
env.keyEventDispatcher   = tuiContext.keyEventDispatcher
env.mouseEventDispatcher = tuiContext.mouseEventDispatcher
env.renderCache          = tuiContext.renderCache
env.preferenceStorage    = tuiContext.preferences
env.localizationService = LocalizationService.shared
// …and more: the accessibility settings, key notation, focus breathing and
// following the pointer, scene storage's session, openWindow/openSettings, …
```

What it says about the terminal, such as the underline styles it draws, the loop read once, when it was made, and is not read from the process environment again.

This environment is immutable for the duration of the frame. Runtime services (state storage, lifecycle, key dispatch, render cache, preferences) are injected here so that views and modifiers can access them through the environment rather than through `TUIContext` directly.

### Step 4: Create Render Context

A `RenderContext` bundles everything a view needs to render:

| Property | What |
|----------|------|
| `availableWidth` | Terminal width (mutable: containers reduce this for children) |
| `availableHeight` | Terminal height; the window's chrome host gives its content what the window's bars leave (mutable) |
| `environment` | The `EnvironmentValues` from step 3 |
| `tuiContext` | The `TUIContext` (lifecycle, key dispatch, preferences, state storage) |
| `identity` | The current view's structural identity (`ViewIdentity`) |

`RenderContext` is a pure data container: it does not hold a reference to `Terminal`. All terminal I/O happens after the view tree has been rendered into a `FrameBuffer`.

The context is passed down the view tree. Each view can create a modified copy for its children: for example, a border reduces `availableWidth` by 2 before rendering its content. Container views extend the `identity` path for each child.

### Step 5: Evaluate Scene

`app.body` is evaluated fresh each frame, producing its scenes: a `WindowGroup` that wraps the root view, and any others the app declares (`Settings`, …). The `WindowGroup` implements `SceneRenderable` and bridges from the scene layer to the view layer.

> Note: `app.body` builds new view values on every frame. `@State` values survive because `State.init` only records the default: as each view renders, the property walk binds its `@State` properties to the boxes `StateStorage` keeps under the view's structural identity and each property's declaration index.

### Step 6: Render the Scene and Its Chrome

This is where the dual rendering system kicks in. `WindowGroup` renders the window's chrome host, which reserves the rows the window's top and bottom bars take, calls the free function `renderToBuffer()` on the content in what is left — recursively traversing the entire view tree — and then draws the two bars as views above and below it, producing one `FrameBuffer` the size of the terminal. Every bar is opt-in: a bar exists while a `.toolbar` places something in it, and an app that places nothing draws on every row.

The content's overlay layers (a drop-down, a sheet) are composited inside the content area, so a modal's dimming stops at the chrome. Each bar is drawn on its own background, and resolves its own opacity against it. Because the bars are rows of the frame, the frame is one coordinate space: a pointer event's row is the screen's, untranslated, and a hit region in a bar is where the bar is drawn.

> See ["The Dual Rendering System"](#the-dual-rendering-system) below for details on how views are dispatched.

Steps 3 to 6 are one *walk*, and a frame may take up to three of them before
it is written: see ["Effects and the Walk Made Again"](#effects-and-the-walk-made-again).

### Step 7: Build Output Lines

The `FrameBuffer` is converted into terminal-ready output lines by `FrameDiffWriter.buildOutputLines()`:

1. Lines with content get their ANSI reset codes replaced with `reset + backgroundColor` (persistent background)
2. Each line is padded to full terminal width
3. Empty rows are filled with the background colour
4. The total output is exactly `terminalHeight` lines

### Step 8: Begin Buffered Frame

`Terminal.beginFrame()` activates output buffering. From this point, all `Terminal.write()` calls append to an internal `[UInt8]` buffer instead of issuing syscalls.

Images owed to the terminal are written first. Then the frame's synchronized update begins (DEC mode 2026, `Terminal.beginSynchronizedUpdate()`): a terminal that implements it holds its display until the frame's end, so a frame that arrives in several reads is shown whole. The hold is kept if the frame goes on to write a row: a changed row is rewritten whole, so even one can reach the terminal in several reads.

### Step 9: Diff the Frame

`FrameDiffWriter.writeContentDiff()` compares the frame's output lines with the previous frame's, row by row on the screen, and writes **only changed lines** (and, within a line, only the changed spans) to the terminal buffer. For mostly-static UIs, this reduces writes by ~94%. The chrome is part of the frame, so a bar that grows or moves is diffed like any other rows.

### Step 10: Keep the Replay Frame

The lines just written, and the animated runs in them — the chrome's included — are kept, so an animation tick can patch the frame on screen forward without walking the view tree again.

### Step 11: Flush Frame

`Terminal.endFrame()` writes the entire collected buffer to `STDOUT_FILENO` in a **single `write()` syscall**, then resets the buffer. This reduces per-frame syscalls from ~40+ to exactly 1. A frame that kept its hold ends with the hold's end marker; one that did not is written without the begin marker, which takes a second syscall only when images were written before it.

### Step 12: End Lifecycle and State Tracking

Three managers finalise the frame:

- The **`LifecycleManager`** compares the current frame's tokens with the previous frame's. Disappeared views (tokens present last frame but absent now) fire their `onDisappear` callbacks; their tokens are removed from the appeared set, allowing future `onAppear` if they return.
- The **`StateStorage`** performs garbage collection: any state whose view identity was not marked active during this render pass, and is not under a subtree retained for the pass (the rows a lazy stack, `List` or `Table` left out of its window, a collapsed `DisclosureGroup`'s content, a memoized subtree served from the cache), is removed. This prevents memory leaks from views that have been permanently removed.
- The **`RenderCache`** removes inactive entries (subtrees no longer in the view tree) and optionally logs per-frame cache statistics.

Once the frame is on the screen, the run loop presses the keys a menu bar's item owes (`KeysAfterFrame`): an item such as Copy does what ⌘C does to the focused view, and the focus is the page's again only in the frame that closed the menu. Each key goes through the whole input chain, as if typed then, and another frame shows what it did.

### Chrome Rendering (Step 6)

The window's chrome host draws the bars after the content, as views, into the same frame:

1. Before the content draws, it reserves each bar's rows. The menu bar's is this frame's: the scene states its commands, and the run loop reads them from the scene's configuration before the walk. Each toolbar's is last frame's answer, kept by `WindowChromeState`, with this frame's tooltip row added to the bottom bar's. The content declares the bars as it draws, so a frame cannot know its own; a bar the content starts or stops declaring is adopted the frame after (and that frame is asked for), and the frame in between is drawn at the old reservation — a bar cut to its rows, or blank rows where one has gone. Every frame is one walk; the first frame alone takes an extra, measuring walk to seed the reservations
2. The content renders in the rows left, and its overlay layers are composited inside them; a layer anchored in the header (a `Menu`'s drop-down) joins them
3. A `StatusBar` view is created with the app's highlight and label colours as set; the view resolves them against the palette, with an unset colour standing for the palette's accent or foreground
4. The menu bar renders last, after the toolbars, so a command reading the focused view's `@FocusedValue` reads this frame's; the closed menus' items render for their keyboard shortcuts alone, and an open menu is composited over the whole frame
5. Each bar's buffer has its opacity resolved against its own background, is painted on it and fitted to its reserved rows, then the menu bar, the top bar, the content and the bottom bar are stacked

The bars are **never affected** by view dimming or overlays: the compositor works inside the content area only.

## Effects and the Walk Made Again

SwiftUI never runs an effect inside a body or a layout. It updates the view
graph, runs the effects the update gave rise to, and, where they wrote
state, updates and draws again before anything is committed. TUI's walk is
its update, and a frame is settled the same way (`FrameSettling`):

1. **The walk holds every effect back.** The scene root's drawing is open on
   the app's `EffectStage` for the whole walk, so `onAppear`, `onChange`,
   `onPreferenceChange`, `onGeometryChange`, a task's start, the scroll
   observers and a bound `ScrollPosition`'s report are handed over as the
   views render, not run.
2. **Once the walk is done they run, in SwiftUI's order:** the geometry
   reports (including those made as the frame's geometry is settled), then
   the preference actions, then `onAppear` and the tasks' starts, then
   `onChange` and the other value observers; within a kind, in the walk's
   order, so a parent's `onAppear` runs before its child's.
3. **If they wrote state, the frame is walked again** before it is written —
   steps 3 to 6 over, against what they wrote — at most twice, as SwiftUI
   updates twice inside its layout pass. A longer chain is written as it
   stands and continues a walk per frame. A frame whose effects wrote nothing
   is walked once.
4. **An action that keeps triggering itself is cut off**, as SwiftUI cuts it
   off: an `onChange` or `onPreferenceChange` action runs at most twice a
   frame, and a third change is dropped with SwiftUI's warning ("… tried to
   update multiple times per frame."); an `onGeometryChange` whose value goes
   back to the one before last within a frame is refused ("Geometry action
   is cycling between duplicate values.").

So the first frame of a page that loads in `onAppear` shows what it loaded,
above the loader and below it; an `onChange`'s derived value is drawn in the
frame that shows its source; a size a preference feeds into the layout is in
the first frame. A write made by a body *during* the walk asks for the next
frame instead.

A walk may also be discarded inside the frame: a geometry owner whose reader
drew from a wrong answer draws its subtree again (`RenderWalkCheckpoint`), and
the scene root walks the whole scene again. The first drawing's effects are
dropped there, and what its views remembered in deciding to act is put back,
so only the drawing kept acts.

Between the walks of one frame a view's appearance carries over (its
`onAppear` has run) and its presence is the last walk's, so a view only an
earlier walk drew disappears with the frame. The animation stores take each
walk as a pass of its own: a value an effect changed under `withAnimation`
animates from where the walk before drew it. `onDisappear` runs after the
frame is written (step 12), and a task's operation once the main actor is
free, after it.

## The Dual Rendering System

TUI has two ways for a view to produce output:

### Path 1: Direct Rendering (Renderable)

Views that conform to `Renderable` implement `renderToBuffer(context:)` and produce a `FrameBuffer` directly. Their `body` property is **never called**.

This path is used by:
- **Leaf views**: `Text`, `Spacer`, `Divider`, `EmptyView`
- **Private `_*Core` views**: `_VStackCore`, `_HStackCore`, `_ButtonCore`, `_CardCore`, `_ListCore`, and friends — the procedural rendering behind the public controls
- **Modifier wrappers**: `ModifiedView`, `DimmedModifier`, `OverlayModifier`, `EnvironmentModifier`, `EquatableView`, and all lifecycle modifiers

Public controls are **not** directly `Renderable`: per the project's view-architecture rule, every public control has a real `body` that delegates to a private `_*Core` type (Path 2 below), so modifiers and environment values flow through the whole hierarchy.

### Path 2: Composition (body)

Views that are **not** `Renderable` declare their content through `body`. The rendering system recursively renders the body until it hits a `Renderable` leaf.

This path is used by:
- **Public controls**: `VStack`, `Button`, `Card`, `List`, `Panel`, `AlertPanel`, `Dialog`, ... — each wraps its private `Renderable` `_*Core`
- **Composite views**: `Card` returns `content.padding().border(...)`, which wraps in a `ContainerView` (whose `_ContainerViewCore` is `Renderable`)
- **User-defined views**: Your custom views compose other views in `body`

A view of yours doesn't run its `body` on a frame where nothing it depends on changed, as in SwiftUI (["Memoizing Your Own Views"](#memoizing-your-own-views)). Where it does run, a `body` that does real work, such as sorting a long array, costs that work: once a frame, after the first few frames, where one that takes no time at all may run twice, to be measured and to be drawn. If the cache can't compare yours by what it holds, make the view `Equatable` and apply `.equatable()`: its `body` then runs only when `==` says the view changed, and `@State` and `@Observable` reads still bring it up to date.

```swift
struct SortedRows: View, Equatable {
    let rows: [Row]

    var body: some View {
        ForEach(rows.sorted { $0.name < $1.name }) { RowView(row: $0) }
    }
}

// In the parent:
SortedRows(rows: rows).equatable()
```

### The Dispatch Function

The free function `renderToBuffer()` is the single entry point for all view rendering:

```swift
func renderToBuffer<V: View>(_ view: V, context: RenderContext) -> FrameBuffer {
    // Priority 1: Direct rendering, through a static witness on `View`.
    // `_renderSelf` returns the buffer for a `Renderable` and nil otherwise,
    // and the result is clamped to the available space — the universal layout
    // safety net, so a view that mis-sizes itself can never overwrite a
    // sibling.
    if let buffer = V._renderSelf(view, context: context) {
        return buffer.clamped(
            toWidth: context.availableWidth, height: context.availableHeight)
    }

    // Priority 2: Composite: bind this view's @State to its own identity,
    // resolve @Environment, then recurse into body.
    if V.Body.self != Never.self {
        let childContext = context.withChildIdentity(type: V.Body.self)
        // Resolve @Environment, bind @State to this view's own identity,
        // evaluate view.body under observation tracking, mark the identity
        // active. (A `List` asking a view of your own which rows its body
        // holds evaluates that body through this same function.)
        let body = evaluateCompositeBody(of: view, context: context)
        return renderToBuffer(body, context: childContext)
    }

    // Priority 3: No rendering path: empty buffer
    return FrameBuffer()
}
```

> Note: `_renderSelf` is a **static witness**, not a `view as? Renderable`
> cast, and `_measureSelf` is its measure-side twin. The distinction is a
> performance one and it is large: the cast ran once per view per render and
> `swift_dynamicCast` under it was 4.5% of a `fanout` frame. It is the cast
> that *succeeds* most often, which is what made it expensive — a failing
> conformance check can stop at the metadata, while a succeeding one builds
> the existential. Returning the buffer rather than an `any Renderable` is the
> other half: `Self` is concrete at the call, so nothing is boxed. Do not
> implement either witness by hand; conform to `Renderable` or `Layoutable`
> and the default does it.

![Decision tree showing the dual rendering dispatch: renderToBuffer asks the static render witness first, then body recursion, then returns an empty buffer as fallback.](<Diagrams/render-cycle-dispatch.svg>)

> Important: If a view conforms to `Renderable`, its `body` is never evaluated. This is intentional: `Renderable` views produce output directly and don't need compositional decomposition.

## FrameBuffer

`FrameBuffer` is the off-screen rendering primitive. It holds an array of strings (which may contain ANSI escape codes) representing terminal lines.

### Creation

Views create buffers in their `renderToBuffer(context:)`:

- `Text`: single line with ANSI style codes
- `Spacer`: empty lines
- `EmptyView`: empty buffer (no lines)

### Combination

Layout containers combine child buffers using `FrameBuffer` methods:

| Method | Used by | What it does |
|--------|---------|--------------|
| `appendVertically(_:spacing:)` | `VStack` | Stacks buffers top to bottom |
| `appendHorizontally(_:spacing:)` | `HStack` | Places buffers side by side, padding shorter sides |
| `overlay(_:)` | `ZStack` | Line-by-line overlay, non-empty lines replace base |
| `composited(with:at:)` | Overlay modifier | Character-level compositing at (x, y) position |

Each of these combine operations also offset-shifts any free-floating
`OverlayLayer` rides along with the child buffer, so a view such as a
`Picker` drop-down can draw outside its own bounds without disturbing
sibling layout. The layers travel with their parent buffer up to the root
and are composited there in z-order; see [Overlay Layers](#overlay-layers)
below.

### Overlay Layers

`ZStack` honours `View.zIndex(_:)` on its direct children: it sorts them
in ascending z-index order (stable for ties), so a child with `.zIndex(1)`
draws on top of an earlier sibling with the default `0`. A `VStack`, an
`HStack`, a `Grid` and a `Layout` draw their children in the same order where
any of them has a z-index, so a raised child stays over a later sibling an
`.offset` moves onto it. A `LazyVStack` and a `LazyHStack` order the rows
they draw the same way; a row their window leaves out draws nothing.

Independent of that draw order, a view may emit an `OverlayLayer` —
content tagged with a level (`.popover`, `.alert`, `.modal`, …) and an
offset relative to the emitting buffer. Combine operations shift the
offset by however far the underlying lines moved, so by the time the root
`FrameBuffer` reaches `RenderLoop.render()` every layer's offset is
absolute on the content area. `RenderLoop` then composites the layers in
ascending `(level, zIndex)` order, flipping a layer above its anchor when
it would overflow the bottom edge. Overlays are clamped and centred
against the `overlayContentHeight` environment value — the content-area
height (terminal minus the window's bars) — so a layer never extends
behind the bottom bar. `Picker`'s drop-down menu uses this
mechanism — its in-flow control stays a single line whether the menu is
open or closed.

### Diff-Based Output

After the view tree produces a `FrameBuffer`, the `FrameDiffWriter` prepares terminal-ready output:

1. Lines with content get their ANSI reset codes replaced with `reset + backgroundColor` (persistent background)
2. Each line is padded to full terminal width
3. Empty lines are filled with the background colour

The diff writer then compares each output line with the previous frame. Only lines that actually changed are written to the terminal via `Terminal.moveCursor()` + `Terminal.write()`. All writes are collected in a frame buffer and flushed as a single syscall.

## Environment Flow

Environment values flow **top-down** through the render tree via `RenderContext`:

```
RenderLoop.buildEnvironment()
  → RenderContext carries EnvironmentValues
    → EnvironmentModifier creates a copy with modified value
      → Children see the modified value
    → Siblings and parents see the original (copy semantics)
```

The `EnvironmentModifier` (created by `.environment(_:_:)`) works by:

1. Creating a new `EnvironmentValues` with the modified key
2. Creating a new `RenderContext` with that environment via `context.withEnvironment()`
3. Rendering its content with the new context

There is no global environment: everything flows through the context parameter.

## Preference Collection

Preferences flow **bottom-up**: the reverse of environment values. Child views set values that parent views observe.

`PreferenceStorage` uses a stack-based collection mechanism:

1. `OnPreferenceChangeModifier` calls `push()`: creates a new collection scope
2. Its child tree renders, and `PreferenceModifier` calls `setValue()` on the current scope
3. `OnPreferenceChangeModifier` calls `pop()`: merges collected values into the parent scope and fires the callback

The `reduce(value:nextValue:)` function on `PreferenceKey` controls how multiple values from different children are combined. The default behaviour: last value wins.

## BufferModifier Pipeline

TUI has two modifier architectures:

### Buffer Modifiers (BufferModifier protocol)

These transform a `FrameBuffer` after the content has rendered:

```swift
public protocol BufferModifier {
    func modify(buffer: FrameBuffer, context: RenderContext) -> FrameBuffer
    func adjustContext(_ context: RenderContext) -> RenderContext  // default: returns context unchanged
}
```

`ModifiedView` wraps a view and a modifier. It first calls `adjustContext(_:)` to let the modifier reduce available space (e.g. padding), then renders the content, then calls `modify(buffer:context:)`. Examples:

- **`PaddingModifier`**: Adds empty lines (top/bottom) and spaces (leading/trailing) around the buffer
- **`BackgroundModifier`**: Wraps each line with background ANSI codes, padded to full width

### View-Level Modifiers (Renderable)

More complex modifiers are full `View + Renderable` implementations that control when and how their content renders:

- **`ContainerView` / `_ContainerViewCore`**: Reduces `availableWidth` by 2, renders content, adds border characters via `BorderRenderer`
- **`FlexibleFrameView`**: Modifies `availableWidth`/`availableHeight` before rendering, applies min/max constraints and alignment after
- **`OverlayModifier`**: Renders the base, offers the overlay the size the base came back at, composites via `FrameBuffer.composited(with:at:)` and cuts the result back to the base's box with `clamped(toWidth:height:)` — an overlay never resizes what it is laid over
- **`DimmedModifier`**: Renders content, then applies ANSI dim code to every line
- **`EnvironmentModifier`**: Creates modified context, renders content with it
- **`EquatableView`**: Checks `RenderCache` before rendering; returns cached buffer on hit, renders and stores on miss (see ["Subtree Memoization"](#subtree-memoization))

## Lifecycle Tracking

The `LifecycleManager` tracks view visibility across frames using unique tokens (UUIDs):

### onAppear

The `OnAppearModifier` calls `lifecycle.recordAppear(token, action)` during rendering:

- The token is added to `currentRenderTokens` (always)
- If the token has **never appeared before**: it's added to `appearedTokens` and the action fires
- If it **has** appeared before: the action does **not** fire (prevents repeated triggers)

> Note: The action does not run where the view is in the walk. It is handed to the app's `EffectStage` and runs once the walk is done, before the frame is written, and what it writes is drawn in the same frame: see ["Effects and the Walk Made Again"](#effects-and-the-walk-made-again).

### onDisappear

The `OnDisappearModifier` does two things during rendering:

1. Registers its callback with `lifecycle.registerDisappear(token, action)`
2. Marks itself as visible with `lifecycle.recordAppear(token, {})` (empty action)

The actual `onDisappear` callback fires in step 12 (end lifecycle tracking), **after** the entire view tree has rendered.

Views that leave in the same frame run their callbacks in a fixed order: each after the views inside it, and views side by side in the order the frame before drew them. A sheet's, a cover's or a popover's content counts as inside the view it was presented from, so a sheet dismissed with another presented from it up runs the inner content's callbacks first, as SwiftUI does.

### Task Lifecycle

The `TaskModifier` (created by `.task()`) combines appearance tracking with async tasks:

1. On first appearance: starts a `Task` with the given priority and operation
2. Registers a disappear callback that cancels the task
3. If the view reappears, a new task starts

## Output Optimisation

TUI uses three techniques to minimise terminal I/O:

### Line-Level Diffing

`FrameDiffWriter` stores the previous frame's output lines and compares them with the new frame. Only lines that actually changed are written to the terminal. For mostly-static UIs (where only a few elements change per frame), this reduces terminal writes by ~94%.

### Frame Buffering

All terminal writes during a frame are collected in an internal `[UInt8]` buffer via `Terminal.beginFrame()` / `Terminal.endFrame()`. The entire frame is flushed to `STDOUT_FILENO` in a **single `write()` syscall**, reducing per-frame syscalls from ~40+ to exactly 1.

### Width Caching

`FrameBuffer` caches its `width` as a stored property, recomputed only when `lines` is mutated. This eliminates hundreds of redundant ANSI-stripping regex runs per frame. The `strippedLength` property also avoids intermediate string allocations.

### What Is NOT Diffed

The view tree is walked each frame: there is no virtual DOM. However, a view of yours whose fields are unchanged, and a view wrapped in `EquatableView` (via `.equatable()`), skip rendering their subtree. See ["Subtree Memoization"](#subtree-memoization) below.

The alternate screen buffer (entered during setup) ensures that the user's previous terminal content is preserved and restored on exit.

## Subtree Memoization

While the view tree is walked each frame, **individual subtrees** skip rendering when their inputs haven't changed: a view of your own by what it holds (["Memoizing Your Own Views"](#memoizing-your-own-views)), and one in `EquatableView` by its `==`. This combines the simplicity of full tree evaluation with caching for what stays the same.

### How It Works

When a view is wrapped in `.equatable()`, the rendering system:

1. Looks up the cached `FrameBuffer` for this view's `ViewIdentity`
2. Compares the **current view value** with the cached snapshot via `Equatable.==`, and for a view of plain data every byte of which is defined, by its bytes too: equal when either says so, as SwiftUI compares an `EquatableView` (measured), so a view holding a NaN is served
3. Checks that the available **width and height** haven't changed
4. On **cache hit**: returns the cached buffer: the entire subtree is skipped
5. On **cache miss**: renders normally and stores the result

```swift
// A static info box: title and subtitle are the only inputs.
struct FeatureBox: View, Equatable {
    let title: String
    let subtitle: String

    var body: some View {
        VStack {
            Text(title).bold().foregroundStyle(.palette.accent)
            Text(subtitle).foregroundStyle(.palette.foregroundSecondary)
        }
        .padding(EdgeInsets(horizontal: 2, vertical: 1))
        .border(.palette.border)
    }
}

// In a parent view: cached between frames when title/subtitle are unchanged:
FeatureBox(title: "Pure Swift", subtitle: "No ncurses").equatable()
```

### Cache Invalidation

Cache invalidation is **identity-scoped** where possible, with full clears as the fallback:

| Trigger | Mechanism |
|---------|-----------|
| A `@State` change | `StateBox.value`'s setter calls `renderCache.invalidateRender(for: identity)`, which queues the identity behind a lock and requests a render. A `@State`'s value is behind a lock of its box's, as SwiftUI's is: a write on any thread stores it at once, and one made off the main actor, from a background `Task`, posts its report to the main actor, in order, before the next frame (`StateBacking.value`); a read in a render pass on the main actor takes the pass's snapshot, unlocked, and every other read takes the lock; so no access waits for the main actor. The snapshot is taken by the pass's first read and dropped only by a write on the main actor, so a body that writes its state reads it back, and every other read in the pass agrees with the first, a child's through a `Binding` included: a write off the main actor shows from the next pass, which its report asks for. Differs from SwiftUI, whose snapshot is each body's rather than the pass's, so this promise is the stronger one. `beginRenderPass()` drains the queue on the main actor, dropping for each queued identity what `clearAffected(by: identity)` would — the cached buffers and sizes of the identity, its ancestors and its descendants — in one walk of each table however many are queued, so only the affected subtrees' cached buffers are invalidated. A box gets its identity and its render cache together, when `StateStorage` binds it, so a `@State` that has not been bound yet has no cache to invalidate and requests no render. A view's own `@State` is a *parent's* write: its body runs again, and with it the values of the views it makes, so what lies below it that can be re-checked is kept, marked, and re-checked when it is looked up instead of dropped (["Re checking Rows After a Parent Writes"](#re-checking-rows-after-a-parent-writes)). A control's own slots drop their descendants as before |
| An `@Observable` change | The body that read the property was evaluated under `withObservationTracking` at its view's identity, so the change calls `renderCache.invalidateRender(for: identity)` — the same sink as a `@State` write, and the same scope. `AppState.setNeedsRenderWithCacheClear()` → `clearAll()`, asked of the app whose work made the change, is the fallback only when the render has no cache to scope to. A walk drawn with no cache in an app that has one, so that nothing it draws is kept — a presentation's first-frame walk for its toolbar items, a scroll to a key's search — reports through its state storage's cache instead, the app's, as its `@State` boxes do (`observationLink(of:)`): through the fallback, the first keystroke in a sheet's search field cleared the whole cache and drew the page behind the sheet again. A body evaluated to *measure* a view is observed the same way once its type is known to read: the first registration a type arms while its body is evaluated to draw it — or to measure it by rendering it, which evaluates the body as a draw does — teaches the cache that it reads (`RenderCache.readingTypes`), and from then on its measured bodies are observed too, so a result kept from a measure — a hugging `List`'s width, the picture of an `.equatable()` view whose `ViewThatFits` measured a candidate it did not choose — is dropped by a write to what only the measure read. A type first seen to read clears the whole cache once, at the next pass, since what the cache kept before was measured with those reads untracked; a type that reads only in bodies measured without rendering them, and is never drawn, is never learned, and is measured untracked as before. The registration holds the cache's link (`RenderCache.Link`, below), not the cache, and a change drawn with a cache that has since gone does nothing. A registration lives until a property it read is written, or until nothing the cache keeps depends on the evaluation that armed it: every scope is armed under the lease of the innermost result being computed that may be kept — a memo's buffer, a size kept across frames, a per-pass measure, the content-width ladder's record, or else the frame, which the cache holds until the next frame is drawn — and a result that uses another kept result holds its lease too. When the last holder of a lease lets go, a sentinel property every scope under it also read is written, which fires and so cancels them, and each finds the sentinel retired and reports nothing (`ObservationLeases`). So a reader drawn every frame of a property nobody writes leaves the scopes of the frame on screen and the frame being drawn, not one a frame; a scope a kept result still depends on — a hugging `List`'s width walked under its own context, a size kept at another proposal, a record kept above rows that have left the window — stays until that result goes. A registration armed before its view type was known to read — the one that taught the cache it does, and any armed while it learned — reads no sentinel, so no lease cancels it; but it collected the sentinels of the scopes nested in it, so a retirement fires it, and it cannot tell that from a change. It checks an expiry instead, marked at the end of the first pass that began by dropping the whole cache after it armed (the pass its arm asks for): from then on everything kept or drawn was computed under scopes of its own, and a fire reports nothing. Before, a page whose kept scope was armed so above leased rows opened in three frames, not two, when its first frame's leases retired. A deferred closure is observed as a body: one a view keeps and calls in its core once it knows what to hand it — a `GeometryReader`'s, a `TimelineView`'s, a `Canvas`'s, an `AsyncImage`'s, a `ForEach` row's (a `List`'s, a `Table`'s and a `Form`'s too), a presentation's, a navigation destination's, a `Toggle`'s governed content, a `Group(subviews:)` or `Group(sections:)` transform, a preference layer's, a `visualEffect`'s or a scroll transition's, a `Transition`'s body, an `EnvironmentalModifier`'s `resolve(in:)`, the body of a `ToolbarContent` or `Commands` type of the app's own, a list's selection menu, a window's content. It is the body of what it builds, deferred, and runs after the body that made it has returned, so it runs under a scope of its own at the identity what it builds is drawn at (`observingBodyClosure`, the `body-render` and `body-measure` kinds), and a write to what it read invalidates there and asks for a frame. Only the closure runs in the scope, not the render of what it returns, so nested bodies keep their own. A closure a stack resolves to measure — a `ForEach` row, a `Group(subviews:)` transform — is observed while measuring from the start; any other only once its type is known to read, as a measured body is. A read no body makes is observed too, wherever its result is kept: a render or measure whose buffer or size the cache keeps — a value memo's (an `.equatable()` view, a `ForEach` row), a hugging `List`'s width, a `Table`'s fitted column — runs under a scope of its own at the keeping view's identity (`observingKeptResult`, the `kept-render` and `kept-measure` kinds), which collects every read beneath it. Its change drops the result kept there and every result that holds it; what is kept below goes too, unless composites are memoized (the plain memo, on by default), when every result below has a kept scope of its own and is left to it: a clock a leaf reads beside a hugging `List` used to cost the list its width. That is how a control's `Binding` is caught: a toggle reads it while it draws, in its core, after the body that made the binding has returned, and under an `.equatable()` view that compares equal (it holds the same model) the toggle kept the state it was drawn with until something else cleared the cache. A read nothing keeps — a top-level control's `Binding`, a custom style's `makeBody` evaluated in a control's core, the app's body — is observed for a frame and nothing else: nothing kept what it drew, and the next walk reads it again. The app's body runs under a scope of its own; every `Binding` read on the main thread during the walk is noted and read again after it, under one scope (`BindingReads`); and a control evaluates a style's `makeBody` under one (`observingStyleBody`, the `style-render` and `style-measure` kinds). Their change asks for a frame and invalidates nothing (the `frame` kind for the first two). Unobserved, a write made outside an event asked for no frame, and the control kept showing the old value until something else drew. Not one scope around the whole walk: a scope sees every read beneath it, nested scopes' included, and re-registering every read of every frame cost a session whose kept results change every step 9%. Each is leased, as every scope is |
| A `.refreshable` run starting or ending | The run state behind `\.refresh` is the one thing about a `.refreshable` that changes without its view value changing, so a memo above it would keep serving the idle picture and the spinner would never draw. Each render binds the run state to its render cache and identity, and a run starting or ending calls `invalidateRender(for: identity)`, the same sink and scope as a `@State` write |
| A `.draggable` view lifted out of its place, or landing back in it | A view being carried draws blank where it was, and whether it is being carried is the drag session's answer, which no memo keys on: a card in a memoized `ForEach` row was served beside its own floating preview, and a row stored blank while the drag lasted would have stayed blank after it. The session reports every change of the view it draws as gone — the drag beginning and ending, and a cancelled drag's preview setting off home and landing — through `invalidateRender(for: identity)` on the app's render cache, the same sink and scope as a `@State` write at that view |
| The pointer arriving on a view with help text | Hovering makes the view the tooltip session's candidate, and it is the view's own render that asks for the wake at the end of the delay and, as a popover, attaches the tooltip: served from a memo above it, it did neither, and the loop slept past the delay. The hover observer calls `clearAffected(by: identity, keepingSizes: true, includingDescendants: false)` for its view as it records the candidate: its own buffers and those containing it go, applied at once as a focus move is, and its sizes stay, since a candidate moves no cell (no windowed stack is sent back to its widest row). Nothing is stored while the tooltip is pending (the wake is a side effect) or up (a popover is an overlay), so leaving needs no report |
| A drag from elsewhere moving a `List`'s or `Table`'s drop gap | The gap is drawn from the control's handler object, a class in its `@State`, so the hover that moves it is no `@State` write; and a list that does not hold the focus makes only replayable registrations, so the `ForEach` row around it is stored. It was served with no gap while the drop still landed between the rows. The drop target's hover, its leaving and its drop each report a move of the slot through `HandlerDrawing`: `clearAffected(by: identity, keepingSizes: true, includingDescendants: false)` at once, for the control's own buffers and those containing it — the rows below are unchanged, and are served from their own memos as they are when the list scrolls from the keyboard |
| The wheel, the pointer or a held drag moving a scrollable that does not hold the focus | The wheel scrolls whatever it is over, the pointer lifts a scroll view's scrollbar arrows as it passes, a click on a "N more" line pages, and a drag held at an edge scrolls — none of them focusing the control, and each moving state its handler object keeps, which is no `@State` write. The `ForEach` row around such a scrollable was served at the offset and in the colours it was stored with. Each of these handlers is registered through `MouseEventDispatcher.register(in:reportingChangesTo:_:)`, which compares the handler's drawn position (`DrawnScrollPosition`: offset, lines into the top row, overscroll excursion, lit bar cell) before and after the event — for a registration made while a value memo records, since nothing else containing it can be stored, and a served memo replays the reporting registration it recorded — and an auto-scroll tick that moved the viewport reports through the zone it drove. A `List` that re-aims a drop gap after drawing its rows (the auto-scroll retarget) reports the move mid-render, so the row around it declines to store the picture the move made stale. The scope is the drop gap's, above: `HandlerDrawing`, at once, the control and what contains it, sizes kept |
| The pointer on a `.userResizable()` view's edge | The grip lights under the pointer from the resize handler's hover, set by the edge's own handler as the pointer arrives and leaves: no `@State` write, and an unfocused resizable view makes only replayable registrations, so the `ForEach` row around it was served with the grip at rest. Its edge handlers register through `register(in:reportingChangesTo:_:)` on the hover, as the scrollables do, with the same scope. A press focuses the view, and a focus move clears, so a drag needs no report |
| A `TimelineView`'s entry moving | The clock moves the entry a timeline's content is built for, and nothing a memo keys on moves with it: a `ForEach` row reading `timeline.date` — a list of "5 min ago" stamps — is keyed by its element, so it was served as the first entry drew it. The timeline notes its entry at its identity, as an environment modifier notes the value it injects, and a moved entry calls `clearAffected(by: identity, includingAncestors: false)`, sizes included, on whichever walk sees it first: what is drawn at and below the timeline goes, and nothing that contains it, since an ancestor drawn with a live timeline asked for its wake and stored no buffer. Dropping the ancestors too dropped a view that shares an ancestor's identity without containing the timeline — the base of the `.background` or `.overlay` the timeline is drawn in — at every entry. A paused schedule produces no entry and notes nothing. An animation schedule's entries count from the date they are asked from, so its entry is held at the timeline's identity until the end of the lattice period it fell in (the instant its wake is asked for): a render between two entries, made for something else, sees the same date, as SwiftUI's content does. Known cost: dropping sizes moves the cache's size-clear generation, so every windowed stack on the page re-checks the width it keeps against its widest row — under an `.animation` schedule, on every frame; scoping that challenge to the timeline's subtree is a planned follow-up |
| A focus move | A buffer draws the focus ring its control had while it rendered, and nothing in the key can see that the focus has moved since — the identity, the view value and the size are all unchanged by a move. So the focus manager keeps, per focus id, the identity the control last rendered at (recorded by `FocusRegistration.register`, the one registrar every interactive control goes through, and pruned to the controls that rendered this pass, like the `@FocusState` registry), and every write of the focused id calls `clearAffected(by: identity)` for the id the focus left and the id it arrived on — with its descendants, since that is where most controls draw themselves, except for a control whose focus shows only in what it draws itself (`FocusDrawnOnlyAtItself`: a `ScrollView`, whose focus is its scrollbar), where only its own buffers and those containing it go. A move from no focus names nothing it left, so the views that drew while the focus had not landed go too: a scrolling view placed `.overContent` asks whether the focus is inside it to place its indicators, and with nothing focused yet (a popover presented with its section empty) it answers with what it last knew; the manager notes it and its answer (`noteDrawnAwaitingFocus`), and the next move drops its buffers and those containing it where the focus landed outside it while it drew as if inside — a view the focus landed in is dropped already, as the destination's ancestor. A `List` behind a popover presented again was served beside its scrollbar, its rows a cell narrower, after the Tab into the popover (PERFCASE-F13). Unlike a `@State` write it is applied at once rather than queued, so a memo still rendering above a control that auto-focused mid-walk declines to store the buffer it drew unfocused; and it asks for no frame, because a focus move already announces itself through `FocusManager.onFocusChange`, which is what schedules the repaint. This is what lets an UNFOCUSED registration be replayed rather than decline (below): the buffers it drops are exactly the ones a memo would otherwise go on serving |
| An `@AppStorage` / `@SceneStorage` write | Observed per key, as an `@Observable` property is (row above): every key of a `StorageBackend` has a `StoredKey`, the store hands it back from every read and write, and the store's `value(forKey:)` registers a read on it while `setValue(_:forKey:)` and `removeValue(forKey:)` announce the change through it and ask the app whose work made the change for a frame (`AppState.setNeedsRender()` on `AmbientApp`'s render state), for a read no scope observed. So a body that read the key is invalidated at its own identity, a control that read it through a `Binding` is caught by the kept result around it, and nothing that did not read it is touched — whether the write came through the wrapper or straight through the store. It used to be `AppState.setNeedsRenderWithCacheClear()` → `clearAll()` — the wrapper is in no memo's key and a write carries no view identity — which cost every write a cold frame (a `Slider` bound to `$storage` paid it per drag tick) and, being a process-wide flag, landed on whichever app drew next |
| A global environment change | `RenderLoop` compares an `EnvironmentSnapshot` each frame and clears on mismatch: the palette (by value where it is `Equatable`, by ID where it is not — a palette edited in place keeps its ID), the appearance ID, the resolved toggle glyphs, the locale, the scene phase, the terminal cell's geometry — its aspect and its size in pixels — and the terminal's size in cells, all read from the tty every frame and published before the comparison, since a font change or a resize moves them with nothing a memo keys on moving (a view in a frame of its own size is offered the same cells at every terminal size) |
| A process-wide answer the render bakes in | The cache itself clears everything in `beginRenderPass()` when one moved since the last pass: the terminal's width claim and its reported colours (each has a generation), and the colour depth, OSC 8 link support and Kitty picture support, which have none and are read as they stand — task-local pins included — and compared with the last pass's. The depth decides how every colour is spelled, so under a runtime `ColorDepth.cap` a memo went on drawing truecolor until this; links and pictures are a margin, their renders declaring side effects and so never being stored |
| A walk stopping at the depth limit | Where the limit falls is the thread's stack as well as the tree, so a page that has become shallower need not change a kept view's value or identity. The next `beginRenderPass()` clears everything after any walk that stopped (`DepthLimit`), so nothing kept can go on showing the notice. A page past the limit therefore draws cold every frame; no other page pays for this beyond one load a pass. |
| A **scoped** environment change | `EnvironmentModifier` compares the value it applied at its identity last pass; on a change it calls `clearAffected(by: identity)` — bare, always — dropping the subtree below it. A few slots do that comparison themselves instead of going through the modifier, because they write straight into the child context rather than injecting a value: the two paint slots (`ColorEnvironment`), `.tint`, the theme, and the focus publishers. The paint slots and `.tint` carry only ink and pass `keepingSizes: true` — ink moves no cell, so the memoized sizes below survive and only the buffers go. The theme keeps them only when nothing but its ink changed (palette, tint, appearance, indicator speeds): its control styles and style cascade can move cells — a plain button has no brackets, a cascaded `textCase` turns "ß" into "SS" — so a change to one of those drops the sizes too. A focus move always does, since a control may lay itself out differently while focused |
| A subview drawn under a different environment | A `Subview` draws at the identity it resolved to — its declarer's, a `ForEach` row's say — under the context of the place a container puts it, so an environment change noted there cleared what is cached below the place and not the member: a container that inks its subviews by its own state (`subviews[i].foregroundStyle(i == chosen ? .red : .green)`) was served each member in its old ink. So `_SubviewCore` records the place as the member's host (`noteHostedMember(_:host:)`), and `clearAffected(by:)` follows each member hosted in the subtree it clears, each once. A control that sets a value on the context it draws a label with goes through `settingNotedEnvironment(_:to:paint:)`, which notes it as a modifier does; an ink (`paint`) is noted by the render walk only — the focus or the pointer decides it, which a measure may not see as the render does — and its clear keeps the memoized sizes. Known gap: a control drawn twice in one pass with different inks is compared once (file panel's path control under focus). |
| A `GeometryReader`'s size moving | Layout moves the size a reader hands its content, and nothing a memo below keys on moves with it: a `ForEach` row that prints `proxy.size.width` is memoized by its element and offered what its own container offers, so a sidebar's `@State` narrowing the reader — a write that clears the sidebar and what contains it, not the reader's content — left the row as it was drawn at the old width. So the reader notes the size at its identity with `noteAppliedEnvironment`, as a scoped environment change is noted, and on a change calls `clearAffected(by: identity)`, sizes included. Only a render that draws notes it: a render made to measure (a plain button's label) can offer another size, and the note answers the rest of the walk without comparing. Each walk compares afresh, a walk made again for what the effects wrote included: an `onAppear` that widens a sidebar beside the reader moves its size in that walk, and a note that answered for the whole pass served the rows the first walk's picture. The same clear moves the size-clear generation, so on a frame where a reader's size moves every windowed stack re-checks its kept width — only resize and sidebar frames, a known cost to scope with the timeline's |
| An `AnyView`'s content changing type | An `AnyView` draws its content at its own identity, and so does every modifier inside it, so `AnyView(row.foregroundStyle(.red))` one frame and `AnyView(row)` the next — the usual type-erased conditional — leaves each memo below at the identity it had, keyed by a value that did not change, and it was served drawn under the modifier that had gone. The `AnyView` notes its content's type at its identity and depth (`RenderCache.noteErasedContent`, a table of its own beside the environment slots, since it is two integers where a slot hashes a key path) and clears the subtree when it changes, on whichever walk sees it first — drawing its content whole, or handing its container the content's views when it erases several (taken apart, they resolve below its identity, and a modifier spread over them leaves them where they were). It raises the depth for its content, as an environment modifier does, so two `AnyView`s nested at one identity note separately. The state storage keeps a record there too (`ErasedContentRecord`): the type, and the keys of the state the content made while it was drawn or measured. A render whose type differs drops exactly those keys — content of another type is a new view, as SwiftUI's is — and clears the subtree again, for the measures made earlier in the pass with that state. Not a pattern of keys: a core may draw caller content at its own identity, beside slots of its own, and the search field draws each suggestion's label there; a first version that dropped every declaration-order value at the identity took the field's handler with it. Only the walk's first draw at a place compares, and a place where one walk draws two types (a core's labels in turn) is shared and never swaps |

Everything that keeps a way back to the cache past the render that made it —
a `@State` box's sink, an observation registration, the focus manager, a
control's handler, the drag session, `.refreshable`'s run state — keeps the
cache's `RenderCache.Link`, never a reference to the cache itself. Not a
strong one: a stored buffer's journal keeps those closures, and the cache
keeps the buffer. And not a weak one: the first weak reference to an object
moves its reference count into a side table for the rest of its life, every
retain and release of it then takes the runtime's slow path, and the cache is
retained and released with every context a render copies — 27,688 times a
frame through the side table on `Stress`'s `chat` session before the link. The
link holds the queue a write reports to, from any thread, and names the cache
`unowned` for the main-actor holders that change its tables at once; the
cache detaches it as it goes, after which a report does nothing.

The scoped case is why the cache key carries no environment. A
`.foregroundStyle(x)` applied *above* an `.equatable()` boundary leaves the view
value identical, so a key of identity + value + size cannot see the difference
and would hand back the buffer rendered under the old `x`. Detecting the change
where it is applied costs one comparison per environment modifier per pass
rather than a fingerprint per memoized view per lookup.

One thing *is* in the key beyond identity + value + size: where the view sits in
a `View.gradientExtent(_:)` ramp. A spanning gradient bakes a different colour
into a view depending on where it is, and unlike an environment change nothing
is "applied" at a boundary that could notice — the ramp is the same, the view
has moved. Inserting a row at the top of a four-row ramp left every row below it
wearing the three-row ramp's ink until the frame joined the key. It is an
`Optional` that is `nil` unless a `.subtree` ramp is in force, so an ordinary
lookup compares one `nil`.

A value that is **not** `Equatable` is compared as an environment stamp
compares it, where that can: an object by identity, an `Optional` set to `nil`
as itself. So a model object handed down with `.environment(\.model, model)`
is unchanged from frame to frame while it is the same object, as in SwiftUI. A
value even a stamp can't compare (a closure, a struct that isn't `Equatable`)
cannot be compared at all. What that costs depends on which of the two routes
in the table applied it, and the two costs are opposites.

Through `EnvironmentModifier` — every `.environment(\.slot, value)`, which is how
the style modifiers publish — the `.incomparable` answer is acted on: the
modifier carries it down as a flag on the environment, and every memo below
declines to store. Memoization is lost there, which is a performance cost rather
than a correctness one. What is left of it: the body an app's view ran to be
measured is kept for its draw in the same frame (`BodyKeep`), so each body below
runs once a frame rather than twice.

At a slot that notes itself and acts on `.changed` alone, there is nothing to
carry the answer, so it falls through ignored — and `noteAppliedEnvironment`
deadens the slot for good on the way past, so it can never report a change
again. The subtree then goes on wearing the ink it was painted with: stale
pixels, not lost work. Those sites stay off that path by construction rather
than by handling it — `.foregroundStyle` resolves the caller's `ShapeStyle` to
a concrete, `Equatable` `Paint` before noting it, `ThemeModifier` takes
`some Equatable`, and the focus publishers note a `Bool` — which makes the
answer unreachable rather than unhandled. That is the property to preserve when
adding another such slot.

Between these events — for example during `Spinner` animation frames — the cache is fully active. Static subtrees are rendered once and reused for every subsequent frame (the run loop renders only when a frame is actually due, capped at `App.maxFrameRate`).

One more thing moves a stored buffer out of date, and it is not an event: time.
A subtree whose motion is all in animated cell runs (a `Spinner` in a
`ForEach` row, say) is stored, since the run loop moves its runs on without
it — but its buffer shows each run at the frame of the instant it was drawn.
So every entry whose buffer carries runs keeps that instant
(`RenderCache.frameInstant`, which the loop sets before every render walks the
tree), and a lookup misses once any of its runs would show a different picture
now. Served anyway, the render put the old frame back on screen until
the run loop's next tick: every spinner in a memoized row stepped back to where
it stood when its row was stored, at every render. A run that is still showing
the same picture — the same frame, a repeated shade, a whole cycle later — is
still served, and a measure pass is served regardless, as a frame changes no
cell's width. It is paid for: a queue of memoized rows whose spinners turn at
six speeds (`Stress --session jobs`) measures +9.4% [+8.6%, +10.4%] a frame
against the stale serve, on an idle machine — each row whose run
moved is drawn again rather than served.

### Re-checking Rows After a Parent Writes

A write drops what it makes stale: the writer's cached buffers and sizes, its
ancestors', and — for most writes — its descendants'. For a *parent's* write
— a view's own `@State`, or an `@Observable` property its `body` read — that
last part costs the most and is usually wasted: a list's parent writes one
row's data and every row below it was drawn again. SwiftUI rebuilds the
parent's child views and redraws only those whose values changed. TUI does
the same for rows it can compare.

**What can be re-checked.** A `ForEach` row whose view is `Equatable`, or a
view in `View.equatable()`, holding nothing the framework cannot see the
value of: no `Binding` (whose value its bytes do not say), no existential (which
a hand-written `==` cannot see all of). A `NavigationLink` to a value whose
label is `Equatable` counts as such a row, though SwiftUI's type, and so TUI's,
is not `Equatable`: it is compared by its value (of the same type: `1` and
`1.0` are equal values that go to different destinations) and its label's `==`, which is
all it draws from, so a stack's root of links, drawn under a pushed screen,
draws no link again when the root's body runs. A tagged row (`Text(name).tag(id)`, a
picker's option or a selectable list's row) is `Equatable` where its content is, its tag
compared as the same value of the same type. A row composed of such views through the
framework's wrappers — an `if` (taking the same arm), a `.padding()` or a `.background()`
(the same value), a `.border()`, and the stacks and the `@ViewBuilder` tuple holding them —
is compared part by part, so a chat bubble's `HStack { if mine { Spacer() }; Text(text).padding().border() }`
is re-checked, though none of those wrappers is `Equatable`; a part that holds a closure (a
modifier with an action), or an `AnyView`, keeps the row from it. Such a row's entry remembers the value
it was drawn from and the environment it was drawn under (an *environment
stamp*: every key compared — by value, a class by identity — except the keys
that cannot change what a row draws, such as the key and mouse channels, and a
few compared by a projection, such as the palette and the frame's animation
clock).

**What happens.** Below a parent's write, such an entry is kept and marked.
When the walk next asks for it, the row's value is built again and compared
with the one it was drawn from by the row's own `==`, and the environment it
would be drawn under now with the one it was drawn under. Both equal, it is
served; otherwise it is drawn again. A kept *size* is compared apart from
ink — the foreground, background, secondary and tertiary styles and the tint
— since an ink colours a cell and never moves one, as those slots already
keep the sizes below them when they change: a scroll view of rows under a
ramp that rotates every frame was measured whole again on every frame before
its rows were drawn in the new ink (`Stress --scenario gradients`, 31% of its
frame). Their buffers are still compared on every key. A marked entry nothing asks for within the
pass is dropped, unless it is below an entry the pass re-checked and found
unchanged: a pane served whole after its page's write. Nothing between that
entry and it was written, and it is drawn from what that entry was drawn from,
so it is kept and unmarked, and the next change inside the pane draws only what
it changed rather than every row of the pane. Not kept: anything marked again by
a later write in the same pass, and a subview a container draws in a place
outside the re-checked entry, since it is drawn under that place's environment.
A row whose value keeps changing — a list whose rows change
every frame — is not re-checked for a while (2, 4, 8 … up to 64 passes), since
each check would be followed by a draw anyway.

**A row's builder.** What a `ForEach` closure or a row's builder reads is the
parent's view of its rows: a change to it marks the rows below the parent, and
each is re-checked by its rebuilt value — the edited line of an index-keyed
editor is drawn again, and the others are served. The rebuild a re-check makes
is observed the same way, under a scope the entry keeps alive, so a row served
because it compared equal still sees the next change to what its builder read.
Rebuilt unobserved, a change that left every row on screen equal (a selection
moved to a row out of sight) left nothing watching, and the next one was never
drawn.

**The contract this rests on is SwiftUI's.** A row's `==` must cover everything
the row draws. One that leaves something out — compares an id, say, while the
row draws a title — is served showing the old title after the parent writes a
new one, as SwiftUI would show it. Run with `TUI_VERIFY_RENDER_MEMO=1` to find
such a row: every served buffer is drawn again and compared, and a mismatch is
reported and the fresh one drawn (["Checking What the Cache Serves"](#checking-what-the-cache-serves)).
A view of your own, `Equatable` or not, is re-checked the same way, by what it
holds (["Memoizing Your Own Views"](#memoizing-your-own-views)).

### Memoizing Your Own Views

A composite from the app's own modules is memoized without asking: this is the
same memo as an `.equatable()` view's, with its journal, its leases and its
verifiers, and what is new is the key. The framework's own composites are not,
since their bodies only forward, with one exception: a `Canvas`, whose renderer
is the app's work and the dearest part of a frame (`_PlainMemoizedFrameworkView`).
A canvas beside a `TimelineView` used to run its renderer at every entry of the
timeline, since the entry drops the timeline's ancestors and nothing below them
kept the canvas: 7 ms of a game's 16.7 ms frame for a board that had not
changed. Kept as an app's view is, it is a sibling of the timeline and survives
its clear, as in SwiftUI, which runs only the timeline's content on a tick. A `List` and a `Button` are memoized
the same way while a timeline is live, and only then (`_PlainMemoizedBesideTimelines`): no memo above a live timeline
can store, so the walk reaches a control beside it at every entry, and without a memo of its own a `List` listed and
laid out its rows and a `Button` drew its label there, though nothing they read had changed. A control that holds the
focus still declines to be stored, so a focused list beside a timeline is still drawn at each entry (see
[Framework controls beside a live timeline](<../Historical/Performance/Framework controls beside a live timeline.md>)). Nor is a cheap one inside a `ForEach` row or an
`.equatable()`, whose value already says whether what's in it changed: asking costs
more than its `body`, so inside one, a composite asks only once it has been seen to
take real time. `TUI_RUN_BODY_ON_EVERY_FRAME=1` turns this memo off, for a program
that goes stale.

**What it compares.** Each field, by a comparison made once per type from its
field metadata: `@State`, `@Environment`, `@FocusState` and `@Namespace` are
skipped, since a write to them invalidates by itself; plain data every byte of
which is defined (numbers, `Bool`s and structs of them, with no padding) by its
bytes, whatever its `==` says, as SwiftUI compares it (measured): `-0.0` after
`0.0` is drawn, a NaN is served, and a change an `==` leaves out is drawn; `==`
where another field has it (a `String`, an array, a struct with padding); a
struct, a tuple, an optional by its parts; a class by identity. A view of plain
data is compared by its bytes too, `Equatable` or not, unless it is in
`.equatable()`. A type holding what can't be compared, an existential or a
payload enum, isn't memoized. And the environment it is drawn under, by stamp,
on every hit.

**A closure or a `Binding`** has bytes that differ each time it is made, and
TUI can't see what a closure captured. So there are two questions. Where nothing
above the entry wrote, its parent's body ran only because the walk runs it, and
by purity built the same closure: it is ignored. Below a parent's write the
entry is re-checked (above), strictly: the closure counts as changed, since it
may have captured what was written, and the view is drawn again.

**The contract is SwiftUI's.** A read in `body` that nothing tracks, of a global,
a plain class or the clock, stays as it was drawn until something else draws the
view again. So do a body's side effects: a body that logs or counts doesn't, on a
frame that serves it. `TUI_VERIFY_RENDER_MEMO=1` names such a view.

**What stops asking.** A composite that has to be drawn on every frame, since its
data moves, or something under it writes, or holds what can't be replayed, would
pay to look and to keep and be served nothing. One whose attempt has failed twice
running is left out of the memo for 4, 8 … up to 64 passes, and its children go on
asking for themselves. One that is served is never left out.

### Bodies Above a Running Timeline

No buffer that contains a live `TimelineView` can be kept: its render asks for
the wake of its next entry, a registration no memo makes again. So every memo
above it draws again at each entry, and a composite drawn again ran its `body`:
under `.animation`, every body from the app's down to the timeline, sixty times a
second, and whatever their initialisers made. SwiftUI runs the timeline's content
alone.

So a composite a live timeline was drawn below keeps what its `body` built, from
one frame to the next (`FrameBodyKeep`), beside the value it was built from and
the environment it was built under. While the value compares equal as the plain
memo compares it (above) and the environment's stamp is the same, the walk goes
on from what it built last frame: its layout and drawing run, and its `body` does
not. Its siblings below are served from their own memos as before. What drops a
kept body is what drops a buffer kept at the view: a write to its own `@State`, a
change to an `@Observable` its body read (its scopes live as long as it is
kept), a clear of the view or of anything above it. A write below it does not,
since nothing below a view changes what its body builds. Only a composite the
plain memo can compare, whose properties read nothing the walk decides and whose body read nothing
volatile, is kept, and only once a frame has drawn a live timeline below it; an
app with no timeline walks as before. `TUI_KEEP_TIMELINE_ANCESTORS=0` turns it
off, and `TUI_RUN_BODY_ON_EVERY_FRAME=1` with the plain memo.

For the same reason the walk reaches the `.overlay` or `.background` a timeline
is drawn in at every entry, and that modifier composited its two layers again,
cell by cell, though its base was served and its layer drew what it drew last
time. While a timeline is live a layer composite is kept with everything it was
made from, the two buffers, the layer's place and what the environment says
about blending, and served when all of them compare equal
(`LayerCompositeKeep`): a function's memo, which nothing has to invalidate. A
composite that asked for a wake, or may have drawn into the image store, is not
kept. Both layers are still drawn, or served by their own memos, so everything
they register is registered as before. `TUI_KEEP_TIMELINE_ANCESTORS=0` turns it
off too.

A timeline's measure declines its size (below), so every measure above it is
taken again at each entry, unless something between cannot move with the
timeline's size. A frame pinned on both axes, `.frame(width:height:)`, is its
pins whatever it holds, and its measure does not ask its content: a timeline in
one, as a launcher's animated preview is, leaves the measures above the frame to
be kept.

Kept by a composite's memo too, though its draw is not. A composite above a live
timeline is drawn at every entry, and a memo whose draws are never stored cools
down (["What stops asking"](#memoizing-your-own-views)), which used to stop its
measure asking as well: a game's board in its border, beside a loop in a pinned
frame, was measured through to the canvas at every entry of the loop, though
nothing on the board had moved. A composite whose body is kept across frames
goes on asking for its size while it cools, and its draw marks it on screen, so
the pass's prune leaves the size it keeps. Where the timeline's own size is
measured, the size is still not kept, as above.

### What Declines the Cache

A buffer is only *stored* when serving it again would be safe. The render
declines when it:

- was produced by a **measure pass** (incomplete: interactive controls suppress
  their hit-test regions while measuring, and it was produced at a different
  size);
- contains an **overlay** (a layer the buffer has not composited yet: what it
  draws, and where, is settled by the frame rather than by the subtree);
- **read a time-varying value** or requested an animation (a view that builds
  its picture from the phase as it renders would freeze — an animation carried
  in cell runs does not decline, and is served only while its frames are
  current: see above). A `TimelineView` with an entry still ahead declines
  its SIZE as well as its picture, however it is measured — asked for its
  size, or rendered under a measure as a plain button renders its label: the
  clock moves the entry its content is measured for, and a size kept across
  frames would lay a timer counting from "9s" to "100s" out two cells wide.
  The two memos that keep one width for a whole collection of views — a
  windowed stack's widest row and a hugging `List`'s — keep such a size until
  the timeline's next entry instead, because refusing it sends them over
  every row on every frame;
- **read something no key sees change** — the enclosing scroll view's
  viewport, or the toasts a scene draws over its content, which a `post`
  changes without writing any state: a page memoized above them was served
  without the toast;
- **registered an effect** — `onAppear`, `.task`, `onChange`, a focus
  registration, a preference write. A cache hit skips the body that registers
  them, so the frame the cache answers is a frame on which the effect does not
  exist.

The last one turns on *placement*. `Leaf().equatable().onAppear { … }` puts the
effect **above** the boundary, where it re-registers every frame and caching the
leaf below it is perfectly correct. Only an effect **inside** the memoized
subtree declines the cache.

### Registrations a Hit Makes Again

A key handler (`onKeyEvent`, or the <kbd>Ctrl</kbd>-<kbd>R</kbd> binding of
`.refreshable`), a status-bar item (`.statusBarItems`), an unfocused control's
place in the focus ring (`FocusRegistration.register`), a `.defaultFocus`
declaration, the binding a `.focused(_:equals:)` makes, an inactive
`.focusSection`, a `Button`'s `.keyboardShortcut`, a hit-test handler with
the mouse features its control asks for, the drag session's three
registrations (a drop destination, a drag auto-scroll zone, a row-reorder
host), and the dock a dismissed sheet posts for the root to lay the page out
by, do not decline the cache. While a memoized subtree renders on a
miss, each such registration is also recorded, and the recording is stored with
the buffer. Every hit then makes those registrations again, in the order they
were made, at the point in the walk where the subtree would have rendered. So
the key dispatcher sees the same handlers in the same precedence, the status bar
the same items with the same per-section replacement, Tab the same ring in the
same order, and the mouse dispatcher the same closure under the same id as the
region the buffer carries, whether a row rendered or was served; and a frame the
render loop walks twice gets them once per walk.

Four rules keep that equivalent to rendering:

- **The channels in force.** A registration recorded into a different key
  dispatcher or status bar from the memo's own — a `.dimmed()` subtree, or the
  page rendered beneath a modal, both of which get throwaway key channels — is
  not kept. A replay goes into the channels of the frame that serves it.
- **The focus section.** A handler or an item files under the section it
  renders in, and that section is assigned into the environment rather than
  compared, so the key would not see it change. A hit under a different section
  than the one the registrations were recorded in is a miss.
- **Whether it was a backdrop.** The page beneath a modal, and a navigation
  stack's covered root, render against a throwaway focus manager that focuses
  nothing, so their pictures show every control unfocused. An entry that
  recorded registrations remembers whether it was drawn as a backdrop, and a hit
  across that line either way is a miss (`RenderCache.EffectScope`). A backdrop
  is served as a backdrop while the sheet stays up, and the live page draws
  again, focused, when it goes: a sheet with no focusables of its own moves no
  focused id, so nothing else would invalidate it.
- **What the handler captured.** A replayed handler is the closure the subtree
  built when it rendered. `@State` and `@Observable` changes reach it as they
  reach any memo (they clear the entry), and bindings read current values. A
  value a `ForEach` row captures from *outside* its element stays as it was,
  the same captured-data hole a row's drawing already has.

A focus registration keeps declining in three cases, because in each of them
registering again is not the same thing as having rendered:

- **A control that holds the focus**, whose buffer draws the focus ring.
- **A probe's focus manager**, which renders rows the frame never draws.
- **A control named by an offered declaration** — `.focused(_:equals:)` or
  `.focusHandoff(_:_:)` — since the offer is planted above the control and
  possibly above the memo, where the key cannot see it. An id
  `.focused(_:equals:)` offers INSIDE the memo now recording is the exception:
  the offer is stamped with the memo nesting where it was planted
  (`AssignedFocusID.isPlanted(insideMemoAt:)`, as a keyboard shortcut's
  carrier is), a hit serves the modifier along with the control, so no offer
  stands for another focusable to take, and the binding is replayed beside the
  registration. Declining there kept every `ForEach` of buttons bound to a
  `@FocusState` out of the cache, with everything around it: a grid of 29 such
  buttons beside a timeline drew all 29 again at each of its entries.

A backdrop's focus manager used to be a fourth, which kept everything behind a
sheet, and under a navigation stack's pushed screen, out of the cache: drawn
afresh on every frame. Its registrations are replayed now, into the next
backdrop's throwaway manager, and the backdrop line above keeps the picture
where it belongs.

A `.focusSection` likewise declines while its section is ACTIVE, because an
active section hands its subtree a breathing ● that is drawn into the buffer and
assigned straight into the environment, where neither the key nor
`noteAppliedEnvironment` can see it change.

A `.defaultFocus` declaration is replayed for the same reason running the other
way. Everything above would go MISSING on a served frame; this one would come
BACK. The declaration carries the render generation as a focus binding does, and
the end-of-pass prune drops one the pass did not renew — taking with it the flag
that records a default as already applied. So a frame that served
the subtree silently un-applied the default, and the next frame the subtree
actually rendered on applied it a second time, taking the focus off wherever the
user had moved it. Renewing the declaration on a hit is what makes "apply once"
mean once whether the subtree rendered or was served; the priority is replayed
with it, which decides which of two defaults takes the initial focus. It declines under a backdrop's or a probe's
manager — where the declaration is discarded with the throwaway manager, so a
subtree stored while it drew against one would be served against the LIVE
manager having never told it the default at all.

The binding a `.focused(_:equals:)` makes — this value of this `@FocusState`
is the id offered below — is per-frame presence of the same kind, stamped and
pruned the same way. Over a focusable it never reached a hit: the control that
claims the offer declines, as above. Over content nothing claims — a label that
becomes a field when it is edited — nothing declined, so the first served frame
lost the binding, and the app's `focus = value` found nothing to turn into a
focus intent: the field revealed by the same action never took the focus. It is
replayed now, into the manager of the frame that serves it. The offer is not,
since a hit renders nothing below the modifier that could claim it. Under a
backdrop's manager, which is never told the binding, it follows the focus
registrations' policy rather than the default's decline: the binding is still
recorded, which scopes a subtree stored from that render to the backdrop, so it
is not served to the live page after the sheet goes having told the live manager
nothing — and a memo above a `.dimmed()` one filters the throwaway entry out and
goes on caching.

A `Button`'s `.keyboardShortcut` is replayed only when the modifier carrying it
is INSIDE the memoized subtree, which is where writing the button and its
shortcut together puts it. Planted above the boundary it keeps declining, for a
reason particular to a claimable carrier: the modifier offers its shortcut to
the first control that renders under it, and on a served frame no control
renders under it at all — so the offer would stand while the replay registered
anyway, and a sibling rendered after the memo could take a shortcut that belongs
to the button inside it. The key cannot rule that out either, being made of the
view value below the modifier.

Under `TUI_VERIFY_RENDER_MEMO` a hit renders fresh instead, which registers
for real, and the verifier compares the kinds and number of registrations that
render makes against the stored ones.

An inline menu's paging keys and a split view's sidebar chords are recorded the
same way, and so is the mouse. A handler id is the control's own — interned per
view identity and slot rather than counted off in registration order — so the id
baked into a stored buffer's regions still names the control it was taken from
on every frame that serves it, and the replay files that control's own closure
back under it. So the id is kept as long as the cache holds that identity: one
no walk asked for survives the end-of-pass prune if a memo was served at its
identity or above it, the same rule the cache's entries are kept by. The per-frame feature requests that go with it (`.motion` for a
control that lifts under the pointer, `.drag` for one that tracks it) are
recorded beside it, because they lapse every walk as well: without them a page
whose only hovering control was memoized would stop being told where the pointer
is at all.

A dimmed subtree is the one place where a region and its handler part company,
and they part the right way. `.dimmed()` flattens its content to an inert
picture and drops the regions with the rest of it, while the throwaway key
channels it renders under keep everything it registered out of the memo above
it — so nothing is left for a click to reach, which is what dimming means.

The drag session's registries go with the mouse, and they are the half that
enumeration missed. `.dropDestination` makes THREE per-frame writes, not two:
the handler, the feature request, and the drop target it files with
`DragAndDropSession`, whose `beginFrame()` empties `targets`, `autoScrollZones`
and `reorderHosts` before every walk exactly as the handler table is emptied. A
served frame that replayed the first two and not the third left hit-testing
finding the region's id and `resolveTarget` finding nothing behind it: the row
looked alive and accepted nothing. `List`, `Table` and `ScrollView` write to the
same three registries — a row drop target, a reorder host, an auto-scroll zone —
and lost them the same way, the moment a memoized container could be stored at
all. All three registrations are recorded and replayed now, through
`DragAndDropRegistrar`.

`TUI_VERIFY_RENDER_MEMO` could not have found this. It re-renders a served
subtree and compares the buffer, plus the kinds and number of registrations that
render *records* — and a write journalled nowhere is recorded by neither side,
while the buffer is identical whether the target was filed or not. A test for
this class has to assert on the registry, or on the gesture the registry serves.

### Keeping Nested Entries Alive

A hit at an outer `.equatable()` skips the subtree entirely, so a *nested*
`.equatable()` never marks itself active and would be garbage-collected while
still live — costing a full re-render of the inner subtree the moment the outer
value finally changes. The hit therefore declares `retainSubtree`, to both
`RenderCache` and `StateStorage`, protecting everything below it for that pass.

### When to Use `.equatable()`

| Good candidates | Why |
|----------------|-----|
| Static display views (labels, headers, feature boxes) | Properties rarely change, body is rebuilt identically each frame |
| Complex container hierarchies | Many nested views that produce the same output |
| Views next to animated siblings | A `.custom(_:)` spinner whose frames differ in width, or a pulse, re-renders the whole tree; static siblings benefit from caching. Every other spinner leaves an animated cell run and re-renders nothing, so its siblings have nothing to be spared |

| Bad candidates | Why |
|---------------|-----|
| Views that read what nothing tracks: a global, a plain class's property, the clock | A change there neither changes the view's value nor invalidates its buffer, so the stale one is served. (`@State`, `@Observable` and the environment are tracked: a write to them drops the buffer by itself) |
| Views that change every frame | Cache overhead with no benefit |
| Tiny views (single `Text`) | Rendering cost is already minimal |

### Which Types Support `.equatable()`

The following types have `Equatable` conformance, enabling `.equatable()` on views composed of them:

**Leaf views:** `Text`

**Container views** (conditional: `where Content: Equatable`, and for the last three `Footer: Equatable` too): `VStack`, `HStack`, `ZStack`, `LazyVStack`, `LazyHStack`, `Panel`, `Card`, `Dialog`

Some modifiers the framework applies (a frame, an overlay, dimming) are `Equatable` in the same conditional way, so a view built from the types above with them stays comparable.

> Note: `Button` cannot be `Equatable` because it stores a closure (`action: () -> Void`). Views containing buttons are not candidates for `.equatable()`.

### Debug Logging

Set `TUI_DEBUG_RENDER=1` to enable per-frame cache statistics on stderr:

```
[RenderCache] STORE Root/MainMenuPage/FeatureBox
[RenderCache] HIT Root/MainMenuPage/FeatureBox
[RenderCache] MISS (no entry) Root/SpinnersPage/Spinner
[RenderCache] FRAME — hits: 3, misses: 2, stores: 2, clears: 0, subtreeClears: 0, entries: 3, hit rate: 60% | MEASURE hits: 12 misses: 1 entries: 9 | PRUNE render: 3 sizes: 9 retainedChecks: 0 dropped: 0+0
```

Redirect with `2>render.log` to capture without interfering with the TUI.

### Checking What the Cache Serves

When a view does not update, one question splits the search in two: is the
cache serving it a picture drawn from stale state, or is the new state not
reaching it at all? Two debugging switches answer it:

```sh
TUI_VERIFY_RENDER_MEMO=/tmp/memo.log TUI_VERIFY_MEASURE_MEMO=/tmp/memo.log swift run MyApp
```

With them on, every buffer and size the cache serves is rendered or measured
again, and the fresh result is what is drawn — the sizes kept across frames
included: an `.equatable()` view's or a `ForEach` row's, a hugging `List`'s
widest row, a `Table`'s `.fit` column width. So:

- **The view updates with them on.** The cache was serving it stale, and the
  log names the view's type and where it sits in the tree, with the first line
  that differed. Something that changes what the view draws is invisible to
  the cache: typically an `==` that ignores a field the view draws, or a value
  read in `body` that no state tracks — a global, a plain class, the clock.
  Route that value through `@State`, `@Environment`, an `@Observable` model or
  the view's own stored properties, and the cache will see it. If the log names
  a framework view with nothing of yours in it, that is a TUI bug: please
  report it with the log line.
- **It still does not update.** The cache is not the problem: the state is not
  reaching the view, and the log stays empty.

A buffer served to a measure that draws is checked by its size alone, because
a measure keeps nothing else of it.

The switches are a diagnostic, never a fix. They re-render everything the cache
serves, which costs more than the cache saves, and every difference they draw
they also report. Set without a path (`=1`), they keep the findings in memory
instead (`RenderCache.renderMemoMismatches`, `measureMemoMismatches`); the
Stress harness fails a run on any.

## How State Survives Re-Rendering

Each frame TUI renders evaluates `app.body` again and walks the view tree from the root,
so the views it meets are new values, built again by their parents' bodies. Not every body
runs, though. A memoized subtree whose cached buffer is still valid, such as a view of
yours whose fields are unchanged, an `.equatable()` view or a `ForEach` row over an
`Equatable` element, is served from the render cache, and nothing below it is visited. A lazy stack in a `ScrollView`, a `List` or
a `Table` renders only the rows in its window. Either way, `@State` values persist: while a view stays in the
tree, its state is never reset to its initial value.

### Structural Identity

Each view in the tree has a **structural identity**: a path like `"ContentView/VStack.0/Menu"`.
This path is built automatically during rendering based on:
- The view's type name
- Its position among siblings (child index)
- Conditional branches (`true`/`false` for `if`/`else`)

A `ForEach` row is the exception to position: its identity is keyed by its element's `id`, so a row's `@State` goes with it when the rows are reordered, inserted or removed.

### Persistent State Storage

All `@State` values live in one `StateStorage`, owned by the app's `TUIContext`. Each value
is held in a reference box (`StateBox`), keyed by:
- The structural identity of the view that declares the property
- The property's declaration index within that view (0, 1, 2, ...) — or, for a `@State`
  inside an app's own `DynamicProperty`, a modifier or an enum's case, where inside the
  view it is declared, so that what the view's other fields hold never moves its key

Declaring `@State var count = 0` stores nothing. The `init` only records the default, in a
box of its own that belongs to no identity. The property is bound when its view renders:
the property walk, planned once per view type from its fields, visits them in declaration order
and points each `@State` at the box stored under the view's identity and that index. An
existing box keeps its value; a missing one is created with the default. The measure pass
binds the same way, under the same identity, so a view is measured and drawn with the same
values.

The key is the identity the view renders at, not the body it was constructed in. That is
what keeps two views an `if`/`else` or `switch` swaps between from sharing state: each branch
renders under an identity of its own.

Until its view first renders, a `@State` still points at the box its `init` made. That box
has no identity and no render cache, so a write to it requests no render. The first bind
replaces it with the stored box, so the written value is not kept either.

An `App` is not a view, so no render walk reaches it. `RenderLoop` binds the App's own
`@State` itself, at the identity at the root of the view tree, each frame before it evaluates
`app.body`, and marks that identity active so the prune at the end of the pass keeps it. A
write to it therefore invalidates the whole tree below the root, just as a write to a root
view's `@State` does.

### Re-Render Trigger

When a `State` value changes:

1. `StateBox.value`'s setter, once it has stored the value, calls `invalidateRender(for: identity)` on the box's invalidation sink: the link (`RenderCache.Link`) of the `RenderCache` of the `TUIContext` whose `StateStorage` bound it. That call only records the identity behind a lock, so a write from a background `Task` never touches the cache, and then calls `setNeedsRender()` on the `AppState` the link holds: the render state of the app the cache draws, which its `TUIContext` owns. Every app has its own, so a write asks its own app for a frame, under the transaction it was made in, and never another app in the same process
2. `setNeedsRenderForStateChange()` sets the `needsRender` flag and calls `AppState`'s observers. The observer `AppRunner` registers does not render: it only wakes the run loop, which may be blocked waiting for input. The loop checks the flag on each iteration (`foldPendingWork`), clears it and marks a frame due, and `FramePacer` renders that frame once the frame-rate cap has cleared. Any number of writes between two frames produce one frame
3. As the render pass begins, `RenderCache.beginRenderPass()` drains the recorded identities on the main actor. For each it drops what `clearAffected(by:)` would — the cached buffers and sizes of the identity, its ancestors and its descendants — in one walk of each table however many were recorded; sibling subtrees keep theirs
4. The App's `@State` is bound and `app.body` is evaluated again, and the tree is rendered. A memoized subtree whose cached buffer survived step 3 is served from the cache; every other view is rendered, and each composite view's `@State` is bound again to the same boxes, so it reads the values they now hold
5. The new `FrameBuffer` output is written to the terminal

A change made under another transaction than the one waiting gets a walk of its own first: a pass with nothing written, `RenderLoop.render(writesFrame: false)`, so that each change animates under its own transaction, as SwiftUI gives each an update. It is made as a `withTransaction` scope begins, if a change waits under another transaction; as one ends, if an `@Observable` change it made has spent a body's observation; and before a `@State` write or an observed one that its transaction does not cover. It costs nothing where no scope is in play, and is declined inside a frame's own walk, off the main actor and past eight between frames. See `AppState`'s "An Update For Each Transaction".

### Garbage Collection

At the end of each render pass, `StateStorage` drops the state of every identity that was
not marked active during the pass. A composite view marks its identity as it renders, so
the state of a view that has left the tree is dropped at the end of the first pass that
does not render it.

Some views stay in the tree without rendering, and their state is kept. The view above them
declares a retained subtree for the pass, and nothing under a retained root is dropped:
- a lazy stack, `List` or `Table`, for the rows outside its window
- a collapsed `DisclosureGroup`, for its content
- a memoized subtree served from the render cache, for everything below it
- `View.keepsStateWhileHidden(_:)`, for everything below it, for as long as it renders

The declaration is made again on each pass that renders the declaring view, so once that
view leaves the tree its subtree is dropped too. A row deleted from a windowed container's
data is not dropped by itself: its state stays as long as the container keeps retaining its
subtree, which for a `List` or `Table` is as long as it renders.

`ConditionalView` drops the inactive branch's state itself, but only on a render pass where
it renders a different branch from the one it rendered last, and never while measuring.
Outside a retained root the end-of-pass prune would drop that state anyway; under one, this
is what drops it — except under `View.keepsStateWhileHidden(_:)`, whose point is to keep it:
a page a `switch` leaves there has its state back when the `switch` returns to it, where
SwiftUI, and TUI everywhere else, gives it fresh state. A conditional that is not rendered, in a row outside the window or in a
memoized subtree served from the cache, notices the change on the next pass that renders
it, not on the frame the condition changed.

An `if` without an `else` drops its view's state the same way, on the render that finds it
empty (`StateStorage.dropOptionalContent(at:heldAt:)`). It has no branch step of its own:
it shares its identity with the wrappers written round it, so what it drops is everything
below that identity and, where it drew its view there itself, the view's own properties.
What those wrappers track is not the view's, and is left:
- the `onChange` slots claimed at that identity so far in the walk. They are claimed before
  their content draws, so none is the view's the `if` held, and one claimed in the walk
  survives the prune though the `if` unmarked the identity.
- the place a step below it where a `task(id:)` keeps its id, and an `onChange(of:)` handed
  on to its content's members its value, for as long as that content is being resolved or
  drawn (`StateStorage.keepingEffectAnchor(_:_:)`). The same wrapper inside the `if` is not
  round it, and goes.

An `AnyView` that hands its views to its container and then changes type drops everything
below its identity, and leaves the second of these alike.

There is no virtual DOM to diff: each rendered frame walks the view tree again and draws it
into a buffer, with state kept in `StateStorage` and memoized subtrees served from the
render cache. Terminal output is then diffed at the line level: only changed lines are written. See ["Output Optimisation"](#output-optimisation) for details on the output optimisation pipeline.
