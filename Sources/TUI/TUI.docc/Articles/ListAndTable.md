# List and Table Components

Build scrollable, navigable data collections with keyboard support.

## Overview

TUI provides two dedicated collection views, alongside ``LazyVStack`` for plain scrolling lists:

| Reach for | When you need |
|-----------|---------------|
| **``List``** | A vertical collection of arbitrary view rows with selection, keyboard navigation, sections, swipe actions, or reordering |
| **``Table``** | Columnar data with headers, sorting, resizable/customisable columns, and selection |
| **``LazyVStack`` in a ``ScrollView``** | Read-only scrolling rows (e.g. logs or feeds) without selection, row chrome, or keyboard cursor management (see <doc:ScrollingGuide>) |

``List`` and ``Table`` share the same keyboard navigation and selection infrastructure, providing a consistent user experience.

## List

`List` displays a vertical collection of items inside a bordered container. It supports:
- Optional title in the border
- Optional footer section
- Single or multi-selection
- Keyboard navigation
- Automatic scrolling with viewport management

### Basic Usage

The selection is the id of the selected row: here each row's id is its string (`id: \.self`), so `selectedID` is a `String?`, `nil` when nothing is selected. A `Set<String>` instead lets people select several rows (see Multi-Selection below). The arrow keys move the list's cursor, and Space or Return selects the row under it; `.selectionFollowsCursor()` makes the arrows select as they move, as on macOS (see Keyboard Navigation below).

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

### With Footer

Add action buttons or status text in a footer section:

```swift
List("Tasks", selection: $selectedTask) {
    ForEach(tasks) { task in
        Text(task.title)
    }
} footer: {
    ButtonRow {
        Button("Add") { addTask() }
        Button("Remove") { removeTask() }
    }
}
```

The footer is TUI's own: SwiftUI's `List` has none. A list with a footer is the
same type as one without, `List<SelectionValue, Content>`, so a property or a
function that names the type holds either.

### Multi-Selection

Use a `Set` binding for multi-selection mode:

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

The binding may be `nil`, as in SwiftUI's edit-mode idiom
`List(selection: isEditing ? $selectedIDs : nil)`: the list selects nothing
until it has one, and it is a multi-selection list from its first frame, so
Space, clicks, Shift with an arrow and ⌃A work as soon as the binding arrives.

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

In a list, section headers are rendered dimmed and bold above the group, and
footers dimmed below it. The cursor starts on the first section's first item,
never on a header, as SwiftUI's keyboard never stands on one. Outside a `List`, a `Form` and a `Table`, a `Section`
is its parts: a stack lays its header, rows and footer out as its own children,
drawn as written.

### Room Between Rows and Sections

A list's rows and sections sit flush by default. `.listRowSpacing(_:)` puts
blank lines between the rows, and `.listSectionSpacing(_:)` after each section,
counted in whole lines:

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

Row spacing goes between a section's rows, never between a row and its
section's header or footer. ``ListSectionSpacing`` has `.default` and
`.compact`, both flush in a terminal, and `.custom(_:)`, which a plain number
spells too. Written on one ``Section``, the section spacing sets the room below
that section alone. The blank lines are the list's ground: the cursor and the
selection never fill them, and nothing below the last row gets any.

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

## Keyboard Navigation

Both List and Table support the same keyboard shortcuts:

| Key | Action |
|-----|--------|
| Up | Move focus up (wraps to end) |
| Down | Move focus down (wraps to start) |
| Home | Jump to first item |
| End | Jump to last item |
| Page Up | Move up by viewport height |
| Page Down | Move down by viewport height |
| Space | Toggle selection |
| Enter | Activate the row (primary action) when one is set, otherwise toggle selection |
| A typed character | Move to the next row whose text starts with what was typed (type select); a pause of a second starts afresh |
| Delete / Backspace | Delete the focused row, where its `ForEach` has `onDelete` |
| ⇧→ / ⇧← (⌃L / ⌃T) | Reveal the cursor row's leading / trailing swipe actions (see "Row Actions" below) |

A row can be taller than the list: a message that wraps to thirty lines in a
list of ten. It is drawn whole, and the wheel and the scrollbar scroll through
it a line at a time. So do the keys: while the focused row has lines out of
sight, Up and Down scroll a line of it and Page Up and Page Down a page, and
the focus moves on only from its last line (or its first). A page that would
pass such a row stops on it. A row that fills whatever height it is given (one
with a `Spacer` in a column, say) is as tall as the list's own height.

The focused row stays focused when the rows change: a row inserted or removed
above it, or a sort, moves the cursor with its row, so the next key acts on the
row you were on, in a list with a selection or without one. When the focused row itself goes, the row after it takes the
focus, or the new last row when there is none after it.

Type select takes every printable character but Space while the list or table
has the focus, whether or not a row matches, so a bare-key status-bar item or
shortcut doesn't hear one there; the row shortcuts are all Control chords.

A list row is found by its text, with case and accents set aside, so `o` finds
"Ölberg": a plain `Text`'s words, else the row's first line as it draws. A row
that draws something ahead of its words — a `Label`'s icon, a `Toggle`'s box, a
`Button`'s face, an `Image` at the start of a stack — answers to its words as
well. A table row is found by any of its cells, as on macOS: the rows are
taken in turn from the cursor, each row's cells in column order, so from the
last row of alpha/Bonn, bravo/Rome, `b` finds the first row by "Bonn". A list
row, or a table's view cell, states its own text with
`.typeSelectEquivalent(_:)`, and an empty one takes the row, or that cell
alone, out.

To put a command on a bare letter beside a list or table — `k` to kill, as
`htop` has it — give the list or table an `onKeyPress` for it. It hears its key
ahead of type select, as SwiftUI's does, and a letter it doesn't take still
goes to type select. A status-bar item with no action shows the key:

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

Or turn type select off with ``View/typeSelectDisabled(_:)``. A typed character
then moves nothing and goes on as though the list or table were not there, so
an app's bare-key shortcut or status-bar item has it, and the bar shows the
item again. It is an environment value: it reaches every list, table, `Picker`
drop-down and pop-up menu below it, and `.typeSelectDisabled(false)` turns it
back on inside.

```swift
Table(processes, selection: $selection) {
    TableColumn("Name", value: \.name)
}
.typeSelectDisabled()
.statusBarItems {
    StatusBarItem(shortcut: "k", label: "kill") { kill(selection) }
}
```

