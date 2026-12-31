# Navigation

Move between screens with a push/pop stack, or side by side with columns.

## Overview

TUI has two navigation containers, and they answer different questions.
``NavigationStack`` is for **going somewhere and coming back** — a list of
recipes, then one recipe, then one ingredient — with a back bar at the top and
the whole terminal given over to whatever is on top. ``NavigationSplitView`` is
for **seeing the choice and the consequence at once** — a sidebar beside its
detail, which is what a wide terminal has room for and a phone does not.

Both are SwiftUI's, spelled the same way.

## A stack of screens

The shortest thing that works: a stack, links that push values, and a
`navigationDestination` saying what each kind of value looks like.

```swift
struct RecipeBrowser: View {
    var body: some View {
        NavigationStack {
            List(recipes) { recipe in
                NavigationLink(recipe.name, value: recipe)
            }
            .navigationTitle("Recipes")
            .navigationDestination(for: Recipe.self) { recipe in
                RecipeView(recipe: recipe)
                    .navigationTitle(recipe.name)
            }
        }
    }
}
```

A ``NavigationLink`` is a `Button` underneath, so it is a Tab stop, Return and
Space activate it, a click works, and `.buttonStyle(_:)` restyles it. A link
whose value is `nil` is disabled. As a row of a `List` it is the row: drawn as
its label, with no Tab stop of its own, and Return, Space or a click on the row
follows the link. A link the row cannot follow, one with a `nil` value or no
stack around it, keeps its disabled button. A row of two links or more, with a
selection or without one, keeps them all as buttons, each a Tab stop with its
own click; Return on the row follows the first. In an outline
(`List(_:children:)`, an `OutlineGroup` in a list) a leaf row is such a row; a
branch row keeps its link as a button, a Tab stop with its own click, as its
Return opens and closes the branch.

When the screen is one specific thing with no data to route on, hand the link
the view instead:

```swift
NavigationLink("Settings") { SettingsView() }
```

### Going back

Four ways, all of which end up in the same place:

- the **‹ Back** button in the bar — focusable, clickable;
- <kbd>Esc</kbd>, which the bar claims for the status line while a screen is
  pushed, *after* the focused control has had its chance at the key (a list
  clearing its selection still wins) — in a stack inside a sheet too, where Esc
  goes back before it closes the sheet. A cancel button on the screen
  (`.keyboardShortcut(.cancelAction)`), or any shortcut of yours on Esc, comes
  first: Esc presses it, and the status bar offers no going back;
- `@Environment(\.dismiss)` from anywhere inside the screen, which pops rather
  than quitting while it is inside a stack;
- removing from the path yourself, if you bound one.

``View/navigationBarBackButtonHidden(_:)`` takes away the first of those —
and, on a wide terminal, the crumb trail with it, since every crumb pops too.
<kbd>Esc</kbd> and `dismiss()` keep working: SwiftUI hides the button without
disabling the swipe-back gesture, and Esc is this framework's counterpart to
that gesture rather than to the button. A screen that must not be left at all
wants this *and* something that consumes Esc.

```swift
.navigationDestination(for: Step.self) { step in
    Wizard(step)
        .navigationBarBackButtonHidden(step.isCommitting)
}
```

### Holding the path yourself

Bind a path when something other than a link needs to change it — a deep link,
or a "back to the top" button several screens down.

```swift
@State private var path = NavigationPath()

NavigationStack(path: $path) { … }

// Return to the root from any depth:
path.removeLast(path.count)
```

``NavigationPath`` is type-erased, so different screens can push different
types. When every screen is driven by the same type, bind a plain array
instead — `NavigationStack(path: $recipes)` — and the path is just your data.

