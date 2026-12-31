# Differences from SwiftUI

The places where SwiftUI code compiles under TUI and does something else, on purpose.

## Overview

A terminal is a grid of character cells in one font, driven mostly from the keyboard. That's a charming place to draw, and a strict one, so now and then TUI does something other than what SwiftUI would do with the same code. Each difference on this page was chosen, for a reason it gives, and each says what to change if you're bringing code over from SwiftUI.

What isn't here:

- **APIs TUI doesn't have.** They don't compile, so you can't miss them, and the compiler usually names what to use instead. <doc:ComingFromSwiftUI> lists the common ones. The one to watch is `ObservableObject`: on macOS it compiles, because Foundation brings it in, but TUI doesn't watch it, so a `@Published` change redraws nothing. Use `@Observable`.
- **The grid itself.** Everything moves, scrolls and clips in whole cells, a stroked circle is made of character cells, and a material frosts cell by cell. That's true of every view, and nothing in your code changes because of it.
- **Small print.** Finer differences, such as how a long press is timed, are left out: they rarely change what an app does.

<doc:ComingFromSwiftUI> is the friendlier tour. This page is the list to check when something you ported behaves unexpectedly.

## Sizes and Layout

### Sizes are whole cells

- **In SwiftUI:** `.padding(20)`, `VStack(spacing: 8)` and `.frame(width: 300)` are points, as `CGFloat`. Geometry comes as `CGPoint`, `CGSize` and `CGRect`.
- **In TUI:** the same calls take whole cells, as `Int`. A column is about 8 points wide and a row about 16 tall, so `.padding(20)` is twenty columns either side. Geometry comes as ``CellPoint``, ``CellSize`` and ``CellRect``. Default spacing is tight: no blank row between the views of a `VStack`, one column in an `HStack`, and `.padding()` is one cell.
- **Why:** a terminal can only draw whole cells, so a size in points would leave a rounding decision at every call.
- **When porting:** divide horizontal sizes by about 8 and vertical ones by about 16. A fractional expression, such as `width / 2.5`, won't compile until you make it whole.

### A fixed frame puts its content at the top left

- **In SwiftUI:** `.frame(width: 20)` centres its content, and so do `VStackLayout`, `HStackLayout` and `ZStackLayout`.
- **In TUI:** a fixed frame aligns its content to the top left, and the three layouts default to leading, top and top left. A flexible frame, such as `.frame(maxWidth: .infinity)`, still centres, and so do `VStack`, `HStack` and `ZStack`.
- **Why:** a fixed width in a terminal is nearly always a column of text, such as a label gutter or a table cell, which should line up on the left.
- **When porting:** where you wanted the centre, say so: `.frame(width: 20, alignment: .center)`, or `VStackLayout(alignment: .center)`.

### The size classes follow the terminal

- **In SwiftUI:** on the Mac, ``EnvironmentValues/horizontalSizeClass`` and ``EnvironmentValues/verticalSizeClass`` are always `.regular`. On the iPhone they're `.compact` across, and `.compact` in height when it's on its side.
- **In TUI:** the horizontal class is `.compact` in a terminal narrower than 80 columns, and the vertical class in one shorter than 24 rows; otherwise both are `.regular`. They change as the terminal is resized. TUI's own views adapt as they do on the iPhone: a split view collapses into a stack, a popover becomes a sheet, and a tab view's bar becomes a strip. A table is the exception: where the iPhone's shows its first column alone and no header, TUI's keeps its header and as many columns as fit, the sort column first (see ``TableColumnContent/compactPriority(_:)``).
- **Why:** a small terminal, such as a split pane, has no more room than a phone, and an app written for the iPhone first already has a layout for that. 80 × 24 is the size a terminal opens at.
- **When porting:** nothing, if your app adapts to a compact class already. To keep the full layout however small the terminal, set the class yourself, as `.environment(\.horizontalSizeClass, .regular)` on the view or its scene: what you set wins.

### Layout is always left to right

- **In SwiftUI:** you can set ``EnvironmentValues/layoutDirection`` to `.rightToLeft`, and the layout mirrors.
- **In TUI:** it's always `.leftToRight`, and setting it doesn't compile.
- **Why:** TUI doesn't lay out right to left yet, and accepting the setting only to ignore it would be worse than refusing it.
- **When porting:** remove the setting.

