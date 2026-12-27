# Modals, Sheets, and Alerts

Present alerts, sheets and other overlays above the current screen.

## Overview

An alert or a sheet is a centred panel that dims the screen behind it and takes the keyboard. You can attach one to any view, wherever it is in the tree: TUI draws it at the top. <kbd>Esc</kbd> dismisses it, and the status bar says so while it's up. A presented panel can also be dragged by its title or border, and stays on screen. Help showing in the status bar doesn't move it, unless the bar's extra rows would cover it. A sheet can be resized too, and moved and resized from the keyboard (<doc:Presentation#Moving-and-resizing-a-sheet>).

## Alerts

Use `alert(_:isPresented:actions:message:)` for a titled alert with an
actions area and an optional message. Bind it to a `Bool` state:

```swift
struct ContentView: View {
    @State private var confirming = false

    var body: some View {
        Button("Delete") { confirming = true }
            .alert("Delete this item?", isPresented: $confirming) {
                Button("Delete", role: .destructive) { deleteItem() }
                Button("Cancel", role: .cancel) { keepItem() }
            } message: {
                Text("This action cannot be undone.")
            }
    }
}
```

An overload without the `message:` closure presents an actions-only alert.

An alert asked for while a sheet presented from a view inside it is up — or in
the same change as one, whichever modifier is written first — waits for the
sheet, as SwiftUI's does: the sheet is presented, and the alert once the sheet
is dismissed.

``View/dialogBorder(_:style:titleColor:)``, applied outside the `alert` or
`confirmationDialog`, sets the border of every dialog presented within the
view, whatever its form: its colour, its box-drawing characters, and the
colour of the title drawn in it. SwiftUI's dialogs take no styling, so this
one is TUI's own; a part left `nil` keeps the default.

```swift
ContentView()
    .alert("Delete this item?", isPresented: $confirming) {
        Button("Delete", role: .destructive) { deleteItem() }
    }
    .dialogBorder(.palette.accent, style: .doubleLine)
```

An alert puts its buttons side by side, and a confirmation dialog stacks
them, one to a line, as macOS 26 does. ``View/dialogButtonAxis(_:)`` chooses
for every dialog presented within the view. A row takes less room: a
confirmation dialog laid out in one keeps its stack's keyboard, opening on its
first button, which goes at the trailing end with Cancel just before it, as a
Mac's save question has long had them.

```swift
DocumentView()
    .confirmationDialog("Close without saving?", isPresented: $closing) {
        Button("Close") { close() }
        Button("Cancel", role: .cancel) {}
    }
    .dialogButtonAxis(.horizontal)
```

A document's own question, whether to save its changes, is always laid out in
a row.

Choosing **any** action dismisses the alert, as in SwiftUI — the action closure
does not flip `isPresented` itself. <kbd>Esc</kbd> *is* the `.cancel`-role
button: it runs that action if there is one (a disabled one is skipped) and
closes the alert either way, which is why `Cancel` above has something to do.
An alert with no cancel role simply closes, and no other action is conscripted
into the job.

An alert with no actions at all has a standard **OK**, as SwiftUI's does, so
`.alert("Saved", isPresented: $saved) {} message: { … }` still has a button to
close it with; and a confirmation dialog with no `.cancel`-role button has a
standard **Cancel** below its own. Each does nothing but close the dialog.

Each action is a separate focusable control: <kbd>Tab</kbd> moves between them
in drawn order and <kbd>Return</kbd> activates the focused one. A dialog opens
with the focus on its default button, as a Mac's does, so <kbd>Return</kbd>
chooses that one until the focus moves. The default button is the one marked
`.keyboardShortcut(.defaultAction)`; where none is, it's the first button that
isn't a Cancel, unless that one is destructive. A dialog with no default
button it can choose, because there's none or it's disabled, opens on Cancel.

### Alerts for an error or a value

``View/alert(isPresented:error:actions:)`` presents an alert describing a
`LocalizedError`: its `errorDescription` is the title, and its
`recoverySuggestion`, if it has one, the message. A `nil` error withholds the
alert. ``View/alert(isPresented:error:actions:message:)`` hands the error to the
closures, so the buttons and the message can depend on it:

```swift
.alert(isPresented: $showingError, error: saveError) { _ in
    Button("OK") {}
} message: { error in
    Text(error.recoverySuggestion ?? "")
}
```

The `presenting:` overloads, such as
`alert(_:isPresented:presenting:actions:message:)` and
`confirmationDialog(_:isPresented:titleVisibility:presenting:actions:message:)`,
do the same for any value: the closures receive it, and while it is `nil`
nothing is presented.

```swift
.confirmationDialog("Delete file?", isPresented: $confirming, presenting: fileToDelete) { file in
    Button("Delete \(file.name)", role: .destructive) { delete(file) }
}
```

## Confirmation Dialogs

`confirmationDialog(_:isPresented:titleVisibility:actions:message:)` is the same
host with its buttons **stacked vertically** — an action sheet — and the
`.cancel` role sorted to the bottom. `titleVisibility: .hidden` suppresses the
title.

```swift
Button("Delete item…") { confirming = true }
    .confirmationDialog("Delete this item?", isPresented: $confirming) {
        Button("Delete", role: .destructive) { choice = "deleted" }
        Button("Cancel", role: .cancel) { choice = "cancelled" }
    } message: {
        Text("This action cannot be undone.")
    }
```

Dismissal works exactly as it does for an alert, Escape included.

### Dialogs and quitting

By default an alert or dialog that asks a question — more than one button, a destructive
one, or a critical severity — keeps the quit key from quitting until it is
answered, and a one-button notice doesn't. ``View/dialogPreventsAppTermination(_:)``,
applied after the `alert` or `confirmationDialog`, says otherwise, and
``View/presentationPreventsAppTermination(_:)`` on a sheet's, cover's or popover's
content does the same for those. While one is up the status bar stops offering
the quit key; ⌃\\ still asks, and quits at a second press. See
<doc:ScenesAndQuitting>.

## Sheets

`sheet(isPresented:onDismiss:content:)` presents any content you like, in the same
centred, screen-dimming panel:

```swift
struct ContentView: View {
    @State private var showingDetails = false

    var body: some View {
        Button("Show details") { showingDetails = true }
            .sheet(isPresented: $showingDetails) {
                DetailView()
            }
    }
}
```

The optional `onDismiss:` closure runs on the presented → dismissed
transition, whatever cleared the binding — a Close button, a key press, or a
programmatic change.

A sheet dismissed while something presented from it is up takes that with it,
as SwiftUI does: an alert or a confirmation dialog in it is dismissed, its
binding set false, so it does not come back the next time the sheet is
presented. So is a popover in it, a little sooner than SwiftUI: SwiftUI
leaves the popover's binding true until the sheet is presented again, and
clears it then. A sheet or a cover presented from it goes too, and its
`onDismiss` runs, before the outer sheet's, but its binding is left as it
was: presented again, the outer sheet presents it again.

`modal(isPresented:onDismiss:content:)` is the same presentation under TUI's own
name. Its always-on form, `modal { … }`, is for content that should be presented
for as long as its host is on screen.

### Moving and resizing a sheet

The reader can move a sheet and change its size, with the mouse or the keys.
Its bottom and right edges and its bottom-right corner carry the grips a
`.userResizable()` view draws: a handle in the middle of each edge and a mark on
the corner, lit under the pointer. Dragging an edge or the corner resizes the
sheet. While the sheet is centred it grows or shrinks on both sides; once it has
been moved off centre, the opposite edge stays put. Dragging the title row or the
left edge moves it. Either way it stays on screen and no smaller than 16 × 4.

From the keyboard, Tab reaches two stops after everything in the sheet:

- **Resize**: the grips breathe. The arrows change the width (← →) and the
  height (↑ ↓) as a drag of the edge would, five cells at a time with Shift.
  <kbd>Home</kbd> puts the sheet back at its own size.
- **Move**: the sheet's border breathes, apart from its grips. The arrows move
  the sheet, five cells at a time with Shift, and <kbd>Home</kbd> centres it again.