Either kind of path holds only your values. A screen pushed some other way —
by a view-destination `NavigationLink`, or by
`navigationDestination(isPresented:)` or `(item:)` — is not in it, as in
SwiftUI: a `NavigationPath`'s `count` leaves it out and its `codable` stays
available. The stack keeps such a screen over the values it was pushed on, and
drops it when your code takes one of those values off the path. A value your
code appends while it is on top takes its place, as in SwiftUI, and a
`navigationDestination(isPresented:)` flag is set back to `false`; a value its
screen pushes with `NavigationLink(value:)` goes over it. A
`navigationDestination(isPresented:)` or `(item:)` puts its screen over the
screen it is written on, as in SwiftUI: one on the root, presented while values
are pushed, takes them off the path first, and Back returns to the root.

## What the terminal changes

- **The bar is exactly two rows** — the title row and the rule under it —
  whatever the title says. Chrome whose height depended on its content could not
  be laid out in one pass, so a title too long for the space is truncated rather
  than wrapped.
- **A covered screen's body still runs.** The root's while a screen is pushed,
  and every pushed screen's under the one on top, whenever something it reads
  changes: off-screen, and isolated from
  focus and key events exactly as a modal's backdrop is. That is what keeps a
  covered screen's `@State` — a scroll position, a selection, a half-filled
  form — alive to come back to, and what keeps current the screens it
  declares: its `navigationDestination` closures, and the views its links
  push, are built from the values it holds now rather than frozen at the frame
  that pushed, so the screen on top follows them, as in SwiftUI. Its lazy
  containers — `List`, `Table`, the lazy stacks and grids — draw none of their
  rows meanwhile, and keep the rows' state, their scroll positions, selection
  and focus for the pop, whose first frame draws the rows with what changed
  while they were covered; a row's `onChange`, `onAppear` and `.task` wait for
  it. SwiftUI's covered `List` and `Table` wait too; its lazy stacks and grids
  do not, and evaluate their changed rows while covered. An eager `VStack`'s
  rows still run, as SwiftUI's do.
- **A screen covered by another keeps its state,** so popping back to it finds
  its `@State` as it was left, as
  SwiftUI's does. Each depth is a place of its own: a screen pushed over another
  of the same type starts afresh, and a popped screen is forgotten. A screen is
  its place and not its value, as in SwiftUI: replacing the value at a place in
  one action (`path[0] = next`) keeps the screen and its state, its `.task`
  running and no `onAppear`, and the screen draws the new value. Give such a
  screen `.task(id:)`, or an `.id(_:)` of the value, to start it over.
- **A destination modifier has to have rendered** for its type to be known. In
  practice this is automatic, because the root renders before the screens over
  it; declaring
  destinations on the root (as above, and as SwiftUI's own documentation
  recommends) keeps every type reachable. One written inside a lazy
  container's row, which Apple's documentation warns against, is not found
  while its screen is covered, since the row is not drawn. A value with no destination shows a
  blank screen that still has its back button, rather than being silently
  dropped.
- **A value finds the destination for the type it was pushed as**, as in
  SwiftUI, not its own: a `Circle` subclass of a `Shape` class, pushed as a
  `Shape` (`path.append(circle as Shape)`, a `[Shape]` path,
  `NavigationLink(value: circle as Shape)`), shows
  `navigationDestination(for: Shape.self)`.
- **Of two destinations for one type, the one declared closest to the root is
  used**, as in SwiftUI (which warns about it): declared on the root and again
  on a pushed screen, the root's shows. A destination declared on a pushed
  screen goes with it when it is popped.
- **To save a `NavigationPath`, use its ``NavigationPath/codable`` property**,
  which is `nil` if any value in the path isn't `Codable` or fails to encode, and rebuild it with
  `NavigationPath(_:)`. It records each value's type by name, so a saved path
  can stop decoding when that type is renamed or moved; see <doc:ChoosingProducts>.
  Saving your own array of values, and rebuilding the path from that, avoids this.

## Columns instead