### Selection that follows the cursor

The cursor is apart from the selection by default, so the keys browse a list
without changing what is selected. Where the selection should follow the keys
instead, as it does on macOS — a list of processes whose selected row's
details show beside it — add `.selectionFollowsCursor()`:

```swift
Table(processes, selection: $selection) {
    TableColumn("Name", value: \.name)
}
.selectionFollowsCursor()
```

Every key that moves the cursor then selects the row it lands on: the arrows,
Home and End, the paging keys, type select, and a tree's Left onto a branch's
parent. With a `Set` selection such a key selects that row alone; Shift with an
arrow, extend mode and ⌃A still build a larger selection, and Space still
toggles the cursor's row. To pick rows that aren't together, press ⌃V for extend
mode, then Space: the rows selected so far stay, the arrows move only the cursor,
and Space adds its row or takes it away. Escape or ⌃V ends it, keeping them. With a single selection, Space and Return on the
selected row leave it selected, as on macOS, where no key empties such a list.
Return still presses the row's button, or follows its link.

It is an environment value, so it reaches every list, table, radio group and
segmented picker below it, and `.selectionFollowsCursor(false)` keeps one
control's cursor apart inside it. In the column of a collapsed split view the
keys still only move the cursor, since choosing a row there goes to the next
column.

The other way round, a selection the app writes — a Find selecting a match, a
Duplicate selecting the copy — moves the cursor onto the selected row, with the
modifier or without it, so the next arrow goes on from there, as on macOS. With a
`Set` selection the cursor goes to its first selected row, unless it is on a
selected row already. The row is not scrolled into view; `ScrollViewReader`'s
`scrollTo` does that.

An app that empties the selection, a Deselect All, takes the cursor with it
under the modifier, as on macOS: the list is as it was before any key, with no
cursor row drawn, so Down selects the first row, Up the last, Page Down a page
below the first and Page Up the first. Space, ⌃A or ⌃⇧A emptying it is the
user's own act and leaves the cursor where it is.

Hold Shift with Up/Down to move the cursor by several rows at once (clamping at
the ends rather than wrapping). The step count is the `.shiftStepMultiplier(_:)`
environment value (default 5).

With a `Set` selection binding, the macOS multi-selection keyboard model is
also available: **⇧↑/↓** extends an anchored selection span
(clamping at the ends, like macOS), <kbd>Ctrl</kbd>+<kbd>V</kbd> toggles a sticky extend mode in
which plain Up/Down keep extending (Shift then reapplies the accelerated
step), **⌃A** selects every selectable row, or deselects them all when every
one is selected already, and **⌃⇧A** deselects all where the terminal sends it
as itself (under the kitty keyboard protocol; a legacy encoding sends it as
⌃A). **Escape** ends extend mode; otherwise it keeps the selection and goes on
to what is around the list, a page's back, an `.onExitCommand` or a sheet's
dismissal, as on macOS. The ⌃A toggle and ⌃⇧A are TUI's: macOS's ⌘A only
selects, and SwiftUI has no key that deselects all.

## Table

`Table` displays tabular data with column headers, alignment, and configurable widths.

### Basic Usage

```swift
struct FileInfo: Identifiable {
    let id: String
    let name: String
    let size: String
    let modified: String
}

struct ContentView: View {
    @State var selectedFile: String?
    let files: [FileInfo] = [...]
    
    var body: some View {
        Table(files, selection: $selectedFile) {
            TableColumn("Name", value: \.name)
            TableColumn("Size", value: \.size)
                .width(10)
                .alignment(.trailing)
            TableColumn("Modified", value: \.modified)
        }
    }
}
```

### Cells

A column built from a `String` key path shows that string, and TUI's
`TableColumn(_:value:format:)` formats any property with a `FormatStyle` while
keeping unchanged rows memoised across frames (and sorting by the underlying
property in a sortable table). Any other column takes a content closure that
builds the cell's view from the row, exactly as in SwiftUI:

```swift
Table(files, selection: $selectedFile) {
    TableColumn("Name", value: \.name)
    TableColumn("Size", value: \.byteCount, format: .byteCount(style: .file))
    TableColumn("Kind") { file in
        Label(file.kind, systemImage: file.symbol)
    }
}
```

A plain `Text` cell is drawn exactly as the key-path column's string is. Any
other view is rendered at the column's width, one line high unless the
column's `lineLimit(_:)` gives it more; wrapping a composite `Equatable` cell
view in `.equatable()` skips rebuilding it when its inputs haven't changed.

Columns compose the way SwiftUI's do: an `if`/`else` in the column list, a
`Group`, columns factored into a `@TableColumnBuilder` property, and
``TableColumnForEach`` for columns computed from data. A column list has no
`for` loop.

### Rows

A table built from a collection has a row per element. A table can instead
take its rows from a row builder, exactly as in SwiftUI — fixed rows, rows
from a collection, an `if`, a `Group`:

```swift
Table(of: Purchase.self) {
    TableColumn("Item", value: \.item)
    TableColumn("Price") { Text($0.price, format: .currency(code: "USD")) }
} rows: {
    TableRow(Purchase(item: "Coffee", price: 2.50))
    ForEach(purchases) { purchase in
        TableRow(purchase)
    }
}
```

### Column Configuration

A column shares the width the others leave unless it says otherwise. SwiftUI's
two width modifiers take cells here, and two more modes are TUI's own:

```swift
TableColumn("Name", value: \.name)          // Shares remaining space (default)

TableColumn("Size", value: \.size)
    .width(12)               // Exactly 12 cells

TableColumn("Notes", value: \.notes)
    .width(min: 10, ideal: 30, max: 60)     // Starts at 30, shares the rest, stays in bounds

TableColumn("Progress", value: \.progress)
    .width(.ratio(0.3))      // 30% of available width

TableColumn("Title", value: \.title)
    .width(.fit)             // Sizes to the widest header/cell (O(rows))
```

Bounded columns follow the rule a SwiftUI table on macOS lays its resizable
columns out with: each starts at its ideal width and the space left over is
shared evenly, never outside a column's bounds.

A user can resize any column but a `.width(_:)` one, within its bounds, as on
macOS: by dragging the gap after its title, or from the keyboard, where
<kbd>Ctrl</kbd>+<kbd>K</kbd> picks a column and <kbd>-</kbd>/<kbd>+</kbd>
resize it. A table bound to a ``TableColumnCustomization`` keeps the width
there, for a column with a `customizationID`; any other keeps it for as long
as it is shown. ``TableColumnContent/disabledCustomizationBehavior(_:)`` with
`.resize` takes it away (see "Customising Columns" below).