### A grouped form sizes its width to fit

- **In SwiftUI:** on a Mac, a `Form` with `.formStyle(.grouped)` stretches every section box across the full offered width.
- **In TUI:** `.formStyle(.grouped)` sizes the form's width to fit its widest section or row by default (including placing any vertical scrollbar beside the hugged boxes), so leading labels stay close to trailing values and controls on wide terminals.
- **Why:** spreading a short two-column row across an 80- or 140-column terminal separates the label from what belongs to it.
- **When porting:** pass `.formStyle(.grouped(fillsWidth: true))` where you want SwiftUI's full-width grouped boxes.

### An alignment guide can't carry a view out of its stack

- **In SwiftUI:** an `alignmentGuide` large enough moves a view past the edge of the stack it's in, over whatever is beside the stack.
- **In TUI:** the view stops at the stack's edge.
- **Why:** a stack draws inside its own cells, and a view drawn over its neighbour's would erase them.
- **When porting:** to lay one view over another, say so with `.overlay`, a `ZStack` or `.offset`.

### An unframed table or list in a scroll view takes the height of its rows

- **In SwiftUI:** a `Table` or `List` with no frame inside a vertical `ScrollView` is 0 points tall, so nothing shows.
- **In TUI:** it is as tall as its rows, and scrolls with the rest of the content.
- **Why:** a list that draws nothing is a mistake nobody means to make.
- **When porting:** nothing to change. To share the code with SwiftUI, give each table or list a `.frame(height:)`, which works the same in both.

## How Long State Lasts

### Rows that scroll away keep their state

- **In SwiftUI:** a `LazyVStack` lets go of a row a little while after it scrolls out of sight, and the row's `@State` goes with it.
- **In TUI:** a row in a lazy stack, a `List` or a `Table` keeps its `@State` for as long as its container lists it, wherever it has scrolled. A collapsed `DisclosureGroup` keeps its content's state too. `onAppear` and `task` still run when a row comes back into view.
- **Why:** TUI keeps no view objects between frames, so there's nothing to let go of. Keeping a half-typed field as the person left it is kinder than starting it again.
- **When porting:** don't rely on a reset of `@State` to notice that a row came back. Use `onAppear`, or keep the value in your model.

### An `item:` presentation keeps each item's state while it's up

- **In SwiftUI:** a sheet presented with `.sheet(item:)` keeps one state for its content, whichever item it's showing.
- **In TUI:** each item gets its own: switching the sheet to another item and back finds the first one's fields, scroll position and focus as they were left. Dismissing the sheet forgets them all.
- **Why:** an editor shown for the selected row is about that row. Sharing one state carried a half-typed draft from one row's editor into the next.
- **When porting:** for one state shared by every item, keep it in the view that presents the sheet, and pass it in.

### A lazy stack under a pushed screen waits for the pop

- **In SwiftUI:** a screen pushed on a `NavigationStack` replaces the root on screen, but a lazy stack or grid in the root goes on working: a row whose inputs change is evaluated again, and its `onChange` runs.
- **In TUI:** a `LazyVStack`, `LazyHStack`, `LazyVGrid` or `LazyHGrid` in the root draws none of its rows while a screen is pushed over it. The rows keep their state, the scroll position and the focus, and a row's `onAppear`, `onChange` and `.task` wait for the pop.
- **Why:** the rows can't be seen, and building them on every frame would cost as much as showing them.
- **When porting:** work that must go on while another screen is up belongs on the root itself or in your model, not on a row.

### Split views remember their sizes from one launch to the next

- **In SwiftUI:** an `HSplitView`, a `VSplitView` or an inspector keeps the sizes the person gives it only while the app runs. The next launch starts afresh.
- **In TUI:** where the person moves the divider, the sizes are kept in the window's scene storage, beside your `@SceneStorage` values, and the next launch puts them back, scaled to the terminal's size then. A split nobody has resized starts afresh each time.
- **Why:** a terminal app is launched far more often than a Mac window is reopened, and many Mac apps keep their splits the same way.
- **When porting:** nothing to change. For SwiftUI's behaviour, write ``View/splitViewRestoresSizes(_:)`` with `false` on a split view, or on a view that holds several.