Content that draws no box of its own (a `VStack` rather than a ``Dialog``, a
``Panel`` or a `.border()`) has no grips or border to breathe, so there the
background of its edge cells breathes instead, in the focus colour a list's
cursor row breathes in, with every glyph left as drawn: the bottom row and the
right column for Resize, the top row and the left column for Move, the edges
the pointer drags for each.

The status bar names the keys while either stop has the focus. A sheet only one
row tall has nothing to resize, so it gets only the Move stop. A sheet with detents
rests on the bottom edge and has its grabber instead (<doc:Presentation#The-grabber>), and
alerts, confirmation dialogs and full-screen covers have neither stop.
<kbd>Esc</kbd> still dismisses the sheet from either stop.

A sheet does not save the size or place the reader gives it. The open and save
panels are the exception: they remember their size (<doc:FilePanels>).

### Styling and sizing

On the presented content, ``View/presentationBackground(_:)`` (or
``View/presentationBackground(alignment:content:)`` for a view) fills the
sheet's background, and ``View/presentationCornerRadius(_:)`` picks its corners:
`0` square, any other radius rounded, `nil` the appearance's. Calling
``View/presentationBackdropDimming(_:)`` with `.hidden` on a sheet's content
keeps the page behind the sheet undimmed — useful for image, tone or colour
inspectors where live preview fidelity matters — while keeping the backdrop
inert to keyboard and pointer input. A dialog hugs its
content up to a preferred body width, 100 cells by default;
``View/dialogPreferredWidth(_:)`` raises or lowers it, for a dialog built around
a wide table, say.

### A Sheet for an Item

As in SwiftUI, there is also an item-driven overload,
`sheet(item:onDismiss:content:)`: a non-`nil` `Identifiable` value presents
the sheet, built from the unwrapped item, and clearing the binding dismisses
it:

```swift
@State private var editing: Row?

List(rows, selection: $selection) { ... }
    .sheet(item: $editing) { row in
        EditView(row)
    }
```

The item's **id is the sheet content's identity**: move the selection to
another row while the sheet is up and the editor is a *different view*, with
`@State` of its own, rather than the same editor handed a new row to describe,
still holding the previous row's half-typed draft. Each row's editor **keeps its
state while the sheet is up**: move back to a row and its editor is as it was
left — its draft, its scroll position, where the focus was — with its
`onAppear`/`task` run again, as a tab's are when it comes back into view.
Switching rows runs no `onDismiss`; dismissing the sheet drops every row's
state, so presented again a row starts fresh. Up to 16 rows left behind keep
theirs. The same is true of `fullScreenCover(item:onDismiss:content:)` and
`popover(item:attachmentAnchor:arrowEdge:content:)`.

SwiftUI on macOS keeps one editor for every row instead, handing it the new
row. To get that here, keep the state in the view that presents the sheet, or
present on a flag (`sheet(isPresented:)`) and read the row in the content.

### Insisting on an answer

``View/interactiveDismissDisabled(_:)`` takes away the reader's own ways out.
SwiftUI's gesture is a downward swipe; a terminal's are **Escape** and a click
outside, so those are what it suppresses — Escape stops being offered on the
status bar at all, rather than being offered and doing nothing. It holds from
anywhere inside the presented content, a view of your own or under other
modifiers, as SwiftUI's does.

```swift
.sheet(isPresented: $editing) {
    Editor()
        .interactiveDismissDisabled(hasUnsavedChanges)
}
```

Everything programmatic still closes it: a `Done` button flipping the binding,
`@Environment(\.dismiss)`, or the app clearing it once whatever the sheet was
insisting on is done. Alerts and confirmation dialogs are unaffected — Escape
there chooses the `.cancel` button, which is an answer rather than a dismissal.

### Becoming a Full-Screen Cover

Where `\.verticalSizeClass` is `.compact` — in a terminal shorter than 24 rows,
or where an app writes it — a sheet is presented as a full-screen cover, as
SwiftUI's is on an iPhone in landscape.
`presentationCompactAdaptation(.none)` or `(.sheet)` on its content keeps it a
sheet, and `(.fullScreenCover)` makes it a cover in a horizontally compact
class too. Becoming a cover is not a dismissal: `onDismiss` does not run, and
the content keeps its state.

## Sheet heights: detents

By default a sheet is as tall as its content. ``PresentationDetent`` overrides
that, applied to the sheet's **content**:

```swift
.sheet(isPresented: $showing) {
    Settings()
        .presentationDetents([.medium])
}
```

`.medium` is half the available height, `.large` all of it, `.fraction(_:)` a
share of it, and `.height(_:)` an exact number of **rows** (a terminal has no
`CGFloat`). `.custom(_:)` takes a type of your own, a
``CustomPresentationDetent``, whose `height(in:)` answers in rows from the
largest height a detent can be and the environment — or `nil`, to make the
detent unavailable:

```swift
struct BarDetent: CustomPresentationDetent {
    static func height(in context: Context) -> Int? {
        max(5, context.maxDetentValue / 4)
    }
}
```

The height goes to the sheet's own **box**. In SwiftUI a sheet is a card with
its own material, so a detent is always visible as that card; a terminal sheet
has no material of its own — the content *is* the sheet — so the outermost
container in it (``Dialog``, ``Panel``, ``Card``, `.border()`) renders exactly
that tall and encloses the slack as empty interior. Content that can fill the
space fills it as usual: a `List`, a `ScrollView`, anything with a `Spacer`
sees the detent as its available height. Content with no box has nothing to
stretch, so it keeps its own size — a detent cannot make a bare `Text` taller,
and does not try by painting blank rows under it.

A sheet with detents rests on the **bottom edge** of the content area, centred
across it, as a sheet with detents does on a phone: its height is what changes,
and the edge it grows from stays put. Unlike a sheet without detents it is not
dragged by its border — its place is the edge. On a short terminal two detents
can come to the same number of rows (`.medium` and `.height(5)` of a 10-row
content area); they are then one height.

It must be the content's **outermost** modifier — the
detent is the height the content is rendered *into*, so it has to be readable
before that render happens, which is why it rides the view's type rather than a
preference. (An `if` in the sheet's builder is fine; another presentation
modifier such as ``View/interactiveDismissDisabled(_:)`` is fine either way
round. Anything else you wrap it in is not.)

### The grabber

A sheet with two detents or more opens at the smallest — each time it is
presented, and for each item a `sheet(item:)` is presented for — and has a
**grabber**: a
rule across its top edge with a handle in the middle — the divider of a
``VSplitView``, between the sheet and the page — inside the detent's height.
Content that draws its own box, a ``Dialog`` or a `Panel`, has the handle in
its box's top edge instead, beside its title, so the sheet has one top edge
rather than a rule and a border a row apart. It is a focus stop after the
sheet's own controls:

| Key | Moves the sheet to |
|---|---|
| ↑ | the next larger detent |
| ↓ | the next smaller detent |
| ↖ ↘ (Home, End) | the smallest, the largest — where the terminal sends them (below) |
| ↩ or Space | the next, round to the smallest after the largest |

↑ and ↓ reach the app in every terminal measured. Some terminals may keep a bare
↖ and ↘ to scroll their own buffer, so treat those two as a convenience, and ↑
and ↓ as the route that always works.

A mouse drags the rule, and the sheet snaps to the nearest detent as the
pointer moves. Bind `selection:` to see where the reader put it, or to move it
yourself:

```swift
@State private var detent: PresentationDetent = .medium

.sheet(isPresented: $showing) {
    Settings()
        .presentationDetents([.medium, .large], selection: $detent)
}
```

``View/presentationDragIndicator(_:)`` with `.hidden` takes the grabber away —
its rule, its focus stop and its drag together — and the binding is then the
only way the sheet changes height. A sheet with one detent has no grabber,
whatever the indicator says: there is nowhere to drag it.

The wheel over a sheet with a grabber is its content's, as the wheel is
everywhere else in a terminal app, unless the content asks otherwise with
``View/presentationContentInteraction(_:)``:

| Content interaction | The wheel over the sheet |
|---|---|
| `.automatic` | scrolls the content, and never resizes the sheet |
| `.scrolls` | scrolls the content; where it can scroll no further that way — or has nothing to scroll — moves the sheet to the next detent |
| `.resizes` | pulled down, grows the sheet first, and scrolls the content once the sheet is at its largest; pushed up, scrolls the content back first, then shrinks the sheet |

The wheel moves the sheet one detent at a time, at most one every quarter of a
second, so one turn of a wheel or flick of a trackpad does not sweep through
every detent; the ticks in between are spent on the sheet, and do not scroll
the content either. (SwiftUI's `.automatic` on a phone grows a resizable sheet
before its content scrolls; ask for `.resizes` for that order.)

Where the content scrolls, the sheet hears the wheel at the content's end only
once the content passes it on, as any nested scroller passes the wheel to the
one around it: the ticks that reach its end are held for
``View/scrollChainingDelay(_:)`` — two seconds by default — so a flick that
finishes scrolling the content does not go on to move the sheet. Under
`.scrolls` the sheet grows once the wheel has pushed at the content's end for
that long, and under either it shrinks once the wheel has pushed at the
content's top. `.scrollChainingDelay(.zero)` on the content moves the sheet at
once; content with nothing to scroll never holds the wheel.

### A live page beside the sheet

A detented sheet whose content says
``View/presentationBackgroundInteraction(_:)`` with `.enabled` leaves the
page behind it live. A terminal cannot draw a live page *under* a sheet —
whatever the sheet hid, Tab and the arrow keys could still reach — so the
sheet docks at the bottom of the content area and the page is laid out in the
rows above it, as the two panes of a ``VSplitView`` are:

```swift
List(notes, selection: $selected) { note in Text(note.title) }
    .sheet(isPresented: $showingDetail) {
        NoteDetail(note: selected)
            .presentationDetents([.height(8), .medium, .large])
            .presentationBackgroundInteraction(.enabled(upThrough: .medium))
    }
```

```text
Centred modal sheet (page dimmed & inert):
┌────────────────────────────────────────────┐
│  (dimmed page behind sheet)                │
│      ╭─ Details ───────────────────╮       │
│      │ Name:   Ganymede            ║       │
│      │ Radius: 2,634 km            ║       │
│      │                             ║       │
│      ╰───────────═══════───────────╝       │
│  (dimmed page behind sheet)                │
└────────────────────────────────────────────┘

Bottom-docked detented sheet (live page above):
┌────────────────────────────────────────────┐
│ ▸ Ganymede            (live, focusable)    │
│   Europa                                   │
│   Callisto                                 │
│╭─ Note Detail ────────═══════─────────────╮│
││ Largest moon in the solar system.        ││
││ Press ↑/↓ on grabber to change detent.   ││
│╰──────────────────────────────────────────╯│
└────────────────────────────────────────────┘
```

- **The sheet is a band.** It spans the content area, as a split view's pane
  does: its box — a `Dialog`, `Panel`, `Card` or `.border()` — takes the
  whole width, at every detent. A ``View/presentationSizing(_:)`` the content
  names still sizes it (`.fitted` is a card centred where the band would be),
  and content with no box keeps its own width — and its own height, so the
  page is laid out down to the rows it draws, not to its detent, with nothing
  blank between the two. (Opened, such a sheet is drawn for a frame under a
  page laid out by its detent, before the page takes the rest.)
- **The page is shorter.** It is laid out in the rows the sheet leaves, as a
  terminal resize would lay it out: a `GeometryReader` or
  `containerRelativeFrame` sees the shorter height, a list scrolls in it, and
  a lazy stack's rows come and go (`onAppear`, `onDisappear`) as the sheet
  changes height. On a phone the page keeps its height under the sheet.
- **The focus moves between them with Tab.** Presenting moves the focus into
  the sheet, as every sheet does; Tab and Shift-Tab carry it to the page and
  back, and a click on the page focuses what it lands on. The sheet keeps
  nothing hidden: no row of the page is ever under it.
- **Each keeps its own keys.** A `.keyboardShortcut` in the sheet fires while
  the focus is in the sheet, and the page's while it is on the page. A key
  equivalent the sheet does not bind still reaches the page's, but Return and
  Escape — the default and cancel buttons — are the sheet's alone while the
  focus is there, and an alert opened in the sheet holds the page's keys as
  any alert does. The framework's own chords, such as a split view's ⌃S for
  its sidebar, follow the same rule. Escape dismisses the sheet only with the
  focus in it; with the focus on the page, Escape is the page's (a
  `NavigationStack` there goes back). An `onKeyEvent` handler is not focus-scoped, in either pane: it
  hears keys wherever the focus is, as it does beside a `.focusSection()`.