`.fit` scans every value in the column (not just the visible rows) so the
width stays stable while scrolling; prefer a fixed width or the default for
very large tables where a per-frame content scan is undesirable.

### When the Columns Do Not Fit

When the columns' minimum widths add up to more than the table's width, the
table scrolls sideways, as SwiftUI's does on macOS. A column's minimum is its
`.width(min:)`, a `.width(_:)` column's width, a `.fit` column's fitted width or
a `.ratio` column's share; a column that states none is never narrower than
its header, title and sort arrow, so every column keeps the name that says
what it is. The columns are laid out at their minimums and scroll a whole
column at a time: the first column on screen always starts at its first cell,
and the one the table's width runs out in is cut short, ending in `…`. The
header scrolls with its columns, and a horizontal scrollbar under the rows
shows where you are (`.scrollIndicators(.hidden, axes: .horizontal)` hides
it; the table still scrolls). It has a line of its own. Placed `.overContent`,
it has one only while the focus is in the table, and is otherwise drawn over
the rows' last line while the pointer is over it.

| Input | Scrolls |
|-------|---------|
| → / ← | A column, when the rows have no use for the key (a hierarchical table's open and close rows) |
| ⇧→ / ⇧← | A column, in any table; at the last or the first, nothing. In a table whose columns fit, a scroll view around it that scrolls sideways |
| The sideways wheel, or Shift with the wheel | A column a tick |
| The scrollbar | Its arrows step a column, its track pages, its thumb drags |
| ⌃K, ⌃S | The column picked, or the column now sorted by, into sight |
| Dragging a title to the table's edge | A column each time the pointer moves there, the title moving on past it (a table bound to a ``TableColumnCustomization``) |

A column wider than the table is drawn alone, cut to the table's width, with
the next column a step away. A table's only column is cut to the table too,
its long values ending in `…`. A table whose columns fit draws as it always
has.

### How Tall a Table Is

A table takes the height it is given and scrolls the rows that do not fit: the
window's, a frame's, a sheet's. Two tables in a `VStack` share the stack's
height, as two lists do.

In a vertical ``ScrollView``, which gives its content no height, a table or a
list with no frame is as tall as its rows, its header and border with them, so
several can be stacked in one page that scrolls past them all. The scroll view
scrolls them, and however many rows they have, only those on screen are
built. A table's header and horizontal scroll bar stay at the top and bottom
of the scroll view while its rows are under them, a list's section headers
stay at the top, and the keys that move a table's or list's cursor scroll the
page to keep it in sight:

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

SwiftUI draws such a table 0 points tall, so a SwiftUI app shares that code
only with a height on each table: `.frame(height:)` works the same in both,
and a table framed taller than its rows draws empty rows below them, as
SwiftUI's does. A framed table or list scrolls its own rows inside the frame;
so does one given `.containerRelativeFrame(.vertical)`, the scroll view's
height. In a `ScrollView(.horizontal)`, which gives its content its own
height, a long table or list is that tall and scrolls its own rows.

### Column Alignment

A column's alignment places both its header and its cells: `.leading` (and
`.automatic`, the default), `.center`, `.trailing`, or `.numeric` for a column
of numbers:

```swift
TableColumn("Amount") { Text($0.amount, format: .number) }
    .alignment(.numeric)     // Right-align numbers
```

On a `Group` of columns, `.alignment(_:)` aligns each of them that does not
state an alignment of its own.

### Column Help

A column's title is a few words; ``TableColumnContent/help(_:)-(Text)`` says the
rest. Its text shows as a tooltip when the pointer rests on the title, and from
the keyboard when <kbd>Ctrl</kbd>+<kbd>K</kbd> has picked the column and you
press the help key, <kbd>?</kbd>, as for any focused view's help:

```swift
TableColumn("CPU %", value: \.cpu)
    .help("Its share of one core over the last sample")
```

On a `Group` of columns, `.help(_:)` gives the text to each of them that has no
help of its own.

### Hierarchical Tables

Give a table a key path to each row's children and it draws a tree in its
first column — each level indented a step, a triangle on every row whose
children are not `nil`:

```swift
Table(files, children: \.children) {
    TableColumn("Name", value: \.name)
    TableColumn("Size", value: \.size)
}
```

Every branch starts closed. A click on a triangle opens or closes it; with the
keyboard, Right opens the focused row and Left closes it, or — on a row with
nothing to close — moves to the row it sits under. Held with ⌥, either key
carries that through every branch beneath the row.

A `rows:` closure builds a tree too: an `OutlineGroup` of rows, or a
`DisclosureTableRow` whose expansion an `isExpanded:` binding can own.

```swift
Table(of: File.self) {
    TableColumn("Name", value: \.name)
} rows: {
    DisclosureTableRow(downloads, isExpanded: $showsDownloads) {
        ForEach(downloads.children ?? []) { TableRow($0) }
    }
    OutlineGroup(projects, children: \.children)
}
```

#### A tree that starts open

`Table(_:children:)`, `List(_:children:)` and `OutlineGroup` start with every
branch closed, as SwiftUI's do. SwiftUI's take no expansion of their own; TUI's
take one as an extra, defaulted argument, `expansion:`, a binding to the set of
open branches' ids. Handed one, the table or list opens exactly the ids in the
set, and Right, Left, ⌥Right, ⌥Left and a click on a triangle write it, so the
app can open a root at launch, or a match's ancestors when Find lands on it:

```swift
@State private var open: Set<File.ID> = [root.id]
@State private var selection: File.ID?

ScrollViewReader { proxy in
    Table(files, children: \.children, expansion: $open, selection: $selection) {
        TableColumn("Name", value: \.name)
    }
    .onChange(of: match) { _, match in
        guard let match else { return }
        open.formUnion(ancestors(of: match))   // the rows above it, by id
        selection = match.id
        proxy.scrollTo(match.id)
    }
}
```

A list takes the same argument, in every form of `List(_:children:)` and of
`OutlineGroup`, in a list's `Section` too:

```swift
List(files, children: \.children, expansion: $open, selection: $selection) { file in
    Text(file.name)
}

List(selection: $selection) {
    Section("Projects") {
        OutlineGroup(projects, children: \.children, expansion: $openProjects) { Text($0.name) }
    }
}
```

This is the windowed way to a tree that starts open. The table or list keeps its
outline between frames while the rows and the set are the same, and builds only
the rows it draws, however many are open. A change to the set puts in or takes out
only the rows beneath the branches that opened or closed in a table, and makes a
list's outline once. It is TUI's alone: a SwiftUI port drops the argument and writes its rows
as below (for a list, nested `DisclosureGroup`s bound to the set).

The other way, SwiftUI's, is to write the rows yourself: a `TableRowContent` of
your own that names itself for each branch's children, each branch a
`DisclosureTableRow` bound to an expansion you keep. Its rows are built again
every frame, every open branch's, so it suits a tree of hundreds of rows rather
than one of thousands. Here the app keeps the branches the user has closed, so
every other one is open:

```swift
struct ProcessRows: TableRowContent {
    let processes: [Process]
    @Binding var closed: Set<Process.ID>

    var tableRowBody: some TableRowContent<Process> {
        ForEach(processes) { process in
            if let children = process.children {
                DisclosureTableRow(process, isExpanded: Binding(
                    get: { !closed.contains(process.id) },
                    set: { open in if open { closed.remove(process.id) } else { closed.insert(process.id) } }
                )) {
                    ProcessRows(processes: children, closed: $closed)
                }
            } else {
                TableRow(process)
            }
        }
    }
}

Table(of: Process.self) {
    TableColumn("Name", value: \.name)
} rows: {
    ProcessRows(processes: roots, closed: $closed)
}
```

Right, Left and a click on a triangle write the binding, so the set is always
what the user sees, ready to save.

### Rows That Cannot Be Selected

`.selectionDisabled(_:)` on a row — or on a `ForEach` of rows, or any other
row content — keeps it out of the selection: a click or Space on it does
nothing, Up and Down step over it, and it draws faint, as a `List` row under
the same modifier does.

```swift
Table(of: Item.self, selection: $selection) {
    TableColumn("Name", value: \.name)
} rows: {
    ForEach(items) { item in
        TableRow(item)
            .selectionDisabled(item.isLocked)
    }
}
```

### Striped Rows

A table tints every other row, as a macOS table does — the second, the
fourth and so on, the first left plain — counting from each section's first
row however far the content has scrolled; a list does not.
`.alternatingRowBackgrounds(_:)` says otherwise for the tables and lists
inside it: `.enabled` stripes a list too, `.disabled` leaves a table plain. A
focused or selected row keeps its own highlight.

### A Row's Own Background

`.listRowBackground(_:)` with a colour, on a cell's view, fills that cell's
whole row: the selection mark's column, every cell and the gaps between them.
It is drawn over the stripe, and a selected or focused row still shows its own
highlight. A table can tint its rows by what they hold:

```swift
Table(processes, selection: $selection) {
    TableColumn("Name") { process in
        Text(process.name)
            .listRowBackground(process.isBusy ? Color.red : nil)
    }
    TableColumn("CPU", value: \.cpuText)
}
```

Where several cells of one row give a colour, the first column's wins. A
SwiftUI table on the Mac ignores the modifier; TUI's draws the colour.

### Section Headers Stay in View

Scrolled into a section, a list draws that section's header over its first
line, as a macOS list floats its section headers: the header stays while the
section's rows scroll under it, and gives way to the next section's when that
one reaches the top. Moving the cursor with the keys keeps it below the
header — the list scrolls a line further instead — and so does a row that
`scrollTo(_:anchor:)` scrolls to, while a wheel or the scroll bar moves the
rows and not the cursor, so it can carry the cursor's row under the header as
it can carry it off screen. A click on the header is
the header's, not the row's beneath. Every style pins but `.sidebar`, which
does not on macOS either; a footer never pins, and nor does a header that
would take every line the rows have.

### Separators

A separator is a faint `─` rule on a line of its own between two rows — a
terminal row has no hairline thinner than a cell. None are drawn unless asked
for: `.listRowSeparator(.visible)` on a row draws the line under it,
`.listSectionSeparator(.visible)` on a `Section` the lines under its header
and under its last row, and either written on the `List` itself is every
row's or every section's. A row's own `.hidden` still wins. The list's last
row never has one. `.listRowSeparatorTint(_:)` and
`.listSectionSeparatorTint(_:)` colour them, and the
`.listRowSeparatorLeading` and `.listRowSeparatorTrailing` alignment guides
move their ends — set on the row's view or on one inside its stacks, with the
separator modifiers written around it or not.

```swift
List {
    ForEach(items) { item in
        Text(item.name)
    }
}
.listRowSeparator(.visible)
```

### Hovering Over a Row

`.onHover(perform:)` on a row tells its action `true` when the pointer comes
onto the row and `false` when it leaves, the way it does for a view.

### Table Styles

A table draws inside a rounded border unless `.tableStyle(_:)` says
otherwise. `.inset` takes the border away: the header and rows sit a cell in
from the table's edges, and the two lines the border took go to the rows.

```swift
Table(people) {
    TableColumn("Name", value: \.name)
}
.tableStyle(.inset)
```

`.surface`, TUI's own and a prototype, tells the table from the text
around it by a surface of its own instead of a border: `.inset`'s layout on
the surface a `TabView`'s body is drawn on, the header a step stronger. A
list takes the same look from `.listStyle(.surface)`, its title and section
headers on the stronger step. Whether the default should look like this is
an open question; the name may change.

`.automatic` and `.bordered` both draw the border. Every style stripes;
`.alternatingRowBackgrounds(.disabled)` turns the stripes off under any of
them.

### Hiding the Column Headers

`.tableColumnHeaders(.hidden)` takes the header line away and gives it to the
rows. A sortable table still sorts from the keyboard.

### Showing and Hiding Columns

`.defaultVisibility(.hidden)` hides a column. Bind the table to a
``TableColumnCustomization`` and give the columns identifiers, and the
customisation decides — persisted, if you like, in `@SceneStorage`:

```swift
@SceneStorage("ReportsTable") private var customization: TableColumnCustomization<Report>

Table(reports, columnCustomization: $customization) {
    TableColumn("Title", value: \.title).customizationID("title")
    TableColumn("Owner", value: \.owner)
        .customizationID("owner")
        .defaultVisibility(.hidden)
}

customization[visibility: "owner"] = .visible
```