## Keyboard and Focus

### ⌘ shortcuts answer to Control

- **In SwiftUI:** `.keyboardShortcut("s")` is ⌘S.
- **In TUI:** it's Control-S, on every terminal. ``View/commandKey(_:)`` picks Option, the key alone or no key in place of Control, and ``View/keyboardShortcutsMatchCommand(_:)`` makes shortcuts answer to a real ⌘ as well, where the terminal passes it on.
- **Why:** most terminals don't tell an app about ⌘ at all, and they keep ⌘C, ⌘V and ⌘Q for themselves. A stand-in works everywhere.
- **When porting:** nothing to change in your code, but check that your shortcuts don't clash with the Control keys people use in a terminal. Control-C copies, and Control-Q quits.

### Shift means a capital letter

- **In SwiftUI:** on a Mac, typing `!` reports Shift.
- **In TUI:** a key that types a character has Shift only when the character is an uppercase letter. `A` has it, `!` and `+` don't.
- **Why:** most terminals send only the character, so it's the one rule every terminal can keep.
- **When porting:** match punctuation by its character alone, with no `.shift`.

### The first control takes the focus

- **In SwiftUI:** a screen need have no focused control. `.defaultFocus` says which one to prefer.
- **In TUI:** a screen or a newly presented sheet gives the focus to its first control, so a key always has somewhere to go. `.defaultFocus` or a `@FocusState` you set takes over from that choice.
- **Why:** an app driven from the keyboard needs somewhere to start.
- **When porting:** if the first control is the wrong place, say which is right with `.defaultFocus`.

### A focusable view shows its focus behind it

- **In SwiftUI:** on macOS, a view made focusable with `.focusable()` gets a focus ring drawn round it.
- **In TUI:** the focus shows as a tint behind the view's cells, breathing with every other focus on screen. A cell the view paints itself keeps its colour, so a view that fills every cell shows no tint.
- **Why:** a ring needs a cell on every side of the view, which a terminal layout doesn't have to spare.
- **When porting:** nothing to change, unless the view fills its own background. Then give it a look of its own, as <doc:FocusSystem> shows.

### `.focusable(false)` reaches everything inside

- **In SwiftUI:** `.focusable(false)` on a `VStack` speaks for the stack alone, and the buttons inside can still take the focus.
- **In TUI:** it reaches every control inside, and a `.focusable(true)` further in doesn't undo it. A click still works.
- **Why:** a modifier in TUI wraps the whole subtree, and an inner control that reopened it could take the focus with nothing drawn to show it.
- **When porting:** put `.focusable(false)` on the views it means, not on their container.

### Tab finishes one of a layout's views before the next

- **In SwiftUI:** Tab goes along the rows of the screen, control by control, so with two columns of buttons side by side it zigzags between them.
- **In TUI:** it goes through a ``Layout``'s views along the rows too, but visits every control in one view before moving to the next. Two columns are gone down one at a time, as they are in an `HStack`.
- **Why:** a view with several controls is usually a pane or a column, and people expect to finish it before they leave it.
- **When porting:** nothing to change. A `.focusSection()` on each column, which asks SwiftUI for the same thing, does no harm.

### A link inside `Text` is a control

- **In SwiftUI:** a link in a `Text`, or a `Link`, is drawn in the accent colour, and a link in a `Text` takes no place in the Tab order.
- **In TUI:** links are underlined, and a link in a `Text` is a control like a `Link`: Tab stops on it, and Return opens it.
- **Why:** a terminal shows no pointing-hand cursor, so the underline is what says "link". And a link only the mouse could open would leave keyboard users out.
- **When porting:** nothing to change. ``View/linkUnderline(_:)`` with `false` removes the underline.

## Lists and Tables

### The keyboard moves a cursor, apart from the selection

- **In SwiftUI:** on a Mac, the arrow keys move the selection itself.
- **In TUI:** the arrow keys move a cursor, and Space or Return selects the row under it. So code that reacts to a change of selection doesn't run while the person arrows through the rows.
- **Why:** a cursor that doesn't select is how the keyboard builds a selection of several rows, one Space at a time.
- **When porting:** where moving should select, as in a sidebar, add ``View/selectionFollowsCursor(_:)``.

