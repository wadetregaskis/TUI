# Lists, Tables, and Stacks

Choose the right vertical collection container and learn the selection, keyboard navigation, reordering, and scrolling behaviour shared by `List` and `Table`.

## Overview

TUI offers four main ways to arrange vertical rows of data: ``VStack``, ``LazyVStack`` inside a ``ScrollView``, ``List``, and ``Table``. Pick the lightest container that provides the interaction model you need, then read <doc:ListGuide> or <doc:TableGuide> for the details of `List` or `Table`.

## Choosing a Container

| Container | Layout & columns | Rendering work | Scrolling | Selection & focus chrome | Sorting & column customisation | Editing & reordering |
|-----------|------------------|----------------|-----------|--------------------------|--------------------------------|----------------------|
| **``VStack``** | Single column of arbitrary views | Eager `O(N)` — builds every child every layout | None (wrap in ``ScrollView`` if needed) | None (each child handles its own focus) | None | None |
| **``LazyVStack`` in ``ScrollView``** | Single column of arbitrary views | Windowed `O(visible)` — builds only visible rows | Explicit ``ScrollView`` | None (plain scrolling content) | None | None |
| **``List``** | Single column with optional sections, headers, footers, badges, and outlines | Windowed `O(visible)` | Built-in | Built-in cursor, single/multi-selection, and gutter mark | None | Built-in `onDelete`, `onMove`, `swipeActions`, drag & keyboard reorder |
| **``Table``** | Multi-column grid with headers, alignment, resizing, and outlines | Windowed `O(visible)` | Built-in (vertical and horizontal) | Built-in cursor, single/multi-selection, and gutter mark | Built-in `sortOrder`, ``TableColumnCustomization``, column menu | Built-in `onMove`, drag & keyboard reorder |

Two specialised containers sit beside these:

- Reach for **``Form``** when building labelled settings or input screens rather than selectable data collections (see <doc:TextInputAndForms>).
- Reach for **``Grid``** when you need fixed two-dimensional row-and-column alignment without virtualisation, sorting, or row selection (see <doc:LayoutSystem>).

At a glance, ``List`` focuses on single-column items with a leading selection mark, while ``Table`` aligns labelled columns under a sortable header:

```text
List                                 Table
╭─ Mailboxes ────────────────────╮   ╭────────────────────────────────────────╮
│   Inbox                     12 │   │   Name ▾         Size     Modified     │
│ ● Starred                    3 │   │ ● README.md     4.2 KB    Today 09:14  │
│   Archive                  248 │   │   Package.swift 2.8 KB    Yesterday    │
│   Trash                      1 │   │   Sources/         —      2 days ago   │
╰────────────────────────────────╯   ╰────────────────────────────────────────╯
```

## VStack and LazyVStack

You do not always need ``List`` or ``Table``:

- **Use ``VStack``** for small, fixed layouts — toolbars, inspector panels, grouped cards, or a handful of items — where you want every child laid out eagerly with full SwiftUI layout negotiation and no scrolling overhead. See <doc:LayoutSystem>.
- **Use ``ScrollView`` with ``LazyVStack``** for long read-only streams — log viewers, chat transcripts, build output, or custom card feeds — where rows may number in the thousands but people do not select, sort, or reorder them with a list cursor. ``LazyVStack`` builds only the views on screen without adding selection chrome or stealing arrow keys for a row cursor. See <doc:ScrollingGuide> and <doc:KeepingYourAppFast>.

Once you need row selection, keyboard cursor movement, type-to-select, swipe actions, or drag-and-keyboard reordering, move up to ``List`` (<doc:ListGuide>) or ``Table`` (<doc:TableGuide>).

## Row Identity and Selection