The customisation records only what has been changed: a column it says
nothing about follows its default visibility.

### In a Compact Size Class

Where `\.horizontalSizeClass` is `.compact` — in a terminal narrower than 80
columns, or where an app writes it — a table keeps its header and as many
columns as fit. The first column always stays, and keeps 20 cells, or its
ideal width where it states one, before a column beside it gives way. Beside
it, the table keeps the other columns at their minimum widths in this order:

1. The column the rows are sorted by.
2. The columns with the highest priority, set with
   ``TableColumnContent/compactPriority(_:)``.
3. The columns further left.

The kept columns stay in their order. A first column wider than its room is cut
to it before any other column gives way. With no room for even one column
beside it, the first column stays alone, across the table's whole width. The
first column is the first the customisation shows.

```swift
Table(files, sortOrder: $sortOrder) {
    TableColumn("Name", value: \.name)
    TableColumn("Kind", value: \.kind)
        .width(10)
    TableColumn("Size", value: \.size)
        .width(8)
        .compactPriority(1)  // kept before Kind
    TableColumn("Modified", value: \.modified)
        .width(16)
}
```

In a 60-column terminal this table keeps Name, Kind and Size. Sorted by
Modified, it keeps Name, Size and Modified.

You sort by what you see: <kbd>Ctrl</kbd>+<kbd>S</kbd> and the column keys
choose among the columns kept. Copy and Copy As still copy every column the
table shows, including those that gave way, so a narrow terminal loses none of
the data.

This is not SwiftUI's way: on iPhone, a table shows its first column alone and
no header. A terminal is often wider than a phone, so TUI keeps what fits (see
<doc:DifferencesFromSwiftUI>). To say more in a column the table keeps, read
the size class and put more in that column, as SwiftUI's documentation
suggests:

```swift
@Environment(\.horizontalSizeClass) private var horizontalSizeClass

TableColumn("Name") { person in
    Text(horizontalSizeClass == .compact ? person.fullName : person.givenName)
}
```

In the column on top of a collapsed ``NavigationSplitView``, choosing a row
selects it and shows the next column, as a `List`'s does.

### Multi-Line Cells and Truncation

By default each cell occupies a single line (the classic table look). Raise a
column's line limit with `.lineLimit(_:)` to let wide values — or values
containing explicit line breaks — wrap onto further lines; the row grows to its
tallest cell, and content beyond the limit is folded into the last line and
truncated with an ellipsis:

```swift
TableColumn("Notes", value: \.notes)
    .lineLimit(3)            // Wrap up to 3 lines per cell
```

Cells are always clipped to the column width so the table stays aligned.
`.truncationMode(_:)` chooses *which* part of an over-long value survives —
for example `.head` keeps the end of a long file path:

```swift
TableColumn("Path", value: \.path)
    .truncationMode(.head)   // Keep the end, drop the start
```

### Scrolling by line, by row, or by page

When rows span multiple lines, the scroll target behaviour decides how far a
scroll step goes. With none — or under `.scrollGranularity(.line)`, which takes
a subtree back to it — a step moves terminal lines: tall rows scroll into view
gradually and may rest partially clipped at the top edge. SwiftUI's
`.viewAligned` gives the classic TUI behaviour, where a scroll step lands with
the top row fully visible, and `.paging` makes every step a page:

```swift
List("Notes", selection: $selected) { ... }
    .scrollTargetBehavior(.viewAligned)
```

`.viewAligned(limitBehavior: .alwaysByOne)` moves one row a step. A step is
sized by the behaviour; it is not a promise about the bottom edge. Either way
the row that straddles it is drawn as far as it fits, so the viewport is always
exactly filled and a fixed-height list never looks as though it truncated its
own visible area. See ``ScrollTargetBehavior`` for what a `List` or `Table`
honours.

Multi-line rows also have a *height*, and a scrollbar metered in lines needs
the total. Measuring every row to find it means wrapping the text of rows
nobody can see, on every frame — so by default they are sampled instead
(``ScrollExtentPrecision/approximate``). The visible rows are always exact,
and both ends of the travel are pinned: an unscrolled view puts the thumb at
the top of its track, and the furthest scroll puts it flush at the bottom.
Only the middle can drift, and only when rows differ wildly in height. Where
a proportionally exact thumb matters more than the cost, opt in:

```swift
Table(logEntries) { ... }
    .scrollExtentPrecision(.exact)
```

Single-line rows are unaffected — there a line *is* a row, so the extent is
already exact at no cost.

## Row Actions

A row can carry actions besides its selection:

- **Swipe actions.** ``View/swipeActions(edge:allowsFullSwipe:content:)`` on a
  row gives it buttons revealed at its edge. A terminal reports no swipe, so
  ⇧→ reveals the leading edge's and ⇧← the trailing edge's on the cursor row
  (⌃L and ⌃T where the terminal doesn't report Shift on the arrows); the same
  chord again is the full swipe. Revealed, ← →, Tab and F7 move between the
  buttons, Return presses one and Escape slides them away. A `Tab` takes them
  too, with `TabContent`'s `swipeActions(edge:allowsFullSwipe:content:)`:
  its row in a `.sidebarAdaptable` sidebar reveals them the same way.
- **Delete.** `onDelete(perform:)` on the `ForEach` makes Delete and Backspace
  remove the focused row; ``View/deleteDisabled(_:)`` exempts a row, as
  ``View/moveDisabled(_:)`` does from reordering. When a `List` or `ForEach` is
  bound directly to a collection with `editActions:` — or a `Table` uses
  `onMove(_:)` with a collection binding — TUI registers undo and redo steps on
  the environment's `UndoManager` automatically (coalescing a `.live` drag into
  one step), whereas closure-based `onMove` and `onDelete` leave undo completely
  in your app's hands.
- **Context menu.** `contextMenu(forSelectionType:menu:primaryAction:)` on the
  list or table shows a menu for the selected rows, opened by a secondary click
  or ⇧F10; its `primaryAction` runs on a double-click or Return. From the
  keyboard both act on the cursor row alone, or on the whole selection where
  the cursor row is selected, while a
  ``View/onDeleteCommand(perform:)`` that reads the selection acts on the
  selection, which the arrows don't move by default: add
  `.selectionFollowsCursor()` for them to move both, as on macOS.