``NavigationSplitView`` puts two or three columns side by side, each its own
focus section, so <kbd>Tab</kbd> moves between them and the arrows move within
one. Column widths follow the ``NavigationSplitViewStyle``, and the dividers
between them can be dragged — or reached with <kbd>Tab</kbd> and resized with
the arrow keys.

The leftmost divider's middle grip dot is a ◀. Clicking it without dragging,
or pressing <kbd>Return</kbd> or <kbd>Space</kbd> on the focused divider, hides
the column to its left. While a leading column is hidden, a one-cell edge column
appears at the split's left with ▶, which brings the nearest hidden column back
the same ways; it comes first in the <kbd>Tab</kbd> order. Both write the new
visibility through `columnVisibility`, or keep it in the split when there is no
binding: a two-column split goes between `.all` and `.detailOnly`, a
three-column one steps between `.all`, `.doubleColumn` and `.detailOnly`. After
either, the keyboard is on the handle that undoes it, so <kbd>Return</kbd>,
<kbd>Return</kbd> goes there and back. A split made fixed with
``View/navigationSplitViewResizable(_:)`` keeps the ◀ without the grip dots,
and <kbd>Left</kbd> and <kbd>Right</kbd> on it move to the columns either side.
``View/toolbar(removing:)`` with `.sidebarToggle` takes both handles away, on the
split, above it or inside one of its columns. Where the page has a top bar,
the window's first split view gets a button for its sidebar at the bar's
leading edge — ◀ while the sidebar shows, ▶ while it is hidden — as SwiftUI's
macOS toolbar does. A three-column split gets a second button beside it, for
its content column (``ToolbarDefaultItemKind/contentColumnToggle``, a TUI
addition): the two are coupled so that no press leaves the sidebar showing with
no content column after it — the content button closes the sidebar with the
content column and opens the content column alone, and the sidebar button opens
both. `.toolbar(removing: .contentColumnToggle)` takes that button away and
leaves the sidebar's. A `DefaultToolbarItem(kind: .sidebarToggle)` places one
where you want it: it toggles the split whose column it is declared in, so each
split view can have its own, or the window's first split view when it is
declared round one, which then has no button of the top bar's own. While a
button is drawn, the split leaves out its edge column. Give the item a label —
`DefaultToolbarItem(kind: .sidebarToggle, placement: .navigation) { Text("Folders") }`,
a TUI addition — to name the panel: the button draws it after its arrow, and
the key hints of the button and of the split's own handles say "hide Folders". SwiftUI's sidebar chords, ⌃⌘S and
⌥⌘S, toggle the sidebar through ``EnvironmentValues/commandKey`` (<kbd>⌃S</kbd>
and <kbd>⌥⌃S</kbd> by default) wherever the focus is; see <doc:KeyboardShortcuts>.
The edge column needs the split to be at
least one cell wider than its visible columns; narrower than that it is left
out, so it never pushes the columns' content out of the split.

```text
Expanded (.all):
╭─ Folders ─╮ ╭─ Notes ───╮ ╭─ Preview ─────────╮
│ ▸ Inbox   │◦│ Meeting   │◦│ Q4 Roadmap        │
│   Drafts  │◀│ Roadmap   │◦│                   │
│   Archive │◦│ Ideas     │◦│ Ships in March…   │
╰───────────╯ ╰───────────╯ ╰───────────────────╯

Sidebar hidden (.doubleColumn):
 ╭─ Notes ───╮ ╭─ Preview ──────────────────────╮
 │ Meeting   │◦│ Q4 Roadmap                     │
▶│ Roadmap   │◀│                                │
 │ Ideas     │◦│ Ships in March…                │
 ╰───────────╯ ╰────────────────────────────────╯
```

```swift
NavigationSplitView {
    List(categories, selection: $categoryID) { … }
} detail: {
    DetailView(id: categoryID)
}
```

A sidebar's rows are often ``NavigationLink``s to values of the selection's type.
The link's value is then the row's value for the selection, whatever the element's
`id` is, and the link draws as just its label, with no Tab stop of its own, as with
a `.tag(_:)`:

```swift
NavigationSplitView {
    List(categories, selection: $category) { category in
        NavigationLink(category.name, value: category)
    }
} detail: {
    DetailView(category: category)
}
```

The arrows move the list's cursor and <kbd>Return</kbd>, <kbd>Space</kbd> or a click
selects, as in any `List`. In a ``NavigationStack`` the same row also follows its link
when it is selected, as SwiftUI's does; a row the list cannot select, where neither
the link's value nor the element's `id` is of the selection's type, keeps its button.
A link in a sidebar with no selection is disabled: a sidebar has no stack to push onto.

### In a compact size class

Where `\.horizontalSizeClass` is `.compact` — in a terminal narrower than 80
columns, or where an app writes it — the split collapses into a stack, as
SwiftUI's does on iPhone.
The sidebar starts on top, alone and at the full width. Choosing a row in a
`List` or `Table` with a selection — <kbd>Return</kbd>, <kbd>Space</kbd> or a click —
selects it and shows the next column, under the bar a pushed screen has: the
trail of the columns' `navigationTitle`s, or **‹ Back**. <kbd>Esc</kbd> and
`@Environment(\.dismiss)` go back a column, to the row you chose, still
chosen. Pass a ``NavigationSplitViewColumn`` binding, as
`NavigationSplitView(preferredCompactColumn:sidebar:detail:)`, to read or set
which column is on top. While the split is collapsed its visibility, handles,
widths and sidebar chords are set aside; the columns behind the one on top keep
their state, and one ahead of it is not drawn until it comes to the top, but
keeps its state too, as a tab view's hidden tab does, for when the split
expands again.

## More

- `.navigationSubtitle(_:)` adds a second line under a screen's title.
- ``View/inspector(isPresented:content:)`` puts a column of detail at the trailing edge, with a divider that can be
  dragged or moved from the keyboard; ``View/inspectorColumnWidth(min:ideal:max:)`` sizes it, and
  `InspectorCommands` adds View ▸ Show Inspector. TUI's ``View/inspectorPlacement(_:)`` puts it at the leading
  edge instead, or in a band across the top or the bottom. Taking the divider well past the inspector's minimum puts
  the inspector away, through `isPresented`.
- ``HSplitView`` and ``VSplitView`` lay out panes with a divider between each pair, which the reader drags or moves
  from the keyboard. Beside a pane that draws a box — a `Panel`, a `Card`, a `.border()`, a `GroupBox`, a bordered
  `List` or `Table` — the box's edge is the divider, and costs no column of its own. Above an inset or surface
  `Table`, the table's header row is the divider: drag it up or down to move the divider, while a click on a title
  still sorts by its column. The box or the table can sit inside views of your own, so long as it reaches the divider
  and nothing else in the pane is drawn along that side: a padding between them, a line of text above a table, or a
  box too big for its pane, cut off on that side, keeps the divider a rule of its own. Where the reader moves a split
  view's divider, or an inspector's, the next launch of the app puts it back, from the window's scene storage. TUI's
  ``View/splitViewRestoresSizes(_:)`` with `false` turns that off, for one split or for every split in a view.
  A divider stops at a pane's minimum unless the pane has TUI's ``View/splitViewPaneCollapsed(_:)``, which lets it
  collapse, to an arrow at the edge that brings it back.
- ``View/navigationTransition(_:)`` with `.zoom(sourceID:in:)`, and
  ``View/matchedTransitionSource(id:in:)`` on the view it starts from, makes a pushed screen grow out of that view.

## Topics

### Stack navigation

- ``NavigationStack``
- ``NavigationLink``
- ``NavigationPath``

### Column navigation

- ``NavigationSplitView``
- ``NavigationSplitViewStyle``
- ``NavigationSplitViewVisibility``
- ``NavigationSplitViewColumn``