- **A modal again, when it must be.** At a detent taller than
  `.enabled(upThrough:)` allows the sheet is a modal: the page is dimmed and
  inert, and the sheet takes the focus — shrunk back, it leaves the focus
  where it is. It is a modal as well where the page would keep fewer than
  three rows or the sheet would have fewer than three, so on a short terminal
  the feature comes to an ordinary sheet; and a sheet without detents, whose
  height only its content knows, stays a modal dialog, as an undetented sheet
  covers the page on a phone. A sheet presented from inside a modal sheet, a
  full-screen cover or a popover is a modal too: what is behind it holds the
  keyboard, and is not a page the two could share. And so is one presented
  from a row of a `List` or a lazy stack that the shortened page leaves out
  of its window: docked, it would go with its row, and the page would grow
  back and bring both again, frame after frame. Shown for a frame and gone,
  it comes back as a modal, for as long as it stays presented — a
  `sheet(item:)` switched to another item included, since its row has not
  moved. Only a
  presenter its own dock left out of a window: one drawn behind a modal, a
  context menu or a `.dimmed()` for a frame, or away for a frame with its
  tab, its branch or a collapsed disclosure group — inside a `List` or not —
  docks again when it is back.
- **The page's pop-ups open over it.** A page's drop-down, menu or tooltip
  opens over the sheet as it opens over anything else on the page.