- **Refresh.** `refreshable(action:)` on a list makes ⌃R run the action, with a
  spinner over the top row while it runs. A list that can be reordered keeps ⌃R
  for picking a row up while it has the focus (below); the refresh runs when the
  focused control does not take the key.

## Reordering from the Keyboard

A list or table that takes `onMove` can be reordered without a mouse.
<kbd>Ctrl</kbd>+<kbd>R</kbd> picks the focused row up; from there the movement
keys — arrows, <kbd>Home</kbd>/<kbd>End</kbd>, <kbd>Page Up</kbd>/<kbd>Down</kbd>
— move its landing slot, <kbd>Return</kbd> places it and <kbd>Escape</kbd> puts
it back. Nothing else changes meaning, and a key the mode does not claim keeps
its own.

That is a mode rather than the modifier+arrow chord every editor uses, because
Apple Terminal strips modifiers from <kbd>↑</kbd>/<kbd>↓</kbd> entirely — a
`⌥↑` binding is not merely unbound there, it is undeliverable. The mode needs no
modifiers at all, so it works in every terminal, and a long move costs three
keys rather than two hundred: pick up, <kbd>End</kbd>, <kbd>Return</kbd>.

What the move *shows* is ``RowReorderFeedback``, as with a drag — except that
``RowReorderFeedback/cursor`` has no cursor to ride, so a keyboard move shows
``RowReorderFeedback/dimmed`` instead: the same faint copy of the row in the slot
it would land in, rather than an empty gap and a row that is nowhere.

There are accelerators for the common cases, too, with no mode to enter or
leave: <kbd>Ctrl</kbd>/<kbd>Option</kbd>+<kbd>↑</kbd>/<kbd>↓</kbd> move the
focused row one place, <kbd>Option</kbd>+<kbd>Home</kbd>/<kbd>End</kbd> send it
to an end, <kbd>Option</kbd>+<kbd>PageUp</kbd>/<kbd>PageDown</kbd> move it a
screenful, and holding <kbd>Shift</kbd> with any of them applies the
`shiftStepMultiplier` coarse step.

Two chords for the nudge because neither works everywhere. macOS binds
<kbd>Ctrl</kbd>+<kbd>↑</kbd>/<kbd>↓</kbd> to Mission Control system-wide, so on
a stock Mac they never reach the terminal at all — but they are the natural
binding on Linux and Windows, where nothing intercepts them. <kbd>Option</kbd> is what macOS
leaves alone; Apple Terminal needs "Use Option as Meta key", and even then
strips modifiers from <kbd>↑</kbd>/<kbd>↓</kbd> specifically, which is why
``RowAction/pickUpRow`` — which needs no modifier at all — remains the route
that always works.

While a row is being dragged with the *mouse*, the movement keys scroll the
viewport instead of moving the cursor — that is how you reach a destination
that is off screen without letting go. They leave the cursor and the selection
where they are, because the next pointer movement would snap the cursor back to
the row under the pointer anyway.

Holding <kbd>Shift</kbd> with any of the movement keys moves the row by the
`shiftStepMultiplier` coarse step, the same as it does for the cursor.

A move started from the keyboard always previews with a slot — the row shown
faint where it would land — whatever ``RowReorderFeedback`` the view asked for.
A mouse drag needs no indication that it is happening; the pointer is one.
<kbd>Ctrl</kbd>+<kbd>R</kbd> puts the control into a state that is otherwise
invisible, and `.live` — which only shuffles the data — would show nothing at
all.

The feedback and every chord here are set by modifiers on the list, table or anything around it:
``View/rowReorderFeedback(_:)`` picks `.live`, `.dimmed` or `.cursor` for a
pointer's drag, and ``View/rowShortcuts(_:)`` rebinds a chord (see
``RowShortcuts``):

```swift
List(selection: $selection) {
    ForEach(tasks) { task in Text(task.title) }
        .onMove { from, to in tasks.move(fromOffsets: from, toOffset: to) }
}
.rowReorderFeedback(.dimmed)
.rowShortcuts([.pickUpRow: .only(KeyboardShortcut("m", modifiers: .control))])
```

### Reordering Several Rows

Grab any row of a multi-selection and the whole selection comes — macOS's rule,
and what makes a multi-row drag discoverable at all. Grabbing an *unselected* row
takes only that row, which is how you move one row out of a selection without
clearing it first.

They travel as a block and land as one: a disjoint selection arrives contiguous,
in its original relative order, through a single `onMove`. So the preview shows
one slot however many rows are in hand — a gap per row would promise something
the drop does not do — and that slot is as tall as the block, holding a faint
copy of every row under ``RowReorderFeedback/dimmed`` and making room for all of
them under ``RowReorderFeedback/cursor``, which floats the whole block on the
pointer. Grab it by its third row and it hangs from its third row.

Inside a `Section` the block keeps to its section: End, Page Down and the arrows
stop its slot after the section's last row however many rows are in hand, and a
drag held at the list's edge carries it no further.

Under ``RowReorderFeedback/live`` a block shuffles as the pointer crosses slots,
exactly as one row does — it lands after the row it is dragged onto going down,
before it going up. A *keyboard* move of several rows previews with a slot instead,
whatever the view asked for: it has a cancel, and while one `onMove` can gather a
scattered selection into a block, nothing can scatter it back, so there would be
nothing to cancel to.

## Sorting from the Keyboard

A ``Table`` with a `sortOrder` binding sorts from the keyboard as well as from a
header click: <kbd>Ctrl</kbd>+<kbd>S</kbd> sorts by the next sortable column,
wrapping round to the first, <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>S</kbd> by the
previous one, and <kbd>Ctrl</kbd>+<kbd>D</kbd> reverses the current direction.
All run the same rule a click runs — the same
`KeyPathComparator` promotion, with the sort it displaced kept behind it as the
tie-break — so the two routes cannot drift apart.

A column of strings given no comparator, such as `TableColumn("Name", value: \.name)`, sorts as Finder lists names,
case aside and `item2` before `item10`, on every platform, as SwiftUI's `.localizedStandard` does on a Mac. One given a
comparator sorts with it. A sort order your app writes itself, such as the first one it seeds the binding with, is
Foundation's: off Apple platforms `KeyPathComparator(\.name)` orders strings by their characters' codes, and the
header's order takes over once someone sorts by that column.