``List`` and ``Table`` share the same row identity and selection model. Rows come from an `Identifiable` collection or a ``ForEach`` with an explicit `id:` key path. Give every row a stable identifier so focus, selection, and per-row state stay attached to the right item across sorts, insertions, and removals (see <doc:KeepingYourAppFast#Give-Your-Rows-a-Stable-Identity>).

Pass a binding to `selection:` to choose between single and multi-selection:

- **Single selection (`ID?`)** — `nil` when nothing is selected, or the selected row's identifier.
- **Multi-selection (`Set<ID>`)** — holds any number of selected row identifiers.

The selection binding may be `nil`, as in SwiftUI's edit-mode idiom `List(selection: isEditing ? $selectedIDs : nil)`: the control selects nothing until a binding is supplied, and a `Set` overload is a multi-selection control from its first frame, so Space, clicks, Shift with an arrow, and ⌃A work as soon as the binding arrives.

To keep individual rows out of the selection, apply `.selectionDisabled(_:)` to a row or a `ForEach` of rows: a click or Space on a disabled row does nothing, Up and Down step over it, and it draws faint.

## Keyboard Navigation

Both ``List`` and ``Table`` support the same keyboard shortcuts:

| Key | Action |
|-----|--------|
| Up (`↑`) | Move focus up (wraps to end) |
| Down (`↓`) | Move focus down (wraps to start) |
| Home | Jump to first item |
| End | Jump to last item |
| Page Up | Move up by viewport height |
| Page Down | Move down by viewport height |
| Space | Toggle selection |
| Return / Enter | Activate the row (primary action) when one is set, otherwise toggle selection |
| `→` / `←` | In a hierarchical list or table, expand or collapse the focused branch (or move to its parent); in a wide table, scroll horizontally by a column |
| `⌥→` / `⌥←` | Recursively expand or collapse a branch and every branch beneath it |
| A typed character | Move to the next row whose text starts with what was typed (type select); a pause of a second starts afresh |
| Delete / Backspace | Delete the focused row, where its `ForEach` has `onDelete` |
| `⇧→` / `⇧←` (`⌃L` / `⌃T`) | Reveal the cursor row's leading / trailing swipe actions (see <doc:CollectionViews#Row-Actions>) |

A row can be taller than the list or table: a message that wraps to thirty lines in a viewport of ten. It is drawn whole, and the wheel and the scrollbar scroll through it a line at a time. So do the keys: while the focused row has lines out of sight, Up and Down scroll a line of it and Page Up and Page Down a page, and the focus moves on only from its last line (or its first). A page that would pass such a row stops on it. A row that fills whatever height it is given (one with a `Spacer` in a column, say) is as tall as the container's own height.

The focused row stays focused when the rows change: a row inserted or removed above it, or a sort, moves the cursor with its row, so the next key acts on the row you were on, in a list or table with a selection or without one. When the focused row itself goes, the row after it takes the focus, or the new last row when there is none after it.

Type select takes every printable character except Space while the list or table has the focus, whether or not a row matches, so a bare-key status-bar item or shortcut does not hear one there; the row shortcuts are all Control chords. The help key, `?`, comes first where the row the keyboard is on has something to show, such as text that was cut to fit (<doc:KeyboardShortcuts>).

A list row is found by its text, with case and accents set aside, so `o` finds "Ölberg": a plain `Text`'s words, else the row's first line as it draws. A row that draws something ahead of its words — a `Label`'s icon, a `Toggle`'s box, a `Button`'s face, an `Image` at the start of a stack — answers to its words as well. A table row is found by any of its cells, as on macOS: the rows are taken in turn from the cursor, each row's cells in column order, so from the last row of alpha/Bonn, bravo/Rome, `b` finds the first row by "Bonn". A list row, or a table's view cell, states its own text with `.typeSelectEquivalent(_:)`, and an empty one takes the row, or that cell alone, out.

To put a command on a bare letter beside a list or table — `k` to kill, as `htop` has it — give the list or table an `onKeyPress` for it. It hears its key ahead of type select, as SwiftUI's does, and a letter it doesn't take still goes to type select. A status-bar item with no action shows the key:

```swift
Table(processes, selection: $selection) {
    TableColumn("Name", value: \.name)
}
.onKeyPress("k") {
    kill(selection)
    return .handled
}
.statusBarItems {
    StatusBarItem(shortcut: "k", label: "kill")   // the hint; the key is the onKeyPress's
}
```

Or turn type select off with ``View/typeSelectDisabled(_:)``. A typed character then moves nothing and goes on as though the list or table were not there, so an app's bare-key shortcut or status-bar item has it, and the bar shows the item again. It is an environment value: it reaches every list, table, `Picker` drop-down, and pop-up menu below it, and `.typeSelectDisabled(false)` turns it back on inside.

```swift
Table(processes, selection: $selection) {
    TableColumn("Name", value: \.name)
}
.typeSelectDisabled()
.statusBarItems {
    StatusBarItem(shortcut: "k", label: "kill") { kill(selection) }
}
```

For custom focusable views that are not a `List` or `Table`, attach ``View/typeSelect(_:selection:text:)-(Data,Binding<Data.Element.ID?>,_)`` to get the same one-second prefix buffer, case and diacritic folding, wrap-around cycling, `.typeSelectDisabled(_:)` support, and bare-key shortcut suppression while focused inside it.

### Selection That Follows the Cursor

The cursor is apart from the selection by default, so the keys browse a list or table without changing what is selected. Where the selection should follow the keys instead, as it does on macOS — a list of processes whose selected row's details show beside it — add ``View/selectionFollowsCursor(_:)``:

```swift
Table(processes, selection: $selection) {
    TableColumn("Name", value: \.name)
}
.selectionFollowsCursor()
```

Every key that moves the cursor then selects the row it lands on: the arrows, Home and End, the paging keys, type select, and a tree's Left onto a branch's parent. With a `Set` selection such a key selects that row alone; Shift with an arrow, extend mode, and `⌃A` still build a larger selection, and Space still toggles the cursor's row. To pick rows that aren't together, press `⌃V` for extend mode, then Space: the rows selected so far stay, the arrows move only the cursor, and Space adds its row or takes it away. Escape or `⌃V` ends it, keeping them. With a single selection, Space and Return on the selected row leave it selected, as on macOS, where no key empties such a list. Return still presses the row's button, or follows its link.

It is an environment value, so it reaches every list, table, radio group, and segmented picker below it, and `.selectionFollowsCursor(false)` keeps one control's cursor apart inside it. In the column of a collapsed split view the keys still only move the cursor, since choosing a row there goes to the next column.

The other way round, a selection the app writes — a Find selecting a match, a Duplicate selecting the copy — moves the cursor onto the selected row, with the modifier or without it, so the next arrow goes on from there, as on macOS. With a `Set` selection the cursor goes to its first selected row, unless it is on a selected row already. The row is not scrolled into view; ``ScrollViewReader``'s `scrollTo` does that.

An app that empties the selection, a Deselect All, takes the cursor with it under the modifier, as on macOS: the list is as it was before any key, with no cursor row drawn, so Down selects the first row, Up the last, Page Down a page below the first, and Page Up the first. Space, `⌃A`, or `⌃⇧A` emptying it is the user's own act and leaves the cursor where it is.

Hold Shift with Up/Down to move the cursor by several rows at once (clamping at the ends rather than wrapping). The step count is the `.shiftStepMultiplier(_:)` environment value (default 5).

With a `Set` selection binding, the macOS multi-selection keyboard model is also available:

- **⇧↑ / ⇧↓** extends an anchored selection span (clamping at the ends, like macOS).
- **<kbd>Ctrl</kbd>+<kbd>V</kbd>** toggles a sticky extend mode in which plain Up/Down keep extending (Shift then reapplies the accelerated step).
- **⌃A** selects every selectable row, or deselects them all when every one is selected already.
- **⌃⇧A** deselects all where the terminal sends it as itself (under the kitty keyboard protocol; a legacy encoding sends it as `⌃A`).
- **Escape** ends extend mode; otherwise it keeps the selection and goes on to what is around the list, a page's back, an `.onExitCommand`, or a sheet's dismissal, as on macOS.

The `⌃A` toggle and `⌃⇧A` are TUI's: macOS's `⌘A` only selects, and SwiftUI has no key that deselects all.

## How Rows Show Focus and Selection

A row says two things at once, and they are separate questions. The **background** says where the cursor is; the **mark** in the row's leading gutter says what is selected. ``List`` and ``Table`` answer both the same way.

| State | Background | Gutter |
|-------|------------|--------|
| Focused + Selected | Pulsing accent | `●` in the accent |
| Focused only (the cursor row) | Pulsing focus wash | blank |
| Selected, not the cursor row | Subtle accent, still | `●`, dimmed |
| Neither | Default | blank |

So a control with no selection draws no mark on any row: being under the cursor is not being chosen. The subtle accent is what says "selected" where the mark is hidden (`.rowSelectionIndicator(.hidden)`). `.unfocusedSelectionVisibility(.hidden)` collapses the third row of that table into the fourth — background and mark together — for a transient list where an ambient highlight is more noise than signal.

A row's own colour, from `.listRowBackground(_:)` with a colour, is the "Default" of a row: it takes the place of the stripe, and the focus and the selection are drawn over it. So a tinted row still shows that it is selected, and shows its colour again once the selection moves on:

```swift
List(tasks, selection: $selection) { task in
    Text(task.title)
        .listRowBackground(task.isOverdue ? Color.red : nil)
}
```

A view given to `.listRowBackground(_:)` is drawn inside the row instead, so it covers the highlights.

The cursor row of a control that has the keys breathes, selected or not: motion is what says where the keys go, on a list as on every other focused control. Selected, it breathes the accent; not selected, the neutral focus wash. At truecolour and 256 colours the fills are chosen together, so each state stays distinguishable from the others: each breath's dim end sits a little above what it extends — the page, or the selected-row tint — and a selected cursor row peaks brighter than either an unselected one or a selected row. The shipped palettes' fills were chosen at coding time; every other palette's — a custom one, the terminal's own colours, a `.tint` subtree — come from a rule that places them the same way. A `focusBackground` a palette states is drawn as stated: at truecolour the unselected cursor row breathes up from it to twice its distance from the page, and on 256 colours its entries are kept wherever the selected rows still stand apart from it. On 16 colours the fills are slots of the table the terminal reports, and where sixteen are too few to keep the states apart, one end of a cursor row's breath is reverse video: the whole row the text's colour, and everything on it the page's. The `●` is what tells the two apart: most palettes' wash shares the accent's hue. A control drawn with `.rowSelectionIndicator(.hidden)` has no `●`, and its cursor row breathes all the same, selected or not: the focus indicator always visibly breathes. A control that does not have the keys draws no breath: unfocused, it has no cursor row; focused in a window that has lost the terminal's focus, its cursor row holds still — the subtle accent on a selected row, the plain wash on one that is not (see <doc:FocusSystem>).

A control that can never draw a mark does not keep the cells for one. `Table(_:columns:)` (no selection binding) and `.rowSelectionIndicator(.hidden)` both give the two cells back, so their rows and header start one cell inside the border like any other bordered content. Only the structural conditions count: which row is selected, and whether an unfocused selection is shown, change while the app runs, and a column that appeared when you clicked would shift every value in the table sideways. `List` reserves nothing to give back — it draws its mark in the single pad cell its rows already had.

How the pulse animates is a separate setting again: `.selectionIndicatorStyle(.none | .blink | .pulse)`, and its speed is `.indicatorAnimationSpeed(_:for: .focusEmphasis)`. Both govern the emphasis, not which cells carry it.

## Row Actions

A row in a ``List`` or ``Table`` can carry actions besides its selection:

- **Swipe actions.** ``View/swipeActions(edge:allowsFullSwipe:content:)`` on a row gives it buttons revealed at its edge. A terminal reports no swipe, so `⇧→` reveals the leading edge's and `⇧←` the trailing edge's on the cursor row (`⌃L` and `⌃T` where the terminal doesn't report Shift on the arrows); the same chord again is the full swipe. Revealed, `←` `→`, Tab, and F7 move between the buttons, Return presses one, and Escape slides them away. A `Tab` takes them too, with `TabContent`'s `swipeActions(edge:allowsFullSwipe:content:)`: its row in a `.sidebarAdaptable` sidebar reveals them the same way.
- **Delete.** `onDelete(perform:)` on the `ForEach` makes Delete and Backspace remove the focused row; ``View/deleteDisabled(_:)`` exempts a row, as ``View/moveDisabled(_:)`` does from reordering. When a `List` or `ForEach` is bound directly to a collection with `editActions:` — or a `Table` uses `onMove(_:)` with a collection binding — TUI registers undo and redo steps on the environment's `UndoManager` automatically (coalescing a `.live` drag into one step), whereas closure-based `onMove` and `onDelete` leave undo completely in your app's hands.
- **Context menu.** `contextMenu(forSelectionType:menu:primaryAction:)` on the list or table shows a menu for the selected rows, opened by a secondary click or `⇧F10`; its `primaryAction` runs on a double-click or Return. From the keyboard both act on the cursor row alone, or on the whole selection where the cursor row is selected, while a ``View/onDeleteCommand(perform:)`` that reads the selection acts on the selection, which the arrows don't move by default: add `.selectionFollowsCursor()` for them to move both, as on macOS.
- **Refresh.** `refreshable(action:)` on a list makes `⌃R` run the action, with a spinner over the top row while it runs. A list that can be reordered keeps `⌃R` for picking a row up while it has the focus (below); the refresh runs when the focused control does not take the key.

## Reordering from the Keyboard

A list or table that takes `onMove` can be reordered without a mouse. <kbd>Ctrl</kbd>+<kbd>R</kbd> picks the focused row up; from there the movement keys — arrows, <kbd>Home</kbd>/<kbd>End</kbd>, <kbd>Page Up</kbd>/<kbd>Down</kbd> — move its landing slot, <kbd>Return</kbd> places it, and <kbd>Escape</kbd> puts it back. Nothing else changes meaning, and a key the mode does not claim keeps its own.

That is a mode rather than the modifier+arrow chord every editor uses, because Apple Terminal strips modifiers from <kbd>↑</kbd>/<kbd>↓</kbd> entirely — an `⌥↑` binding is not merely unbound there, it is undeliverable. The mode needs no modifiers at all, so it works in every terminal, and a long move costs three keys rather than two hundred: pick up, <kbd>End</kbd>, <kbd>Return</kbd>.

What the move *shows* is ``RowReorderFeedback``, as with a drag — except that ``RowReorderFeedback/cursor`` has no cursor to ride, so a keyboard move shows ``RowReorderFeedback/dimmed`` instead: the same faint copy of the row in the slot it would land in, rather than an empty gap and a row that is nowhere.

There are accelerators for the common cases, too, with no mode to enter or leave: <kbd>Ctrl</kbd>/<kbd>Option</kbd>+<kbd>↑</kbd>/<kbd>↓</kbd> move the focused row one place, <kbd>Option</kbd>+<kbd>Home</kbd>/<kbd>End</kbd> send it to an end, <kbd>Option</kbd>+<kbd>PageUp</kbd>/<kbd>PageDown</kbd> move it a screenful, and holding <kbd>Shift</kbd> with any of them applies the `shiftStepMultiplier` coarse step.

Two chords for the nudge because neither works everywhere. macOS binds <kbd>Ctrl</kbd>+<kbd>↑</kbd>/<kbd>↓</kbd> to Mission Control system-wide, so on a stock Mac they never reach the terminal at all — but they are the natural binding on Linux and Windows, where nothing intercepts them. <kbd>Option</kbd> is what macOS leaves alone; Apple Terminal needs "Use Option as Meta key", and even then strips modifiers from <kbd>↑</kbd>/<kbd>↓</kbd> specifically, which is why ``RowAction/pickUpRow`` — which needs no modifier at all — remains the route that always works.

While a row is being dragged with the *mouse*, the movement keys scroll the viewport instead of moving the cursor — that is how you reach a destination that is off screen without letting go. They leave the cursor and the selection where they are, because the next pointer movement would snap the cursor back to the row under the pointer anyway.

Holding <kbd>Shift</kbd> with any of the movement keys moves the row by the `shiftStepMultiplier` coarse step, the same as it does for the cursor.

A move started from the keyboard always previews with a slot — the row shown faint where it would land — whatever ``RowReorderFeedback`` the view asked for. A mouse drag needs no indication that it is happening; the pointer is one. <kbd>Ctrl</kbd>+<kbd>R</kbd> puts the control into a state that is otherwise invisible, and `.live` — which only shuffles the data — would show nothing at all.

The feedback and every chord here are set by modifiers on the list, table, or anything around it: ``View/rowReorderFeedback(_:)`` picks `.live`, `.dimmed`, or `.cursor` for a pointer's drag, and ``View/rowShortcuts(_:)`` rebinds a chord (see ``RowShortcuts``):

```swift
List(selection: $selection) {
    ForEach(tasks) { task in Text(task.title) }
        .onMove { from, to in tasks.move(fromOffsets: from, toOffset: to) }
}
.rowReorderFeedback(.dimmed)
.rowShortcuts([.pickUpRow: .only(KeyboardShortcut("m", modifiers: .control))])
```

### Reordering Several Rows

Grab any row of a multi-selection and the whole selection comes — macOS's rule, and what makes a multi-row drag discoverable at all. Grabbing an *unselected* row takes only that row, which is how you move one row out of a selection without clearing it first.

They travel as a block and land as one: a disjoint selection arrives contiguous, in its original relative order, through a single `onMove`. So the preview shows one slot however many rows are in hand — a gap per row would promise something the drop does not do — and that slot is as tall as the block, holding a faint copy of every row under ``RowReorderFeedback/dimmed`` and making room for all of them under ``RowReorderFeedback/cursor``, which floats the whole block on the pointer. Grab it by its third row and it hangs from its third row.

Inside a `Section` the block keeps to its section: End, Page Down, and the arrows stop its slot after the section's last row however many rows are in hand, and a drag held at the list's edge carries it no further.

Under ``RowReorderFeedback/live`` a block shuffles as the pointer crosses slots, exactly as one row does — it lands after the row it is dragged onto going down, before it going up. A *keyboard* move of several rows previews with a slot instead, whatever the view asked for: it has a cancel, and while one `onMove` can gather a scattered selection into a block, nothing can scatter it back, so there would be nothing to cancel to.

## Copying Rows

As in SwiftUI, neither ``Table`` nor ``List`` copies anything of its own: put `copyable(_:)` or `onCopyCommand(perform:)` on it to say what Copy (`⌃C`) puts on the clipboard. Add ``View/tableCopyCommands(_:)`` or ``View/listCopyCommands(_:)`` and the control does it for you, as text.

On a ``Table``, ``View/tableCopyCommands(_:)`` adds both Copy and Copy As:

```swift
Table(processes, selection: $selection) {
    TableColumn("Name", value: \.name)
    TableColumn("CPU", value: \.cpu)
}
.tableCopyCommands(.visible)
```

- **Copy** puts the selected rows on the clipboard as tab-separated text, which pastes into a spreadsheet's cells. `⌃C` does the same while the table has the focus. With nothing selected, `⌃C` goes on to whatever is around the table.
- **Copy As** puts them on as **Plain Text**, with the columns lined up as the table aligns them; **Tab-Separated**; **CSV**, quoted as RFC 4180 says; or a **Markdown** table, with each `|` in a cell escaped.

Both end the row's context menu, which a secondary click on a row opens, or `⇧F10` on the cursor row. There they act on the rows a selection menu acts on: the selection, when the row is in it, or else the row alone. They also end the header's menu, opened by a secondary click on the header or by Return on a column picked with `⌃K`, where they act on the selection. Copy As with no rows to act on copies every row.

The text has a line of the columns' titles first, then a line for each row. It holds every column the table shows, in the order shown, including any scrolled out of sight or left out of a compact table, and none that's hidden. Each cell is copied in full, not cut to fit: a key path's value, or a `Text`'s words. A cell that is some other view copies the text it draws.

A ``List`` has no columns, so it has a modifier of its own, ``View/listCopyCommands(_:)``, with Copy alone. Copy puts the rows on the clipboard as the text they show, a row after the row before, in the list's order. A row of several lines gives all of them. `⌃C` copies the selected rows, and Copy at the end of the row's context menu copies the rows the menu acts on, as in a table. On a row holding one picture, Copy Image comes after it. Section headers and footers are left out, and an outline's row gives its label without the triangle and indent before it:

```swift
List(files, selection: $selection) { file in
    Text(file.name)
}
.listCopyCommands(.visible)
```

## Scroll Indicators

When the rows don't all fit, a ``List`` or ``Table`` draws a scroll bar at its right-hand edge, in a column of its own, so the rows have one column less. The bar shows where you are in the rows, and can be dragged or clicked. ``View/scrollIndicatorPlacement(_:)`` with `.overContent` leaves the rows that column, and draws the bar over them while the pointer is there (<doc:ScrollingGuide>).

Hide it, or change how it's drawn, with the same modifiers a ``ScrollView`` takes:

```swift
List("Items", selection: $selected) { ... }
    .scrollIndicators(.hidden)       // .automatic / .visible / .hidden / .never

List("Items", selection: $selected) { ... }
    .scrollbarArrows(.single)        // .none / .single / .double
    .scrollbarWidth(2)               // a double-width bar; 1 by default
```

The scrollbar supports a proportional thumb, drag, click-to-page or click-to-jump, end-arrow stepping, and auto-repeat while a button is held. An arrow lights up under the pointer, as it does on a ``ScrollView``'s bar.

A list or a table keeps one cell clear between its rows' content and the bar, so its text does not run into the bar's column of ink; a row's fill (a stripe, the selection, the focused row's breath) still runs on to the bar. ``View/scrollbarSpacing(_:)`` changes it — `0` puts the content against the bar, `2` or `3` give it more room:

```swift
Table(files) { ... }
    .scrollIndicators(.visible)
    .scrollbarSpacing(0)
```

A list sized to fit its rows (under `.fixedSize(horizontal: true, vertical: false)`, or as a split view's column sized to fit) counts the bar and that cell in its width once it has more rows than lines, so its widest row is still shown whole.

To say how many rows are out of view instead of showing a bar, ask for the text style. It takes a row at each edge that has rows beyond it, rather than a column:

```swift
List("Items", selection: $selected) { ... }
    .scrollIndicatorStyle(.text)
```

```text
╭─ My List ────────────────────────────╮
│         ▲ 9 more rows above          │
│ Row 9                                │
│ Row 10                               │
│ Row 11                               │
│ Row 12                               │
│ Row 13                               │
│ Row 14                               │
│        ▼ 85 more rows below          │
╰──────────────────────────────────────╯
```

### Scrolling by Line, by Row, or by Page

When rows span multiple lines, the scroll target behaviour decides how far a scroll step goes. With none — or under `.scrollGranularity(.line)`, which takes a subtree back to it — a step moves terminal lines: tall rows scroll into view gradually and may rest partially clipped at the top edge. SwiftUI's `.viewAligned` gives the classic TUI behaviour, where a scroll step lands with the top row fully visible, and `.paging` makes every step a page:

```swift
List("Notes", selection: $selected) { ... }
    .scrollTargetBehavior(.viewAligned)
```

`.viewAligned(limitBehavior: .alwaysByOne)` moves one row a step. A step is sized by the behaviour; it is not a promise about the bottom edge. Either way the row that straddles it is drawn as far as it fits, so the viewport is always exactly filled and a fixed-height list never looks as though it truncated its own visible area. See ``ScrollTargetBehavior`` for what a `List` or `Table` honours.

Multi-line rows also have a *height*, and a scrollbar metered in lines needs the total. Measuring every row to find it means wrapping the text of rows nobody can see, on every frame — so by default they are sampled instead (``ScrollExtentPrecision/approximate``). The visible rows are always exact, and both ends of the travel are pinned: an unscrolled view puts the thumb at the top of its track, and the furthest scroll puts it flush at the bottom. Only the middle can drift, and only when rows differ wildly in height. Where a proportionally exact thumb matters more than the cost, opt in:

```swift
Table(logEntries) { ... }
    .scrollExtentPrecision(.exact)
```

Single-line rows are unaffected — there a line *is* a row, so the extent is already exact at no cost.

### Inside a ScrollView

A list or table takes the height it is given and scrolls the rows that do not fit: the window's, a frame's, a sheet's. Two tables or two lists in a ``VStack`` share the stack's height.

In a vertical ``ScrollView``, which gives its content no height, a list or table with no frame is as tall as its rows, its header and border with them, so several can be stacked in one page that scrolls past them all. The scroll view scrolls them, and however many rows they have, only those on screen are built. A table's header and horizontal scroll bar stay at the top and bottom of the scroll view while its rows are under them, a list's section headers stay at the top, and the keys that move a table's or list's cursor scroll the page to keep it in sight:

```swift
ScrollView {
    VStack {
        ForEach(groups) { group in
            Text(group.title)
            Table(group.rows) {
                TableColumn("Name", value: \.name)
                TableColumn("Size", value: \.size)
            }
        }
    }
}
```

> Note: **Differs from SwiftUI** — SwiftUI draws an unframed `Table` or `List` inside a vertical `ScrollView` 0 points tall (see <doc:DifferencesFromSwiftUI>). A SwiftUI app shares that code only with a height on each table or list: `.frame(height:)` works the same in both, and a table framed taller than its rows draws empty rows below them, as SwiftUI's does.

A framed table or list scrolls its own rows inside the frame; so does one given `.containerRelativeFrame(.vertical)`, the scroll view's height. In a `ScrollView(.horizontal)`, which gives its content its own height, a long table or list is that tall and scrolls its own rows.

## Environment Propagation

Modifiers applied to a ``List`` or ``Table`` propagate to their content:

```swift
List("Items", selection: $selected) {
    ForEach(items) { item in
        Text(item.name)  // Inherits red foreground
    }
}
.foregroundStyle(.red)
```

Two other row-level behaviours work the same way across both controls:

- **Hovering over a row.** `.onHover(perform:)` on a row tells its action `true` when the pointer comes onto the row and `false` when it leaves, the way it does for any view.
- **Alternating row backgrounds.** A ``Table`` tints every other row by default (matching macOS), counting from each section's first row however far the content has scrolled; a ``List`` does not. `.alternatingRowBackgrounds(_:)` overrides either for every table and list inside it — `.enabled` stripes lists too, `.disabled` leaves tables plain. A focused or selected row keeps its own highlight.

## See Also

- <doc:ListGuide>
- <doc:TableGuide>
- <doc:LayoutSystem>
- <doc:ScrollingGuide>
- <doc:FocusSystem>
- <doc:DragAndDrop>
- <doc:ControlStyles>
- ``List``
- ``Table``
- ``VStack``
- ``LazyVStack``