### A click on the selected row clears it

- **In SwiftUI:** on a Mac, a click selects and never deselects. ⌘-click clears.
- **In TUI:** with a single selection, a click on the selected row clears it. A double-click is one gesture, and leaves the row selected. With a multiple selection, Control-click or Option-click toggles a row, in place of ⌘-click.
- **Why:** ⌘-click doesn't reach most terminals, and there has to be a way back to nothing selected.
- **When porting:** if nothing selected is a state your code can't handle, give the binding a value when it's cleared.

### Return presses a row's button

- **In SwiftUI:** on a Mac, a `Button` in a `List` row is pressed only by a click.
- **In TUI:** Return on a row whose only control is a `Button` presses the button, after changing the row's selection as Return always does, if the list has one.
- **Why:** nothing in TUI is for the mouse alone, and this is the keyboard's way to the same action.
- **When porting:** if a button's action shouldn't run when its row is chosen with Return, give the row another control, or move the button out of the row.

### A row's colour is drawn under its selection

- **In SwiftUI:** on a Mac, a `List` row's `.listRowBackground(_:)` is drawn over the row's selection, which hides it.
- **In TUI:** a colour given to `.listRowBackground(_:)` fills the whole row, and the list draws its selection and focus over it, as a `Table` does. A tinted row shows that it is selected, and shows its colour again when it is not. A view given to the modifier is still drawn over the selection.
- **Why:** a selection the person can't see is a selection they can't act on, and in a terminal the row's background is the only place it shows.
- **When porting:** nothing to change. A row that should hide its selection can give a view, such as a `Rectangle` filled with the colour.

### A table row is one line

- **In SwiftUI:** a `Table` row grows to fit its tallest cell.
- **In TUI:** a row is one line unless its column's `lineLimit(_:)` allows more, or the table asks for ``View/tableRowHeights(_:)`` with `.automatic`.
- **Why:** a table of one-line rows is easiest to scan in a terminal, where every line counts.
- **When porting:** add `.lineLimit` to a column whose cells should wrap.

### A table in a narrow terminal keeps its header

- **In SwiftUI:** in a compact width, on iPhone, a table shows its first column alone and no header.
- **In TUI:** in a compact width, a terminal narrower than 80 columns, a table keeps its header and as many columns as fit.
- **Why:** a narrow terminal is still wider than a phone, and usually has room for two or three columns.
- **When porting:** nothing to change. A first column that puts more in itself when the width is compact, as SwiftUI's documentation suggests, does so here too.

## Controls

### A button toggle shows a mark for its state

- **In SwiftUI:** a toggle with `.toggleStyle(.button)` looks pressed in while it's on, and shows its label alone.
- **In TUI:** the checkbox's mark stands before its label, ■ when on and □ when off (or `[x]` and `[ ]`), and the label is bold while it's on. Under the blank control style, which draws no face, the label is bold while it's on, and underlined too on a terminal that may not draw bold.
- **Why:** a terminal may have only a few colours, or none, and nobody should have to tell on from off by colour alone.
- **When porting:** nothing to change.

## Text and Text Entry

### Text styles are weights, not sizes

- **In SwiftUI:** `.font(.title)` draws bigger type, `Font.system(size:)` picks a size, and a design such as `.serif` picks a face.
- **In TUI:** the terminal has one font, in one size, so the styles change how strong the text looks: `largeTitle` to `headline` are bold, `subheadline`, `body` and `callout` normal, and `footnote`, `caption` and `caption2` faint. A size doesn't compile; `.default` and `.monospaced` are accepted, while `.serif` and `.rounded` don't compile.
- **Why:** "this is a heading" survives as weight, and SwiftUI code uses the text styles everywhere.
- **When porting:** replace `Font.system(size:)` with a text style.

### `textContentType` limits what can be typed

- **In SwiftUI:** `.textContentType(.emailAddress)` is a hint for AutoFill.
- **In TUI:** a terminal has no AutoFill, so the type says which characters the field takes. A character no valid value could hold isn't accepted, typed or pasted, and the terminal's bell rings. A type whose values are free text, such as a name, takes anything.
- **Why:** it gives the hint a meaning a terminal can carry out.
- **When porting:** check that the type you gave each field fits everything it should accept.

### A date field reads year, month, day

