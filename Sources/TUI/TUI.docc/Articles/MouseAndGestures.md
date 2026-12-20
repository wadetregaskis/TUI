# Mouse and Gestures

Respond to clicks, scrolling, and drags from the mouse or trackpad.

## Overview

The mouse already works. With no setup, buttons activate on a click, scroll bars drag, ``List`` and ``Table`` rows select, and ``ScrollView`` scrolls on the wheel. This page covers what you can add to your own views: gestures, context menus and raw mouse events.

Dragging one view onto another has a page of its own, <doc:DragAndDrop>, and so does copying text from the screen, <doc:SelectingText>.

## Gestures

High-level gesture modifiers cover the common cases. The two taps are a
``TapGesture`` and a ``SpatialTapGesture`` attached with `gesture` — see
SwiftUI Gestures, below, for how they rank against other gestures:

```swift
Text("Click me")
    .onTapGesture {
        // a left-click release on the view
    }

Text("Click me")
    .onTapGesture { cell in
        // the same, given the cell it landed on: cell.x, cell.y in the
        // view's own cells, or the terminal's with coordinateSpace: .global
    }

Text("Double-click me")
    .onTapGesture(count: 2) {
        // fires on the second click of a double-click
    }

content
    .onScrollGesture { direction in
        // direction is .up, .down, .left, or .right
    }

content
    .onScrollWheel { direction in
        // return false to decline the tick: the ScrollView or List around
        // the view scrolls instead, as though the view weren't there
        return canScroll(direction)
    }

content
    .gesture(
        DragGesture(minimumDistance: 0)
            .onChanged { drag in
                // from the press on: drag.location and drag.translation give
                // the current cell and the displacement from drag.startLocation
            }
            .onEnded { drag in
                // the release
            })

content
    .onHover { isHovering in
        // true when the cursor enters the view's region, false when it leaves
    }
```

Horizontal scrolling (`.left` / `.right`) is produced by a trackpad swipe or a
shifted mouse wheel.

More of SwiftUI's pointer modifiers work as they do there:

- ``View/onLongPressGesture(minimumDuration:maximumDistance:perform:onPressingChanged:)``
  runs once the button has been held for the duration.
- `onContinuousHover(coordinateSpace:perform:)` reports where the pointer is as
  it moves over the view, as a ``HoverPhase``.
- ``View/pointerStyle(_:)`` changes the pointer's shape over the view, on the
  terminals that let an app choose it: iTerm2 from 3.5, Ghostty, kitty, foot
  and xterm. Apple Terminal, Warp, WezTerm, Windows Terminal and anything
  inside tmux keep their own pointer. `TUI_POINTER_SHAPES=0` turns that off.
- ``View/onModifierKeysChanged(mask:initial:_:)`` hears Shift, Control and Option
  pressed and released on their own, where the terminal reports them (under the
  kitty keyboard protocol), so offer another route to what it reveals.

No terminal lets an app hide the pointer. Some hide it themselves while you
type, but it comes back as soon as the mouse moves, so SwiftUI's
`pointerVisibility(_:)` isn't available. A game steered by the pointer can show
a crosshair instead, where the terminal draws one:

```swift
Arena()
    .pointerStyle(.rectSelection)
```

## SwiftUI Gestures

SwiftUI's gesture values work here, on the left mouse button. Build one, give it
its callbacks, and attach it with ``View/gesture(_:including:)``:

```swift
Text("Tap or drag")
    .gesture(TapGesture(count: 2).onEnded { open() })
    .gesture(DragGesture().onChanged { drag in move(by: drag.translation) })
```

``TapGesture``, ``SpatialTapGesture``, ``LongPressGesture`` and ``DragGesture``
behave as macOS's do, measured: a tap ends on a release over the view, a long
press is `true` from the press and ends at its minimum duration with the button
still down, and a drag starts at its minimum distance with the press as its
start. A location is a `CGPoint` and a translation or a velocity a `CGSize`, as
SwiftUI's are, measured in cells: `CellPoint(location)` is the cell a location falls
in, and `CellSize(translation)` the nearest whole cells.