The height the page is laid out at is known before the page is drawn — from
the sheet's detent, read as the frame begins — so moving the sheet lays out
the page again once, on the same frame. A `sheet(item:)` that opens is drawn one
frame over the page's bottom rows before the page makes room: its content is
not known until the item is. Likewise, the frame after the view that
presented a sheet stops being drawn — its page navigated away from with the
sheet up — is laid out short by the sheet's rows, and the next takes them back.

## Popovers

A sheet centres a panel over the dimmed screen; a **popover** stays next to the
thing it belongs to. It is a bordered
panel anchored to the presenting view, over a page that is *not* dimmed —
the same presentation `.contextMenu` and the `Picker` drop-down use, with your
content instead of menu rows. <kbd>Esc</kbd> closes it, and so does a click
anywhere outside it.

```swift
Button("Details") { showing = true }
    .popover(isPresented: $showing) {
        VStack(alignment: .leading) {
            Text("Ganymede").bold()
            Text("Largest moon in the solar system")
        }
    }
```

`arrowEdge` decides which side it sits on — a terminal draws no arrow, but the
edge still means something: left out (`nil`, the default) or `.bottom` puts it below the view,
`.top` above, `.leading` / `.trailing` beside. `attachmentAnchor` decides where
along that edge: `.rect(.bounds)` centres it on the view, `.rect(.rect(_:))` on
a rectangle in the view's cells (an `Anchor<CellRect>.Source`, as SwiftUI's
takes an `Anchor<CGRect>.Source`), and `.point(_:)` puts it at a unit point
within it.