- **In SwiftUI:** a `DatePicker`'s fields follow the order of the person's locale.
- **In TUI:** the field is always `YYYY-MM-DD HH:MM`. The calendar and time zone still apply.
- **Why:** typing into the field relies on each part keeping its columns, whatever the locale.
- **When porting:** nothing to change, but don't describe the field's order in your own text.

### Any drawn text can be selected

- **In SwiftUI:** text can't be selected unless you add `.textSelection(.enabled)`.
- **In TUI:** a drag over plain text, or the page's background, selects what's drawn, and Control-C copies it. A list's or a table's rows keep their own meaning for a drag.
- **Why:** an app that reads the mouse takes the terminal's own selection away, and that selection reached any text. TUI gives it back. <doc:SelectingText> has the details.
- **When porting:** add `.textSelection(.disabled)` where nothing should be selected.

## Pictures

### A picture is read once

- **In SwiftUI:** drawing into an `NSImage` after it's on screen shows the new pixels.
- **In TUI:** an `Image` made from a `CGImage` or an `NSImage` keeps the pixels it had when it was made.
- **Why:** noticing a change made in place would mean comparing every pixel on every frame.
- **When porting:** make a new `Image` when the picture changes.

### A stroke stays inside the shape's frame

- **In SwiftUI:** `.stroke(lineWidth:)` centres its line on the shape's edge, so half of it is drawn outside the frame.
- **In TUI:** a shape draws only within its frame, so the outer half of that line is lost.
- **Why:** a view draws in its own cells, and the cells outside belong to its neighbours.
- **When porting:** use `strokeBorder`, which draws the whole line inside the edge.

## Animation

### Text changes at once unless you ask for a transition

- **In SwiftUI:** a `Text` whose string changes inside `withAnimation` cross-fades.
- **In TUI:** it changes at once.
- **Why:** to fade, every `Text` would have to keep its last picture, which made some screens many times slower to draw, animating or not.
- **When porting:** add `.contentTransition(.opacity)` where the fade matters.

### Places and borders glide, other sizes jump

- **In SwiftUI:** a view that changes size under an animation grows or shrinks smoothly.
- **In TUI:** its position glides to its new place, a cell at a time. A bordered box, such as a `.border()` or a `GroupBox`, draws its border gliding to its new size a cell at a time, the views beside it gliding with it, and nothing inside it shows past its border. A sheet moved to another detent under an animation rises or sinks to it a row at a time. Any other view takes its new size at once, and so does a background.
- **Why:** a terminal has only whole cells to give, and laying a view's contents out again at every size in between would be slow. A border can be drawn at any size without that.
- **When porting:** nothing to change. An animation that's all about the size of something with no border is better done another way, such as a fade.

### A view without a transition leaves at once

- **In SwiftUI:** a view removed under an animation fades out by default.
- **In TUI:** a view coming in fades in, but one going, such as the branch an `if`/`else` leaves or a `ForEach` row removed, goes at once, while the views around it glide into the room.
- **Why:** fading something out after it's gone means keeping a picture of every view from frame to frame, which made ordinary screens slower and could double the memory they used.
- **When porting:** write a `.transition` on the view to control how it leaves.

### Reduce Motion holds TUI's own movement still

- **In SwiftUI:** ``EnvironmentValues/accessibilityReduceMotion`` tells the app the person's setting, and the app decides what to change.
- **In TUI:** when it's on, an animated change of a view's offset, position, padding or fixed frame jumps to its end. Fades and colour changes still animate, and your own `Animatable` values are still yours to decide.
- **Why:** movement across the screen is what the setting is about, and the framework's own movement should follow it.
- **When porting:** nothing to change.

### An update can come earlier

- **In SwiftUI:** the `onChange` actions for an `@Observable` change made inside `withAnimation` run when the current turn of the run loop ends.
- **In TUI:** they run before the next change, so before the code that follows the `withAnimation`.
- **Why:** each change has to be drawn under its own animation, and TUI can only tell them apart by drawing the first before the second is made.
- **When porting:** don't rely on code after a `withAnimation` running before its `onChange` actions.

## Windows and Presentation

### One window at a time, and the last one quits