Most terminals report which cell the pointer is in, and these numbers are whole
there. While a view on screen reads a location, TUI asks the terminal whether it can
report pixels instead (xterm's SGR-Pixels mode), and where it can, a location is
fractional: 2.5 is half way across the third column. That is measured on Ghostty and
iTerm2. Nothing else changes: a click still hits the whole cell it is in, and every
terminal without the mode goes on as before. An ``View/onMouseEvent(subCellLocations:_:)``
handler can read the same through `MouseEvent.preciseX`, by asking with
`onMouseEvent(subCellLocations: true)`, and hears a held button's moves within a cell as
drags. `TUI_PIXEL_MOUSE=0` turns it off.

A ``GestureState`` holds what a gesture is doing while it runs, and goes back
to its initial value when the gesture is over:

```swift
struct Draggable: View {
    @GestureState private var offset = CGSize.zero

    var body: some View {
        Text("Drag me")
            .offset(offset)
            .gesture(DragGesture().updating($offset) { drag, offset, _ in
                offset = drag.translation
            })
    }
}
```

That makes a `GestureState` the place for what a drag holds while it runs, rather than a flag the gesture's
`onEnded` lets go of. Some terminals lose a release, when the button comes up outside the window, say, or behind a
multiplexer. The next press then cancels the gesture the lost release would have ended: its state resets, and its
`onEnded` doesn't run, before the new press begins.

When several gestures are under the pointer, the view's own come first — its
subviews', and a control's own press — and one attached with `gesture` gets the
pointer only if they fail. ``View/highPriorityGesture(_:including:)`` goes
before them and ``View/simultaneousGesture(_:including:)`` beside them, and a
``GestureMask`` turns either side off. Gestures combine as in SwiftUI, with
``Gesture/simultaneously(with:)``, ``Gesture/sequenced(before:)`` and
``Gesture/exclusively(before:)``. A gesture that is still undecided holds
up the ones after it, so a double tap written inside a single tap delays the
single tap until a second click can no longer come.

A control that acts on its click — a `Button`, a `Toggle`, a picker's option,
a tab — is a recognizer too (a gesture that watches the clicks and decides whether they are its own), as a plain-style button is on macOS. Released off
the control, its press fails and acts on nothing. Behind a gesture that has
not decided, it draws pressed at once and acts once that gesture gives up. A
gesture attached to it with `gesture` hears the press once it fails, so a
`DragGesture` on a button reports its end when the press is released off the
button.

A gesture has no keyboard route of its own, on macOS or here. A control keeps
its own — a `Button` attached to a gesture still activates on Return — and a
gesture on a plain view needs a key of the app's, or a terminal without mouse
reporting cannot reach it.

## Context Menus

`contextMenu(menuItems:)` attaches a pop-up of `Button`s to any view, anchored
at the click point:

```swift
Text("Right-click me")
    .contextMenu {
        Button("Duplicate") { duplicate() }
        Button("Delete", role: .destructive) { delete() }
    }
```

Selection, <kbd>Esc</kbd>, or a click outside dismisses it. A right-click that a
view does not handle bubbles to an ancestor menu, the way the wheel does.

Not every terminal will give you the right button: iTerm2 keeps it for its own
menu by default, so TUI also accepts <kbd>Ctrl</kbd>-click, and
<kbd>Shift</kbd>+<kbd>F10</kbd> opens the menu of whatever is focused.
A <kbd>Ctrl</kbd>-click is the secondary click: it never starts a text
selection, a scroll view's background passes it on to a menu around it — and
takes it as its click, focusing the scroll view, only where nothing else
does, and only if it is released inside the scroll view — and on a list's or
table's row text under `.textSelection(.enabled)` it
opens the row's menu, as a right-click there does. Where the row has none, the row takes
it as it takes one on its blank cells. A control that acts on a left press — a
button, a field, a toggle — takes it as its own click, menu or no menu: a
<kbd>Ctrl</kbd>-click on a button in a table's row presses the button, where a
right-click there opens the row's menu.

`onMenuOpen(_:)` reports the opening — of a `contextMenu` or of a ``Menu`` — to
any view above it, however the menu was opened. It exists for a specific
problem: when the app shows what was last chosen from a menu, choosing the same
item again changes nothing on screen and so reads as nothing having happened.
Clearing the display as the menu opens fixes that, and there is no other moment
to hang it on. TUI-specific; SwiftUI's menus are system-drawn, and their open
moment is not the app's to observe.

## Press-and-Hold

Pop-up menus — ``Menu``, a `.menu`-style ``Picker``, a `TextField`'s suggestion
list, and `contextMenu` — track the pointer while the button is held, the way a
Mac menu does: press to open, drag to move the highlight, release over an item
to choose it. Releasing anywhere else — the page behind, the menu's own frame, a
divider — dismisses without choosing. Once the menu is up, a press that starts on
one item and lifts on another chooses the one it *lifted* on: the press is not a
commitment.

Click-then-click works too; both gestures drive the same highlight. The two are
told apart by whether the pointer moved: a release that never left the cell it
was pressed on completes a **click**, and leaves the menu up to be picked from at
leisure. It also chooses nothing — not even when it lands squarely on an item.
The cell an opening click comes back up on is usually chrome (the trigger, or for
a `contextMenu`, anchored where you clicked, the menu's own top border), but a
drop-down with more options than fit below its control is placed *over* the
control, exactly as on a Mac, and then that cell is an item nobody aimed at.
Without both halves of the rule a quick click would open and shut the menu in one
gesture, leaving whatever happened to be under the pointer as the new value.

A pointer-opened menu deliberately starts with **nothing** highlighted, so a
release straight after the press cannot choose an item you never pointed at. The
first <kbd>↓</kbd> lands on the first item and the first <kbd>↑</kbd> on the
last.

## Raw Events

For full control, handle the raw event and return whether you consumed it.
Returning `false` lets the event keep propagating to views behind yours:

```swift
content
    .onMouseEvent { event in
        switch event.button {
        case .left where event.phase == .pressed:
            // handle a left press at event.x, event.y
            return true
        default:
            return false
        }
    }
```

The pointer coming in, moving and leaving (`.entered`, `.moved`, `.exited`) reaches the
handler as it reaches `onHover`: beside the views inside yours, which keep their own
hover whatever you return. Like `onHover`, the handler asks the terminal to report the
pointer's moves while its view is on screen.

Events come from the terminal's mouse reports, in the modern SGR encoding or the
legacy X10 one, and reach you as `MouseEvent` values. Each view that wants the mouse registers a hit-test region (the rectangle of cells where a click counts as its own) for its on-screen
rectangle; the dispatcher routes an incoming report to the front-most region
that contains the point.

### Layers Drawn Over a Control

A view drawn over a control, as a later layer of a `ZStack` or in an `.overlay`,
takes the control's clicks wherever it draws, as it does in SwiftUI. A "busy"
scrim stops the form under it being clicked again:

```swift
ZStack {
    form
    if isSaving {
        Color.black.opacity(0.4)   // a click on the form now lands on the scrim
        ProgressView()
    }
}
```

A layer draws where it shows a glyph, a colour of any strength, or any cell
inside a `Text`, spaces included. Where it draws nothing (`Color.clear`, a view at
`.opacity(0)`, the empty space a `.frame` puts round its content), or outside a
`.contentShape(_:eoFill:)` the layer was given, the click goes through to the
control. `.disabled(true)` on the layer does not let clicks
through; `.allowsHitTesting(false)` does, so a watermark or a decoration laid
over controls should carry it. Only clicks are taken: the pointer still hovers
the control under the layer, the wheel still scrolls it, and the keyboard still
reaches it.

`event.x` / `event.y` are **local to the view**: `(0, 0)` is its own top-left
cell, not the screen's. That holds when the view has been scrolled partly off
the top of an enclosing `ScrollView` too — the rows above the fold are hidden,
not renumbered, so the same cell keeps the same coordinates however the page is
scrolled. Only the rows still on screen can be clicked, and each reports where
it sits in the view.

## Choosing What the Mouse Reports

An app gets clicks, scrolling and drags unless it says otherwise. To change that for the whole app, use the `mouseSupport(_:)` scene modifier:

```swift
@main
struct MyApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .mouseSupport(.scrollOnly)
    }
}
```

The view modifier of the same name changes it while the app runs, for instance to hand the mouse back to the terminal for a moment.

``MouseSupport`` has four presets:

| Preset | What it enables |
|--------|-----------------|
| `.disabled` | No mouse reporting. The terminal keeps the mouse for its own text selection and links |
| `.scrollOnly` | Wheel / trackpad scrolling only |
| `.standard` | Clicks, scrolling, and drag tracking (the default) |
| `.full` | Everything, including every movement of the cursor |

A view that uses `onHover` or `onMouseEvent` asks for cursor movement by itself, so neither needs `.full`.

Two settings of the person running the app change what the mouse does. `TUI_SHIFT_CLICKS=0` leaves Shift-clicks to the terminal, which usually selects text with them. `TUI_FOCUS_FOLLOWS_POINTER=1`, or Focus Follows Pointer in the settings panel (F2) or the View menu, gives the keyboard to the control under the pointer as it moves, and an app can ask for that with ``Scene/focusFollowsPointer(_:)``. See <doc:FocusSystem> and <doc:EnvironmentVariables>.

## Topics

### Mouse Types

- ``MouseSupport``
- ``ScrollDirection``
- ``MouseEvent``
- ``MouseButton``
- ``MousePhase``

## See Also

- <doc:DragAndDrop>
- <doc:SelectingText>
- <doc:KeyboardShortcuts>
- <doc:FocusSystem>