### In a compact size class

On iOS a popover in a compact size class is presented as a sheet, and TUI
does the same where `\.horizontalSizeClass` or `\.verticalSizeClass` is
`.compact`: in a terminal narrower than 80 columns or shorter than 24 rows, or
where an app writes `.compact`. An app that writes `.regular` keeps its
popovers however small the terminal. The content decides otherwise
with `presentationCompactAdaptation(_:)`: `.none` and `.popover` keep the
popover, `.fullScreenCover` covers the content area, and
`presentationCompactAdaptation(horizontal:vertical:)` answers each class
apart, the vertical one winning where both are compact. The presenting view
keeps its state when the class changes while the popover is up; the content
starts over, as another presentation.

```swift
Button("Details") { showing = true }
    .popover(isPresented: $showing) {
        Details()
            .presentationCompactAdaptation(.none)
    }
```

A pop-up of *choices* anchored to a control is still better spelled ``Menu`` or
`contextMenu(menuItems:)`; `.popover` is for arbitrary content.

A ``Menu`` and a pop-up ``Picker`` can be opened from code too. Each takes an
optional `isPresented:` binding, an extra of TUI's that SwiftUI doesn't have:

```swift
Menu("Actions", isPresented: $isShowingActions) {
    Button("Rename") { rename() }
}
Picker("Theme", selection: $theme, isPresented: $isChoosingTheme) {
    Text("Light").tag(Theme.light)
    Text("Dark").tag(Theme.dark)
}
```