Reversing is a Control letter of its own rather than a chord with Shift on it.
<kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>S</kbd> reaches an app only where the
terminal tells it from <kbd>Ctrl</kbd>+<kbd>S</kbd>, as one speaking the kitty
keyboard protocol does: elsewhere they are the same byte, and it sorts by the
next column. All three are rebindable: see ``RowAction/sortNextColumn``,
``RowAction/sortPreviousColumn`` and ``RowAction/reverseSortOrder``.

## Customising Columns

A ``Table`` bound to a ``TableColumnCustomization`` lets its user hide, move and
resize the columns that have a `customizationID`, as a macOS table does: a
right-click (or <kbd>Ctrl</kbd>-click) on the header opens a menu that hides the
column clicked and shows or hides any other; dragging a title moves its column;
dragging the gap after a title resizes it within its declared bounds, and the
width is kept in the customisation. From the keyboard, <kbd>Ctrl</kbd>+<kbd>K</kbd>
picks a column — ←/→ pick another, <kbd>&lt;</kbd>/<kbd>&gt;</kbd> move it,
<kbd>-</kbd>/<kbd>+</kbd> resize it, Return opens the menu on it and Escape lets
it go. ``TableColumnContent/disabledCustomizationBehavior(_:)`` takes away what it
names; ``RowAction/customizeColumns`` rebinds the chord.

### Adding to the Column Menu

``View/tableColumnMenu(forSelectionType:menu:)`` puts items of your own in a table's menus, for the column that was
clicked: how to show its values, say, or a chart of them to copy.

```swift
Table(processes, selection: $selection, columnCustomization: $columns) {
    TableColumn("Name", value: \.name)
        .customizationID("name")
    TableColumn("CPU") { Text($0.cpu, format: .percent) }
        .customizationID("cpu")
}
.tableColumnMenu(forSelectionType: Process.ID.self) { rows, column in
    if column == "cpu" {
        Toggle("Percent of One Core", isOn: $perCore)
    }
    if rows.isEmpty {
        Button("Columns…") { showsColumns = true }
    }
}
```

The closure gets the rows the menu acts on, and the `customizationID` of the column it was opened in. It fills in
two menus:

- **A title's menu**, with no rows. Your items go between Hide and the list of columns:

  ```text
  ╭───────────────────────╮
  │ Hide “CPU”            │
  │───────────────────────│
  │ □ Percent of One Core │
  │ Columns…              │
  │───────────────────────│
  │ ■ Name                │
  │ ■ CPU                 │
  ╰───────────────────────╯
  ```

- **A row's menu**, with the rows `contextMenu(forSelectionType:menu:primaryAction:)` would give. Your items follow
  that menu's.

A table with no `columnCustomization` and no row menu opens a menu of your items alone. Give its columns a
`customizationID` all the same: it's how you tell them apart. Where you build nothing, nothing shows: no divider, and
no empty menu.

The column is `nil` for one with no identifier, in the table's margins, and in the space below its rows. It's `nil`
for ⇧F10 on a row too, which is on no column, unless one is picked with ⌃K.

## Copying Rows

As in SwiftUI, a table copies nothing of its own: put `copyable(_:)` or
`onCopyCommand(perform:)` on it to say what Copy (⌃C) puts on the clipboard.
Add ``View/tableCopyCommands(_:)`` and the table does it for you, as text:

```swift
Table(processes, selection: $selection) {
    TableColumn("Name", value: \.name)
    TableColumn("CPU", value: \.cpu)
}
.tableCopyCommands(.visible)
```

- **Copy** puts the selected rows on the clipboard as tab-separated text,
  which pastes into a spreadsheet's cells. ⌃C does the same while the table has
  the focus. With nothing selected, ⌃C goes on to whatever is around the table.
- **Copy As** puts them on as **Plain Text**, with the columns lined up as the
  table aligns them; **Tab-Separated**; **CSV**, quoted as RFC 4180 says; or a
  **Markdown** table, with each `|` in a cell escaped.

Both end the row's context menu, which a secondary click on a row opens, or
⇧F10 on the cursor row. There they act on the rows a selection menu acts on:
the selection, when the row is in it, or else the row alone. They also end the
header's menu, opened by a secondary click on the header or by Return on a
column picked with ⌃K, where they act on the selection. Copy As with no rows to
act on copies every row.

The text has a line of the columns' titles first, then a line for each row.
It holds every column the table shows, in the order shown, including any
scrolled out of sight or left out of a compact table, and none that's hidden. Each cell is copied in full,
not cut to fit: a key path's value, or a `Text`'s words. A cell that is some
other view copies the text it draws.

A list has no columns, so it has a modifier of its own,
``View/listCopyCommands(_:)``, with Copy alone. Copy puts the rows on the
clipboard as the text they show, a row after the row before, in the list's
order. A row of several lines gives all of them. ⌃C copies the selected rows,
and Copy at the end of the row's context menu copies the rows the menu acts
on, as in a table. On a row holding one picture, Copy Image comes after it.
Section headers and footers are left out, and an outline's row gives its label
without the triangle and indent before it:

```swift
List(files, selection: $selection) { file in
    Text(file.name)
}
.listCopyCommands(.visible)
```

## Scroll Indicators

When the rows don't all fit, a list or table draws a scroll bar at its right-hand edge, in a column of its own, so the rows have one column less. The bar shows where you are in the rows, and can be dragged or clicked. ``View/scrollIndicatorPlacement(_:)`` with `.overContent` leaves the rows that column, and draws the bar over them while the pointer is there (<doc:ScrollingGuide>).

Hide it, or change how it's drawn, with the same modifiers a ``ScrollView`` takes:

```swift
List("Items", selection: $selected) { ... }
    .scrollIndicators(.hidden)       // .automatic / .visible / .hidden / .never

List("Items", selection: $selected) { ... }
    .scrollbarArrows(.single)        // .none / .single / .double
    .scrollbarWidth(2)               // a double-width bar; 1 by default
```

The scrollbar supports a proportional thumb, drag, click-to-page or
click-to-jump, end-arrow stepping, and auto-repeat while a button is held.

