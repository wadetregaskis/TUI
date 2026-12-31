# Building Tables

Build multi-column tables with custom cells, sorting, column customisation, outlines, and responsive compact layouts.

## Overview

``Table`` displays tabular data with column headers, alignment, configurable and resizable widths, multi-column sorting, hierarchical outlines, and keyboard-driven column customisation.

Not sure whether ``Table`` is the right container? See <doc:CollectionViews#Choosing-a-Container> for a comparison with ``List``, ``LazyVStack``, and ``VStack``.

## Basic Usage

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

Pass a `Set` binding to `selection:` for multi-selection, or omit `selection:` for a read-only table (see <doc:CollectionViews#Row-Identity-and-Selection>).

## Columns and Cells

A ``TableColumn`` built from a `String` key path shows that string, and TUI's `TableColumn(_:value:format:)` formats any property with a `FormatStyle` while keeping unchanged rows memoised across frames (and sorting by the underlying property in a sortable table). Any other column takes a `@ViewBuilder` content closure that builds the cell's view from the row, as in SwiftUI:

```swift
Table(files, selection: $selectedFile) {
    TableColumn("Name", value: \.name)
    TableColumn("Size", value: \.byteCount, format: .byteCount(style: .file))
    TableColumn("Kind") { file in
        Label(file.kind, systemImage: file.symbol)
    }
}
```

A plain `Text` cell is drawn exactly as the key-path column's string is. Any other view is rendered at the column's width, one line high unless the column's `lineLimit(_:)` or `.tableRowHeights(_:)` gives it more; wrapping a composite `Equatable` cell view in `.equatable()` skips rebuilding it when its inputs have not changed.

Columns compose the way SwiftUI's do: an `if`/`else` in the column list, a `Group`, columns factored into a `@TableColumnBuilder` property, and ``TableColumnForEach`` for columns computed from data. A `@TableColumnBuilder` block accepts up to ten columns directly; for more than ten columns, group them with `Group` (producing a ``TupleTableColumnContent``) or generate them with ``TableColumnForEach``. A column list has no `for` loop.

### Column Widths

A column shares the width the others leave unless it says otherwise. SwiftUI's two width modifiers take cells here, and two more modes are TUI's own (see ``ColumnWidth``):

```swift
TableColumn("Name", value: \.name)          // Shares remaining space (default)

TableColumn("Size", value: \.size)
    .width(12)                              // Exactly 12 cells

TableColumn("Notes", value: \.notes)
    .width(min: 10, ideal: 30, max: 60)     // Starts at 30, shares the rest, stays in bounds

TableColumn("Progress", value: \.progress)
    .width(.ratio(0.3))                     // 30% of available width

TableColumn("Title", value: \.title)
    .width(.fit)                            // Sizes to the widest header/cell (O(rows))
```

Bounded columns follow the rule a SwiftUI table on macOS lays its resizable columns out with: each starts at its ideal width and the space left over is shared evenly, never outside a column's bounds.

A user can resize any column except a `.width(_:)` one, within its bounds, as on macOS: by dragging the gap after its title, or from the keyboard, where <kbd>Ctrl</kbd>+<kbd>K</kbd> picks a column and <kbd>-</kbd>/<kbd>+</kbd> resize it. A table bound to a ``TableColumnCustomization`` keeps the width there, for a column with a `customizationID`; any other keeps it for as long as it is shown. ``TableColumnContent/disabledCustomizationBehavior(_:)`` with `.resize` takes it away (see <doc:TableGuide#Customising-Columns>).

`.fit` scans every value in the column (not just the visible rows) so the width stays stable while scrolling; prefer a fixed width or the default for very large tables where a per-frame content scan is undesirable.

### Column Alignment

A column's alignment places both its header and its cells: `.leading` (and `.automatic`, the default), `.center`, `.trailing`, or `.numeric` for a column of numbers (see ``TableColumnAlignment``):

```swift
TableColumn("Amount") { Text($0.amount, format: .number) }
    .alignment(.numeric)     // Right-align numbers
```

On a `Group` of columns, `.alignment(_:)` aligns each of them that does not state an alignment of its own.

### Column Help

A column's title is a few words; ``TableColumnContent/help(_:)-(Text)`` says the rest. Its text shows as a tooltip when the pointer rests on the title, and from the keyboard when <kbd>Ctrl</kbd>+<kbd>K</kbd> has picked the column and you press the help key, <kbd>?</kbd>, as for any focused view's help:

```swift
TableColumn("CPU %", value: \.cpu)
    .help("Its share of one core over the last sample")
```

On a `Group` of columns, `.help(_:)` gives the text to each of them that has no help of its own.

### Multi-Line Cells, Row Heights, and Truncation

By default each cell occupies a single line (the classic table look). Raise a column's line limit with `.lineLimit(_:)` to let wide values — or values containing explicit line breaks — wrap onto further lines; the row grows to its tallest cell, and content beyond the limit is folded into the last line and truncated with an ellipsis:

```swift
TableColumn("Notes", value: \.notes)
    .lineLimit(3)            // Wrap up to 3 lines per cell
```

Cells are always clipped to the column width so the table stays aligned. `.truncationMode(_:)` chooses *which* part of an over-long value survives — for example `.head` keeps the end of a long file path:

```swift
TableColumn("Path", value: \.path)
    .truncationMode(.head)   // Keep the end, drop the start
```

The rest of a cut cell is a tooltip away: rest the pointer on it. From the
keyboard, the help key, `?`, shows every cut cell of the row you are on, and of each row you
move to until you press it again. A cut column title shows the whole of
itself too, unless the column has help. To turn this off, put `.tooltips(.never)` on the
table.

To let composite view cells grow their rows automatically without specifying `.lineLimit(_:)` on every column, set ``View/tableRowHeights(_:)`` with ``TableRowHeights``:

- **`.lineLimited`** (the default) — every cell stays one line unless its column's `lineLimit(_:)` allows more, so single-line tables size themselves without building every row.
- **`.automatic`** — matches SwiftUI on macOS: any content-closure column without a `lineLimit(_:)` grows its row to its cell's natural height (measuring every row).
- **`.automaticExceptText`** — grows rows for non-`Text` view cells (such as multi-line stacks) while keeping `Text` columns to one line at the cost of `.lineLimited`.

### When the Columns Do Not Fit

When the columns' minimum widths add up to more than the table's width, the table scrolls sideways, as SwiftUI's does on macOS. A column's minimum is its `.width(min:)`, a `.width(_:)` column's width, a `.fit` column's fitted width, or a `.ratio` column's share; a column that states none is never narrower than its header, title, and sort arrow, so every column keeps the name that says what it is. The columns are laid out at their minimums and scroll a whole column at a time: the first column on screen always starts at its first cell, and the one the table's width runs out in is cut short, ending in `…`. The header scrolls with its columns, and a horizontal scrollbar under the rows shows where you are (`.scrollIndicators(.hidden, axes: .horizontal)` hides it; the table still scrolls). It has a line of its own. Placed `.overContent`, it has one only while the focus is in the table, and is otherwise drawn over the rows' last line while the pointer is over it.

| Input | Scrolls |
|-------|---------|
| `→` / `←` | A column, when the rows have no use for the key (a hierarchical table's open and close rows) |
| `⇧→` / `⇧←` | A column, in any table; at the last or the first, nothing. In a table whose columns fit, a scroll view around it that scrolls sideways |
| The sideways wheel, or Shift with the wheel | A column a tick |
| The scrollbar | Its arrows step a column, its track pages, its thumb drags |
| `⌃K`, `⌃S` | The column picked, or the column now sorted by, into sight |
| Dragging a title to the table's edge | A column each time the pointer moves there, the title moving on past it (a table bound to a ``TableColumnCustomization``) |

A column wider than the table is drawn alone, cut to the table's width, with the next column a step away. A table's only column is cut to the table too, its long values ending in `…`. A table whose columns fit draws as it always has.

### In a Compact Size Class

Where `\.horizontalSizeClass` is `.compact` — in a terminal narrower than 80 columns, or where an app writes it — a table keeps its header and as many columns as fit. The first column always stays, and keeps 20 cells, or its ideal width where it states one, before a column beside it gives way. Beside it, the table keeps the other columns at their minimum widths in this order:

1. The column the rows are sorted by.
2. The columns with the highest priority, set with ``TableColumnContent/compactPriority(_:)``.
3. The columns further left.

The kept columns stay in their order. A first column wider than its room is cut to it before any other column gives way. With no room for even one column beside it, the first column stays alone, across the table's whole width. The first column is the first the customisation shows.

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

In a 60-column terminal this table keeps Name, Kind, and Size. Sorted by Modified, it keeps Name, Size, and Modified.

You sort by what you see: <kbd>Ctrl</kbd>+<kbd>S</kbd> and the column keys choose among the columns kept. Copy and Copy As still copy every column the table shows, including those that gave way, so a narrow terminal loses none of the data.

> Note: **Differs from SwiftUI** — On iPhone, a SwiftUI table shows its first column alone and no header. A terminal is often wider than a phone, so TUI keeps its header and as many columns as fit (see <doc:DifferencesFromSwiftUI>).

To say more in a column the table keeps, read the size class and put more in that column, as SwiftUI's documentation suggests:

```swift
@Environment(\.horizontalSizeClass) private var horizontalSizeClass

TableColumn("Name") { person in
    Text(horizontalSizeClass == .compact ? person.fullName : person.givenName)
}
```

In the column on top of a collapsed ``NavigationSplitView``, choosing a row selects it and shows the next column, as a `List`'s does.

## Rows and Row Appearance

A table built from a collection has a row per element. A table can instead take its rows from a row builder, as in SwiftUI — fixed rows, rows from a collection, an `if`, a `Group`:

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

### Rows That Cannot Be Selected

`.selectionDisabled(_:)` on a ``TableRow`` — or on a `ForEach` of rows, or any other row content — keeps it out of the selection: a click or Space on it does nothing, Up and Down step over it, and it draws faint, as a `List` row under the same modifier does.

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

### Striped Rows and Per-Row Backgrounds

A table tints every other row by default, as a macOS table does — the second, the fourth, and so on, the first left plain — counting from each section's first row however far the content has scrolled. `.alternatingRowBackgrounds(.disabled)` leaves a table plain; a focused or selected row keeps its own highlight.

`.listRowBackground(_:)` with a colour, on a cell's view, fills that cell's whole row: the selection mark's column, every cell, and the gaps between them. It is drawn over the stripe, and a selected or focused row still shows its own highlight. A table can tint its rows by what they hold:

```swift
Table(processes, selection: $selection) {
    TableColumn("Name") { process in
        Text(process.name)
            .listRowBackground(process.isBusy ? Color.red : nil)
    }
    TableColumn("CPU", value: \.cpuText)
}
```

Where several cells of one row give a colour, the first column's wins. A SwiftUI table on macOS ignores the modifier; TUI's draws the colour.

## Sorting

Pass a `sortOrder:` binding of `[KeyPathComparator<RowValue>]` (or any `SortComparator` array) to make columns sortable by clicking their headers or from the keyboard. When a user sorts by a column, its comparator is promoted to the front of `sortOrder` while the comparator it displaced stays behind it as a tie-breaker; sort your data array whenever `sortOrder` changes (for example in `.onChange(of: sortOrder)`).

### Sorting from the Keyboard

A ``Table`` with a `sortOrder` binding sorts from the keyboard as well as from a header click: <kbd>Ctrl</kbd>+<kbd>S</kbd> sorts by the next sortable column, wrapping round to the first, <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>S</kbd> by the previous one, and <kbd>Ctrl</kbd>+<kbd>D</kbd> reverses the current direction. All run the same rule a click runs — the same `KeyPathComparator` promotion, with the sort it displaced kept behind it as the tie-break — so the two routes cannot drift apart.

A column of strings given no comparator, such as `TableColumn("Name", value: \.name)`, sorts as Finder lists names, case aside and `item2` before `item10`, on every platform, as SwiftUI's `.localizedStandard` does on macOS. One given a comparator sorts with it. A sort order your app writes itself, such as the first one it seeds the binding with, is Foundation's: off Apple platforms `KeyPathComparator(\.name)` orders strings by their characters' codes, and the header's order takes over once someone sorts by that column.

Reversing is a Control letter of its own rather than a chord with Shift on it. <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>S</kbd> reaches an app only where the terminal tells it from <kbd>Ctrl</kbd>+<kbd>S</kbd>, as one speaking the kitty keyboard protocol does: elsewhere they are the same byte, and it sorts by the next column. All three are rebindable: see ``RowAction/sortNextColumn``, ``RowAction/sortPreviousColumn``, and ``RowAction/reverseSortOrder``.

## Customising Columns

`.defaultVisibility(.hidden)` hides a column by default. Bind the table to a ``TableColumnCustomization`` and give its columns identifiers with `.customizationID(_:)` — persisted, if you like, in `@SceneStorage` — so the customisation records visibility, order, and widths:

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

The customisation records only what has been changed: a column it says nothing about follows its default visibility.

A ``Table`` bound to a ``TableColumnCustomization`` lets its user hide, move, and resize the columns that have a `customizationID`, as a macOS table does:

- **Pointer:** a right-click (or <kbd>Ctrl</kbd>-click) on the header opens a menu that hides the column clicked and shows or hides any other; dragging a title moves its column; dragging the gap after a title resizes it within its declared bounds, and the width is kept in the customisation.
- **Keyboard:** <kbd>Ctrl</kbd>+<kbd>K</kbd> picks a column — `←` / `→` pick another, `<` / `>` move it, `-` / `+` resize it, Return opens the menu on it, and Escape lets it go.

``TableColumnContent/disabledCustomizationBehavior(_:)`` takes away what it names (`.visibility`, `.reorder`, `.resize`); ``RowAction/customizeColumns`` rebinds the chord.

### Adding to the Column Menu

``View/tableColumnMenu(forSelectionType:replacesColumnList:menu:)`` puts items of your own in a table's menus, for the column that was clicked: how to show its values, say, or a chart of them to copy.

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

The closure gets the rows the menu acts on, and the `customizationID` of the column it was opened in. It fills in two menus:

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

  With dozens of columns that list is longer than the window. Pass `replacesColumnList: true` and your items stand in for it, so you can offer the columns in submenus or a sheet instead.

- **A row's menu**, with the rows `contextMenu(forSelectionType:menu:primaryAction:)` would give. Your items follow that menu's.

A table with no `columnCustomization` and no row menu opens a menu of your items alone. Give its columns a `customizationID` all the same: it is how you tell them apart. Where you build nothing, nothing shows: no divider, and no empty menu.

The column is `nil` for one with no identifier, in the table's margins, and in the space below its rows. It is `nil` for `⇧F10` on a row too, which is on no column, unless one is picked with `⌃K`.

## Hierarchical Tables

Give a table a key path to each row's children and it draws a tree in its first column — each level indented a step, a triangle on every row whose children are not `nil`:

```swift
Table(files, children: \.children) {
    TableColumn("Name", value: \.name)
    TableColumn("Size", value: \.size)
}
```

Every branch starts closed. A click on a triangle opens or closes it; with the keyboard, Right opens the focused row and Left closes it, or — on a row with nothing to close — moves to the row it sits under. Held with `⌥`, either key carries that through every branch beneath the row.

A `rows:` closure builds a tree too: an ``OutlineGroup`` of rows, or a ``DisclosureTableRow`` whose expansion an `isExpanded:` binding can own:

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

### A Tree That Starts Open

`Table(_:children:)` and ``OutlineGroup`` start with every branch closed, as SwiftUI's do. SwiftUI's take no expansion of their own; TUI's `Table(_:children:)` takes one as an extra, defaulted argument, `expansion:`, a binding to the set of open branches' identifiers (a table-row ``OutlineGroup`` inside `rows:` does not — use `Table(_:children:expansion:)` or ``DisclosureTableRow`` with `isExpanded:`). Handed one, the table opens exactly the identifiers in the set, and Right, Left, `⌥Right`, `⌥Left`, and a click on a triangle write it, so the app can open a root at launch, or a match's ancestors when Find lands on it:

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

This is the windowed way to a tree that starts open. The table keeps its outline between frames while the rows and the set are the same, and builds only the rows it draws, however many are open. A change to the set puts in or takes out only the rows beneath the branches that opened or closed. If your `children` key path is computed, backed by classes, or handed a fresh array each pass, attach ``View/outlineDataVersion(_:)`` with a version token that changes when the tree changes so the table still reuses its outline. It is TUI's alone: a SwiftUI port drops the argument and writes its rows as below.

The other way, SwiftUI's, is to write the rows yourself: a ``TableRowContent`` of your own that names itself for each branch's children, each branch a ``DisclosureTableRow`` bound to an expansion you keep. Its rows are built again every frame, every open branch's, so it suits a tree of hundreds of rows rather than one of thousands. Here the app keeps the branches the user has closed, so every other one is open:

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

Right, Left, and a click on a triangle write the binding, so the set is always what the user sees, ready to save.

## Table Styles and Modifiers

### Table Styles

A table draws inside a rounded border unless `.tableStyle(_:)` says otherwise (see ``TableStyle``):

```swift
Table(people) {
    TableColumn("Name", value: \.name)
}
.tableStyle(.inset)
```

| Style | Appearance |
|-------|------------|
| `.automatic` / `.bordered` | The default — a rounded border around the header and rows |
| `.inset` | No border: the header and rows sit a cell in from the table's edges, giving the border's two lines back to the rows |
| `.surface` | TUI's own prototype: `.inset`'s layout on the lifted surface a `TabView`'s body is drawn on, the header a step stronger (whether this becomes the default and its final name remain open) |

Every style stripes; `.alternatingRowBackgrounds(.disabled)` turns the stripes off under any of them.

### Hiding the Column Headers

`.tableColumnHeaders(.hidden)` takes the header line away and gives it to the rows. A sortable table still sorts from the keyboard.

### Table Modifiers

| Modifier | Description |
|----------|-------------|
| ``View/tableEmptyPlaceholder(_:)-(LocalizedStringKey)`` | Text shown when a table has no rows |
| ``View/tableColumnSpacing(_:)`` | Cells between columns (default 2) |
| ``View/tableRowHeights(_:)`` | Whether rows keep to one line or grow to their tallest cell (``TableRowHeights``) |
| ``View/tableColumnMenu(forSelectionType:replacesColumnList:menu:)`` | Items of your own in a title's menu and a row's, for the column clicked (see <doc:TableGuide#Adding-to-the-Column-Menu>) |
| ``View/tableCopyCommands(_:)`` | Copy and Copy As for the rows, as text (see <doc:CollectionViews#Copying-Rows>) |

The placeholder and column spacing are view modifiers, like `.tableStyle(_:)`: they can come anywhere in a chain, and set on a container they reach every table inside it, the nearest one winning.

## Shared Behaviour

`Table` shares its core interaction and scrolling mechanics with `List`. See <doc:CollectionViews> for each of these topics:

- **Row identity and selection bindings (`ID?`, `Set<ID>`, `.selectionDisabled(_:)`):** <doc:CollectionViews#Row-Identity-and-Selection>
- **Keyboard navigation, type-to-select, and `.selectionFollowsCursor()`:** <doc:CollectionViews#Keyboard-Navigation> and <doc:CollectionViews#Selection-That-Follows-the-Cursor>
- **Focus vs selection highlighting:** <doc:CollectionViews#How-Rows-Show-Focus-and-Selection>
- **Row actions (swipe actions, delete, context menus, refresh):** <doc:CollectionViews#Row-Actions>
- **Keyboard reordering (`.rowShortcuts(_:)`, `.rowReorderFeedback(_:)`):** <doc:CollectionViews#Reordering-from-the-Keyboard>
- **Copying rows (``View/tableCopyCommands(_:)``):** <doc:CollectionViews#Copying-Rows>
- **Scroll indicators, scroll granularity, and sizing inside a ``ScrollView``:** <doc:CollectionViews#Scroll-Indicators>, <doc:CollectionViews#Scrolling-by-Line-by-Row-or-by-Page>, and <doc:CollectionViews#Inside-a-ScrollView>
- **Environment propagation and row hover:** <doc:CollectionViews#Environment-Propagation>

## See Also

- <doc:CollectionViews>
- <doc:ListGuide>
- ``Table``
- ``TableColumn``
- ``TableRow``
- ``TableColumnCustomization``
- ``TableStyle``
- ``TableRowHeights``
- ``ColumnWidth``
- ``TruncationMode``
- <doc:DifferencesFromSwiftUI>
- <doc:ControlStyles>
- <doc:FocusSystem>
- <doc:DragAndDrop>