Set the binding to `true` and the menu opens with the keyboard, wherever the
focus was. Choosing an item or pressing <kbd>Esc</kbd> sets it back to `false`.

## Full-screen covers

`fullScreenCover(isPresented:onDismiss:content:)` replaces the page rather than
floating over it: the content fills the area between the window's top and
bottom bars, nothing shows through, and — unlike a sheet — it cannot be dragged,
because there is nowhere for it to go.

## Notifications

Notifications are toast-style messages that appear briefly and then fade,
**without** dimming or blocking the background. Post them from anywhere — they
are delivered out of band, not declared in the view tree — and every scene
draws them over its content, between the window's bars and above any sheet or
alert. There is no host to add:

```swift
// From a button's action, a task, a callback — anywhere:
NotificationService.current.post("Saved!", duration: 2.0)
```

Because the scene draws them, not the view that posts, a notification survives
navigation between screens.

A ``NotificationStyle`` says what a notification is about. Each style draws the
toast's border and a leading glyph in the palette's colour for it, so the
meaning never rests on colour alone:

```swift
NotificationService.current.post("Upload failed", style: .error)
```

A toast stays for its `duration`, three seconds unless you give another, or
until it is dismissed where the duration is `nil`. Every post returns a
``NotificationID`` for ``NotificationService/dismiss(_:)``:

```swift
let saving = NotificationService.current.post("Saving…", duration: nil)
try await document.save()
NotificationService.current.dismiss(saving)
```

Each ``NotificationPlacement`` — a corner, or the middle of the top or bottom
edge — is a channel that stacks its own toasts, newest nearest its edge, so an
app can use several at once. A stack shows the oldest toasts that fit; the rest
wait for room, their timers too, so each is shown for its whole duration. Where two stacks need the same cells, as the
middle and a corner of one edge do in all but a wide window, the one that came first keeps its place and the other
starts beyond it. A post that names no placement goes to the service's ``NotificationService/defaultPlacement``:

```swift
NotificationService.current.post("Copying 12 files…", placement: .bottom)
NotificationService.current.post("Disk full", style: .error, placement: .topTrailing)
```

A toast can draw any views in place of a message. The closure is called each
frame the toast is drawn, so what it shows is live:

```swift
NotificationService.current.post(style: .success) {
    HStack {
        Text("Exported")
        Text(fileName).bold()
    }
}
```

A toast can carry buttons, on its last row at its trailing edge. Choosing one
runs its action and dismisses the toast:

```swift
NotificationService.current.post(
    "Deleted 3 files", style: .success,
    actions: [NotificationAction("Undo") { restore(files) }])
```

The keyboard always reaches them. **F6** moves the focus to the newest toast,
to its first button if it has any, F6 again to the next older one, and past
the oldest back where it was; Tab reaches them too, after the page. Return
chooses the focused button and Escape dismisses the focused toast. The status
bar names F6 while a toast is up. A keyboard shortcut of your app's on F6
comes first: F6 runs it, the bar doesn't name F6, and Tab still reaches the
toasts. One posted with `duration: nil` and no actions gets a Close button.

