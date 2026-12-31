# Building Lists

Build vertical lists with styles, sections, badges, outlines, editing, and custom row appearance.

## Overview

``List`` displays a scrollable, keyboard-navigable vertical collection of view rows inside a bordered or borderless container. It supports optional titles and footers, single or multi-selection, sections, badges, hierarchical outlines, swipe actions, and drag or keyboard reordering.

Not sure whether ``List`` is the right container? See <doc:CollectionViews#Choosing-a-Container> for a comparison with ``Table``, ``LazyVStack``, and ``VStack``.

## Basic Usage

The selection is the identifier of the selected row: here each row's identifier is its string (`id: \.self`), so `selectedID` is a `String?`, `nil` when nothing is selected. The arrow keys move the list's cursor, and Space or Return selects the row under it; add `.selectionFollowsCursor()` to make the arrows select as they move, as on macOS (see <doc:CollectionViews#Keyboard-Navigation>).

```swift
struct ContentView: View {
    @State var selectedID: String?

    let items = ["Apple", "Banana", "Cherry", "Date", "Elderberry"]

    var body: some View {
        List("Fruits", selection: $selectedID) {
            ForEach(items, id: \.self) { item in
                Text(item)
            }
        }
    }
}
```

You can also pass a collection of `Identifiable` items directly to `List(items, selection: $selectedID) { item in ... }` when you do not need multiple sections or mixed static rows.

### Multi-Selection

Use a `Set` binding for multi-selection mode (see <doc:CollectionViews#Row-Identity-and-Selection> and <doc:CollectionViews#Selection-That-Follows-the-Cursor>):

```swift
@State var selectedIDs: Set<String> = []

List("Files", selection: $selectedIDs) {
    ForEach(files) { file in
        HStack {
            Text(file.icon)
            Text(file.name)
        }
    }
}
```

The binding may be `nil`, as in SwiftUI's edit-mode idiom `List(selection: isEditing ? $selectedIDs : nil)`: the list selects nothing until it has one, and it is a multi-selection list from its first frame, so Space, clicks, Shift with an arrow, and `⌃A` work as soon as the binding arrives.

### With a Footer

Add action buttons or status text in a footer section:

```swift
List("Tasks", selection: $selectedTask) {
    ForEach(tasks) { task in
        Text(task.title)
    }
} footer: {
    HStack(spacing: 2) {
        Button("Add") { addTask() }
        Button("Remove") { removeTask() }
    }
}
```

> Note: The footer is TUI's own; SwiftUI's `List` has none. A list with a footer has the same type as one without, `List<SelectionValue, Content>`, so a property or function that names the type holds either.

## List Styles

Choose a look for your list with `.listStyle(_:)` (see ``ListStyle`` and <doc:ControlStyles>):

| Style | Appearance |
|-------|------------|
| `.automatic` | The default — a bordered box in TUI |
| `.bordered` | A rounded border around full-width rows |
| `.plain` | No border, full-width rows |
| `.inset` | No border; rows inset a cell from the edges |
| `.sidebar` | No border; `Label` icons tinted with the list item tint, and section headers do not pin |
| `.insetGrouped` | iOS's grouped style — draws a box around the rows |
| `.grouped` | iOS's grouped style without the box, rows running to the list's edges |
| `.surface` | TUI's own prototype: `.inset`'s layout on a lifted surface (as in `TabView`), with the title and section headers on a stronger step (the name and whether this becomes the default remain open) |

A list does not stripe alternating rows by default; pass `.alternatingRowBackgrounds(.enabled)` to turn stripes on under any style (see <doc:CollectionViews#Environment-Propagation>).

## Sections

Use ``Section`` to group list items with headers and optional footers:

```swift
List("Settings", selection: $selected) {
    Section("General") {
        ForEach(generalItems) { item in
            Text(item.name)
        }
    }
    Section("Advanced") {
        ForEach(advancedItems) { item in
            Text(item.name)
        }
    }
}
```

In a list, section headers are rendered dimmed and bold above the group, and footers dimmed below it. The cursor starts on the first section's first item, never on a header, as SwiftUI's keyboard never stands on one. Outside a `List`, a `Form`, and a `Table`, a `Section` is its parts: a stack lays its header, rows, and footer out as its own children, drawn as written.

### Collapsible Sections

Pass an `isExpanded:` binding to ``Section`` to let people collapse and expand a section:

```swift
@State private var showsAdvanced = false

List("Settings", selection: $selected) {
    Section("Advanced", isExpanded: $showsAdvanced) {
        ForEach(advancedItems) { item in
            Text(item.name)
        }
    }
}
```

In a `List`, a collapsible section header carries a disclosure triangle (`▼` when expanded, `▶` when collapsed) and acts as its own focusable control: Return or Space toggles it, `→` opens it, `←` closes it, and a click toggles it. A collapsed section's rows leave the list.

### Room Between Rows and Sections

A list's rows and sections sit flush by default. `.listRowSpacing(_:)` puts blank lines between the rows, and `.listSectionSpacing(_:)` after each section, counted in whole lines:

```swift
List(selection: $selected) {
    Section("Fruit") {
        Text("Apple")
        Text("Pear")
    }
    Section("Vegetables") {
        Text("Leek")
    }
}
.listRowSpacing(1)          // a blank line between Apple and Pear
.listSectionSpacing(2)      // two after each section
```

Row spacing goes between a section's rows, never between a row and its section's header or footer. ``ListSectionSpacing`` has `.default` and `.compact`, both flush in a terminal, and `.custom(_:)`, which a plain number spells too. Written on one ``Section``, the section spacing sets the room below that section alone. The blank lines are the list's ground: the cursor and the selection never fill them, and nothing below the last row gets any.

### Section Headers Stay in View

Scrolled into a section, a list draws that section's header over its first line, as a macOS list floats its section headers: the header stays while the section's rows scroll under it, and gives way to the next section's when that one reaches the top. Moving the cursor with the keys keeps it below the header — the list scrolls a line further instead — and so does a row that `scrollTo(_:anchor:)` scrolls to, while a wheel or the scroll bar moves the rows and not the cursor, so it can carry the cursor's row under the header as it can carry it off screen. A click on the header is the header's, not the row's beneath. Every style pins except `.sidebar`, which does not on macOS either; a footer never pins, and nor does a header that would take every line the rows have.

## Separators

A separator is a faint `─` rule on a line of its own between two rows. Where the terminal can draw a hairline, such as Ghostty, it's that instead, a pixel or two thick, and takes no line; ``View/listSeparatorStyle(_:)`` picks one or the other, and `.terminalGraphics(false)` leaves the hairlines out, since each is a picture. Hairlines show by default in most list styles. Rules aren't drawn unless asked for: `.listRowSeparator(.visible)` on a row draws the line under it, `.listSectionSeparator(.visible)` on a `Section` draws the lines under its header and under its last row, and either written on the `List` itself applies to every row or every section. A row's own `.hidden` still wins. The list's last row never has one. `.listRowSeparatorTint(_:)` and `.listSectionSeparatorTint(_:)` colour them, and the `.listRowSeparatorLeading` and `.listRowSeparatorTrailing` alignment guides move their ends — set on the row's view or on one inside its stacks, with the separator modifiers written around it or not.

```swift
List {
    ForEach(items) { item in
        Text(item.name)
    }
}
.listRowSeparator(.visible)
```

## Badges

Add badges to list rows using the `.badge(_:)` modifier:

```swift
List("Inbox", selection: $selected) {
    ForEach(mailboxes) { mailbox in
        Text(mailbox.name)
            .badge(mailbox.unreadCount)
    }
}
```

Badges appear right-aligned in the row and support both integer and string values.

## Hierarchical Lists and Outlines

Give a list a key path to each item's children (`List(_:children:)`) or embed an ``OutlineGroup`` inside a `List` or `Section` to display an indented tree with disclosure triangles. Every branch starts closed, as in SwiftUI; clicking a triangle or pressing `→` / `←` (or `⌥→` / `⌥←` recursively) opens or closes branches.

TUI also offers an extra, defaulted `expansion:` argument — a binding to the set of open branches' identifiers — on every form of `List(_:children:)` and ``OutlineGroup``:

```swift
@State private var open: Set<File.ID> = [root.id]
@State private var selection: File.ID?

List(files, children: \.children, expansion: $open, selection: $selection) { file in
    Text(file.name)
}

List(selection: $selection) {
    Section("Projects") {
        OutlineGroup(projects, children: \.children, expansion: $openProjects) {
            Text($0.name)
        }
    }
}
```

Handed an `expansion:` binding, the list opens exactly the identifiers in the set, and keyboard or pointer toggles write back to it so your app can open a root at launch or reveal a search match's ancestors. This is the windowed way to build a tree that starts open: the list keeps its outline between frames while the rows and expansion set stay unchanged, and builds only the rows on screen. If your `children` key path is computed, backed by classes, or rebuilt into a fresh array each pass, attach ``View/outlineDataVersion(_:)`` with a version token that changes when the tree changes so the list still reuses and splices its outline.

> Note: The `expansion:` binding is TUI's own; SwiftUI's `List(_:children:)` and `OutlineGroup` don't take one. To share code with SwiftUI, drop the argument or use nested ``DisclosureGroup`` views bound to your expansion set.

## Editing, Swipe Actions, and Reordering

Attach editing and row-action modifiers directly to a `ForEach` or row view inside a `List`:

- **Delete rows:** attach `onDelete(perform:)` to the `ForEach` so Delete and Backspace remove the focused row, and use ``View/deleteDisabled(_:)`` to exempt specific rows.
- **Reorder rows:** attach `onMove(perform:)` to the `ForEach` (or bind a collection directly with `editActions:` for automatic `UndoManager` registration), and use ``View/moveDisabled(_:)`` to lock specific rows in place.
- **Swipe actions:** attach ``View/swipeActions(edge:allowsFullSwipe:content:)`` to a row to reveal edge buttons with `⇧→` / `⇧←` (`⌃L` / `⌃T`).

See <doc:CollectionViews#Row-Actions> for full details on swipe actions, deletion, context menus, and `refreshable(action:)`, and <doc:CollectionViews#Reordering-from-the-Keyboard> for keyboard pick-up mode (`⌃R`), direct accelerators, ``RowReorderFeedback``, and ``RowShortcuts``.

## List Modifiers

How rows look is set on the row with `listRowBackground(_:)`, `listRowInsets(_:)`, and `listItemTint(_:)`, and on the list with ``View/listSeparatorStyle(_:)``. Use `sectionActions(content:)` to place buttons in a section's header.

Lists also support several TUI-specific modifiers:

```swift
List("Items", selection: $selected) {
    ForEach(items) { item in
        Text(item.name)
    }
}
.focusID("my-list")                    // Explicit focus identifier
.listFooterSeparator(false)            // Hide footer separator
.listEmptyPlaceholder("Nothing here")  // Custom empty state text
.disabled(isLoading)                   // Disable interaction
```

| Modifier | Description |
|----------|-------------|
| `.focusID(_:)` | Sets a stable, explicit focus identifier |
| ``View/listEmptyPlaceholder(_:)-(LocalizedStringKey)`` | Text shown when a list has no items (default: "No items"), in the secondary ink where a row's text would start |
| `.listFooterSeparator(_:)` | Controls the separator line before the footer |
| ``View/selectionFollowsCursor(_:)`` | A key that moves the cursor selects the row it lands on, as on macOS (lists and tables alike) |
| ``View/typeSelectDisabled(_:)`` | Turns type select off, so a typed character goes on to the app's bare keys (lists and tables alike) |
| ``View/listCopyCommands(_:)`` | Copy for the rows, as the text they show (see <doc:CollectionViews#Copying-Rows>) |
| `.disabled(_:)` | Prevents keyboard interaction |

Placeholders and styles are view modifiers: they can come anywhere in a chain, and set on a container they reach every list inside it, the nearest one winning.

## Shared Behaviour

`List` shares its core interaction and scrolling mechanics with `Table`. See <doc:CollectionViews> for each of these topics:

- **Row identity and selection bindings (`ID?`, `Set<ID>`, `.selectionDisabled(_:)`):** <doc:CollectionViews#Row-Identity-and-Selection>
- **Keyboard navigation, type-to-select, and `.selectionFollowsCursor()`:** <doc:CollectionViews#Keyboard-Navigation> and <doc:CollectionViews#Selection-That-Follows-the-Cursor>
- **Focus vs selection highlighting and `.listRowBackground(_:)`:** <doc:CollectionViews#How-Rows-Show-Focus-and-Selection>
- **Row actions (swipe actions, delete, context menus, refresh):** <doc:CollectionViews#Row-Actions>
- **Keyboard reordering (`.rowShortcuts(_:)`, `.rowReorderFeedback(_:)`):** <doc:CollectionViews#Reordering-from-the-Keyboard>
- **Copying rows (``View/listCopyCommands(_:)``):** <doc:CollectionViews#Copying-Rows>
- **Scroll indicators, scroll granularity, and sizing inside a ``ScrollView``:** <doc:CollectionViews#Scroll-Indicators>, <doc:CollectionViews#Scrolling-by-Line-by-Row-or-by-Page>, and <doc:CollectionViews#Inside-a-ScrollView>
- **Environment propagation, row hover, and alternating row backgrounds:** <doc:CollectionViews#Environment-Propagation>

## See Also

- <doc:CollectionViews>
- <doc:TableGuide>
- ``List``
- ``ListStyle``
- ``Section``
- ``OutlineGroup``
- <doc:ControlStyles>
- <doc:DragAndDrop>
- <doc:FocusSystem>