- **In SwiftUI:** `openWindow` opens a window beside the others, and on a Mac an app keeps running when its windows are closed.
- **In TUI:** a window opens over the whole terminal, and only the one in front is drawn or gets input. The ones behind keep running, and come back when it closes. Closing the last window quits the app.
- **Why:** a terminal has one surface, and an app with no window open would show nothing and have no way to open one.
- **When porting:** nothing to change, but think of a second window as a screen in front of the first.

### A sheet is the size of its content

- **In SwiftUI:** on macOS, a sheet with no `presentationSizing` is a form sheet: a fixed width, and as tall as its content.
- **In TUI:** it fits its content both ways.
- **Why:** a terminal has few columns, and a sheet shouldn't cover more of the page than it uses.
- **When porting:** nothing to change. For fixed proportions, write `.presentationSizing(.form)` or `.page`.

### Settings is a sheet

- **In SwiftUI:** on a Mac, the `Settings` scene is a window of its own.
- **In TUI:** it's a sheet over the window in front, from F2, `openSettings`, a `SettingsLink` or the menu bar. Every app has one: TUI adds tabs of its own after yours, for the settings every app has (<doc:BuiltInSettings>).
- **Why:** a terminal has no second surface for a settings window.
- **When porting:** nothing to change.

### Toolbars are a bar above and a bar below

- **In SwiftUI:** on a Mac, toolbar items go in the window's toolbar, with `.principal` and `.status` in the middle of it.
- **In TUI:** items go in a bar above the page or a bar below it, each drawn only when it has something in it. `.principal` replaces the title, and `.status` goes in the bottom bar, as on iPhone.
- **Why:** a terminal has no window toolbar, so the page gets a bar at each edge, as on iPhone.
- **When porting:** nothing to change. A bar too narrow for its items leaves out the last of them, and their keyboard shortcuts still work.

### Help can also show from the keyboard, or in the status bar

- **In SwiftUI:** `.help("…")` shows a tooltip beside the pointer.
- **In TUI:** the text shows as a panel beside the view when the pointer rests on it, or when the person presses `?` on a focused control, and can show in the status bar instead.
- **Why:** `?` lets the keyboard ask too, and an app that prefers never covering the page can spend a row of chrome instead.
- **When porting:** nothing to change. For a row in the status bar instead of a floating panel, write `.tooltipStyle(.statusBar)`.

### Text cut to fit shows the whole of itself as a tooltip

- **In SwiftUI:** a `Text` too long for its space ends in an ellipsis, and the app adds `.help(_:)` if it wants the rest to be readable.
- **In TUI:** resting the pointer on it shows all of it, wherever it was cut: a line, a table's cell or column title, a button's title. `?` does the same for the focused control.
- **Why:** a terminal is short of room, so far more text is cut.
- **When porting:** nothing to change. Your own `.help(_:)`, on the text or on anything round it, is shown instead. `.tooltips(.never)` turns it off, for as much of the app as you put it on.

### File panels are drawn by TUI

- **In SwiftUI:** `fileImporter` and its relatives open the system's file panel.
- **In TUI:** they open a panel drawn in the terminal, which browses the computer the app runs on. Over `ssh`, that's the remote computer, and where TUI can tell, the panel names it.
- **Why:** a terminal has no system panel to show.
- **When porting:** nothing to change. Bear in mind whose files a remote person is browsing.

### Something written once on a group shows once

- **In SwiftUI:** a `.popover` written on a `Group` of two views is attached to each of them, so it can show twice.
- **In TUI:** it shows once, as most people writing it would expect.
- **Why:** TUI doesn't copy a SwiftUI behaviour that makes a program do something its author didn't mean.
- **When porting:** nothing to change.

## Drag and Drop

### A drag stays inside the app

- **In SwiftUI:** a payload is `Transferable`, and can be dragged to another app.
- **In TUI:** a payload needn't be `Transferable`, and never leaves the app. The drop is told the cell it landed on and the modifier keys held as it was let go.
- **Why:** a terminal app has no system pasteboard to drag through.
- **When porting:** nothing to change within the app. To hand something to another app, copy it.

## See Also

- <doc:ComingFromSwiftUI>
- <doc:LayoutSystem>
- <doc:KeyboardShortcuts>
- <doc:CollectionViews>
- <doc:AnimatingChanges>