A toast's text can be copied. Drag over it to select part of it, then press
Control-C; or move to the toast with F6 and press Control-C to copy all its text.
While a toast has the focus, Control-C is the toast's, even where your app has a
keyboard shortcut on it. See <doc:SelectingText>.

A toast waits while you read it. While the pointer rests on it, the focus is on
it or some of its text is selected, its time stands still, and once none of them
is so, it carries on where it stopped. One caught as it begins to fade comes back, with a couple of seconds
to go.

A ``NotificationLayer`` says whether a toast is drawn above the sheets, alerts
and dialogs presented over the window (`.abovePresentations`), or below them
(`.belowPresentations`). One above stays
reachable while a sheet is up: F6 moves the focus to its buttons, and Escape
closes the sheet unless the toast has the focus. One below is drawn under the
sheet, out of reach, and its timer waits until the sheet closes. If the pointer
is resting on it when the sheet closes, it goes on waiting until the pointer
leaves. Without a
layer, a post through ``NotificationService/current`` goes above, and one
through a view's `@Environment(\.notificationService)` belongs to the view's
window — or to the sheet or alert it is in — and goes below what is presented
over that:

```swift
@Environment(\.notificationService) private var notifications

var body: some View {
    let notifications = notifications
    Button("Save") {
        save()
        notifications?.post("Saved")    // the window's: under any sheet over it
    }
}
```

A window's toast is drawn while that window is in front, and waits, its timer
too, while another window is. One whose window closes before it is shown —
"Saved", then `dismissWindow()` — is drawn in the window in front. Likewise a
sheet's or an alert's toast that outlasts it belongs, once it closes, to what
was beneath it: on top of the sheet it was presented over, not under it.

A text notification can also be posted on the desktop, where the person sees
it from another window: ``NotificationDesktopDelivery``. `.never`, the default,
draws only the toast; `.whenInactive` posts it on the desktop too while the
terminal's window doesn't have the focus, where the toast would go unseen; and
`.always` posts it whatever has the focus. It goes through the
terminal where the terminal posts one (Ghostty and iTerm2), which shows it
only while its window isn't in front, so there `.always` reaches the desktop
no more often than `.whenInactive` does; elsewhere this
machine posts it itself, with `osascript` on macOS or `notify-send` on Linux,
but only where the person is at this machine — never over ssh. On Windows
neither terminal posts one and there is nothing to post it with, so it stays
a toast. On macOS
those are Script Editor's notifications, shown only where System Settings ▸
Notifications ▸ Script Editor allows them (<doc:Troubleshooting>). One or the
other, never both. The person running the app can turn this machine's own
posting on or off with `TUI_SYSTEM_NOTIFICATIONS`, and every route off with `TUI_NOTIFICATIONS=0` (<doc:EnvironmentVariables>). It is one-way: no buttons, and nothing reports whether it
was seen.

```swift
NotificationService.current.post("Build finished", style: .success, desktop: .whenInactive)
```

In a test, a ``TestApp`` draws a queue of toasts of its own, on its test clock,
so tests running at once never draw each other's: it shows what its views post
through `@Environment(\.notificationService)`. A post through
``NotificationService/current`` goes to the process's queue, which no
`TestApp` draws, so post through the environment what a test should see
(<doc:TestingYourApp>).

## Open and Save Panels

`fileImporter`, `fileExporter` and `fileMover` draw their panels in the terminal.
They have a page of their own: <doc:FilePanels>.

## Topics

### Presentation

- ``PresentationDetent``
- ``CustomPresentationDetent``
- ``PresentationSizing``
- ``PresentationBackgroundInteraction``
- ``PresentationContentInteraction``
- ``PopoverAttachmentAnchor``
- ``PresentationAdaptation``

### Notifications

- ``NotificationService``
- ``NotificationStyle``
- ``NotificationID``
- ``NotificationPlacement``
- ``NotificationAction``
- ``NotificationDesktopDelivery``
- ``NotificationLayer``

## See Also

- <doc:FilePanels>
- <doc:Navigation>
- <doc:StatusBarGuide>