A list or a table keeps one cell clear between its rows' content and the
bar, so its text does not run into the bar's column of ink; a row's fill (a
stripe, the selection, the focused row's breath) still runs on to the bar.
``View/scrollbarSpacing(_:)`` changes it — `0` puts the content against the
bar, `2` or `3` give it more room:

```swift
Table(files) { ... }
    .scrollIndicators(.visible)
    .scrollbarSpacing(0)
```

A list sized to fit its rows (under `.fixedSize(horizontal: true, vertical: false)`,
or as a split view's column sized to fit) counts the bar and that cell in its
width once it has more rows than lines, so its widest row is still shown whole.

To say how many rows are out of view instead of showing a bar, ask for the text style. It takes a row at each edge that has rows beyond it, rather than a column:

```swift
List("Items", selection: $selected) { ... }
    .scrollIndicatorStyle(.text)
```

```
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

## List Modifiers

How rows look is set on the row: `listRowBackground(_:)`,
`listRowInsets(_:)`, `listItemTint(_:)` and, on the list,
``View/listSeparatorStyle(_:)``; `sectionActions(content:)` puts buttons in a
section's header. `.listStyle(_:)` picks among `.automatic`, `.bordered`,
`.grouped`, `.inset`, `.insetGrouped`, `.plain`, `.sidebar` and `.surface` (see
<doc:ControlStyles>). The two grouped styles are iOS's: `.insetGrouped` draws a
box round the rows, and `.grouped` is the same without the box, its rows running
to the list's edges.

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
| ``View/listCopyCommands(_:)`` | Copy for the rows, as the text they show (see <doc:ListAndTable#Copying-Rows>) |
| `.disabled(_:)` | Prevents keyboard interaction |

A ``Table`` has its own:

| Modifier | Description |
|----------|-------------|
| ``View/tableEmptyPlaceholder(_:)-(LocalizedStringKey)`` | Text shown when a table has no rows |
| ``View/tableColumnSpacing(_:)`` | Cells between columns (default 2) |
| ``View/tableRowHeights(_:)`` | Whether rows keep to one line or grow to their tallest cell (``TableRowHeights``) |
| ``View/tableColumnMenu(forSelectionType:menu:)`` | Items of your own in a title's menu and a row's, for the column clicked (see <doc:ListAndTable#Adding-to-the-Column-Menu>) |
| ``View/tableCopyCommands(_:)`` | Copy and Copy As for the rows, as text (see <doc:ListAndTable#Copying-Rows>) |

The placeholders and the column spacing are view modifiers, like
`.listStyle(_:)` and `.tableStyle(_:)`: they can come anywhere in a chain, and
set on a container they reach every list or table inside it, the nearest one
winning.

## Environment Propagation

Modifiers applied to List or Table propagate to their content:

```swift
List("Items", selection: $selected) {
    ForEach(items) { item in
        Text(item.name)  // Inherits red foreground
    }
}
.foregroundStyle(.red)
```

## How Rows Show Focus and Selection

A row says two things at once, and they are separate questions. The
**background** says where the cursor is; the **mark** in the row's leading
gutter says what is selected. `List` and `Table` answer both the same way.

| State | Background | Gutter |
|-------|------------|--------|
| Focused + Selected | Pulsing accent | `●` in the accent |
| Focused only (the cursor row) | Pulsing focus wash | blank |
| Selected, not the cursor row | Subtle accent, still | `●`, dimmed |
| Neither | Default | blank |

So a control with no selection draws no mark on any row: being under the
cursor is not being chosen. The subtle accent is what says "selected" where the
mark is hidden (`.rowSelectionIndicator(.hidden)`). `.unfocusedSelectionVisibility(.hidden)`
collapses the third row of that table into the fourth — background and mark
together — for a transient list where an ambient highlight is more noise
than signal.

A row's own colour, from `.listRowBackground(_:)` with a colour, is the
"Default" of a row: it takes the place of the stripe, and the focus and the
selection are drawn over it. So a tinted row still shows that it is selected,
and shows its colour again once the selection moves on:

```swift
List(tasks, selection: $selection) { task in
    Text(task.title)
        .listRowBackground(task.isOverdue ? Color.red : nil)
}
```

A view given to `.listRowBackground(_:)` is drawn inside the row instead, so
it covers the highlights.

The cursor row of a control that has the keys breathes, selected or
not: motion is what says where the keys go, on a list as on every other
focused control. Selected, it breathes the accent; not selected, the neutral
focus wash (``Palette/focusWashPulse()``). At truecolour and 256 colours the
fills are chosen together, so each state stays distinguishable from the
others: each breath's dim end sits a little above what it extends — the page,
or the selected-row tint — and a selected cursor row peaks brighter than
either an unselected one or a selected row. The shipped palettes' fills were
chosen at coding time; every other palette's — a custom one, the terminal's
own colours, a `.tint` subtree — come from a rule that places them the same
way. A `focusBackground` a palette states is drawn as stated: at truecolour
the unselected cursor row breathes up from it to twice its distance from the
page, and on 256 colours its entries are kept wherever the selected rows
still stand apart from it. On 16 colours the fills are slots of the table the
terminal reports, and where sixteen are too few to keep the states apart, one end
of a cursor row's breath is reverse video: the whole row the text's colour, and
everything on it the page's. The ● is
what tells the two apart: most palettes' wash shares the accent's hue. A control drawn with `.rowSelectionIndicator(.hidden)` has no ●,
and its cursor row breathes all the same, selected or not: the focus indicator
always visibly breathes. A control that does not have the keys draws no
breath: unfocused, it has no cursor row; focused in a window that has lost the
terminal's focus, its cursor row holds still — the subtle accent on a selected
row, the plain wash on one that is not (see <doc:FocusSystem>).

A control that can never draw a mark does not keep the cells for one.
`Table(_:columns:)` (no selection binding) and `.rowSelectionIndicator(.hidden)`
both give the two cells back, so their rows and header start one cell inside
the border like any other bordered content. Only the structural conditions
count: which row is selected, and whether an unfocused selection is shown,
change while the app runs, and a column that appeared when you clicked would
shift every value in the table sideways. `List` reserves nothing to give
back — it draws its mark in the single pad cell its rows already had.

How the pulse animates is a separate setting again:
`.selectionIndicatorStyle(.none | .blink | .pulse)`, and its speed is
`.indicatorAnimationSpeed(_:for: .focusEmphasis)`. Both govern the emphasis, not
which cells carry it.

## See Also

- ``List``
- ``Table``
- ``TableColumn``
- ``ColumnWidth``
- ``TruncationMode``
- ``Section``
- ``ForEach``
- ``SelectionMode``
- <doc:FocusSystem>
- <doc:DragAndDrop>
- <doc:ControlStyles>
