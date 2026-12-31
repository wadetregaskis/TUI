# Changelog

Every change a user would notice, newest first. Work not yet in a release sits under `## Unreleased`; cutting a
release (`Tools/Release/release.sh`, see [RELEASING.md](RELEASING.md)) renames that section `## X.Y.Z — YYYY-MM-DD`
and opens a new, empty `## Unreleased` above it, and the section's text becomes the release's notes word for word.

Entries are short paragraphs written for someone upgrading, each led by a bold sentence saying what changed, rather
than [Keep a Changelog](https://keepachangelog.com/)'s Added/Changed/Removed lists; a change that needs action from
an app says so, and the larger ones are gathered under `###` headings.

TUI itself has not been released yet and is pre-1.0: public API can change in any commit, and the project deletes
deprecated or superseded spellings outright instead of keeping compatibility shims. Versions follow
[Semantic Versioning](https://semver.org/) from 1.0. The `v0.2.0` to `v0.6.0` tags in the repository are releases of
[TUIkit](https://github.com/phranck/TUIkit), the project TUI grew from, and their notes are TUIkit's.

## Unreleased

**`Palette.focus` and missing `Color.palette` tokens are now exposed.** `Palette` gains `focus: Color` (defaulting to `accent`, wired into `SystemPalette`, `PaletteRoleSnapshot`, section focus indicators, and button focus indicator ends). `SemanticColor` and `Color.palette` add `.focus`, `.focusBackground`, `.cursorColor`, and `.fieldBackground`, and `Color.resolve(with:)` raises its acyclic chain cap from 16 to 32 to cover all 18 palette roles.

**Custom focusable views can opt into type-to-select with `View.typeSelect(_:selection:text:)`.** Both optional (`Binding<ID?>`) and non-optional (`Binding<ID>`) overloads reuse the shared prefix buffer with a one-second event-clock burst, case and diacritic folding, wrap-around cycling from the current selection, `nil`-text skipping, `.typeSelectDisabled(_:)` support, and bare-key shortcut suppression while typing inside the wrapped subtree.

**Outlines over computed or class-backed trees can opt into caching with `View.outlineDataVersion(_:)`.** Supplying an equality-comparable version token lets hierarchical `List` and `Table` outlines skip re-flattening across passes while the token matches and splice only changed branches when expansion toggles. In debug builds, outlines that repeatedly re-flatten without storage comparison or a version emit a one-shot diagnostic.

**`DocumentGroup.initialDocument(url:createIfMissing:)` opens a launch file directly.** Passing an existing URL shows it on the first frame without flashing an empty untitled document, and setting `createIfMissing: true` on an editor binds a new document to a missing URL so Save writes straight to it without opening the save panel. Viewers ignore `createIfMissing`.

**`TerminalCapabilities` reports colour emoji support and ambiguous-width probing.** `TerminalCapabilities.Feature.colorEmoji` is settled at launch from the identified host (supported on Apple Terminal, iTerm2, Ghostty, Warp, GNOME Terminal, kitty, WezTerm, and foot; unsupported on the Linux console, classic Windows console, and plain-text modes; undetermined on unidentified terminals and tmux), with `TUI_COLOR_EMOJI` (`1` or `0`) overriding either way. `TerminalCapabilities.drawsAmbiguousWide` exposes the startup ambiguous-width probe result (`Bool?`).

**`.mask` with a colour or gradient keeps its masked content without colour.** Under `NO_COLOR`, `TERM=dumb`, or a `.noColor` colour cap, a mask drawn from a `Color` or gradient emitted no background escapes and masked the whole view out; the mask is now rasterised for coverage at full depth while the masked view still honours the terminal's colour depth.

**Animated rows no longer flash black in Apple Terminal.** Rows with emoji on the right (such as a sidebar beside a
half-block canvas) now span-diff their unchanged-tail prefix instead of rewriting the whole line, and in-place
whole-row updates on Apple Terminal omit `ESC[2K` so an unsynchronised refresh mid-row cannot catch an erased line.

**Moving or clearing emoji no longer leaves thin horizontal lines behind in Apple Terminal.** Apple Terminal paints
Apple Color Emoji one pixel into the row above, so erasing a row of emoji left a 1-pixel fringe stranded on the
unchanged row above it. TUI now repaints that row above when a row with emoji changes on Apple Terminal.

**A failed document save on non-Apple platforms names the hidden backup if restoring the original also fails.** When the portable `FileWrapper` fallback cannot move the new file into place and cannot move the original back either, the thrown error now carries the hidden backup's path and names it in its description instead of swallowing the put-back failure.

**A menu bar costs less to draw.** With its menus closed, TUI drew its own items out of sight in every frame, for the names of their keys in the list of
keyboard shortcuts. It now finds those when the list opens: a page with the standard menus draws about an eighth quicker.

**`TestApp.wait` finds a toast on a busy machine.** In a big suite a wait can look at the screen only every few seconds, and its clock moved on
a frame each time, so a wait for a toast's words could time out with the toast still fading in. It now moves on by up to a tenth of a second.
**A scroll of a `TextEditor` with `.textEditorScrollPosition(_:)` draws one frame, not two.** The new place was written while the views were being drawn, so
whatever read it was right only in a second frame. It is now right in the one that shows the scroll.

**Editing a row of a long `Table` with a `.width(.fit)` column reads that row, not all of them.** With 20,000 rows and three such columns the frame after an edit
took 18 ms, and now takes 3.

**Opening and closing a branch of a big outline in a `List` is several times quicker.** With 50,000 rows open a Left or Right took 50 ms, and now takes 10; with
5,000, 6 ms and now 2. A hierarchical `Table` was already as quick.

**An app that has shown a large picture gives its memory back.** TUI kept two buffers the size of the largest frame it had sent for as long as the app ran:
4 MB after the Example's Images page.

**An undo step in a long `TextEditor` over an `AttributedString` costs next to nothing to start.** The key that began one read the text before it and
after it whole, to tell them apart: 4 ms for 10 MB, and now a third of one.

**Two rows of a `List` or `Table` given the same id behave the same each time.** Where both refused selection, which of them the cursor
skipped could change from one run of the app to the next. It is now the first of them. Rows should still have an id each.

**A picture's empty parts match the page in a Sixel terminal of few colours.** In xterm's sixteen colours the page's background is drawn as the nearest of them,
and a picture's was the exact shade, so a faint box showed around it.

**A `Text` with a line limit wraps the same way every time.** One with two or more spaces at a line break, and a wide character past the lines it shows, could
end that line with spaces or without them, depending on what had been drawn before.

**Growing a long selection in a `List` or `Table` a row at a time is quicker.** Each Shift-Down asked about, and selected, every row
of the selection again: with 4,800 of them it takes 3 ms where it took 7.

**Typing in a `TextEditor` with its find bar up no longer copies every match.** With 2.6 million of them a key took 15 ms, and now takes 4.

**Replace All in a `TextEditor` takes less than half the time.** It read every line between the first match and the last, matches or no.

**Copying from a `TextEditor` no longer makes a string of every line.** With the change below, 200,000 lines take 30 ms where they took 380.

**Copying a lot of text is much quicker on a Mac.** Half the time went on putting the copy's base64 together.

**A long `Text` under a line limit is measured from its first lines alone.** Finding out that it had more read all of it. 10 KB of Chinese
under `lineLimit(1)` takes half the time it did, and 100 KB a fifth.

**A long `Text` with a dash, an accent or an escape sequence in it wraps nearly as quickly as plain ASCII.** One such character had the
whole text wrapped a character at a time: a new 100 KB `Text` took 13 ms or more, and now takes 3.

**A picture costs less to draw again on a Sixel terminal.** Each time a `Canvas` taller than four rows was drawn, TUI cut it into strips, found it couldn't
send them, and drew it whole. In xterm, which joins the strips with no seam, it now sends only those that changed, and in WezTerm too with
`TUI_GRAPHICS=sixel`. Elsewhere it draws the picture whole straight away.

**A zero-width space no longer pushes the rest of its row along in Apple Terminal or iTerm2.** Both give one a cell,
though it shows nothing, so what followed was drawn a cell too far to the right. In Apple Terminal, a row as wide as the
window then wrapped onto the next, and on the last row it scrolled the whole screen. TUI now leaves the character out
there. So it does with a word joiner and a byte-order mark in Apple Terminal, such as the one a file can begin with.

**Less is sent to iTerm2, Ghostty, Warp and tmux, and no shortened cursor moves to a terminal TUI doesn't know.** On those four, a row's blank end is left to the
erase that starts the row, now that each is measured to erase in the row's own background. On a terminal that isn't measured, places changed along one
row are each found by their own column again, not counted from the one before.

**`ScrollPosition.scrollTo(y:)` is quick in a long `List` or `Table`.** One asked for a line far down built and drew every row above that line first. Past the
first 256 rows the line's row is now found from the rows' mean height, as the scroll bar finds its place: exactly where every row is as tall as the others,
and nearly otherwise. `scrollTo(id:)` is exact, as before.

**A picker's option can be disabled without importing `TUILists`.** `View.selectionDisabled(_:)` is now in `TUIFoundation`, which `TUIPickers`, `TUILists`
and every other module of controls give you. An app that imports `TUI` sees no change.

**An app run in tmux leaves the pane's title alone.** Under tmux and GNU screen, starting any app left a title such as `Ga=d,d=I,q=2,i=…`, the
question it asks a terminal about pictures. Neither ever answers it, so neither is asked now.

**Closing the terminal quits your app in order.** Closing the window, or losing an ssh connection, used to end the app at once: `App.run()` never
returned, and a setting stored a moment before could be lost. It now quits as `kill` has it quit, on every platform. An app that takes `SIGHUP` itself
keeps it.

**`?` shows a cut-off row in full.** In a list or a table, `?` went to type select, so only the pointer could show the rest of a row that was cut to
fit. It now shows it for the row the keyboard is on, follows you from row to row, and hides it on a second press. Type select still gets `?` on a row
with nothing to show, and part-way through typing a row's name.

**The number pad's 5 and 0 have names with Num Lock off.** `KeyEquivalent.begin` and `.insert`, and `Key.begin` and `.insert`, are new, for
`onKeyPress`, `onKeyEvent` and `keyboardShortcut`. TUI dropped both keys until now. `.insert` is a PC keyboard's Insert too.

**The help key brings the focused control back into view.** With the control scrolled out of sight, `?` did nothing. It now scrolls the control back
and shows its tooltip.

**Copying from a `TextEditor` with styled lines takes less than half the time.** It made HTML of the selection even for a terminal that
takes only text.

**A large paste into a `TextEditor` is quicker.** 1 MB of plain English takes 6 ms where it took 75, and of accented text two thirds
of the time it did.

**Deleting a long selection from a `TextEditor` takes no longer than deleting a short one.** Select All and Backspace in a document of
200,000 lines took 30 ms.

**A `TextEditor` whose text comes from Foundation is as quick as any other.** A string from an `NSString`, as some of `UserDefaults`' and
the pasteboard's are, was read again a character at a time, several times a frame. 64 KB of it took 20 ms a frame.

**Keys that arrive while an action is being drawn no longer keep a processor busy.** Keys typed quickly after a Return or a click wait
for its frame, and the app span round until then: most of a core for a held Return at a low frame rate.

**Your items can replace the list of columns in a table's title menu.** `tableColumnMenu(forSelectionType:replacesColumnList:menu:)`
takes `replacesColumnList: true`, for a table with so many columns that submenus or a sheet serve better.

**A `DragGesture` in a named coordinate space is right once the view it's on has moved.** Its `location` and `translation` were off by
as far as the view had moved since the press, so a view dragged into a new place, as in a rearranged grid, was dropped somewhere else.
The same goes for the other gestures that report a location.

**With the focus following the pointer, a `Picker`'s open drop-down stays open.** Moving the pointer over it gave the focus to the control
underneath, which closed it, and the click went there too.

**Dragging past the end of a text field selects on into the text out of sight.** Hold the pointer past either end and the field
scrolls. The selection used to stop at the edge.

**The highlighted suggestion stays highlighted when a text field's suggestions change.** Results that arrived late could move the
highlight to another one, and Return chose that.

**A menu `Picker` is wide enough for its `currentValueLabel`.** One longer than every option was cut short.

**A split view under a `ForEach` or `.id(_:)` of your own type keeps its sizes between launches.** With an `enum` as the id, for
instance, each launch lost them.

**A table column's saved width stays within what the column allows.** After an app gave a column a fixed width, or new bounds, a width
saved before that still won. The saved width is kept, for a column that allows it again.

**Table columns that share a `customizationID` move, drag and hide together.** A group of them couldn't be moved to the right, the
keyboard stopped at it once for each column, and hiding it could leave the table with no columns.

**A `TabView` keeps its height right after a resize.** If a tab's content grew and the window then went back to an earlier size, the
panel could be too short until that tab was chosen.

**On a case-sensitive disk, a save panel lets you save `notes` beside a folder called `Notes`.** Its Save button was off.

**A menu in a toolbar closes when it's disabled while open,** as a `Menu` anywhere else does.

**Tab finds a scroll view of text far down a lazy stack.** One 17 rows or more past the focus was passed by.

**A `ScrollViewReader`'s proxy reaches scroll views inside another reader.** `scrollTo(_:anchor:)` on the outer proxy did nothing for
them.

**A growing text field beside another view is as tall as its text.** In an `HStack`, a `TextField` with `axis: .vertical` was measured
as if it had the whole row, and its last line was cut off.

**A row of a lazy stack that makes itself wider widens the stack.** Where a long `LazyVStack` was as wide as its rows, one that grew
from its own `@State` was cut off at the old width.

**A `.contextMenu` on a container keeps its own Tab stop when a view inside is `.focusable()`.** The menu used to open from the first
such view, and not from the container.

**A gesture's location in a `Canvas` is exact.** Far down a tall canvas it could be off by a small fraction of a unit.

**A `DisclosureGroup`'s label can say where its triangle goes.** On a label of several lines, write
`.alignmentGuide(VerticalAlignment.center) { _ in 0 }` to have the triangle on the first line, as in SwiftUI. It was ignored.

**A Braille `Canvas` draws dots and nothing behind them.** With `.canvasGrain(.braille)`, a thick line or a filled shape could have
patches of solid background along it, where every dot of a cell was touched. An opaque canvas still has its ground.

**A gradient with no colours draws nothing, as in SwiftUI.** It drew solid black over what was behind it.

**No tooltip opens while the pointer is dragging.** One used to open over the place a drag paused at. One that is open goes as the drag starts, and
the next can open once the pointer moves with no button held. A click leaves a tooltip where it is.

**A box's title that is too long for its border ends in an ellipsis, and shows the whole of itself as a tooltip.** It used to stop at the last
cell there was room for. This is so for a `Panel`, a `Card`, a dialog and every other titled box, with a border or without.

**The keys bring the cursor's row into view in a `List` or a `Table` that is laid past its frame.** With `.padding(.horizontal, -1)` on one inside
a `ScrollView`, or a frame narrower than it, End, Home and Page Down moved the cursor and left the page where it was.

**A row with a `Spacer` in it draws its text whole at the width it says it needs.** `HStack(spacing: 2) { text; Spacer(minLength: 0); text }`
measured itself without the gaps beside the spacer, and at that width then cut a text to keep them, so `ViewThatFits` picked a row that lost
its end. A spacer of no minimum length now gives way, its gaps with it, before a text that otherwise fits is cut.

**Text that is cut to fit shows the whole of itself as a tooltip.** Rest the pointer on a truncated `Text`, a table's cell or column title, or a
button's title. For the focused control, press `?`; in a list or a table that shows the row the keyboard is on, where type select is off or
`.helpKey(_:)` has moved the key, as `?` is otherwise a typed character there. Your own `.help(_:)` on the text or
round it is shown instead, `.tooltips(.never)` turns it off for a view and everything in it, and `.tooltipStyle(_:)` and `.tooltipDelay(_:)`
apply as they do to help. The pointer's moves are now reported to an app wherever clicks are and a text is cut, or a table is shown.

**Tab goes through a custom `Layout`'s views by where they are.** It goes along each row, from the top row down, instead of in the order
`placeSubviews` happens to call `place` in. Views that share a line are one row, and all of a view's own controls come before the next view's.
A `LazyHGrid` is gone along its rows too, as in SwiftUI. If you ordered your `place` calls to get the Tab order you wanted, you no longer
need to. Preferences set inside a custom layout are now always combined in the order of its content.

**The arrow on a split view's or an inspector's divider sits in the middle of its grip.** Where the divider is drawn on a box's edge, the
grip is now an odd number of cells, with the arrow on the middle one, at every length. It used to sit a cell or two off, at the grip's end
where the box is short. In a sidebar too short for a grip, the arrow is the grip.

**`StatusBarAlignment` is no longer public.** Nothing an app could write took one. The status bar still spreads its items over its width.

**What the terminal can do is for the person running an app to say, so the nine other `TerminalClient.…Support` settings are gone too.**
Every `TUI_…` variable stays and works as before. What to write instead of each:

- `TerminalClient.graphicsSupport = false`: `.environment(\.terminalGraphics, false)` on the scene, or `.terminalGraphics(false)` on a view.
- `hyperlinkSupport = false`: `.environment(\.terminalHyperlinks, false)` on the scene, or `.terminalHyperlinks(false)` on a view.
- `hairlineSupport = false`: `.listSeparatorStyle(.line)`, or `.terminalGraphics(false)`, which leaves out the hairlines too.
- `graphicsCompressionSupport`, `graphicsPlaybackSupport`, `pictureUnderTextSupport`, `clipboardWriteSupport`, `mimeClipboardSupport`,
  `pointerShapeSupport`, and any of them set to `true`: nothing. The person sets `TUI_GRAPHICS_COMPRESSION`, `TUI_GRAPHICS_PLAYBACK`,
  `TUI_PICTURES_UNDER_TEXT`, `TUI_OSC52`, `TUI_OSC5522`, `TUI_POINTER_SHAPES`, `TUI_GRAPHICS`, `TUI_HYPERLINKS` or `TUI_HAIRLINES`.

A view reads what the terminal can do from `\.terminalCapabilities`.

**An app says on its scene that it opens links.** `WindowGroup { … }.opensURLs()` lets links open with the opener of the computer the app
runs on, in place of `TerminalClient.urlOpeningSupport = true`, and `.opensURLs(false)` in place of `= false`. A view reads whether a link
would really open from `\.opensURLs`, in place of `TerminalClient.urlOpeningEnabled`: that's the app's answer and the person's together,
since `TUI_OPEN_URLS=0` still wins over the app, and `1` still opens links in an app that says nothing. Both of the old names are gone. An
app that set one before its first frame should move it to its scene; in a test, links are kept rather than opened, whatever the scene says.

**`.terminalGraphics(false)` leaves out the hairlines between a list's rows too.** On Ghostty they are pictures, and went on being drawn
where an app had turned pictures off. Now such a list looks as it does on any other terminal: no line, or a `─` rule for a separator you
asked for. For the whole app, as for a `--no-pictures` flag, write `.environment(\.terminalGraphics, false)` on the scene. Turning off
High-Resolution Pictures in the settings panel takes the hairlines away as well.

**An inspector's divider puts the inspector away when you drag it well past the inspector's minimum, as in SwiftUI.** It used to stop
at the minimum, or at the last cell. Now, once less than half the minimum is left, TUI writes `false` through `isPresented`; dragging
back in the same drag brings the inspector back, and shown again later it's the size it was before. From the keyboard, press the arrow
key or End again where the divider can go no further. To keep the inspector up, write `interactiveDismissDisabled()` on its content.

**A split view's pane can collapse too, if you let it.** Write the new `.splitViewPaneCollapsed($isCollapsed)` on a pane of an
`HSplitView` or a `VSplitView`, or on the view an inspector is on, and its divider collapses it in the same way. The divider stays at the
edge with an arrow that brings the pane back, at its old size and with its state kept. Panes without the modifier behave as before.

**An inspector's divider stops at the minimum of the view it's on.** Give that view a `.frame(minWidth:)`, or `minHeight:` with the
inspector at the top or the bottom, before `.inspector`. It used to be ignored, and the divider could squeeze the view to one cell.
**With `TUI_PLAIN_TEXT`, a table's scroll bars draw a clean thumb.** The bar below the columns, and the one beside the rows of a
table whose rows are a line each, could end their thumb in a stray `#`.

**`scrollDisabled(_:)` holds a `Table`'s columns too.** In a table too narrow for its columns, the bar below them, a sideways wheel,
the wheel with Shift, and Left and Right all scrolled it still. Now none of them does, and the bar doesn't light under the pointer.
A column picked from the keyboard still scrolls into sight.

**A custom `Layout` of no size draws its subviews, as in SwiftUI.** A layout that answers a width or height of zero used to draw
none of them. Now those it places, and those it never places, are drawn whole past its edges, over the views before the layout and
under the views after it. The layout still takes no room, and `.clipped()` cuts its subviews. A layout that has a size but is given
no room, on a short terminal or in a `.frame(height: 0)`, still draws nothing. To hide a view, leave it out of the layout's content.

**`.environment(\.editMode, nil)` gives the views beneath it no edit mode, as in SwiftUI.** They used to read the window's own mode
through it. An `EditButton` there is disabled. A view reads the window's mode where nothing above it has written `\.editMode`.

**Every scroll bar's arrows light under the pointer, as a `ScrollView`'s do.** A `List`'s, both of a `Table`'s and a long drop-down
menu's never did, though they could be clicked all along.

**`@Environment(\.lineLimit)` is an `Int?`, as in SwiftUI.** It was a type of TUI's own, `LineLimit`, so a SwiftUI view that read or
wrote it did not compile. Now it reads the most lines text may take, or `nil` for no limit, and `.environment(\.lineLimit, 3)` does
what `.lineLimit(3)` does. The `lineLimit` modifiers, with their ranges and `reservesSpace:`, draw as before. `LineLimit` and
`LineRange` are no longer public: code that matched `.lines(3)` or `.unlimited` should compare with `3` or `nil`.

**An app moves its quit key and its help key on the scene.** `WindowGroup { … }.quitShortcut(.q)` and `.helpKey(.f1)`, with `nil` for no
help key, are new. A view reads the keys in force from `\.quitShortcut` and `\.helpKey`, and a key held in the app's state can change as the
app runs. They replace `\.statusBar` and `\.tooltipState`, which gave a view TUI's own objects: those, `StatusBarState`, `TooltipState` and
`QuitBehavior` are no longer public. What to write instead:

- `statusBar.quitShortcut = .q`: `.quitShortcut(.q)` on the scene.
- `tooltipState.helpKey = .f1`: `.helpKey(.f1)` on the scene.
- `statusBar.showThemeItem`, `showAppearanceItem`, `showReturnItem`, `showEscapeItem`, `showUndoItems` and `showSystemItems`:
  `.statusBarSystemItems(…)` on the view they are for, the root view for the whole app.
- `statusBar.setItems(…)`, `push(context:)` and the like: `.statusBarItems { … }` on the page the items belong to.
- `statusBar.quitBehavior = .rootOnly`: there is no replacement. Use `.presentationPreventsAppTermination(true)` in a sheet that must not be
  quit from, or `.quitWarning(_:isActive:)` to ask first.
- `statusBar.alignment`, `highlightColor` and `labelColor`: there is no app-wide setting. The bar takes the palette's colours.

**`statusBarSystemItems` can leave out the quit key, and undo and redo.** `.statusBarSystemItems(quit: false)` and `(undo: false)` hide those
items while the view is on screen. The keys go on working. With `returnKey: false, escapeKey: false` as well, an app with no items of its own
has no status bar.

**A view chooses the app's palette, border style and control style with three new actions.** `@Environment(\.choosePalette)`,
`\.chooseAppearance` and `\.chooseControlStyle` are each called with a choice, or go through TUI's own with `next()` and `previous()`:
`choosePalette(MyPalette())` now draws a palette your app made, where the manager ignored it. The choice in force is still `\.palette`,
`\.appearance` and `\.controlStyle`, and it still isn't saved. The actions replace `ThemeManager`, `Cyclable`, `\.paletteManager`,
`\.appearanceManager` and `\.controlStyleManager`, which are no longer public: write `chooseAppearance.next()` for
`appearanceManager?.cycleNext()`, `choosePalette(palette)` for `paletteManager?.setCurrent(palette)`, and `palette.name` for
`paletteManager?.currentName`. `Palette` states `id` and `name` itself, so a palette of yours needs no change.

**An app can no longer write a `ListStyle` of its own.** As in SwiftUI, you choose one of the styles; the eight there are look as they did.
`showsBorder`, `rowPadding` and `alternatingRowColors` are no longer public. Start from `.plain`, `.inset` or `.bordered`, and change the
rows with `.listRowInsets(_:)`, `.listRowBackground(_:)` and `.alternatingRowBackgrounds(.enabled)`.
**`RowAction`, `LocalizationService.Language`, `SpinnerStyle` and `TUIEnvironmentVariable.Topic` say that they may gain
cases.** Give a `switch` over one a `default:`.

**`TerminalClient.Program`'s documentation says how to `switch` over it.** It may gain cases in any release, as TUI
measures more terminals, so give a `switch` a `default:` unless you want the compiler to stop at each new one.

**`onStorageFailure(perform:)` tells a view when a setting could not be saved.** Write it near your app's root to show a
message when an `@AppStorage` or `@SceneStorage` value doesn't reach the disk, or a stored file can't be read. Any
number of views can listen. `StorageDiagnostics.onFailure`, which holds one handler for the whole program, is still
there.

**About 350 names that no app needs have left the public API.** They were parts of TUI that were public only because
another of its modules used them. Most have nothing to replace them, because no app had a use for them. Of the rest:

- `ButtonRow { … }` is `HStack(spacing: 2) { … }`, and `view.asAnyView()` is `AnyView(view)`.
- `Color`'s `cmyk`, `rgbToHSL`, `rgbToHSB`, `rgbToCMYK`, `rgbToOKLab` and `rgbToOKLCh`, and the types
  `ColorValue` and `SystemColor`, are not public. Name colours as before: `.red`, `.palette.accent`, `.rgb`,
  `.hsl`, `.oklch`.
- `Shortcut` keeps its keys, modifiers and arrows, `quit` and `cross`, and loses the symbols and letters that are not
  keys (`checkmark`, `bullet`, `yes`, `ok` and so on). Write the character itself.
- `StatusBar` is made with `StatusBar()`; colour it through `StatusBarState`.
- `NavigationTitleKey`: set the title with `navigationTitle(_:)`, as before.
- `imageSynchronousDecodeLimit(_:)`, `SFSymbol`, `ASCIIConverter`, `ASCIIArt` and the image loaders: use `Image`, which
  does all that they did.
- The stored properties of the stacks, the grids and the gradients (`HStack.spacing`, `LinearGradient.startPoint`), as
  in SwiftUI.

**Only the button titles among TUI's own words are public.** `LocalizationKey.Button` stays, for `Text(localized:)` and
`LocalizationService.shared.string(for:)`; the keys for the rest of TUI's interface, and the `LocalizedString` view,
are not public any more. Thirty-nine keys that nothing in TUI used are gone, with their translations: all of `Error`,
`Placeholder` and `Validation`, and part of `Label`, `Menu` and `Dialog`. If your app showed one of these, add the
words to its own string tables.

**Some tuning options are held back for now.** Nothing used them, and a public one can't be taken back after 1.0:
`imageSupersampling(_:)`, `imageEdgeThreshold(_:)`, `imageEdgeContrast(_:)` and `imageInkThreshold(_:)`, for a picture
drawn as text; `dragAutoScrollDelay(_:)`, `scrollChainingDelay(_:)` and `interactiveResizeTimeout(_:)`; and
`tabViewHeaderWrap(_:)` and `tabViewContentSizing(_:)`; with their environment values and types. Everything works as
each one's default did. If your app needs one, please say so. The three-segment progress track stays.

**`String` and `Data` no longer conform to `FileExportContents`.** `fileExporter(isPresented:contents:…)` still takes
either, or an optional of either, directly, so no call changes. A generic function of your own that asked for a
`FileExportContents` and was given a `String` or a `Data` needs a small type that conforms, or an overload.
`Int(clamping:)` and `Int64(clamping:)` from a `Double`, which TUI had added to the standard library's types, are not
public any more: `Int(exactly:)`, or `Int(min(max(value, low), high))`, does the same for a number that isn't NaN.

**What TUI knows about particular terminals is no longer public.** `TerminalQuirks`, the Kitty graphics protocol's
messages (`KittyGraphics`' placements, transmissions and placeholders), where each capability was learned
(`TerminalCapabilities.Provenance` and `Record`), and the `TerminalClient` members that detect a terminal or repeat a
capability as a `Bool` were public, and changed whenever a terminal was measured. Read
`EnvironmentValues.terminalCapabilities` for what the terminal can do, and `TerminalClient.current.profile` for its
name. The `TerminalClient.…Support` switches an app sets are as they were.

**`String` and `Character` no longer carry TUI's own text plumbing.** More than fifty members that every string in an
app offered (cursor advances for one terminal or another, the pieces that split and pad styled text) are not public any
more. `Character.terminalWidth`, and `String`'s `strippedLength`, `stripped` and `sanitizedForTerminal`, stay.

**The API for views that draw their own cells is smaller.** `Renderable`, `Layoutable`, `BufferModifier`,
`RenderContext` and `FrameBuffer` are still public, with the members the "Drawing Your Own Views" article uses. What
only TUI's own renderer needs no longer is: `HitTestRegion`, `OpacityRegion`, `GradientFrame`, `AnimatedRunAlpha`,
`PreferenceValues`, `TerminalInput`, `ModifierKeyState`, `AnimationClock`'s arithmetic, most of `RenderContext`'s and
`FrameBuffer`'s bookkeeping, and `SingleContentWrapper` and `ContentRewrapping`. The free function
`renderToBuffer(_:context:)` and `RenderContext`'s `withChildIdentity` family go too, so a drawn view can't draw
another view inside itself: put the other view around it, or over it, with `overlay`, a stack or a `Canvas`. To get a
view as text, call `renderOnceToString`. The initialiser of `AnimatedCellRun` no longer takes `alpha:`.

**How a `Paint` is stored is no longer public.** `Paint` keeps `Paint(_:)`, which makes one of a colour,
`representative`, the colour it stands for, and `solid`, its colour where it is one. Its cases and their payload
types (`GradientPaint`, `GradientGeometry`, `MeshPaint`, `ImagePaintSource`) are TUI's own now,
so a new kind of paint can arrive without breaking a `switch`. The requirement of `ShapeStyle` that SwiftUI does not
have is spelled `_paint(in:)`, to say that it is not for an app to call. A `ShapeStyle` of your own is written with
`resolve(in:)`, as in SwiftUI. A view that draws its own cells reads `foregroundStyle?.representative`, as before.
**Tab to a control that is off screen no longer goes to the page's first control now and then.** A Tab into a lazy
stack or a scroll view whose next control had to be scrolled to could, very occasionally, leave the focus on the first
control of the page. It now always lands where it should.

**In the colour picker's swatch grids, Left and Right stop at the end of a row.** Right from a row's last swatch
used to go to the first of the next row, and Left from a first swatch to the end of the row before; now neither
moves, as in the 256-colour grid. Up and Down are as they were.

**A custom `Layout`'s subview that `placeSubviews` never places is drawn, as in SwiftUI.** It used not to exist for
the frame: nothing drawn, no `onAppear`, no focus stop. Now it is drawn in the middle of the layout's bounds, at the
size it takes for the proposal the layout itself was given, over the subviews that were placed, which is where
SwiftUI was measured to put it. A layout that hid a view by not placing it should leave the view out of its content
instead.

**A custom `Layout`'s overlapping subviews are drawn in the order of its content, as in SwiftUI.** They used to be drawn in the order
`placeSubviews` called `place`, so a layout that walked its subviews backwards stacked them the other way round from SwiftUI, and a
subview it never placed was drawn over all the rest. Now a later subview in the content is drawn over an earlier one, and takes the
clicks where they overlap, whatever order they were placed in; `zIndex` still comes first. A layout that relied on the order of its
`place` calls to choose which subview is on top should give that subview a `zIndex` instead. Tab moves through the subviews as before.
**A document can say how to recover from its own failed save.** When a `DocumentGroup` save throws an error that conforms to
Foundation's `RecoverableError` and has recovery options, the alert now shows the error's description and recovery suggestion and
offers those options as its buttons, the first on Return, with Cancel after them, in place of Save As…. Choosing one calls the
error's `attemptRecovery`, and if that answers `true` the document is saved once more, with a quit, New or Open that waited on the
save still waiting. If the error answers `false`, or the second save fails too, you get the usual alert with Save As… and Cancel.
An error with no recovery options is shown exactly as before. Useful where another file would not help, such as text the file's
encoding cannot hold: offer to convert, or to remove the characters.
**A picture that ends one cell short of the terminal's right edge no longer leaves a `?` in a diamond in the last column in Ghostty.**
A chart in a view padded by one cell is the usual case. When the picture's last cell changed, TUI wrote that cell alone, and Ghostty,
with autowrap off, gave the cell's row and column marks to the blank cell after it. A row with a picture's cell in the column before
the last is now written whole when that cell changes, as picture rows were before their cells were written one by one.

**Keys the other program left unread after a terminal hand-off are dropped.** A second Return after an editor's `:wq` used to be your
app's first key once `handOffTerminal` returned, and pressed whatever had the focus, often the button that opened the editor. The app
now discards unread input as it takes the terminal back, so a key typed ahead during the hand-off is lost too. Keys pressed while the
app starts, or comes back from a suspend, are kept as before. On Windows, input your app hadn't read is now dropped on the way out as
well, as it already was on macOS and Linux.

**After your app hands the terminal to another program, it always puts the terminal's settings back as they were.** Echo, line editing and
the rest are set again as they were handed over, when `handOffTerminal { … }` or `handOffTerminal(running:)` returns, however the other
program ended. Before, only a program started by `handOffTerminal(running:)` and killed by a signal was covered, so a closure whose editor
crashed in raw mode still left the shell without echo once the app quit. A change made on purpose meanwhile, an `stty` in a shell your
closure ran say, now lasts only until the hand-off ends.
**A `@FocusState` value no row of a lazy stack binds stops being looked for, even while the rows keep changing.** The search for the
row goes round the rows once more if they changed while it looked, and then drops the value. Before, it went round again for as long
as the rows changed, so over a list that grows on every frame (a log) it never ended, drawing a slice of rows and asking for a frame on
each pass. A row that comes to bind the value after it was dropped isn't focused; write the value again.

**A table whose customization hides every column can be given one back.** The column menu won't hide the last column showing, but an
app can stop declaring it, and a saved customization can then hide all that are left: the table drew nothing, had no title to
right-click, and ⌃K did nothing, at every launch. Its header line is now kept, and a right-click on it, or ⌃K from the keyboard, opens
the column menu with every column listed, to be shown again.

**An `EditButton` works with no `\.editMode` binding of the app's.** Every window now keeps an `EditMode` of its own and supplies its
binding in the environment, as the system's containers do on iOS: the button is enabled, a press flips Edit and Done, and a view's
`@Environment(\.editMode)` reads the mode. Before, the button was disabled and the value `nil` unless the app wrote
`.environment(\.editMode, $mode)` itself; that still works, and goes over the window's. An app that tested `editMode` for `nil` now finds
a binding. TUI's `List` and `Table` still ignore the mode: their rows are always editable, as on macOS.

**A `Stepper` with no callback for a direction has that side disabled, as SwiftUI's is.** `Stepper("Page", onIncrement: next,
onDecrement: nil)` draws its decrement arrow as a disabled stepper's, and the Left and minus keys, the wheel and a press on that arrow do
nothing. Before, each of them stepped a value nobody saw: `onEditingChanged` was called, and Undo was enabled for a step that undid
nothing. A callbacks stepper no longer records undo steps at all; what its callbacks change is the app's to record.

**Two rows whose unequal ids hash alike keep their own state however many ids an app has shown.** After 65,536 different ids of a
type of the app's own (not a string, an integer or a UUID), two such rows could swap their `@State`, focus and animations.
**A text editor can say which lines it shows, and be scrolled to one.** `.textEditorScrollPosition($position)` binds a
`TextEditorScrollPosition`: read `visibleLines` for the lines on screen, and call `scrollTo(line:)` to bring a line to the top without
moving the caret. `scrollTo(line:allowsOverscroll: true)` lets a line of the last screenful reach the top row too. Lines count from 0.
SwiftUI has no such type; it's TUI's own.

**A document app can dress its Open and Save panels.** `fileDialogMessage`, `fileDialogConfirmationLabel`, `fileDialogDefaultDirectory`,
`fileDialogBrowserOptions`, `fileExporterFilenameLabel` and the other `fileDialog` modifiers can now be written on a `DocumentGroup` scene,
where they reach the panels `DocumentGroup` shows. Before, they reached only the panels a view presented itself. SwiftUI has these
modifiers on a view only. Written in the document's content they dress the importers and exporters that content presents, and never the
group's own Open and Save panels, as in SwiftUI.

**A document can change its format where it is.** `FileDocumentConfiguration` and `ReferenceFileDocumentConfiguration` have a
`contentType` binding, and `DocumentConfiguration` a read-only one. Set it when your editor converts the document, a property list to JSON
say: the document becomes edited, and Save As… proposes the new extension. Save asks first, then writes the document beside the
original under the new extension (`settings.plist` as `settings.json`), which becomes the document's file. It asks before replacing a
file already at that name, and afterwards whether to keep the original or move it to the Trash; it never deletes it. A type your
document can't write is ignored. SwiftUI's configurations have no such property.

**`TestApp.wait(for:timeout:)` and `wait(until:timeout:)` give up after 15 seconds by default, not 60.** A test that leaned on the default
on a slow machine may now fail sooner; pass `timeout:` to give it longer.

**`ViewSize.isNaturalSize` is no longer public.** It was a hint between TUI's own containers. Nothing replaces it: a custom `Layout`
measures its subviews with `sizeThatFits(_:)` as before.

**A picker's options in a menu show and answer to their keyboard shortcuts.** `.keyboardShortcut(_:)` or `.keyboardShortcutHint(_:)` on an
option of a `Picker` inside a `Menu` or `CommandMenu` did nothing. The key now shows beside the option, chooses it, and is in the list of
shortcuts.

**`.focusable()` and `.contextMenu` on one view make one Tab stop.** There were two, in either order, with the view's keys on one and
⇧F10 on the other.

**A tint from further out survives `.palette(_:)` and a `Theme` with no tint of its own.** Inside either, a prominent button took the new
palette's accent while a progress bar and `.foregroundStyle(.tint)` kept the outer tint. They now agree: the outer tint, over the new
palette.

**Rows keep their state when their ids are equal, however the ids are written out.** A `ForEach` or `List` over ids that are your own
`Hashable` structs, sets or dictionaries could give two equal ids different rows, losing a row's `@State`, its focus and `scrollTo`. And in
a `ForEach` over `[AnyHashable]`, `5` and `"5"` no longer share a row.

**A `Group` of form rows under `.disabled`, `.foregroundStyle` or `.environment` lines up with the rows beside it.** The form took the
whole group for one plain row.

**Two views of one animated image each play their own.** Shown at the same size, they shared one player in a terminal that plays the
animation itself, so a second view that plays once could start already finished.

**A `Stepper` on an unsigned integer steps down by one.** Any decrement jumped straight to zero, or to the lower bound. A `Slider` whose
step is not a finite positive number leaves its value alone, and one with a very wide range (`-Double.greatestFiniteMagnitude...`) draws
and steps without overflow; so does a `Gauge`.

**A text field keeps its block selection when your binding refuses the deletion.**

**A split view with many small panes fits its width.** Squeezed until panes reached one cell, the panes could add up to more than the
view and run off its edge.

**A path pasted into a file panel with a line break after it is found, and a new folder's or a saved file's name loses stray line breaks
and a doubled dot before its extension.**

**`@Entry` accepts a name in backticks, a `let`, and a type spelt `Optional<T>`.**

**Moving up or down in a tab strip of several rows skips a row whose tabs are all disabled.**

**Dismissing a search whose accessories hold the only focusable controls no longer hangs.**

**Numbers that aren't numbers no longer crash a control.** NaN, infinity and sizes too big to multiply are now met calmly by keyframes and
springs, gradient stops, presentation detents, the colour picker, the gradient and tone curve editors, notification timing, `Text.Layout`,
image dimensions and PNG chunk lengths.

**The hint under a setting kept for this program fits one line in an 80-column terminal.** It wrapped, and pushed the last setting off a
24-row Settings panel.

**Escape is felt about 25 ms sooner in a terminal without the kitty keyboard protocol** (Apple Terminal, tmux). TUI wakes at the moment a
lone Escape can be told from the start of a longer key, where it used to look every 25 ms: about 65 ms from the key to the screen, from 90.

**An animated image starts playing before its last frame is decoded,** is decoded no larger than it is drawn, and two views of one share
the frames. A picture from a URL or in an `AsyncImage` is decoded at the size it is drawn too: a 12-megapixel photo in a thumbnail no
longer holds 48 MB.

**TUI sends the terminal fewer bytes for the same frame.** A move along a row is relative where that is shorter, and turning bold, italic
or an underline off no longer restates the colours.

**An app starts sooner in tmux and iTerm2.** The questions TUI asks at launch share one round trip, tmux is asked once where it was asked
five times, and its hooks are set after the first frame.

**`scrollTo` and a selection written by your code find their row in a `Table` without walking every row,** where the ids are integers
or come in order. A `Table` or `List` of wrapped rows keeps its scroll bar's sums as rows change, where it added them all up again.

**Editing one very long line stays quick with wrapping on,** and indenting many lines at once is one pass.

**A `Canvas` in a terminal that draws pictures by Sixel re-sends only the strips that changed,** where the picture has no more than 256
colours and nothing translucent. Layers, filters, blurs, shadows and clips cost less everywhere.

**Dragging where nothing can change draws nothing:** along a split view's divider past its limit, over a list that can't be reordered. A
`.help` tooltip waiting out its delay costs no frame either.

**`Toggle`, `RadioButtonGroup` and `DatePicker` are measured without being drawn,** so a stack of them is drawn once a frame, not three
times.

**The Lists and Tables article is now three:** Collection Views, the List guide and the Table guide. Built-in Settings has an article of
its own, several guides show what TUI draws as text, and the `TUIMacros` module is in the documentation.

**`Image(_:)` and `Color(_:)` no longer keep a record of every name that isn't in an asset catalogue.** An app that shows many files by
path, a file browser say, used a little more memory for each one, for good.

**A monochrome animation switched to while it was still loading settles on the right ink threshold.** It kept one measured from its
first few frames, so parts that hold still could flicker between ink and paper.

**An animated picture whose file is replaced or deleted no longer redraws the app on every frame.** Once its view had grown, each frame
tried to decode the file again.

**`RGBAImage.scaled(to:_:)` at the picture's own size returns the picture unchanged.** It cleared the colour of fully transparent
pixels, which it does at no other size.

**A program that crashes after your app hands it the terminal no longer leaves the shell without echo.** If a program started by
`handOffTerminal(running:)` is killed while it has the terminal in raw mode, the app puts the terminal's settings back as they were, so the
shell has them when the app quits.

**What your app wrote to standard error is shown when it quits, even if a picture was still loading.** On macOS it was thrown away
if the quit came while a picture was being decoded.

**An app follows the window again after it's resized while the app is suspended.** In a terminal that had been left sending resize
reports by another program, one report fixed the app's size: after ⌃Z, a resize and `fg`, it drew at the old size.

**In rxvt, Shift-Home, Shift-End, Shift-Delete and Shift with the paging keys work, and no longer swallow the key typed after them.** rxvt
sends these ending in `$`, which TUI didn't take for the end of a key, so a letter typed straight after one was lost.

**Copy and paste keep accented letters and emoji on macOS whatever locale the app was started in.** With no `LANG`, or with `LC_ALL=C`,
text copied from a field reached other apps garbled, and text with anything but ASCII in it could not be pasted in.

**A link that starts with a dash is opened as a file, never read as an option.** In Markdown your app didn't write, `[details](-aCalculator)`
made macOS's `open` start the calculator. Such a link is now passed as `./-aCalculator`.

**A terminal that reports an absurd cell size can no longer crash an app that draws pictures by Sixel.** A reported cell of more than 512
pixels either way is ignored.

**A huge `COLUMNS` or `LINES` no longer stops an app from starting.** `LINES=1000000000000` was taken as the screen's height, and the first
frame ran out of memory. A value past 10000 is now left to the terminal, as 0 is.

**A program your app hands the terminal to always gets the terminal as its standard error.** On macOS, one started by
`handOffTerminal(running:)` while a picture was still being decoded got `/dev/null` instead, for as long as it ran: a build showed no errors, and
a shell no prompt.
**A table with `.rowSelectionIndicator(.hidden)` follows `.unfocusedSelectionVisibility` and the accent.** Its selected rows kept their
old highlight when the unfocused selection was hidden or shown, or the palette's accent changed, until something else about the row moved.

**Shrinking a small sheet no longer makes it bigger.** A sheet smaller than the resize minimum (16 by 4 cells) grew to that minimum when
its Resize stop was given the key for narrower or shorter, or its edge was dragged inward. It now stays as it is.

**Keys typed right behind the Return that opens a compact `DatePicker`'s calendar go to the calendar.** Typed quickly, or over a slow
connection, Return then Down changed the field's month instead of moving a week on in the calendar; and a key behind the Return that
closes the calendar went to the calendar that was closing.

**A `NavigationSplitView` sized to its content takes the width it is proposed.** Measured in a `Grid` cell or a custom `Layout`, it laid
its columns out across the container's whole width, so its height was that of a wider split than the one drawn.

**A `List` sized to its rows beside another view counts its rows at its own width.** In a row of scroll content the list measured its rows
at the row's whole width, came out too short where they wrapped, and scrolled inside itself.

**A `ProgressView` or linear `Gauge` with a two-line caption keeps its bar beside other views.** In an `HStack`, a `Grid` cell or a custom
`Layout`, the caption was measured at the container's whole width, so the view came out a line short and the bar itself was cut.

**An app that converts a text's line endings no longer shifts the caret.** With a `TextEditor` or vertical `TextField` bound to a text
the app rewrote from CRLF to LF, or back, the caret or selection after the last line break landed a character off.

**Hiding the shown tab of a `TabView` with no selection shows its neighbour.** A tab hidden with `.hidden(true)` while it was shown sent
the tab view to its first tab, even a disabled one, and back again when the tab was unhidden. It now moves to the next tab and stays there,
as it does when the tab is removed.

**An indeterminate `ProgressView` follows a change of colour depth.** After `ColorDepth.cap` was lowered while a bar was on screen, the
bar went on drawing the frames it had built in 24-bit colour, and under `.noColor` a pulse or gradient kept pulsing where it should sweep.

**A table row whose kept text opens with an over-long SGR number no longer stops the app.** Under `.textKeepsEscapeSequences()`, a first
cell or a column title beginning with an SGR parameter of nineteen digits or more overflowed as the row was drawn.

**A resize no longer moves the focus between a confirmation dialog's buttons.** With `.dialogButtonAxis(.horizontal)`, widening or
narrowing the terminal so the buttons went from a column to a row, or back, left the focus on a different button with nothing pressed.

**An `HSplitView` sized to its content is as tall as its panes are drawn.** In a `ScrollView` or under `.fixedSize`, the split counted
each pane's lines as if the pane had the whole width, so text that wrapped in its pane was cut and could not be scrolled to. An inspector
sized to its content had the same fault.

**A lazy grid with a capped flexible track is drawn at the widths it was measured at.** With `[GridItem(.flexible()),
GridItem(.flexible(maximum: 12))]` the first column was drawn narrower than it was measured, so its text wrapped and the grid's last rows
were lost. `LazyHGrid` rows had the same fault.

**A radio option's long label wraps beside its mark.** The label was wrapped at the group's whole width and then pushed right by the
mark, so each line that reached the last two cells (four in ASCII) lost its end with no ellipsis. It now wraps in the room the mark
leaves, as a `Toggle`'s label does.

**An attributed `TextEditor` over a text with more than one kind of line break no longer loses a break.** Return at the end of a line
ended by a line feed, in a text that also has lone carriage returns, was missing from the value the binding was handed; the editor then
drew the lines after it a character out and could stop the app reading past the value's end. The first edit still makes every break the
text's one kind.

**A double-click leaves a single-selection row selected.** In a `List` or `Table` with an optional selection, the second click of a
double-click cleared what the first had selected, and a double-click that ran the row's primary action left the opened row unselected.
A double-click is now one gesture: the row ends selected, as on macOS. A second, separate click on the selected row still clears it.
A `Table`'s double-click now also holds the input behind its primary action until the next frame, as a `List`'s does.

**Row modifiers reach the plain rows inside a `DisclosureTableRow` again.** `.contextMenu`, `.selectionDisabled`, `.draggable`,
`.dropDestination`, `.itemProvider` and `.onHover` on the rows of a disclosure row that held no nested disclosure row were dropped.

**A table of a tree no longer draws its first column's text raw.** `Table(_:children:)` drew the first column's strings without the
sanitising every other cell gets, so an escape sequence in a name (a file's, say) reached the terminal. The column also missed
`TUI_PLAIN_TEXT=transliterate` and the wrapping of a plain `Text` at a line limit above one. It now takes the same steps as every other cell.
**A status bar item of your own type runs again on each repeat of a held key,** as a `StatusBarItem` does. It ran once, in terminals that
report key repeats.

**A container's tooltip goes when the pointer moves onto a view inside it that has help of its own.** It stayed up, over the wrong view,
until the inner tooltip was due.

**A scroll view with `.palette(_:)` or `.tint(_:)` on it lays out as one without.** Under a header in a column it was measured in the whole
height and drawn in what the header left, which wrapped a row and cost the last one.

**A line separator or a paragraph separator in text breaks the line.** U+2028 and U+2029 were sent to the terminal as they were, and
terminals draw them differently. A `Text` now breaks at each as at a line feed, and a single-line row shows a space.

**Text from data can't reorder itself on screen.** The Unicode controls that override the direction of text (U+202A to U+202E, U+2066 to
U+2069) are removed from everything TUI draws, so a file whose name has one in it can no longer show its letters in another order, an `.exe` reading as a `.pdf`.

**A custom `Layout` is asked its ideal width with no width proposed, as in SwiftUI.** `ViewThatFits` and `.fixedSize()` proposed the whole
space, so a layout that answers `proposal.width ?? itsIdeal` never fitted a `ViewThatFits` and wasn't shrunk by `.fixedSize()`.

**`.focused(_:equals:)` works on a component that has a `@FocusState` of its own inside.** The outer binding was ignored: it never read
`true`, and setting it moved nothing. Both now follow the one control.

**Setting a `@FocusState` to a row far down a lazy stack works while the stack's rows are changing.** The search for the row began again
whenever a row was added or removed, so in a list that grows steadily it never arrived.

**A checkbox in the ASCII character set is as wide as it's drawn.** `[x] Label` was measured four cells wider than it is, which left a gap
after it in a row and wrapped a label that fitted.

**A shape behind a view animates.** In `.background(.teal, in: RoundedRectangle(cornerRadius: radius))`, a `radius` changed inside
`withAnimation` jumped to its new value; it moves now, as the same shape on its own does.

**`scrollTo`, `.scrollPosition(id:)` and a row anchor find the rows of a `ForEach` whose ids are `AnyHashable`.** They found none. And the
ids `5` and `"5"` are different rows everywhere, in a row of several views too. One thing to check in your app: a number no longer finds a row
whose id is the same digits as a `String`, as it doesn't in SwiftUI. Ask for `"5"`.

**A row whose id is a NaN keeps its state.** An id that isn't equal to itself, a `Double.nan` or a value holding one, was given a new identity
every time it was asked for, so the row lost its `@State` each frame.

**A settings file that can't be read is replaced only once its replacement is safely written.** TUI set a damaged file aside and then wrote
a new one; if that write failed (a full disk, say) there was no file left, and the next save wrote only what had changed since. Now the new
file is written first, and a file that merely couldn't be opened is left alone.

**Every active quit warning is listed, wherever it's written.** A `.quitWarning(_:isActive:)` on a view replaced the warnings of the views
inside it, so an inactive one round an active one silenced it, and of two active ones only the outer was named. Each now adds its own.

**You can open a menu or a pop-up picker from code.** `Menu` and `Picker` take an optional `isPresented:` binding, just before `content:`:
`Menu("Actions", isPresented: $isShowingActions) { … }` and `Picker("Theme", selection: $theme, isPresented: $isChoosingTheme) { … }`. Set it
to `true` and the menu opens with the keyboard, wherever the focus is, even in a text field; choosing an item or pressing Escape sets it back to
`false`. It opens that one menu or picker, not the submenus in it. SwiftUI has no such parameter, and code written without it behaves as before.

**You can select and copy a notification's text.** Drag over it, double-click a word, or press F6 to move to the notification and ⌃C to copy
the whole message. It stays up while its text is selected. A click on it does what it did, and ⌃C is still your app's own while no
notification has the focus.

**A status bar item can be on or off, and any item can be disabled.** `StatusBarItem(shortcut: "w", label: "wrap", isOn: $wrapsLines)` draws
its state as a menu's toggle does, `W ■ wrap` or `W □ wrap`, and its key or a click flips it. `.disabled(_:)` on any item dims it: it still shows
its state, and its key and a click do nothing. The Status Bar article has examples.

**The list of shortcuts names each command once, with all its keys.** What Tab and F7 both do was two rows, `⇥  Next Control` and `F7  Next
Control`. It's now one, `⇥ | F7  Next Control`, the main key first and the dividers dimmer than the keys. So are a command given two
shortcuts, and a status bar item such as `c|C`. Two different commands that happen to have the same name keep a row each.

**In a menu with a toggle or a picker's choices in it, every label starts in the same column.** An item with no mark was drawn from the
menu's edge, so its label sat to the left of the toggles' beside it. It's now set in by the width of the mark, in every kind of menu, as macOS
does. A menu with no marks in it looks as it did.

**A view inside `.userResizable` is drawn again only when it changes.** A layout that measured the resizable view had all of its content
drawn to do it, `.equatable()` views that hadn't changed included, so a game's board was painted whole whenever anything beside it moved.

**`drawPixels(_:width:height:in:)` costs less.** Which of the bitmap's pixels each of the canvas's shows is worked out once a column and
a row, not once a pixel, unless something turns the bitmap. A frame of one full-window bitmap, in a terminal that shows pictures, takes
two fifths less time. Any upright rectangle a `Canvas` fills costs less too: a board of small sprites, in half blocks, takes half the time.
A picture with clear cells in it, which show what is behind, costs less too.

**An underline, a strike or a background is as long as its words.** In a `Text` of several lines, centred or set to the right, it ran
on over the blanks beside each shorter line, as wide as the longest.

**An app starts sooner in a terminal that answers no questions.** At launch, each question TUI asked it waited half a second in turn, over
two seconds in all. TUI now gives up at the first.

**TUI now asks your terminal which one it is, and believes the answer.** It used to believe `TERM_PROGRAM` first, which a terminal that sets
none passes on from the one it was started in. So kitty or Alacritty started from Apple Terminal, iTerm2, Ghostty or a tmux pane was drawn for
as that other terminal, and emoji and borders came out of line. A program reached by ssh from a tmux pane now knows it's in tmux, too.
`TUI_TERM_PROGRAM` still beats everything (but tmux), and TUI no longer sets it for the programs your app starts. The question costs one round
trip to the terminal at launch.

**Scroll bars show whenever there's more than fits.** They sit beside the content, in a column (or a row) of their own, in every scroll view,
list, table and editor. Before, one was drawn over the content while the pointer was over it, and beside it only while the focus was in
the view. Your content is one column narrower where it scrolls. For the old way, write `.scrollIndicatorPlacement(.overContent)`, or choose On
Hover or Focus for Show Scroll Bars in Settings.

**Edit ▸ Cut, Copy and Paste no longer run your app's own command on ⌃X, ⌃C or ⌃V.** Where the focused view took none of them, the key
went on to your shortcuts and `onKeyPress` handlers: an app that clears something on ⌃X had it cleared by Cut. As on macOS, they're now for
the focused view and the selection on the screen alone. If Copy in your app is a button with `.keyboardShortcut("c")`, put it in the menu with
`CommandGroup(replacing: .pasteboard)`.

**A text editor shows a long document with an accent or a dash in it as quickly as one without.** One character that isn't ASCII made
it index the whole text, and make every line of it, before the first frame. Its find bar no longer does the first either.

**A long list in sections draws about as fast as one without them.** A `List` of `Section`s made something for every row of every section each
time it drew, on screen or not: with 9,000 rows, a frame took 40 times as long as a single `ForEach` of them. It now makes the rows it
draws, where a section's whole content is a `ForEach` of one view an element, and the list has no selection or its selection is of the
`ForEach`'s ids.

**A file panel shows a large folder sooner.** It wrote out the size and date of every file before it showed the first; now it does the
rows on screen.

**On a Mac, a page of pictures loads several at a time.** They were decoded one after another, however many cores there were.

**⇧→ and ⇧← scroll the scroll view around the focus sideways.** They do it where the focused view has no use for them, as Page Down scrolls it
down. In a flat table laid out wider than its `ScrollView`, ⇧→ moved the focus out of the table; in a hierarchical one it did nothing.

**A button in a `ForEach` stays out of the focus when it's hidden, or has `.focusable(false)`.** It took the focus from its second frame,
though nothing showed it: Return pressed it, Tab stopped at it, and the app drew frame after frame.

**Rows that aren't together can be selected from the keyboard under `.selectionFollowsCursor()`.** Press ⌃V for extend mode, then Space: the
arrows move only the cursor, and Space adds its row or takes it away. It needed an ⌥-click before.

**A `Slider` or a `Stepper` no longer changes a value just by being shown.** One outside the range was written back as the nearest bound, so a
position restored before its duration was known was lost. Now, as in SwiftUI, only moving the control changes it, starting from that bound.

**⇧→ and ⇧← no longer leave a table that scrolls sideways.** One press past its last or first column moved the focus to the view beside it.

**Text in a sheet, a full-screen cover or an alert can be selected and copied.** Drag over it and press ⌃C, or right-click the highlight for
Copy, as on a page. A drag there used to select nothing.

**A save panel's Format menu offers only the types a file name can say.** `UTType.data` has no extension, so choosing it did nothing.
Where that leaves one type, there's no menu.

**Typing works where a text binding opens a transaction.** With a `withAnimation` or `withTransaction` in the setter, a `TextEditor`'s
caret jumped ahead, so "abc" typed at the start of "First" read "aFbic…", and Backspace in a `TextField` took the wrong characters.

**A `TextEditor` that doesn't wrap has a horizontal scroll bar.** With `.textEditorWrapsLines(false)`, a line wider than the editor brings
one, on the last row, so there's a row less for text. Click it, drag it, or scroll sideways or with ⇧ held; the caret stays put until you
type. `.scrollIndicators(.hidden, axes: .horizontal)` hides it. It goes by the widest line shown so far, so its thumb can get shorter as you
scroll down.

**A `TextEditor` keeps its selection when you press a key it has no use for.** F10, which opens the menu bar, Escape, Tab, and ⌃ or ⌥ with a
letter that does nothing all used to drop it. So did ⌃Y with nothing to put back.

**Empty help shows no tooltip.** `.help("")` drew an empty box under the pointer.

**Two notifications no longer cover each other.** In a window under 122 columns, one in the middle of an edge and one in its corner
overlapped, and the second hid the first's words and buttons. Now the one posted first keeps its place, and the other goes beyond it or
waits for room.

**A `TabView` without a `selection:` stays on its tab when one before it is closed.** It kept the choice as a place, so with A, B and C,
and B shown, closing A showed C.

**The menus no longer name F1 or F5 for TUI's own items where the app has the key.** An app with its own help on F1 saw F1 twice in its
Help menu, once beside Keyboard Shortcuts.

**A focused button toggle that is on is one colour throughout.** Its face is already the accent, so the focus shows in reverse video, which
lit the blank cells round its words and left the words dark. A file panel's Hide Preview button was one, and so was any focused button
whose label isn't in the page's text colour, wherever focus is shown without colour.

**A status bar an app has emptied stays away under a sheet.** With the status bar's system items turned off, it came
back for the sheet's "⎋ dismiss". Escape still closes the sheet. A bar whose items are all kept out of view (`displayInStatusBar: false`)
no longer takes a line either.

**A `List` under `.fixedSize` is as tall as its rows.** It took one line for each, so with a row of two lines it scrolled, its last row
out of view.

**An app can add items to a table's menus for the column that was clicked.** `.tableColumnMenu(forSelectionType:menu:)` puts them in a
title's menu, between Hide and the list of columns, and in a row's menu, after the app's own. The closure gets the rows and the column's
`customizationID`. A table with no `columnCustomization` opens a menu of these items alone.

**A menu item can copy a picture.** `\.copyToClipboard` takes an `RGBAImage` as well as text, and copies it as PNG, with text to stand
in for it if you give some. Few terminals take a picture, so `copiesPictures` says whether this one does: hide or disable the item where it's
`false`. In a test, `TestApp.copiedPicture` is what was copied.

**An edit to one row of a `LazyVStack` no longer draws the others again.** With the focus beside a stack of rows that
have nothing to focus, every change to its data drew all of them, to look for one Tab could stop at. Now only the rows that changed are
looked at, a log that drops its oldest line for each new one included.

**The search field's ✗ has a blank cell after it,** and no longer sits against the edge of the window.

**An empty search field keeps its scopes while a menu is open.** Opening a menu, or a sheet, ended the search behind it, so the scopes went
and then came back.

**← and → among a dialog's buttons go to the button on that side.** In a confirmation dialog with its buttons side by side they went the
other way.

**A table's horizontal scroll bar stays while the pointer is over it.** Shown for the pointer, it hid as the pointer reached it, and
flickered there.

**A menu bar too narrow for its menus puts the rest in one last menu, "More »".** They're its submenus, with their
shortcuts, checks and dividers, and in a very narrow terminal every menu is in it, as "Menu »". The arrows walk into it,
and ⌥ and a hidden menu's letter open that menu there. The row used to scroll instead, between a « and a » that were
easy to miss.

**The F1 list names every key TUI answers.** It now has F7 and ⇧F7 beside Tab and ⇧⇥, and ⇧F10 where the focused view has
a contextual menu, ⇞ and ⇟ on a page that scrolls, ⇧← and ⇧→ in a table too wide for its place, F6 while a notification is up, and Escape, undo, redo, ⌃Z's suspend
and the quit key where nothing else on the screen names them. Tab isn't listed while the focused view keeps it.

**A disabled menu item keeps its keyboard shortcut in view.** The key is dimmed with the rest of the row, as on macOS, where it used
to vanish. It still does nothing, and F1 doesn't list it. A `ButtonStyle` of your own sees it too: a disabled button's
`configuration.keyboardShortcut` was always `nil`, and is now its shortcut.

**The Help menu mentions tooltips only in an app that has them.** Show Tooltips and Show All Tooltips appear once the app has
shown a view with `.help(_:)`, and stay. While tooltips are off, the switch to turn them back on is always there.

**View ▸ Output… is now View ▸ Message Log….** The old name could be read as something the menu would do. The sheet's
title and the notification's Show Log button follow.

**The settings panel has many more settings.** The text cursor's shape, animation and speed; how fast the focus breathes; when scroll bars
show, how wide they are, what a click in one does, and their arrows; how far the mouse wheel scrolls; the double-click and
spring-loading times; when and where tooltips show; pictures, links, the alert sound and desktop notifications. Each takes
effect at once, and is kept for the app or for every TUI app, as the others are. The panel has two new tabs for them, Input
and Scrolling, and the View menu a submenu for each group. Breathing Focus, Spell Out Keys, Focus Follows Pointer and
Arrows Follow Layout moved there from the View tab. *TUI's Own Settings* in the documentation lists them all.

**An app can leave out a setting that doesn't suit it**, with `.builtInSettings(excluding: [.palette])` on a scene. The setting
isn't in the panel or the View menu, and what someone saved for it isn't used in that app.

**A view inside `.keepsStateWhileHidden()` has its `.defaultFocus` again each time it comes back.** Its default counted as used for as long as
its state was kept, so a menu whose pages come and go put the cursor back at the top, not on the entry you left from.

**A table of styled cells draws faster.** The place of a cell's row was worked out again for each of its cells, which was slow for
a row whose `id` is an enum or a struct. It's now worked out once a row: a process list of forty rows and eight styled columns
costs 30% less to draw.

**A view that fades in and out for ever costs far less.** The frames of its fade were made afresh each time anything on the
page was drawn, such as a clock beside it. They're now kept while the view is the same, and take a third less time to
make when it isn't.

**A repeating fade holds each of its steps.** Part way through a step it could show the next one's value, if something else on
the page was drawn then.

**A focused button costs less to draw.** Its label was drawn seventeen times for one breath, and is now drawn once for each of its nine
colours.

**A menu bar costs less to draw.** Its titles and closed menus were laid out afresh every frame, most of it for nothing: a page with
a full menu bar costs 9% less.

**A canvas and a sheet draw faster.** A `Canvas` that fills its cells one by one costs 18% less a frame, and a page dimmed behind a
sheet 4% less: their rows are now read and written as bytes.

**Moving the pointer over views that look the same with it over them draws nothing.** Each edge the pointer crossed, between one
tappable row and the next, or into a list or a split view's pane, drew a whole frame. A view now draws for the pointer coming and
going only where it says that it changed something, as it already did for a move inside it. In an `onMouseEvent(_:)` action
of your own, return `true` for `.entered` or `.exited` if you changed what is drawn without writing to `@State` or
an `@Observable` object, which ask for a frame of their own.

**A split view with a bordered list or table beside its divider draws faster.** To draw the divider into the border, each of the
pane's rows was taken apart whole, twice. Only the cell at the edge is read now, and once: a pointer moving over a list
beside a table costs half what it did.

**Lists scroll with far less output in Ghostty.** There a list draws a thin line between its rows, and while one showed, no
rows on the screen could be moved by the terminal: every row was sent again. The lines now move with their rows.

**An app's own `\.openURL` no longer has everything below it drawn again every frame.** A handler can't be compared, so
under one TUI kept nothing it had drawn: a window at rest cost up to 25 ms a frame, and now a few hundredths. A link
still runs the latest handler.

**Text over a clear or see-through background draws in about half the time.** A view measured by a `GeometryReader` behind it,
or text over a translucent colour, had each word laid down by itself. A row's words now go down together.

**A short picture that changes sends only what changed.** A picture, canvas or track up to four rows tall was sent whole at
every change, where a terminal edits pictures in place, as Ghostty does. A board drawn in bands that short sends a
fifteenth of the bytes.

**A long styled paragraph draws several times faster.** A wrapped `Text` of an attributed string, or of Markdown, took the
square of its length to draw: 2,000 characters now take 1.8 ms where they took 13.6.

**A sheet over a picture opens sooner.** The dimmed copy of each picture behind it is worked out from a table, in a
twentieth of the time for its linear-light step.

**New: `@Environment(\.eventClock)`, the clock an app's input arrives on.** An app that times the pause between two keys, as
type select does, reads `eventClock.now` at each. A `TestApp` moves it only with `advance(by:)`, so such a test no longer
depends on how fast its machine draws.

**A label a little too long for its row in a grouped form wraps, rather than losing its last word.** Where the label fitted
the row but not beside its control, a toggle's box or a value, the row was given one line and the label ended in "…".

**A control's label that only just fits keeps the space between it and its control.** A slider's, a stepper's, a
picker's or a `LabeledContent`'s label that took every cell beside its control was drawn right up against it. It wraps now.

**A long lazy stack in which no row shows anything takes no room.** Past 256 rows, it was a line tall for each, so a
scroll view that opens at its end showed blank lines in place of what was above or below the stack.

**A long lazy stack whose last rows show nothing ends at the last one that does.** Past 256 rows, it could be scrolled on
to blank lines: the gap below that row, and a line for each row after it.

**Borders and faint text show on a terminal of sixteen colours.** A palette's dim colours could each round to its page's:
Homebrew's borders were black on black, and Silver Aerogel's accent the grey of its page. They take the nearest colour
that shows.

**An aspect ratio on a stack leaves the pictures in it alone,** as in SwiftUI. `.scaledToFit()` on a card also kept every
resizable image inside it from filling its own frame.

**A `TimelineView` on a schedule of your own shows every entry in turn.** One that counts from the date it is given
started again at each draw, so it never got past its second entry, and never stopped.

**A number in a notification's, a status bar item's or a badge's words is written as the scene's locale writes it,** where
the scene states one at its root. The words followed it already, and the numbers followed the process's.

**A long label over a progress bar or a gauge ends in an ellipsis, and a label of two views shows both.** Only the first
row of either was drawn, with no sign that there was more.

**A file panel lists what is in a folder that is a symbolic link,** on macOS and Linux. The link opened onto nothing.

**Undo no longer brings back an edit that was cancelled.** Cancel in the colour, gradient, tone curve and channel curve
editors restored the value, but left the edits to be undone. They now go with it. After Done they can be undone as
before.

**`.selectionDisabled()` disables an option of a `Picker`**, in every style, as in SwiftUI. It only dimmed the option, which
could still be chosen. The arrows and typing now pass over it, and a click on it does nothing.

**The highlight in an open `Picker` stays on its option when the options change.** If one was added above it, Return chose
its neighbour.

**A half-typed year no longer changes the date.** Typing "20" into a `DatePicker`'s year and moving on left the year 20.
The digits show as they're typed, and the date changes once, when the year is whole.

**A graphical `DatePicker` stays on its month when its time zone or calendar changes.** Moving to a time zone behind the
last turned it back a month, away from the selected day.

**Opening a folder in a file panel's list takes less time where there are many folders.** Each one opened cost some work
for every folder listed.

**A long label in a grouped form no longer pushes its control off the row.** In a narrow window, a toggle's box, a value
or a text field beside one was cut off or missing. The label now wraps, and the control keeps the room it needs.

**The gradient editor's recents keep each stop's opacity**, and a gradient applied again moves to the front instead of
being listed twice. A gradient whose stops weren't at round positions, such as four even ones, was added on every Done.

**Settings are kept in one place when `XDG_CONFIG_HOME` isn't a full path.** On Linux, a value such as `config` was
followed from the folder the app was started in, which gave it different settings in each. It's now ignored, as the
XDG specification asks, and `~/.config` used.

**A timer or stopwatch with a precision between a tenth of a second and a second shows whole seconds**, as SwiftUI's
does. With a `maxPrecision` of `.milliseconds(250)` it showed a tenths digit that skipped about. A precision such as
50 ms, which shows tenths, now goes through every one of them.

**Serbian in Latin letters is read as that.** `LANG=sr_RS@latin` gave Serbian's Cyrillic, for the months and for which
of an app's strings were read. TUI now reads the script a locale's name gives after its `@`.

**An app's Norwegian strings are found under either of Norwegian's codes.** `no.lproj` is read where the language is
`nb`, and `nb.lproj` where it's `no`. The same goes for Hebrew, Indonesian and Filipino under their old codes, `iw`,
`in` and `tl`, and for strings an app registers.

**A button with a label of two rows or more has unbroken sides,** and a line break in a button's title is one, not a
space.

**A subview that a custom `Layout` places twice is drawn once, where it was placed last,** as in SwiftUI. It was drawn in
both places.

**A canvas layer drawn with `.destinationIn` cuts what is there to its shape,** as in SwiftUI. What lay outside the layer
stayed, and so it did for `.copy`, `.sourceIn`, `.sourceOut`, `.destinationAtop` and `.clear`.

**A character typed with Alt and the number pad is read on Windows.** The classic console gives it as Alt is let go of,
and that was dropped.

**Warp, Ghostty and iTerm2 are known over ssh by what they answer,** and drawn for as they are on the same machine. They
were treated as unknown terminals, so rows with some symbols and emoji were out of line.

**An app run over ssh from a tmux pane in iTerm2 no longer draws for iTerm2.** Rows with an emoji such as ❤️ were a cell
out, and `requestAttention(_:)` did nothing.

**A terminal started from kitty's shell is no longer taken for kitty when text is copied.** The app could say "Copied"
where the terminal had ignored it.

**Up on the first line of an editor that doesn't wrap goes to the start of the text, and Down on the last to its end,** as
in one that does. Neither did anything, so ⇧↓ couldn't select the rest of the last line.

**A see-through picture is drawn again when the page's background changes,** in a terminal that draws pictures by Sixel.
It kept a halo of the old background's colour.

**A quick click on a slider's or a stepper's arrow changes the value before editing ends.** An app that saved the value
as editing ended could save the old one.

**A large paste into an app that has stalled no longer takes a whole core,** and ⌃\ after it still quits the app. The
watch for the quit key stopped reading at 64 KiB and went round without a pause.

**Clicks land where they are made after a resize, where the pointer's place is reported in pixels.** A resize at the
wrong moment left pixels read as cells until the next one.

**Pasting a large picture takes time in proportion to its size,** in a terminal with kitty's paste events. Everything
received so far was copied again for each packet.

**Option-[ typed while an app starts leaves the terminal's answers readable.** The terminal went unidentified for the
session, without its corrections.

**A key read by the quit-key watch at the wrong moment is no longer taken for the end of input.** From then on the app
heard a key only when something else woke it.

**A palette or a border style chosen with its key stays when another program changes a different setting for all
programs.** It went back to the default.

**Tangut, Khitan, Nushu, old kana and the newest CJK ideographs take two cells,** as Unicode gives them. They measured
one, and pushed what followed them along the row.

**Text after an escape sequence that ends in a doubled Escape is shown.** A stray Escape before a title's or a link's
terminator hid the rest of the string.

**⌃⇧, ⌘⇧ and ⌥⇧ shortcuts work on a Russian, Greek or other non-Latin layout,** in a terminal with the kitty keyboard
protocol: ⌃⇧Я is ⌃⇧Z, as ⌃С is ⌃C.

**A view moved by `.offset` or `.position` and wider than its space keeps its width in its stack.** The stack was laid out
as if the view had none, and what was beside it jumped sideways.

**Borders show under the Terminal palette in Solarized Dark.** They were drawn in bright black, which is that theme's
page colour. They take the faintest text tier's colour there.

**A view an `if` shows inside a `Group` with a modifier fades in once.** It faded twice over, and was too faint part-way.

**`withAnimation`'s completion waits for a view an `if` shows to fade in.** With nothing else moving it ran at once.

**A spinner on a translucent panel over a picture keeps the picture behind it as it turns,** in a terminal that shows
pictures. It flickered to the page's colour between frames.

**`.statusBarSystemItems(…)` holds while its view is on screen.** Written on one page, it went on holding on every page
after it.

**On Linux and Windows an undo step doesn't keep its target alive,** as on a Mac, so a closed document goes, and its steps
with it. On a Mac, undoing a change made to a list's row as it is edited can't read a target that has gone.

**A bound scroll position names the top row as soon as Tab scrolls the view,** not at the next key. And a `GeometryReader`
in narrow content aligned to the centre or the end of a sideways scroll view no longer has it drawn twice a frame.

**A tinted picture stays on screen after a fade over it,** in a terminal that shows pictures. A longer fade could leave it
blank.

**A container that shows a changing subview in one place forgets those it no longer shows.** One showing the last entry of
a log remembered every entry, and grew slower at each change.

**A row of a `List` or `Table` moved again part-way through a glide goes on from where it is,** where it jumped. And an
`if`/`else` in a row of a `ForEach` fades in each time it is shown, not only the first.

**`requestAttention` reads its message in the view's own `\.locale`,** as a `Text` there does.

**A `TestApp` draws after a mouse event only when a running app would:** when something took it or asked for a frame. A
test could pass on a change that the app itself never shows.

**A toast posted as its window goes is shown when the window goes because the app stopped declaring it,** as it is when
the window is closed.

**In tmux, attaching a terminal that shows no progress bar redraws at once,** so an app that draws its own there brings it
back.

**A filled button or a selected row on a material over a picture keeps its fill,** in a terminal that shows pictures; the
picture showed through instead. And where one translucent panel is on another, both tint the picture.

**`Font.resolve(in:)` says what the text draws where a light or medium weight is set round a bold,** where it said
bold.

**A character two cells wide in a `Canvas` stays inside a clip, and goes when either half of it is painted over.** Only
its first cell counted.

**A picture that finishes loading in a `Canvas` leaves the ones after it as they were,** where they went back to loading.
And one still loading, drawn at its own size, draws nothing, as the documentation says.

**A text cut at its head or middle keeps its styles, links and custom attributes on the right words.** In
`…report.txt`, letters could take the look of the folder that was cut, and a `TextRenderer` found no attributes at all.

**A link of several styles is one link,** as in an `AttributedString` with a bold word in a link's. Tab stops on it once,
all its words breathe, its menu copies them all, and `.linkDisplay` writes its URL once. It was a link for each style.

**A toggle's label keeps everything it draws.** A spinner in one turns, a click on a link in one follows it, and a
translucent colour or a floating view in one shows, in the default, checkbox and switch styles.

**Text with `.textKeepsEscapeSequences()` that holds Chinese, Japanese or emoji wraps where its letters do,** where each
colour code took the room of its own letters.

**A `ContentUnavailableView` fills the width it is offered, as in SwiftUI,** so it is centred in a frame or a stack that
centres what it holds, where it was drawn right of the centre.

**A plain list's title is cut to the list,** where a longer one ran out of it and pushed what is beside the list to the
right on that row.

**`.textScale(.secondary)` reaches every word of a text that holds styled ones,** where words with a style or a font of
their own were drawn at full strength.

**A focus section's status bar items stay, and their keys work, while the focus is in a section inside it,** such as a
group of buttons in a split view's column. And `.statusBarItems` written after `.focusSection`, as the guide writes it,
declares the section's items, where it declared the page's.

**`onScrollGeometryChange`, `onScrollPhaseChange` and `onScrollTargetVisibilityChange` follow a scroll view put in
another's place,** where they could stop for good on a page with a live timeline.

**A large paste of text that isn't ASCII no longer leaves a chunk of a few bytes at its end,** which made the next edits
there a little slower.

**A `.background` or an `.overlay` on a view that shows nothing draws nothing,** as on an `EmptyView` and as in SwiftUI.
On a view whose body is an `if` that was false, a filling background covered the room left on the page.

**A status bar item of an app's own type runs.** Its key and a click on it call `execute()`, as `StatusBarItemProtocol`
says; only a `StatusBarItem`'s did. Whether it does anything is its `hasAction`, by default whether it has a `triggerKey`.

**A change made after an undo is a step of its own.** One that joined the run before it left the undone step's redo in
place, and Redo then brought back a value from before the change.

**The corner between two scrollbars is as wide as the vertical one under `.scrollbarWidth(2)`,** where a cell of what is
behind showed in it.

**A `.frame(width:)` that goes from `nil` to a width, or back, inside an animation is there at once,** where the view
shrank to nothing first and grew from there.

**A text beside a `.safeAreaInset(edge: .leading)` or `.trailing` keeps its last line in a row,** where it was measured
as wide as it would be without the inset.

**A popover opens on the other side of its control where the side it was asked for has no room,** where one with an
`arrowEdge` of `.top`, `.leading` or `.trailing` was pushed back over the control. One attached to a `.point` opens at
that point, not at the edge of the whole view.

**A faded word or a spinner in a view that slides in or out is faded, and spins, where it is,** rather than where it will
land.

**An `AsyncImage` of a local animated picture plays,** as `Image` of the same file does. And the image cache keeps the
pixels of a `file:` URL's picture, where each view that had shown one kept its own.

**A GIF's first frame is clear where it draws nothing, on Linux and Windows too.** Those pixels had the file's background
colour, with its red and blue exchanged.

**A tiny image file that declares a huge canvas can't take gigabytes to play.** An animation larger than an 8K screen
stays a still picture. And decoding any picture on a Mac takes half the memory at its peak.

**A picture shown through a symbolic link follows the file it leads to.** The link's own size and date were asked for, so
the old picture stayed after the file was written again. And a file written while it is being decoded no longer leaves its
old pixels in the image cache as the new file's.

**`.preference(key:value:)` replaces what the views inside it set for the same key**, and so does
`.anchorPreference(key:value:transform:)`, as in SwiftUI. The value inside won, or the two were added together; so with
two `.navigationTitle(_:)`s on a pushed screen, the bar now shows the outer one, as the window's title does.

**An object a `@State` held goes as soon as the state is given another value,** where it lived on until some body read
the state again, which may be never once the state is `nil`.

**A view follows a model that only the `App`'s own body reads.** With `.environment(session.document)` in the app's
body, rows went on showing the old document after `session.document` was given another, and a closure that captured a
model's value in the app's body went on returning the old one.

**`dismiss()` in a button on a screen that `NavigationLink { … }` pushed goes back,** where it could close the window.

**A tap on a view that can be dragged is a tap.** `.onTapGesture` beside `.draggable(_:)` never ran, and neither did a
tap or a list row behind a draggable view that watches for the pointer. And with several buttons in a draggable view, the
one under the pointer lights up, where the first one reached stayed lit.

**Holding a combined gesture still no longer redraws the page at every frame.** With `updating(_:body:)` on two gestures
combined, the closure ran, and asked for a frame, for as long as the button was down.

**A gesture that asks for modifier keys hears every press made with them.** One made after a press without them could
be missed.

**A button held down lets go when the terminal never says it was released,** as happens when that is outside the window,
or as the app is suspended. A repeating button, or a stepper's or slider's arrow, went on repeating for good; a plain one
stayed drawn pressed, and a gesture stayed under way. The next click ends it now, and so does suspending the app or
opening another program from it. Those also put out whatever the pointer was over, which stayed lit until it moved.

**A slider's thumb goes all the way when you flick it past the end of the track.** It stopped at the last place on the
track the terminal had reported. And a press that slips off an arrow onto the track no longer throws the value there.

**Closing the only window and opening another in the same action no longer quits the app,** as a welcome window does
when it hands over to the main one.

**On Linux and Windows, a document whose name is over 217 bytes long can be saved.** It opened, and every save failed.

**Two running copies of an app no longer lose each other's settings.** Where settings are kept in a JSON file, two copies
saving at the same moment could lose one's, and one left running for a month dropped the scene state of every window
opened since. And a `StorageDiagnostics.onFailure` handler may now read settings, open a store or try the save again: any
of these could end the app.

**Several controls can share one `@FocusState` value,** as two fields bound to one `Bool` do. The state is true while any
of them has the focus, and setting it to false takes the focus from whichever has it. Only the last control counted. And
a field whose focus the app took away with `focused = nil` no longer gets it back as a later sheet closes.

**A gradient given to a `Canvas` as a style follows the context when it is moved or turned.** It was laid out in the
wrong place.

**A `Canvas` layer inside another covers the text the outer one drew before it,** and painting with the
`destinationOver` or `destinationIn` blend mode leaves the text it goes beneath.

**In a stack too small for its views, the one with the highest `layoutPriority` stays.** It was the first to go, and
where the gaps alone filled the stack, nothing was drawn at all.

**`.mask` by emoji, or by Chinese, Japanese or Korean text, keeps the whole of each character.** Every other column was
cut out.

**Frosted glass over a picture and Chinese, Japanese or Korean text has no gaps in it.** Each character's second cell
was blurred as bare page.

**Pictures with clear parts look right under other views.** A blur no longer gives them a dark rim, text over a clear
part stands on the page and not on black, and a translucent colour or material covers the clear parts as it does the page
beside them. Behind a sheet, the background to the right of a picture is dimmed as the background to its left is.

**A picture with a clear background has no dark fringe in a Sixel terminal,** nor drawn in half blocks. Made smaller, its
clear pixels lent their black to its edges.

**Return presses the default button of a sheet opened from a sheet that leaves the page live.** The first sheet's own
default button, drawn later, had taken the key.

**Help and `.onHover` on a view and on another of the same size inside it no longer change places at each frame.** The
tooltip shown was one or the other by the number of frames drawn, and a view could hear the pointer leave that hadn't.

**`ScrollPosition.viewID` names the row on screen after `scrollTo(id:)` and a small scroll.** It went back to the row
shown before the jump until another row reached the top.

**A tall control holds still in a scroll view with a centred follow margin.** Each key it took moved the page a line or
more, down and then up again. And Tab during an animated sideways scroll ends the animation, rather than show the control
and then scroll it away.

**A scrollbar's thumb stays where you took hold of it.** In a long page, letting the pointer drift a column sideways, or
bringing the thumb back to where it was, moved the page by up to a whole cell of the track, which can be hundreds of
lines. And dragging or paging away from the end after a push past it no longer leaves blank lines in mid-page.

**Up, Page Up or the wheel pressed straight after End counts.** Where both came before the next frame, the view went to
the end regardless.

**Widening the window near the end of a long wrapped page keeps your place in it.** It threw the view up to half way
back, where the page came out shorter than you had scrolled.

**A `.userResizable` view answers an arrow or a drag at once when its size is past the room it has**, after End with a
limit wider than the terminal, or in a terminal made smaller. Each step came off the size it had asked for, so nothing
moved until that was back within the room.

**Redo no longer splices text into the wrong place** after an app's `onChange` rewrites what an undo left. There is then
nothing to redo.

**Text typed, pasted or dropped over a selection replaces it in one write.** It took two, and a binding that refuses
the text between them, being empty or too short, kept the old text and took the new beside it: "5" typed over "12" in a
`TextEditor` made "512". A binding that refuses the change now leaves the text selected as it was. And Left or Right with
text selected in a `TextField` goes to the selection's edge, as on macOS and in a `TextEditor`.

**An app no longer ends because a warning of TUI's can't be written**, to a full disk or a pipe nobody reads. It ended
while quitting, before it had saved its settings.

**A `Text` that counts to a date can be given one at an infinity**, as an estimate of `remaining / rate` is with a rate of
0. `.durationOffset(to:)`, `.dateRange(endingAt:)`, `.dateRange(startingAt:)` and `.reference(to:)` ended the app. So did
a curve with a coordinate over about 1e37, a negative `safeAreaPadding` round a view that scrolls both ways, and a very
large `\.lineSpacing` in the environment.

**An animation keeps time on a Mac.** The system wakes a sleeping program late, to save power, and TUI's wait for the
next frame was up to half as long again as it asked for. Frames due sixty times a second came about fifty times. They're
now drawn when they're due.

**A page of moving pictures takes less of the processor.** A row with a picture in it is measured with
less work, and the small copy that fades and frosted glass are made from is only made for a picture that has one. A game
drawn in pictures, its board scrolling, takes about an eighth less.

**A `Canvas` drawn as a picture fills its shapes several times faster**, pixel for pixel as before. A shape's inside is
now one run a row however wide it is, rather than a count kept for each pixel; a translucent colour is blended once for
each colour it lies over, not once a pixel; and gradients, layers and pictures cost less a pixel. The painting of a
full-window garden of curves, strokes and washes takes about a fifth of the time it did.

**What's inside a `.focused(_:)` is no longer drawn again for every change beside it.** Each render handed the views
inside it a new value to compare, so none of them was ever kept, `.equatable()` or not. The same goes for
`.prefersDefaultFocus(_:in:)` and `.focusHandoff(_:_:)`. A game board inside a focused view, most of whose pieces stand
still, now draws only the ones that move.

**A picture that changes is compressed two to three times faster.** What replaces the last frame's picture is now
compressed for speed, and only a picture's first showing for size. It's up to 1.7 times the bytes in the games measured.

**A layer that's partly see-through is laid over a page in less time.** Laying one with many separate pieces, such as a
burst of emoji over the whole window, cut each piece out of every row below it as well as its own.

**A key typed right behind one that focuses a control not yet on screen goes to that control.** A handler that shows a
field and focuses it (`isAdding = true; focus = .name`), or focuses a row of a lazy stack that's out of view, moved the
focus with the next frame, and a key read in the same batch went to whatever had it before: the first letters of a name
typed quickly, or a Return. The frame is drawn first now, as SwiftUI does it.

**A screen pushed from a pushed screen is no longer frozen.** In a `NavigationStack`, a destination declared by a
screen that was itself covered (`navigationDestination(isPresented:)`, `(item:)` or `(for:)` inside a pushed
screen, or a `NavigationLink` there) was built once, when it was pushed: a change to the covered screen's state, or
to a model it reads, never reached the screen on top, and writing its `isPresented` to `false` did not pop it.
Every covered screen's body now runs, off-screen, when something it reads changes, as SwiftUI's does, so its
destinations follow it, and its `onChange` and `task` keep running while it is covered. Its lists draw no rows
meanwhile. The root's body used to run on every frame; now it too rests until something changes, so a deep stack
costs about what its top screen does. The screens links push in a collapsed `NavigationSplitView` follow likewise. A stack opened several screens deep by its path also names every screen in its breadcrumbs, where a
screen never shown had no name.

**Keys typed right behind the key that opens a menu go to the menu.** F10, Down, Return typed quickly, or bunched
into one read by ssh or a slow frame, lit the menu bar and then pressed the page's focused button. Likewise
Shift-F10 then Return pressed the control under the context menu, Down then Return on a `Menu` with a
`primaryAction` performed the primary action, Right then Return in a menu bar's menu chose from the menu it had
left, and Right then Return on a submenu's row lost the Return. The frame that shows the menu is now drawn before
the next key is read, as it is after a button's action, so each key acts on what the screen shows.

**A sheet with nothing in it is drawn.** A sheet whose content was empty (`.sheet(isPresented:) { if let item {
Detail(item) } }` with no item yet) drew nothing, but still held the keyboard and took the page's clicks: the page
looked untouched and answered to nothing but Escape. An empty sheet is now a small blank sheet over the dimmed
page, at its detent's height where it has one, so there is something to see and to dismiss.

**A sheet with a `presentationBackground` is as tall as its detent.** A sheet whose content named a background, a
style or a view, was drawn as tall as its content at every detent: `.presentationDetents([.medium, .large])`
changed nothing, dragging the grabber moved the detent and drew the sheet no taller, and a size the user had given
the sheet was ignored. The background now goes behind the sheet's whole box, as tall as its detent asks and as wide
as the user made it, as a sheet without a background already was.

**A save that fails offers Save As….** In a `DocumentGroup`, a save that could not be written (no permission, a
full disk, a document whose `fileWrapper` throws) ended in an alert with only OK, and a quit, a New or an Open that
waited on the save was given up. The alert now says that the changes are not saved and offers Save As… beside
Cancel, and opens on Save As…. What waited on the save waits on the panel; Cancel leaves the document open and
edited. A file chosen in the panel that fails too is offered the panel again.

**Escape ends the search where the search field is the only control.** On a `.searchable` page with nothing else to
focus, Escape emptied the field but `isSearching` was true again by the end of the frame; a second Escape ended the
search for good, and nothing typed afterwards started another. The search now ends at the first Escape, the field
keeps the keyboard, and the next thing typed into it starts a search, as it does after the app sets `isPresented`
to false.

**Tab from a search field that holds only tokens keeps the search.** With `.searchable(text:tokens:)`, choosing a
token and pressing Tab to go to its results ended the search: `isSearching` and `isPresented` turned false and the
results went, though the token was still in the field. A token is part of the query, as it already was for the ✗
and `dismissSearch`.

**A tab keeps its own state when the tabs before it come and go.** In a `TabView` built without a selection, each
tab's `@State`, focus and scroll position were kept by the tab's place, so closing the first of three documents'
tabs showed the third with the second's draft, and an `if` around a leading tab did the same when it went away or
came back. A tab without a value now keeps its state by where it is written, and a `ForEach`'s by its element's
`id`; the tab view's size follows the tabs it has. Tabs with values are as they were. Which tab is selected is
still its place among the tabs.

**A navigation bar's breadcrumbs no longer name screens from an earlier visit.** After a `NavigationStack`'s path
was replaced, popped to the root and set to another or one screen swapped for another at the same depth, the trail
showed the titles of the screens that had stood at those depths before. The trail now forgets a title when the
screen it named leaves the path.

**Clicking a breadcrumb just after Escape no longer crashes the app.** In a `NavigationStack` three screens deep,
Escape twice and a click on a crumb, all read before the next frame was drawn, popped the stack past the crumb's
screen and then asked it to pop a negative number of screens, which is a crash. A crumb now pops to its screen's
depth, and does nothing when the stack is already there or nearer the root.

**A list row taller than the list is drawn whole, and can be read to its end.** `List { ForEach(messages) {
Text($0.body) } }` with a message that wraps to more lines than the list has drew that row cut to the list's height,
its last line ending in "…", and scrolled on to the next row: the lines past the cut were shown at no offset. The row
is now drawn at its own height. The wheel and the scrollbar scroll through it by lines and stop at the list's true
end, where they used to run the last lines up to a blank screen and jump back. While the focused row has lines out of
sight, Up and Down scroll a line of it and Page Up and Page Down a page before the focus moves on, and a page that
would pass such a row stops on it. A row that fills its height (a `Spacer` in a column, a `Color`, a `TextEditor`) is
as tall as before.

**An arrow key or the wheel in a wrapped table no longer wraps its rows again.** A `Table` whose rows wrap to more
than one line worked out a row's height afresh each time a key or the wheel asked for it, reading every cell of the
row and wrapping it, though the frame on screen had already laid the row out. It now uses that frame's heights: in a
narrow table of five columns a step of the wheel reads half the cell values it did.

**A list sized to fit keeps room for its scrollbar.** A sidebar under `.navigationSplitViewStyle(.sizeToFitFromLeft)`,
or a `List` under `.fixedSize(horizontal: true, vertical: false)`, was made as wide as its widest row. With more rows
than lines it then took the scrollbar's cells out of that row: the widest name in the sidebar wrapped to a second
line, or was cut to "…" beside a badge, and `scrollbarWidth(2)` or `scrollbarSpacing(3)` took more. The width now
counts the bar and the cell kept clear of it while the list overflows, whether or not it holds the focus, and a list
whose rows fit, or whose indicators are hidden or text, is as wide as before.

**The rows in hand stay in hand when the rows change under them.** With a row picked up (⌃R, or a drag) in a list or
table whose data also changes by itself (a queue, a feed, a list synced in the background), a row arriving or leaving
above it left the move on whichever row came to its place: the faint copy in the slot became another row's, and Return
moved that row. The rows in hand are now followed by their ids, as the cursor is, with the slot and the place they
came from. If a row in hand is removed, the move ends and nothing is moved.

**Holding Delete in a list deletes a row a frame, and never a locked row.** Several Deletes read before one redraw
(key repeat over a slow frame or a slow link, a pasted burst) each acted on the rows as the last frame numbered them:
with a `.deleteDisabled()` row under the row deleted, the second Delete deleted the locked row, and after the last
rows `onDelete` was handed an offset past the end, which traps a closure that reads the element first. The list now
draws after each Delete before it reads the next, and a Delete that arrives before that frame does nothing. A move
chord is followed by a frame too, so a row moved twice past a `.moveDisabled()` neighbour moves two places.

**⌃R in a multi-line table moves every selected row.** In a `Table` with a column of more than one line, `.onMove` and
several rows selected, ⌃R then ↓ moved the cursor's row alone, and up a place; the other rows stayed, and the last
places could not be reached with ↓ or End. The selection now moves as one block, as it does in a one-line table and a
`List`, and Esc puts the block back. A live drag of several rows grabbed by any row but the first is put back where it
came from when it is cancelled, too: it went back that many rows too far down.

**A drag held on the last row of a list scrolls it above a footer of any height.** A list with more rows than fit and
a footer of two lines or more (a sentence that wraps, two views in a column) did not scroll when a dragged row, or a
payload its rows take, was held on its last visible row: the list counted every footer as a rule and one line, so the
last row was outside the lines that scroll, and scrolling began only with the pointer over the footer. The footer is
now measured as it is drawn.

**An unclipped list scrolled into a section draws the right row above its frame.** With `scrollClipDisabled()`, a list
with sections, scrolled so that a section's header is pinned over its rows, drew the row before that header above the
frame (the last row of the section before, or its footer), however far into the section it had scrolled. It draws the
row scrolled off just above, as a list without sections does.

**A table's column menu names its columns as its header does.** Under a view's own `\.locale` (a preview pane in
German inside an app running in English), a table with localised column titles drew its header in the subtree's
language and listed the columns in its header menu in the app's: "Hide" was in German around the English title, and
the list under it English. A title that reads the clock was listed as it read when the column was made. The menu now
reads each title as the header does, for the columns that are hidden as well.

**A table's only column is cut to the table.** `Table(messages) { TableColumn("Message", value: \.text).width(.fit) }`
with a value wider than the table, or the one column at `.width(60)` in 40 cells, laid the column out at its own
width: the long row stopped at the edge with no `…`, a `.trailing` column's header and short values were pushed out of
sight, and the scrollbar was drawn past the edge, so a table with more rows than lines showed none. Two columns too
wide already scrolled sideways, each cut to the table; one column is now cut the same way, and a column that fits
keeps its width.

**A table scrolled sideways stays on its column when a column to the left changes width.** A table too wide for the
terminal kept where it was scrolled to in cells. When a column left of the window grew by a cell (a `.fit` column
whose new value is longer, a `.ratio` column when the terminal is resized), the place fell in the column before, and
the table jumped back a column by itself; a column that shrank moved it on one. The place is now kept by the column
the window starts at, and a step taken in the same batch of input as the change is still one column.

**A column added since a column order was saved moves one place at a time.** A saved `TableColumnCustomization` whose
order names c, a, b, read by a version of the app that declares a, new, b, c, drew c, new, a, b, the new column in the
place it was declared in, but a move started from another order, with the new column last: ⌃K and `>` on c, or a drag
of its title onto the new column's, sent c to the end. A move now starts from the order on screen. A hidden column
also keeps its place in the order now, so showing it again does not change the places of the others.

**A header drag in a compact table goes by the columns it draws.** Under 80 columns a table with
`columnCustomization:` keeps the columns that fit, and the customization still shows the ones that gave way. A header
drag laid those out too, a cell each, between the titles on screen: a press on a title that slipped one cell changed
its column's place with a column no one could see, saved the new order and sorted nothing, and a title dragged onto
another's first cells swapped with the hidden column first. The drag now measures against the columns drawn, as the
column keys already did.

**A click under a tree table's triangle selects the row.** In a `Table(_:children:)` whose rows are several lines tall
(a column with a `lineLimit` above 1), a click on the second or third line of a row, at the triangle's column, opened
or closed the branch: the table asked which row and which column the click was on, never which line, and the cell is
blank there. Only the line the triangle is drawn on discloses now; the lines under it select the row, as the rest of
the row does.

**A tree table handed another expansion binding writes that one.** `Table(_:children:expansion:)` kept the outline it
had made while its rows and its open branches were the same, and the outline kept the binding it was made with. An app
that gave the table another binding whose set held the same ids (a second pane's, an archive's) had its keys and
clicks write the first: the branch opened in the set the table no longer showed, and nothing opened on screen. The
table now writes whichever binding it was last drawn with.

**Save never changes a file's format without asking.** In a `DocumentGroup`, a document read from `data.csv` by an
app that reads CSV and writes only JSON was saved as JSON over `data.csv`, and a file read as a looser type than the
app writes (a binary property list, by an app that writes XML ones; any file, by an editor that writes plain text) was
rewritten in the app's format by a plain Save. Save now says that the file can't be saved in its present format and
what it can be saved as instead, and the choice is the person's: Save As… for a separate file, Replace File to write
the other format over it, or Cancel. Where the app writes nothing of the kind there is no Replace File. The question
comes once a document, and before a quit or a New that waited on the save, which Cancel stops. An app is never asked
about a type it lists in `writableContentTypes`: list what you write back as it was read.

**A date picker leaves a date outside its range alone until it is edited.** `DatePicker("Due", selection: $due,
in: Date()...)` wrote the range's nearest end to `due` every time it drew, and the range's start moves with the clock:
the app's date crept forward while the picker was only on screen, and each write drew another frame, for ever. The
picker now shows the nearest date in range and writes nothing until a key or the wheel edits it, from the date shown.

**The arrow keys move a `Float` slider at every value.** With `Slider(value: $volume, in: 0...1, step: 0.01)` over a
`Float`, Right stopped at 0.14 and Left at 0.13, and the value could not be brought back to either end; without a
step it stuck at about half the cells of any track. A key now steps from the nearest step when the value is within a
float's rounding of it, and the ends are reached exactly.

**Text over a picture fades with its opacity.** `Text("Caption").opacity(0)` over an `Image` the terminal draws
showed the caption at full strength, on a flat block of colour, and so did a fade or a translucent foreground. The
caption's ink is now mixed toward the picture by its opacity, and at none the picture shows; where the terminal cannot
draw a picture under text, a caption below half opacity gives way to the picture.

**Seven or more frosted panels over pictures all keep what is behind them.** In a photo grid with a caption on a
material over each tile, the first captions' glass was blank round its words, and each frame made and sent every one
again. Every panel a frame draws now keeps its backdrop.

**A translucent gradient over a picture no longer blanks most of it.** With a caption scrim
(`LinearGradient(colors: [.clear, .black], …)`) over an `Image` the terminal draws, only the last eight rows showed
the photo, and every frame sent the picture's copies again. Each row's copy is now kept for as long as a frame draws
it.

**`TimelineView(.explicit(dates))` moves on as each date arrives.** It showed one date for good: the first, or the
latest already past, and a view meant to change at each of a list of times never did. It now starts on the entry
SwiftUI starts on and moves to each later date as it comes, skipping to the latest when several have passed.

**A button that scrolls its page works from the keyboard.** Return on a "Back to top" button at the foot of a
`ScrollView`, calling `position.scrollTo(edge: .top)` or `scrollTo(y: 0)` or writing `.top` into a bound anchor,
seemed to do nothing: the page went to the top and came straight back to the focused button. A click worked. A scroll
the app asks for now wins over keeping the focused control in view, as a `scrollTo(id:)` already did.

**`.onChange` and `.task(id:)` round an `if` see the change that empties it.** On a `Group` whose only content
is an `if` without an `else`, `.onChange(of:)` never ran for the change that emptied the `if`, or missed the one
after, and `.task(id:)` kept the old task for a new id or started again for the same one. Both now keep what they
track when the `if` empties, and when an `AnyView` there changes type.

**A view an `if` shows inside `withAnimation` fades all the way in.** Where nothing beside it moved (in an overlay,
a `ZStack`, or under Reduce Motion) it was drawn once, invisible, and stayed so until a key or the pointer drew
another frame. Its fade now asks for its own frames, and for none once it has arrived.

**Clearing the binding of a `navigationDestination(isPresented:)` on a pushed screen pops its screen.** A "Done"
button in the screen it showed, setting the flag to false, left the screen up, and so did setting an `item:` to
`nil`: only Back left. The same modifier on the stack's root worked. The stack now pops the screen, and any pushed
from it, whichever screen the modifier is written on.

**A `.width(.fit)` column chosen by a condition is as wide as the property it now shows.** With
`TableColumn("Name", value: showsPath ? \.path : \.name).width(.fit)`, switching to the longer property kept the
width measured for the shorter, and long cells were cut off until something else cleared it. The width is measured
again when the column names another property or format.

**A sortable text column moved or switched redraws its rows.** In a table with a sort order, a
`TableColumn("Name", value: \.name)` reordered by the person, or given another key path by a condition, kept drawing
the cells of the column that was there before, under the new heading. Its rows now follow the column, as a table
without a sort order's did.

**Delete with a row in hand deletes nothing.** After ⌃R picked a row up and an arrow moved its slot, Delete
removed the row beside the slot, not the one in hand, and Return then moved yet another row; Space selected the
neighbour, and a typed letter walked the cursor away. While a row is in hand those keys, and the row's menu key, are
now taken and do nothing; Return, Escape, the arrows and Tab work as before.

**A drop among rows of several views each lands at an element's index.** With a `ForEach` whose elements draw two
rows each and `.dropDestination(for:action:)`, in a `List` or a `Table`, the action was given a row's number: 4 for a
drop after two elements, where `insert(contentsOf:at:)` traps, and 2 for a drop between them. It is now the offset
into the loop's collection, counting an element that draws no row, and the gap opens between two elements, never
inside one.

**Find shows the match it selects after the wheel has scrolled the editor.** With the text scrolled by the wheel,
Return in the find bar selected the next match off screen and left the view where it was, as did Undo, Paste or Select
All from a menu, and a selection the app set. Each now brings the view to the caret, as a key typed in the text does.

**A text field scrolled to its end stays put under the pointer.** A field whose text is longer than it shows drew
its caret on its last cell, always, so a click, which moves the caret, moved the text: a double-click's second press
met another word, and a drag began somewhere else. The text now stays where it is while the caret shows, scrolls only
as far as shows it, and comes back in as its end is deleted.

**A styled text that mixes line breaks keeps its styles when edited.** In a `TextEditor` over an
`AttributedString` holding both `\n` and `\r\n`, the first key pressed made every break the same, and with it
everything between the first break that changed and the last took one style: in a long file with one odd break, nearly
all of it. Each break is now changed where it is, in its own attributes, and every run between them is kept.

**A translation's `%+d`, `%#x`, `%'d` and `%05d` are filled in.** A table keyed as SwiftUI keys
`Text("Change \(delta, specifier: "%+d")")` holds the specifier as written, and one with a flag other than `-` was
drawn as it stood, "Änderung %+d", its number going to the next value's place. The flags are now read past, the
value arriving formatted already, and so are the conversions `%c`, `%F`, `%a`, `%p`, `%D`, `%U` and `%O`.

**A value followed by a joining mark is filled in.** `Text("\(count)\u{200C}ها")`, a Persian plural, drew `%@`
where the number belongs, and so did a value followed by a variation selector or a combining accent; in a translation
with a second value, that one took the first's. A key's text is now read as a format is, and no longer a character at
a time, so the mark stays with the value before it.

**A settings file that cannot be read is set aside, not written over.** A `settings.json` cut short, or mistyped
in an edit by hand, read as no settings at all, and the first setting saved after it replaced the file, losing every
other one for good. The file is now moved aside whole, to `settings.json.damaged` beside it, before a new one is
written, so mending it and putting it back restores the settings. A file that holds JSON which is not an object is
reported as a load failure, as one that does not parse is.

**Saving a document keeps its file's permissions.** A save writes a new file in the old one's place, and the new
one took the default permissions: a script saved was no longer executable, and a private file (`0600`) became readable
by everyone, on macOS and Linux both. The new file now takes the old one's permissions before it takes its name. A
document whose `FileWrapper` states permissions of its own keeps those.

**A new document made as a type keeps it at its first save.** After `newDocument(contentType:)` with a type other
than the first the app writes, the save panel offered the bare name, gave it the first type's extension, and the
document was written as that. The panel now offers the name with the document's own extension: "Untitled.md".

**A `DocumentGroup` asks before it saves over a file another program has changed.** A file edited elsewhere while
it was open here was replaced by the next Save without a word. Save now asks first, Save Anyway or Cancel, where the
file is not as it was when the document was read or last saved; Save As to another file asks nothing.

**A document's saves are written one at a time, in the order you asked for them.** In a `DocumentGroup`, each save
ran at once with any other, so the older of two could be the one the file kept, under a title that said saved. A Save
pressed while a Save As was written went to the old file, and the window stayed on it. And Save, chosen at "Do you want
to save the changes", went on to New, Open or quitting with whatever was typed while the file was written, unsaved and
unasked. A save now waits for the one before it, a Save follows a Save As to its new file, and changes made while a
save is written bring the question again before they are lost.

**An `.overlay` covers only what it draws over.** The space round an overlay's content — its padding, the room a frame
gives it, a `Spacer`, the gaps between words — blanked whatever was beneath, so a badge set in from a corner by
`.padding(.top, 1)` wiped out the row above it. What's beneath now shows there, as in SwiftUI, and the same goes for
`.overlayPreferenceValue`. **An overlay that relied on it needs a background**, written after its padding:
`Text("Saved").padding(.horizontal, 1).background(.background)`. One with a background, a material or a border round a
background looks as it did, and so does a sheet, an alert or a menu.

**So does a view in a `ZStack` or in front of a `.background { }`.** A later child of a `ZStack` blanked the letters
beneath its padding, a frame's room, a `Spacer` and the gaps between words, and so did a view with views drawn behind
it by `.background { }`, a subview of your own `Layout` over another, and a window's content over its
`.containerBackground`. What's beneath now shows there, as in SwiftUI. **A view that relied on it needs a background**,
written after its padding: `.padding(.horizontal, 1).background(.background)`. Colours behind text look as they did.

**And so does a child a negative `spacing` pulls over another.** In a stack or a lazy stack, a section, a `Grid` or a
`safeAreaInset`, a later child covered the one before it with everything it left clear, and in a row a shorter child cut
off the lines below it too. What's beneath now shows there, as in SwiftUI. In a scroll view, a lazy column drew only the
first line of each such child, and a longer one drew them one below another; it draws them as an unscrolled column does.

**And so does what a view draws past its frame.** Moved over another view by an `.offset`, a `.position`, a negative
padding or an animation carrying it from place to place, a view blanked the letters beneath its spaces and its padding.
What's beneath now shows there, as in SwiftUI.

**A view that leaves by `.transition(.identity)` goes at once.** Removed inside `withAnimation`, it stayed on screen,
unchanged, until the animation ended. It's now gone as the change begins, while the views around it glide into its
place, as in SwiftUI. So does a view whose transition is asymmetric with `removal: .identity`, and any other whose
removal changes nothing.

**Letters a content transition leaves behind fade away.** Under `.contentTransition(.opacity)` and the like, a letter of
the old text where the new text has a space, or past the new text's end, stayed until the transition was over and then
vanished. It fades out with the rest.

**A button that a `ForEach` row chooses with an `if` is shown in an alert.** `ForEach(moves) { move in if move.isLegal
{ Button(move.name) { … } } }` in the actions of an `.alert` or a `.confirmationDialog` gave the dialog no buttons at
all, and the same with an `if`/`else`, a `switch` or an `AnyView` in the row. Each row now gives the dialog the buttons
it holds, in order, as in SwiftUI. So does a view of your own whose whole body is one `Button`, alone or in a loop.
A `Picker`'s options, `.textInputSuggestions` and the symbols of a `Canvas` are found in such rows too.

**An app can see and set the size of a view someone resizes.** `.userResizable(width:height:size:onEditingChanged:)`
keeps the size in a `Binding` of yours, so you can save it or put it back, and says when resizing begins and ends, by the
pointer or by the keys. In a drag of one edge, the other axis stays `nil`, the layout's own. Escape puts back the size
the resize began from.

**An arrow after End no longer stops the app in a `.userResizable()` view with no largest size.** End asked for the
largest number there is, and Right or Down asked for one more. An arrow the other way, or a drag, now starts from the
size on screen, so it moves the edge at once.

**A `Canvas` can be drawn in every pixel the terminal has.** A canvas shown as a picture keeps about eight pixels
across a cell: 8 × 17 where the terminal's is 16 × 34, a quarter of what's there. `.canvasGrain(.pixels())` keeps all of
them, for a photograph, small print or an emoji's picture, and `.pixels(downsampledBy: 2)` one for each square of 2 × 2.
A canvas too big for that many takes the next factor up. `.automatic` is as it was.

**A `Canvas` can draw an emoji at any size, on a Mac.** `EmojiPicture("🐌", width: 96, height: 96)` is an emoji drawn by
the system's own font at the size in pixels you ask for, and `GraphicsContext.draw(_:in:)` puts it on a canvas, where a
terminal draws an emoji two cells wide and no larger. It's `nil` on Linux and Windows for now, and for a character that
isn't an emoji, so say what to draw instead. TUI remembers the pictures made lately: ask for one every frame.

**A picture with clear parts has no dark edge when a `Canvas` enlarges it.** `GraphicsContext.draw(_:in:)` smoothed a
picture as it grew by mixing each pixel with the ones beside it, a clear one's black among them. Clear pixels now lend
no colour.

**A `Canvas` that moves is shown as fast as it is drawn in Ghostty.** A picture redrawn every frame went to the terminal
in tiles 8 cells wide, and Ghostty draws each stretch of a tile's cells on its own, every frame: a full-window game in
the terminal's pixels left the app at 40 frames a second and reached the screen at 8 to 20, up to half a second late,
with Ghostty holding a whole core. Tiles are now as wide as their picture. The same game is shown at 37 frames a second,
19 ms late, and Ghostty uses a third of a core. More is sent for each frame that changes: about 47 KB where it was 6 to 22.

**A picture that changes a little is sent as just the pixels that changed.** A `Canvas` of 160 by 56 cells with one
small thing moving in it sends 0.2 KB a frame where it sent 9, and one that changes all over 28 KB where it sent 119,
for a fifth to a quarter less of the app's processor time. In Ghostty, a cursor moving over a board of large emoji is
shown 35 times a second where it was 18, for half of Ghostty's processor time. It's for terminals that can draw over
part of a picture they hold, such as Ghostty.

**A symbol keeps to its own cell in Ghostty.** Ghostty draws a symbol such as `♥` or `✓` over the cell after it when that
cell is blank, so a playing card's heart hung over the card's edge, and was a different size wherever something stood
beside it. The blank after a symbol is now sent as a no-break space, which looks the same and stops it. Text copied with
Ghostty's own selection has that no-break space in it; text copied by TUI has the space your app wrote.

**Drag and drop is a product of its own, `TUIDragAndDrop`, which an app can leave out.** `.draggable`,
`.dropDestination` on a view, `.onDrag`, `.onDrop`, `DropDelegate` and the drag configuration and preview modifiers
were in `TUIFoundation`, so every app carried them; an app that uses none is about 0.1 MB smaller. **An app on the
`TUI` product has nothing to change.** One that lists `TUIApp` and the products it uses adds `TUIDragAndDrop`, and
`import TUIDragAndDrop` in the files that use these. Reordering a list, dropping into one with `ForEach`'s
`.dropDestination`, dragging a `TableRow` or a `Tab`, and dropping text in a field need only the product they were in.

**Gestures are a product of their own, `TUIGestures`, which an app can leave out.** `.onTapGesture`,
`.onLongPressGesture`, `.gesture`, the gestures themselves, `@GestureState` and `.allowsHitTesting` were in
`TUIFoundation`, so every app carried them; an app that uses none is about 0.1 MB smaller. **An app on the `TUI`
product has nothing to change.** One that lists `TUIApp` and the products it uses adds `TUIGestures`, and
`import TUIGestures` in the files that use a gesture, unless it lists `TUILists`, `TUITables`, `TUITabs`,
`TUINavigation` or another product that brings it. Clicks on controls, `.onHover` and `.onMouseEvent` stay where they
were. See [Choosing Products](https://swift-tui.com/docs/documentation/tui/choosingproducts).

**A `@FocusState` read in a lazy stack's rows reads the focus on every frame.** A `LazyVStack` or `LazyVGrid` looks
at a row it doesn't show to learn where Tab goes next, and a `.focused(_:equals:)` in that row pointed its
`@FocusState` at the look rather than the page until the page's own controls drew. A row built in between, often the
first row on screen, read no focus at all: a card launcher's chosen card played its preview at the speed of the
others whenever the frame drew it afresh.

**A view of your own whose body is several views is those views under modifiers and in an `AnyView` too.** A
container already took apart `struct Items: View { var body: some View { a; b } }` into `a` and `b`, as SwiftUI does;
written `Items().padding()`, `Items().environment(…)` or `AnyView(Items())` it was one view, its body stacked in a
column. Now each of its views is the container's, each with the modifier, as in SwiftUI. Most visibly, a menu bar
menu whose items an app hands over that way (`CommandMenu("Speed") { AnyView(SpeedItems().environment(…)) }`) opened
as wide as the window from its left edge, its items drawn as one; it now opens under its title at its own width. And
an `.inline` picker in a menu leaves its title out under `.labelsHidden()`, as a macOS menu does, and one that is the
whole body of a view of your own draws no rule at the top or bottom of the menu.

**A page narrower than its window, with a picture on it, costs no more to draw than the same page in text.** A
page the window centres had each row measured twice a frame, and a row of a picture is placeholder cells, each a
character and three marks to take apart: a still pixel-art board beside a clock that ticks ten times a second cost
three times what the clock did. It now costs the clock.

**A `Canvas` drawn in the terminal's own pixels rewrites only the cells that changed.** In a terminal that draws
pictures by Kitty's placeholder cells, such as Ghostty, a frame that changed one part of a picture rewrote every row
that part crossed, whole. The frame writer now compares a picture's cells as it compares text, so a sprite moving
across a game board writes its own cells and no others: from a half to a fifth of the bytes a frame, in the pixel
modes of fun's games. The parts of a picture that didn't change are no longer cut out and hashed each frame either, and the parts that
did cost a third of the time they did to send.

**A `TextEditor`'s or `TextField`'s selection binding follows the app's edit of the text at once, and never holds an
index past its end.** When the app wrote a shorter text into the binding, the `TextSelection` (or a `TextBuffer`
editor's selection) kept its old indices until the next key, so `text[selection]` could trap on an index past the new
end. The binding is now written the selection the control carried through the edit, once the frame is drawn: a caret
or range the new text cuts into becomes a caret at the end of what changed, and a selection the app writes past the
end with the text is trimmed to it. Lines put in above the selection move the binding's selection with it too.

**A `LazyVGrid` in a `ScrollView` draws only the rows on screen, as a `LazyVStack` does, and past 256 views builds
only those.** A grid taller than its scroll view is drawn as a lazy stack of its rows, wherever it stands in the
scroll view's content. A grid of 29 cards, six on screen, each under a preview that plays, drew all 29 at every frame of the
previews; it now draws the six. At 10,000 views, the first frame builds 280 of them and a page down about 70, the same
as at 2,000, where the grid laid out all of them on every frame. Up to 256 views it still measures every row, as a lazy
stack of so few does. Tab, the arrow keys and `scrollTo` reach rows not yet drawn, and a view keeps its `@State` while
its row is scrolled away. A grid the scroll view shows whole, one outside a scroll view, one with sections and a
`LazyHGrid` draw every view, as before.

**An `.equatable()` view keeps its picture while what is laid over it changes.** A launcher of cards, each an
`.equatable()` button in a `ForEach` row with a preview playing in an `.overlay` on it, ran every card's `body` again
at each frame of the previews, though only the previews moved; it now runs none of them. The view's content is drawn a
step below the view, as a `body` is, so a change in an overlay on it, or in the row round it, no longer reaches it,
and a change in the content itself still does.

**An undo or a redo in a very large `TextEditor` or `TextField` copies the text once, as a key does.** It copied the
whole text into an array, built the result in another and checked every byte of it, and the editor then made the same
text again to lay it out: at 100 MB an undo took 38 ms in a release build, and now takes 12. A text the app writes
into the editor's binding is laid out without that second copy too.

**A key in a large `TextEditor` bound to an `AttributedString` costs the lines it edits, not the document.** Each
edit made in the value read every line of the text first, so a key in 13 MB of coloured JSON took 34 ms in a release
build; it now takes under 2.

**`TestApp.pointerStyle` says what shape the app gave the pointer where it rests,** a view's `pointerStyle(_:)` or a
control's own, such as a text field's I-beam, on a terminal whose `terminalCapabilities` supports `.pointerShapes`;
setting that now has the app's views give the pointer their shapes, as a running app does on such a terminal. No
terminal lets an app hide the pointer: those that hide it at all (Ghostty, kitty, foot, xterm) do so while the person
types, and show it again at the next move of the mouse. So SwiftUI's `pointerVisibility(_:)` is still unavailable, and
a game the pointer steers can show the crosshair, `.pointerStyle(.rectSelection)`, instead.

**A drag whose button release never arrived is cancelled when the next press comes,** so its `@GestureState` resets
before the press starts it again. Some terminals lose a release, when the button comes up outside the window or
behind a multiplexer, and the same drag began again with no end or cancel between, reading the new press as the old
drag moving on. Its `onEnded` doesn't run: where the button came up isn't known. A drag that holds a flag until
`onEnded` should hold it in a `@GestureState` instead.

**A held button's moves within one cell reach `onMouseEvent` while the terminal reports where in the cell the pointer
is,** as they reach a gesture, so a handler reading `preciseX` follows a drag pixel by pixel as it follows a move
with no button down. They were dropped before the handler that took the press heard them, so its drags came a whole
cell at a time. A control still hears a drag only once it reaches another cell.

**`onMouseEvent(subCellLocations: true)` asks the terminal where in its cell the pointer is,** for a handler that
reads `MouseEvent.preciseX` and `preciseY`, on a terminal that can say (Ghostty and iTerm2 among them). It adds to the
app's mouse configuration while the view is on screen; the only way to ask was `mouseSupport(_:)`, which replaces the
whole of it.

**A view's `onMouseEvent` hears the pointer move over it in every terminal,** as `onHover` does: it asks the terminal
to report the pointer's moves while it is on screen. Its handler heard `.entered`, `.moved` and `.exited` only while
something else on screen asked for them, such as a `Button` or an `onHover`, so a board drawn in a `Canvas` with an
`onMouseEvent` alone heard no moves. `onScrollWheel` and `onScrollGesture` still ask for the wheel alone.

**`TestApp.mouseReporting` says what the app has asked the terminal to report about the mouse:** the scene's
`MouseSupport`, or a view's `mouseSupport(_:)` in its place, with what the views on screen ask for on top. The mouse
methods deliver only what a terminal asked for that support would send, so `hover(at:)` reaches a view only while
`motion` is on, and a test can now say why a move didn't arrive.

**A control bound to a `@FocusState` value with `focused(_:equals:)` is kept from frame to frame when nothing about
it has changed,** as a control without one already was. A control under `focused(_:equals:)` was drawn again at every
frame, and everything around it with it, so a grid of buttons each bound to a game beside an animation (a game
launcher's preview, a spinner, a clock) drew every button again at each of the animation's frames: 31 subtrees an
entry of a 10 Hz timeline beside a grid of 30 such buttons, and 2 now. Its clicks, its focus and its binding are
made again from what was kept, at the place the control is drawn now, so a grid that moves or scrolls still takes
the click where the button shows.

**An alert or a confirmation dialog opens with the focus on its default button, so Return chooses it,** as on a Mac.
It opened on its first button, which in an alert was Cancel. The default button is the one marked
`.keyboardShortcut(.defaultAction)`; where none is, it's the first button that isn't a Cancel, unless that one is
destructive, as macOS chooses it. A dialog with no default button it can choose, because there's none or it's
disabled, still opens on Cancel. An app whose dialog relied on Return cancelling should mark its safe button as the
default, or give the risky one the `.destructive` role.

**A control written with `.prefersDefaultFocus(_:in:)` is drawn focused in the frame it first appears in.** Where
nothing held the focus, a sheet or a page opening on it drew its first frame with no control focused, and gave the
preferred one the focus in the next.

**A `TextEditor` over a very large text opens in a fraction of the time, and keeps its rows through a resize
cheaply.** It wrapped every line of its text at the width it drew, twice in its first frame and again at each resize,
and held every line's rows while it lived. It now counts each line's rows, without laying out a line of plain text at
all, and lays out only the lines it draws or the caret passes through: 100 MB of Markdown opened in under a second
rather than 43 s, in a debug build. A key near the start of it takes 21 ms rather than 415. A key typed into its find
bar searches a text all of ASCII three to four times as fast. It reads each line from its text as it draws it, rather
than keeping a copy of every line beside the text, so it holds a fifth of the memory it did. Its first frame counts
the rows of the lines it draws and of 131,072 lines more, and the frames after it as many each, while keys are
answered, so 100 MB opens in a fifth of a second; its scroll bar is sized to an estimate until then. A smaller text is
counted whole before its first frame draws. And it keeps the layouts of the lines on screen, rather than of every line
a scroll has passed. Its find bar searches a megabyte of the text a frame, so a key typed into it over 100 MB takes 30
ms rather than 200; the count is of the matches found so far, with a `+` while the search goes on.

**A `Canvas` drawn as a picture that is mostly clear costs what its drawing touches, not its size.** Finding the
cells it leaves clear, to hand them back to what is behind it, read every pixel of the canvas on every frame. It now
reads only the cells something was drawn in, and a row left clear from end to end is made blank outright: ten small
squares moving on a 104 × 36 canvas take 14 ms a frame rather than 90, in a debug build.

**`Image(pixels:scale:)` makes an image of pixels your program made, such as a sprite.** It's drawn as any
picture is, in the terminal's own pixels where it has them and in half blocks elsewhere, and a terminal is sent its
pixels once however often it moves. Under `.interpolation(.none)`, a picture drawn larger than it is is now sent
enlarged a pixel a sharp block, rather than at its own size for the terminal to smooth.

**A screen showing a picture with clear cells handed back, or a translucent view beside one, redraws only the rows
that changed.** Each frame resolved every row holding a picture again, in case it faded the picture; a row whose
resolution asked nothing of the picture is now kept from the frame before, as every other row already was.

**A tap, a drag or a hover on a `Canvas` reports its location in the canvas's units,** as SwiftUI's does in the
points its canvas draws in. It was in cells while the canvas draws a column across and about two units down a row, so
a mark drawn where a click landed came out at half the height. Now the point `onTapGesture`, `SpatialTapGesture`,
`DragGesture` or `onContinuousHover` gives in the canvas's own space is the point to draw at, exact to the pixel where
the terminal reports the pointer in pixels (Ghostty, iTerm2). Other coordinate spaces, a view the canvas only partly
fills, a `Shape` and a drag's `minimumDistance` stay in cells; see "Drawing with Canvas".

**A view above a running `TimelineView` keeps its size from frame to frame** where nothing in it has changed and the
timeline sits in a frame of fixed size, as a game's loop beside its board does. It was drawn at each of the timeline's
entries, as it must be, and measured again through to the bottom each time as well. A game's board, standing still
beside its loop, is now laid out from the size it kept, and the row it shares with a sidebar in about a third less
time.

**A stack whose views have a `layoutPriority` measures each of them once when they all fit.** To keep back the room
a lower-priority view needs at the least, it measured that view offered no room at all, even where every view fitted
whole and the answer decided nothing: a game's sidebar, beside a board given its room first, was measured twice on
every frame of the game's loop. Where nothing has to give way, it is now measured once, as in a stack without
priorities.

**`scrollTo` in a long `List` over a `ForEach` finds its row by the id it is given,** as a `Table` now does: about
four times faster for a row near the end of a million with ids of an app's own type, in a debug build.

**`scrollTo` in a long `Table` finds its row by the id it is given.** It spelled every row's identity key, for an id
that is not a string, a number or a UUID its description and its hash, until the row turned up: about a third of a
second for a row near the end of a million in a debug build. It now compares the ids, about eight times faster, and
finds a row whose id equals the one asked for, as SwiftUI does, even where the two describe themselves differently.

**A `Canvas` drawn as a picture with gaps in it renders in about half the time**, byte for byte as before. Each run
of clear cells between two shapes was laid over the picture's row on its own, reading the whole row again; a flame
graph's row has one between every two bars. They are now laid in one pass a row.

**A focused view over a large `Canvas` draws its focus tint several times faster**, looking as it did. The tint
resolved every blank cell of the canvas against each colour of its breath, though its own fill already answered
them; it now paints them, and resolves only what the fill does not answer.

**`GraphicsContext.setCell(column:row:to:foreground:background:)` writes a cell in about half the time**, byte for
byte as before. It spelled each colour as an escape sequence and parsed it back, and read the palette and the colour
depth afresh, for every cell; a game drawing its board a cell at a time spent most of `setCell` there.

**⌥F and ⌥B reach the menu bar from a tree, in a terminal that reports keys unambiguously.** A tree took readline's
`ESC f` and `ESC b` as ⌥→ and ⌥← everywhere, so with a tree focused ⌥F opened no File menu and an app's shortcut on
⌥F or ⌥B never ran. Where the terminal sends ⌥→ as itself (Ghostty, kitty, WezTerm and others that speak the kitty
keyboard protocol) a tree now leaves those keys alone; where it sends `ESC f` for ⌥→, as Terminal and iTerm2 do by
default, the tree still takes them as arrows.

**A key pressed as an app starts is no longer lost.** Raw mode was turned on with a flush, which threw away anything
typed before it, so an arrow pressed in the first moments after launch, or as an app came back from ⌃Z, could vanish.
It now arrives. Keys typed at the app are still kept from the shell when the app hands the terminal back.

**A selection made on the screen with the pointer leaves ⌘C and Escape to an app shortcut on them**, and Shift+F10
opens no Copy Image where the app has a shortcut on it. The app's ⌘C runs rather than the selection being copied, and
its cancel button rather than the selection being cleared.

**A cancel button takes Escape where Escape would go back or close a window.** In a `NavigationStack`'s pushed screen,
or in a window with another behind it, Escape went back or closed the window even where the screen had a
`.keyboardShortcut(.cancelAction)` button, or another shortcut of the app's on Escape. Now the app's shortcut runs, and
the status bar offers no going back or closing for the key.

**An app's keyboard shortcut on F10 or F6 runs.** F10 lit the menu bar and F6 moved the focus into the toasts even
where the app had a `.keyboardShortcut` on the key (a function key is a key equivalent too: `KeyEquivalent("\u{F70D}")`
is F10). Now the app's shortcut comes first, the list of shortcuts names no F10 for the menu bar, and the status bar
doesn't name F6. A click or ⌥ with a title's letter still opens a menu, and Tab still reaches the toasts.

**An app's keyboard shortcut on Page Up, Page Down, Home or End runs** where the focused control doesn't use the key,
rather than the page scrolling, as a shortcut on an arrow already did.

**An app's keyboard shortcut takes a chord from the focused list, table or tab strip.** Under the default
`.commandKey(.control)` a list's ⌃A select all, a table's ⌃S sort and a row's ⌃R pick-up are also the app's ⌘A, ⌘S and
⌘R, and the app's Save never ran while a list had the focus. Now the app's shortcut comes first, as a text field's
editing chords already gave way to it, and the same goes for `.refreshable`'s ⌃R and a `.draggable`'s ⌃R pick-up. The arrows,
Return and type select stay the control's.

**An `HStack` offered a height measures its views in that height**, as SwiftUI's proposes its height to them. A row
measured its views in the whole height around it and drew them in the height it was given, so a `ViewThatFits` in a
row a column squeezed to one line measured its taller candidate and drew another.

**A `ViewThatFits` at the foot of a `VStack` is measured for the rows the stack leaves it.** A column taller than its
space measured it in the whole height and drew it in the rows left below the views above it, so it could measure
its wide candidate and draw its narrow one. A row beside the column then left a gap where the difference was, and a
frame centring the row moved it a column. It now measures the candidate it draws, as in SwiftUI.

**A picture that changes resends only the part that changed.** Where the terminal speaks the Kitty graphics
protocol, a `Canvas`, a gradient or a picture track is sent as tiles of whole cells. A tile that hasn't changed
isn't sent again, and identical tiles, in one picture or across several, are sent once. A game board drawn with
`Canvas` that changes a few cells a tick now sends those cells' tiles, not the whole board.

**A `Canvas` drawn as a picture paints rectangles and clips several times faster**, pixel for pixel as before: a row of a
shape that crosses the same upright edges as the row above is copied rather than sampled again, and an opaque colour
is laid over the pixels it covers whole a run at a time. A frame of a game board drawn as a few paths of rectangles,
a clip and a layer takes about a quarter of the time it did.

**A large bordered button's label lines up with the text beside it** in an `HStack` aligned on `.firstTextBaseline` or
`.lastTextBaseline`: the text sits on the label's row, the middle of the three-row face, where it sat beside the face's
top. A button reports its style's baselines, so a `ButtonStyle` of your own whose body sets one is lined up by it too.

**F7 moves the focus on, and ⇧F7 back, as Tab and ⇧Tab do, from anywhere**: the way out of an editor that indents,
or a view with an `onKeyPress` for Tab, in every terminal, where Ctrl-Tab reaches only some. An app's own keyboard
shortcut or menu command on F7 or ⇧F7 keeps the key. The status bar shows `F7 next` while the focused view keeps Tab
for itself, unless F7 does something else there.

**An app's keyboard shortcut on Tab runs.** A `.keyboardShortcut` or menu command on Tab, ⇧Tab or Ctrl-Tab never ran
before, as the focus took the key first; now the app's shortcut comes first, as on an arrow, and F7 moves the focus on.

**A `.borderedProminent` button is filled with the accent colour**, its label in the page's colour, as on a Mac, so it
stands out from a `.bordered` one on every palette. A destructive one is filled red. In the lines style its outline is
drawn in the accent. Focused, the fill breathes to a deeper shade of itself. A `.button` toggle that is on is filled
the same way.

**`TextEditor`'s find bar shows its placements side by side** (Contains, Starts With, Full Word, Ends With) as a
segmented control where the bar has room, and as a button that steps through them where it hasn't.

**A large pop-up `Picker`'s title sits beside its value**, on the middle row of its three-row face, not the top.

**A button-style `Toggle` shows its state by more than colour**: the checkbox's mark before its label, ■ when on and
□ when off, so the label doesn't move; under the blank control style, a bold label, underlined too on a terminal that
may not draw bold.

**A bordered box resized under an animation glides to its new size**, a cell at a time, its border and the views
beside it moving together: a `.border()`, a `GroupBox`, a grouped form's section. What leaves it is cut at its border
rather than drawn past it. Under reduce motion, or with no animation, it still takes its new size at once.

**A sheet moved to another detent under an animation rises or sinks to it a row at a time**, its content laid out
at each height on the way. A sheet docked beside a live page still moves at once.

**A `TextEditor`'s find bar leaves a blank row between itself and the text**, so its last field no longer runs into
the text's background.

**`textEditorIndentation(_:)` makes a `TextEditor` indent as a code editor does**: Tab and Shift-Tab indent and
outdent the caret's line or the selected lines, each one step to undo, and Return keeps the line's indentation. Without
it, Tab moves the focus, as before.

**`dialogButtonAxis(_:)` lays a dialog's buttons out side by side, or stacked**, for every `alert` and
`confirmationDialog` presented within a view. A confirmation dialog in a row keeps its stack's keyboard: it opens on
its first button, drawn at the trailing end with Cancel before it. A document's save question now always puts its
buttons in a row: Don't Save, Cancel, Save.

**`TestApp.bellsRung` counts the terminal bells an app has rung**, so a test can check that a refusal rang, as
`desktopNotifications` lets it check a notification.

**Ctrl-Shift-S sorts a `Table` by the previous column**, as Ctrl-S sorts by the next, where the terminal tells the
two apart (one speaking the kitty keyboard protocol). It is `RowAction.sortPreviousColumn`, rebindable like the rest.

**`TextEditor`'s find bar can match at the end of a word.** Its placements are now Contains, Starts With, Full Word
and Ends With, the four the Mac's find bar offers.

**Each tab of the settings panel keeps its state and its own scroll position.** Showing another tab of the panel
started the one left over, its `@State` lost, and every tab shared one scroll offset, so a tab opened scrolled to where
the last one was. Each tab now keeps both while another is shown, as a `TabView`'s tabs do, and a tab shown for the
first time starts at its top.

**A search stays under way while the focus is in its results or its scopes, as on macOS.** `.searchable`'s
`isPresented` and `\.isSearching` were `true` only while the search field had the focus, so Tab into the results or the
scopes ended the search. Now the search starts as the field takes the focus and goes on wherever the focus goes, as long
as the query is not empty. It ends with Escape in the field, the field's ✗ (which now ends the search as well as
emptying the field, as macOS's cancel button does), `dismissSearch`, or the focus leaving the field with nothing typed.
An app writing `isPresented = false` ends the search and keeps the query, where it used to empty it. Scopes show while
the search is under way, so a query left from a finished search no longer shows them.

**On Linux, ⌃Z and `fg` in a program the app hands the terminal to take the terminal back once.** The `fg`'s
continue could still reach the app after the hand-off ended, passed on late by the system's signal handling, and the
app took the terminal back a second time. The app now ignores a continue while the terminal is handed over, as it
already did across its own suspend.

**A frame dump is named `tui-frame (…).ansi`.** The file `Terminal`'s frame dump writes was still named
`tuikit-frame (…).ansi`, after the project TUI grew from; it is named for TUI now, and so is the Example's prefix for
pictures pasted into it.

**The colour picker's and the gradient editor's settings are kept under `tui.` keys.** The 256-colour palette's
Show Numbers choice is `tui.colorPicker.palette256.showNumbers` and the gradient editor's recent gradients are
`tui.gradientEditor.recents`, not `tuikit.…`. The old keys are not read, so each starts afresh once: the numbers
hidden, no recent gradients.

**A hidden view takes no pointer, and has no tooltip.** A tap gesture, a hover or a `.help` written round a `.hidden()`
view, as in `.hidden().onTapGesture { … }`, still heard the pointer over the blank it left, and its help showed as a
tooltip, under the pointer, under `.always` and for a focused view's help key. As in SwiftUI, where a hidden view can't
be interacted with and shows no tooltip in either order of `.hidden()` and `.help`, they hear nothing there now.

**A help inside a `.hidden()` view is no longer the help of a focused view round it.** A `.help` written inside a
hidden part of a `.focusable()` view was that view's help while it held the focus: the status bar showed it for the
help key, and it stood in front of the view's own `.help`, which the help key then didn't show. As in SwiftUI, where a
hidden view has no tooltip, it reaches nobody's help now. A hidden view's status-bar items stay, as SwiftUI keeps a
hidden view's toolbar items. Nor is a hidden picture the focused view's any more: Shift+F10 on a `.focusable()` view
opened the Copy Image menu of a hidden picture in it, unseen, and a shown picture beside a hidden one had none. Nor
is it a list row's: the cursor row's Shift+F10 and a list's Copy menu offered a hidden picture's Copy Image in the same
way.

**A disabled view is no focus stop for a `.contextMenu` written outside it.** In `.disabled(true).contextMenu { … }`,
and on a view that says `.disabled(true)` in its own `body`, the menu made the disabled view a Tab stop of its own, on
which Shift+F10, the Menu key and Ctrl-Return opened the menu, and a list's Shift+F10 opened such a row's menu. As in
SwiftUI, where a disabled view takes no focus, the keys reach it no more. A secondary click still opens it, its items
enabled, as SwiftUI's are; written inside the disabled part, as in `.contextMenu { … }.disabled(true)`, the menu still
opens with its items disabled. A focused view that disables itself in its `body` gives up the focus, as it did, and is
no longer drawn focused for the one frame in which it does.

**Inside tmux, an emoji with U+FE0F stays in its two cells whichever way tmux's `variation-selector-always-wide` is
set.** With the option off, tmux advances `⚠️`, `©️` or `1️` one cell, and every one sheared the rest of its row a cell
to the left. TUI now asks tmux for the option when it starts and again on a resize or when a terminal attaches, and
with it off sends such an emoji as it does to Apple Terminal, which lands in tmux and in a terminal that also advances
it one cell. A tmux too old to have the option is taken to do what its version does.

**List's type now matches SwiftUI's: `List<SelectionValue, Content>`; a selectionless list's `SelectionValue` is
`Never`.** `List` had a third generic parameter, its footer's type, and a list without a selection took `Int` for its
selection type, so SwiftUI code that names the type (a stored `List<Never, some View>`, a function returning one,
`extension List where SelectionValue == Never`) did not compile or did not apply. The `footer:` initializers are
unchanged and a list with a footer is the same type as one without. Code that spelt the old type drops the third
parameter, and writes `Never` where it wrote `Int` for a list without a selection. `SelectionValue` no longer has to be
`Sendable`.

**A split view's divider beside a box cut off on its side is a rule of its own.** A box wider or taller than its pane
of an `HSplitView`, a `VSplitView` or an inspector, cut off on the divider's side by the pane, a frame or a negative
padding, was still taken for a box whose edge lay along the divider, so the divider drew joins into the box's lines
where its edge wasn't, or vanished. The divider now joins only an edge that is drawn along it, and is a rule of its own
beside a box cut off there; a box cut off on another side still gives the divider its edge.

**A `@ViewBuilder` builds what SwiftUI's builds.** It no longer accepts `.some(view)` as a statement, and no longer
wraps a view in `Optional` when its result type is generic, as SwiftUI's doesn't: given
`func counted<C: View>(@ViewBuilder _ content: () -> C) -> C`, `counted { Text("x") }` is now a `Text`, not a
`Text?`. An optional expression still builds the optional, as before.

**`scrollTo` shows a list's row below its pinned section header.** A `List` that pins the header of the section
its rows are scrolled into put a row `ScrollViewProxy.scrollTo(_:anchor:)` scrolled to at the top, or scrolled up to,
under that header, where nobody could see it, and took a row already under it for one already shown. The row now goes
on the line below the header, as the keyboard's cursor does.

**A split view's divider joins a box by what the box draws, not by where it is hit.** A box under `.contentShape(_:)`
lost the marks of the cells its shape left out, its corners among them, so the divider beside it was a rule of its own;
it is the box's edge again, as under `.allowsHitTesting(false)` and `.disabled(true)`.

**A bordered `List`, a `Card` or an `AlertPanel` is a split view's divider too.** Beside a pane of an `HSplitView`, a
`VSplitView` or an inspector that draws one along the divider's side, the box's edge is the divider, as a `Panel`'s or
a bordered `Table`'s already was, rather than a rule in a column (or row) of its own beside it.

**A panel's title stays in its edge where that edge is a split view's divider.** A `Panel` whose top edge was the
divider of a `VSplitView` above it lost its title to the divider's line, which was drawn over every cell of the edge
that was not a line of the box's. The divider now leaves what a box writes into its edge as the box drew it.

**A `Panel`, a `.border()` or a `GroupBox` inside views of your own is a split view's divider too.** Where a pane of
an `HSplitView`, a `VSplitView` or an inspector draws a box along the divider's side, the box's edge is the divider
wherever the box sits in the pane's views, as a bordered table's already was. A padding between the box and the
divider, or anything else drawn along that side, keeps the divider a rule in a column (or row) of its own; before, a
box written straight into the pane drew the divider over its padding instead.

**`TestApp.wait(for:)` moves the clock on as it waits.** The clock stood still through a wait, so a toast posted through
`@Environment(\.notificationService)` never faded in and a wait for it timed out; a test had to `advance(by:)` first. A
wait now moves the clock on a frame (1/60 s) each time it looks again, never ahead of the machine's clock and no further
than its timeout, and draws the frames the app's views ask for at their own instants, as `advance(by:)` does: a toast
fades in, an animation plays and a `TimelineView` ticks while the test waits. A test that timed something after a wait
starts from `elapsed`, which the wait may have moved on.

**A `TestApp`'s screen read inside a pin of the terminal is drawn for it.** `KittyGraphics.withSupport(true) {
app.screen }` returned the screen drawn before, with no pictures, as the pin asked the app for no frame; a test had to
resize the app and back to see them. Reading the screen, or anything else a `TestApp` reads, now draws a frame when
what the terminal can do is not what the last frame was drawn for: whether it draws pictures or links, and its colour
depth under `ColorDepth.withCurrent(_:operation:)`. Read again outside the pin, the screen is drawn without it.

**A list row's selection shows over its colour.** A row given a colour with `.listRowBackground(_:)` in a `List` is
now filled with it from its selection mark's column to its far edge, and the list draws its selection and focus over
the colour, as a `Table` does: a selected tinted row looks selected, and turns its colour again once the selection
moves on. Before, the colour was drawn over the selection and hid it, as SwiftUI's on the Mac does. A view given to
the modifier is still drawn over the selection.

**A table row can have a background of its own.** `.listRowBackground(_:)` with a colour, on a `Table` cell's view, now
fills the cell's whole row: the selection mark's column, every cell and the gaps between the columns, over the stripe
and under a selected or focused row's highlight. Before, it filled the cell alone, and on a selected row it hid the
selection. A table can now tint its rows by what they hold, a heat map down a column of figures, say. SwiftUI's table on
the Mac ignores the modifier.

**A split view's divider above a table costs no row.** In a `VSplitView`, the divider above a bordered `Table` is
drawn into the table's top border, as it already was into a `Panel`'s or a `.border()`'s, and the divider above an
inset or surface table is the table's header row: drag the header up or down to move the divider. A click on a
column's title still sorts by it, and a drag along the header still moves or resizes a column, as the drag only takes
the divider when it goes up or down before it goes sideways. The divider is still a focus stop, the header lighting
while it holds the focus, and the arrows still move it. Beside an `HSplitView`'s divider, or an inspector's, a
bordered table's side is the divider in the same way. The table can sit inside views of your own, so long as nothing
in the pane is drawn above it.

**`scrollTo` in a long `List` or `LazyVStack` is faster.** In a `List` with no selection, `proxy.scrollTo(_:anchor:)`
read each row's id off the row it made for it, so a scroll to the 9,000th of 10,000 rows made 9,000 rows first. It now
reads the ids off the `ForEach`'s data, and the scroll takes about a quarter of the time it did. And a key no row's id
matches, which is looked for inside the rows, no longer lays each row out to look: a `List` takes about a third of
the time it did to find a tag inside its 9,000th row, or to give up on a key none of its 10,000 rows holds, and a
`LazyVStack` about half.

**A table in a narrow terminal keeps its header and every column it has room for.** In a horizontally compact size
class, such as a terminal narrower than 80 columns, a `Table` showed its first column alone and no header, as SwiftUI's
does on iPhone. Now it keeps as many columns as fit beside a first column of 20 cells: the column the rows are sorted
by first, then by the new `TableColumnContent.compactPriority(_:)`, then from the left. A first column wider than 20
cells is cut before any other gives way, and it stays alone only where not even one more column fits. Sorting from
the keyboard picks among the columns kept, and Copy and Copy As still copy every column. An app that set
`.environment(\.horizontalSizeClass, .regular)` on a table to keep its columns may not need to any more.

**Every `JSONFileStorage` over one file shares what it holds while any of them is alive.** A write through one is read
through every other at once, and redraws the views that read the key through any of them, as `UserDefaultsStorage`
suites already did. So a store made in a view's body, afresh each frame, no longer reads the file before the last
frame's store has saved a write to it, and no longer shows the old value.

**Under `.selectionFollowsCursor()`, Space and Return no longer empty a single selection.** On a Mac a
single-selection list can't be emptied from the keyboard, and in a list whose keys select as they move, Space and
Return now keep it: on the selected row Space does nothing, and Return only presses the row's button or follows its
link, as before. On another row, one the pointer moved the cursor to, they still select it, and a multiple selection
keeps their toggle. A master list with details beside it no longer needs to swallow Space to keep a selection.
Lists without the modifier are unchanged.

**A split view's dividers, and an inspector's, stay where they were left from one launch to the next.** When the
reader moves the divider of an `HSplitView`, a `VSplitView` or an inspector, the sizes are kept in the window's scene
storage, beside your app's `@SceneStorage` values, and the next launch puts them back, scaled to the terminal's size
then. A split nobody has resized starts afresh each time, as before. SwiftUI keeps these sizes only while the app
runs; for its behaviour, write TUI's `.splitViewRestoresSizes(false)` on a split view, or on a view that holds
several, and nothing is read or written for the splits in it.

**A document's save that fails is always reported.** One still under way when New or Open replaced the document, or when a later save began, failed without a word, so a Save followed by New and Don't Save could lose the edits unannounced.

**A file panel's locale changed while it is open keeps its type pop-up's choice, and writes its rows' sizes and dates anew.** The change reset the files shown to the caller's types whatever the pop-up said, and the rows already read kept the old locale's dates.

**A folder a file panel stopped reading part-way is read whole when it is next opened.** Going elsewhere while a folder in the list view's outline or the column view was being read kept the few hundred items read so far, as the whole folder, until the panel closed.

**A status-bar item named by the quit key takes the quit key again, whichever key that is.** `StatusBarItem(shortcut: Shortcut.quit, label: "close") { … }` replaced the bar's `⌃Q quit` but not the key, which went on quitting the app, since ⌃Q became the default quit key: no item could match a Control chord. Now an item with an action whose `shortcut` is the quit key's symbol (the environment's `quitShortcut.shortcutSymbol`) runs on every key press the quit key quits on, Shift-Q too under `QuitShortcut.q`, which used to quit past an item named `"q"`. No other item takes a Control chord. To ask before quitting rather than replace the quit, `dismissalConfirmationDialog` on the app's top-level content still asks for the quit key, the menu bar's Quit and a click on the bar's quit item alike.

**Pressing Escape in a `.searchable` query field after filtering all focusable results away now yields focus so the restored results take focus on the re-render instead of leaving focus trapped in the search field.**

**Active keyboard carries (`Ctrl+R`) are now preserved when a view switches mouse reporting off (`DragAndDropSession.cancelForLostMouseReporting`), while pointer-driven drags and reorders still cancel cleanly.**

**Pressing `F2` (settings) or `F1` (shortcuts overlay) while a deeper child modal, open dropdown menu, or quit-confirmation dialog holds focus now leaves the underlying overlay open instead of dismissing it underneath the active prompt.**

**Multi-column spanned flexible-width cells in `Grid` now mark their spanned columns flexible (when none already fills), allowing spanned flexible views like `Divider` or `.frame(maxWidth: .infinity)` to expand the grid to the proposed width.**

**`Image.sizeThatFits` now returns empty dimensions when proposed zero width or height across bare `Image`, `.resizable()`, `.scaledToFit()`, `.imageZoom(_:)`, unloaded placeholders, and `0×0` `.scaledToFill()`, matching `renderToBuffer`'s empty output.**

**`ASCIIToneCurve.Ramp.value(at:)` now ignores control points with `.nan` inputs instead of letting them act as the upper ramp endpoint.**

**A colour editor's hex channel field ignores a bare `0x` or `#` while it is typed, instead of resetting the channel to `0`; `GradientEditorPanel`'s undo restores the stop that was edited after another is chosen; and an editor panel's Cancel still works when the panel is presented again.**

**`ToneCurveEditorPanel` now clamps grabbed stops all the way to tone `0` when dragged into the left caption gutter, `ChannelCurveEditorPanel` registers point additions, deletions, and curve drags with `UndoManager`, and slider/colour undo in both curve panels targets the originally edited stop or channel instead of following later selection changes.**

**`DocumentSession` now supersedes stale asynchronous `open` and `save` completions, watches post-Save-As edits against the newly chosen `contentType`, and clears pending unsaved-changes prompt state whenever a replacement document is shown.**

**`TextEditor`'s find bar now queries current matches on every step or replace instead of acting on stale snapshot offsets, and `TextEditor` find replacements and context-menu commands now restore selection, caret, and undo history when writes are refused.**

**`TextWrapping` no longer strips non-breaking spaces, tabs, or ideographic spaces when folding overflowing lines under a `lineLimit`.**

**`String.truncatedToWidth(_:mode:atWordBoundary:forceEllipsis:)` now preserves SGR styling and balanced OSC 8 hyperlinks across word-boundary cuts and space trimming, and keeps a trailing blank that a reset closes on a mid-word `.tail` cut.** A space before a hyperlink's close or a new colour is still trimmed, so the ellipsis never dangles after a gap.

**`String.escapeSequenceEnd(from:)` now scans Unicode scalars instead of grapheme clusters, preventing trailing combining marks or modifiers from fusing with an ANSI terminator and splitting the escape sequence during cursor compensation.**

**`DatePicker` now clears in-flight numeric entry and its saved typing base when the active component, calendar, or bound date changes underneath it, preventing half-typed digits from leaking across component switches or overwriting external date updates.**

**`Button` now stops any held `.buttonRepeatBehavior(.enabled)` repeat timer as soon as `buttonRepeatBehavior` turns off (even while remaining enabled) and skips allocating timer storage on disabled buttons.**

**`DatePicker` `.stepperField` now stops its held arrow auto-repeat timer and clears arrow hover state when disabled or when `.datePickerShowsStepper(false)` hides the stepper mid-hold.**

**`Stepper` and `Slider` now stop any in-flight arrow auto-repeat timer and end their editing span when disabled mid-hold, preventing held arrows from continuing to step after disabling.**

**`TextEditor` now restores its caret and selection after a refused write before computing `caretLean` and publishing `$selection`, preventing rejected edits from leaving the selection binding out of sync.**

**`.labelsHidden()` on a `Section`, `ForEach`, or `Group` inside `Form` now hides labels of extracted `LabeledContent` and field controls and excludes them from label-column sizing.**

**`LazyVStack` and `LazyHStack` now offer remaining axis extent to flexible children (such as `Color` fills and `.frame(maxHeight/maxWidth: .infinity)`), preventing them from overflowing the stack window and getting dropped.**

**Collapsing an expanded folder in a file panel's list view now deselects hidden items inside that branch so they are not accidentally confirmed later.**

**`NavigationBar.padded(_:toWidth:height:)` now clips overflowing bar lines and hit-test regions to the target bar width instead of letting wide toolbar items overflow.**

**A `Table` with multi-line `.fit` columns rewraps them when it is widened, instead of keeping the width it wrapped to when narrow.**

**Undimmed modal sheets (`.presentationBackdropDimming(.hidden)`) and full-screen covers attached to subviews now strip hit targets from sibling controls outside the presenting subtree, keeping the entire backdrop inert to pointer input.**

**Grouped `Form` views (`.formStyle(.grouped)`) now size their width to fit their content by default (keeping scrollbars beside the hugged boxes), with `.formStyle(.grouped(fillsWidth: true))` available when full-width SwiftUI layout is desired.**

**Fixed `LazyVStack` uniform-row height measurement when multi-line rows overflow a height budget or exceed the viewport height, preventing scroll truncation past 4,096 lines and zero-width ideal-size collapses.**

**Added `View.presentationBackdropDimming(_:)` so modal sheets can leave the page behind them undimmed (`.hidden`) while keeping backdrop input inert.**

**Quadruple-clicking inside a bordered container (`.border()`, `Box`, `Card`, `Panel`, `GroupBox`, dialogs, alerts) now selects the container's entire interior, leaving quadruple-click outside a box to select the row.**

**Copying or cutting styled `TextEditor` selections (attributed runs, links, or syntax-highlighted text) now exports `text/html` alongside `text/plain` over OSC 5522.**

**Loaded raster `Image` views now offer a secondary-click "Copy Image" menu that copies the picture as `image/png` over OSC 5522 without adding a focus stop.** Shift+F10 opens it
from the keyboard on a list's highlighted row, or a focusable view, that holds the one picture.

**Colour pickers, curve editors, forms, navigation views, tables and the run loop no longer trap on extreme or non-finite sizes and positions.**

**`Canvas`, `GraphicsContext`, `MeshColourField` and `TUIFoundation` rendering paths clamp extreme and non-finite inputs cleanly.**

**`AnimationCycle` handles extreme `nowNanos - startNanos` deltas without `Int64` subtraction overflow or unreduced step traps.**

**`ScrollFollowMargin`, `PagingScrollTargetBehavior` and `Text` strike sweeps handle non-finite and extreme inputs without trapping.**

**`CellPoint` and `CGFloat.nearestCell` clamp finite coordinates safely within `±Int.cellReach` (and fold non-finite inputs to `0`).**

**`sanitizedProcessName` strips backslashes, Windows reserved characters and leading/trailing dot segments.**

**`InlineMarkdown` rejects attributes containing unterminated `/*` block comments.**

**Time format styles (`DateOffset`, `DateReference`, `Timer`, `ClockFace`, `TimeSpan`) respect locale clock-face punctuation and guard infinite or overflowing ranges.**

**`countedFrameworkString` matches region-qualified language tags to base plural rules, and `TUIStrings` telemetry counters wrap safely.**

**`Color.breathStep` and `Color.pulseRamp` bound non-positive and oversized sample counts.**

**`Palette` contrast, highlight and stripe helpers resolve semantic and system colours against `self`.**

**`Gradient` handles `NaN` stop locations and extreme finite spans without sorting traps or infinity overflow.**

**`Color.Resolved.byte` and `TUIStyling` channel conversions clamp `NaN` and infinities cleanly (with `Color.Resolved.byte` clamping `+infinity` to `255`).**

**`.mono(threshold:)` takes precedence over `.imageInkThreshold(_:)` in mono mode, and `Example` keeps Colour Mono and Characters Braille threshold sliders independent.**

**`FilePanel` draws its remote-machine notice right-aligned beside the prompt message or centred on the top row without an extra blank line above it.**

**`.privacy` redaction turns every character, spaces included, into bullets, one for each cell it takes, so hidden text keeps its width and nothing beside it moves. `.placeholder` skeletons are unchanged.**

**Off-viewport `LazyVStack` margin rows and focus probes isolate idle timeline wakes and volatile-read demands while preserving lifecycle and `@State` semantics.**

**Cycling `PhaseAnimator`s pause automatically when scrolled outside their enclosing scroll viewport.**

**Spaced `LazyVStack` rows stay at their exact vertical position on the first frame of an animated removal.**

**`TUITesting` flushes pending frames before event dispatch, saturates `advance(by:)`, aligns styles past zero-width scalars and honours cancelled `TestClock` sleeps.**

**`DocumentEditor` throws `CocoaError(.fileReadCorruptFile)` on invalid UTF-8 inputs.**

**`JSONLineStyler` consumes multi-byte UTF-8 continuation bytes cleanly after invalid escapes.**

**`Stepper`, `Slider`, `.threeSegment` tracks and `IndeterminateRenderer` guard `NaN`/overflow bounds and wide-glyph padding.**

**`ProgressView(timerInterval:)` formats its default label through `TimeSpan.clock` in the subtree's `.environment(\.locale, _)`.**

**Circular `Gauge` styles honour `.labelsHidden()`.**

**`Grid`, `LazyVGrid` and `LazyHGrid` guard extreme `.adaptive` proposals, match zero-width empty `GridRow` height and clamp `GridLayout` spacing mutations.**

**A `ControlGroup` in a pop-up menu draws as macOS draws one there: a `.palette` group as one row of its buttons side by side, showing their icons where they have them, which Left and Right move along and Up and Down leave; every other style as a submenu its label opens. An empty `ControlGroup` draws nothing.**

**An unlabelled `ControlGroup` in a pop-up menu titles its submenu as macOS does.** In the default style its submenu is
named by its controls' titles, joined by a slash: `ControlGroup { Button("Cut") {…}; Button("Copy") {…} }` is a
"Cut / Copy" submenu, where it had no title. A button whose label is an image alone adds nothing. In another style an
unlabelled group's submenu has no title, as before.

**A `.palette` `Picker` in a pop-up menu is one row of its options side by side, as a palette `ControlGroup` is.** It
was a submenu titled by its label. Left and Right move along the row, Return or a click picks the option, and Up and
Down leave the row. The selected option is drawn in the accent, as macOS tints it, and not checked;
`.paletteSelectionEffect(.custom)` leaves it unmarked.

**A split or pop-up `Menu` inside an `.equatable()` view opens and closes on a click.**

**Bitmap slicing, pixel-byte estimates and terminal-graphics scaling guard non-finite and overflowing bounds cleanly.**

**`Image` `.imagePlaceholder(_:)` keys follow a subtree's `.environment(\.locale, _)`.**

**`.fileDialogSystemIcons()` reads `\.terminalGraphics` at row render time and preserves `Group` children.**

**`FilePanelRemoteNotice` draws `!` instead of `⚠️` under `.ascii` text spelling.**

**Open `FilePanel` presentations update their labels on live `\.locale` changes, and multi-file `fileExporter` names localise `"Untitled"` in the subtree language.**

**A file panel that reopens in the folder its `.fileDialogCustomizationID(_:)` remembers keeps `.includeHiddenFiles` where no hidden-files choice was stored.**

**A file panel stops reading a folder as soon as it goes elsewhere, reloads or closes.**

**`ChannelCurveEditorPanel` and `ASCIIToneCurve.Ramp` handle `NaN` and extreme point coordinates without trapping.**

**Interpolated titles on `ColorPickerPanel`, `GradientEditorPanel`, `ToneCurveEditorPanel` and `ChannelCurveEditorPanel` follow `.environment(\.locale, _)`.**

**Colour swatches emit ASCII `o` and `x` indicators under `.ascii` text spelling.**

**Scrolling or moving through a colour swatch grid keeps the swatch under the cursor in view, rather than scrolling back to the first.**

**Multiple `ColorPicker` panels in one view receive distinct internal focus IDs.**

**`ColorPicker` clamps `NaN` channels, and `ColorPickerPanel` caps long numeric pastes before multiplying.**

**`StatusBar` transliterates tooltips and aligns translucent highlight regions under ASCII spelling.**

**Notification keyboard hints, automatic Close buttons and toolbar customisation previews follow their subtree environment.**

**Find shortcut listings from `.searchable` follow a subtree's `.environment(\.locale, _)`.**

**`DefaultToolbarItem(kind: .search)` preserves `.disabled` and `.environment(\.locale, _)` from the `.searchable` subtree.**

**`.presentationCornerRadius(_:)` passes its content's alignment guides through, as other modifiers that draw their content unchanged do.**

**Sheet detent grabbers align cleanly with wide CJK and emoji sheet titles.**

**Live docked sheets honour `.interactiveDismissDisabled`, and waiting alerts behind a live sheet no longer strand focus.**

**An alert's buttons follow `.disabled(_:)` and `\.isEnabled` set around them, and a disabled dialog cannot be moved or resized with the pointer.**

**Keyed `Dialog` titles, alert dismiss hints and dialog Move/Resize status-bar hints follow a subtree's `.environment(\.locale, _)`.**

**Unloaded images stay bounded under natural-extent zoom probes.**

**Multi-writer and soft `RenderCache` drains traverse hosted members and their descendants.**

**Right-clicking non-link words dismisses an open inline-link context menu cleanly.**

**Clipped overlays retain scroll-reveal metadata and hit-region clips when bounded to small terminals.**

**Closing a modal in a covered window restores focus cleanly to its presenting section when the window returns to front.**

**Scene-level `.environment(\.locale, _)` governs ASCII transliteration for both scene content and chrome bars.**

**Multi-rung size-dependent live `Text` keeps its subtree `.environment(\.locale, _)` across rung fallbacks.**

**Split-view sidebar/inspector toggles and divider hints follow a subtree's `.environment(\.locale, _)`.**

**Modal, sheet and popover Escape status-bar hints follow a subtree's `.environment(\.locale, _)`.**

**`Toggle` activation hints follow a subtree's `.environment(\.locale, _)`.**

**`IndeterminateRenderer` and `TransitionEffects` handle non-finite animation phases without trapping.**

**Narrow and hugging `Table`s align beside-content scrollbar hit regions with the drawn scrollbar column.**

**Row and column context menus tear down their focus section cleanly when dismissed mid-presentation by data or condition changes.**

**`List` titles and `.listEmptyPlaceholder` / `.tableEmptyPlaceholder` modifiers follow a subtree's `.environment(\.locale, _)`.**

**`.help(_:)` tooltips and toolbar customisation toggles follow a subtree's `.environment(\.locale, _)`.**

**Pop-up `Menu` and menu `Picker` open, choose and close hints follow a subtree's `.environment(\.locale, _)`.**

**Disabled sidebar section headers ignore reorder drags.**

**Disabled segmented `Picker`s remain registered with `canBeFocused == false` so focus identities stay stable.**

**Disabled menu `Picker`s and `RadioButtonGroup`s propagate `isEnabled == false` to their item and value labels.**

**Disabled `Slider`s propagate `isEnabled == false` to their min, current, max and tick labels.**

**Disabled `TextField`, `SecureField` and `TextEditor` controls suppress and close text-editing context menus.**

**Text drawn through a `GraphicsContext` with `TextCellAttributes` or filters draws about 3% faster.**

**`fileDialogMessage`, `fileDialogConfirmationLabel` and `fileExporterFilenameLabel` follow a subtree's `.environment(\.locale, _)`.**

**Disabled or hidden `NavigationStack` views ignore `NavigationBar` Back clicks and Escape back navigation.**

**`NavigationSplitView` empty-space clicks cover padded column bounds and ignore disabled or hidden columns.**

**`Settings` tab headers follow a subtree's `.environment(\.locale, _)`.**

**Selected multi-line `.bordered` tabs reverse every line in no-colour terminals.**

**Disabled tabs suppress context menus, drag/drop, swipe actions and hover lift.**

**`AlertScene` and `Text`-titled confirmation and dismissal dialogs follow a subtree's `.environment(\.locale, _)`.**

**`AlertScene(..., presenting:)` restores the previous focus section when its presented data clears.**

**Editable tokens inside `.searchable` keep their `Backspace` and `Escape` keys.**

**`Card` and `Panel` `LocalizedStringKey` titles follow a subtree's `.environment(\.locale, _)`.**

**`ColorPickerPanel` semantic colour-role names follow a subtree's `.environment(\.locale, _)`.**

**Pop-up `Menu`s dismiss stale popovers and ignore clicks when disabled.**

**Disabled colour grids and gradient stop chips ignore pointer input.**

**`LazyVGrid` and `LazyHGrid` prevent negative track spacing from collapsing layout sizes.**

**`GridLayout` clamps extreme `horizontalSpacing` and `verticalSpacing` values safely.**

**`ImageAdjustments` handles non-finite and extreme values without trapping.**

**`ColorChannelRow` clamps extreme and non-finite channel bounds cleanly.**

**`ToneCurveEditorPanel` handles empty stop lists without trapping.**

**Built-in English menu and accessibility labels use British English (`Customise Toolbar…`, `Differentiate Without Colour`).**

**Determinate Kitty-graphics progress and slider tracks defer pixel buffer allocation until `TerminalImageStore` misses.** Unchanged frames skip pixel synthesis cleanly.

**In-flight `Animatable` interpolations and `PhaseAnimator` pacing keep unchanged ancestor bodies and skip measure-pass lookups on settled subtrees.** Unanimated siblings and ancestors stay memoised while an animation runs.

**Open menu-bar menus, pop-up `Menu`s and `.contextMenu`s no longer widen by two columns on frames where the page starts an animated step.**

**`DitheringMode.floydSteinberg(strength:)` scales error diffusion across `0...1`, and Example's image inspector surfaces both monochrome threshold and dithering strength controls.**

**`ASCIIColorMode.mono(threshold:)` lets monochrome images specify an explicit `0...1` luminance pivot while `.mono` keeps automatic Otsu thresholding.**

**Automatic monochrome Otsu thresholds measure before `ImageAdjustments`, and `.noColor` adaptive popularity palettes keep both black and white poles.** Exposure adjustments now shift monochrome light/dark balance as expected.

**Braille image rendering (`.blocks(.braille)`) draws pure 2×4 ordered-dithered Braille dots without solid cell backgrounds.**

**Vertical `TextField`s (`axis: .vertical`) support Option-drag rectangular block selection.**

**`Table.onMove(_:)` accepts a collection `Binding` and registers undo and redo steps automatically.**

**`List` and `ForEach` `editActions` register undo and redo steps automatically.** Custom `.onMove(perform:)` and `.onDelete(perform:)` closures retain full control over their own undo registration.

**`TableColumn(_:value:format:)` formats key-path properties with a `FormatStyle` while keeping unchanged rows memoised across frames.**

**`.fileImporter`, `.fileExporter` and `.fileMover` panels open wider by default on wide terminals (up to 128 columns).**

**`Link` and inline Markdown hyperlink context menus offer `Open Link` whenever the host can launch a browser.**

**A focused `.page` `TabView` flanks its index strip with clickable breathing `◀` and `▶` arrows so focus stands out on low-contrast themes.**

**Clicking a `.page` `TabView`'s index dots jumps straight to that page.** Disabled pages ignore the selection.

**`.help(_:)` tooltips present as a floating `.popover` by default rather than in the status bar.** Pass `.tooltipStyle(.statusBar)` on a scene or view subtree to keep the status-bar presentation.

**Keyboard-revealed `.help(_:)` popovers anchor cleanly to `.focusable()` stops and duplicate-text controls.** Pressing `?` on a view with `.help` inside and outside `.focusable()` attaches the inner help's popover instead of dropping both, and siblings sharing identical help text draw a popover only on the focused control.

**A toast waits while the pointer rests on it or the focus is on it, and F6 reaches every toast.** Its time stands
still until both have left it, and then carries on where it stopped; one caught as it begins to fade comes back with
two seconds to go. F6 used to reach only toasts with buttons: a toast without any now takes the focus itself, and
Escape dismisses it.

**Notifications posted beneath an opening sheet finish fading in before pausing.** On-screen `.belowPresentations` toasts now complete their fade-in behind the dimmed backdrop rather than freezing invisible at zero opacity.

**Dialog Move and Resize stops and `.userResizable` handles step five rows on `Page Up` and `Page Down` for terminals that strip `Shift` from `↑` and `↓`.**

**Width-capped modals keep their border grips when resized past their maximum width.** `.sheet` and `.modal` presentations no longer pad blank cells outside a boxed dialog's width ceiling, eliminating dead steps when shrinking back while preserving persisted sizes across smaller terminal windows.

**A `.userResizable(height:)` `ScrollView` inside an outer `ScrollView` keeps its scrollbar, focus stop and mouse-wheel scrolling, and accepts an `initial:` size.** Example's ScrollView demo now opens with a scrollable viewport while still expanding on resize.

**`TextField` and `SecureField` advertise cascading `.onSubmit` actions in the status bar and localise submit and suggestion hints under `\.locale`.**

**`SecureField` redacts its placeholder prompt under `.redacted(reason: .placeholder)` and `.privacySensitive()`, matching `TextField`.**

**`TextField` and `SecureField` placeholders follow a subtree's `.environment(\.locale, _)`.** Placeholder layout, rendering and live `Text` prompts now inherit the field's locale, calendar, time zone and text case.

**`.fileImporter`, `.fileExporter` and `.fileMover` panels follow a subtree's `.environment(\.locale, _)`.** Default panel titles, confirmation buttons, `Untitled` names, column headers, controls and dialogs now draw in the subtree's locale.

**A `.searchable` field's default `Search` prompt follows a subtree's `.environment(\.locale, _)`.**

**Untinted `List` row separators and unfocused selection indicators blend over `enclosingSurface`.**

**Bouncing spinners and pulsing SF Symbols composite over their enclosing surface.** Inside a `TabView`, `List`, `GroupBox` or glass surface, faded steps blend into `enclosingSurface` rather than the root page background.

**Unfilled `.page` `TabView` dots compute contrast against `enclosingSurface` rather than the root page background.**

**A `.page` `TabView` reserves width for its dots row and keeps the active dot visible in a narrow frame.** Narrow pages in an `HStack` no longer clip the index strip, and narrow frames window long dot strips around the active dot.

**Keyed `ColorPicker`, `ColorPickerPanel`, `GradientEditorPanel`, `ToneCurveEditorPanel` and `ChannelCurveEditorPanel` titles follow a subtree's `.environment(\.locale, _)`.**

**Keyed `RadioButtonItem` labels follow a subtree's `.environment(\.locale, _)`.**

**Keyed `Tab` titles and `Tab(role: .search)`'s default title follow a subtree's `.environment(\.locale, _)`.**

**Keyed `TableColumn` headers follow a subtree's `.environment(\.locale, _)`.** Plain, Markdown-styled and `Text`-backed `TableColumn` headers now re-localise inside locale-overridden subtrees.

**Markdown-styled `Button` title keys follow a subtree's `.environment(\.locale, _)`.** Buttons whose localized title parses Markdown styling now re-read their key in the subtree's locale instead of freezing at construction time.

**Choosing an option in a `.navigationLink` picker or a `Picker` inside a `Menu` registers an undo step, matching the other picker styles.** Undo and Redo now step back and forward across selections made in navigation-link and menu-hosted pickers.

**Box-edged split-view dividers draw on `enclosingSurface` and keep short or half-boxed dividers single-mode.** Focused two-row boxed dividers retain their breathing highlight, and half-height boxed dividers no longer mix glyph modes on one line.

**Resize and sheet grabber grips draw against `enclosingSurface`.** `.userResizable`, dialog and sheet border grips now match an enclosing container surface rather than cutting holes to the root page background.

**Presented sheets, covers, alerts, popovers and menus clear their presenter's `surfaceBackground`.** Overlays launched from inside a lifted container now compute contrast and tinting against the page behind them.

**`⌃K` opens `Table`'s header menu on fixed-width columns too, anchored under the picked column.** Non-resizable `.width(_:)` columns with `.tableCopyCommands(.visible)` now participate in header menu navigation, and unidentified columns anchor the menu beneath their own header rather than at the table's centre.

**A table's `Copy` and `Copy As` read live `Text` cells at the frame's date and in the table's locale.** Live `Text` cells such as `Text(date, style: .date)` and `TimeDataSource` cells now resolve against the table's `\.locale`, `\.calendar` and `\.timeZone`.

**An empty `Table`'s placeholder is sanitised and transliterated just as a `List`'s is.** `Table` now passes its empty-placeholder text through `RenderContext.spelled(_:)`, stripping terminal escape sequences and honouring ASCII transliteration.

**Built-in navigation, editor, selection, document and table chrome follow `.environment(\.locale, _)`.** `NavigationStack`'s Back button, `TextEditor`'s find and replace bar, screen selection's `Copy` menu, document window buttons, `Table`'s `Hide Column`, `Copy` and `Copy As` menus and an empty `List`'s or `Table`'s default placeholder now resolve in the subtree's locale.

**Built-in button, search, link-menu and dialog labels follow `.environment(\.locale, _)`.** Role-only `Button(role:action:)` buttons, `ContentUnavailableView.search`'s title, an inline link's destination-popover `Copy Link` menu, a confirmation or dismissal dialog's implicit `Cancel` button and `.dialogSuppressionToggle`'s default label now draw in the language the subtree's `\.locale` names.

**Text control context menus (`Cut`, `Copy`, `Paste`, `Yank`, `Select All`) read TUI's own translations and follow a subtree's `.environment(\.locale, _)`.** They were previously resolved against the app's `Localizable` table at construction time rather than inside the subtree's locale.

**An app's `Localizable` table no longer overrides TUI's own words on a Space shortcut or in `NoTerminal.message`.** `KeyboardShortcut.displayString` for `key.space` and `NoTerminal.message` for `noterminal.*` now read TUI's own translations unless your app overrides them on purpose in `TUI.strings` or `LocalizationService.register(translations:)`.

**A split view's divider is the edge of a box beside it, and costs no column.** Where a pane of an `HSplitView`, a
`VSplitView` or an inspector draws a box against the divider — a `Panel`, a `.border()`, a `GroupBox` with no label —
the box's edge is the divider: the pane gets the column (or row) the divider took, and the edge is dragged, focused
and moved with the keys as the divider was, its grip the handle a resizable box's edge carries. Where both panes draw
boxes, they share one line, joined at its ends as a table's column rule is. Where a box doesn't reach the divider, the
divider draws its own rule there.

**A detented sheet of a `.border()`ed view, or of a `GroupBox` with no label, draws its grabber into the box's top edge.** That is what a sheet of a `Panel` or a `Dialog` already did: the sheet is its detent's height, with no rule above the box.

**An inspector can sit at the leading edge, or in a band across the top or the bottom.** TUI's own
`.inspectorPlacement(_:)` takes an `Edge` and places the inspectors in a view there: `.trailing`, where SwiftUI
puts one and where they stay unless you say otherwise, `.leading`, `.top` or `.bottom`. A band's rule moves with
Up and Down, five rows with Shift, or with the pointer, and its arrow hides the inspector, as a column's divider
and its ▶ do. A band starts 10 rows tall; a `.frame(minHeight:idealHeight:maxHeight:)` on the inspector's content
sizes it instead. The window's size never moves an inspector. When your app moves one, the view keeps its state,
and each edge remembers the size you left the inspector at there.

**A list can copy its rows as text too.** Add `.listCopyCommands(.visible)` to a `List` and ⌃C copies the selected rows as the text they show, one after another, and Copy ends the row's context menu. Section headers and footers are left out, and an outline's rows give their labels. On a row holding one picture, Copy Image follows Copy. A list has no columns, so it has no Copy As, as a table has. It's off unless you ask for it.

**A table can copy its rows as text: plain, tab-separated, CSV or Markdown.** Add `.tableCopyCommands(.visible)` to a `Table` and its row menu and header menu end with Copy and Copy As. Copy, and ⌃C while the table has the focus, put the selected rows on the clipboard as tab-separated text, which pastes into a spreadsheet. Copy As offers plain text with the columns lined up, tab-separated text, CSV and a Markdown table, for the rows the menu acts on, or every row. The text holds the columns the table shows, in their order, under a line of their titles, and each cell in full. ⇧F10 opens the row menu from the keyboard, and ⌃K then Return the header's. It's off unless you ask for it, as a SwiftUI table copies nothing of its own.

**Building on a Mac with an SDK older than macOS 26 stops at once and says what to install.** TUI needs the macOS 26 SDK, from Xcode 26 or Command Line Tools 26 (or newer), though your app still runs on macOS 15. An older SDK, such as Command Line Tools 16's macOS 15 SDK, used to give dozens of errors deep inside TUI and tens of thousands of warnings. Now the package says, before anything is compiled, that it needs the macOS 26 SDK and how to choose one: `sudo xcode-select --switch /Applications/Xcode.app`, or `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` for one shell.

**Escape, and a key typed after it while an app starts, are two keys.** At startup an app asks the terminal a few questions, and what you type meanwhile waits until the answers are in. The pause after an Escape, which is all that tells the Escape key from the Option prefix of the next key, was lost while it waited: Escape and then ⌃Q, typed half a second apart, arrived as one chord, ⌥⌃Q, and the app didn't quit. A terminal that answers none of the questions keeps the keys waiting for about two seconds, and one that answers for a round trip a question, which over a slow connection is long enough to type in. The pause is now kept, so each key arrives as you typed it, and Option chords still arrive as chords.

**A closure held in a variable can be a button's action with a `String` title, and a hover action or an animation
completion, as in SwiftUI.** `Button(title, action: closure)`, with `title` a `String` and `closure` a plain
`() -> Void`, didn't compile in the Swift 6 language mode and drew a warning in the Swift 5 mode, though SwiftUI takes
it. Nor did `Button(title, role:action:)`, `Button(title, systemImage:action:)` or
`Button(title, systemImage:role:action:)`, nor `.onHover(perform:)`, `.onContinuousHover(coordinateSpace:perform:)`,
`withAnimation(_:_:completion:)` or `Transaction.addAnimationCompletion(_:)` given such a closure. Now each takes it
and runs it on the main actor. A literal title is still a key that's looked up, and a closure written in place is still
the main actor's wherever you write it.

**A main-actor method can be a button's action, a hover action or an animation completion in the Swift 5 language mode
without a warning, as in SwiftUI.** In a
`@MainActor` type, `Button("Duplicate", action: duplicate)`, with `duplicate` one of its methods or a
`@MainActor () -> Void` it holds, drew "converting non-Sendable function value to '@MainActor @Sendable () -> Void' may
introduce data races" in the Swift 5 mode, where SwiftUI says nothing. So did `Button(_:role:action:)`,
`Button(role:action:)`, `Button(action:label:)`, `Button(role:action:label:)`, `Button(_:systemImage:action:)` and
`Button(_:systemImage:role:action:)`, and `.onHover(perform:)`, `.onContinuousHover(coordinateSpace:perform:)`,
`withAnimation(_:_:completion:)` and `Transaction.addAnimationCompletion(_:)` given such a method. Now none does, and
the action still runs on the main actor.

**iOS SwiftUI code compiles where TUI has the same thing, and otherwise says what to write instead.**
`ToolbarItem(placement: .navigationBarLeading)` and `.navigationBarTrailing`, iOS's earlier names for `.topBarLeading`
and `.topBarTrailing`, now place an item at the ends of the top bar. The commonest iOS-only spellings, which used to fail
with "cannot find in scope" or "has no member", now fail with a message that says why a terminal has no use for them
and names TUI's way to do the same: the on-screen keyboard's settings (`.keyboardType` points at `.textContentType`),
the navigation bar's and the status bar's modifiers, `.hoverEffect`, the wheel picker styles, the older `Alert`,
`ActionSheet` and `\.presentationMode`, the UIKit bridges (`UIViewRepresentable`, `Color(uiColor:)`,
`Image(uiImage:)`, `@UIApplicationDelegateAdaptor`) and UIKit's own types, such as `UIColor`, `UIApplication`,
`UIScreen`, `UIDevice` and the haptic feedback generators. Coming from SwiftUI has a section on them.

**`Picker` has iOS's navigation-link style, `.pickerStyle(.navigationLink)`.** In a `NavigationStack` the picker is
one row, its label and the current value, that opens the options on a screen of their own, the selected one ticked.
Return or Space opens them; choosing one sets it and comes back, the focus on the row again, and Esc comes back
without changing it. Outside a stack there is nowhere to go, so the row is drawn disabled, as a `NavigationLink`
there is. The Pickers page of the Example app has one.

**A view in a tab can hide its tab view's strip: `.toolbar(.hidden, for: .tabBar)`.** `ToolbarPlacement.tabBar` names
the strip of the `TabView` a view is drawn in, and `.toolbar(_:for:)`, SwiftUI's earlier name for
`.toolbarVisibility(_:for:)`, is here too, for every placement. A screen pushed onto a navigation stack in a tab
that says `.hidden` takes the strip away, a frame later, while it is shown, and its content has the rows; going back,
with Esc, brings the strip back. `.visible` and `.automatic` leave it shown. A background stated for the tab bar
changes nothing, as on macOS. The Tab Views page of the Example app has a reading screen that does it.

**`TabView` has iOS's paging style, `.tabViewStyle(.page)`, and its index style, `.indexViewStyle(.page)`.** The tabs
are pages, shown one at a time over a row of dots, `● ○ ○`, that marks the page on screen; there is no strip of
titles. Tab to the dots, and ← and → turn the page, stepping over a disabled one and stopping at the first and the
last. The arrows turn it from inside the page too: a control that uses them, such as a text field or a slider, keeps
them, and from one that doesn't, such as a button, they turn the page and the focus moves to the new page's first
control. `.page(indexDisplayMode:)` hides the dots with `.never`, and that is how a keyboard turns the pages then; a
page with nothing to focus makes the tab view itself the Tab stop, its dots drawn over the page's bottom row while it
has the focus. `.always` shows them for a single page, and `.indexViewStyle(.page(backgroundDisplayMode:))` says when
they sit on a chip of their own. The page turns at once, as a tab does.

**Changed: the size classes follow the terminal's size.** `\.horizontalSizeClass` is `.compact` in a terminal
narrower than 80 columns, and `\.verticalSizeClass` in one shorter than 24 rows; otherwise both are `.regular`, as
before. They change as the terminal is resized, so in a small terminal a split view collapses, a popover becomes a
sheet, a sheet fills the screen, a table shows its first column and a tab view's bar becomes its one-row strip, as
they would on a phone. A class an app writes with `.environment(_:_:)` still wins: write `.regular` at the root to
keep the full layout however small the terminal.

**Added: `.listRowSpacing(_:)` and `.listSectionSpacing(_:)`.** They put blank lines between a list's rows and
after its sections: whole lines, since a terminal has no smaller step. `.listSectionSpacing` takes
`ListSectionSpacing`'s `.default`, `.compact` or `.custom(_:)`, or a number, and works on a whole list or on one
section.

**Added: `.searchable(…, placement: .navigationBarDrawer(displayMode:))`.** The field is drawn at the top of the
searchable view, as every placement's is, in both display modes: a terminal has no pull-down gesture to bring a
tucked-away field back, so `.automatic` keeps it shown, as `.always` does.

**Added: `.listStyle(.grouped)`, iOS's grouped list.** It is `.insetGrouped` without the inset: the same headers,
footers and rows, with no box round them, so the rows run to the list's edges. `GroupedListStyle()` spells it too.

**A `Group`, an `if`/`else` or a bordered view an `if` removes from a lazy stack loses its state.** In a `LazyVStack`,
`if show { Group { a; b } }`, `if show { if c { a } else { b } }` or `if show { field.border() }` hidden and shown
again brought its views back with the state they had when they went: the text typed, a toggle's value, a scroll
position. One view in an `if` started afresh, as in SwiftUI, and now so does every view such structure holds, with a
transition written on it or not.

**Custom Views and Coming from SwiftUI now describe building views off the main actor as it is.** Custom Views opened by saying a view can only be built on the main actor, which its own later section contradicted, and both articles still described `View` as not `@preconcurrency`. A view of your own with a generic field or an `init` of its own, built in a nonisolated function, draws a warning, as in SwiftUI.

**A new article, Drawing Your Own Views, shows every way to make a view look the way you want.** It starts with composing views, moves on to shapes, gradients, canvases and pictures, and ends with a view that draws its own cells through `Renderable`, with what such a view gives up and how to wrap it in one that holds its state and takes its keys. Every sample in it is compiled and checked by a test.

**A new article, Differences from SwiftUI, lists what TUI does differently on purpose.** Each entry says what SwiftUI does, what TUI does, why, and what to change when porting: from sizes in cells and ⌘ shortcuts on Control, to list cursors, text styles, animation and windows. Coming from SwiftUI links it.

**The documentation's Under the Hood section is gone.** Its three articles, Architecture, Inside the App Lifecycle and Render Cycle, described TUI's internals rather than its API, so they now live with the developers' documents in the repository (`Documentation/How TUI works/`). What an app needs from them is in the public articles: Keeping Your App Fast has a new section on finding a view that doesn't update, State Management says how TUI tells one view from another, Scenes, Phases and Quitting covers handing the terminal to another program, and Keyboard Shortcuts has the order in which a key is offered to handlers. The module index moved to Go Deeper, and the types the section listed to the collections where you'd look for them.

**A modifier on a `Group` or a `ForEach` reaches each member, and the container still lays out each one.**
`Group { a; b }.contextMenu { … }`, `.onHover(perform:)`, `.overlay { … }`, `.focusable()`, `.onKeyPress(…)`,
`.listRowBackground(_:)`, `.swipeActions { … }` and some seventy other modifiers made their content one view, its
members stacked in a column: a `VStack` didn't space them, an `HStack` didn't put them side by side, a `List` made
them one row (losing each member's tag and selection), and a `Section` under one stopped being a section. As in
SwiftUI, the modifier is now put round each member, which stays a child of its own: each member has the context menu,
each list row the background, and a preference written on the group is reduced from each member's value. A
`.transition` written on a group, a `ForEach` or an `if`/`else` in an `if` plays each member's removal where it was.
Six that SwiftUI applies to the group as one view still do so: `.focusSection()`, `.onGeometryChange(…)`,
`.onScrollVisibilityChange(…)`, `.inspector(…)`, `.toolbar(removing:)` and `.searchable(…)`. A sheet, an alert, a
confirmation dialog and a navigation destination still draw the group as one view here, where SwiftUI hands its
members on and presents once; so do `.popover`, `.toolbar { … }`, `.sensoryFeedback` and the others whose copy per
member would show twice what was written once (SwiftUI shows such a popover twice).

**`scrollTo` finds a tag written on or inside a `ForEach` row.** `proxy.scrollTo(_:anchor:)` found a row of a
`ForEach` by its element's id only, so `.id("intro")` on a row's view, or on a `Text` inside it, was not scrolled to
in a `VStack`, a `LazyVStack` or a `List`. Now a key no row's id matches is looked for inside the rows, which are built and measured
in order until one holds it, once per call; a scroll to an element's id builds no row to look, as before. SwiftUI finds
a tag on a row's own view, as TUI now does, but not one inside the row of a `LazyVStack` or a `List`, where TUI finds it
too.

**Tab from a row of a `LazyVStack` goes on past any number of rows with nothing to focus.** Tab and Shift-Tab looked
no more than 64 rows on from the focused row for the next with something to focus, so past a longer run of text, or
of disabled controls, the focus went back to the start of the stack, or left it, and the rows beyond were out of reach
by keyboard. They now go however far, as in a `VStack`. The run is looked through on the frame the focus moves, and
not again while the focus stays put and the rows' data is the same; rows whose data isn't `Equatable` are looked
through again after each key, and on no frame without one. The rows looked at keep no state, run no `onAppear` and
leave nothing behind, so the frames after the key are as quick as any other. A frame that changes nothing asks none
of the rows beside the focused one either, where it used to ask up to 64 each way. Tab past 99,999 rows of text takes
up to 0.6 s in a release build, whether or not the rows' data is `Equatable`. In a stack whose rows are all one
height, the two screens of rows passed last on the way to the new focus, and the screen past it, are drawn once more
and kept while the focus stays there, so scrolling a screen either way from where it landed draws almost nothing new
when the rows' data is `Equatable`. A row with a control in it is not kept, and is drawn when it comes on screen. The
rows beside the focused one, where Tab and Shift-Tab go next, are no longer drawn afresh on every frame to see whether
they still hold a control, nor again when the focus comes back on screen: a still frame in a stack of buttons draws
the focused row alone.

**A `@FocusState` or a `.defaultFocus` naming a row a `LazyVStack` has not built focuses it.** A lazy stack builds only
the rows on screen, so writing `focus = 300`, or a default naming that row, left the focus where it was, or gave it to
the first control, because nothing in row 300 had registered. The stack now looks for the row as an eager stack's rows
are found: first the row whose `ForEach` id is the value, the usual `.focused($focus, equals: item.id)`, built alone
without the rows before it, and only where that row does not bind the value, the rows one by one. The row is focused
and scrolled into view. The rows are looked at outward from the screen, a few milliseconds of them on each frame while
the frames go on drawing, until the row is found or every row has been looked at, so no row is out of reach and no frame
is slow. A key, a click or the app moving the focus meanwhile ends the search, so a late find never takes the focus from
where it was put, and a newer write replaces it. A value no row binds is looked for once while the rows stay the same,
however often it is written, and the rows looked at keep none of the state drawing them made. In a release build a search takes about 4 ms of
each frame: a row 100,000 rows down, bound by a value that is not its id, is found in about ten seconds, and 10,000 rows
are looked through in under a second.
A default whose control has not been drawn anywhere yet waits one frame, so a default on a field beside a long lazy
stack walks none of its rows; that frame shows nothing focused, rather than the first control. SwiftUI's lazy stack
does neither, as it does not make the row: this is a deliberate difference.

**The arrow and page keys never land on a `.selectionDisabled()` row out of sight.** A `List` routed Up, Down, Page
Up and Page Down around such a row only once it had been drawn, so with the cursor at the window's edge, or the wheel
having scrolled it away, a key could land on a row out of sight that may not be chosen. The keys now look at the rows
they would land on that no frame has drawn, building them without drawing them, and walk on past every one that
refuses, to the next row that may be chosen; where every row to the end refuses, the cursor stays. What they learn is
kept, so pressing the key again over the same rows builds nothing, and a key over drawn rows builds nothing as before.

**A `print` in an app, or a library's log, no longer writes over the screen.** While an app has the terminal, what it
writes to standard output and standard error is kept, in the order it came, in a file of its own rather than written
through the frame, where it stayed until the next F5. When the app quits, or calls `exit()`, it is written out under the
shell's prompt, standard output's to standard output and standard error's to standard error, all of it, and the file is
deleted. A suspend (⌃Z) or `\.handOffTerminal` gives the program it hands to the real streams, and keeping starts again
after. After a crash the file is left, and the shell is told where it is. Standard error redirected to a file isn't
kept, and nothing is where standard output isn't a terminal. `TUI_CAPTURE_OUTPUT=0` lets output through as before, and
`1` keeps it even under a debugger, where by default it goes to the debugger's console.

**What an app has printed can be read while it runs: View ▸ Message Log.** The kept output, in a sheet over the window,
scrolled to its end, standard error's lines marked and in the error colour; it is read from the file a screenful at a
time, so a long run costs no memory. The first write to standard error puts up a quiet toast, one that counts on
rather than stacking more, whose Show Log button (F6 reaches it) opens the sheet, so an app without a menu bar shows it
too.

**A `.defaultFocus` naming a row off screen focuses it in a long grouped `Form` or `GroupBox`.** Past 256 rows in a
scroll view, these containers build only the rows on screen, so the row a default named, `.defaultFocus($focus, 300)`,
had not been built when the default was applied, and the first control took the focus instead. As these containers do
drawn whole, the row is now found, focused and scrolled into view, and the first control is not focused on the way. A
`LazyVStack` now does the same (above).

**The tone curve and channel curves panels have their titles in the app's language.** `ToneCurveEditorPanel` and
`ChannelCurveEditorPanel` given no title were titled "Tone curve" and "Channel curves" in every language. They are TUI's
words now, in all seven languages, worded as macOS words them where it has the words ("Farbtonkurve", "Courbe
tonale", "トーン曲線"), and they follow a subtree's `\.locale`. The English is as it was, and a title you give is drawn
as given.

**TUI asks a terminal it can safely ask which of its modes it recognises, and shows the answers.** At startup, on the
colour exchange every app already makes (so no extra round trip), a terminal identification shows safe to ask is sent
DECRQM for bracketed paste, synchronized output, grapheme clustering, colour-scheme reports and in-band resize:
iTerm2, Ghostty, Warp, GNOME Terminal, xterm.js, Windows Terminal and the classic console, the terminals TUI has
measured but not modelled, and any terminal that answered XTVERSION. Never Apple Terminal, which prints the question,
nor through tmux or another session keeper. TUI takes the terminal at its word, unless it has measured that terminal
answering that mode wrongly, and `TerminalClientQuirks` shows what it said and what TUI made of it. A terminal that
sends the question back is not asked again. A terminal that says synchronized output does nothing there has no frame
held (GNOME Terminal, the classic console and Tabby say so); `TUI_SYNCHRONIZED_OUTPUT=1` still holds them. One that
says bracketed paste does nothing is not asked for it again when the app resumes, nor one that says the same of
colour-scheme reports for those. A terminal TUI has no model of that says it can cluster graphemes, and has it off, has
it turned on while the app runs, as Ghostty already had, so it draws text as TUI lays it out; it is put back on exit.

**A terminal named by its environment but not modelled by TUI is asked who it is too.** XTVERSION and its Device
Attributes ride the first exchange it is already sent, so no extra round trip: its reply makes it safe to ask about its
modes, and a reply naming another terminal wins over a `TERM_PROGRAM` inherited from the terminal it was started in.
`TerminalClientQuirks` says when that happened. Your `TUI_TERM_PROGRAM` still wins over the reply.

**The machinery a container uses to resolve its children is no longer public API.** `ChildView`,
`ChildViewCollection`, `ChildInfo`, `ChildViewProvider`, `LazyChildViewProvider`, `ChildInfoProvider`,
`ExplicitIDProviding`, `ZIndexProviding`, `SpacerProtocol` and `DrawsContentUnchanged` are internal to TUI's own
modules now, with the `childViews(context:)`, `childInfos(context:)` and `childViewCollection(context:)` members that
`ForEach`, `Group`, `Section`, `TupleView` and the other content views had because of them. None of them is SwiftUI
API, and nothing an app writes, a `Renderable` view of its own included, needed them; they were public only because
public views conform.

**`ViewIdentity` and `RenderContext.identity` are no longer public API.** A view's place in the tree is TUI's own
bookkeeping, for its state, its caches and its animations; a view that draws itself reads its size and environment
from the context, never its identity. `RenderContext(availableWidth:availableHeight:environment:)` is still public; the
initialiser that also took an `identity:` is not.

**The scroll, environment and focus bookkeeping behind TUI's views is no longer public API.**
`ScrollViewHandler`, `ScrollAxis`, `ScrollableOffsetState`, `ScrollGlide`, `WheelEdgeHold`, `ScrollbarRepeat` and
`ScrollOverscrollState` (a scroll view's position and motion), `EnvironmentResolvable` (how `@Environment`,
`@AppStorage`, `@FocusState` and the other wrappers are handed the environment), `AlignmentGuideProviding`,
`FocusStateStore` and `AnimationCompletionTracker` are internal to TUI's modules now. None of them is SwiftUI API. A
scroll view is driven through `ScrollViewReader`, `ScrollPosition` and the scroll modifiers, as in SwiftUI.

**`Layout` is nonisolated, `Sendable` and `Animatable`, as SwiftUI's is.** A layout was main-actor isolated, so one
written for TUI that read main-actor state wouldn't move to SwiftUI, and a layout couldn't be used from nonisolated
code. Now a layout is a `Sendable` value, and `LayoutSubviews` and `LayoutSubview` are `Sendable`, as in SwiftUI; a
subview's members are nonisolated and assert the main actor, where a layout is always called. A layout of the app's own
that held a class must make it `Sendable` (a `@MainActor` class is) or hold a value instead, and one that reads or
writes main-actor state must take it as a property, set where the layout is made, or reach it in
`MainActor.assumeIsolated { … }`, exactly as with SwiftUI.

**`Animatable`, `Keyframes` and `KeyframeTrackContent` are nonisolated, as SwiftUI's are.** They were main-actor
protocols, so code generic over them had to be on the main actor too; now a shape's arithmetic or a keyframe track
can use them from anywhere. A view of the app's own that is also `Animatable` now says where its `animatableData` runs, as
it must in SwiftUI in the Swift 6 language mode: write `nonisolated var animatableData` (the usual choice, when it only
reads and writes the view's stored values), or state the conformance `@MainActor Animatable`. Without either, the
Swift 6 mode reports that the conformance "crosses into main actor-isolated code". `@Animatable` writes a
`nonisolated` property for you. `TextRenderer`, `VisualEffect` and `KeyframeTimeline`, which refine or use them, are
nonisolated too, as SwiftUI's are; a text renderer or keyframe track of the app's own needs no change.

**The style protocols are main-actor protocols and no longer require `Sendable`, as SwiftUI's are.** `ButtonStyle`,
`PrimitiveButtonStyle`, `ToggleStyle`, `LabelStyle`, `ProgressViewStyle`, `MenuStyle`, `GaugeStyle`, `FormStyle`,
`GroupBoxStyle`, `ControlGroupStyle`, `DatePickerStyle`, `DisclosureGroupStyle`, `LabeledContentStyle`,
`NavigationSplitViewStyle`, `TabViewStyle`, `TableStyle` and `TextEditorStyle` are `@preconcurrency @MainActor`;
`ListStyle`, `PickerStyle` and `TextFieldStyle` are plain protocols. Each refined `Sendable` before, so a SwiftUI style
that holds the app's model, a class, or a closure did not compile here; it does now. A style of the app's own that
relied on being `Sendable` itself, sending one to another actor say, needs to state `Sendable` on its own declaration.
TUI's own styles (`.bordered`, `.plain`, ...) are still `Sendable`, where SwiftUI's are not. A style of the app's own that is `Equatable` (as
`ButtonStyle`'s documentation suggests, so memoization stays on beneath it) writes its `==` as `nonisolated static
func ==`: the one the compiler would write is on the main actor, which the Swift 6 mode refuses, as in SwiftUI.
`Theme` is no longer `Sendable`, because it holds a button, list and picker style; a `Theme` kept in a global or a
static now needs `@MainActor` on that declaration.

**`View`, `ViewModifier`, `App`, `Scene`, `TabContent`, `DropDelegate`, `TableRowContent` and `TableColumnContent`
are `@preconcurrency @MainActor`, as SwiftUI's are.** They were plain `@MainActor`, which was stricter than SwiftUI
only for code built in the Swift 5 language mode: there a conformance or use the compiler couldn't prove was on the
main actor is now a warning, as with SwiftUI, rather than an error. Nothing changes in the Swift 6 mode, and no app
needs to change. `NoTerminal` is `Sendable`, so an app's `runWithoutTerminal(_:)` built in the Swift 5 mode isn't
warned that its argument crosses into the main actor. `CustomAnimation` is `@preconcurrency` for the same reason, as
SwiftUI's is.

**A lazy stack's, a `List`'s and a `Table`'s rows glide to their new places under an animation.** Inside
`withAnimation`, a row inserted into or removed from a `LazyVStack`, a `LazyHStack`, a `List` or a `Table` moved the
rows around it at once, where an eager stack's glide there, as SwiftUI's do in every container. They now glide too, in a
scroll view or not; in a lazy stack the rows below a removal glide up over it while it plays where it was, and in a
`List` or a `Table` the row removed still goes at once. So do the rows of a grouped `Form` long enough (past 256 rows)
to be drawn as one, as the same form drawn whole already did, and the rows of a `GroupBox` or a `DisclosureGroup` of any
length. A scroll still moves nothing, nor do the rows a scroll view keeps where they are when rows come above them. A
row the container had not drawn before the change, which the change brings on screen, glides in from past the edge of
the screen with the rows beside it, as SwiftUI's do. Under Reduce Motion, or without an animation, rows
move at once as before.

**TUI says where each answer about the terminal came from, and can name a terminal it knows only second hand.**
`TerminalCapabilities.provenance(of:)` answers `configured` (the app, a test or a `TUI_*` switch), `queried` (the
terminal said so this session), `measured` (TUI's own record, with the terminal's version and the date where it has
them), `secondHand` (another project's table, or the terminal's own documentation: unverified by TUI) or `unknown`.
`TerminalClient.profile` names the terminal: a measured program's profile, or one TUI knows only from another
project's table (`TerminalClient.Profile.isSecondHand`), which keeps `program` `.unidentified`, so nothing is repaired
there, and which `TerminalClientQuirks` shows as second hand with its source. Such a terminal's sources may settle
only the text decorations their method was judged sound for, and TUI then draws those; see
`Documentation/Terminals/Second-hand terminal sources.md`. `TerminalCapabilities.supported` and `unsupported` are
read-only properties now rather than constants, which changes no call site. Contour, Rio, Tabby and WezTerm, measured
with TUI's own probes but not modelled, are named too, as measured, also over ssh by their Device Attributes and
XTVERSION replies; their `program` stays `.unidentified`, so nothing is repaired there either, and
`TerminalClientQuirks` lists what their probes saw. Sixteen more terminals are named second hand from ucs-detect's
published runs (foot, kitty, Alacritty, st, Konsole, xterm, mintty, mlterm, terminology and others), each only by a
string that is its own, and `TerminalClientQuirks` shows what those runs saw; nothing is repaired or switched on for
them.

**A lazy stack's rows glide to their new places under an animation.** Inside `withAnimation`, a row inserted into or
removed from a `LazyVStack` or `LazyHStack` moved the rows around it at once, where an eager stack's glide there, as
SwiftUI's do in every container. They now glide too, in a scroll view or not, the rows below a removal gliding up over
it while it plays where it was; so do the rows of a grouped `Form` long enough (past 256 rows) to be drawn as one, as
the same form drawn whole already did. A scroll still moves nothing, nor do the rows a scroll view keeps where they are when
rows come above them; a row the stack had not drawn before the change is placed directly. Under Reduce Motion, or
without an animation, rows move at once as before.

**A `Section` with a modifier on it is still a section, whatever the modifier.** `Section("A") { … }.foregroundStyle(.red)`,
`.tint(_:)`, `.disabled(_:)`, `.opacity(_:)`, `.onAppear(perform:)` and some thirty other modifiers made a section one
plain view to the containers that read sections: a `List` drew it as one row, its rows losing their selection, tags
and badges; a menu, a picker and a lazy grid lost its header and separators; `Group(sections:)` and
`ForEach(sections:)` didn't count it. Only the environment writes, `.padding` and a few others were seen through. As
in SwiftUI, a modified section is now a section in each of them, under any stack of modifiers and in a `ForEach` of
sections, the modifier applied to each of its parts: `.disabled(true)` disables each of a menu section's items, and
`.onAppear` runs once. A section with no header under `.padding` no longer draws an empty header line in a menu.

**Tab brings the focused row into view in a long section of a grouped `Form`.** In a section whose loop passes 256
rows, once the wheel had scrolled the focus off screen, Tab and Shift-Tab moved the focus to the next row but left the
form where it was. The section's rows were laid out two cells wider than its box, and the cut back to the box lost
where the focused row was. They are now laid out at the box's width, and the row comes into view as it does in the
form drawn whole.

**A `@FocusState` set to a row off screen focuses it in a long grouped `Form` or `GroupBox`.** Past 256 rows in a
scroll view, these containers build only the rows on screen, so the row a binding named, `focus = 300`, had never been
built, nothing it bound had registered, and the focus stayed where it was. As SwiftUI's grouped form does, and as
these containers do drawn whole, the row is now found, focused and scrolled into view. So is a `LazyVStack`'s (above).

**A modifier on a loop or a section in a `Form` applies to each row.** `ForEach(items) { … }.disabled(locked)` or
`Section { … }.environment(\.locale, locale)` in a form made the loop one plain row, drawn whole: its labelled rows
weren't laid out as the form's, and a grouped form of more than 256 rows built every row on every frame, every
`onAppear` at once. Each row now carries the modifiers and stays the form's row, as in SwiftUI, and a long loop builds
only the rows on screen. This covers the modifiers a stack hands each of a loop's rows (environment and style
modifiers, `.disabled`, `.opacity`, `.tint` and the like); one a stack draws around the loop, such as `.padding`, still
makes the loop one row.

**Undo in a text field or editor survives the app's own rewrite of the typing, and can survive its other writes.** Any
write of the app's to a `TextField`'s or `TextEditor`'s bound text forgot its undo history, so a field whose `onChange`
upper-cased what was typed had nothing to undo. Now a write in the update of the person's edit (such an `onChange`) is
folded into the person's step, and undo gives back the text before the key; a write for which the app registers a step
of its own with `\.undoManager` in that update (an autocorrection) is that step, undone before the typing; and a write
made in `withTransaction(\.preservesTextUndo, true) { … }`, a new `Transaction` property, keeps the person's steps,
moved around the app's edit. Any other write is still a barrier undo stops at, and undo never brings back a text that
never was.

**A row's or undo's hint names no key the terminal keeps for itself.** `RowShortcuts.hint(for:on:commandKey:)` and
`UndoShortcuts.hint(for:on:commandKey:)`, given an app's `\.terminalCapabilities`, passed over a key the terminal sends
as another, but not one it keeps for a binding of its own, as a menu and the status bar do: in Windows Terminal a list's
deselect all was hinted as ⌃⇧A, which that terminal takes for its own select all. The capabilities now carry the
terminal TUI identified, and both hints leave out every chord it keeps, so deselect all has no hint there.

**A scroll view of its own in a column comes out at the height it measures.** A scroll view that does not hand its
content to the scroll view around it, as a grouped `Form` under `.fixedSize` does not, was drawn a line or more taller
than it measured when its content held a lazy stack of more than 256 rows, and what stood below it moved down with it:
`VStack { title; Form { ForEach(rows) { … } } }.fixedSize(horizontal: false, vertical: true)` of 300 rows was 600
lines where the form is 599. It is now drawn at its own height.

**Escape no longer clears a list's or table's selection; ⌃A toggles it and ⌃⇧A deselects all.** A focused `List` or
`Table` bound to a `Set` emptied its selection on the first Escape, so that press never reached the page's back, an
`.onExitCommand` or a sheet's dismissal. As in SwiftUI on macOS, Escape now keeps the selection and goes on to them; it
still ends extend mode (⌃V) first. To deselect from the keyboard, press ⌃A when every selectable row is already
selected (it selected all before, and still does otherwise), or ⌃⇧A, which arrives as itself under the kitty keyboard
protocol, but for Windows Terminal, which keeps it for its select all; elsewhere it arrives as ⌃A. Both are
`RowShortcuts` actions (`.selectAll`, `.deselectAll`), rebindable with `.rowShortcuts(_:)`. In a file panel ⌃⇧A still
goes to Applications. The status bar no longer offers "⎋ clear selection", and
`LocalizationKey.StatusBar.clearSelection` is gone.

**A searchable page opened in the focused control's place starts with the focus in its content.** A page that
replaced the whole of the content the focus was in, as a page opened from an app's menu does, gave the focus to its
first control, and on a `.searchable` page that is the search field: typing searched, and the first Escape ended the
search rather than going back. The focus now goes to the page's first control that is not a search field, as when a
window opens; the field still takes it where the page has nothing else to focus.

**Page Up and Page Down with nothing focused keep paging a scroll view inside a view of your own.** With no control
focused, the paging keys, Home and End scroll the page's one scroll view, a grouped `Form` among them. When that scroll
view sat inside a view of the app's own whose inputs had not changed, or a `ForEach` row, the first press paged it and
every press after it drew that same page, the position moving out of sight. Each press now draws where it scrolled to.

**A lazy stack in a box draws its last row above the box's bottom line when scrolled onto it.** In a scroll view's
content below other views, a `LazyVStack` in a `GroupBox` or a `.border()`, scrolled so the box's bottom line met the top
of the scroll view with more content below it, drew its last row on that line, a line low, and the bottom line went
missing until the next scroll. It draws the line where it is.

**A long grouped `Form` builds only the sections on screen.** A `.formStyle(.grouped)` form whose sections are loops,
`Section { ForEach(items) { … } }`, of more than 256 rows together read, measured and drew every row on every frame: a
form of 40 sections of 25 rows took about half a second a frame. It now reads and draws only the sections its scroll view
shows, and keeps the rows' state while they are scrolled away. Its box width is read from every row when the data
changes, as a long `.columns` form's label column is. A section on screen draws only its rows on screen, so a form of
one long section costs what a screenful of it does. So does a grouped form whose content is a long loop of rows in no
section, `Form { ForEach(items) { … } }`, which is as wide as its widest row under `.fixedSize`, and a section whose loop
stands among other rows.

**A popover presented from a sheet goes with the sheet.** Dismissed while its popover was up, the sheet left the
popover's binding true, and the popover came back the next time the sheet was presented. Its binding is set false as
the sheet goes. SwiftUI does not show it again either, but clears its binding only once the sheet is presented again;
an app that reads the binding in between sees `false` in TUI and `true` in SwiftUI.

**An alert asked for with a sheet waits for the sheet.** A sheet and an alert asked for in the same change, or an
alert asked for while a sheet presented from a view inside it is up, were both presented, the alert over the sheet or
under it by the order the modifiers are written in. The sheet is presented and the alert waits until it is dismissed,
as on macOS, whichever is written first.

**Views that leave together run their `onDisappear` in a fixed order.** It was a set's order, which changed from run
to run. Each view's now runs after those of the views inside it, and views side by side run in the order they were
drawn; a sheet's content counts as inside the view it was presented from, so dismissing a sheet with another presented
from it up runs the inner content's first, as SwiftUI does.

**Type select on a long list of the app's own rows is quicker.** A typed key read every row it passed for its text,
drawing each row the app built from views to read its first line: on 10,000 rows of a title, a `Spacer` and a detail, a
key no row answered took about 155 ms. Such a row's words are now read off its views where they say what they draw (a
`Text`, a `Spacer`, an `HStack` of them that fits, a view of the app's own with no `@State` or `@Environment`), and a
row is drawn only where they do not, or for a prefix longer than its first words: about 65 ms. Type select finds the
rows it found before.

**Type select reads more kinds of list row without drawing it.** A row of an icon and a title (`HStack { Text("▸");
Text(name) }`, `Label(name, systemImage:)`, an `Image(systemName:)` beside a `Text`), a row of lines (a `VStack`), and
a row with a `.badge` or `.swipeActions` were still drawn for type select to read their first line: on 10,000 rows of
an icon, a title and a status, a key no row answered took about 300 ms. Their words are now read off their views
too, and the key takes about 85 ms. Type select finds the rows it found before.

**Type select reads a list's or table's rows once a typing burst.** What a burst's keys read of the rows is kept for
its next key, until the rows change or the burst ends, so typing on after a prefix no row starts with reads no row
again: such a key on 1,000 rows of the app's own took about 14 ms and takes under half of one, and on a 10,000-row
table of five columns about 33 ms and takes under 1.5.

**A sheet presented from a sheet runs its `onDismiss` when the outer one is dismissed.** Dismissed while a sheet or a
full-screen cover presented from it was up, a sheet took that one with it but never ran its `onDismiss`, which
watched a binding that did not change. It runs now, as SwiftUI runs it; the inner binding is left as it was, so the
outer sheet presented again presents the inner one again, as in SwiftUI.

**An alert or a confirmation dialog presented from a sheet goes with the sheet.** A sheet the app dismissed while
its alert was up left the alert's binding true, and the alert came back on its own the next time the sheet was
presented. The binding is set false now, as SwiftUI sets it.

**A scroll view of a lazy stack shrunk and grown again shows the row it was scrolled to.** The position the person chose
came back as a line: exact at the width it was chosen at, only near enough at another, which wraps the rows differently,
and off by as many lines as were inserted above while the terminal was small. A `LazyVStack` names the row at the top,
and that row comes back to the top, at any width and past rows inserted or removed above it meanwhile.

**A resize that rearranges a page's controls keeps the focus on the control it was on.** A `ViewThatFits` that draws
another of its arrangements at another size, as the Example's Pickers page does, dropped the focused control with the
arrangement it left, and the focus went to a neighbour: from the radio group to the first picker. It now goes to the
same control in the arrangement drawn now, and back to the one it left when that arrangement is drawn again.

**An inline menu shrunk and grown again through a size with room for all its rows is back where it was scrolled to.**
Given room for every row, an inline `Menu` stops scrolling and dropped its scroll position with its scroller, so made
short of room again it scrolled to its focus afresh rather than to the rows the person had. The position is now kept by
the menu across that size, unless the focus moved meanwhile.

**Typing a query into a `TextEditor`'s find bar searches a large document about forty times as fast.** Each key of the
query searched the whole text a character at a time, folding each one's case, through Foundation: 270 ms a key in a 3.2
MB document. A line of ASCII is now searched by its bytes, for a query of ASCII characters, and a key costs 6.7 ms;
a line holding anything else, and any other query, is searched as before, so the matches are the same.

**An open menu shrunk and grown again shows the rows it showed.** A pop-up menu, a submenu, a context menu or a
`Picker`'s menu keeps its highlighted row in view as the terminal shrinks, and now goes back to the rows the person had
scrolled it to once there is room.

**A `TextEditor` shrunk and grown again puts the same text at its top.** Following the caret through a smaller
terminal scrolled the text, and it stayed scrolled when the terminal grew back. Where the person left it comes back,
named by the character at the top rather than a row, so a width that wraps the paragraphs differently still shows the
same text.

**A scroll view shrunk and grown again is back where it was scrolled to.** A grouped `Form`, an inline `Menu` such as
the Example's start menu, or any `ScrollView` keeping its focused control in view on a shorter terminal stayed scrolled
there when the terminal grew back, and one a taller terminal pulled back from its end stayed pulled back. The offset the
person chose is kept apart from what a size forces, and comes back when there is room for it: exactly at the width it was
chosen at, and near enough at another, which reflows the content.

**A control a smaller terminal had no room for gets the focus back when the room is back.** A sheet's Resize stop or
a split view's divider, focused when the terminal shrank too far to show it, gave the focus to a neighbour, which kept it
after the terminal grew again. It is handed back as soon as the control is there again, unless a Tab, a click or the app
moved the focus meanwhile.

**A focused `List` or `Table` keeps its cursor row in view as the terminal shrinks, and shows the rows it showed once it
grows again.** Made shorter, a list scrolled to its cursor row left the row below the screen, where Return and Space still
acted on it; now the rows scroll as little as they must to keep it in view, as a menu's highlight already did (a deliberate
difference from AppKit, whose table does not scroll on a resize). The scroll is the size's, not the person's: grown again,
the list shows the rows it was scrolled to, and a taller terminal that pulled it back from its last rows gives them back
too. A key, a click or the wheel at the small size chooses where it is from then on.

**An `OutlineGroup` among a `List`'s other rows is an outline of the list.** Beside other rows (`List {
OutlineGroup(…); Text("Other") }`, in a section beside a row, beside a `ForEach`, or under a modifier), an outline's
rows were drawn as a stack draws them: each triangle a Tab stop of its own, the list's Return, Right and Left could not
open or close a branch, Return on a branch row followed its link, and under a selection of the nodes' ids no row could
be selected. They are now the list's rows, as in `List(_:children:)`: the list's cursor opens and closes a branch with
Return, Right and Left, and Left walks out of it; a leaf's `NavigationLink` is drawn as its label and followed from the
row, and a branch's keeps its button, its own Tab stop and click; each row is named by its node's id where the
selection can hold one. A list sized to fit its rows holds both faces whole.

**A moved sheet goes back where it was put once a shrunk terminal grows again.** A sheet, alert or dialog moved with
the keyboard or the mouse was centred for good by one frame at a terminal too small for it to stand off centre, so
widening the window again left it in the middle. It is held on screen while the terminal is small, as before, and
returns to its place when there is room; a step or a grab at the small size moves it from where it is shown.

**A `List` sized to fit its rows makes room for a link in a row it cannot select.** In a list with a selection, a
`NavigationLink` row with no tag the selection can hold is drawn as a button, but a list sized to fit its rows measured
it as its words, and cut the button's end off.

**A `List` sized to fit its rows makes room for a link in a row that refuses selection.** In a list with a selection,
a `NavigationLink` row marked `.selectionDisabled()` is drawn as a button, the row not being the list's to choose, but
a list sized to fit its rows (in an `HStack`, a sidebar, under `.fixedSize()`) measured it as its words, and cut the
button's end off.

**A `NavigationLink` leaf of an outline in a `List` draws as its label, and is followed from its row.** In
`List(_:children:)`, an `OutlineGroup` in a `List` or in one of its sections, a leaf row's link kept a button with a
Tab stop of its own, and Return, Space or a click on the row did nothing with it. It is now the row, as any other list
row's link is: drawn as its label, followed by Return, Space or a click on the row, with a selection or without one; a
leaf of two links keeps them as buttons. A branch row keeps its link as a button, its own Tab stop and click, so Return
still opens and closes the branch. A list sized to fit its rows is as wide as what it draws, so neither face is cut
short (`link…`), as the button of an outline's row was. An outline's rows also report to the list as other rows do: a
row's context menu opens from the list's Shift+F10 (no Tab stop of its own), and `.selectionDisabled()` holds.

**Type select finds a `Table` row by any of its cells.** Typing a row's first letters found it by its first column
alone; any column's cell now answers, as on macOS, the rows taken in turn from the cursor and each row's cells in
column order, so from a table's last row `b` finds the first row's "Bonn" before the second row's "bravo". A cell
whose view states an empty `.typeSelectEquivalent("")` is out of type select, and its row is still found by its other
cells. A file panel finds an item by its name alone, as before: its Size, Date Modified and Kind are not read. A
prefix no cell starts with reads every cell of every row, where it read one a row.

**Type select sets accents aside.** Typing `o` finds "Ölberg" and `é` finds "echo", as a macOS list's type select
does, in lists, tables, `Picker` drop-downs and pop-up menus alike; before, only case was set aside.

**Type select finds a `List` row by its words when something draws ahead of them.** A row of a `Button`, a `Label`
with an icon, a `Toggle`, or a stack that begins with an `Image` was found by no letter: its text was read off its
drawing, which begins with the button's edge, the icon or the box. Such a row now answers to its words as well, as on
macOS; a name that begins with a mark, such as `#general`, still answers to the mark too.

**Type select in a `.selectionFollowsCursor()` list selects a row out of sight without stopping a debug build.**
Typing the name of a row far down a `List` whose selection follows the cursor, where the row is more than a plain
`Text` (a stack of texts, say), stopped a debug build at an assertion, and a release build asked the row what it
refuses from the previous frame's rows. It now selects the row.

**A screen a click on a button opened gives the focus back to where it was before the click.** A click focuses the
button it presses, and a screen it pushed onto a `NavigationStack`, or a sheet, full-screen cover, popover or alert it
presented, gave the focus back to that button when it went, a control the user had never moved the focus to. It now
goes back to where it was before the click. Opened from the keyboard, it still comes back to the control that opened it.

**Return on a `List` row that is a `Button` presses the button.** Where a row's only focusable control is a button (the
row's content, or a button beside text), Return on the row presses it, in a list with a selection or without one, after
changing the row's selection as before; it was reached by Tab alone. A disabled button does nothing, and Space only
selects. SwiftUI on macOS presses nothing on Return there: a deliberate difference, so that the keyboard reaches what a
click does.

**A `NavigationLink` row of a `List` with no selection draws as its label.** It kept a button, with a Tab stop in
every row, where the same row of a list with a selection drew its label alone. Return, Space or a click on the row
follows the link, as before; Tab leaves the list rather than stopping on each row. A link with nothing to follow, with a
`nil` value or no stack around it, keeps its disabled button, and a link outside a list keeps its button. A row of two
links or more keeps them as buttons, each a Tab stop with its own click, with a selection or without one: drawn as
labels, a click on the second followed the first, and no key reached it. A list sized to fit its rows (in an `HStack`, a
sidebar, under `.fixedSize()`) is as wide as those buttons. All of this holds in a list, or a section, whose content is
one row (`List { NavigationLink(…) }`), which drew its link as a button, cut short where the list was sized to fit, and in
an outline's leaf rows (below); such
a row's context menu, drag and `.selectionDisabled()` now report to the list too, as in a list of several rows: the
list's Shift+F10 opens the menu and Copy copies the drag, neither is a Tab stop of its own, and the row refuses
selection.

**Return on a `List` row's `NavigationLink` pushes again after you come back.** In a `NavigationStack` whose root is a
`List` with a selection, the row a screen was pushed from stays selected over the push and the pop, as in SwiftUI, and
Return on it, or a click, toggled that selection off and pushed nothing. Both now follow the link again and leave the
row selected; Space on the selected row still clears it.

**A `List` with no selection keeps its focused row focused when the rows change.** In a list of a `ForEach` over
anything but `Int`s, such as strings, a row inserted or removed above the focused row, or a sort, left the focus on
whichever row took its place, so Return followed that row's link: back from a screen a row pushed, over a row added
above it meanwhile, Return pushed the row above the one you came from. The focus now follows its row there too, as it
did in a list with a selection.

**A `List` with no selection finds its rows by their own ids.** Its rows of a `ForEach` over anything but `Int`s, such
as strings or UUIDs, were known by their places: scrolled down, rows inserted above scrolled the list by as many rows
rather than leaving the top row where it was; `ScrollViewProxy.scrollTo("name")`, `.scrollPosition(id:)` and
`.anchorPosition(.row("name"))` found no row, and `scrollTo(40)` scrolled to the 41st row whatever its id. Each now
names a row by its element's `id`, as in a list with a selection.

**Type select finds a `NavigationLink` row by its label.** In a `List` with no selection, where a link row kept its
button, typing a row's first letters moved nothing: the row's text was read off its drawing, which begins with the
button's edge. It is now the link's label, as in a list with a selection.

**A `NavigationStack`'s root draws no rows of its lazy containers while a screen is pushed over it.** The root's body
still runs, so its `@State` and its `navigationDestination` closures stay current, but a `List`, a `Table`, a lazy
stack or a lazy grid in it builds, measures and draws none of its rows until the pop. The rows keep their `@State`,
and the containers and scroll views around them their scroll positions, selection and focus; the pop's first frame
draws the rows with what changed meanwhile, and a row's `onChange`, `onAppear` and `.task` run then rather than while
it was covered. A `.navigationDestination` written inside a lazy row is not found while the root is covered: declare
destinations outside lazy containers, as Apple's documentation says to. SwiftUI's covered `List` and `Table` behave
the same; its lazy stacks and grids evaluate their changed rows while covered, which TUI's do not (deliberate
deviation F5). A keystroke in a note open over a list of notes costs less: `session/notes` 27% less CPU a frame, and a 200-link list under a note typed into 62% less (`app-shapes/nav-hidden`).

**A package trait, `CrossModuleOptimization`, trades program size for speed, and is off by default.** With it on
(`traits: [.defaults, "CrossModuleOptimization"]` where your package depends on TUI), a release build with Swift 6.4
or later compiles every TUI module with `-cross-module-optimization`, so your code can inline and specialise TUI's
public generics. Measured on `Stress`: 1–3% less CPU a frame in seven of nine scenarios and none slower, for a program
about 40% larger and a slower clean build. With Swift 6.2 or 6.3 it does nothing. "Trading Size for Speed" in
Building and Shipping an App has the numbers.

**A `TestApp` draws a key's frames where a running app's loop draws them.** `press` drew a frame after every key, so
a key release or repeat that a handler declined, after changing a plain property, showed its change in a test though
a running app draws nothing for it. A key now draws when something takes it or it asks for a frame; a press nothing
takes still draws, since it rings the bell, which asks.

**`TestApp.wait(for:timeout:)` throws `CancellationError` when its task is cancelled.** Cancelled, by a test's
`.timeLimit` say, it spun until its own timeout and then threw that.

**`TestApp.hasRequestedQuit` and `TestApp.clipboard` draw what the app asked for first, as `screen` does.** An app
that quit as it appeared read as not having quit until something drew a frame, and a copy made in an `.onChange(of:)`
of a model the test changed was not on `clipboard` yet.

**In a `TestApp`, a key sends the pointer's tooltip away, as in a running app.** `hover(over:)`, then a key, left
the help in the status bar.

**`TestApp.hasRequestedQuit` counts a top-level `dismiss`.** A `DismissAction()` called where no window or
presentation installs its own, or the app's own `requestExit()`, ends a running app, and a `TestApp` did not count
it.

**In a `TestApp`, a key posted with `\.postKeyEvent` shows on the screen.** A posted key is pressed after the frame,
as in a running app, but a `TestApp` asked for no frame after it, so a key whose effect lives in a control's own
state, a scroll or a caret move, was not drawn until the next event.

**A graphical date picker's today is the frame's date.** In a `TestApp` it read the machine's date whatever
`TestApp.date` said, so a picture of a fixed month changed on the days the real date fell in it. It now reads the
date the frames read, as a `TimelineView` does.

**The status bar's line about a copy lasts three seconds from the frame that first shows it.** It was stamped on the
machine's clock and aged on the frames', so in a `TestApp`, whose clock starts at zero, the line outlived
`advance(by: .seconds(4))` by the age of the test's process, and once the test's clock had passed the machine's it
had gone before its first frame. A running app draws that frame at once, so the line lasts as long as it did.

**In a `TestApp`, the scroll phase and a link's key-repeat window are timed on the test's clock.** A scroll under
`onScrollPhaseChange` then `advance(by: .seconds(1))` ended `.interacting`, since the quiet that makes it `.idle` was
measured on the machine's clock, which had moved only by the microseconds the frames took (and on a loaded machine it
sometimes ended `.idle`). Both now read the app's one event clock, as a hover, a click and the wheel's edge grace
already did: the monotonic clock in a running app, the test's own in a `TestApp`.

**Wide characters show on a horizontal gradient background.** A `LinearGradient` (or any ramp) behind a row changes
colour at nearly every column, and a wide character a change fell inside was drawn as two blank cells: `漢字` on a
gradient was blank, and so was a toggle's mark in iTerm2, which draws it as `⬛︎`. Such a character is now drawn on the
colour of its first cell.

**An alert whose buttons do not fit on one row stacks them.** Five buttons at 80 columns, or "Cancel", "Don't Save"
and "Save Changes" in a 40-column pane, made a row wider than the alert, and the buttons past its edge, the default
action among them, were not drawn, though Tab still reached them and Return ran them. Buttons that do not fit are now
stacked one to a row, centred, in the row's order from the top, so Cancel comes first and the alert still opens on it.

**Edits made while an Open reads its file are asked about.** The document stays editable while a `DocumentGroup`
reads the file chosen in the open panel, or handed to `openDocument(at:)`, and what was typed meanwhile was replaced
by the file without a word: the question about unsaved changes came only before the read. If the document was edited
during the read, the same question now comes again before the file replaces it, and Cancel keeps the edits (the
`openDocument(at:)` throws `CancellationError`).

**A save that ends after New or Open replaced the document no longer gives the new one the old file.** In a
`DocumentGroup`, ⌘S on a slow write, then ⌘N (or Open) and Don't Save before it ended: the write's end set the
document's file, so the new untitled document took the saved one's name, unedited, and its next ⌘S wrote over that
file with no panel and no question. The document shown now keeps its own file, or none. What waited on that save, an
Open answered Save, say, is abandoned (its `openDocument(at:)` throws `CancellationError`) rather than replacing the
new document unasked.

**`openDocument(at:)` opens a symbolic link's target, and refuses a folder.** Handed a link, as `myedit ~/.zshrc`
does where `.zshrc` leads into a dotfiles folder, it passed the link itself to the document's `init(configuration:)`,
and a document that reads `configuration.file.regularFileContents`, as most do, ended the process on macOS
(Foundation raises an Objective-C exception for a link's or a folder's wrapper) and failed to open a good file on Linux
and Windows. A folder went the same way, after every file under it was read into memory. A link now opens what it
leads to, and that file is the document's, so Save replaces it and leaves the link; a folder throws
`CocoaError(.fileReadCorruptFile)` before the question about unsaved changes, unless the document reads a folder (a
type conforming to `.directory`, as a package's does), and a link that leads nowhere throws too.

**A `TestApp`'s update walks run in 24-bit colour, as its frames do.** A key or click whose action changed an
`@Observable` model under `withAnimation` walked an update before its frame, at the process's colour depth: none under
the `NO_COLOR` a piped `swift test` sets. Each such event then emptied the render cache twice, so a test counting
bodies counted more down a pipe than in a terminal. Every pass, the frames, the updates and the events between them,
is now drawn at the test's depth. So is the first: the render cache, made at the process's depth, found its first
pass at 24-bit a change of depth and emptied itself, which a terminal's never did. A cache now takes the answers its
first pass is drawn under.

**A `TestApp` speaks English unless told, and a language its app chooses is written nowhere.** A test's alert read
"Abbrechen" on a German machine, and an app's language picker clicked in a test wrote the choice to the test runner's
configuration folder, where every later test run on the machine read it. `TestApp(…, locale:)` names the locale an app
runs in, English by default; a language the app chooses with `setLanguage(_:)` in its own work takes over and is kept
in memory while a `TestApp` lives.

**A `TestApp` draws the same in iTerm2, inside tmux and on CI.** It drew for the terminal its test process was started
in: a toggle was `⬛︎` in iTerm2 and `■` on CI, a skin tone was dropped from iTerm2 and tmux, every row was folded to
ASCII under a Latin-1 locale, a copy's route followed ssh and tmux, inside tmux each app asked tmux for its clients,
and at `.noColor` a focused segment or date field breathed by its weight in iTerm2 and tmux and held still on CI.
It now draws for a terminal TUI knows nothing of, outside tmux, with the person at the machine; only `TUI_PLAIN_TEXT` is
read from the environment.

**A key pressed right after dropping a `List`'s selection goes to the focused control.** A drop of the selection that
waits for the list's next frame left the drag in flight until then, so an arrow or paging key read in the same burst
as the release scrolled the list the drag had been let go over instead of reaching the focused control. Such a key now
comes after the drop.

**A carry of a `List`'s selection carries it all, however fast the keys come.** Ctrl-R on one of several selected
rows, then Tab and Return read together — typed ahead of a slow frame, or over a link that delivers the keys in one
burst — dropped the cursor row alone, because the list learns its selected rows' values on the frame after the
pick-up. The keys behind the pick-up now wait for that frame.

**A pointer drag started during a keyboard carry puts the carry back first.** Dragging a view with the pointer while
Ctrl-R carried something left the carry half-ended: each frame pulled the pointer's drag back to the stop the carry
was at, the destination there was never told the carry had left, and the carry's keys went on answering. The carry
is now put back, as Escape puts it back, and the pointer's drag follows the pointer.

**A drag selection in a `TextEditor` scrolls past the rows on screen.** Dragged above or below the editor, the
selection stopped at the first or last row drawn and nothing scrolled, so it could not grow past a screenful. Held
there, the editor now scrolls a row at a time, fifteen a second, and the selection follows; so does a block selection,
and selected text being dragged to a new place. It stops at the release, or at the next press when the terminal never
reported the release.

**A drag carried from the keyboard no longer scrolls the list it rests at.** Carried to a scrolled list that
takes it, a carry rests on the list's top row, which is inside the edge where a held pointer scrolls a list, and a
second later the list ran to its top at twenty rows a second; Page Up or Page Down set it running again. A carry now
never auto-scrolls: the paging keys scroll what it is over, and Up and Down move it among the rows on screen.

**A list stops auto-scrolling once a drag is over another destination.** Dragged from one list down into the
middle of another below it, the first list, whose bottom edge the pointer had passed, scrolled on to its end at up to
120 lines a second while the user aimed at the second. A scrollable the pointer has left now scrolls only while the
pointer is past its edge over nothing that takes the drag, or over a destination inside it; a reorder still scrolls
its own list from anywhere past its edge.

**A sheet of plain content shows which of its Resize and Move stops has the focus.** A sheet whose content draws no
box (`.sheet { VStack { … } }` rather than a `Dialog`) showed its two stops only in grips and a border it did not
have, so for two Tab presses nothing on the sheet said where the keys went, and on Move the bottom row's button caps
breathed, read as a border. Now the background of the content's edge cells breathes in the focus wash, every glyph
kept: the bottom row and right column for Resize, the top row and left column for Move. A cell with a background of
its own, such as a button's face, keeps it.

**A resize no longer blanks the bottom row for a frame.** A frame drawn at a new size before the app had seen the
terminal's resize signal kept the last frame's rows: it rewrote only the rows it judged changed, and erased the rows
the screen had lost, each erase landing on the new last row, usually the status bar. A frame that finds the size
changed now rewrites every row, as the signal's frame does.

**A hairline list separator in a seventeenth colour no longer leaves a line behind.** With more than sixteen
separator tints on screen at once, a row holding one of the extra colours before another line sent that line again on
every frame, and when the line went it was deleted by the wrong id and stayed on screen. Each line is now found by the
id it was placed with, and an unchanged frame sends nothing.

**A picture under a breathing list row keeps its pixels on a Sixel host.** Where pictures are drawn by Sixel, the
first tick of a focused row's breath wrote spaces over the picture's cells on that row and erased them, and they
stayed blank after the focus left, until a resize. The tick now steps over the picture's cells, as a frame does.

**A linear gauge's and a progress bar's caption gives way to the value.** A caption and a current-value label wider
together than the control were both drawn whole, so the row overflowed, and a stack cut its end, which is the value:
a 20-cell gauge captioned "CPU load (average)" read "1" for "100%". The caption is now shortened with an ellipsis and
the value keeps its width. A gauge's bound labels are left out when they would leave its bar fewer than three cells.

**A stepped slider asks for a tick at its top step.** `Slider(value:in: 0...0.3, step: 0.1, …, tick:)` asked `tick`
for 0, 0.1 and 0.2 and never 0.3, because the loop added the step to a running sum that floating point carried past
the bound; `0...1` by 0.05 likewise lost its 21st tick. Each step's value is now the low bound plus a whole number of
steps (`0.8` rather than `0.7999999999999999`), held to the high bound, and a range of more steps than any track
has cells (`in: 20...20_000, step: 0.001`, or a `Float` slider past 2^24, which never finished) is asked for at most
10,001 of them, spread over the range.

**A slider with no `step:` moves one cell of its track from the keyboard and the wheel.** `Slider(value: $v,
in: 0...100)` moved by 0.01 for each arrow key, wheel notch and ◀/▶ press, whatever its range: 10,000 presses from end
to end. It now moves by one cell of the track as drawn, 100 / 30 in a 40-column slider, however wide or narrow the
track is: never more than a cell, and never less, which would not show. Shift+arrow, and Shift with the wheel, move by
a twentieth of the range (or a cell where a cell is more), which is what macOS SwiftUI's arrow keys do; TUI's plain
keys deliberately do less, as a twentieth jumps several cells of a terminal track at once (deviation V10). The pointer
is no longer snapped to hundredths either: a click or a drag sets the value under it. A slider given a `step:` moves by
it as before, and Shift still takes five of its steps. An app that relied on the old 0.01 can say so with `step: 0.01`.

**A borderless button draws its label in the accent however the label is spelled.** `Button("Open") { … }` under
`.buttonStyle(.borderless)` drew "Open" in the accent, and `Button { … } label: { Text("Open") }` drew it in the
secondary grey. Both are now the accent, as the style documents. A `DisclosureGroup`'s header and an `OutlineGroup`'s
triangle, borderless buttons with view labels, keep the secondary grey as an appearance of their own.

**Timers and stopwatches read in the locale's digits and separators.** `Text(timerInterval:)`, `Text(_:style:
.timer)` and the `.timer` and `.stopwatch` format styles wrote `1:02:05` and `00:05.25` in every locale. They now
write what SwiftUI does, `Duration.TimeFormatStyle`'s spelling in `\.locale`: `1.02.05` in Finnish, `١:٠٢:٠٥` in
Arabic, `१:०२:०५` under `hi_IN@numbers=deva`, `01:02:05` in Afrikaans, a stopwatch's `00:05,25` in German. A face's
value and its rounding are unchanged, and a leading field of four digits is still not grouped.

**A date picker in the Japanese calendar keeps 29 February of an earlier era's leap year.** The field counted a
month's days in the calendar's current era, so February of Heisei 8 (1996) had the 28 days of Reiwa 8's (2026), and
any edit of 29 February 1996 moved it to the 28th. A month's days are now counted in its own era.

**A date picker's field steps past an hour or a month the calendar skips, rather than sticking on it.** In Los
Angeles on 8 March 2026, Down on the hour of 03:30 asked for 02:30, which the clocks skip; the calendar answered
03:30 again, and every further Down did the same. Down from Adar in a common Hebrew year stuck the same way on the
Adar I such a year lacks. A step now goes on past a value the day does not have, to 01:30 and to Shevat.

**A date picker's month field holds the calendar's months, thirteen in a Hebrew year.** Under
`.environment(\.calendar, Calendar(identifier: .hebrew))` the month field stopped at 12, so Elul, the thirteenth
month, could not be reached by Up, the wheel, End or typing, and Up from it went to month 2. The field now takes its
months from the calendar, as it already did its days: 1 to 13 in the Hebrew, Ethiopic and Coptic calendars.

**A graphical or compact date picker's calendar is spelled in `\.locale`.** Under `.environment(\.locale,
Locale(identifier: "de_DE"))`, or an app run under `LANG=de_DE.UTF-8` on a Mac set to English, the calendar still
read "October 2026" from Sunday: its month, weekday names, first weekday and weekend came from `\.calendar`'s own
locale, the system's by default. They are `\.locale`'s now, as SwiftUI's are, whatever the calendar's locale says; a
first weekday set on the calendar itself is still kept. An app that localed its calendar to choose the names sets
`\.locale` instead.

**Inside GNU screen or zellij, an app no longer takes the pane for the terminal that started the session.** The
pane inherits that terminal's `TERM_PROGRAM` (measured in screen 4.00.03), so an app in screen started from Apple
Terminal wrote Apple Terminal's width repairs into screen's own grid. Where a session keeper's variable is set
(`STY`, `ZELLIJ`, …) the terminal is now unidentified, unless `$TMUX` or `TUI_TERM_PROGRAM` names it. Likewise kitty,
foot or another terminal started from a GNOME Terminal tab is no longer named GNOME Terminal by the `VTE_VERSION` it
inherited when its `TERM` or its own variable names it.

**The suspend key stops the app's whole process group, as the terminal's ⌃Z does in a shell.** Under a wrapper that
waits for the app without seeing it stop (`sh -c`, `make run`, `git` running it as `$EDITOR`), the suspend key (⌃⌥Z,
or ⌃Z where the app's undo keys leave it out) stopped the app alone: the shell never saw its job stop, and showed no
prompt until a second ⌃Z. It now stops every process in the terminal's foreground group, the wrapper and any child the
app started in its own group included, and `fg` continues them all. Where nothing could continue a stop, the app run as
the terminal's own command (`xterm -e app`, `ssh -t host app`), the key used to stop it for good; the stop is now
discarded, as the kernel discards a ⌃Z there, and the app takes the terminal back at once. A `SIGTSTP` sent to the app
(`kill -TSTP`) still stops the app alone. A program the app hands the terminal to that stops itself alone now stops the
app's group with it too.

**⌃Z and `fg` in a program the app hands the terminal to take the terminal back once.** The `fg` that continued the
app and the program was noted as a continue from outside, so after the hand-off ended the app turned raw mode off and
took the terminal back a second time: a flicker, a second repaint, and a key typed in that moment dropped. The app no
longer watches for a continue while the terminal is handed over.

**SF Symbols are no longer drawn over ssh, unless the user asks for them with `TUI_SF_SYMBOLS=1`.** TUI drew symbols
wherever the Mac the app runs on had the SF Symbols font, but over ssh, mosh or a session kept by screen the terminal
is on another machine, whose font TUI can't see: one without it would draw missing-glyph boxes. An app now decides once,
at launch: `TUI_SF_SYMBOLS=1` draws symbols, `0` never does, and unset they're drawn where this Mac has the font and the
user is provably at it, the test the clipboard uses. `Label`, `Image(systemName:)`, a tab's title and a file panel's
icons read the answer from the environment, as TUI's own `drawsSFSymbols`, which an app can set for part of itself.

**A symbol variant whose cut doesn't ship drops only its enclosing shape, as SwiftUI's does.**
`Label("Me", systemImage: "person").symbolVariant(.square.fill)` drew `person`, with none of the variant, as
`person.square.fill` doesn't ship; SwiftUI draws `person.fill`, and so does TUI now. On a miss the shape is dropped and
the slash and fill kept (`star` under `.slash.square.fill` is `star.slash.fill`), and only where that misses too is the
name drawn as written.

**A `Label` spelled with an icon builder shows its title under `.iconOnly` where its SF Symbol can't be drawn.**
`Label { Text("Delete") } icon: { Image(systemName: "trash").foregroundStyle(.red) }` under `.labelStyle(.iconOnly)`,
or a toolbar the user set to Icon Only, drew nothing at all on Linux and on any Mac without the SF Symbols font, as
the icon was an empty symbol and the title was hidden. A symbol icon that won't draw, under any modifiers that draw it
unchanged, now counts as no icon, as `Label(_:systemImage:)`'s always has, and the title is shown.

**An enum view whose case holds a metatype before another value, such as `case typed(Int.Type, String)`, no longer
crashes on its first body.** To find the case's dynamic properties, TUI asked Swift's reflection for a copy of the
payload, and the runtime copies such a payload at a layout other than the one it is stored in (the metatype takes no
bytes where it is stored, eight where the runtime looks), so it read the `String` from the wrong bytes: `Mirror`
crashes the same way. The payload's type is now read from the case's metadata without a copy, and a payload that holds
a metatype is not looked into, so a dynamic property beside a metatype in a case is not updated.

**A URL image's download can be given a byte limit.** `.imageMaxDownloadByteCount(_:)`, and `maxDownloadByteCount:` on `PlatformImageLoader.loadImage(fromURL:)`, stop a download past that many bytes with the new `ImageLoadError.downloadTooLarge(byteCount:limit:)`: one whose response declares a longer body as soon as it starts, one that declares none once it has sent more. Without one, the default as before, a download is gathered whole: an address that streams without end, such as a camera's, takes memory until the app runs out. A limited download runs on a `URLSession` of its own. An app that switches exhaustively over `ImageLoadError` needs a case for the new error.

**On Linux, Windows and WebAssembly, a picture past `.imageMaxPixelCount(_:)` is refused before it is decoded.** stb_image decoded the whole picture and the limit was compared after, so a small file declaring 20000 × 20000 cost 1.6 GB before it was refused, on the app that set a limit to refuse it. It is refused from its header now, as on Apple platforms.

**A picture file small in bytes but large in pixels loads in a task, not on the frame that first shows it.** A file of up to 256 KB (`.imageSynchronousDecodeLimit(_:)`) was decoded on that frame, but a picture of flat colour — a diagram, a chart, a screenshot — can be thousands of pixels each way in a few kilobytes: a 6000 × 6000 PNG of one colour is about 120 KB and took 130 to 150 ms to decode, a 3000 × 2000 one 21 to 25 ms. A picture of more than about a megapixel as it is decoded now loads in a task whatever its file's size, and draws its placeholder first; a JPEG drawn smaller than it is counts at the size it is decoded at on Apple platforms. The limit is still set in bytes.

**`TUI_DEBUG_FOCUS=1` no longer writes what is typed into a `SecureField` to its log.** The focus log recorded each
character typed into a field and the field's whole text, a `SecureField`'s and a redacted `TextField`'s too, so a log
turned on to report a focus bug held the password. Hidden text is now logged as `<hidden>`, which gives neither the
text nor its length.

**A drag to the right end of a wrapped row in a `TextEditor` or a vertical `TextField` takes the row's last
character.** Where a row broke inside a long word or between wide characters, a drag to its last cell stopped before
its last character, which only a drag on to the next row could take. It now selects the whole row, and the selection's
end stays on the row the pointer is on, so a short editor no longer scrolls under the pointer and Shift-Down goes on
from that row.

**A paste of nothing a `TextEditor` can insert leaves the selection.** A paste that was all control characters (an
escape, or a NUL from a binary copy) or empty deleted the selected text and then inserted nothing. It now leaves the
selection and the text as they were, as a `TextField` already did, through the terminal's paste and Ctrl-V alike.

**Option-Backspace, Option-Delete and Ctrl-D in a `TextEditor` delete the selection.** With text selected they
dropped the selection and deleted at the caret instead: "hello world" with "world" selected lost "hello " and kept
"world". They now delete what is selected, as plain Backspace and Delete do, as a `TextField` does, and as macOS does;
one undo puts it back. Ctrl-K, Ctrl-U and Ctrl-W still act at the caret.

**A cell spanning columns widens them all equally, as SwiftUI's does.** A `.gridCellColumns(_:)` cell wider than the
columns it covers in a `Grid` (or `GridLayout`) added all it needed to the last of them, so the cells under it bunched
up on the left: a 36-character description over two one-character columns gave them 1 and 34. The columns now share
it, 18 and 17, the odd cell going to the first; a child outside any row that is wider than the grid widens every
column the same way, and a grid squeezed below its width spreads what the span takes the same way too.

**A squeezed grid keeps the gap beside an empty column.** Offered less than its natural width, a `Grid` (or
`GridLayout`) with a column of no width (a cell under `.gridCellUnsizedAxes(_:)`, or a column made by a
`.gridCellColumns(_:)` span longer than any row) reserved no gap beside it, but drew one, so the grid came out a cell
per such column wider than its offer and its last column's text lost a character. Every gap is now taken off the
width first, as SwiftUI's grid does.

**A squeezed grid keeps room for a cell that spans columns.** Offered less than its natural width, a `Grid` (or
`GridLayout`) dealt a column that a `.gridCellColumns(_:)` cell or a full-width child had widened only what its own
one-column cells needed, so one cell short of its width a grid with a description spanning two columns came out 7
cells wide and the description wrapped three characters to a line. Such a column now also answers what the spanning
cell needs at the width its columns get, so the description wraps once and the grid uses its offer.

**A grid places its cells by the alignment guides they set.** `.alignmentGuide(_:computeValue:)` on a cell in a
`Grid` or `GridLayout` was ignored. As in SwiftUI, a column's cells now put their guides on one line, as a `VStack`'s
children do, and a row's cells theirs, so a column of prices under `.gridColumnAlignment(.decimal)` with a custom
`.decimal` guide lines up on the point. The run of a column's cells sits in the column where the alignment puts a view
of the run's width; the guides do not widen the column, so a cell they push out of it is drawn over the gap beside it,
or past the grid's edge, outside the grid, as SwiftUI draws it (`.clipped()` on the grid cuts it there). A cell's
`.gridCellAnchor(_:)` still wins.

**Flexible lazy-grid columns take equal shares of the width, each held to its own range, as SwiftUI's do.** A
`LazyVGrid` (or `LazyHGrid`) gave each `.flexible` track its minimum and then shared what was left, so a minimum was a
head start: `[GridItem(.flexible(minimum: 20)), GridItem(.flexible())]` in 61 columns was 40 and 20, where SwiftUI's
is 30 and 30. Tracks now take what the gaps and `.fixed` tracks leave in order, each an equal share of what is left
for it and the tracks after it, held to its minimum and maximum; an `.adaptive` item repeats within its own share; and
what a track's maximum leaves goes to the tracks after it, not back to those before
(`[.flexible(), .flexible(maximum: 20)]` in 300 is 150 and 20).

**A grid with a filling column says it is flexible.** A `Grid` (or `GridLayout`) with a cell under
`.frame(maxWidth: .infinity)` grows into the width it is offered, but told the container measuring it that it was
rigid at that width, as SwiftUI's grid never does. It now reports itself flexible. Beside `Text("END")` in an `HStack`,
or beside another view that fills, it already took the room SwiftUI's does, so nothing drawn there changes; a container
that reads the flag now reads the grid's.

**A grid cell unsized horizontally wraps in its column, and its row grows to hold it.** A cell under
`.gridCellUnsizedAxes(.horizontal)` sizes no column, so it can be wider than the one it is drawn in; it was drawn at
its unwrapped height, a text cut to one line (`a…`), unless the grid happened to be squeezed. As in SwiftUI, its row
is now as tall as the cell wraps to at its column's width.

**A gradient background no longer shifts a row a column left where a wide character is cut at its first run.** A row drawn over a gradient is cut into runs and each run sliced from the text; the slice starting at column 0 dropped a wide character straddling its right edge, so it was one cell short and every later run on the row was drawn a column to the left. The cut character's cells are now blanks, as they are at every other run's edges.

**A lazy stack with a title beside its loop, marked `scrollTargetLayout()`, keeps the rows on screen in place too as
rows come and go above them.** In `ScrollView { LazyVStack { Text("Inbox"); ForEach(messages) { … }
}.scrollTargetLayout() }` under `.scrollTargetBehavior(.viewAligned)` or `.paging`, with a few hundred messages or
fewer, messages inserted at the top of the loop still pushed the rows on screen down by their lines, and removed ones
pulled them up: such a stack was drawn whole, because a behaviour over only the rows on screen stopped well short of a
move longer than a screen. A behaviour now lands every move over it where it lands over the same views in a `VStack`,
the title included, and the rows are held.

**An app's views in a `GlassEffectContainer` beside its glass are kept from one frame to the next.** The container
told its glass where to draw through a new object each frame, which no frame's environment could equal, so every view
of the app's inside a container ran its `body` again whenever anything drew. Views holding glass still draw every
frame, as before.

**A sidebar tab view with a content toolbar, a header, a footer or a bottom bar no longer redraws every tab's content
from scratch.** Each is a view, which nothing can compare, and each was left in the environment of everything the tab
view drew, so no view of the app's in any tab was ever kept from one frame to the next. The sidebar now clears them for
what it draws. A sidebar tab view nested in a tab still draws the outer one's header, footer, bottom bar and toolbar,
each where it sets none of its own, as SwiftUI's does (measured on macOS 15.8).

**A `ForEach` drawn on its own measures the rows it draws.** A loop no container lays out (a whole `body`, or one
under a modifier) asked each row about the whole height when measured and about none when drawn, so three rows that
take what they are offered measured 27 rows in 9 and drew 3. It is now measured as it draws.

**A fitted view under a title in a column is measured as wide as it draws.** An `.aspectRatio(_:contentMode: .fit)`
view was measured for the column's whole height, rows the title had taken: a square under a title in 24 rows measured
48 columns and drew 46. Asked for its natural size, as a stack asks first, it answered as its bare content, so a
column holding a fitted colour drew as wide as the screen. The column now asks it again for the height it draws it
in, and its natural size is the one it draws in its space, as in SwiftUI.

**An `.aspectRatio(_:contentMode: .fill)` larger than its space shows the middle of the fill.** The content was laid
out at the space's size and placed top-leading, so it drew as it would with no modifier: twenty rows of text cut to
their first five, a gradient squeezed into the space. It is now laid out at the fill's size, as SwiftUI lays it out,
and cut to the space about its centre. A picture is unchanged: it fills its space itself.

**A padded view proposed less room than its padding is measured as it draws.** Measured narrower than its insets (as
a row measures its children), the content was offered no width at all, while drawn it keeps a cell:
`Text("Hello").padding(.horizontal, 2)` proposed 4 columns measured one row and drew five. The measure now keeps the
content its cell too.

**A `.position(x:y:)` view measured by being drawn is the size of its space.** A container that measures its content
by drawing it (a section drawn as one view, a label) took a positioned view's size from its content's drawing, where
the view's own measure says it fills what it is offered. It now draws as large as its measure says.

**A slow view in a stack above a running `TimelineView` no longer runs its `body` at every entry.** A view measured
before it is drawn, as a stack's children are, whose body took real time kept what its measure ran for the draw,
and so was never kept from one frame to the next: its `body` ran sixty times a second beside a 60 Hz timeline. It is now kept across frames as other views above a live timeline
are, and runs again only when its value, its state or what it read changes.

**A wide glyph cut at the edge of a scrolled window or a gradient's run is no longer a blank part of its link.** The
cell or two a cut glyph leaves are drawn as spaces, and inside a hyperlink those spaces were part of the link
everywhere but a clip and a window starting at column zero, so on a terminal that underlines links or opens them on a
click, a blank cell did. They are now outside the link at every cut, the repaint of a row's last few cells included.

**A gradient background behind text that changes colour at every cell writes a few kilobytes a row, not a hundred.**
A ramped fill cuts its row at every column, and each cut opened with every colour escape the columns before it had
stated, so a 120-cell row whose text was itself inked by a ramp built about 130 KB of escapes, to be netted away
again before it reached the terminal. Each cut now opens with the styling those escapes leave, as one escape: 4.4 KB
for that row. A horizontally scrolled line carries one escape for the columns scrolled past, not all of theirs.

**A `Canvas` paint costs the glyphs under it, not every glyph drawn before it.** Each fill, stroke, image or pixel
asked every glyph already on the canvas whether it hid it, measuring the whole drawing again for each: a chart that
drew its axis labels and then a 1,000-point line spent 60% of its frame there, and a treemap naming each tile as it
filled it paid for every name before. A paint now asks only the glyphs in the cells it lands in, measuring them
once. Which glyphs a paint covers is unchanged.

**A hidden `TextEditor` lays out only the lines a key changes.** Redacted, or privacy-sensitive under privacy
redaction, an editor laid its whole hidden text out again on every key, and wrapped all of it; it now carries the
layout it draws through the edit, as it does its text's own.

**An undo or a redo in a large `TextEditor` costs what it changes, not the document.** Each wrote the text back
whole, so the next frame split every line again and wrapped it: about 20 ms a step in 40,000 lines, sixteen times a
key's cost. An undo or redo of a `String` is now spliced in as the edit it is, as a key's is, keeping the rows,
highlighting, marks and find bar's matches of the lines it did not touch. An `AttributedString`'s, and one in a
text that mixes kinds of line break, are still written whole.

**An arrow key in an open menu of many items costs a third of what it did.** Each Down or Up in a pop-up `Menu` or

**An arrow key in an open menu of many items costs a fifth of what it did.** Each Down or Up in a pop-up `Menu` or
`.contextMenu` drew every item again: in a menu of 500 items about 25 ms a key. Items written with `ForEach` are now
kept from frame to frame like a `List`'s rows, and a key draws again only the two items the highlight moves between:
about 5 ms. Opening the menu costs what it did.

**A closed menu `Picker` of many options costs about half what it did a frame.** It resolved its options and drew
every option's label several times over each frame it was drawn, open or not: a picker of 500 options took about
10 ms of a frame. It now resolves and measures them once a frame, and while it is closed draws only the option it
shows, still as wide as its widest option.

**A file panel opens a folder inside a large one without waiting for the large one to be sorted again.** Each folder
opened sorted again every folder the panel keeps on the way to it, the column view's columns and the list view's open
branches, though nothing had changed their order, before the folder opened showed its items: inside a folder of
50,000 items, about a second of an empty table for each folder opened. Only a folder arranged for another order or
hidden-files switch is sorted again, and then after the folder shown: a new order or the hidden items shown appear in
the folder shown first, the other columns and open branches a moment later. And in the column view, a column of
thousands of folders no longer slows every frame: the row of the folder on the way, far down it, was looked for
afresh some 600 times a frame.

**Views playing one animated file share its frames.** Twelve rows of a list showing one spinner GIF each read
the whole file, decoded every frame and kept up to 64 MiB of them, twelve times over. The frames are now decoded
once and shared by every view playing the file through one image cache, for as long as any of them plays it; each
view keeps its own place in the animation.

**An image paint goes on drawing its picture after the image cache lets it go.** A view filled with
`.image(Image(.file(path)))` drew nothing from the frame after the cache evicted its picture to make room for
others, for as long as it stayed on screen. It now keeps drawing what it converted, and loads the picture again if
the cache let it go before it was drawn.

**Views that load one picture at once share the load.** Thirty rows of a list showing one avatar each downloaded
it, decoded it and sent it to the terminal, since none found it in the image cache before any had landed: thirty
downloads, thirty decodes and thirty copies in memory. Loads of one URL, or of one file at one size, through one
cache now wait on the first, so it is one download, one decode and one picture. A view that goes while it waits
leaves the load to the others; the load is abandoned only once every view waiting on it has gone.

**A lazy stack with a title above or below its loop keeps the rows on screen in place as rows come and go above
them.** In `ScrollView { LazyVStack { Text("Inbox"); ForEach(messages) { … } } }`, scrolled down, messages inserted at
the top of the loop pushed the rows on screen down by their lines, and messages removed from it pulled them up, where
the same stack without the title, and SwiftUI's, keep the row at the top where it is. With a few hundred rows or
fewer, the loop was drawn whole beside the title and nothing held its rows; with more, the frame after a jump into the
loop (End) remembered no row to hold.

**A lazy stack of many sections keeps its end in place when the view redraws.** In
`ScrollView { LazyVStack(spacing: 1) { ForEach(groups) { group in Section(group.name) { ForEach(group.rows) { … } } } }
}` with a few hundred groups, scrolled to the end, any change of state, even one that changed nothing on screen, drew
the end a line low (two at spacing 2), the last row cut off, until End was pressed again. With the gap between two
sections on the top line, the section above it was asked to place the viewport past its own end, which it could not,
and it drew its rows a line low and measured itself a line taller.

**A lazy stack's sections of a few rows draw their rows after the stack's count of sections changes.** In
`LazyVStack(spacing: 1) { Text("Groups"); ForEach(groups) { group in Section(group.name) { ForEach(group.rows) { … } } }
}`, cutting 260 groups of a row each to 250 drew every group's header and none of its rows until something else
changed. A lazy stack measured by a sample of all its rows took the gap after the last one off twice, so a loop of
sixteen rows or fewer at a spacing measured that much short, and one one-line row at spacing 1 measured nothing.

**A `NavigationSplitView` that collapses keeps the state of the columns ahead of the one on top.** Narrowed into
its stack with the sidebar on top, for a moment or under a compact size class, a split forgot its content and detail
columns' `@State`, so they started over when it widened again. They are kept, not drawn, as a tab view keeps its
hidden tabs.

**Of two `navigationDestination(for:)`s for one type in a stack, the one closest to the root is used, and a popped
screen's is forgotten.** A stack kept the destination registered last: of two pushed screens declaring one type,
the upper one's showed, and a destination declared on a screen since popped still answered values pushed from the
root. Both now behave as SwiftUI's stack does.

**A value pushed as its superclass finds its superclass's `navigationDestination`.** A `Circle` subclass of a
`Hashable` class `Shape`, pushed as a `Shape` (`path.append(circle as Shape)`, a `[Shape]` path, or
`NavigationLink(value: circle as Shape)`), was looked up as a `Circle` and showed an empty screen; it now shows
`navigationDestination(for: Shape.self)`, and a destination for `Circle` answers only a value pushed as a `Circle`,
as in SwiftUI.

**A window that hasn't changed a `@SceneStorage` value keeps its own place while another window changes theirs.** With
the app running in two terminal tabs on macOS, a tab that had not yet changed `@SceneStorage("tab")` read the last saved
afresh every time, so it followed the other tab's choices as they were made. It now reads the last saved once, when it
starts, and keeps it, as the JSON store off Apple platforms always did. And an optional's `nil` is kept as the tab's own
value: `@SceneStorage("selection") var selection: String?` cleared in one tab came back as the other tab's selection,
then and after a relaunch, since a `String?` or an `Int?` was kept as a property-list value, whose `nil` removes the key;
scene state in `UserDefaults` is now kept as JSON, as in the file. An optional raw-representable, such as
`@SceneStorage("pane") var pane: Pane?`, read its kept `nil` as nothing stored on every platform, and now keeps it.

**An `@AppStorage` over `UserDefaults` is redrawn by a write made to `UserDefaults` itself.** A settings model that
calls `UserDefaults.standard.set(true, forKey: "showHidden")`, a background task writing a suite, or another process's
`defaults write` left a view reading `@AppStorage("showHidden")` showing the old value until something else redrew it,
and asked for no frame; only a write through `@AppStorage` or a `StorageBackend` was heard. As in SwiftUI, whose `AppStorage`
"invalidates a view on a change in value in that user default" (Apple's documentation), a change to the key however it
is made now redraws the views that read it, on the main actor: at once for a write made there, on
its next turn for one made elsewhere. One gap is left: another process's write to a key with a `.` in it, or one that
begins with `@`, is drawn only when something else redraws the view, since key-value observing, which hears other
processes, cannot take such a key, and the notification that can is not posted for them in a terminal app, which runs
no run loop. Off Apple platforms a suite is a file of TUI's own, and every write to it in the process goes through a
store, which was already heard.

**Typing in an attributed `TextEditor` with the find bar up no longer reads the whole document a key.** In an editor
bound to an `AttributedString`, the bar made a `String` of the value's characters every time its view was evaluated,
several times a frame, and compared it with the text its matches were of: 12.4 ms a key in a 3.2 MB document, against
1.3 ms with the bar down. It now reads the characters the editor keeps for the value, which cost nothing while the
value is unchanged, and a key costs 2.3 ms.

**A row carrying a `.sheet` that is not up is served from the row memo.** A dismissed sheet kept every memo above it
from storing, on every frame, as a closed alert did, and for two more reasons: the dock it posts so that a sheet the
app opens docks on its first frame, and the `onChange` that runs `onDismiss`, attached when there was no `onDismiss`.
A served row now posts its sheet's dock again from the memo, a sheet with no `onDismiss` watches nothing, and only
the frame after a sheet closes declines. A sheet opened from a served row still docks on its first frame. What
presents it must be observed state, as for an alert.

**A row carrying an `.alert` that is not up is served from the row memo.** A dismissed alert declared, on every
frame, the one thing it does then that no memo can make again, giving back the focus a just-closed alert held, so
nothing above it was ever kept: fifty rows each carrying an `.alert` were all composed again on every frame, and an
`.equatable()` view holding one ran its body every frame. Only the frame after an alert closes does that now. As for
any control in a served row, what presents the alert must be state TUI observes (`@State`, an `@Observable`): a flag
in a plain class, read through `Binding(get:set:)`, does not reach a row the memo serves.

**Content blended over its own background blends with the background.** `Text("Hi").foregroundStyle(.cyan)
.blendMode(.multiply).background(.yellow)` drew cyan letters on yellow, and over another view multiplied the
yellow into that view; it now draws green letters on an unblended yellow, as SwiftUI does. The same holds inside
a list row's fill, a menu row's bar and a sheet's surface.

**A blend mode over a translucent view blends with it as it shows.** `Color.yellow.blendMode(.multiply)` over
`Color.blue.opacity(0.5)` multiplied into the blue at full strength, drawing black, where SwiftUI multiplies into
the blue as it shows over the page, an olive.

**A `PhaseAnimator` whose content does not animate steps at its animation's pace.** Over content with nothing to
animate, such as `Text("P\(phase)")`, each step finished in the frame that drew it, so the phases strobed at the
frame rate and the app drew sixty frames a second for as long as the animator was on screen. Each step now lasts its
animation's duration whether or not anything moves, and a one-phase animator rests once it appears. SwiftUI stalls
such an animator after its first step; TUI cycles it (a deliberate deviation, A11).

**A view drawn over a control takes its clicks, as in SwiftUI.** A later layer of a `ZStack`, or an `.overlay`, let
a click through to the button under it, so a "busy" scrim (`Color.black.opacity(0.4)`) over a form left the form
clickable, and a second click submitted it twice. A layer now takes the click wherever it draws (a glyph, a colour,
any cell of a `Text`); where it draws nothing (`Color.clear`, `.opacity(0)`, a frame's empty space) the click goes
through, as SwiftUI does. An app that lays a decoration over controls and wants them clickable through it adds
`.allowsHitTesting(false)` to the decoration. Hover, the wheel and the keyboard still reach the control.

**`.defaultFocus(_:_:priority: .userInitiated)` applies once.** It took the focus back on every frame, so no
other control on the page could keep it. It is now applied once, as `.automatic` is and as SwiftUI applies both on
macOS 15 (measured), and Tab, a click or a `@FocusState` write keeps the focus where it put it (the owner's ruling
O-13 (a)). Of two defaults that want the initial focus, the `.userInitiated` one still wins.

**Setting a `@FocusState` to `nil` leaves nothing focused.** The next frame gave the focus straight back to the
first control, often the field that had just resigned it, so `.onSubmit { isEditing = false }` began editing again.
As in SwiftUI, nothing is now focused until Tab, an arrow or a click puts the focus somewhere (the owner's ruling
O-12 (a)). A sheet presented meanwhile still focuses its first control.

**A `.keyboardShortcut` on an arrow key fires.** An arrow the focused control did not use moved the focus to
the next control, so `Button("Next") { … }.keyboardShortcut(.rightArrow)` never ran, bare or with any modifier. An
app's shortcut on an arrow now takes the key before the focus system moves the focus with it, whatever modifiers it
names, Shift included (the owner's ruling O-11 (a)). The focused control and an `onMoveCommand` around it still have
the arrow first, and an arrow no shortcut is on moves the focus as before.

**F5, or View ▸ Redraw, writes the whole screen again.** TUI writes only what changed since its last frame, so text
something else wrote over the app — a `print` in an action, a library logging to standard error, another program —
stayed until those cells changed, and resizing the window was the only way to clear it. Every menu bar's View menu now
ends with Redraw, on F5, which throws away TUI's record of the screen and repaints every row on the next frame, as a
resize does; F5 does the same without a menu bar, and F1's list names it under General. ⌃L, the usual repaint key, is
already a list row's swipe actions, so the key is F5, the refresh key of browsers and Windows. An app that binds F5
keeps it, and the menu item then shows no key.

**A filtered list that crosses 256 rows keeps the focus and its rows' state.** In scroll content, a loop beside other
views — `LazyVStack { TextField("Filter", text: $query); ForEach(results) { … } }`, or a `GroupBox` or
`DisclosureGroup` of a header and a loop — was drawn under an extra step of identity only while the loop had more than
256 rows. Each time a filter took it across 256, either way, the field beside it lost the focus mid-word and every
row's `@State` and `.task` started again. The step is now taken whatever the count, so nothing changes at 256; the
views' state starts afresh once, the first time an app runs on this version. So does a stack marked
`scrollTargetLayout()`, or in a scroll view with a `.scrollPosition` binding or an `onScrollTargetVisibilityChange`, a
stack that pins its sections, one with a section beside the loop, and a lazy stack's own `Section` written around the
loop — `LazyVStack { Section { ForEach(results) { … } } header: { TextField("Filter", text: $query) } }`. A section
beside the loop that holds a loop of its own, unpinned, still changes at 256.

**A lazy stack's sections made by a loop keep their rows' state and focus across 256 rows.** In `LazyVStack {
ForEach(groups) { group in Section(group.name) { ForEach(group.rows) { … } } } }`, pinned or not, with a title above
it or not, each section laid its rows out one way while the sections' rows together were 256 or fewer and another way
past that, so a row's `@State` and `.task` started again, and the focus left its row, each time the rows crossed 256,
either way, or the sections themselves did. Each such section is now drawn the same way at any count, as SwiftUI's
rows keep their state; the rows' state starts afresh once, the first time an app runs on this version. Below 256 rows
the stack still measures every row and places it exactly.

**A scroll view reads back each row of a lazy stack with a heading above its loop.** `.scrollPosition(id:)`,
`onScrollTargetVisibilityChange` and `.viewAligned` over a stack marked `scrollTargetLayout()` now see each row of
`LazyVStack { Text("Results"); ForEach(results) { … } }` whatever the loop's count. Past 256 rows they saw the heading
and the loop as two views: the bound id stayed `nil`, the visible ids were empty, and a scroll settled on the loop's top.
And `ScrollViewReader.scrollTo` reaches a row of such a loop of 256 rows or fewer, which it did not find.

**A control faded out with `.opacity(0)` takes no clicks.** A button at `.opacity(0)`, or under an ancestor's, was
still clicked where it was drawn, invisibly; SwiftUI's is not (measured). Below an `.opacity(_:)` of `1/48` a view now
takes no clicks, as under `.allowsHitTesting(false)`, each `.opacity(_:)` asked on its own value as SwiftUI asks it, so
`.opacity(0.1).opacity(0.1)` still takes them. Tab still stops on a faded control, as on SwiftUI's. A repeating fade
keeps its clicks at every phase.

**A tag, a badge, a z-index or a layout priority written inside `.overlay { }`, `.background { }`, `.contextMenu
{ }`, `.clipped()`, `.clipShape(_:)` or `.mask { }` is the view's.** Each of these stopped the container that
reads one, so `Text(name).tag(id).contextMenu { … }` on a static `List` row or a `Picker` option lost its tag and
fell back on its position, `.badge(7).contextMenu { … }` drew no badge, and `ZStack { a.zIndex(1).overlay { … }; b
}` drew `b` on top. They are read through now, as SwiftUI reads them (measured), and so is a spacing preference.

**A soft hyphen in a `Text` is one cell wide.** U+00AD was measured as taking no cell, but terminals give it one
(Ghostty and Apple's Terminal, measured), so a line holding one drew a cell wider than it was laid out, and pushed a
border or the next column a cell to the right. It is now measured at the one cell it takes.

**On xterm.js, `\.terminalCapabilities` says notifications, progress bars and clipboard writes are undetermined.**
They read as unsupported, a settled answer, though nothing was measured and the page can add any of them, which TUI
cannot see. An app that draws its own progress or posts its own notice where these are not supported does so as
before; one that tells the person their terminal cannot do them should not. `TUI_NOTIFICATIONS`, `TUI_PROGRESS` and
`TUI_OSC52` set to `0` still make each unsupported.

**The "N more rows below" line is in the view's language, and fits its width in any of them.** A `List`'s, a
`Table`'s and a `ScrollView`'s text indicator said "more", "rows" and "below" in English, with English's plural,
beside a count already written the locale's way. The words are now TUI's, in the language of the view's `\.locale`
and in the plural form the count takes there: "1 weitere Zeile unten", "0 ligne de plus au-dessus", "下にあと14行". The
line still drops words to fit a narrow view, now measured in cells, so a Japanese or Chinese line no longer runs
past the view it was fitted to, and a `Table` sized by its indicator is sized to what it draws.

**The colour picker and the gradient editor speak the app's language.** Their default titles ("Colour",
"Gradient"), the tabs from Semantic to Crayons, the opacity row's label and the 256 tab's "Show numbers" were English
whatever the language; they are TUI's words now, in all seven languages, and follow a subtree's `\.locale`. The
English is as it was.

**Undo and Redo titles are joined as macOS joins them, in every language.** Off macOS, and in the menu bar's Edit
menu everywhere, a named step's title was the verb, a space and the name ("Widerrufen Löschen"). It is now
Foundation's own format for the language, read off macOS: "Löschen widerrufen" in German, "撤销删除" in Chinese,
"Undo Delete" in English as before. Italian's Redo is "Ripristina", as macOS has it, where it was "Ripeti".

**An image's placeholder and its failure line are in the app's language.** An image still loading, with no text of
its own and no spinner, said "Loading..." in every language, and one that failed to load said "Error: …". Both are
TUI's words now, in the language a subtree's `\.locale` names: "Loading" in English, "Lädt" in German, and before
the reason "Fehler: ", "Erreur : " or "エラー：". The reason itself is still the loader's English.

**`EditButton` says Edit and Done in the app's language.** Its title was the English "Edit" and "Done", which no
table has, so every language read them in English; it now reads TUI's own `button.edit` and `button.done`, and
follows a subtree's `\.locale` as TUI's other buttons do.

**Pictures are sent again after a suspend or a hand-off.** After ⌃Z and `fg`, a hand-off to another program
(`\.handOffTerminal`), or `fg` after a `kill -STOP`, the app drew each picture's cells again but did not send the
picture, trusting the terminal to have kept it; a terminal that frees its pictures with the alternate screen (Ghostty
1.3.1 measured so for a strip) showed every picture blank until it changed. The app now deletes its pictures as it
hands the terminal back (or, after an external stop, as it takes it back) and sends each one on screen again in the
first frame after, at the cost of one transmission a picture. On iTerm2, whose one image store serves both screens,
the pictures no longer stay in the terminal while the shell or the other program has it.

**`ESC` and a key in one read are one Option chord, and an `ESC` with a byte that names no key does nothing.** A
terminal sending Option as Meta spells ⌥x as `ESC x`; TUI read `ESC` and a byte that names no key (NUL, ⌃], ⌃^, a
broken UTF-8 lead) as the Escape key, which closed a sheet or left a field though nobody pressed Escape. Such a pair
is now no event. NUL is ⌃Space (it was dropped), so `ESC NUL` is ⌃⌥Space. Escape and then a key pressed so fast that
both share one read is an Option chord, as it always was where the key has a name: press them further apart. ⌥⇥
(`ESC TAB`) is unchanged.

**rxvt's Home, End, Shift-arrows and Control-arrows work.** Home and End (`ESC[7~`, `ESC[8~`) did nothing, the
Shift-arrows were dropped, and a Control-arrow typed a letter. They now read as their keys.

**F1 to F5 work on the Linux console.** The console sends them as `ESC[[A` to `ESC[[E`, which TUI read as a sequence
it did not know followed by a typed letter, so F1 typed a capital A. They now read as the function keys.

**Shift-Return, Ctrl-Return, Ctrl-Tab and Shift-Space work under tmux's `extended-keys always` and xterm's
`modifyOtherKeys`.** Both re-code a modified key, as `ESC[27;2;13~` or `ESC[13;2u`, for a program that never asked,
and TUI dropped either spelling whole: those keys did nothing, and under xterm's level 2 no Control chord arrived,
⌃Q included. Both now read as the chord, the same key the kitty keyboard protocol reports for it.


**A `Spacer` in a `ZStack` with other layers is ignored, as in SwiftUI.** It made the stack report itself flexible,
and as large as its `minLength`, so a row dealt `ZStack { Text("x"); Spacer() }` all its spare width and then drew
the text alone, narrower than it had measured. Now such a stack is its layers' size. A `ZStack` of spacers alone
fills what it is offered, as SwiftUI's does, and draws nothing there.

**A `Spacer(minLength:)` has no length across its stack.** Its minimum counted on both axes, so
`HStackLayout { Text("a"); Spacer(minLength: 3); Text("b") }` (or the same through `AnyLayout`) was three rows tall,
`VStackLayout { Text("ab"); Spacer(minLength: 10) }` ten cells wide, and a `VStack` like it measured ten wide while
drawing two, leaving a row's trailing view short of the edge. As in SwiftUI, the minimum counts along the stack's
axis only; a spacer outside any stack keeps it on both.

**`ViewThatFits(in: .vertical)` measures its candidates at the width they are drawn at.** Each was measured as if
it had all the width it wanted, so a paragraph came out one line tall, fit every height, and was then drawn wrapped
and cut: `ViewThatFits(in: .vertical) { Text(paragraph); ScrollView { Text(paragraph) } }` never chose the scroll
view. As in SwiftUI, only the axes `in:` names are measured unbounded now, and the other keeps the real space.

**`HStack { Spacer() }` is no rows tall.** A row was never shorter than one row, so the SwiftUI idiom for a
full-width column, `VStack(spacing: 0) { Text("a"); HStack { Spacer() }; Text("b") }`, put a blank line between the
texts. As in SwiftUI, a row of nothing but spacers now has no height, and it still fills its column's width;
`LazyHStack` too. Any other row keeps its row: a row of colours, shapes or frames, which have no height of their own,
is still one row tall.

**On Windows, closing the app's window or tab quits it in order.** Closing conhost's window or Windows Terminal's
tab stalled the teardown until the system ended the app five seconds later, so it never got to its exit: settings
not yet saved were lost, and code after `App.main()` never ran. The teardown now finishes at once.

**An animating screen wakes the run loop once a tick, not twice.** Every render request made a `Task` to wake
the loop, and each one after the first left the loop a wake to find after its frame, so a page whose only activity
was a spinner went round the loop twice for each tick, and a key that changed state went round once or twice more
with nothing to do. Requests now share one wake a pass, and one the pass has already read wakes nothing.

**Keys typed behind ⌃Q are no longer handled.** ⌃Q and a Return read together (typed quickly, over ssh, during a
slow frame) ran the focused button's action, and could draw a frame, in an app that was quitting; anything else
typed behind it reached the app too. A quit now ends the reading of input where it is read, and the app leaves at
once, dropping the rest, as it already did when the keys arrived a moment later.

**A sectioned table's scrollbar stands in its column on the section headers' lines.** In a `Table` with sections
whose rows overflow, with the bar beside the rows, each section header's line drew the bar's cell straight after the
header's text (`Fruits▲`) rather than at the right edge. And a table with a bar measured one cell narrower than it
drew under `.scrollbarWidth(2)`, or, with wrapping columns or sections, at the default `.scrollbarSpacing`, wherever
its column headers were hidden: a parent sizing it by the measure gave it a cell too few.

**A focused value whose publisher stops publishing is gone from the next frame.** When a view publishing a
`.focusedValue` or a `.focusedSceneValue` was taken away, or published `nil`, every `@FocusedValue` reader went on
reading its old value, and no frame was asked for to show it gone: a command written `.disabled(selection == nil)`
stayed enabled, its shortcut working, until some other event drew a frame. The end of the frame now checks the
readings against what this frame published alone, and asks for the one frame that shows the value gone; a reader
drawn after a publisher of `nil` reads nothing at once.

**`@FocusedValue` readers share one reading.** Each read of a `@FocusedValue` merged, filtered and sorted every
publication afresh; a reading is now kept until a publication or the focus changes it, so a frame with thirty
readers (menu commands, toolbar buttons) makes two readings rather than a hundred and twenty.

**The menu bar keeps the same menu open when a menu comes or goes to its left.** The open menu was held by its place
in the bar, so a menu that appears conditionally (`if` in a `commands` body, or a standard menu whose items all went
away) put a different menu under the open one's highlight. The bar now holds the open menu, and the title the F10 bar
mode is on, by the menu itself; one that goes away closes, as before.

**A radio group knows its options by value.** An option's label and content were kept at its place in the group, so
a group built from changing data moved an option's `@State` (a slider's drag, a field's draft) to whichever option
came to stand there; they now go with the option, as a `ForEach` row's go with its id. The keyboard's cursor goes
with its option too, and onto the last option when the options shrink from under it, where a focused group showed
the focus on no option until a key was pressed. And an option whose label takes several lines is chosen by a click
on any of them, not on its first line alone; where the focus is drawn in reverse, all of them are reversed.

**Tabs whose values print alike keep state of their own.** A tab's content, its label and its context menu were
kept at an identity made from its value's `description`, so tabs over a `Hashable` class with no description of its
own (every instance prints as the type's name), two `Date`s in one second, or an enum case wrapping either shared one
`@State`, focus and kept subtree: a draft typed in one document's tab showed in the next. A tab is now known by its
value as a `ForEach` row is by its id; a `String`, `Int` or `UUID` value keys as before.

**Each text a `Canvas` draws keeps its own state, and is measured once.** Every text in a canvas shared one place,
so under a dissolving content transition (`.contentTransition(.opacity)`) and an animation each label dissolved from
the label drawn before it, and two labels with a strikethrough that changed retargeted each other's sweep. Each text
now keeps its state at its place among the canvas's texts, as an image does, so reordering the draws moves it with
the order. `draw(_:at:anchor:)` measured a text twice before drawing it; it measures it once.

**A `TextRenderer` keeps the text's own translucent colours, and a focused link's breath.** Under `.textRenderer(_:)`,
`Text("Ghost").foregroundStyle(.red.opacity(0.3))` was drawn full-strength red: the text writes a translucent colour
opaque and states its alpha beside it, and the renderer's redrawing kept only the words. Each glyph now carries its
text's alpha with it, wherever the renderer draws it. A focused link in the text breathes again where the renderer
draws its words as the text did; where it draws them otherwise, the breath stays off, so it cannot draw the words
back over the renderer's.

**A zero-width character no longer takes a cell in a `Canvas`'s text or under a `TextRenderer`.** A zero-width space
or a bidi mark (U+200B, U+200E/F, U+2066 to U+2069, as formatted dates and pasted names carry) was given a cell of its
own, so the rest of its row was drawn a column right of where the text was measured, and the row was a column
narrower on screen than it claimed: what was right of it on that terminal row moved left. It now rides with the glyph
before it, as the terminal draws it, and still counts as a character of the words (`Text.Layout.CharacterIndex`).

**A faint paint in a `Canvas` no longer erases the text under it.** A fill or stroke drawn over a glyph removed it
wherever its shape covered half the cell, at any opacity: a highlight at `opacity = 0.15`, a colour at 20 % and a
fill at opacity 0, which paints nothing, all deleted the labels beneath. A paint now covers a glyph where it hides at
least half the cell, its share of the cell times its alpha and the context's opacity, through a filter or a layer
too. The glyph it leaves keeps its ink untinted, with the paint as its field (a cell is a glyph or pixels), where
SwiftUI's text shows through tinted; `DrawingWithCanvas` says why the line is at half.

**A text field's suggestion fills it with all of its label's words.** A suggestion with no `textInputCompletion`
filled its field with the first row of its label as the menu drew it, so a label longer than the screen was wide, or
one that wrapped, wrote cut text to the binding, and a `.textCase(.uppercase)` above it wrote capitals. Its completion
is now its label's words as written: a `Text`'s, a `Label`'s title's, or what any other view draws at its ideal width.
SwiftUI shows such a suggestion but leaves it inert; TUI keeps it pickable, a deliberate deviation by the owner's
ruling of 2026-11-23.

**A ZWSP or a BOM in a text field or editor is drawn as a visible cell.** A character that takes no cell of its own
standing alone — a zero-width space pasted from a web page, the byte-order mark a file was read with, a soft hyphen, a
bidi mark, a combining mark at the start of a line — was counted as one cell and written as it was, which a terminal
such as Ghostty gives no cell: the row came out a cell short, the editor's scroll bar and the field's closing cap a
column to the left, and a caret on the character drew nothing. `TextField`, a vertical `TextField` and `TextEditor`
now draw it as `�` (U+FFFD), as they already drew a control character. An accent or joiner that is part of the
character before it is drawn as before.

**A `RadioButtonGroup`'s options can come from an `if`, an `if let` or a `for` loop.** The builder's documentation
promised all three, mixed with options written out, but none compiled: the block took options one by one, with
nowhere for the list a loop or a conditional makes to go. `RadioButtonGroupBuilder` now joins each statement's options
in written order, as the status bar's builder does.

**A WebAssembly app no longer stops after 2^31 cache lookups.** The render cache's statistics (`stats`,
`measureMemoTotals`, `rowWork` and the rest) are never reset while an app runs, and on wasm32, where `Int` is 32
bits, a screen redrawn every frame took the busiest of them past `Int.max` in days, or hours on a big page, and the
add trapped. They wrap now, as a statistic may, and `Stats.delta(since:)` and `RowWork.delta(since:)` give a frame's
share across the wrap. Their types are unchanged.

**A table behind a sheet stays faint past a bold cell.** On a terminal that has not reported its background, the
page behind a sheet or an alert is drawn faint, and a `Table` row's bold cell closes with SGR 22, which ends faint
too: the rest of the row came back to full strength. Faint is stated again after any 22, a table's or an app's own.

**Glass joined in a `GlassEffectContainer` frosts what is behind it all the way across.** Under each member the text
behind lost its glyphs, but the cells the container draws between the members let it through, tinted: two legible
stripes through a frosted pill. Those cells now frost with the first member's frost, as its own part does.

**`LC_ALL=C` means English, on Linux and macOS.** `LC_ALL=C app`, the usual way a script, a CI job or a bug report
asks for untranslated output, still spoke German on a German machine: `C` and `POSIX` named no language, so `LANG`,
`LANGUAGE` or, on macOS, the system's languages spoke instead. Where the first of `LC_ALL`, `LC_MESSAGES` and `LANG`
that is set is `C` or `POSIX` (`C.UTF-8` too), the language is now English, `LANGUAGE` and the system's languages are
not read (gettext's rule), and dates and numbers follow no region. A language chosen in the app still wins. By the
owner's ruling O-07 (b) of 2026-11-21.

**Strings are read in a language's script and region: `pt-BR` before `pt`, `zh-Hant` apart from `zh`.** Every lookup
used the bare language code, so a `pt-BR.lproj` or strings registered as `"pt-BR"` were never read, a Brazilian and a
Portuguese user read the same `pt` strings, and `.environment(\.locale, Locale(identifier: "zh-Hant"))` over an app
with both Chinese tables showed the Simplified one, where SwiftUI shows the Traditional. Each language is now read
under its full tag and then its bare one (`pt-BR`, then `pt`), everywhere a key is looked up: the languages the
environment asks for, a subtree's `\.locale`, the translations an app registers (keyed by any spelling, `"zh_TW"` or
`"zh-Hant-TW"`) and its `.lproj` folders. Traditional Chinese never falls back to `zh`, which is Simplified. By the
owner's ruling O-06 (a) of 2026-11-21.

**`Text(localized: "key")` follows a subtree's `\.locale`.** It read its key when it was made and kept the words, so
`.environment(\.locale, Locale(identifier: "de"))` did not change them, where `Text("key")` and
`LocalizedString("key")` under the same modifier read German. It is now the key's `Text`, read again when it is
drawn, and draws its string's Markdown, as SwiftUI's `Text` of a `LocalizedStringResource` does.

**A reader of Traditional Chinese is no longer given TUI's Simplified Chinese.** Under `LANG=zh_TW.UTF-8`, or a
Mac whose first language is `zh-Hant`, every one of TUI's words came out Simplified (文件, 编辑), beside English years
and months: the language was read as its code alone, `zh`. A language is now its code with its script where that is
not the language's own (`zh_TW` and `zh_HK` are `zh-Hant`, `zh-Hans-TW` is `zh`), so a Traditional reader gets TUI's
words in their next language or English, and an app's own `zh-Hant` strings, registered or in `zh-Hant.lproj` (or
`zh_TW.lproj`), first. Time spans written for Simplified Chinese in Taiwan are now Chinese, not English.

**`fg` after a ⌃Z in a handed-off program continues the app too.** A program started with
`handOffTerminal(running:arguments:)` and stopped by ⌃Z could, on a busy machine, leave the app stopped again after
`fg` while the program ran on: the app asked whether the program had been continued before `fg` had reached it. It
now asks for 50 ms before it stops with a program that stopped alone.

**An app drawing on its controlling terminal hears its keys again on macOS.** An app in a pipeline (`cat data |
app`) that answered `runWithoutTerminal` with `.drawOnControllingTerminal` drew, but no key reached it, ⌃Q included,
since 2026-11-10: its stdin was pointed at `/dev/tty`, which macOS's `poll` and `kqueue` cannot wait on, and the
loop took it for input at its end. Stdin and stdout are now pointed at the terminal's own device (`/dev/ttys005`), as
`ps` names it, on macOS; Linux keeps `/dev/tty`, which it waits on as any terminal.

**A selection follows the app's edits of the text, as in an `NSTextView`.** When an app changes the text bound to a
`TextField`, a `SecureField` or a `TextEditor` — lines appended to a log, another user's change synced in, a reformat
— an edit before the selection shifts it, one after it leaves it, and one that touches it leaves a caret at the end of
what it put in, so a text replaced whole leaves a caret at its end. A selection was kept by its numbers while they
fitted the new text, and the next key replaced text nobody had selected. A selection the app writes in the same update
(`selection:`) still wins; a text-only write now shifts the selection where SwiftUI keeps its numbers (and traps when
they no longer fit), and SwiftUI's `TextEditor(text:)` puts the caret at the end on any change: both are deliberate
deviations, by the owner's ruling of 2026-11-22. A binding that formats as it is typed (a hyphen put in a phone
number) leaves the caret after the character typed, not before it.

**A drag carried from the keyboard drops on a disabled destination, as the pointer's does.** A `dropDestination` or
`onDrop` view under `.disabled(true)` takes the pointer's drop, as SwiftUI's does, but a carry (Ctrl-R, then Tab)
passed it by, so only the mouse could drop there. A carry now stops there too and Return drops on it; it still takes
no focus, so Tab outside a carry skips it and Paste does not reach it (owner's ruling of 2026-11-23).

**A disabled view starts no drag from the pointer either.** `.disabled(true)` stopped a `draggable(_:)` or `onDrag`
view's Copy and Ctrl-R, but a press and a drag still picked it up. Now it starts no drag at all, as in SwiftUI, where
the disabled scope covers the modifier: `.disabled(true).draggable(x)` still drags, as SwiftUI's does. A drop
destination under `.disabled(true)` still takes the pointer's drop, which SwiftUI's does too. A disabled draggable
or destination now keeps its place in the focus order without taking the focus, so the focus leaving one goes to its
neighbour.

**An `onDrop` view takes a drop from the keyboard.** It was no focus stop, so a drag carried with Ctrl-R could not
reach it and Paste never landed there: only the pointer could drop on it. It is a stop now, as a `dropDestination` is,
or answers on its content's own: a carried drag stops there and Return drops it, and Paste drops what was copied, as
the item providers a drag of it would carry, so a `DropDelegate` hears the whole of a drop's calls.

**A picture shrunk to its box averages every pixel it covers.** A URL's picture, a decoded image and an animation's
frames were shrunk by a bilinear read of 2 × 2 source pixels per target pixel however large the source, so a
4000 × 3000 photo in a 40 × 12 box saw about one pixel in ten and fine lines broke up; a file's picture was averaged
down by whole blocks first and then read the same way. Every picture now goes through one resampler, an area average
in one pass: each pixel of the glyph grid, or of what a graphics protocol is sent, is the average of every source
pixel it covers, weighted by how much of each it covers and by its alpha, so a transparent pixel lends no colour.
Enlarging is as it was, and `imageSupersampling` now only softens an enlargement, a shrink having nothing left for it
to average. An image's `.interpolation(.none)` or `.antialiased(false)` reads each sample from the one pixel it falls
on, SwiftUI's nearest-neighbour read, where it used to mean that 2 × 2 read. A picture drawn smaller than it is comes out slightly different; a large one costs what its size says
(7.6 ms to shrink a 4000 × 3000 photo to 80 × 48 in release, where the bilinear read took 0.03 ms and the old file
path 17.6 ms). `RGBAImage.scaledBilinear(to:_:)` and `RGBAImage.boxReduced(by:)` are gone: call
`resampled(to:_:)`.

**On Linux, WebAssembly and Windows, every `UserDefaultsStorage` over one suite is one store.** A suite there is a
JSON file of TUI's own, and each `UserDefaultsStorage(suiteName:)` loaded the file and kept a copy of its own, so
`@AppStorage("theme", store: UserDefaultsStorage(suiteName: "prefs"))`, which makes a store with every view, read
another view's write only once it had loaded the file again, redrew nothing for it, and raced its save. Every store
over one suite now shares the file's one copy, its saves and its readers while any of them is alive, as two
`UserDefaults` over one suite do on Apple platforms: a write through any is read through every other at once.

**A `Data` an app kept in `@AppStorage` under TUI 0.6.0 reads back as itself on macOS.** 0.6.0 kept every value as
its JSON, a `Data` as a JSON string of base64, and the current build took those bytes for the value: `[1, 2, 3]` read
as the six bytes of `"AQID"`. Bytes that are such a string are read as that now, and a write keeps the value as
itself. A `URL` 0.6.0 kept was already read right; it is no longer handed to `UserDefaults.url(forKey:)` first.

**A `JSONFileStorage` let go with a write still unsaved saves it.** A write is saved on a queue that holds the store
weakly, so a store made in a function, written to and let go before the save ran wrote nothing and reported nothing.
It writes what is unsaved as it goes now.

**Scene state written just before a quit is saved.** Quitting flushed only the default store, and `@SceneStorage`
keeps its values in a store of their own beside it, saved on a queue of that store's own, so a scene's last write
could miss its file and the next launch restored the place before it. A store's `synchronize()` now flushes its
scene state too, and quitting flushes every store a scene names with `.defaultAppStorage(_:)` as well as the
default. A store a view's own `.defaultAppStorage(_:)` or a property's `store:` names is still the app's to flush.

**A large `TextEditor` holds a fifth of the memory it did.** Its lines were kept as arrays of `Character`, 16 bytes a
character beside the text itself; they are kept as UTF-8 now. A 10 MB document of 353,000 lines took about 224 MB of
heap once its editor had drawn, and takes about 44 MB (665 to 129 bytes a line; the lines' own share went from 518 to
79, and a line that fits its row keeps no wrapping data but its length). Opening one takes 92% less time, as its lines
are cut from the text's bytes and wrapped from them, and laying out a text an app replaces whole two thirds less. A line
of ASCII is wrapped and drawn from its bytes, without a `Character` made, compared and measured for each: wrapping a
whole document again, as a click into a large editor does, takes a thirtieth of the time it did (102 to 4 ms for
Stress's 3.2 MB `bigtext-find`), and a key in Stress's `bigtext` costs 18% less. A vertical `TextField` lays its text
out the same way. Nothing an app sees changes.

**SwiftUI's endless list runs in an app.** `ScrollView { LazyVStack { ForEach(0..<Int.max, id: \.self) { … } } }`
trapped on an app's first frame, and a lazy stack of ten million rows built ten million on it: the walk the first
frame makes of the page to learn its bars drew the stack's top screenful from every one of its rows. Past 256 rows,
a lazy stack drawn from its first row now builds only the rows down to the first that does not fit, so the first
frame builds about a screenful, and so do End, Page Down and a scrollbar drag.

**Every toast of a burst is shown: those that don't fit wait their turn, their timers too.** A stack showed the
newest toasts that fit, and the older ones aged off screen, so in a burst (ten uploads failing at once) most expired
unseen. A stack now shows the oldest toasts that fit, and the others wait for room with their timers stopped, so
each is shown for its whole duration. The newest toast is no longer always the one on screen.

**A body's reads of a `@State` all agree, however a background task writes it.** A write from a detached task that
landed while a body ran could change the value between two of that body's reads, so `if !items.isEmpty {
Text(items[0]) }` could find the array empty at the subscript and stop the program, and a child reading the state
through a `Binding` could see a different value from its parent's. Every read in a frame now gives the value the
frame's first read gave; a write from another thread shows in the next frame, which it asks for. A body that writes
its own state still reads its write back.

**Scrolling moves rows with a scroll region only on terminals TUI recognises and has measured.** Apple Terminal,
iTerm2, Ghostty, Warp and tmux are unchanged. Any other terminal, including one TUI could not identify, such as one
reached over ssh that names itself only as `xterm-256color`, now has a scrolled list's rows redrawn rather than moved,
which sends more bytes. A terminal that ignored the scroll command would have shown old and new rows mixed.
`TUI_SCROLL_OUTPUT=1` asks such a terminal to move them anyway.

**A toast from a sheet presented over a sheet stays on top once its sheet closes.** A sheet over a sheet that
posted "Removed" and closed left the toast drawn dimmed under the sheet beneath, its timer stopped until that sheet
closed too. A closed presentation's toasts now belong to what was beneath it.

**A toast posted from a window that then closes is shown in the window in front.** Posting "Saved" and calling
`dismissWindow()` left the toast waiting for good for a window that never came back: it was never shown, never went,
and kept the app waking four times a second. A closed window's toasts are now drawn by the window in front.

**A toast's action runs once, however quickly its button is clicked again.** A toast fades out for 0.3 seconds
after one of its buttons is chosen, drawn as it was, and a second click in that moment (a double click on Undo) ran
the action again. Choosing a button on a toast already dismissed now does nothing.

**The colour picker's channel fields read digits of any script, and fractions.** Typing "٥٠" or "５０" into a
channel set it to its maximum, and "12.5" in a percentage field read as 125, so 100%. Digits are now read by value,
in any script, and a point, a comma or the Arabic decimal separator starts a fraction, as macOS's colour panel takes
one: "12.5" is 12.5.

**The 256-colour grid's cursor stays on the swatch picked when the binding stores RGB.** A `ColorPicker` bound
through a store that keeps red, green and blue (a hex string in `@AppStorage`, a model's `r`, `g`, `b`) handed a
picked system colour back as RGB, and the grid moved its cursor to the nearest cube cell, so the arrows went on from
there. The cursor now stays where it is while its swatch is the bound colour.

**The Web Safe and Crayons tabs mark, and Crayons names, the swatch picked at any opacity.** With the colour
picker's opacity below full (opacity is on by default), picking a Web Safe or Crayons swatch drew no check on it, so
the arrow keys moved a cursor nobody could see, and Crayons showed no name. A swatch is now matched by its colour
alone.

**A following list with nothing selected answers ⌃A, ⌃V, the sort chords and Escape again.** Under
`.selectionFollowsCursor()`, a list or table whose cursor is on no row (nothing selected yet, or the app cleared the
selection) took every row chord and did nothing with it, where it meant to refuse only the row-moving ones: ⌃A
selected nothing, ⌃V entered no extend mode, ⌃S and ⌃D did not sort a table, and Escape stopped at the list instead
of going on to the page. Only the move chords are refused there now; ⌃V starts on the first row.

**After an app clears a following list's selection, the page keys start from the top.** Under
`.selectionFollowsCursor()`, a selection the app empties forgets the cursor, and Down and Up already started afresh,
but Page Down selected a page below the forgotten row and Page Up a page above it, and Shift with an arrow spanned
from it. They now act as on a list nobody has touched: Page Down selects a page below the first row and Page Up the
first, and Shift with an arrow starts from the first row.

**Several rows moved from the keyboard stay in their own section.** With two rows of a section in hand, End (or
Down past the section's last row) drew the landing slot under the next section's header, and Return left the cursor
on that header, though the rows landed at the end of their own section. In a list without sections the extra places
were a dead zone: Up had to be pressed once per extra row before the slot moved. An element of several rows nudged
down from the end of its section fired a move that went nowhere and put the cursor on the next section's rows, and
a drag held at the list's edge could carry its slot one place past its section. All of them now stop at the
section's last place.

**A list first drawn with a `nil` `Set` binding selects once it is given one.** `List(selection: isEditing ?
$picked : nil)`, SwiftUI's edit-mode idiom, took its kind of selection from the first frame, where the binding was
`nil`, and kept it: once editing began, no row drew selected and Space, clicks, Shift with an arrow and ⌃A did
nothing until the list's identity changed. A `List` now takes its kind from the initializer called, and a list or
table takes it again every frame, so a `Table` rebuilt at the same place from `Table(_:columns:)` to a `Set`
`selection:` initializer selects too.

**Mid-drag, the arrow, paging, Home and End keys scroll the view under the pointer with a text field focused too.** A
`.draggable` takes no focus, so a `TextField` or `TextEditor` focused before the drag kept it and took those keys
for its caret, and the view the drag was aimed into never moved. They now reach the drag first, as they do with
anything else focused; typing still goes to the field.

**A drag of a `List`'s selection carries it all, however fast it is dropped.** A press, a drag and a release read
together — on a slow frame, or over a link that delivers the reports in one burst — dropped the grabbed row alone and
left the rest of the selection behind, because a list learns its selected rows' values on the frame after the drag
begins. A drop that comes before that frame now waits for it.

**A drag whose release was lost ends at the next press.** When the terminal never reported the button coming up —
let go outside the window, or behind a multiplexer — the drag stayed in flight for good: the source drawn blank, the
destination targeted, `onKeyPress` handlers deaf, and nothing but another drag to end it. The next press now ends it
as a release over nothing does, the preview walking home, and then does what it would have done.

**A drop destination scrolled under a still pointer is targeted.** A drag held still at a scroll view's edge
auto-scrolls it, and the wheel and the paging keys move the page under it too; the destination it was over when the
pointer last moved kept `isTargeted` and the badge as it scrolled away, the one under the pointer was never told, and
an `onDrop` delegate heard neither leave nor enter. Each frame now asks again what is under the pointer.

**A `Table` row that takes a drop is lit while the drag is over it, whichever row has scrolled there.** With a drag
held over a row's `dropDestination`, rows scrolled under the pointer by the wheel, the edge auto-scroll or a paging
key left the first row lit as it scrolled away and the row under the pointer unlit, however the pointer moved along
the line afterwards, and after the drop the first row could stay drawn as selected until the next drag. The row under
the pointer is now the one lit, and none stays lit.

**A colour in the colon form (`38:5:n`, `48:2::r:g:b`) ends at its `39` or `49`.** Kept escapes spelling a
foreground or background colour as ITU T.416 does were passed through as codes TUI does not know, which only a full
reset ends, so the `39` or `49` after one was netted away as a change of nothing and the colour ran on. Such a colour is
now read as the colour it names and written in the semicolon form.

**A row's fill, faint, bold or reversal carries on after git's and grep's `ESC[m`.** Text drawn with
`.textKeepsEscapeSequences()` keeps the tool's own resets, and only `ESC[0m` (and the collapsed `ESC[0;…m`) was
recognised as one: after a bare `ESC[m`, `ESC[00m`, `ESC[;1m` or a reset after another parameter (`ESC[1;0m`), a
selected list row's highlight stopped in the middle of the text, a disabled row lost its faint, and the rest of the
row showed the terminal's own background instead of the page's. Every spelling of SGR 0 is now a reset there.

**A view cut to fit no longer paints its background, underline or reversal over what comes after it.** A child
drawn wider than the room it was given, a negative stack `spacing`, and every other clip of a line cut a styled run's
closing reset off with the rest of the line, so a sibling to its right, the gap before it and the row's padding out
to the terminal's edge were drawn in the run's background, underline or reverse video. A cut now closes what it
leaves open, and a wide character it splits is left as a blank cell in the view's own styling, so a filled view is
filled right up to the cut rather than one cell short. Lines that were already closed where they were cut are written
exactly as before.

**A pane served after its page's write keeps the memos inside it.** When a page's `@State` changed and a pane below
it compared unchanged, the pane was served, but every row memoized inside it was thrown away at the end of the
frame, so the next change inside the pane (a hover, a selection, one row's data) drew all its rows again. Those rows
are now kept, and that change draws only the row it touched: one row instead of 200 on a pane of 200 rows.

**A tinted glass keeps its tint's transparency while the window is inactive.** `.glassEffect(.regular.tint(…))` with a
translucent tint went more solid as the terminal lost focus, because greying the tint dropped its alpha. The colour
effects' arithmetic now keeps a colour's alpha.

**A palette whose roles are named colours builds its faces and fills from their dark values on a dark page.** A
`Palette` of an app's own with, say, `var accent: Color { .mint }` drew marks in the accent's dark value but mixed a
button's faces, the focus breaths, the selected and cursor rows' fills and the stripe from its light value, so a
focused control breathed between two hues. Every such derivation now resolves the roles for the palette's scheme
first. The shipped palettes, and `.tint(_:)`, are unchanged.

**`.colorMultiply(_:)` by a palette role multiplies, and a named colour multiplies by the value it draws as.**
`.colorMultiply(.accentColor)`, or by any palette role, changed nothing, text or picture, and
`.colorMultiply(.orange)` multiplied by orange's light value on a dark palette. The tint is now resolved against the
palette first, as every colour drawn is. The same for a `Canvas`'s `GraphicsContext.Filter.colorMultiply(_:)`.

**A gradient of named colours takes the dark values on a dark palette.** `LinearGradient(colors: [.mint, .blue], …)`,
and any gradient whose stops were all named colours (`Color.red`, `.mint` and the others) or asset catalogue colours,
drew their light values on every dark palette, while the same colour on its own drew its dark value. Its stops are
now chosen for the palette's scheme as a lone colour is, so such a gradient changes on a dark palette.

**An arrow key or mouse report split across two reads is no longer read as Escape and typing.** The input parser's
waits for a lone `ESC`, an unfinished sequence and a paste that pauses were counted in passes of the run loop, and any
wake of the loop is a pass: on a screen that animates or writes state from a task, an arrow whose `ESC` and `[A`
arrived in separate reads (over ssh, under tmux) could become Escape, `[` and `A`, a split mouse report could type its
coordinates, and a paste that paused could be ended with its rest typed as keys. The waits are timed on the clock
now, from when what they wait on arrived: 50 ms for a lone `ESC` (the Escape key lands 50 to 75 ms after the press),
200 ms for an unfinished sequence, and a second after a paste's last byte. A whole sequence behind one a new `ESC` cut
short is read at once, rather than at the next poll.

**A modifier-key alternate gives the focus back in a running app.** Under the kitty keyboard protocol, with
`Button("Forward") {}.modifierKeyAlternate(.option) { Text("Go to…") }` focused, holding Option for more than a frame
and letting go left the focus on the control the alternate had moved it to, instead of returning it to "Forward". The
run loop starts each frame's walk twice, and the held focus was aged by those starts rather than by frames, so it was
forgotten on the second frame. The tests drove one start a frame and passed.

**A negative `Grid` row spacing overlaps the rows; a negative column spacing is held at zero.**
`Grid(verticalSpacing: -1)` drew its rows apart while reporting them overlapped, and every row's buttons after the
first answered clicks a line above where they were drawn; the rows now overlap, the later on top, as a column's
children do. `Grid(horizontalSpacing: -5)` reported a width short by the overlap and drew nothing once that went below
zero; columns do not overlap yet, so a negative column spacing is held at zero. A `LazyVGrid` or `LazyHGrid` whose
spacing outweighs its lines no longer reports a negative size.

**A lazy stack whose spacing comes to minus its row height no longer crashes.** In
`ScrollView { LazyVStack(spacing: compact ? -1 : 0) { … } }` over one-line rows, the frame `compact` became true
divided by zero.

**A negative `spacing` in a column overlaps its rows, as SwiftUI's does.** `VStack(spacing: -1) { Text("a\nb\nc");
Button("x") {} }` drew four rows while reporting three, with the button's click region a row above where it was drawn,
and a parent that gave the column the rows it reported cut its last row off. Each child is now pulled up over the rows
before it and drawn on top of them, as in SwiftUI: the column reports, is dealt and draws the same rows, so two
bordered boxes at `spacing: -1` share a border row; clicks, focus pulses and fades land where the child is drawn; and
the column settles where an animation glided it instead of jumping a row the frame it lands. A spacing that outweighs
the content no longer reports a negative size, which made the stack vanish inside another: in a column and in a row, a
pull reaches back no further than the stack's first row or column.

**A row that draws nothing takes no line in a lazy stack of more than 256 rows.** In
`LazyVStack(spacing: 1) { ForEach(items) { RowView($0) } }`, a row whose body is empty, or framed to no height,
took no line and no gap at 200 rows, as in a `VStack`, but past 256 it was a blank line and a gap: the list grew
holes as it grew. It now takes none at any count.

**A long lazy stack's scrollbar reads its rows, not how long it sat on one screen.** Past 256 rows of several
heights, the rows not yet drawn are priced at the mean pitch of those drawn, and that mean counted a row once for
every frame it was drawn: a stack that sat on a screen of one-line rows while something animated above it went on
pricing the five-line rows paged through after it at one line, so the thumb, "N more below" and a scrollbar jump were
out by a factor of five. The mean is now one sample a row, it is taken at its fraction rather than rounded to a whole
line (rows of 1.4 lines priced at 1 put the total 29% short), and it starts afresh when the rows are replaced or the
width re-wraps them; an append keeps it.

**A lazy stack's estimate of the rows it has not drawn no longer overflows.** Past 256 rows, the lines of the rows
not yet drawn were `count × pitch`, which trapped for SwiftUI's endless-list idiom, `ForEach(0..<Int.max)`, unless
every row was one line with no spacing. The estimates are now held at a quarter of `Int`'s range, which the rows past
it are not reached by.

**Every row of a long lazy stack of mixed heights can be scrolled back to after End or a scrollbar jump.** In
`ScrollView { LazyVStack { ForEach(…) } }` past 256 rows of several heights, the scroll offset beyond the rows
drawn is an estimate, and scrolling up from the end could bring it to 0 with the first rows still above, out of
reach of every key, the wheel and Home; or bring the first row on top with lines still reported above it, which
the next scrolls up did not move. The offset is now reconciled where the rows reach the top: the first row is on
top exactly at offset 0.

**The programs TUI starts for a link, a paste or a question to tmux read none of your keys.** `open`/`xdg-open`, the
clipboard's paste helpers, and `tmux` and `gsettings` were started with the app's own input, the terminal in raw mode,
so one that read it could take keys meant for the app or change the terminal's mode under it: a terminal browser
that `xdg-open` falls back to without a desktop would have done both. Their input is now the null device, as
`notify-send`'s already was.

**On Linux, the clipboard helpers and `xdg-open` are found on `PATH`.** `wl-copy`, `wl-paste`, `xclip` and `xsel`
were looked for in `/usr/bin` (and `wl-copy` in `/usr/local/bin`) only, and `xdg-open` in `/usr/bin` only, so one
installed anywhere else, such as a Nix or Homebrew profile or `~/.local/bin`, was not used: copies went nowhere and
links did not open. They are now looked for as a shell looks for a command, as `notify-send` already was. macOS's
`pbcopy`, `pbpaste` and `open` are still taken from `/usr/bin`.

**A paste from this machine's clipboard keeps the line break it ends with.** A paste read through `pbpaste`,
`xclip` or `xsel` dropped one line break from its end, on the belief that the helper had added it, which none does:
a whole line cut and pasted elsewhere was joined to the line after it, on macOS too. The text now comes as the
clipboard holds it.

**`copyToClipboard` is called on the main actor, and a call from elsewhere no longer compiles and then ends the
app.** `CopyToClipboardAction.callAsFunction(_:)` was nonisolated, so a call from a detached task or another actor
compiled, and stopped the process at the copy, which runs on the main actor. It is now `@MainActor`, as every other
environment action's call is. Source-breaking for a call outside the main actor: hop to it, with `await copy(text)`
in a task or `MainActor.run`. A call in a view's or a command's action, the usual place, is unchanged.

**A picture inside a repeating fade, or behind one, keeps drawing.** On a terminal that draws pictures, a
`repeatForever` `.opacity` breath over an `Image`, or a breathing scrim laid over one, sent a copy of the picture for
every level of the breath on every row at each render, megabytes in one frame, and its frames named copies already
deleted, so the picture vanished for most of the breath. A picture under a repeating fade now fades in eight steps,
each copy is sent once, and every frame names one the terminal still holds.

**A view with a fade of its own inside a repeating `.opacity` breathes with it.** In
`VStack { Text("a"); Text("b").opacity(0.5) }.opacity(on ? 0.3 : 1)` under `.repeatForever`, `a` breathed and `b`
stood still at whatever value the last render drew, jumping when anything else rendered. The same held for
`.opacity(1)` over a background, an `.offset` child with its own fade, a translucent fill or a gradient's alpha inside
the breath. Each now follows the breath, at its own alpha times the breath's.

**Only the view whose tooltip is waiting asks for the frame that shows it.** While a tooltip waited out its delay,
every view with help that drew asked for a wake of its own at the same instant, and declared a side effect that kept
the render memo from storing any view containing it; a page with many views with help, a toolbar or a form, gave up
its memo for every frame drawn during the delay. Now the view whose tooltip it is asks, and the run loop's own wake
does the rest.

**A hover tooltip is matched to its view, not to its text.** Help on a view inside a view with the same help took the
outer view's tooltip away when the pointer left the inner one for the rest of the outer, until the pointer left and
came back; and under `.tooltipStyle(.popover)` hovering one button of a list whose rows' buttons share their help drew
a panel at every row. The pointer's tooltip is now found by the view that published it, and its text is compared only
for the focused control's tooltip.

**A popover tooltip is no longer wrapped to the width of its control.** Help on a view in an `HStack`, a toolbar or a
fixed `.frame(width:)` was wrapped at the few cells the view was given, so `Button("Save") {}.help("Save the document
to disk")` in a row showed its help a word or a fragment per row, and Help ▸ Show All Tooltips (Shift-F1) did so for
every toolbar button. The panel now wraps to the terminal's width, capped at 44 cells as before.

**A scroll view that draws its content twice in a frame reports only what the second drawing shows.** When a scroll
view drew its content again in the same frame (a seek whose measure turned out wrong, a focus reveal), the rows only
the first drawing had drawn were reported anyway: an `onGeometryChange` asking `.scrollView` was told where a row the
frame never showed was, and an `onScrollVisibilityChange` observer measured in that drawing could be told it appeared.

**A lazy stack whose rows watch their geometry no longer keeps an entry per row each time one scrolls out of its
window.** A row with `onScrollVisibilityChange`, `onGeometryChange` asking another coordinate space, or a
`GeometryReader` that left a `LazyVStack`'s window and came back left what had been kept for it behind, for as long as
the stack lived, and every later frame walked all of it: a hundred trips over one screenful of rows kept some 1,300.
They now go when the row's marker does.

**A row's `onScrollVisibilityChange` is no longer told `true` and then `false` while it is on screen.** Once a
`ForEach` row had been served from its memo, the next time it was drawn afresh (a terminal resize did it for every
row, as did a change to the row) its observer was reported as a newly appeared view, and its earlier registration as
one that had left, so the app went on believing a visible row was hidden. A mouse handler written outermost on such a
row lost its owner the same way while the row was served.

**A suggested token's view holding `@State` no longer breaks the search field's suggestions menu.** The `token`
view of `searchable(text:tokens:suggestedTokens:token:)` was drawn, for each suggested token in the menu, where the
field keeps its own state, so its first `@State` took the place of the field's, and the menu never stayed open; every
token's view shared one state besides. Each is now drawn at a place of its own, keyed by its token, so its state stays
with its token as the ones before it are chosen.

**A `Picker`'s `currentValueLabel` holding `@State` no longer breaks the picker.** A menu picker drew the view it
shows as its current value where it keeps its own state, so the label's first `@State` took the place of the picker's,
the label lost its state every frame and the drop-down never stayed open. The label is now drawn at a place of its
own, and keeps its state while the picker shows it.

**A highlighter whose publish is refused for an older text is asked for its lines again.** Under the highlighting
seam's SPI, the lines a publish refused for a text the editor has moved on from named are listed in the next update's
`linesToStyle`, where the window holds them, moved through the edits since. They held the tokens the refused publish
said were stale, and a parse's changed ranges, of the tree it had just made, no longer named them, so a highlighter had
to remember them itself, or publish its whole window after each refusal.

**Rows stay whole on a terminal set to draw ambiguous characters wide.** Where iTerm2's "Ambiguous characters are
double-width", or Apple Terminal's or GNOME Terminal's equivalent, is on, box drawing, arrows, `●`, Greek and Cyrillic
advance two cells, and a part of a row rewritten on its own landed left of where the row was drawn, leaving old glyphs
beside the new. TUI now asks at startup, inside an exchange it already makes, and on such a terminal rewrites changed
rows whole. Layout still counts those characters one cell there.

**An `AnyView` whose content changes type starts the new content's state afresh.** In
`loggedIn ? AnyView(Home()) : AnyView(Login())`, or a wizard's `AnyView` steps, the view swapped in was handed the
`@State` of the one it replaced wherever their states lined up, so text typed in one screen showed in the next,
and a screen swapped back found what it had held. Content of another type is now a new view, as in SwiftUI; the
same type wrapped in a new `AnyView` keeps its state, as before. Only what the content made is dropped: a control
that draws erased labels at its own place, as a search field's suggestions menu does, keeps its own state.

**A view of plain data is compared by its bits, as SwiftUI compares it.** A view holding a `Double` that went from
`0.0` to `-0.0` kept showing `0.0`, a view holding `.nan` ran its `body` on every frame, and a view holding a struct
whose `==` compares an id alone was served stale when another of its fields changed. A field of plain data every byte
of which is defined (numbers, `Bool`s and structs of them, with no padding) is now compared by its bytes, `Equatable`
or not, and an `.equatable()` view is unchanged when its bytes or its `==` say so, as measured on SwiftUI. Anything
else, a `String` above all, is compared by its `==` as before.

**A test can ask what a cell is drawn in.** `TestScreen.style(at:)` and `style(of:)` give a cell's foreground and
background as the terminal is sent them, and whether it is bold, faint, italic, underlined (and in which shape),
struck through or reversed, so a test of colour no longer parses escape codes out of `styledLines`.

**A highlighter can ask whether its text is still the editor's.** Under the highlighting seam's SPI, a session's
`isCurrent(_:)` says whether a version is the one a publish would be taken for, so a long parse can stop for a newer
text without publishing to find out.

**A highlighter can be tested without an editor.** Under the highlighting seam's SPI, TUITesting's
`TestHighlightSession` plays the editor (an edit, a whole write, a scroll) exactly as a `TextEditor` tells its
highlighter of them, runs a highlighter and steps it until it waits for the next update, and reads back the tokens
and marks it published and every publish's outcome. `TextEditorText(_:version:)` makes a text as an editor hands it
over, and `TextEditorTokens` reads back as a collection of offsets and tokens. TUITesting now depends on
TUITextInput.

**A `TextEditor`'s highlighter can mark ranges of the text itself, such as its parse's errors.** Through the
highlighting seam (SPI), `publish(marks:of:)` gives the editor ranges of a version of its text, each drawn in a
token's style over the highlighting and under the app's own `.textEditorMarks`. The editor carries them through its
edits, its undo and redo, and the app's writes, as it carries an app's marks, so a highlighter publishes them again
only when they change, and no longer has to send them round through the app's state and a view's body. It returns
a `TextEditorPublishOutcome`, as a publish of tokens does: `.kept` of every line of the text, or `.refused`.

**Undo and redo in a highlighted `TextEditor` keep the colours of the lines they don't touch.** They write the text
whole, as an app's write to the binding does, and the editor forgot every line's highlighting at once, so the whole
pane drew plain until the highlighter answered, and the highlighter was told the text was all new. The editor now
finds the lines a text written whole changed, from what it shares with the text before at either end: the other
lines keep their colours, a line changed in place keeps its own shifted until the highlighter restyles it, and the
highlighter is given the change, as for a key.

**A `TextEditor`'s highlighter is told which lines it must style.** Through the highlighting seam (SPI), each
update now carries the `window` of lines the editor keeps tokens for, and `linesToStyle`, the lines of it the editor
holds no tokens of the update's text for: lines never styled, lines an edit put in or edited in place, and lines
scrolled out of the window and back. A highlighter that published only the lines its parse said changed left those
last drawn plain until each changed again. `publish` returns a `TextEditorPublishOutcome` rather than a `Bool`:
`.kept(lines)`, the lines the window held, which a publish for lines the editor has scrolled away from leaves
empty, or `.refused`; a highlighter that tested the `Bool` tests `isRefused`.

**A list's locked rows stay locked when they are out of sight.** A row's `.deleteDisabled()`, `.moveDisabled()` and
`.selectionDisabled()` were known to its `List` only while the row was drawn, so once the mouse wheel had scrolled the
cursor row away, Delete deleted a `.deleteDisabled()` row and Ctrl+Down moved a `.moveDisabled()` one, a drag of the
selection carried a pinned row that was off screen, and Select All or Shift+End selected the `.selectionDisabled()`
rows off screen. A list now remembers what each row refused by its id until the row draws without it or leaves the
data, and the keys that act on rows it has never drawn (Delete, the move keys, Select All, a Shift range) look at those
rows first, without drawing anything. Select All over a long list pays for that once, on the key.

**A link in a `Text` read in a subtree's language opens what it says and breathes when focused.** A key-made `Text`
with a link, under `.environment(\.locale, …)` naming another language, routed its links by the runs of the app's
language: a translation with its link in another run crashed, one that swapped two links opened the other, and a
focused link had no focus look in colour. The links are now the ones drawn.

**A `Stepper` drawn where one over another value type was steps its own value.** Two steppers at one place, say an
`AnyView` choosing between one over an `Int` and one over a `Double`, kept the first one's handler: the arrows
stepped the old binding within the old bounds while the read-out showed the new value.

**A `Form`'s `ForEach` rows keep their controls' state by element.** In `Form { ForEach(items) { … }; Button("Add")
{ … } }`, removing an item left its row's drawn state (a `DisclosureGroup`'s expansion, a field's caret, the focus)
to the row that took its place, and each item added moved the button after the loop, so the focus left it at every
press. A loop's rows are now drawn under their elements' ids, as in a `VStack`, and what follows the loop keeps its
place, in both form styles and in a long windowed columns form.

**A view after an `if` keeps its state when a view of several is drawn whole.** In an `AnyView` of a view whose
body is `Text("a"); if c { X(); Y() }; Counter()`, as in a menu's items, the counter was reset, and lost the focus,
each time the `if` flipped, and so did a view after a builder `for` loop when the loop grew. It now keeps its place,
as in a stack and in SwiftUI.

**A theme's button style now wins over a primitive button style set further out.** `Theme(buttonStyle:)` on a panel
inside a `.buttonStyle(.glass)`, or inside any custom `PrimitiveButtonStyle`, left the panel's buttons in the outer
style. It now ends it, as `.buttonStyle(_:)` naming any style does.

**A button under a primitive button style keeps its focus id and its menu.** Under `.glass`, `.glassProminent` or a
custom `PrimitiveButtonStyle`, the button `Button(configuration)` builds lost the button's `.focusID(_:)`, so
`focus(id:)` found nothing, and a pop-up menu's trigger opened on the release instead of the press. A press in a
menu also closed the menu twice. `Button(configuration)` now keeps all three as the button had them.

**A custom `ButtonStyle` can hold `@State` of its own.** Its body is drawn where the button keeps its own focus id,
hover and press, and its first `@State` took the button's focus id: of another type, the two replaced each other
every frame and the style's state reset; of the same type, a debug build stopped on an assertion. The button now keeps
its own state where no view's `@State` can reach it.

**A table's column menu, scrolled sideways, marks every column the table shows.** It took the columns on screen for
the shown ones: a column scrolled out of sight was listed unmarked, choosing it did nothing, and with one column in
sight Hide and every entry were off. Choosing a shown column off screen now hides it.

**A table keeps a column's cell state and its `.fit` width with the column when a condition before it changes.**
Both were kept by the column's position among the columns built, so `if showKind { TableColumn("Kind", …) }` turned
off handed the next column the `@State`, focus and memos of Kind's cells, and Kind's `.fit` width, which a check of
the rows on screen could accept: a `.fit` column then cut a long value off screen with `…`. They are now kept by the
column's place in the column closure, as a width a user gives a column already was.

**A table whose columns all show a key path redraws every row when the columns move or change key path.** A table
of `Equatable` rows keeps each row's line while the row is unchanged, and moving a column in its customization,
choosing a column's key path by a condition (`value: metric ? \.metres : \.feet`) or swapping two like columns with
an `if`/`else` left every kept row drawing the old cells under the new headers, until its data changed.

**A frame larger than its space now keeps its content in sight.** A frame whose minimum or fixed size is more than it
is given, such as `.frame(minWidth: 400, minHeight: 300)` on a macOS root view, is cut to the space it has, and its
alignment placed the content in the whole frame before the cut: centred, the content was drawn past the edge, and on
an 80×24 terminal that frame drew a blank screen. Its alignment now places the content in the part that is drawn, so
`Text("Hello world").frame(minWidth: 20)` in 12 columns draws `Hello world` rather than `    Hello wo`.

**A focused scroll bar is no longer drawn again for every key.** A focused `ScrollView`'s or `TextEditor`'s bar
breathes, and the bar kept from one frame to the next was kept only while the breath's clock had not moved, which it
does every 50 ms: so a key typed in a focused editor drew the bar again, and its sixteen frames of breath, almost
every time. The bar is now kept until something it is drawn from changes, and shows the frame of its breath the clock
is on. A bar under a still focus style (`.selectionIndicatorStyle(.none)`, or breathing off) also now dims and
brightens with the window as the other focus indicators do.

**A `TextEditor` bound to an `AttributedString` and an `AttributedTextSelection` keeps its selection binding while the
find bar is up and after it closes.** The bar showed its matches through a selection of its own, put in the app's
place, so from the moment it came up the app's selection was neither written nor read: a Bold button acting on it
made bold whatever was selected before Ctrl-F.

**Replace All no longer hangs on a large text, and keeps the styling between its matches.** It replaced each match
in a fresh copy of the whole text, found by walking it from its start, so thousands of matches in a large document
took minutes; it is now one edit, made in one pass, and still one step to undo. In an editor bound to an
`AttributedString`, every character from the first match to the last took the attributes of the first: each match
now takes those of the text it replaces, and the text between them keeps its own. Replace (of the current match)
is made the same way, so it no longer lays the whole document out again either.

**Typing with the find bar up costs what it costs with the bar down.** The bar's matches were found again by a
search of the whole document every time the editor's view was evaluated, twice, so with the bar up each key in a
large text was a search of all of it: 1.6 s a key in a 3.2 MB document with a match on every line. They are now found
once for a query and carried through each edit, searching again only the lines it touched.

**What a `GeometryReader`'s content draws follows a size that an `onAppear` or `onChange` moved in the same frame.**
When an effect changed the layout around a reader, such as an `onAppear` loading a saved sidebar width, the frame was
laid out again with the reader at its new size, but kept rows below the reader were drawn as they were at the old one,
and stayed so until something else drew a frame; the next frame then also redrew them for no reason. They now follow
the size the frame is written with.

**A `ForEach` row reading an `@Observable` its parent's `body` doesn't read keeps updating.** A row closure such as
`Text(selection.current == item.id ? "▶" : " ")`, where only the closure read `selection`, stopped being redrawn
after one change that left every row on screen as it was (a selection moved to a row out of sight, a title set for
one): the next change, even to a row in sight, was never drawn. The rows checked after such a change now go on
watching what their closure read.

**`.animation(_:value:)` animates a change in a row that was kept from an earlier frame.** A `ForEach` row over
`Equatable` data, a view in `.equatable()` or a view of the app's own that TUI kept forgot the value its
`.animation(_:value:)` watched on the first frame something else on the page drew, so the next change to it jumped
to its end instead of animating. The value is now remembered for as long as the view is on screen, drawn or kept, and
a view that left and comes back still appears without animating.

**A number that is not a number, infinite, enormous or negative no longer crashes the app, wherever it is handed
in.** About thirty places turned an app's `Double`, `UnitPoint`, `Date` or stated length into a count of cells or
nanoseconds with a conversion that traps, and an ordinary slip reached each: `index / (count - 1)` with one element,
`remaining / rate` with a rate of 0, a ratio guide on a row squeezed to no height. Each now gives the least surprising
answer instead. A wait that is infinite is never: `LongPressGesture(minimumDuration: .infinity)` (SwiftUI's idiom for
"tell me while it is pressed"), `tooltipDelay = .infinity` and an animation, completion or scroll glide longer than
292 years never run out, where a wait just short of that used to fire at once. An anchor that is not a number is the
leading edge, and one that is infinite reaches as far as anything can (`scrollTo(_:anchor:)`,
`.scrollPosition(id:anchor:)`, `.defaultScrollAnchor`, `.viewAligned(anchor:)`, `LayoutSubview.place`,
`gridCellAnchor`, `popover(attachmentAnchor: .point(_:))`, `matchedGeometryEffect(anchor:)`,
`.transition(.scale(anchor:))`, which also stays inside its view). A timer over an interval that ends at an infinite
`Date` (`Text(timerInterval:)`, `Text(_:style: .timer)`, `ProgressView(timerInterval:)`, the timer and stopwatch
formats) shows the longest face there is and stops. A negative size is none (`Spacer(minLength: -1)` on its own, a
`safeAreaInset` spacing past both views), and a huge stated length is held to 65,536 cells as every other one already
was (`VStackLayout`, `HStackLayout` and `FlowLayout` spacing, a `Spacer` or `GridItem` changed after `init`, a
visual-effect or transition offset, nested `safeAreaPadding`, a decoded `TableColumnCustomization` width). End on a
size-to-fit split view's divider widens the sidebar as far as the detail's minimum allows. Also: a separator alignment
guide, a canvas shadow's offset, a curve editor's point and its percent read-out (held to 0...100%), a custom
animation at an infinite speed, a symbol effect's near-zero speed, a huge spring-loading delay preference, a pixel
mouse geometry reply past any display, and `.opacity(.nan)`, which drew whole over the page and not at all over a
sibling and is now invisible on both. `TimelineView(.animation(minimumInterval:))` with an interval below a `Date`'s
resolution no longer hangs its first frame, nor does a `ProgressView(timerInterval:)` whose start is too far off
for whole seconds.

**F1's list of shortcuts can show the keys you read with `onKeyPress`.** Give an `onKeyPress` on a key or a set of
keys a `label`, TUI's own parameter, and F1's list shows its keys under that label in the page's section while its
view is on the screen: `.onKeyPress(keys: [.leftArrow, .rightArrow], phases: .all, label: Text("Steer")) { … }` is
listed as `← →  Steer`. The label defaults to `nil`, so code written for SwiftUI is unchanged and lists nothing. The
`onKeyPress` on a set of characters and the one on any key take no label, since they name no key to show.

**An app can send a key through the whole input chain with `@Environment(\.postKeyEvent)`.** A key posted with it
goes where a typed key goes, the `onKeyPress` handlers round the focused view, the focused control, the status bar,
the shortcuts and TUI's own keys, so another device's presses, such as a gamepad's buttons, can stand for keys
without a path of their own. Its phase is delivered as posted: a release reaches the handlers that ask for `.up`
even where the terminal reports none. It is delivered once the frame being drawn is on the screen, and a key posted
from inside a key handler waits for the next frame instead of running the chain inside itself.
`FocusManager.dispatchKeyEvent(_:)` is unchanged: it is the focus system's layer alone.

**An object handed down with `.environment(\.key, object)` no longer makes every body below it run every frame.**
A value set under an `EnvironmentValues` key that isn't `Equatable`, such as a model object or an `Optional` of one
set to `nil`, couldn't be compared from one frame to the next, so nothing below it was ever kept: beside a running
`TimelineView` every body under it ran twice a frame, 125 times a second where 4 ran without it. It is now compared as
SwiftUI compares it: an object by identity, so a mutation inside the object (observed, for an `@Observable`, by what
read it) is not a change to the environment, and a different object is. A value nothing can compare, such as a
closure or a struct that isn't `Equatable`, still can't be.

**Below an environment value that can't be compared, each body runs once a frame, not twice.** Under a value set
with `.environment(\.key, value)` that nothing can compare, a closure or a struct that isn't `Equatable`, no memo
keeps anything, so each of an app's views below it ran its `body` to be measured and again to be drawn, every frame.
The body a measure ran is now kept for the draw that follows it.

**`Tools/Web/build.sh` builds your app's browser page into your package, not into TUI's checkout.** With
`--package-path`, the module, its resources, the manifest and a copy of the page now go into the package's own
`.build/web/`, or the directory the new `--site DIR` names, and `Tools/Web/serve.py --site DIR` serves them. Before,
they always went into TUI's `Tools/Web/site/`, replacing the Example's build there, and into a SwiftPM checkout of TUI
when the app depended on it by URL. A directory `--site` names must be empty or an earlier build's; a rebuild replaces
only that build's module and resources. With no options the script builds the Example into `Tools/Web/site/` as
before.

**A key in a `TextEditor` taller than its view no longer draws the scroll bar again.** The bar, and the frames of its
breath while the editor holds the focus, were drawn afresh every frame, every cell spelled anew, though a key rarely
moves the scroll: a sixth of a key's cost in a 3.2 MB document. The editor now keeps its bar with what it was drawn
from, as a `ScrollView` keeps its own, and draws it again only when one of those moves. A key in that document costs
about a fifth less, and in a wrapping editor of two thousand lines about a third less (release build).

**A scroll view disabled while it does not hold the focus shows a pinned thumb without colour.** Its bar was kept
from the frame before, when the view was enabled, so on a terminal with no colour the thumb stayed `▒` where a
disabled view's is `░`.

**A menu item whose key is Return or Escape shows `↩` or `⎋`.** A bare Return or Escape is the default or the cancel
action, in SwiftUI and here, and `KeyboardShortcut.displayString` was `nil` for those two roles, so a menu row bound to
either, with `.keyboardShortcut` or `keyboardShortcutHint(_:)`, showed no key. They are now drawn as a macOS menu draws
them, and as the shortcut overlay already did: `↩` and `⎋`, or `Return` and `Esc` where keys are spelled out
(`TUI_KEY_SYMBOLS=0`) or in ASCII (`TUI_PLAIN_TEXT`). `displayString` is no longer optional, since every shortcut now
has one: drop a `?? ""` written after it.

**A table's or a list's selection menu is wide enough for each item's key.** A
`contextMenu(forSelectionType:menu:primaryAction:)` menu was drawn as wide as its widest title alone, so an item with a
key equivalent or a `keyboardShortcutHint(_:)` had its title cut to make room for the key (`Show in Fi… ⌃N`), where a
`.contextMenu` drew the same items whole. The question asked before the menu opens, whether its items draw anything,
held each item's key, and the menu then measured its rows without them. It is now as wide as each title and its key,
as every other menu is, and cuts a title only where the screen is too narrow.

**A focused `.focusable()` view shows that it has the focus.** It draws the standard focus tint behind its cells,
breathing on the same clock and in the same colour as a list's cursor row, where SwiftUI on macOS draws a focus ring
round it; until now it took Tab and the keys and looked exactly as it did unfocused. This changes the look of every
`.focusable()` view while it is focused. A view that already draws its own focus look, from `@FocusState` or
`\.isFocused`, should add `.focusEffectDisabled()` outside its `.focusable()` to keep only its own; the Focus System
article's "Your own focus look" shows the recommended ways. Cells that paint their own background, such as a filled
`Canvas`, don't show the tint. A control inside a focusable container still draws its own focus when it holds it, and
the container then draws none.

**A `TextEditor` draws marks: ranges of its text an app styles, such as a parse error's underline.**
`.textEditorMarks(_:in:)` gives the editors below a list of `TextEditorMark`s, each a range and the attributes to
draw it in, together with the text the ranges were found in. That text may be a few keys behind the editor's: the
editor carries the marks through its own edits since, so an app's parse can lag the typing without its marks landing
in the wrong place, and a mark whose text was deleted goes. Marks are drawn over the text, its attributes and its
highlighting, and under the selection and the find bar's matches, and are never written into the text. SwiftUI has
nothing like them; they are TUI's own, and public.

**A `TextEditor` can be highlighted by a styler of the app's own, through a seam that is SPI for now.** With
`@_spi(TextEditorHighlighting) import TUITextInput`, `.textEditorHighlighter(_:style:)` gives the editors below a
`TextEditorHighlighter`: a tree-sitter adapter, say, run in a task of its own off the main actor, which takes the
editor's text as it changes (every edit since the last as one change by whole lines, in UTF-8 bytes) and publishes
tokens for the lines on screen, which the editor draws over its text without writing them into it. The editor never
waits for it, and keeps a line's tokens, moved with the edit, until the styler publishes the line again. Being SPI,
all of it is outside the API stability policy and may change in any release, minor ones included, until it is made
public. The Example's Text Input page shows both: JSON highlighted through the seam, its brackets that don't match
marked.

**A `Canvas`'s text stays inside the canvas.** A glyph drawn at the canvas's right or bottom edge, `x: size.width` or
`y: size.height`, landed in the column or row past it, and a wide glyph in the last column ran a cell over, so the
canvas came out a cell wider or taller than its frame, and where its frame cut a wide glyph back the row was left a
cell short. A glyph that doesn't fit wholly inside the canvas is now not drawn, as the canvas already clipped
everything else it draws.

**Text drawn in a `Canvas` costs far less.** Each piece of text a canvas draws, with `context.draw(Text(…), at:)` or
`draw(_:in:)`, was laid over the canvas's cells by rebuilding and re-measuring every row of the canvas, so a treemap's
few dozen names cost more than all its fills. Each run of text now rewrites only its own row. A page-filling canvas of
40 fills and 40 short labels redrawn every frame takes 10.2 ms a frame where it took 17.4 ms (the same canvas without
its labels takes 5.4 ms); what it draws is unchanged.

**The help key shows a `help` written inside a `.focusable()` view.** Only a `.help` written outside the modifier
reached the keyboard: `Rectangle().help("…").focusable()` showed its tooltip under the pointer, but `?` showed nothing
when the view had the focus. A view now has one help however its modifiers are ordered; of a help inside the
modifier and one outside it, the inner one shows, as under the pointer. A help on a control inside a focusable
container, `Button("…").help("…")`, stays the control's.

**An `onMouseEvent` handler leaves the hover to the views inside it.** Its region was the control under the pointer,
so an `onHover`, `onContinuousHover` or `help` inside it, and a `Button`'s hover face, heard nothing, though the
handler returned `false` for every event; `onScrollWheel`, which is built on it, did the same. The handler now hears
the pointer come and go as `onHover` does, beside the views inside it, whatever it returns; presses are offered to it
as before.

**A click on a `.focusable()` view reaches what is inside it.** The modifier's click-to-focus (its `.edit`
interaction, one of the defaults) put a region in front of the view that took every left press and the hover, so a tap
gesture on the view, an `onHover` or `onContinuousHover`, a `help` tooltip under the pointer, and an `onMouseEvent`
inside it never ran, in whichever order the modifiers were written. As on macOS, the click now focuses the view and
reaches them too: `Canvas { … }.onTapGesture { location in … }.focusable()` runs its tap and takes the focus. A left
press focuses the view as it comes down, rather than on the release. A control inside the view that takes the click
as its own, a `Button`, keeps it, and the view doesn't take the focus from it.

**A toast fades over the page instead of out of a blank box.** A toast's fade was spent against its own surface,
which a floating layer paints opaque, so the frame a toast was posted on drew an empty box over the window, neither
the toast nor what was under it, and both its fades drew the toast coming out of and going back into that box. The
fade is now the toast's layer's: at the start of its fade-in and the end of its fade-out the window shows through
unchanged, and half way the two are mixed. Its buttons stay reachable throughout.

**A test can read the progress bar and the desktop notifications an app sends.** `TestApp.terminalProgress` is the
progress the app's views state with `.terminalProgress(_:)` (what a terminal that draws a bar is sent), or `nil` while
none states one, and `TestApp.desktopNotifications` lists the toasts posted on the desktop too, whichever route a
running app would send them by. Neither is on the screen, so a test could check only the model behind them.

**A `TestApp` draws toasts of its own, on its test clock.** A toast posted in a `TestApp` was stamped by the machine's
clock and faded by the test's, so its box was drawn blank over the window until the two clocks agreed, and again
after its time until real seconds had passed; and every `TestApp` in a process drew the same queue, so tests running
at once drew each other's toasts. Each `TestApp` now puts a queue of its own at `\.notificationService`, as it has
its own `@AppStorage` store and undo manager: a toast fades in from the instant it is posted and has gone once
`advance(by:)` has passed its fades and its duration. A running app still draws `NotificationService.current`. A
test sees what its app posts through `@Environment(\.notificationService)`; a post through
`NotificationService.current` goes to the process's queue, which no `TestApp` draws, so a test that read such a toast
on the screen should have the view post through the environment.

**A view's `.foregroundStyle(.foreground)` is the default foreground, as in SwiftUI.** It drew the style in force,
red under `.foregroundStyle(.red)`, where SwiftUI draws the default foreground whatever is above (#272727, measured on
macOS 15.8.3), and the levels inside it as the plain levels. It now states no style at all: text below draws the
palette's foreground, and a `Text`'s own or a view's `.secondary` inside it the palette's secondary tier. A `Text`'s own `.foregroundStyle(.foreground)` still draws the style in
force, as SwiftUI's does.

**A view's content level under a view's level replaces it, as in SwiftUI.** `VStack { … }.foregroundStyle(.secondary)`
inside a view with `.foregroundStyle(.secondary)` drew the outer secondary at half strength again, where SwiftUI draws
the plain secondary (#808080, measured on macOS 15.8.3); under `.secondary` below `.foregroundStyle(.red)`, an inner
`.primary` drew the secondary red where SwiftUI draws red. A view's level, and a shape's `.fill(.secondary)`, is now a
level of the style the level above it was a level of: the palette's tiers under a level of no style, red's under a
level of red or under `.red.secondary`, and under `.foregroundStyle(.red, .blue)` the primary red and the secondary
the named blue, through any level between. A `Text`'s own level is unchanged.

**A bold under a medium `fontWeight` stays medium, as in SwiftUI.** `Text("x").bold()` inside a view with
`.fontWeight(.medium)` drew bold, where SwiftUI keeps it medium (measured on macOS 15.8.3). TUI draws medium as it
draws regular, since a terminal has only bold, normal and faint and medium is far nearer regular, so the text now draws
normal, like the medium text beside it. The same goes for a Markdown `**` span, bold fragments of a joined text, a
view's `.bold()` nearer than the weight, and a text's own `bold().fontWeight(.medium)`. A view's `.bold()` farther out
than a medium or light weight does make a text's own `bold()` below it bold, as in SwiftUI, where TUI drew it faint
under a light weight; a text with no bold of its own still draws the weight.

**A bold under a light `fontWeight` stays light, as in SwiftUI.** `Text("x").bold()` inside a view with
`.fontWeight(.ultraLight)`, `.thin` or `.light` drew bold and faint, where SwiftUI draws it ultralight (measured on
macOS 15.8.3): a bold applies to the weight in force. It is now drawn faint, and so is a Markdown `**` span, a bold
fragment of a joined text, and a view's `.bold()` on either side of the light weight. A text's own `fontWeight` still
decides for itself, and a faint that is not a weight, a caption's or `.dim()`'s, still takes a bold.

**A `Text`'s own `.secondary` under a view's `.foregroundStyle(.secondary)` is the plain secondary, as in
SwiftUI.** It was the view's secondary at half strength again, a paler grey than SwiftUI draws (#808080, measured on
macOS 15.8.3), and the text's `.primary` there was the view's secondary rather than the foreground. Under a view's
content level with no style above it, a text's own level now replaces that level, every level from `.primary` to
`.quinary`, for a fragment of a joined text too. Under a view's level of a colour, such as a `.secondary` below
`.foregroundStyle(.red)`, a text's own level is still a level of that secondary red, as in SwiftUI.

**A focused `List` whose rows are redrawn every frame no longer builds its cursor row's whole breath each frame.**
The cursor row of a focused list breathes by handing the run loop every frame of its breath, sixteen copies of its
lines, to replay between renders. In a list of live previews, a `TimelineView` in each row, the list is drawn again
on every tick, before any of those frames is replayed, and building them was a tenth of the frame. Where the list
will be drawn again before its breath next steps, it now draws the row at the step on screen and builds no other;
what the terminal shows is unchanged.

**Building TUI on macOS requires the macOS 26 SDK (Xcode 26, or Command Line Tools 26); macOS 15 still runs it.** An
app built with Xcode 26's SDK still deploys to macOS 15, as before. The macOS 15 SDKs (Command Line Tools 16.x), never
supported, no longer build TUI at all: a Mac with only those Command Line Tools needs Xcode 26 or Command Line Tools
26. With that SDK alone, `AttributedString`'s `subscript(_:)` with an `AttributedTextSelection` is always there on
macOS 26, and a change made through `transform(updating:body:)` is tracked by Foundation on macOS 26 in every build.

**A disabled `TextEditor` or `Slider` no longer looks live on a 16- or 256-colour terminal.** Both fade their
colours toward the page when disabled, but such a terminal can round the faded colour to the same palette entry as
the original: an editor's highlighted run then drew exactly as enabled, and at 16 colours a `.knob` or `.marker`
slider with its value hidden drew disabled exactly as enabled on the Man Page, Silver Aerogel and Solid Colors
palettes. Where the terminal rounds away the fade of a colour the control actually draws (a run the editor shows,
the colours a slider's track style and ticks are drawn in), the control is now drawn faint, as other disabled controls
already are where their grey rounds to their enabled colour; a colour it doesn't draw, a hidden value's grey
included, doesn't count. Enabled controls, and 24-bit terminals, draw as before.

**`TUI_PLAIN_TEXT=transliterate` is a supported option, no longer an experiment.** Spelling other scripts in Latin
letters before layout, for a terminal that shows only ASCII, keeps its default (off unless named) and does what it
did, but it now falls under the API stability promise, as the rest of the end-user variables do. `TUI_PLAIN_TEXT`,
with its `1` and `0`, moves from the variables for developing TUI to the end-user table, so an app's generated man
page and the EnvironmentVariables article list it under Text and language. No experiment is left.

**A frame no longer reads the whole process environment.** Each frame looked up which terminal it was drawing for, to
say which underline styles it draws, and that copied every environment variable the program has. The answer is now
read once, when the app starts drawing, as the rest of what TUI knows about the terminal is.

**Frames under a running `TimelineView` spend less time comparing environments.** Each view kept above a running
timeline is checked against the environment it was built under at every frame, and the first such check in a frame
sorted that environment's values in a way that copied each of them many times over. It now sorts only their keys, and
a frame of an animated tile launcher costs about 7% less.

**A `ZStack` beside a running `TimelineView` no longer composites its layers again at each entry when none moved.** A
launcher's animated preview, a picture with its loop's timeline in a `ZStack`, was put together cell by cell at every
frame of every preview on the page. While a timeline is live the composite is now kept with everything it was made
from and served while none of it has changed. `TUI_KEEP_TIMELINE_ANCESTORS=0` turns this off with the rest of the
timeline's keeping, to compare.

**A `.frame(width:height:)` no longer measures what it holds.** A frame pinned on both axes is its pins whatever its
content measures, and its measure now says so without asking the content. Beside a running `TimelineView` this is most
of what an entry cost: a timeline's measure reads the clock, so every measure above it was taken again at each entry,
and a launcher's row of bordered tiles, each with an animated preview in a fixed frame, measured every tile through
its focus modifiers and its border at every frame of every preview. Now the measures above a pinned frame are kept.
What the frame holds is drawn as before.

**A disabled `TextEditor` fades its coloured runs too.** Its plain text went to the palette's tertiary tier, but a
run's own colour, in an editor over an `AttributedString` or one with highlighting, kept its full strength, so the
editor was half faded and its coloured words looked live. Now each run's ink, background and line colours keep their
hue faded toward the page, as a disabled slider's accent is; re-enabled, they are drawn as stated. SwiftUI's disabled
`TextEditor` (macOS 15) fades nothing at all; this is a deliberate difference, the owner's ruling of 2026-11-19
(Deliberate deviations from SwiftUI, T13).

**A focused `List` draws its selected row once a frame.** The row under the cursor of a focused list, where it
was selected, was drawn twice on every frame on which nothing could serve it: once at the standard background
prominence, while the list learned whether its rows overflow, and again when the list raised it. In a list of live
previews that was one row in eight drawn again every frame, 5% of the frame. The row is now raised before it is
first drawn.

**Of two of a `Text`'s own modifiers of one kind, the first written wins, as in SwiftUI.** TUI kept the last:
`Text("x").foregroundStyle(.red).foregroundStyle(.blue)` drew blue where SwiftUI draws red, and the same went for
`font`, `fontWeight`, `bold`, `italic`, `underline`, `strikethrough`, `textScale`, `dim`, `lineLimit` and
`truncationMode` (measured on macOS 15.8.3). A level written first is now a level of the style written after it
(`.foregroundStyle(.secondary).foregroundStyle(.blue)` is the secondary blue), and a `bold()` before a weight applies
to it (`.bold().fontWeight(.light)` is light). `fontWeight(nil)` is the font's own weight, over a weight or bold
stated after it or above it, as in SwiftUI, where it was no statement at all. `customAttribute(_:)` goes the other
way, as SwiftUI's does: the last of a type written wins, a whole concatenation's over a fragment's own. An app that
restyled a `Text` by writing a second modifier after the first should write the one it wants first, or put the
second on a view around it.

**`Text`'s own `foregroundStyle(_:)` takes any `ShapeStyle` and returns a `Text`, as SwiftUI's does, and its
`.secondary` is a level of the style above it.** It took only a `Color`, so `Text("x").foregroundStyle(.secondary)`
was `Color.secondary`, the palette's fixed secondary tier, whatever style was stated above; SwiftUI draws the stated
style at the secondary level there (red at half strength under `.foregroundStyle(.red)`, measured). The content levels
(`.primary` … `.quinary`) now resolve where the text is drawn, against the style in force: with none stated they are
the palette's tiers, as before. A level named by `foregroundStyle(_:_:)` plays no part in a text's own, as in SwiftUI.
Any other style — `.tint`, `.foreground`, a gradient — keeps the result a `Text`, so it can be interpolated into
another; a gradient on one fragment bands across the text. A `Text` is no bigger and no slower for it.

**An outline `List` whose selection cannot name its rows draws them.** A `List(_:children:selection:)`, or a
`List` holding an `OutlineGroup`, whose selection's type was not its nodes' id type drew no rows at all, where a flat
list's rows are drawn and select nothing. The outline's rows are now drawn the same way, and a debug build warns
about the mismatch as it does for a flat list.

**A `Toggle`'s subtitle takes a stated `.foregroundStyle`.** The second view of a toggle's label, the subtitle
under its title, was always drawn in the palette's secondary tier, over any style the app stated: under
`.foregroundStyle(.red)` the title was red and the subtitle grey. It is now secondary only where no style is stated,
and takes a stated one whole, as the title does, as SwiftUI's does on macOS 15.8 (checkbox and switch, bare and in a
grouped `Form`; under `.foregroundStyle(.red, .blue)` both lines are red).

**A click after a Tab into a `LazyVStack` keeps the focus where it was clicked.** Where a Tab into a lazy stack in a
`ScrollView` and a click on one of its rows were read in the same batch of input, before a frame between them, the
frame after took the focus back from the clicked row to the stack's first row, the row the Tab alone would have
landed on; an arrow key or a `@FocusState` write after the Tab was undone the same way. The frame now carries a Tab
on only while the focus is still where the Tab left it.

**A view with a running `TimelineView` in its `.background` or `.overlay` no longer composites the two again at each
entry.** The view itself was already served, but the modifier put it over (or under) the timeline's layer afresh at
every entry, cell by cell: three quarters of each frame of a game board with its loop in its background, for the
picture the entry before had made. Now, while a timeline is live, the composite is kept with everything it was made
from and served while none of it has changed. `TUI_KEEP_TIMELINE_ANCESTORS=0` turns this off with the rest of the
timeline's keeping, to compare.

**A `List` or a `Button` beside a running `TimelineView` is no longer drawn at each of its entries.** Their rows'
and labels' content was already served, but the controls themselves drew again whole at every entry: a list listed,
laid out and composed its rows, and a button measured and drew its label, about a fifth of each frame of a launcher
of previews beside a 60 Hz loop. Now, while a timeline is live, each is memoized at its own identity as a view of the
app's own is, and served while its value, its environment and what it reads are unchanged, as in SwiftUI. A control
that holds the focus is still drawn at each entry, as it was. `TUI_KEEP_TIMELINE_ANCESTORS=0` turns this off with the
rest of the timeline's keeping, to compare.

**Tab reaches a link in a `Text` far down a `LazyVStack`.** A link inside a `Text` is a focus stop, and an eager
`VStack`'s Tab and Shift-Tab land on one however far off screen, but a lazy stack's way in passed it by: the rows it
looks through for something to focus are drawn with no mouse handling, and a link was a stop only where there was
some. Tab from a button over a thousand lines of text went to the scroll view, not to the link on line 300. A link is
now a stop wherever there is a focus system, as a button is; one on screen takes a click and shows the pointing hand
as before.

**A menu opened from the keyboard keeps its highlight until the pointer moves.** A pop-up menu, a context menu, a
submenu, a picker's drop-down or a field's suggestions opened by a key under a pointer resting where it last moved to
lit its first row, and then took the row under the pointer, so Down and Return went on from a row the keyboard never
chose. It now takes no row from the pointer until the pointer moves, as a macOS menu does; the first move lights the
row under it, the row it rested on included. A menu the pointer opens follows it as before.

**What a frame changes under the resting pointer after it is drawn is drawn before the next key.** A frame's hit
regions re-resolve the hover under a pointer that has not moved, and what that changed — a menu's highlight moved to
the row under the pointer, a hover lit — waited for a frame while a key already waiting was handled first: Return
could run a menu row the screen had not lit. The run loop now draws that frame before it reads on.

**A click forgets where the pointer last moved to when it lands elsewhere.** TUI counted the pointer as resting on
the cell of its last reported move until the next one, so with the moves between unreported, a menu opened by a click
on its trigger could light the row under that old cell as it opened: Down then went to the row after it, and Return
ran that. A press, a release or a wheel tick at another cell now says the pointer has left it.

**A `TimelineView`'s entry runs the timeline's content, and nothing above or beside it that has not changed.** At
each entry of a running timeline TUI ran the `body` of every view above it, up to the app's (and whatever their
initialisers made, sixty times a second under `.animation`); drew again the view a timeline in its `.background` or
`.overlay` is drawn behind or over, `.equatable()` or not; and handed a slower timeline's content a new date whenever
anything else drew, so `.animation(minimumInterval: 0.2)` beside a 60 Hz timeline stepped at 60 Hz. Now, as in
SwiftUI, the views above a live timeline keep what their bodies built from one entry to the next while their values,
environment, state and what they read are unchanged; a timeline's entry drops only what is drawn inside it; and an
animation schedule's content sees the date of its current entry until the next one. `TUI_KEEP_TIMELINE_ANCESTORS=0`
runs the bodies above a timeline at every entry again, to compare.

**A `Table`'s column titles take the `.foregroundStyle` in force.** They were drawn in the palette's secondary tier
whatever the style said, while the cells below took it; now the titles take it too, as SwiftUI's header does (measured
on macOS 15.8). A chosen column's title keeps the selected row's colours. Only a style the app states: a container's
default for its text, such as a grouped form value's secondary tier, leaves the titles their own colour, as it leaves a
button's label or a field's text.

**A `ColorPicker`'s label takes the `.foregroundStyle` in force.** It was always drawn in the palette's secondary tier;
it still is where no style is stated, and takes the style where one is, as SwiftUI's label does (measured on macOS
15.8).

**A button's label, and a `Link`, take the `.foregroundStyle` in force.** A button's label was drawn in its style's own
colour whatever `.foregroundStyle(_:)` said, in every button style, and a `Link` in the accent; now the label is drawn
in the style, as SwiftUI's borderless, plain and link buttons and its `Link` draw it (measured on macOS 15.8), and as
its bordered buttons do on iOS. A `.style(.control(.button))` foreground still wins over it, and a destructive role's
colour over both. What is built from buttons follows: a `DisclosureGroup`'s label, a `Menu`'s, a `.button` toggle's,
a `.menu` picker's value and a `NavigationLink`. Hover still lifts the colour in force, and a disabled button still
draws in the tertiary tier. A button in a form value's place keeps its own colour under the value's secondary tier,
as a field does. The search field's ✗ is drawn in the secondary ink it always asked for. macOS draws its bordered
buttons, menus and pop-ups with AppKit, which ignores the style; the compatibility guide lists them.

**A `TextField`'s and a `SecureField`'s text take the `.foregroundStyle` in force.** What was typed (or its bullets)
was drawn in the palette's foreground whatever `.foregroundStyle(_:)` said, in every field style and in a vertical
field; now it is drawn in that style, as SwiftUI's is (measured on macOS 15.8). A `.style(.control(.textField))` or
`.style(.control(.secureField))` foreground still wins over it. The prompt, the caret and the selection keep their own
colours, as SwiftUI's prompt does, and a disabled field still draws its text in the palette's tertiary tier. A field
as a form value keeps its own colour under the value's secondary tier, as SwiftUI's does. A `TextEditor` keeps its own
there too.

**A form value takes a stated `.foregroundStyle` whole.** A `LabeledContent`'s value in a grouped `Form` or a list's
row is drawn in the secondary tier; under a `.foregroundStyle(_:)` it took a secondary level of that style, and now it
takes the style itself, as SwiftUI's value does (measured on macOS 15.8). Without one it is still the secondary tier.

**The focus goes straight to a `LazyVStack`'s row on the way in.** Where a Tab or Shift-Tab went into a lazy stack
whose rows on screen had nothing to focus (below), the key moved the focus to the scroll view or the control past the
stack, and only the frame after it found the row and took the focus on: one frame showed it on the way, an
`.onChange(of:)` of a `@FocusState`, and a `@FocusedValue`, saw it pass through there, a text field there saw
`onEditingChanged` fire, and a key typed in the same instant as the Tab went to it. Now the frame before the key walks
the stack in wherever the focus stands beside it, so the key lands on the row. The price: a stack with nothing to
focus has all its rows asked once, on the first frame the focus stands beside it, and again only when its data
changes (a button over 10,000 lines of text: 10,014 rows built on that frame). The first key after launch, read before
a second frame is drawn, and a Tab behind another key in the same batch that moved the focus, still go the old way,
with no frame showing the focus on the way. Where the rows' data isn't `Equatable`, the way in to the row found is
looked through again on the frame after each key, and not on every frame the focus stands beside the stack.

**Tab from a control above a `LazyVStack` in the same `ScrollView` reaches the stack's first row however far
down.** With a button over the stack — `ScrollView { VStack { Button(…); LazyVStack { … } } }` — Tab from the button
looked no further than 64 rows into the stack for a row with something to focus, and past more rows with nothing to
focus it left for the scroll view; Shift-Tab from a button under the stack likewise. And Tab from outside the scroll
view passed no more than 64 views with nothing to focus over the stack. Both now go however far, as in a `VStack`.

**Tab finds a `LazyVStack`'s first row under a header in its `ScrollView` too.** The way into a lazy stack from
outside its scroll view (below) worked only where the stack was the scroll view's whole content. Under a header with
nothing to focus — `ScrollView { VStack { Text("Header"); LazyVStack { … } } }` — Tab stopped on the scroll view when
the rows on screen had nothing to focus, and landed on the first row on screen when they had, instead of going on to
the stack's first row with something to focus; Shift-Tab past a footer likewise. Now a stack among other views of the
scroll content is walked into as one that is the content is; a header or footer with a control keeps the focus on
that control.

**A disabled vertical `TextField` looks disabled wherever a one-line one does.** A disabled field drawn without
colour, or in a palette whose dimmed text is its normal text at 16 colours, is drawn faint; a field made with
`axis: .vertical` was not, and looked enabled there. It is now drawn exactly as a disabled one-line field is.

**A `TextField` or `SecureField` written directly in a `Form` puts its title in the label column.** It was a plain
row, drawn full width, whose title was only the empty field's hint, so the row lost its title as soon as anything was
typed. Now `TextField("Name", text: $name)` in a form is a field row, as in SwiftUI's form on macOS: the title in the
label column, right-aligned with the others (leading the row in a grouped form), and the field in the value column,
the same row `LabeledContent("Name") { TextField("", text: $name) }` draws. As in SwiftUI, the title is then not also
the hint: an empty field shows its prompt, or nothing. A field with an empty title sits in the value column, and
`.labelsHidden()` hides the title altogether.

**Tab into a `LazyVStack` from outside its `ScrollView` lands on the stack's first row, and Shift-Tab on its
last.** Coming in from the control before the scroll view, the focus landed on the first row on screen, and Shift-Tab
from the scroll view or the control after it on the last row on screen, then went round only those rows, as SwiftUI's
lazy stack does. It now lands on the stack's first or last row with something to focus, however far off screen and
past however many rows with nothing to focus, and scrolls it in, as in a `VStack`; a stack with nothing to focus is
passed by. The rows looked at on the way run no `onAppear`, so a "load more" on the last row runs only once it is on
screen. Rows whose controls have an explicit `.focusID(_:)` are now walked like any others: the arrows and Tab could
leave the stack for a control outside it before reaching its last row.

**A `TextEditor`'s text takes the `.foregroundStyle` in force.** It was drawn in the palette's foreground whatever
`.foregroundStyle(_:)` said, over a `String` or an `AttributedString`; now it is drawn in that style, as SwiftUI's is
(a gradient gives its one representative colour). In an editor over an `AttributedString` a run's own
`foregroundColor` still wins, as in a `Text` of the value. The selection, the caret and the find bar's matches keep
their own colours, and a disabled editor still draws its text in the palette's tertiary tier.

**`.border()` hugs what it borders: padding is the inset, as in SwiftUI.** A border used to put a blank cell of its
own between the content and the line, on the left and the right, so `Text("Hi").border()` was 6 cells wide and
`.padding(1).border()` could not give one cell of room — it gave two. That cell is gone (the owner, 2026-11-17):
every bordered view loses one cell inside its line on each side, and the padding before the border is the only room
between them, as SwiftUI's `content.padding(n).border(...)` reads. **To keep the old look, add `.padding(.horizontal,
1)` before `.border`** — `Text("Hi").padding(.horizontal, 1).border()` draws exactly what `Text("Hi").border()` did.
Each ring of `width:` is now just its line. The line still goes round the content rather than over its edge, since a
terminal cannot stroke a line over text. TUI's own chrome — menus, popovers, notifications, a `GroupBox`'s box, a
grouped `Form`'s sections, the bordered text field styles — keeps its room and looks as it did.
`.backgroundStopsAtContent()` is gone: it kept the border's blank cell clear of a background, and there is no such
cell left to keep clear. With `.padding(.horizontal, 1)` before `.border()` for the old look, a background written
after the padding reaches the line as the padding's own, and one written before it stops at the content:
`.background(m).padding(.horizontal, 1).border()` is what `.backgroundStopsAtContent()` drew.

**A frame that changes nothing under a fade no longer blends the fade again.** The rows under a translucent layer
that is blended at the screen itself (a `.opacity`, a translucent colour, a `Color.clear` under a `TimelineView`)
were taken apart and blended on every frame the app wrote, changed or not. A game's loop that asks for a frame sixty times a second
over a board that moves once a second spent over a third of each frame there. Each row's result is now kept and used
again while its line and the claims over it are what they were; what is written to the terminal is unchanged. The
same now holds under a sheet or an alert: the page below it is veiled, and its fades blended, only where a row
changed, where every row of it was veiled again on every frame the dialog was up (about a tenth of such a frame).
And the dialog is drawn into the rows below it without taking each of them apart again: where it lands on a row is
worked out once and kept while the row and the width of the dialog's line on it are what they were, whatever the
dialog draws there, which was another tenth of a frame under a sheet.

**Arrows Follow Layout goes through a scroll view's content before leaving it.** With `TUI_ARROW_FOCUS=geometric`,
Up from the top row on screen in a `ScrollView` went to a button above the scroll view instead of the row just above
the viewport, in a `VStack` or a `LazyVStack` alike, and Down at the bottom or Left and Right at the sides did the
same wherever the control outside lay as near: a row out of sight lies, on screen, where the controls around the
scroll view are drawn. An arrow now prefers a control in the same scroll views as the focused one, out of sight or
not, and scrolls it in; it leaves the scroll view only when nothing in its content lies that way. Only along the axes
the scroll view scrolls: Right from a row of a vertical list goes to the button beside it, not to a control far down
the list that lies further right.

**`TextEditor` edits an `AttributedString`.** `TextEditor(text:selection:)` takes a `Binding<AttributedString>` and an
optional `Binding<AttributedTextSelection>`, as SwiftUI's does on macOS 26. The text is drawn in its attributes as a
`Text` of it draws them: colours, bold for semibold and heavier fonts, faint for light and lighter ones, italic,
underline and strikethrough, a link in the accent and underlined. Every edit is made in the value in place, so the
characters around it keep their attributes; typed text takes those of the character before the caret (a paragraph's
first character's at its start, a selection's first character's over it), or the typing attributes the app gave an
insertion point; text moved by a drag keeps its own, as an `NSTextView`'s does; undo brings attributes back with the
characters. A value the app writes, such as one it recoloured,
is taken whole: its characters are read and compared with the editor's, about 0.2 ns a character, and the lines on
screen are styled again.

**A paragraph's `lineHeight` in an `AttributedString` is drawn, in whole rows.** `string.lineHeight =
.multiple(factor: 2)` compiles and draws as SwiftUI's spelling does, crudely: a terminal row is a whole line, so each
line of the paragraph takes its factor's rows, rounded with a half down (1.6 and 2 take two, 2.6 and 3 three, 1.2 and 1.5
one, at most eight), the rows past the first blank, and nothing follows a text's last line. The presets (`.normal`,
`.tight`, `.loose`, `.variable`), `.leading(increase:)` and `.exact(points:)` take one row: a row's height in points is
the terminal's font's, which TUI does not know. On Apple platforms the attribute and `AttributedString.LineHeight` are
Core Text's own, macOS 26 only as in SwiftUI, and Core Text gives no way to read a factor back, so TUI compares the
value with each multiple of 0.05 from 1.55 to 8.5, and any other factor draws one row there; before macOS 26 a program
cannot set a line height, as in SwiftUI. On Linux, Windows and WebAssembly TUI declares the same names itself and reads
every factor. It belongs to a whole paragraph, as `alignment` does. A `Text` puts the blank rows after each line, on top
of `.lineSpacing(_:)`'s, and measures them; a `TextEditor` puts them after each row of the paragraph, where they belong
to the row above for a click, the Up and Down keys step over them, the caret never stands on one, and the scroll and
its bar count them. The editor reads a paragraph's line height when it first shows it, as it reads its colours, so a
large text costs a screenful: the scroll bar's extent grows by a paragraph's blank rows once it has been shown.

**A paragraph's `alignment` in an `AttributedString` is drawn.** `string.alignment = .center` (or `.left`, `.right`)
compiles and draws as it does in SwiftUI. On Apple platforms it is Core Text's own attribute, so it needs macOS 26,
as SwiftUI's does, and naming `AttributedString.TextAlignment` is never ambiguous; TUI re-exports Core Text there, as
`import SwiftUI` does. On Linux and Windows, which have no Core Text, TUI declares the same names itself, with no
gate. To align a paragraph on macOS 15, set TUI's own `paragraphAlignment` (`.leading`,
`.center`, `.trailing`), which draws on every platform and macOS; where a paragraph states both, `alignment` wins.
Either belongs to a whole paragraph: set on a word, it is set on the word's paragraph, and text typed into the
paragraph takes it. A `Text` aligns each of the paragraph's lines within its own width, as `.multilineTextAlignment`
aligns all of them, and wins over that modifier for its own lines. A `TextEditor` centres or right-aligns each row of
the paragraph within its width (the last cell kept for the caret), or each line narrower than the editor where it
scrolls sideways; the caret, clicks, drags, an Option-drag's block and the Up and Down keys go by the cells as drawn.

**`AttributedTextSelection` and `AttributedString`'s selection members arrive, ahead of the attributed `TextEditor`.**
SwiftUI's selection in attributed text, with its four initializers, `indices(in:)`, `affinity(in:)`,
`typingAttributes(in:)` and `attributes(in:)`, and the `AttributedString` members that keep a selection in step with
the text: `transform(updating:body:)`, `replaceSelection(_:withCharacters:)`, `replaceSelection(_:with:)`,
`transformAttributes(in:body:)` and, on macOS 26 and later as in SwiftUI, `subscript(_:)` with a selection. Typing
takes the attributes macOS's text system gives (the character before the caret's, a paragraph's first character's at
its start, a selection's first character's over it). On macOS 26, Linux and Windows the selection is tracked through
a change by Foundation itself. macOS 15's Foundation cannot track, so there the change is found by comparing the text
before and after: exact for one contiguous change, approximate for several in one `transform`, at about
3 ms for a 3 MB text.

**A debug build warns when a `List`'s selection can name none of its rows.** `List(games, selection: $selection)` with a
`GameID?` selection over rows whose `id` is a `String` selects nothing, as in SwiftUI, and said nothing, as SwiftUI says
nothing. A debug build now says so once, for the rows of a `ForEach`, of an outline (`List(_:children:selection:)`) and
of a section's `ForEach` (a `ForEach` of `Section`s), naming both types, through TUI's runtime warnings (on stderr when
the app gives the terminal back, or in `TUI_DIAGNOSTICS_FILE`). Nothing else changes.

**A test can play a terminal that can do what it says, from the start.** `TestApp.terminalCapabilities` is settable,
and `TerminalCapabilities(supported:unsupported:)` is public, so a test can present a terminal that reports key
releases (the kitty keyboard protocol) before the first frame, as a running app learns its terminal before its first
frame: `.onAppear` reads it. A keyboard feature set this way is also one the terminal is taken to report.

**`TestApp.reportFocus(_:)` reports the terminal's window losing or gaining the focus.** A test could not reach
`\.scenePhase`'s `.inactive`: it read `.active` throughout, so a game that pauses when its window goes to the back
could not be tested. `app.reportFocus(false)` moves `\.scenePhase` to `.inactive` and `\.appearsActive` to `false`,
and `app.reportFocus(true)` back, as a running app moves them on the terminal's focus reports; the pointer leaves with
the focus, as it does there.

**A `Canvas` beside a `TimelineView` is not drawn again on every frame of the timeline.** A game's board drawn
beside the `TimelineView(.animation)` that runs its loop ran its renderer sixty times a second though nothing it read
had changed: the timeline's entry drops what the cache keeps for the views around it, and nothing kept the canvas, so
a board of 162 cells cost about 7 ms of every 16.7 ms frame. SwiftUI re-evaluates only the timeline's content on a
tick. A `Canvas` is now memoized as a view of the app's own is, by its fields and its environment, so it is drawn
again when its parent's `body` runs for a change it depends on, when its size or environment changes, or when
something its renderer read is written, and not for a frame something beside it asked for. A renderer that reads
what nothing tracks (a plain class, a global) keeps what it drew until one of those happens, as a `body` does.

**A `Form`'s rows a `ForEach` over comparable data makes are drawn only when they change.** A form read its content
into rows afresh every frame and drew each one through views nothing could compare, so every toggle of a form ran its
body and was measured a dozen times a frame, whatever the frame changed: a slider step in a form of 50 toggles ran
2,400 bodies. Such a row is now kept by its element, as a `ForEach` row is in a stack, and by what the form read of
its content, so a frame that changes one row, or nothing in the form, draws that row and serves the rest (the same
step: 264 bodies). A row the loop's closure builds from observed data outside its element is drawn again when that data
changes, as before. A form cleared on every frame — under a view that reads a clock — draws its rows as before, without
keeping them.

**A page served whole from a memo no longer pays, every frame, for what is cached below it.** The render cache's
end-of-frame prune asked of every entry kept under the served memo whether it was still in the tree; it now skips that
walk when the frame stored nothing and saw the same views as the last one.

**A `TextField`, `SecureField` or `TextEditor` takes text dropped on it, as SwiftUI's do.** A `String` dragged from a
`.draggable` view goes in where it is let go, as a copy, selected, and as one step to undo, inserted as a paste is,
so a content type and the binding treat it as pasted text. As measured of SwiftUI on macOS 15.8.3, a field takes a
drop only while it holds the focus, and an editor focused or not, leaving the focus where it was. A drag carried from
the keyboard (Ctrl-R) can stop at any of them, and Return drops it at the caret.

**A `.dropDestination` no longer keeps an app's objects alive after its loop ends.** The drop target it registers,
which the drag session holds until the next frame's, held the session and the mouse dispatcher back, and with them
the focus manager and every control's mouse handler.

**A `TextField` or `SecureField` on one line keeps a pasted line break.** Pasting "ab", a newline and "cd" bound
`"abcd"`, joining the words on either side; it now binds `"ab\ncd"`, as SwiftUI's field does (measured on macOS
15.8.3). Each break is bound as one `"\n"`, whatever convention the clipboard used, as a vertical field already bound
it, and U+2028 and U+2029 as themselves. The field draws a line break of any kind as `\u{FFFD}` in one cell, so the
text after it stays in view; U+2028 and U+2029 were handed to the terminal raw, to draw as it pleased. An app that
wants one line strips the breaks itself, as it would in SwiftUI.

**`@SceneStorage` keeps its values in a store of its own, which no `@AppStorage` key can name.** The window opened at
launch kept `@SceneStorage("tab")` under `scene.tab` in the app's own store, so `@AppStorage("scene.tab")` was the same
value and writing either changed the other. Scene state now lives beside the app's store, under its declared keys: in
`settings.scenes.json` next to `settings.json` (`TUI_CONFIG_DIR` moves both), in a `UserDefaults` suite named
`<app>.scene-state` on Apple platforms (`<suite>.scene-state` for a store of a suite), and in memory with a `TestApp`'s
own. **A `StorageBackend` of your own** has a new requirement, `sceneStateStore`: hand back another store of your kind,
made once, which answers itself. **Scene state saved by earlier versions is not read back**, since TUI keeps no
compatibility shims before 1.0: windows open once as they would on a first launch, and the old `scene.` keys stay in
the app's store, unread.

**A menu open while the terminal shrinks keeps its highlighted row in sight.** A pop-up menu, a submenu, a context
menu, a `Picker`'s drop-down and a text field's suggestions kept their rows scrolled where they were when their
window of rows changed size, so the highlighted row could end up out of sight and Return chose a row nobody could
see: 30×14 to 12×4 with Item 9 highlighted showed Items 0 to 2. The window now scrolls to the highlighted row, as
little as it must, whenever it changes size or its rows change in number. In a terminal too short for four rows the
window is no longer taller than the space it is drawn in, which cut its last rows off.

**Tab to a `.draggable` or a `.dropDestination` in a scroll view scrolls it into sight.** The focus stop either
modifier gives a view with none of its own was not revealed, as a `.focusable()` view's is: the focus could go below
the fold and stay there unseen, and Copy or Paste there acted on a view the user could not see.

**An edit in a `TextEditor` that joins the halves of a character leaves one character.** Backspace or Delete joining
a line that starts with a combining mark to the line before it, or taking out a character from between two regional
indicators, left the editor counting the two halves apart while its text held one character: the caret sat between
them, and the next key typed went there, so an accent moved onto the letter typed after it and a letter split a
flag. Each line an edit changes is now laid out as its text's characters.

**A click below the text of a `TextEditor` that scrolls sideways lands at the column clicked.** Under
`.textEditorWrapsLines(false)`, a click in the empty rows below the last line put the caret at the start of that
line wherever the click was. It now goes to the column clicked on the last line, as it does in an editor that wraps.

**`ScrollView { OutlineGroup(…) }` draws its tree.** An outline with nothing to lay out its rows — a scroll view's
whole content, the shape `OutlineGroup`'s own documentation shows, or a view's entire `body` — drew a blank screen,
since it had no drawing of its own; inside a `VStack` it drew fine. It now stacks its rows as a `VStack` does, and in
scroll content past 256 open rows draws them as a `LazyVStack` does, building only the rows on screen: an outline has
no lazy counterpart in SwiftUI, so it windows its rows as `GroupBox` and `DisclosureGroup` do.

**A `.scrollPosition(id:)` binding that starts `nil` stays `nil` as the view appears.** The first frame of a
`ScrollView`, `List` or `Table` wrote the id of its top row into the binding, where SwiftUI writes nothing: an app
that read `nil` as "not scrolled yet" never saw it, and an `onChange` of the binding fired as the view appeared. The
binding now stays `nil` until the user scrolls, and then reads the row at the top, as SwiftUI's does.

**Opening or closing a branch of a big `Table(_:children:)` costs that branch's rows.** A change to the open branches
made the table's kept outline again from its roots, listing every open row and each one's id: with 200,000 rows open,
Right and Left took about 240 ms where Down took 8. The table now puts in or takes out only the rows beneath the
branches that opened or closed, and keeps the rest and its index of them by id, so a toggle, an ⌥Right or ⌥Left on a
branch, and an app's write to its `expansion:` set cost the rows they show or hide, and one copy of the open rows.

**Under `.selectionFollowsCursor()` the first key from an empty selection does what macOS's does.** With nothing
selected the cursor started on the first row, drawn there, so the first Down selected the second row and the first
row's own letter skipped it. Now, with nothing selected and nothing having placed the cursor, no row is drawn as the
cursor's and the focus arriving scrolls nothing; Down selects the first row, Up the last, a typed letter the first
row it names, and the keys that act on the cursor's row (Space, Return, Delete, a tree's Left and Right, the row
menu, the swipe and reorder keys) act on none, where they acted on the first row unseen. A selection the app empties takes the cursor with it, so the next arrow starts again from nothing;
one Space empties keeps it, drawn, as does a row the pointer parked it on while the focus follows the pointer. Home,
End and the page keys still select (on macOS they only scroll; deviation V8). Every `List`, `Table`, tree table,
`OutlineGroup` and sidebar tab view keys through the one handler; pickers are unchanged.

**A list or table starts with its keyboard cursor on the selection it starts with.** A selection the app had at
the first frame left the cursor on the first row, so with the sixth row selected the first Down went to the second
row (and under `.selectionFollowsCursor()` selected it), where macOS goes on to the seventh. The cursor now starts on
the selected row, or a multiple selection's first in the rows' order, with the modifier and without it; a list
whose `.defaultScrollAnchor(.bottom)` opens it on its newest rows keeps the cursor there.

**A hugging `List` keeps its width through a change it did not read.** When a view of an app's own was kept and a
property read anywhere beneath it changed, everything kept below it that could not be re-checked was dropped with it,
though each of those has its own watch on what it read. A sidebar `List` hugging its rows beside a clock that ticks
every frame lost its width that way each time the page was tried for keeping again, about every 64 frames, and read
all of its rows twice running to find it: 40% of the frame for 2,000 projects. Now such a change drops the view's
own result and those that contain it, and leaves the rest to their own watches.

**A `Table` measured more than once in a frame measures its border and header once.** A table sizes its chrome by
measuring it around a stand-in for its rows, at the size the rows come to, so a second measure at another size
asks the same thing; the frame's measure memo answered it only by luck, since the header line it was keyed by was
built afresh each time. It is now keyed by the header's size: a title over a 10,000-row table fixed vertically does
24 fewer measures a frame (78 to 54) and takes about 10% less time.

**`sheet(item:)`, `fullScreenCover(item:)` and `popover(item:)` keep each item's state while they are up.** Switched
from one item to another and back, the presented content is as it was left for that item — its `@State`, scroll
positions, selections and where the focus was — while each other item's content has state of its own; its `onAppear`
and `task` run again on its return, as a tab's do. Switching runs no `onDismiss`, and dismissing (the item `nil`)
drops every item's state, so presented again an item starts fresh. Up to 16 items left behind keep theirs; one shown
longer ago starts fresh. Before, every switch started the content over. SwiftUI's `sheet(item:)` on macOS (the form
measured; macOS has no full-screen cover) keeps one state for every item instead, handing the content the new item;
an app that wants that holds the state in the presenting view, or presents on a flag and reads the item in the content.

**`List(_:children:)` and `OutlineGroup` can take the app's expansion too: `expansion: $openIDs`.** Every form of
`List(_:children:)` (selection none, single, set; a tree of values or a binding to one; with and without `id:`) and
every view form of `OutlineGroup` has `Table(_:children:)`'s defaulted argument after `children:`. Handed one, the list
opens exactly the ids in the set, in a list of the outline alone, in a `Section`, or in a bare outline, and the user's
Right, Left, ⌥Right, ⌥Left and clicks on a triangle write it. The list still keeps its open rows between frames and
builds only the rows it draws. Without the argument a list behaves as before, and every SwiftUI call compiles
unchanged.

**`Table(_:children:)` can take the app's expansion: `expansion: $openIDs`.** Every hierarchical table initializer
has a new, defaulted argument after `children:`, a binding to the set of open branches' ids. Handed one, the table
opens exactly the ids in the set, and the user's Right, Left, ⌥Right, ⌥Left and clicks on a triangle write it, so an
app can start with its root open, or open a Find match's ancestors from code, then select the match and scroll to it.
The table still keeps its outline between frames and builds only the rows it draws, which a tree written as row
content (`DisclosureTableRow`) does not. SwiftUI's `Table(_:children:)` takes no expansion; without the argument TUI's
behaves as before, and every SwiftUI call compiles unchanged.

**`.scrollPosition(id:)` keeps the id the app wrote.** Writing the id scrolled to its row by the least move, which
with no anchor can leave the row at the bottom of the view, and then wrote the row at the top straight back into the
binding: the app's id was lost, and writing it again did nothing, the row being in view already. The binding now
keeps the id the app wrote until the user scrolls, as SwiftUI's does, and reads the row at the top from then on.

**A `List` of `Section`s starts its cursor on the first item, not on the first header.** The cursor started on row 0,
the first section's header, where Space and Return did nothing until Down moved it. It now starts on the first row
the selection can name, as SwiftUI's keyboard never stands on a header.

**A `DatePicker` edit keeps the seconds.** Stepping or typing an hour, minute, day, month or year rebuilt the date
to the minute and dropped its seconds and their fraction; an edit now changes only the field edited, as SwiftUI's
picker does.

**A control's own `.disabled(_:)` reaches its label and its style.** `Button(…).disabled(true)`, and the same on a
`Toggle`, `Picker`, `DatePicker`, `Stepper` or `Slider`, is the control's own method, which returns the control rather
than a view under `View.disabled(_:)`, and it left `\.isEnabled` true: a label or a custom style's body reading
`@Environment(\.isEnabled)` drew an enabled control, a control in the label stayed live, and a disabled button under a
`PrimitiveButtonStyle` whose body is `Button(configuration)` could still be pressed and clicked. Each now draws its
label and its style's body with `\.isEnabled` false, as the view modifier does.

**A hierarchical `Table` whose tree is row content lists its open rows in about half the time.** Flattening a tree
written as `DisclosureTableRow` and `ForEach` row content runs over the app's row type in code that cannot be
specialised for it, and it looked up type metadata, made nodes, and pushed and popped them one row at a time. A
branch whose rows are all plain leaves is now listed whole, a loop of rows walks an array's storage directly, and the
outline's bookkeeping no longer depends on the row type; a `Table(_:children:)` gains about a tenth. A `ForEach` over
`Identifiable` elements or a range, of views, rows or tabs, no longer makes a key path to the elements' ids each time
it is created: it never read it.

**A table column of strings sorts `item2` before `item10` on Windows and Linux, as on a Mac.** Given no comparator,
`TableColumn(_:value:)` and `TableColumn(_:value:content:)` over a `String` property sort as Finder lists names
everywhere, where off Apple platforms they sorted by character codes (`Zebra` before `apple`, `item10` before
`item2`), since Foundation there has no `.localizedStandard`. SwiftUI's initializers are unchanged, and a column given
a comparator sorts with that one. File panels sort their names this way on Linux too, as they already did on Windows.

**On Windows, an animated WebP plays, and in the classic console an `Image` takes its natural size.** Windows's
WebP codec composites the frames, so a WebP plays there as a GIF does, at the file's own timing. The classic
console's cell is measured from its window, at its display's scale, so an image that isn't `.resizable()` is as big
there as SwiftUI would draw it, where before it fitted the space it was offered; only where you're at the machine
the app runs on. Windows Terminal doesn't say how big its cell is, so there it still fits. An APNG still shows its
first image.

**Windows is supported.** An app builds with Swift 6.4 or later from swift.org, on arm64 and x86_64, and runs in
Windows Terminal and in the classic Windows console, with nothing of its own to port. Building needs Developer Mode,
for the symbolic links in a dependency's checkout, and a shipped program needs the Swift runtime's DLLs beside it.
What differs from macOS and Linux, such as the keys Windows Terminal keeps for itself, Control-Break for a hung app,
no suspending and no desktop notifications, is in the new Running on Windows article. CI's Windows jobs for the
console layer and the tests stay advisory until they have passed there.

**On Windows, TUI reads the user's language, region and accessibility settings from Windows.** Foundation there
answers world English (`en-001`) whatever was chosen, so every app spoke English and wrote dates day first; TUI's own
words and an app's dates and numbers now follow Settings → Time & language, as `LANG` does elsewhere. Reduce motion,
reduce transparency and increased contrast follow Windows's Animation effects, Transparency effects and contrast
themes. A file panel's Desktop, Documents and Downloads are where Windows keeps them, OneDrive included, and
Applications is Program Files; it refuses a name Windows would read as something else, such as `notes:old`, which
wrote a hidden stream of `notes`, and lists names as Explorer orders them, each file's Kind in Windows's words. The classic
console, which answers no colour query, has its colours read from the console itself.

**On Windows, an `Image` decodes with Windows's own codecs, and a file panel follows shortcuts.** TIFF, WebP,
HEIC and AVIF, JPEG XL and XR, icons, DDS and camera raw files draw, turned upright by their EXIF orientation, where
only PNG, JPEG, GIF and BMP did; a file panel previews them too. A shortcut (`.lnk`) to a folder opens it, and one to
a file is chosen as that file, as a symbolic link is. In the classic console a picture keeps its shape in a font
narrower than Consolas. Elsewhere off Apple platforms, `Image(_:bundle:)` no longer looks for a `.tiff`, which it
could not draw.

**On Windows, a double-click and the text cursor's blink follow Windows's settings.** Two clicks count as one double-click
as far apart as the Mouse control panel allows (500 ms by default, where TUI's own is 400 ms), and the text cursor
blinks at the Keyboard control panel's rate, or holds still where that is None, whatever a view's `.textCursor(_:)`
asked for. Read only where you're at the machine the app runs on, as TUI's other host settings are.

**In a `TextEditor`, Shift-Option-B and Shift-Option-F select a word at a time,** as they do in a `TextField` and as
Shift-Option-← and → already did. They only moved the caret, losing the selection. They are the word keys where a
terminal keeps Shift-Option-arrows for itself, as Windows Terminal binds them to resizing a pane.

**`keyboardShortcutFallback(_:)` gives a button or a toggle a second key.** Both keys are bound, and a menu row, the
button's label and F1's list of shortcuts name the fallback only where the terminal cannot send the
`keyboardShortcut` as itself, such as `⌃⇧P` in a legacy encoding, which sends `⌃P`, or in Windows Terminal, which
keeps it for its command palette. An alert keeps a button's fallback, and `Scene.keyboardShortcutFallback(_:)` gives
a scene's key one, which Settings… and a `Window`'s item in the Window menu name the same way. TUI-specific: SwiftUI
gives a control one shortcut.

**A menu, F1's list of shortcuts and the file panel's status bar name only keys that work in the terminal.** A chord
the terminal cannot send as itself, such as ⌃⇧S where a legacy encoding sends ⌃S, or one the terminal keeps for a
binding of its own, is no longer shown beside its command, where pressing it would do something else or nothing. It
stays bound. Where the command has another key that does arrive, that one is shown, as undo's and redo's hints
already were. `RowShortcuts.hint(for:on:commandKey:)` chooses a list row's hint the same way.

**In Windows Terminal, undo and redo name ⌃Z and ⌃⇧Z.** Windows Terminal keeps ⌃- for its font size and ⌥⇧- for
splitting a pane, so those two of undo's and redo's keys never reach the app there.

**In Windows Terminal, the file panel's status bar no longer names ⌃⇧P for the preview.** Windows Terminal keeps
⌃⇧P (its command palette), and also ⌃⇧N, ⌃⇧D, ⌃⇧A and ⌃⇧., so the panel's New Folder, Desktop, Applications and
hidden-files chords never reach the app there either. `+`, `/` and `>` still do.

**A typed `=` opens and closes the file panel's preview.** It is the preview's key in every terminal, where ⌃⇧P
arrives only under the kitty keyboard protocol and not at all in Windows Terminal, and the status bar names it
wherever ⌃⇧P does not arrive. A text field, such as a save panel's name field, still types it.

**On Windows, `handOffTerminal(running:arguments:)` runs the program.** It threw `.unsupported` there. It now
starts the program in the app's console and waits for it, and reports how it ended as `.exit` with its exit code:
Windows has no signals, so a program ended by ⌃C exits with `0xC000013A`. A name is looked up as Windows looks one
up, with `.exe` added. There is no shell to split `%EDITOR%`: run `cmd.exe /c` for a command line.

**On Windows, ⌃C or Ctrl-Break in a program the app has handed the console to no longer ends the app.** The console
sends both to every program sharing it. ⌃C shut the app down when the program returned, and Ctrl-Break ended it at
once. While the console is handed over, the app now ignores both, as it ignores `SIGINT` and `SIGQUIT` on macOS and
Linux.

**On Windows, a paste of over a megabyte arrives whole.** TUI dropped everything past the first megabyte it held for
the app. It now leaves the rest with the console until the app has read what it holds.

**On Windows, a logoff or a shutdown quits the app in order.** The console never tells a program that has loaded
`user32.dll` of either, and a TUI app has, so the system ended it without its teardown. A hidden window now hears of
the session's end and shuts the app down, as `SIGTERM` does on macOS and Linux.

**On Windows, Ctrl-Break leaves nothing of a frame on the shell's screen.** The console runs Ctrl-Break's quit on a
thread of its own, which could write its teardown while a frame was still being written, so the rest of the frame
landed after it. The quit now waits for the frame, for up to a quarter of a second.

**On Windows, a thread that drew a frame gives back its stack when it ends.** Each thread that drew a frame kept an
8 MiB stack reserved for it after the thread ended.

**On Windows, an animation's frames come when they are due.** `Task.sleep` there wakes on the clock's 15.6 ms tick,
so a frame came as much as a tick late: one due 16.7 ms after the last drew 31.2 ms after it. The run loop now waits for
its next frame on a high-resolution timer, which wakes within about a millisecond of when it is due.

**On Windows, a file panel can show a drive's root.** Going up from `C:\Users`, typing `D:\` or `D:`, or clicking the
drive in the path bar opened a folder named `C:` inside the working folder, which could not be listed. The path bar now
starts at the drive, written `C:`. A network share (`\\server\share`) is still out of reach: Foundation loses the first
backslash of its path.

**On Windows, a file panel lists system files and old profile folders as what they are.** A file Windows holds open,
such as `pagefile.sys`, and a protected folder link such as `Application Data` in a profile could not be read. Each was
listed as a visible file with no size and no date, which could not be opened. Their hidden attributes, sizes and dates
are now read from the folder itself, which also lists a folder 3 to 8 times faster.

**On Windows, a link with no scheme no longer starts a program.** Windows takes a bare name, such as `calc`, for a
program to run. Opening a URL now hands Windows only one that names a scheme, such as `https:` or `mailto:`.

**On Windows, an `AttributedString` of thousands of characters draws without a pause.** Its text was copied once for
each character, so 80,000 characters took 2 seconds to make into runs. It is now copied once.

**In the classic Windows console, a stepper's and a slider's arrows no longer draw as boxes.** Consolas, its
default font, has no `◀` or `▶`, and the console draws a character its font lacks as a box when it stands alone in a
colour of its own, as those arrows do. Where the console's font lacks them, TUI now sends `◄` and `►` in their
place, which it has, in the same cells, and `○` for `◯`, wherever TUI or the app draws them. In Cascadia Mono, which
has them, nothing changes, and changing the font while the app runs redraws it.

**In the classic Windows console, shapes no longer draw boxes in its default font.** Consolas has none of the
quarter blocks TUI cuts a shape's corners with, so each corner showed as a box. TUI now asks the console which font
it is using, and where that font has none of them, it cuts a shape's and a solid button's corners in whole cells, as
on Apple Terminal, and draws a canvas at `CanvasGrain.automatic` in half blocks. Corners are coarser for it: a
`cornerRadius: 1` comes out square. In Cascadia Mono, or another font that has them, nothing changes, and changing
the font while the app runs redraws it. A canvas asked for in `.quadrants`, or a `.blockWedge` spinner, still draws
quarter blocks.

**On Windows Terminal, Settings… shows F2, not ⌃,.** Windows Terminal 1.25 speaks the kitty keyboard protocol, so
TUI offered ⌃, there, but the terminal keeps ⌃, for its own settings and the app never hears it. The menu bar's
Settings… and F1's list now name F2 there, as they do in the classic console. ⌃, is still bound, for someone who has
rebound the terminal's settings.

**A click on the status bar's `⌃Q quit` quits.** Since quit moved to ⌃Q the item drew as a hint but was no click
target; it is one again, and a click quits as the key does, a prevented quit included.

**A copy too large for Windows Terminal or the Windows console is no longer lost.** Both drop an OSC 52 copy of
more than 24,567 bytes of text and say nothing, so TUI used to report such a copy as made. It now goes to this
machine's clipboard where the user is at it, and otherwise is not sent, the status bar saying "Not copied: too large
for the terminal's clipboard" (`statusbar.notCopiedTooLarge`, in every language TUI ships).

**On Windows a deep page draws whole.** A Windows program's threads get 1 MiB of stack unless it was linked asking
for more, and a deep page drawn in a debug build needs more than that: TUI drew its deepest views empty rather than
crash, so parts of a page went missing. Each frame is now drawn on an 8 MiB stack TUI provides, a fiber on the same
thread, so nothing changes for an app's code and there is nothing for it to set.

**Windows Terminal and the classic Windows console are known hosts.** Windows Terminal is named by `WT_SESSION` or by its Device Attributes, and gets OSC 8 hyperlinks, every underline style, OSC 52 copying, OSC 9;4 progress, and CUF repairs for what it advances short of TUI's widths (bare pictographs, a lone regional indicator, SF Symbols). The console (conhost) is named by its Device Attributes. It gives every code point a cell, so ZWJ sequences go out as their parts and skin tones as base and swatch. A flag goes out as its two letters, a variation selector after a wide glyph is dropped, an accent is composed into its letter, and bare pictographs get a CUF. Combining marks that compose with nothing still take a cell each there. Both are measured in the Terminal compatibility survey.

**A `LazyVStack` in a `ScrollView` that scrolls both ways, over rows the app builds in its body, compares them once a
frame.** The width of its widest row, kept so the horizontal scroll reaches every row's end, was matched to the rows
by comparing the rows it was taken over with the rows the stack was handed, element by element whenever they came in
a new array, which a body that sorts or filters makes every frame — on each of the several asks a frame makes. The
stack now keeps a version of its rows, as a `Table`'s `.fit` columns do: the same while they are equal, and a new one
for any change at all, so a changed collection is still measured again.

**A long `.columns` `Form` in scroll content whose rows the app builds in its body compares them once a frame.** The
widths it keeps for its label column and rows were looked up by comparing the rows it was first handed with the rows
it was handed now, element by element whenever they came in a new array, which a body that sorts or filters makes
every frame — and the rows it kept were never replaced, so every time the form was laid out compared all of them. The
form now keeps a version of its rows, as a `Table`'s `.fit` columns do: the same while they are equal, and a new one
for any change at all, so a changed collection is still read again.

**A hierarchical `Table` lists its open rows with less bookkeeping.** As it flattened its tree, a table noted where
each open row sat in three tables keyed by the row's id; it keeps them in order now, and looks a row up by id only
when something asks. Listing the rows of an open tree is about a sixth faster, for rows written as row content
(`DisclosureTableRow`) and for an open `Table(_:children:)`, and holds less memory.

**A `Table` whose tree is row content flattens it once a frame.** A table whose rows are a tree written as row
content (`DisclosureTableRow`, a `ForEach` of rows beneath one) built the content of every open row each time a frame
laid it out: once for each measure a stack around it made, and again to draw it. In a page's stack, as an editor's
table sits under its toolbar, that was two or three times a frame. The rows are built once a frame now and handed to
every measure and the draw; rows or open branches that change between frames are built again.

**An outline in a `List`'s `Section` builds only the rows it draws.** `List { Section { OutlineGroup(…) } }` made a
row for every open node of its tree on every frame, as `List(_:children:)` did before it was windowed. A list whose
content is one section holding an outline now windows its rows the same way, with the section's header before them
and its footer after: with 5,000 rows open, a frame makes about a screenful of rows, and the same at 50,000. A
section among other rows, or several sections, still extracts its rows at once.

**Left, Right and their Option forms open and close an outline inside a `List`'s `Section`.** A list asked the view
its rows came from to open a row, and for a section that was the `Section`, which opens nothing: in
`List { Section { OutlineGroup(…) } }` the keys did nothing to the tree, and Return on a branch did not disclose it.
Each section now hands its outline to the list, so the keys work as in `List(_:children:)`, in every section of a list
of several.

**An outline in a `List` builds only the rows it draws.** `List(_:children:)` made a row for every open node of its
tree on every frame, so a tree of thousands of open rows cost thousands of rows a frame however few were on screen.
Its rows are now windowed as a `ForEach`'s are, and the open nodes are kept from frame to frame while the tree and
its open branches are the same: with 5,000 rows open, a frame makes 22 rows where it made 5,001, and the same at
50,000. Keys, selection, type select and `scrollTo` reach every row as before.

**A `List` that hugs its rows — a split view's sidebar, `.fixedSize(horizontal: true)` — compares rows the app builds
in its body once a frame, as a `Table`'s `.fit` columns now do.** The kept width of its widest row was looked up by
comparing the rows it was taken over with the rows the list was handed, element by element whenever they came in a new
array, on each of the measure's and the render's asks. The list now keeps a version of its rows, the same while they
are equal and a new one for any change at all, so a changed collection is still measured again.

**A `Table` with `.fit` columns whose rows the app builds in its body compares them once a frame, not once for every
time a column's width is asked.** The kept width of a `.fit` column was looked up by comparing the rows it was taken
over with the rows the table was handed, element by element whenever they came in a new array, which a body that sorts
or filters makes every frame; each `.fit` column is asked by the measure and again by the render, so 4,000 rows were
compared twice a frame for each such column, about 7% of a file browser's frame. The table now keeps a version of its
rows: compared once with the last rows it was handed, the same while they are equal, and a new one for any change at
all — an edit, an insertion, a removal, a reorder — so a changed collection is still measured again.

**A row appended to a `Table` with `.fit` columns costs that row, and a hidden tab's table costs next to nothing to
switch back to.** A `.fit` column's width was kept in the render cache, which the write that brings a row sweeps, and
which a table not drawn while its tab was hidden lost at the end of every frame: each appended row, and each switch to
the tab, read every cell of every `.fit` column again — 2,000 rows of five columns, 10,000 cells, for one row. The
width is now kept with the table's state as well: a collection that only grew reads its new rows; one unchanged reads,
after a write, the row that decided the width and the rows on screen; and one that lost or changed rows is read again,
so removing the widest row still narrows the column. A table its container gives another width reads no row either,
unless its one-line cells reach the width they were laid out at. A change to the terminal's size, the theme or
anything else that clears every cached view still reads every row.

**A `TextEditor` lays its text out once in the frame it first appears, not once for every measure.** Before its
first render had made the handler that keeps the layout, each measure of a new editor split its whole text into lines
afresh, and the render once more: six times over for an editor beside a tree and under a heading, 658 ms of a 786 ms
file open over 3.2 MB of JSON in bonsai. The first measure's layout is now kept for the frame's other measures and
handed to the handler the render makes: an editor of the same 3.2 MB in a pane of that shape now opens in about 315
ms of CPU, against 1,050 ms (release build).

**A wrapping `TextEditor` holds a byte a character for each width it keeps its text wrapped at, where it held eight.**
Each character's width in cells was an `Int`; it is now a byte, and the rare character 255 cells wide or wider (a tab to
a far stop) is kept apart. Over 3.2 MB of text, wrapped at the widths a frame asks for, that is about 45 MB less.

**A key in a large `TextEditor` costs the line it changes, not the document.** Each edit joined every line of the text
into a new string, the editor wrapped the whole document again for the next frame, and an editor with a selection
binding walked the text's characters to the caret on every key and every frame: about 230 ms a key in a release build
over 3.2 MB of JSON. The edit is now spliced into the text's bytes, only the lines it touched are wrapped again, and the
caret is found from where each line starts: about 2.6 ms a key over the same text, and 90 MB less held.

**A `TextEditor`'s typing can be undone after the editor leaves the screen.** Its steps stayed in the app's undo
manager only while it was drawn: a pane hidden in a split view took them with it, though its binding, and the text,
lived on. They now stay, and undo and redo restore the text through the binding, as SwiftUI's editor's steps stay in
the window's undo manager after it leaves the window. They leave when the app replaces the text and the next undo or
redo would find it gone, as an editor's on the screen do. A `TextField`'s still leave with it.

**A document a `DocumentGroup` opens after launch starts with the focus where a new window's content does.** Opened
through `openDocument(at:)` or Open…, its content replaced the last document's, and the focus walked from the last
document's focused control to the first control of the new content: its `.searchable`'s field, so the keys the table
answers typed into Find. It now starts on the content's `.defaultFocus`, else its first control, never a search field
while there is another, as each document's window opens on macOS.

**`TUI_ARROW_FOCUS`, `TUI_TEXT_CURSOR_FOLLOWS_FOCUS` and `TUI_GRAPHICS_PLAYBACK` are supported options, no longer
experiments.** Arrows that go to the nearest control on screen, the terminal's text cursor on the focused control, and
animated pictures the terminal plays by itself keep their defaults and do what they did, but they now fall under the
API stability promise, as the rest of the end-user variables do, rather than being free to change or go in any
release. The held-press widening of a text selection (a drag well past a bordered container's interior widens to the
pane) is accepted as it is.

### Scroll views and lists build only what shows

**A view in a scroll view is its content's height, and only the rows on screen are built, wherever they stand.** A
`List`, `Table`, `TextEditor`, grouped `Form`, a `ScrollView` nested in another, or a split view in a vertical
`ScrollView` with no frame is now as tall as its content, and the outer scroll view scrolls it, building only the rows
in view: a 10,000-row table or list under a title builds a screenful a frame where it built thousands, as a
`LazyVStack`, a long `GroupBox` or a `FlowLayout` already did anywhere in the content (below). What changes for an
app:

- A `Table` in a scroll view was capped at the scroll view's height and scrolled its own rows; it is now its rows'
  height, its header and horizontal scroll bar pinned to the top and bottom of the scroll view while its rows are under
  them, and its arrow keys, Page Up and Page Down, End and type select scroll the page; Page Down on its last row, and
  Page Up on its first, page on to what follows or precedes it, and Home and End bring its first or last row back from
  wherever the page has gone. A `List` was 4,096 lines tall,
  most of them blank under its rows; it is its rows' height, its section headers pinned. Focused at launch, neither
  scrolls the title above it out of sight any more.
- A `Spacer`, `Color`, shape, `GeometryReader` or `.frame(maxHeight: .infinity)` in a vertical scroll view's content
  takes its least height there, as in SwiftUI, rather than stretching the content to the scroll view's height, so short
  content no longer spreads down the screen. Use `.containerRelativeFrame(.vertical)` for a view that should be as
  tall as the scroll view.
- A vertical `ScrollView` inside another draws no scroll bar of its own and scrolls nothing: the outer one scrolls its
  content, and a `ScrollViewReader` in it scrolls the outer one. A `VSplitView` lays each pane out at its own height
  rather than cutting the first.
- `.fixedSize(horizontal: false, vertical: true)` makes a `List`, `TextEditor`, `ScrollView` or split view its
  content's height too, where it kept the height it was offered.
- `ScrollView(.horizontal)` gives its content its own height, so a table, list or text editor in it is that tall and
  scrolls its own rows, however many it has, where a long one was 4,096 lines tall and a short one its rows' height.
  Taller content of other kinds still scrolls down.
- A frame still gives any of these a height, as in SwiftUI, and the view then scrolls its own rows inside it.
- A `LazyVStack` of a header and a long `ForEach` builds only the rows on screen from its first frame, where that frame
  built every row, more than once, and so does one that pins its sections' headers or footers (`pinnedViews:`).
- A `LazyVStack` of a few `Section`s with long loops, `LazyVStack { Section { ForEach(0..<10_000) { … } } }`, builds
  only the rows on screen too, pinning its sections' headers or footers or not, where its first frame built every row
  of every section, more than once. A pinning stack whose only content is a section now pins that section's header.
  So does a `LazyVStack` of a loop of a few hundred sections or fewer, `ForEach(groups) { Section { ForEach(items) {
  … } } }`, whose first frame built every row of every section however many there were: it now builds a sample of
  the sections and the rows on screen.
- Page Up from the end of a `LazyVStack` of long lazy stacks with spacing between their rows, two `VStack { header;
  LazyVStack(spacing: 1) { ForEach … } }` or two long `Section`s, moves up a page, where it went a hundred or more rows
  further, and Home then goes back to the top.

**A `ScrollViewReader` inside a scroll view's content scrolls that scroll view.** `ScrollView { ScrollViewReader {
proxy in … } }`, a shape SwiftUI's own examples take, did nothing on `proxy.scrollTo`: the proxy reached only the scroll
views inside the reader. It now also reaches the nearest scroll view around the reader that scrolls, as in SwiftUI.

**Escape in a search field ends the search.** It empties the field and gives the keyboard back to the content, past
the scopes, with text or without, as Escape (the cancel operation) does in a macOS search field; it did nothing. An
open suggestions menu still closes first. `dismissSearch` likewise no longer leaves the focus in the scope bar.

**A `.searchable`'s field no longer takes the focus from the content as the app starts.** The content's first control
does, as on macOS, where a window opens with its `List` or `Table` focused and its search field in the toolbar
untouched. Before, every key the content answered — the arrows, Return, an app's `onKeyPress` chords — typed into the
field until Tab took the focus out. ⌃F (Find) puts the keys in the field, and `.searchFocused(_:)`,
`.defaultFocus(_:_:)` and `isPresented:` still can. Where the content has nothing to focus, the field still takes the
focus, as there is no pointer to click into it with.

**`TestApp.press` sends a lowercase letter held with Shift as its capital, as a terminal does.**
`press(.character("g"), modifiers: [.control, .shift])` was a ⌃G with a Shift flag no terminal sends, and shortcuts
read Shift from a letter's case, so it fired the `("g")` shortcut rather than the `("g", modifiers: [.command,
.shift])` one. It is now ⇧⌃G.

**A `TestApp` draws a change made outside a key press before a test reads the screen.** An undo made through
`app.undoManager.undo()`, or a write to an `@Observable` model a view read, asked for a frame that no one drew until
the next key, click or `advance(by:)`, so the test read the screen as it was before the change. `screen`, `focusedID`
and `windowTitle` now draw the frames the app has asked for first, as a running app's loop would have by then.

**A text field that leaves the screen takes its typing out of the undo history in the same frame.** A row's edit field
closed by Escape left its typing in the app's undo manager until another frame was drawn, which in an app with
nothing animating, or in a `TestApp`, waited for the next input: the status bar went on offering "undo", and the first
⌃Z undid typing nobody could see rather than the app's last step. The steps of a `TextField` or `TextEditor` the frame
stopped drawing now leave as that frame ends, and the frame after it shows the bar without them.

**`TestApp.windowTitle` reads the title the app has given the terminal's window**, such as a `DocumentGroup`
window's document name with "Edited", so a test can check that an edit marks a document edited and a save clears it.

**`.keyboardShortcutHint(_:)` shows a key beside a menu item without binding it.** For an item whose key something
else binds — a table's `onKeyPress` chord, which leaves a focused text field its own ⌃D where an app-wide
`.keyboardShortcut` would take it — the menu shows the key, and pressing it does what the binding does, not the item.
TUI's own menu bar items used it already; it is now public. SwiftUI has no such modifier.

**An app's own Return item in the status bar keeps its label.** The focused control's verb for Return replaced the
label of every Return item on the bar, the app's own too, so a table with a primary action showed an app's "↩ edit" as
"↩ open". It now names only the bar's own Return item; a page that declares a Return item says what Return does there,
and a page that wants the focused control's verb declares none.

**Type select's pause runs on a `TestApp`'s clock.** The second's pause after which a typed character starts a new
prefix was measured on the machine's clock, which `advance(by:)` does not move, so two type selects in a test ran
together ("t", then "s", was "ts"). It is measured on the clock input arrives on, which in a `TestApp` is the one the
test moves; a running app's is the machine's, as before.

**A `TestApp` has an undo manager, as a running app does.** `@Environment(\.undoManager)` read `nil` in a test, so an
app's undo could not be tested through its keys or its status-bar items. A `TestApp` now makes one as a running app
does: a view reads it, ⌃Z undoes through it, the status bar shows its undo and redo items, and a test reads it as
`app.undoManager`. A test that types into a text field in a `TestApp` of a whole app now sees the bar's "undo" item, as
the app's users do.

**`\.copyToClipboard` puts text on the clipboard from an app's own command.** Read it with
`@Environment(\.copyToClipboard)` and call it, `copyToClipboard(path)`, in a menu item's or a button's action: the text
goes where every copy in the app goes — by OSC 52 to the terminal's clipboard, which is the clipboard of the machine the
user is at, over ssh too, or to this machine's where the terminal is on it — and the status bar says what became of it.
SwiftUI has no such action; its apps write `NSPasteboard` or `UIPasteboard`, which in a terminal app is the wrong
machine's clipboard over ssh and does not exist on Linux. A `TestApp`'s new `clipboard` is the text the app last
copied, for a test to read.

**A selection the app writes moves a list's or table's cursor onto it.** An app that selected a row itself — a
Duplicate selecting the copy, a Find selecting a match — left the cursor where it was, so the next arrow went on from
the old row (and, under `.selectionFollowsCursor()`, selected the row after it). The cursor now moves to the selected
row (for a `Set`, its first selected row, unless the cursor is on a selected row already), with or without the
modifier, as on macOS, where the next arrow goes on from the selection whoever wrote it. The list's own keys and clicks
are unchanged, and the row is not scrolled to: `scrollTo` does that.

**A `Divider` in a table's or list's row menu no longer stretches the menu across the screen, and its `Section`s
draw a rule between them.** The row menus — `contextMenu(forSelectionType:menu:primaryAction:)`, a `TableRow`'s
`.contextMenu`, a table's column menu — drew their items as one view, so a `Divider` among them was measured as wide
as the terminal and drew the menu from its left edge, and the menu never saw the `Section`s. Their items are now handed
to the menu as the views they are, as `.contextMenu`'s and a `Menu`'s are: a divider is as wide as the items make the
menu, and each section is set off by a rule.

**A table's or list's selection menu runs the item chosen when its items have an `if` among them.** Where a view of
the app's own whose body is several views was drawn as one view — behind an `AnyView`, as a `List`'s and a `Table`'s
row menus draw their items — the views inside an `if` (or a `Group`) in its body took the identities of the body's
first views. They shared those views' `@State`, and in a row menu their rows, so choosing the first item ran the first
item inside the `if`. Each view now has an identity of its own.

**Two columns of a `NavigationSplitView` whose views are of one type keep their own state.** A column's identity was
its view's type alone, so a sidebar and a content column of the same type — two `List`s of strings, say — shared their
`@State`, and two lists shared one cursor and selection. Each column now has an identity of its own.

**A `NavigationSplitView` too narrow for its columns collapses into a stack.** Each column is at least 10 cells
wide, so three columns in a 20-cell terminal drew 32 wide: the detail and a divider lay past the screen's edge, and Tab
still focused that divider. A split whose width has no room for its visible columns side by side (three under 32 cells,
two under 21) now draws as it does in a compact size class, the sidebar on top and choosing a row going forward, and
expands again when the room comes back, its `columnVisibility` unchanged. A detail column shown alone never collapses,
and is no longer drawn wider than a split narrower than 10 cells.

**A `DocumentGroup`'s New and Open leave nothing of the last document to undo.** The app's undo manager kept the
replaced document's steps, so an undo after New or Open could write the old document's text into the new one, through
the binding a step was registered against, and mark it edited. Replacing the document now empties the undo manager, as
a new document's window starts with an undo manager of its own in SwiftUI.

**`TestApp` draws in the same colours wherever its tests run.** It drew in the colours its environment said the
terminal had, as a running app does, and `swift test` sets `NO_COLOR` whenever its output isn't a terminal, so a test
of `styledLines` could pass in a terminal and fail down a pipe or on CI; `TERM` and `COLORTERM` differ between
machines too. It now draws in 24-bit colour. To test fewer colours, wrap the test in `ColorDepth.withCurrent(_:)`,
which it follows. Apps are unchanged.

**Type select on a long list of plain `Text` rows is about three times quicker, and on a long table a third.** A typed prefix is matched against
the rows from the cursor on, stopping at the first that starts with it, so a prefix no row starts with asks every row
for its text. A row that is a plain `Text` is now read for it rather than drawn: on a 10,000-row list such a key press
went from about 140 ms to 50 ms (a debug build), and on a table whose first column is a key path or a plain `Text`
from about 33 ms to 23 ms. A row the app built from other views is still drawn to be read.

**`.typeSelectDisabled()` turns type select off, so the app's bare keys work beside a list.** A focused list or
table, an open `Picker` drop-down and an open pop-up menu take every printable character but Space to find a row by
its first characters, so no bare-key shortcut or status-bar item hears one meanwhile; that is still the default, as
the owner ruled, shortcuts being meant to take a modifier. Set on a view, the modifier turns type select off for
every one of them below it: a typed character then moves nothing and goes on to the next handler, a
`.keyboardShortcut` with no modifiers, a status-bar item's action (which the bar shows again), or an open menu
row's bare key equivalent. `.typeSelectDisabled(false)` turns it back on inside, and `\.isTypeSelectEnabled` reads
it.

**`.statusBarKeySpelling(_:)` is now `.keyLetterCase(_:)`, and it reaches every place a key is drawn.** A letter
pressed alone is drawn as a capital by default, as macOS draws it (`K`), or in lower case under `.asTyped` (`k`), in
the status bar, a menu's shortcut column and the F1 list of shortcuts alike. A key that needs Shift is drawn `⇧K` in
both: under `.asTyped` a status-bar item on `"K"` read `K`, which looked like the bare key, and now reads `⇧K`.
`StatusBarKeySpelling` is `KeyLetterCase`, its `.menu` `.capital`, and `\.statusBarKeySpelling` `\.keyLetterCase`.

**`.selectionFollowsCursor()` makes the keys select as they move, as on macOS.** A list's or table's arrows move a
cursor apart from the selection, Space or Return selecting, which is still the default. Set on a view, the modifier
makes every key that moves the cursor of a list, table, tree table, radio group or segmented picker below it select
the row or option it lands on: the arrows, Home and End, the paging keys, type select and a tree's Left onto a
parent. With a `Set` selection that row alone is selected; Shift with an arrow and Space still build a larger one.

**A grouped `Form` no longer draws its sections at their narrowest width for a frame, now and then.** A stack's
children are worked out once a frame, and the record of them was looked up by its content's value, which reads the
addresses that value holds. A form builds its rows once to measure them and again to draw them, and when the second
build was handed the memory the first had just given back, the drawing used the measured rows, laid out at their
ideal width rather than the page's. Which memory came back varied from run to run, so the frame it hit did too. The
record now keeps the content it was made from until the frame ends.

**A view no longer takes the size of a different one measured at the same place earlier in the frame.** Sizes are
also worked out once a frame and looked up by the view's value, and so by the addresses it holds: an object, a
closure, a string's or an array's storage. A view built, measured and let go of within a frame could hand its memory
to the next one built at the same place, which was then given the first one's size: rows asked for at 4 and 12 cells
in turn, each holding its width in an object made afresh, all came out 12 cells wide after the fourth. The record now keeps each view
it holds a size for until the frame ends, as the record of a stack's children does. `RenderCache.storeMeasure` takes
the measured value as `measuring:`.

**A `Form` reads its rows and measures them once for a frame's measure and draw, where it read them for each.** A form
reads its content into rows and measures every one to find its label column and its width before it lays out a
column, and in a scroll view it was asked for that column three times a frame. Laid out again at the same place and
width, under an environment it cannot tell apart, it now takes the rows, the widths and the column it made the first
time: a grouped form of 1,000 rows in a scroll view reads them twice a frame rather than three times, and its frame
costs what it did before sizes were kept with the views they were measured for.

**`TestApp.advance(by:)` plays an animation the test started itself.** A test that changed a model in its own code
under `withAnimation`, rather than through a key or a click, and then advanced the clock, saw the animation begin
where the advance ended: a row that should have arrived was still blank, its transition at its first frame, and a
moved value had not moved. An event draws the frames it causes before it returns; a change made between events now
gets its frame at the instant it was made, when the clock is next advanced, as a running app draws it at once.

**A focused split-view divider no longer leaves the focus on nothing when the split collapses and widens again.**
Narrowed into its stack, a `NavigationSplitView` takes its dividers away, and a focused one handed the focus to the
column on top, if that had a control. Where it had none — columns of text — nothing was focused, and when the split
widened again the dividers came back with nothing focused still: the keyboard stayed with the sidebar's empty column,
and only Tab reached anything. Now, wherever a focus the framework had to drop found nowhere to go, the first section
with something to focus takes the keyboard as soon as there is one, and its first control the focus.

**A long lazy stack, `List` or `Table` no longer holds on to every row's `if` once it has scrolled past it.**
Each `if` keeps a record of what it last held, and a row scrolled out of view kept its records — the picture its
view last drew and the identity of every view down to it — for as long as the container lived: a lazy stack of
100,000 rows with an `if` in each grew by about 1.7 KB a line scrolled, 96 MB after 48,000 lines. A scrolled-away
row's record now goes, unless the view its `if` held has state to drop should the row come back without it; the
same page stays at 23 MB. Rows keep their `@State` as before.

**A `ScrollPosition`'s first value places a scroll view or a `List` as it appears, as SwiftUI's does.** A
scroll view drawn with no layout pass before it clamped the offset against a height of 0 and opened at the top,
and a `List` or `Table` opened where it was asked to but went back to its cursor's row the moment the focus first
reached it. A list placed by `.scrollPosition` or `scrollTo` now stays there when the focus arrives, until the
cursor or the user's scroll moves it.

**A view reading a scroll view's bounds no longer draws the scroll view's content twice when the scroll view
changes size.** A `GeometryReader` or an anchor asking `bounds(of:)` was told the scroll view's size as it was
when the reader was last found, so a column made narrower or wider drew the content a second time to correct
each such reader. It is told the size the scroll view has now; the Stress `geometry` page, which narrows every
fifth frame, went from 0.54 corrections a frame to 0.01, and is 26% faster.

**`listEmptyPlaceholder(_:)`, `tableEmptyPlaceholder(_:)` and `tableColumnSpacing(_:)` are view modifiers.** They
were methods of `List` and `Table`, so they had to come straight after the initializer, before any modifier:
`.tableStyle(.bordered).tableEmptyPlaceholder("…")` did not compile. Now they can come anywhere in a chain and, set on
a container, reach every list or table inside it, the nearest one winning. A call right after the initializer still
compiles; one followed by a method of `List` or `Table` itself (`listFooterSeparator(_:)`, `focusID(_:)`) needs that
method moved ahead of it.

**The F1 list of shortcuts names a status-bar item's key as the bar draws it.** An item on `"x"` read `X Export` in
the bar and `x Export` in the list. The list now writes a one-letter key as the bar does, `X` by default and `x`
under `.keyLetterCase(.asTyped)`.

**A `ScrollPosition` bound with a new value scrolls, as SwiftUI's does.** A scroll view acted on a bound position
only after a `scrollTo`, so `.scrollPosition(.constant(ScrollPosition(y: line)))`, a `Binding(get:set:)` that builds
a position, or `position = ScrollPosition(y: line)` moved the view once and then never again, whatever `line` became.
The bound value is now compared with the one last read: a different one is a request, an equal one handed over again
leaves the user's scroll alone, and a `scrollTo` of the row already asked for still scrolls back to it.

**In a `TestApp`, the wheel chains out of a nested list, table or scroll view on the test's clock.** A scroller
holds wheel ticks at its edge for `.scrollChainingDelay` (two seconds by default) before passing them to the scroll
view around it, and timed that on the real clock, which a `TestApp` does not drive: a test's wheel never left an
inner list for the page around it, and `advance(by:)` did not help. The delay is now timed on the clock events
arrive on, which is the test's in a `TestApp` and the real one in an app.

**A long `GroupBox`, `DisclosureGroup`, `Section` or `FlowLayout` in a scroll view builds only the rows on
screen.** A `GroupBox { ForEach(items) { … } }` of thousands of rows, an expanded `DisclosureGroup` of them, a
`Section` drawn on its own or a `FlowLayout` of thousands of tags built every row on every frame, as eager containers
do: 10,000 rows took seconds a frame in a debug build. Past 256 rows, in scroll content, each is drawn as a
`LazyVStack` is (a flow as a lazy stack of its lines), building a screenful of rows whatever their count, while the
wheel, the keys and End still reach every one. As with a lazy stack, a row's `onAppear` and `.task` run when it
scrolls into view, not when the container appears, and the column is as wide as the space offered rather than its
widest row. A flow still measures every item when its data or width changes, to break its lines as before.
SwiftUI's containers have no lazy counterpart, and these differences are deliberate. Smaller containers, and the
rows of a stack inside one, are built as before.

**A burst of wheel ticks over two lazy stacks lands where the same ticks one at a time land.** Twenty ticks read in
one frame, up from the end of a scroll view holding two long `LazyVStack`s one below the other, put the screen about
two dozen lines away from where twenty single ticks put it, and twenty more snapped back to the last rows: a move of
more than four screens was placed by the rows' average height, which a stack under another view counts from a place
of its own. A move of up to 256 lines is now walked row by row whatever the screen's height.

**A lazy stack under a title is settled on and held as one that is a scroll view's whole content.** In a scroll
view whose `VStack` held a title over a long `LazyVStack` marked `.scrollTargetLayout()`,
`.scrollTargetBehavior(.viewAligned)` stopped a wheel tick or a key inside a row and `.paging` cut rows at a page's
edge, as if the stack were not marked; rows inserted above the ones on screen pushed them down; and a row held with
`.anchorPosition(.row(id))` drifted with the rows around it. Each behaves now as for a lazy stack that is the scroll
view's whole content. A row held in a stack other than the one at the top of the screen is not held yet.

**The search field's ✗ stands one cell past the field, and only the ✗ empties it.** It stood three cells out, and a
click on the two blank cells before it emptied the field too: a plain button kept two cells in front of its label for
a focus bullet even under `.focusable(false)`, where it can never show one. A plain button there is now its label
alone, as SwiftUI's is, so a `Menu`'s caret beside a plain primary action sits against it too. `.hidden()` still
keeps a plain button's cells, so hiding one moves nothing.

**A long lazy stack inside a `Layout` of your own in a scroll view draws only the rows on screen.** A `LazyVStack`
of thousands of rows among the subviews of a layout an app writes (`MyColumns { header; LazyVStack { … }; footer }`)
was drawn whole: a first frame built every row several times over (43,000 row builds for 10,000 rows), and a
`scrollTo` into it built 118,000. It is now drawn from the placements the layout makes, as one in a `VStack` or an
`HStack` is: a frame builds a screenful of rows, whatever their count, and the wheel, End, `scrollTo` and Tab reach
every one, the stack written plainly or in an `if`. A layout that puts two such stacks one below the other still
draws them whole.

**An overlay on a long lazy stack in a scroll view stands where its alignment puts it on the whole stack.**
`.overlay(alignment: .bottom) { badge }` on a `LazyVStack` of thousands of rows drew the badge at the foot of every
screenful as you scrolled: the overlay was laid out against the rows drawn, not the stack. It, and a background that
is a view, are laid out against the whole stack now, as SwiftUI lays them out, and show only where that falls on
screen. A colour or a shape that fills the stack is drawn as before.

**Shift-Tab steps back to the control above a long lazy stack once it is scrolled out of sight.** In a scroll view
whose `VStack` held a long `LazyVStack` under a button, scrolled a line or two down, Shift-Tab from the stack's first
row skipped the button and went on to the control before the scroll view, and Tab from the button, once it had
scrolled back into view, skipped the stack's first row: the controls above the scroll position were filed in the focus
order after the rows below it. They are filed in the order they stand, as with an eager `VStack`.

**`scrollTo` finds a row inside a lazy stack that is not the scroll view's whole content.** `proxy.scrollTo(id)`
and `ScrollPosition.scrollTo(id:)` looked for the id only among the rows of the stack that was the scroll view's
content, so a row of a `LazyVStack` under a title, in the second of two stacks, in a `GroupBox`, beside a gutter
in an `HStack` or in either of two stacks side by side, or a message in each day's stack inside an outer stack of days, was silently not scrolled to. It is
found now at any depth, rows never built included — the rows before it are measured to look, once per call, with
no `onAppear` run and nothing drawn on screen — and lands where the anchor asks: `.top`, `.center`, `.bottom`, or, with none, as little movement as shows it.
An eager `VStack`'s rows are searched the same way, and so is a `.id(_:)` on one of its own children.

**Dragging a scroll view's thumb no longer makes the rows under the pointer jump back and forth.** Where a scroll
view's height is an estimate — a long lazy stack of rows of different heights — the estimate improved as the drag
brought new rows into view, and each move of the pointer was read against the new one. A drag now reads every move
against the height it started with, and the thumb settles to the improved one when you let go.

**A scroll view's first frame no longer draws every row of a long lazy stack in it.** An app's first frame begins
with a walk of the page that measures it, and a scroll view drew its content all the way down on that walk: a
`LazyVStack` of 10,000 rows built every row twice before the first frame showed, and a long `List` drew 4,096 lines.
It now draws only down to the bottom of what is visible: 124 rows for the lazy stack.

**A long `LazyVStack` anywhere in a scroll view's content draws only the rows on screen.** Under a title, beside
another in one `VStack` (in an `if` among its views too), or in each row of an outer `LazyVStack`, a lazy stack of more than 256 rows was measured
over every row and drawn whole, on every frame that changed anything: a feed of forty sections of 300 entries built
27,932 rows a frame. The `VStack` or `LazyVStack` that holds one now places it outward from the scroll position, as
a lazy stack that is the scroll view's whole content always was, so it builds about a screenful. Its height, and so
the scrollbar, "~N more" and `onScrollGeometryChange`'s content size, is now an estimate for rows of varying height,
as it already was for a lazy stack that is the whole content, and `onGeometryChange` on it reports the rows it draws.
So does one inside a `GroupBox`, a `.border()` or another box, an `HStack` or a `ZStack`: the box draws its top
line only while the stack's first row is on screen, and its bottom line and footer only with its last. So does one in
a `TabView`'s tab, under its strip, and on a pushed `NavigationStack` screen, under its bar. A lazy stack in a `Grid`
is still drawn whole, as before.

**A `NavigationSplitView` in a `ScrollView` or under `.fixedSize` is as tall as its tallest column.** Offered no
height, it answered one line: in a scroll view it took the viewport's height, so the sidebar's rows past it could
not be scrolled to, and under `.fixedSize(horizontal: false, vertical: true)` it was a single line. It now answers the
height of its tallest visible column, as `HSplitView` does. Offered a height, it still takes all of it.

**On a screen more than 4,096 columns wide, a press far from an open menu closes it.** The region behind an open
menu that takes a press outside it reached 4,096 cells from the menu, so a press farther away left the menu open and
reached the page under it. It now covers the screen.

**An alert's long message and a text field's long prompt are no longer cut.** An alert read its message off a
canvas 4,096 cells square, so a line past the 4,096th never reached the alert, though it scrolls long messages, and
a paragraph wider than that was broken early; a `TextField` with `axis: .vertical` read its prompt the same way. A
field on one line showed no more than the first 100 cells of its prompt, however wide the field. Each is now read at
its natural size.

**A paragraph wider than 4,096 cells in a horizontal `ScrollView` stays on one line.** Asked how wide it would be
with nothing stopping it, a `Text` answered wrapped at the 4,096 cells the scroll view offered first, so a longer
paragraph broke at the last space before that and was drawn as two lines, its tail under its head, instead of
scrolling on. It now answers with its lines unwrapped, as SwiftUI's does.

**A `Table` in a vertical `ScrollView` is its rows' height.** Tables stacked in a scroll view with no frame were
each dealt an even share of the height their rows added up to, so a short one was drawn with blank rows after its
last and a long one was cut short, scrolling inside the page. Now each is as tall as its rows, its header and border,
and the page scrolls past them, up to the scroll view's own height: a table taller than that is that tall and scrolls
its rows within it, building only the rows on screen. A `.frame(height:)` still gives a table a height to fill, as
before. (SwiftUI draws such a table 0 points tall; this is deviation L19.)

**A `Table` whose columns do not fit scrolls sideways.** The columns were squeezed until their cells were nothing but
`…`, six of them in a narrow table showing only ellipses, and a column with a `.width(min:)` wider than the table hid
the rest with no sign they were there. Now, once the columns' minimum widths exceed the table's width (a column that
states none is never narrower than its header), the table scrolls a whole column at a time, the header with it, and
a horizontal scrollbar under the rows shows where you are (placed `.overContent`, over the rows' last line for the
pointer while the table does not hold the focus). → and ← move it where the rows have no use for them, ⇧→
and ⇧← in any table, as do the sideways wheel, Shift with the wheel and the scrollbar; a column picked with ⌃K or
sorted by with ⌃S scrolls into sight, and a title dragged to the table's edge scrolls it a column and moves on past.
A table whose columns fit is unchanged.

**A grouped `Form` scrolls, as SwiftUI's does.** A form in `.formStyle(.grouped)` taller than its space was cut off, and
Tab could move the focus onto a control below the window, out of sight. It is a scroll view now, as SwiftUI's is on
macOS: the wheel and the Page Up, Page Down, Home and End keys the focused control leaves scroll it, and Tab scrolls
the control it lands on into view. Like SwiftUI's, it fills the space it is offered rather than hugging its sections,
its sections spanning its width, so views below it in a stack move to the bottom, and the scroll modifiers written on it (`.scrollIndicators`,
`.scrollPosition`, `.contentMargins` and the rest) apply to it. A columns form, the default, still does not scroll,
as SwiftUI's does not.

**Under `TUI_PLAIN_TEXT`, a scrollbar's thumb is solid.** Its ends, drawn to an eighth of a cell, were `#`s in the
groove's colour; every cell the thumb touches is now a whole cell of it. And the gradient editor's dashed rule is
`- - -`, where it was solid.

**Under `TUI_PLAIN_TEXT`, a large solid button is a solid block of its colour.** Its rows above and below the label
were its rounded corners in `#` (`##    ##`); the face is now drawn in whole cells there, as on Apple Terminal.

**Under `TUI_PLAIN_TEXT`, a box keeps its lines' weight, and Braille its shape.** Sent as plain text, every line was
`-` or `|` and every corner `+`, so a heavy, a double and a rounded box were all one light box, and every Braille cell
was `.`, a blank one too. A heavy box is now `#=====#`, a double one `+=====+`, a rounded one `.-----.` over
`'-----'`, and a dashed line down `:`; a Braille cell is `'`, `.`, `:` or `#` by where its dots are, and blank where
it has none, so a Braille border, a Braille-dotted button and a Braille picture keep their outlines. The barber-pole
progress style, blank before, is `////`, and a scrollbar's triangle arrows `/\` and `\/`.

**A control named with `.focusID(_:)` answers to its `@FocusState`.** `TextField(…).focusID("email")
.focused($field, equals: .email)` kept its name, but the binding pointed at a name of its own that no control had, so
setting `field = .email` moved the focus nowhere and `field` never read `.email`. The binding now follows the control
to the name it was given.

**A Shift-arrow range in a `List` or a `Table` starts from the row you chose, when the rows change under it.** The
row a range is measured from stayed at its place rather than with its row, so after a row arrived above it, or the
table was sorted, the next Shift-Down or Shift-click selected rows from somewhere else. It now follows its row, as the
cursor does.

**With the focus following the pointer, a segmented picker's and a radio group's cursor follow it.** The segment or
option the pointer moves onto becomes the one the arrow keys, Space and Return act on, as a list's cursor row already
did; the choice stays until you click or press Space or Return. A disabled option and the rule between two segments
move nothing.

**A view inserted again while it is leaving comes back from where it is.** It started its arrival from nothing, so a
view fading out flashed to blank and a `.push` sliding out jumped to the far side to slide in again. It now returns
from wherever its removal has it, the removal running on beneath its return as SwiftUI's does: a fade goes on down a
little and comes back up, and a `.push` or `.slide` slides back in from the side it was leaving by.

**A view removed part-way through its arrival leaves from where it is.** A `.push`, a `.slide` or any `asymmetric`
transition whose removal goes the other way jumped to the far side on the first frame of its removal: 30% in, it went
from 70% off the trailing side to 70% off the leading one. It now crosses its slot from where it was, its arrival
running on beneath the removal as SwiftUI's does; a `.move`, an `.opacity` and an `if`'s default fade keep moving
towards their place for a moment before they turn back, rather than turning at once.

**A lazy stack's row leaving by its own transition no longer hides the row that took its place.** The row was
drawn over the rows where it had been, blank cells and all, so under a row as wide as the stack, as a list's row
with a spacer is, the row that moved up was hidden until the removal ended. Only the cells the leaving row paints
are drawn now; the row beneath shows everywhere else.

**A `Form` too narrow for its labels keeps its checkboxes in the control column.** A field row squeezed its label and
its value between them, but a checkbox or a radio group was indented the whole width of the labels, and its title
wrapped a letter or two to a line at the right edge. The label column now gives way, to what the widest control
leaves or half the width, and every row is laid out to it.

**An inspector hidden and shown again is as wide as you left it.** It came back at its default width, whatever you
had dragged it to. So does a pane of your own in an `HSplitView` or a `VSplitView` that comes and goes.

**A `NavigationSplitView` column keeps the width you gave it when the terminal narrows for a while.** A terminal
too narrow for a column you had widened held it in, and the column stayed that narrow once the terminal was wide
again. It now goes back to your width as soon as there is room.

**An `HSplitView` or a `VSplitView` the terminal narrows and widens again puts its dividers back.** Each resize scaled
the panes from the last resize's rounded sizes, so the dividers crept towards the leading edge, a cell or more each
time. The panes are now scaled from the sizes last set, by a divider or at the start.

**A toolbar item the bar is too narrow to show no longer takes the focus.** A top or bottom bar with more items than
it has room for cuts the last of them, and Tab still went to a button it had cut to nothing, so the focus vanished and
Return pressed a button nobody could see. Such an item now takes no focus and no click, and its keyboard shortcut
still works.

**With the focus following the pointer, a control's label focuses the control.** Moving onto the label of a
`Slider`, `Stepper`, `Picker`, `DatePicker`, `ColorPicker` or `LabeledContent`, beside it or in a form's label
column, focuses the control, as moving onto the control does.

**With the focus following the pointer, a list's cursor row follows it.** Over a `List`, a `Table` or an outline,
the row the pointer moves onto becomes the row the keys act on; the selection stays until you click or press Space
or Return (under `.selectionFollowsCursor()` too, or until an arrow moves the cursor on), and rows the wheel scrolls under a still pointer leave the cursor where it was. A closed menu bar title
still opens nothing under the pointer.

**A circular `Gauge` shows its value without colour.** The lit part of `.accessoryCircular`'s and
`.accessoryCircularCapacity`'s ring was the accent and nothing else, so without colour, or where the terminal's colours
round the accent onto the ring's grey, the ring looked the same at every value, and one without a value label said
nothing. There, and under Differentiate Without Color, the lit cells are now drawn in heavy lines (`#` and `=` under
`TUI_PLAIN_TEXT`).

**Under `TUI_PLAIN_TEXT`, a tiny circular gauge shows how full it is.** `.accessoryCircularTiny`'s dial was blank at a
quarter, a half and three quarters, and `o` both empty and full. It is now `.` `:` `+` `*` `#` from empty to full.

**Under `TUI_PLAIN_TEXT`, a progress bar's, a slider's and a gauge's track reads as a track.** Sent as plain text, a
`.bar` track read `]]]]]]--------`, a `.dot` track had no fill, a `.braille` track was dots from end to end, and the
two rails of a slider's `.knob` were the same. Each now draws its own ASCII: `########--------`, `=======o--------`,
dots then spaces, and `=======o--------`.

**A graphical `DatePicker` shows its selected day without colour.** The day was marked only by an accent fill, which
a terminal without colour (or `NO_COLOR`) doesn't draw, nor one whose colours round the accent onto the page: no day
looked chosen, and the arrows moved the date with nothing on the screen following it. There the day is now drawn in
reverse video.

**A graphical `DatePicker` shows the month its selection moved to.** When something other than the calendar moved
the date into another month, a date field beside it or the app itself, the calendar went on showing the month it had,
with no day selected in it. It now turns to the new month, as SwiftUI's does; a month turned with its ◀ and ▶ stays
while the date stays put.

**A scroll view keeps its layout while the focus moves inside it.** Under `.overContent` placement (the default), a
scroll view's indicators sit beside its content while the focus is anywhere inside it — on the view, on a control in
it, or on a scroll view in it — not only on the view itself. Moving the focus among the controls of a page, by Tab or
with the focus following the pointer, no longer moves a scroll view's bar over its content and back, so the content no
longer jumps, and a nested scroll view no longer slides out from under the pointer. A page under a sheet or an alert
keeps the layout it had. Lists, tables and text editors follow the same rule.

**Every segment of a segmented picker answers the pointer.** The segment under the pointer shows it as a button
does, on a hovered face; before, only its label's ink changed, and on most terminals that showed nothing. With the
focus following the pointer, a move onto any segment, or onto any option of a radio group, focuses the picker; before,
only the one under its cursor did. The Settings panel's tab strip is one.

**The Example keeps its palette and control style.** The palette chosen in View ▸ Palette, on the Theme page or with
⇧F2, and the control style, are the ones the next launch starts in, kept with `@AppStorage` as an app keeps its own
choices. An edit of a single colour lasts the run.

**`TUI_BREATHING=1`, `TUI_KEY_SYMBOLS=1` and `TUI_ARROW_FOCUS=tab` undo a kept setting for one launch.** Each
variable said only one thing, so a still focus, keys spelled out or Arrows Follow Layout kept in the settings panel could
not be undone for one run; now each says the other too, and wins over what is kept, as `TUI_REDUCE_MOTION=0` does.
`TerminalClient.keyNotationRequested` is `nil` where the variable says nothing.



**A `navigationDestination(isPresented:)` on a stack's root, presented while values are pushed, empties the path,
as in SwiftUI.** Its screen went over the values, and Back returned to the last of them; it now goes over the root, the
screen it is written on, and Back returns there. The same for `navigationDestination(item:)`.

**`.aboutPanel(applicationName:…)` is the app's, whichever window is in front.** Written on one scene, the name
titled the app menu only while one of that scene's windows was in front, and a `Window` without it, such as an
inspector, brought the process's name back. It now holds for every window, as an Info.plist does; written on several
scenes with different values, the first scene's wins.

**A disabled radio button's label is drawn disabled.** Its label was drawn as an enabled option's, in every
palette, so only the `◌` beside it said it could not be chosen; it is now in the grey every disabled control's label is,
as a toggle's is, whether the group, the option or an enclosing `.disabled()` disables it. And at no colour a disabled
stepper's, slider's, picker's or date picker's label is faint, as its control is; it was drawn as an enabled one's.

**The Example's Text Styles page has a sliding underline.** Beside *Underline by word*, whose front end runs ahead
to the next word before its back end follows, *Sliding underline* moves both ends together, eased, from one word to the
next.

**F1's list of shortcuts is a bordered dialog, centred, in columns.** Its sections sit side by side, as many as the
window is wide enough for, short ones sharing a column; where the window is too short, a long section carries on
into the next column under its heading again rather than scroll. It scrolls downwards only when the window can't
show it all, and never sideways.

**A playing picture converts its frames ahead, off the main actor, and no longer stutters when a setting changes.**
An animated `Image` drawn as glyphs converted each frame the first time it showed, in the render that showed it, so a
costly setting (`imageShapeAware`, a dither) made every frame of the first loop late, and again after each change.
Its frames are now converted in a background task, in the order they will show: after a change the old frames go on
playing until every new one is ready, and the first time round each is kept as soon as it is converted. A
shape-aware frame of the Example's bouncing ball costs 5 to 8 ms in a release build and 200 to 300 ms in a debug one.

**In mono, an animated picture's frames share one ink threshold.** Measured from each frame, Otsu's split moved
with what moved in the picture, and a part that held still could cross it: the Example's old bouncing ball drew its
ground white in some frames and black in others. The split is now measured once across every frame, for the glyphs
and for real pixels alike, unless `imageInkThreshold(_:)` states one.

**The Example's animated picture shows what real pixels draw.** The bouncing ball is now a shaded, lit, chequered
ball at 320 × 200 over a floor running off to a hazy horizon, with a soft shadow, drawn by
`Tools/ExampleImages/make_bouncing_ball.py`; the old one was 80 × 40 pixel art, which looked the same in glyphs and
in Kitty graphics. It is 102 KB more.

**An idle app with a menu bar no longer holds a core on Ghostty, kitty or WezTerm.** Where the terminal reports a
modifier key held on its own, the menu bar's underlined letters (and any `modifierKeyAlternate`) kept the animation
clock ticking, and every tick drew the whole screen again instead of replaying the breathing focus: about 95% of a
core in the Example's debug build on Ghostty, against nearly none on Apple Terminal. Such a view now asks for a frame
only when the keys it shows change.

**TUI's settings are kept: for the program, and, if you like, for every TUI program.** A palette, border style,
control style or check chosen in the settings panel (F2) or the View menu wins for the rest of the run, as before,
and is now saved for the program's next runs, where a `TUI_*` variable set for that launch and the program's own
code win over it. Each of the panel's View and Accessibility settings has a box saying whether the program keeps it;
untick it to give the setting back. **Settings for All Programs…** turns the two tabs to your settings for every TUI
program, kept in one hand-editable file, `defaults.json` in TUI's configuration folder
(`~/Library/Application Support/TUI` on macOS, `~/.config/tui` elsewhere, `%APPDATA%\TUI` on Windows, moved by
`TUI_CONFIG_DIR`), which fills in what a program leaves unset, above the computer's own setting. A program's saved
settings are in its `@AppStorage` store under `TUISettings.` keys. An app's configuration folder on Windows is now
under `%APPDATA%`, as TUI's is.

**TUI says when macOS hides the notifications it posts itself.** On macOS, a notification TUI posts with `osascript`,
for a terminal that can't post one, is Script Editor's, and macOS keeps it unshown while System Settings ▸
Notifications ▸ Script Editor has notifications off. TUI now reads that setting and, where it's off, says so once
among its diagnostics. Ghostty and iTerm2, which post the notification themselves, show it only while their window
isn't in front, so `desktop: .always` reaches the desktop there only while another app is in front.

**A toast's emoji wait for its fade-in to finish.** An emoji is drawn in colours of its own, which no fade reaches, so
a toast's glyph appeared at full strength at once and its text and border faded in round it. Now every emoji in a
toast, its style's glyph and any in its message or views, is drawn only while the toast is fully opaque, and goes as
soon as it starts to fade out. Its cells stay blank meanwhile, so nothing moves.

**A toast's buttons sit at its trailing edge.** Its message still reads from the leading one.

**Under `TUI_PLAIN_TEXT`, controls show their state in ASCII.** Where the terminal is sent plain text, toggles draw
`[x]` and `[ ]`, radio buttons `(*)` and `( )`, spinners their own ASCII frames, a file panel `d`, `f` and `l` beside
each name, a control's half-block ends `[ ]` (a field's, a button's, a picker's, a tab's), and a one-row rounded
shape's `( )`, so a tag on a `Capsule` reads `(Beta)` where it read `#Beta#`, while a half block elsewhere, a Canvas's
or a picture's, is `#`; before, `■` and `□` were both `#`, empty radio buttons and half the spinners were blank, and
a toggle in a menu read `:white_large_square:`. Under `TUI_PLAIN_TEXT=transliterate`, an SF Symbol is spelled by its
name, `:star:`, where it vanished, and `❤` typed without its selector is `<3`. Both remain for testing; nothing
changes without the variable.

**A dialog no longer jumps when a tooltip appears in the status bar.** A sheet, alert or other dialog centred over
the page stays where it is as help shows and goes in the status bar, and moves up only where the tooltip's rows
would cover it. A page laid out in the middle of the window does the same.

**The settings panel and the View menu offer the same settings, and the panel has a border.** The panel (F2)
is drawn as a titled dialog. Its View tab now holds Breathing Focus, Spell Out Keys, Focus Follows Pointer and the
new Arrows Follow Layout after the palette, border style and control style, and its Accessibility tab the four
accessibility checks; every menu bar's View menu offers all of them in the same order, Palette, Border Style and
Control Style included, so an app with a menu bar and no panel, or a panel and no menu bar, loses nothing.
`DisplayCommands` moves the three submenus to the top of the View menu in place of TUI's own. An app that states its
palette, border or control style at the scene and hands its state to `DisplayCommands` has the panel choose into
that state too; one that hands none has the panel say why the choice is disabled, under it.

**Arrows Follow Layout turns the geometric arrow keys on and off while the app runs.** It is
`TUI_ARROW_FOCUS=geometric`, an experiment, as a check in the settings panel and the View menu; the choice wins over
the variable until the app quits. It is off unless you turn it on.

**↑ on a menu bar menu's first item goes back to its title.** The menu stays open with nothing highlighted, and ←
and → then walk the menus without entering them, so an item with a submenu no longer catches →; ↓ enters the menu
again. From an item, ← and → step to the next menu as before. A pop-up `Menu`, a context menu and a submenu still stop
at their first item.

**A menu the keyboard opens shows its first enabled item highlighted at once.** A menu whose first item was disabled
— the Edit menu's Undo with nothing to undo — opened from F10 or by an arrow with no item highlighted, though Return
already chose the first enabled one, and a Down from there skipped it. The first enabled item is now lit on the frame
that opens the menu, past disabled items and dividers, as on a Mac: in the menu bar, a pop-up `Menu`, a context menu,
a toolbar pull-down and a submenu entered with →.

**`handOffTerminal(running:arguments:)` starts a program for a hand-off, and says how it ended.** It starts the
program as an interactive one must be — in the app's process group, every signal at its default, with `posix_spawn`
rather than Foundation's `Process`, whose group of its own stops an editor as it reads the keyboard — and returns
`.exit(status)` or `.uncaughtSignal(signal)`, throwing only when the program cannot be started. A program is
`.path(_:)` or `.name(_:)`, looked up in `PATH`; `$EDITOR`, which may carry arguments, runs through `/bin/sh -c` as
git runs it. A program that stops itself alone stops the app too, so the shell gets the job back. On WebAssembly it
throws `.unsupported`.

**An app whose input is already at its end no longer risks spinning on Linux.** Run with `< /dev/null` or a
finished pipe, an app watched its input for bytes that would never come, and on Linux the end could reach it as an
endless run of "bytes ready", holding a core. It now asks the input itself whether it has ended, at the start and at
every wake.

**An app can hand the terminal to another program — `$EDITOR`, a pager, `git commit` — and take it back.**
`@Environment(\.handOffTerminal)` gives a `HandOffTerminalAction`: `handOffTerminal { … }` runs its closure at once,
with the terminal as it was before the app started (main screen, the shell's settings, no mouse or other modes), and
takes it back after, as after ⌃Z: every mode set again, the size read again, every line drawn again. It returns what
the closure returns and throws what it throws. While it runs, ⌃C and ⌃\ end the other program and not the app, ⌃Z
stops the two together, and the scene is `.background`. Start an interactive program with `posix_spawn` in the app's
process group, not with Foundation's `Process`, which starts it in a group of its own where an editor is stopped as it
reads the keyboard; the action's documentation says how. Outside a running app the closure just runs. The Example's
Terminal page edits a note in your `$VISUAL` or `$EDITOR`.

**A redacted `TextEditor` hides its text too.** Like a redacted field, a redacted editor drew its text, copied and
cut it, kept its kills, moved by words, selected a word on a double-click, wrapped its rows at its word breaks and
lit up find matches where its words were. It now draws a glyph for each character with its line breaks kept, wraps
where the glyphs wrap, refuses copy and cut, keeps no kill, moves and deletes one character for a word, selects the
line on a double-click, and offers no find bar.

**A redacted `TextField` hides what was typed, as a `SecureField` does.** Under `.redacted(reason:)`, or marked
`.privacySensitive()` under `.redacted(reason: .privacy)`, a text field drew its text as it was, and copy, cut, Ctrl-K
and Ctrl-Y, Option-arrows and a double-click all worked on it as on any field. It now draws a glyph for each character
(spaces and wide characters included), its prompt is redacted too, and it behaves as a `SecureField`: nothing can be
copied or cut out of it, a kill is not kept, and word motions and a double-click show no word breaks. SwiftUI's
redacted field does none of this (deviation T12).

**`sensoryFeedback` rings the bell for `.error` and `.warning`.** SwiftUI's `sensoryFeedback(_:trigger:)`, its
`condition:` form and the forms whose closure answers a `SensoryFeedback?` used to fail to compile. They now ring the
terminal's bell when the trigger changes, for the two kinds that say something went wrong; every other kind
(`.success`, `.selection`, `.impact`, …) still fails to compile, with a message naming `.error`, `.warning` and
`\.ringBell`, because a terminal can't make it felt and a bell would say the opposite.

**`\.ringBell` rings the terminal's bell, to say input was refused.** TUI's own controls ring it when they turn
input away; a control of your own, an `onKeyPress` that takes a key it can do nothing with, now does the same with
`@Environment(\.ringBell) var ringBell` and `ringBell()`, instead of `requestAttention("")`. It rings with the next
frame, once however often it was rung, and is never a desktop notification: `requestAttention(_:)` stays the way to
say that something finished.

**`ProposedSize` is gone; write `ProposedViewSize`, SwiftUI's name, instead.** The one type had both names,
`ProposedViewSize` being an alias, so a 1.0 would have promised two spellings of it. Replace `ProposedSize` with
`ProposedViewSize` wherever it appears, as in `sizeThatFits(proposal: ProposedViewSize, subviews:cache:)`; nothing
else about it changes.

**The per-control text-style modifiers are gone; write `.style(.control(.button)) { … }` and its kind instead.**
`buttonTextStyle`, `toggleTextStyle`, `sliderTextStyle`, `stepperTextStyle`, `pickerTextStyle`,
`radioButtonTextStyle`, `secureFieldTextStyle` and `textFieldTextStyle` each forwarded to `.style(.control(.x))`, and
lists, tables and colour pickers had none. Replace `.toggleTextStyle { $0.italic = true }` with
`.style(.control(.toggle)) { $0.italic = true }`, and so on for each kind. One look of button takes the typed scope
`.style(.buttonVariant(.automatic)) { … }` where `.buttonTextStyle(.automatic) { … }` was. `StyleScope.controlVariant`,
which carried a button's look as a string, and `EnvironmentValues.controlVariant`, which nothing set, are removed too.

**A focused or disabled control shows it on a 16-colour terminal in every palette.** Rounded to a terminal's sixteen
colours, some palettes' states land on the colour the control rests in: in Silver Aerogel, whose accent becomes its
page, a focused slider, stepper, tab view, menu, `.button` toggle and bordered or prominent button drew as at rest;
Solid Colors' caret was the colour of its field; and in six palettes a disabled button drew as an enabled one. Where
a state's colour draws as the resting colour at the terminal's depth, the control now says it as it does on a
terminal with no colour: the focus in reverse video, disabled faint.

**Views draw their words without the escape sequences written into them.** `Text("x\u{1B}[31my")` drew in red, and
text from outside the app (a file name, a log line, network data) could change colours, set the window title or write
the clipboard. Every view now removes escape sequences and control characters other than tabs and line breaks from the
words it draws: a `Text`, labels and titles, table and list cells, tab titles and badges. An app that writes its own
colour codes into strings keeps them with `.textKeepsEscapeSequences()` on the views that show them.

**`TUI_NOTIFICATIONS=0` turns notifications off altogether.** It used to stop only those sent through the terminal,
and at your own computer the app still posted them itself (with `osascript` or `notify-send`) unless
`TUI_SYSTEM_NOTIFICATIONS=0` was set too. Now `0` means none at all; `TUI_SYSTEM_NOTIFICATIONS` still chooses the route
while notifications are on.

**A `Grid` narrower than its columns squeezes them instead of dropping them.** Columns were never squeezed, so a
grid offered less than its full width was drawn at that width and cut: at 5 cells only its first column showed. It
now shares the width among its columns as an `HStack` shares a row, as SwiftUI's grid does (measured): text in a
squeezed column wraps, or truncates under `lineLimit(1)`, a column made rigid with `fixedSize()` keeps its width, and
a column whose cells fill takes what the others leave, wider than the columns too. `GridLayout` does the same.

**A value an app appends to a bound path replaces the screen a view destination put on top, as in SwiftUI.** With
a `navigationDestination(isPresented:)` screen up, or a view-destination `NavigationLink`'s, a value the app appended
to the path went on top and Back returned to the screen. It now takes the screen's place, and the screen's flag is
set back to `false`. A value the screen pushes with `NavigationLink(value:)` still goes over it.

**A `NavigationPath` holds only the app's values.** A screen pushed by `navigationDestination(isPresented:)` or
`(item:)`, or by a `NavigationLink` with a view for its destination, went into a bound `NavigationPath`: its `count`
included the screen, and its `codable` became `nil`, so the path could not be saved while the screen was up. The
stack now keeps such a screen beside the path, as it already did for a typed path and as SwiftUI does; taking the
value it was pushed over off the path takes it off too, and pushing that value again no longer brings the screen
back with it, on either kind of path.

**`.dialogBorder(_:style:titleColor:)` styles every alert and confirmation dialog; `alert` no longer takes
`borderStyle:borderColor:titleColor:`.** Four of the fourteen `alert` forms took those three parameters after their
closures, and the other ten, the `confirmationDialog`s among them, could not be styled at all. Apply
`.dialogBorder(.palette.accent, style: .doubleLine, titleColor: …)` outside the `alert` or `confirmationDialog`
instead, as `dialogSeverity(_:)` is: it reaches every form presented within the view, and every `AlertPanel` drawn
there. `AlertPanel`, `Dialog`, `Card` and `Panel` keep their own parameters, which win.

**`FlowLayout` wraps its subviews onto lines, as text wraps words.** A row of chips, tags or key hints that needs more
width than the terminal has starts a new line where the next one would not fit: `FlowLayout(spacing: 1) { … }`, each
line as tall as its tallest member, used directly or through `AnyLayout`. SwiftUI has no such layout; this one is
TUI's own.

**A toggle's label wraps when it is wider than its space.** It was drawn on one line beside the box and cut off where
the toggle ended, its last words gone with no ellipsis: the Example's File Panels page lost "machine" from its ssh
toggle at 80 columns. It now wraps as a `Text` does, its first line beside the box and the rest under it, as SwiftUI's
checkbox label does.

**Tab comes back round a page in a window with bars.** A window's bars are focus sections of their own, so Tab past a
page's last control asked them for the focus, and where they had nothing to focus it stayed on that control: no number
of Tabs went back to the page's first, nor Shift-Tabs from its first to its last. The Example's Empty State page, with
one button in a page that scrolls, kept the focus on the page after one Tab. Tab now goes round the page's own controls
when no other section can take the focus.

**A menu that scrolls keeps its widest row on one line.** The scrollbar's column came out of the rows, which the menu
had sized to its widest label exactly, so that label wrapped onto a second line in every inline menu taller than its
space: the Example's main menu in Japanese showed "オーバーレイとモーダ" over "ル". The
menu now grows by the bar's column where there is room beside it, and takes it from the rows only where there is none.

**F2 opens the settings panel in the Example, as its Settings… item says.** The Example cycled its palette on F2, an
app binding that comes before TUI's settings key, so the panel never opened on its key on any page. The palette now
cycles on ⇧F2.

**`ProposedViewSize.replacingUnspecifiedDimensions(by:)`, as in SwiftUI.** A `Layout` that takes what it is offered
answers `proposal.replacingUnspecifiedDimensions()`: the proposal, with 10 cells, or the size given, for a dimension
left unspecified. A layout ported from SwiftUI that used it did not compile.

**A diagnostic written to stderr while an image is being drawn no longer ends the app on macOS.** Drawing a picture
points stderr at `/dev/null` for a moment, to hide a line Core Graphics prints, and a report written by another
thread in that moment failed with "Bad file descriptor", which ended the process. The two now take turns.

**A file panel in a narrow terminal puts its view switcher and Preview button on a row of their own.** At about 40
columns the List/Columns switcher was cut off and "Show Preview" wrapped onto two rows, squeezed by the path beside
them. Where the path's row cannot keep some of the path beside them, they now go below it, and below each other
narrower still.

**An empty `List`'s or `Table`'s placeholder wraps where it is too long for one row.** It was cut off at the edge, so
a file panel's "The folder … can't be opened." lost the reason after it. It now wraps onto the rows below, as many as
the list has, the last ending in an ellipsis if even those are too few.


**`.zIndex` orders the children of a `VStack`, an `HStack`, a `Grid` and a `Layout`, not only a `ZStack`'s.** A
view raised with `.zIndex(1)` was drawn under a later sibling an `.offset` or a negative padding moved onto it, and the
click there went to the sibling. It now stays on top and takes the clicks where it is drawn, as in SwiftUI.

**A `LazyVStack` and a `LazyHStack` order the rows they draw by `.zIndex` too.** A raised row went under the next row
an `.offset` moved onto it, and the click there went to that row, inside a `ScrollView` or not. It now stays on top,
as in the other stacks and in SwiftUI.

**A `keyframeAnimator` that has played out on its trigger lets a `TestApp` rest.** It stopped asking for frames from a
task a test's clock never ran, so `advance(by:)` went on drawing sixty frames a second of the end value, about six
hundred more for every ten seconds a test moved on. It now stops in the frame that draws the end, in a running app as
in a test.

**A `Text` of several lines gives up lines in a column too short for everything, as SwiftUI's does.** It kept every
line however little room there was, so a sibling with a higher `layoutPriority` got nothing beside it. Offered fewer
rows, a text now takes them, down to one (or the lines `lineLimit(2...)` or `reservesSpace:` keep), its last line
truncated, and `.fixedSize(horizontal: false, vertical: true)` still keeps them all.

**A file panel no longer opens on a folder that has gone.** Presented again, a panel opens on the folder of the last
choice made in it; once that folder had been deleted or moved, it opened there all the same, saying the folder
can't be opened. It now opens where it first did, as a panel with a `fileDialogCustomizationID` already did.

**A save panel asks before saving under the name of a link that leads nowhere.** Such a name looked free, so the
panel chose it without asking to replace it, and New Folder and saving several files offered it too; it is now taken,
as a file's name is.

**A file panel says why a folder it cannot read shows nothing, in the column view too.** A folder that could not be
read (no permission, or gone since it was listed) had a column saying "This folder is empty.", and once a column or
the list's outline had looked into it, opening it said the same, rather than that it can't be opened, and why.

**A disabled control looks disabled under the `Terminal` palette before the terminal reports its colours.** Its grey
can't be mixed until then, and on a host that never reports them, such as GNU screen, it came out as the plain
foreground, so a disabled button or text field looked enabled. It is drawn faint there, as on a terminal with no
colour.

**A disabled `TabView` looks disabled.** At any colour depth it drew exactly as an enabled one without the focus: its
strip greys only a tab disabled on its own. It is drawn faint at every depth now, as a disabled `List` or `Table` is.

**A disabled `List` or `Table` looks disabled.** At any colour depth it drew exactly as an enabled one without the
focus; only a terminal with no colour, or Differentiate Without Color, showed it faint. It is drawn faint at every
depth now.

**A focus held still shows on a checked checkbox, a switch that is on, a link and a radio group.** With
`TUI_BREATHING=0`, the View menu's Breathing Focus turned off or `.focusBreathing(false)`, the focus sits at the
bright end of its breath, which is the colour those controls rest in, so nothing showed which one had it. Their label
is now drawn in reverse video while they have the focus, as it is under Differentiate Without Color, and likewise under
the `Terminal` palette before the terminal reports its colours, where the breath can't move. A link inside a
`Text` does the same, and now also shows its focus on a terminal with no colour, where it showed none.

**A list or table whose last rows go from under its focused row moves the focus to the new last row.** It was left
past the end, where no row showed it and Space, Return and Delete did nothing until an arrow key brought it back.

**Return selects a leaf of a hierarchical `List`.** It opens and closes a branch, and on a leaf did nothing; it now
selects the leaf, as Space does and as Return does in a flat list. A `primaryAction` the app gives still takes Return.

**A list's or table's focused row stays focused when the rows change.** A row inserted or removed above it, or a
sort, left the focus where it was, on whichever row took that place, so Space, Return or Delete acted on a row you
never moved to: always at the top of a list, and anywhere for a change between the top row on screen and the focused
row. The focus now follows its row. When the focused row itself goes, the row after it takes the focus, as before.

**⌃\\ asks to quit in a `TestApp`, as in a running app.** The user's quit key did nothing in a test, so a test of an
app's quit confirmation could not press it. It asks first, and a second ⌃\\ quits, which `hasRequestedQuit` reports.

**F2 under the list of shortcuts leaves the settings panel up.** With F1's list over the panel, F2 closed the panel
out of sight, and taking the list down then showed the page. F2 does nothing while the list is up, as it does over the
page.

**A menu's item that removes the view its menu hangs from leaves the focus beside it.** Choosing Delete from a row's
`.contextMenu`, or an item of a pop-up `Menu` that hides the `Menu` itself, sent the focus to the first control on the
screen. It now goes to the next control, or the one before where there's none after, as when a focused control removes
itself.

**A shortcut works in the menu bar's F10 mode, and ⌃Q quits there.** With the titles lit by F10 and every menu closed,
any key left the mode and was spent on leaving it, so a command's shortcut, a page's, and the quit key did nothing.
A Control chord now leaves the mode and then goes on, as it goes past an open menu. A bare key is still spent on
leaving.

**`KeyboardShortcut.isDeliverableInTerminal` answers `false` for the chords a terminal sends as another key.** It said
`true` for Control with Shift (⌘⇧S under `.commandKey(.control)`, which arrives as ⌃S and fires ⌃S's binding), with a
digit or most punctuation (⌘1, which a legacy encoding sends as a plain 1, and ⌃, which it cannot send at all), for
Control or Shift on Return, Tab, Escape, Backspace and space, and for Shift on a character that isn't a letter. Each of
those now answers `false`, as Ctrl-H and Ctrl-4 already did. Shift-Tab, Option chords and the arrow, paging and
function keys still answer `true`.

**`Settings { SettingsView() }` shows its tab view's tabs as the settings panel's own.** Where the tab view was in the
body of a view of the app's own, SwiftUI's documented way to write settings, the panel showed one tab named after the
app with a second tab strip inside it; only a `TabView` written directly in the scene gave its tabs to the panel. The
panel now looks through such views, and through modifiers on the tab view, which apply to each tab's content, and the
view's `@State` is kept while the panel is up.

**Settings… shows F2 where the terminal can't send the Settings key.** Without the kitty keyboard protocol, the menu
bar's Settings… and F1's list of shortcuts named the `Settings` scene's key even where it couldn't arrive, such as ⌘H
under the default command key, which a terminal sends as Backspace. Both now name the key only where it can arrive, by
`KeyboardShortcut.isDeliverableInTerminal`, and show F2, the settings panel's own key, instead.

**An animation repeated an even number of times with `autoreverses` ends at the value the change set.** After
`.repeatCount(2, autoreverses: true)` played out and back, the view stayed where the last pass left it, at the value
before the change, for good, and a view inserted under one was never seen at all. It now snaps to the new value once the
passes have played, as SwiftUI's does.

**`.zIndex` orders the children of a `VStack`, an `HStack`, a `Grid` and a `Layout`, not only a `ZStack`'s.** A
view raised with `.zIndex(1)` was drawn under a later sibling an `.offset` or a negative padding moved onto it, and the
click there went to the sibling. It now stays on top and takes the clicks where it is drawn, as in SwiftUI. The lazy
stacks still draw their rows in order.

**`.truncationMode(.middle)` fills its width with wide text.** A cut that could not split a CJK character or an
emoji at the start's half left that cell blank, so `日本語テキスト` in seven cells drew `日…ト`; the spare cell now goes
to the end, `日…スト`.

**A `Label` whose title wraps keeps its icon beside the title's first line.** The default style centred the icon on
the whole title, so a title of three lines had its icon beside the second. It now lines the icon's middle up with
the middle of the title's first line, as SwiftUI does, which also keeps a one-line title at a tall icon's middle.

**A word longer than its line breaks across lines, as SwiftUI's `Text` does.** A long URL, path or identifier in a
narrow `Text`, multi-line `Table` cell or tooltip was put on a line of its own and cut there with an ellipsis, losing
the rest of the word even with rows to spare; it now breaks between characters (never inside a character with
combining marks) and is truncated only when it runs out of lines, as with `.lineLimit(1)`. A `.sizeDependent` text
still prefers a narrower spelling to breaking a word.

**The environment variables an app's man page lists are written for the person running it.** Each says, in plain
words, what it does to the screen, the keys or the mouse, its values, its default, and an example where one helps, and
they're grouped as that person looks for them: colour and appearance, motion, keyboard and mouse, text and language,
screen size and printed output, links and notifications, terminal quirks, saved settings and troubleshooting. The
end-user section from `swift run tui-environment-docs`, `TUIEnvironmentVariables.manPageSection` and `markdownSection`
now ends with what the person's terminal, tmux or ssh sets, such as `TERM_PROGRAM`, `TMUX` and `SSH_CONNECTION`.
`TUI_SCROLL_OUTPUT=0`, the way out for a terminal that gets scroll regions wrong, is documented for them too.
`TUIEnvironmentVariable.Topic`'s cases are the new groups, so code that switched over the old ones (`colour`,
`accessibility`, `behaviour`) needs the new names; regenerate a committed man page to pick up the text.

**Shift+Tab walks up through a `LazyVStack` in a `ScrollView`, scrolling each row in.** From the row it had just
scrolled in at the top, it went on to the control before the scroll view (or, with none, to the scroll view and then
the bottom of the window), so the rows above could be reached only by scrolling first. Tab downwards was unaffected.

**The scroll bar's arrow under the pointer lights as the bar arrives.** A bar drawn over the content appears on the
frame after the pointer comes over the view, and an arrow it put under a pointer that had not moved stayed unlit until
the pointer moved again. A frame that slides a control under a resting pointer, or off it, is now followed by the frame
that draws what that changed.

**A scroll view with `.scrollIndicatorPlacement(_:)` or `.scrollIndicators(_:)` written on it keeps its rows whole
in a `TabView`.** Under a header in a column, a row short of fitting, its bar took a column out of its rows ("row 10"
wrapped onto two lines), where the same placement set higher up did not: a modifier that only sets an environment
value hid from the column that the scroll view takes all the room it is offered.

**`Dialog.doubleLine(title:…)` and `Dialog.heavy(title:…)` are gone.** They were `Dialog(title:borderStyle:)` with
two of its seven border styles filled in; write `Dialog(title: "…", borderStyle: .doubleLine) { … }` instead.

**A custom `Layout` places a subview at a `CellPoint`, as SwiftUI's places one at a `CGPoint`.**
`LayoutSubview.place(at:anchor:proposal:)` no longer takes an `(x:y:)` tuple beside the `CellPoint`; write
`subview.place(at: CellPoint(x: x, y: y), proposal: …)`, or pass a `CellRect`'s `origin` as it is.

**A `Tab` takes swipe actions.** `swipeActions(edge:allowsFullSwipe:content:)` on a tab, as SwiftUI spells it, gives
its row in a `.sidebarAdaptable` sidebar the buttons a list row's swipe actions give it, revealed from the keyboard
(⇧→ and ⇧←) or a trackpad's sideways swipe in the same way. A tab bar has no rows to swipe and shows none.

**On WebAssembly, a symbolic link to a folder opens as a folder in the file panels.** It listed as a file there, as
Foundation on WASI does not resolve a link's path; the listing asks the file system, which follows it.

**On WebAssembly, a document saves, and a chosen language and a diagnostics file are written.** WASI has no atomic
write, and a `FileDocument` or `ReferenceFileDocument` save, the language `LocalizationService` keeps and the first
report to `TUI_DIAGNOSTICS_FILE` each asked for one, and wrote nothing. They write in place there now, as
`@AppStorage` and `fileExporter` already did; other platforms still write atomically.

**On WebAssembly, a view tree too deep for the stack is cut short instead of corrupting memory.** The stack guard,
which stops the descent with a notice where the stack runs low, had no bounds to measure there and was off, and wasm's
stack has no guard page: a tree deeper than it wrote over the program's data. It reads the linker's bounds now. On
wasm-ld's default 64 KB stack it trips a few levels down, so link with a bigger one (`-z stack-size=16777216`, as
`Tools/Web/build.sh` does).

**A customized toolbar's saved record reads without its list of shown items.** A writer that leaves out an empty
`shown` field no longer makes the whole record fail to decode, which used to lose the person's order of the items too.

**A settings file that a later TUI wrote is read, and is no longer wiped by the next save.** `settings.json` and
Linux's `UserDefaults.json` hold each key's value as base64 JSON. If any value in the file was something else, such as
one a later release might keep another way, the whole file read as empty, so every setting showed its default. The
next save then rewrote the file with only the keys this app had changed. Now each key that reads is read, and a save
leaves every other key as it was.

**On macOS, settings an earlier TUI saved in `UserDefaults` are read again.** Until 2026-10-14 TUI kept every
`@AppStorage` value there as its JSON encoding: by default from 2026-06-29, and in 0.6.0 and earlier for an app that
named `UserDefaultsStorage`. Since then a `Bool`, a number, a string or a raw value has been kept as itself, as SwiftUI
keeps it, and such a value saved earlier read as absent, so it showed its default. It is now read from its JSON. It
stays as it is until the next write, which keeps the value as itself.

**Typing in a `TextField(value:format:)` after Return goes on after the value.** Return, or leaving the field, writes
what was typed back formatted, "1234" as "1,234", and the caret stayed where it had been in the shorter text, so the
next digit went into the middle of the number. The caret now goes to the end of the text a commit rewrites.

**Return in a `TextField(value:format:)` with no `onSubmit` reaches the default button.** Its own commit of what
was typed counted as a submit action, so the field always kept Return, and in a dialog the button marked
`.keyboardShortcut(.defaultAction)` never heard it. Return now writes the value back and goes on to the button, as it
does from any field with no `onSubmit`, and the button reads the value just typed.

**Text fields and editors keep the accents, joiners and variation selectors typed after a character.** A terminal
sends what a keyboard, an input method or the emoji picker types a Unicode scalar at a time, and `TextField`,
`SecureField` and `TextEditor` dropped every scalar that was a mark or a format character on its own: 👨‍👩‍👧 went in
as 👨👩👧, ❤️ lost its emoji form, a Thai tone mark or a Persian zero-width non-joiner went missing, and an accent
typed decomposed vanished. They now type anything but a control character, as a paste always has.

**A tab keeps its state while another tab is shown.** Switching to another tab and back started the first tab's
content over: a counter's `@State` was back at zero, and a `NavigationStack` in it had lost the screen it had pushed.
A hidden tab's state is now kept, as SwiftUI's tab view keeps it and as `TabView`'s documentation said.

**The keyboard reaches a split view, a navigation stack or a `.focusSection` inside a sheet, an alert or a
popover.** Each makes focus sections of its own, and inside a presentation those were treated as the page's: Tab
never reached a `NavigationSplitView`'s columns or a `.focusSection`'s controls in a sheet, a screen pushed in a sheet
left the focus on the sheet's resize stop, Escape there closed the sheet instead of going back, and the key handlers
and keyboard shortcuts in those sections did nothing. They are now the presentation's: Tab goes round them with the
presentation's own controls, their keys work while it is up, Escape goes back before it closes the sheet, and
dismissing the sheet from one returns the focus to the control that opened it.

**A `NavigationStack` bound to a typed path shows the screens that are not values of its type.** A
`navigationDestination(isPresented:)` or `(item:)` screen, or a `NavigationLink` with a view for its destination, was
written into the binding and dropped there: the screen never came up, and the flag that asked for it went straight
back to `false`. The stack now keeps such a screen itself, over the values it was pushed on, as SwiftUI does; taking
one of those values off the binding takes it off too.

**A WebAssembly program no longer stops where TUI's resource bundle isn't at its build machine's path.** It looks
for `TUI_TUIStrings.resources` beside the program, as every other platform does, and reads TUI's own words in English
where it isn't there. `Tools/Web/build.sh` serves it beside the program. An app's own resources are still its own
`Bundle.module`'s to find.

**Scroll bars appear over the content while the pointer is over it, instead of in a column of their own.**
`.overContent` is now the default `scrollIndicatorPlacement`: a `ScrollView`, `List`, `Table` or `TextEditor` whose
content overflows draws its bar (or its "N more" lines) over the content's edge while the pointer is over it, and
nothing when it isn't, so the content keeps the whole width. While the view holds the focus the bar moves beside the
content, into a column of its own, as before, so a keyboard user still sees where they are without it covering
anything. A scroller that can never hold the focus, such as a tall menu's, keeps its bar beside its rows, so a keyboard
user still sees there is more. To keep the old layout, a column always reserved for the bar, write
`.scrollIndicatorPlacement(.besideContent)` at the top of the app. `scrollIndicatorsFlash` lights only indicators that
are drawn, so under the new default a flash shows nothing until the pointer or the focus brings them.

**A `MeshGradient` written with control points draws on WebAssembly.** One made with `bezierPoints:` stopped the
program on the first frame that drew it, as did any mesh 32 or more vertices across: the slots its animation
keeps were numbered for a 64-bit `Int`. Other platforms are unchanged.

**Repeating animations repeat on WebAssembly.** `repeatCount(_:autoreverses:)` and `repeatForever(autoreverses:)`
stopped at the end of their first pass there, and a spring ended a hair short of its target, because a cap meant
for a 64-bit `Int` came out as zero in a 32-bit one. Other platforms are unchanged.

**`UserDefaultsStorage` exists on WebAssembly.** It was declared for Apple platforms and Linux only, so an app that
named it did not compile for `wasm32-unknown-wasip1`. There it is Linux's: a JSON file per suite in the app's
configuration directory.

**Scrolling sends far fewer bytes.** Where most of the rows on screen moved, as when a list or scroll view scrolls,
TUI now has the terminal move them with a scroll region and writes only what the move exposed and what it got wrong,
rather than rewriting every row. Over the `Stress` sessions that is about 30% fewer bytes, and a wheel notch over
rows of dissimilar text sends about a tenth of what it did. What is on screen is the same. `TUI_SCROLL_OUTPUT=off`
restores the old output, should a terminal get scroll regions wrong.

**Scrolling a `List` or `Table` that isn't focused no longer keeps a row's size it shouldn't.** The wheel, or a
key, over such a list between frames draws the rows past the last one on screen to learn how far it can scroll. When
the frame before had kept the list from its cache, those rows were measured against the wrong frame's record of what
they read, so a row whose size depended on the time or an animation had that size kept as if it never changed, and a
debug build stopped on an assertion. Nothing is cached between frames now.

**`TestApp` counts the same on every machine.** A running app times its views and keeps more of those it finds slow;
`TestApp` did too, so a test counting how often a body ran or a view was drawn could pass on a fast machine and fail
on a slow or busy one. It now times nothing. Apps are unchanged.

**A picture from a file is kept at the size it's drawn, not the size it is.** A 1,024-pixel picture drawn four cells
wide kept all four megabytes of it in memory; it is now decoded at a power-of-two fraction of its size for its box (on
macOS straight to that size, so the decode's peak falls too), and decoded again when it's drawn larger or much
smaller. The image cache keeps each size under its own key. Layout is unchanged, since a picture is still laid out at
its own size, read from the file's header; glyph output can shift slightly where a picture is now drawn from fewer
pixels. A measure no longer decodes a file at all.

**Fourteen underscored types are no longer public.** `_AlignmentGuideView`, `_BackgroundStopsAtContent`,
`_ContainerValueView`, `_LayoutCore`, `_LayoutValueView`, `_MemoizedRow`, `_OutlineRow`, `_RowEditRestrictionView`,
`_StyleFillBlock`, `_SwipeActionsView`, `_TaggedView`, `_ValueMemoWrapping`, `_ValueScopedTransactionView` and
`_ZIndexView` were TUI's own plumbing, public by accident; the modifiers that return them still do, as `some View`.
SwiftUI has none of these names, so only code that spelled one out notices.

**`ForEach` tells ids apart by their value, not their description.** Two distinct ids that print alike (two `Date`s
within one second) used to share one row identity, so the second row read the first's `@State`, focus and memo. A
row is now keyed by its id's description followed by its hash value, unless the id is a `String`, an integer, a
`UUID`, a `Bool` or a `Character`, whose keys are unchanged; `.id(_:)` and scroll targets are keyed the same way.

**A pop to the root clears `navigationDestination(isPresented:)`'s flag.** A destination written on a pushed screen
used to keep its flag (or its `item:`) set when a breadcrumb or the app's path took the user back past that screen,
and the next visit to it pushed the destination straight back on. The stack now sets the binding back to `false`
(or `nil`) whatever route the screen left by, as SwiftUI does.

**A column header and a tab title draw their Markdown styles.** `TableColumn("**Name** *x*", value: \.name)` draws its
italic, as `Text` does, where it used to draw only the words; so does `Tab("*Inbox*", value: 1) { … }`. A tab with a
symbol or a picture still draws its words plain, and a header too narrow for its whole title cuts the plain words.

**Disappear, appear and scale symbol effects show.** `.symbolEffect(.disappear, isActive:)` now fades the symbol out
as it becomes active, and in as it stops, rather than blanking it at once; `.appear` fades it in as it becomes active;
`.scale` blinks it as it starts and stops, a glyph not being something a terminal can draw larger. macOS only, as the
symbol effects are.

**Rows fade in in lazy stacks, lists and tables.** Under `withAnimation`, a row a `ForEach`, an `if`/`else` or a
`switch` puts into a `LazyVStack`, a `LazyHStack`, a `List` or a `Table` now fades in where it lands, as it already did
in an eager stack, and a lazy stack's row with a `.transition` of its own plays it on the way out. A row that only
scrolls into view, or that a removal above it brings into view, is drawn as it is.

**A picture in a tab's label draws, and the image cache's `0` no longer decodes every frame.** A label of your own
(`Tab(value:content:label:)`) holding an `Image` drew its placeholder for good: the strip draws labels as measures,
which never started the picture's load. And with `TUI_IMAGE_CACHE_SIZE=0` a small picture laid out by a measure was
decoded again on every frame; the Example's Tab Views page peaked at around 200 MB instead of 75. A view now keeps
what its measure decoded when the cache doesn't, so `0` costs only the sharing between views.

**Keys read right in ASCII-only text.** With `TUI_PLAIN_TEXT=transliterate` the status bar's keys and any text naming
a key are spelled before layout: `⌃Q` as `^Q`, and the other modifiers and the keys that type nothing by name, `⌥F` as
`Alt-F`, `⇧⇥` as `Shift-Tab`. They used to come out blank, so the quit hint read ` Q quit`. With `TUI_PLAIN_TEXT=1`,
or a locale naming a character set other than UTF-8, the keys are spelled so too, and nothing else is: the rest of the
text is still folded to ASCII in the cells it was laid out in, which had no room for `Alt-` in the one cell `⌥` takes.

**Your app can run in a browser, and the browser demo takes settings.** `Tools/Web/build.sh --product NAME
--package-path DIR` builds any executable for the WebAssembly page, not only the Example, and the new article "Running
Your App in a Browser" covers what works there, the commands, publishing on GitHub Pages and the download's size. The
page now offers settings before *Run*: colours, reduced motion, ASCII-only text, arrow-key focus and, for the Example,
the page to open on and the language. The address keeps them, so a link opens the same configuration. The Example
opens on the page `TUI_EXAMPLE_PAGE` names, as `--page` already did.

**Focusable controls take far less memory.** A control's default focus id is its identity path, which
wrote each view's type in full, and a view's type names every view nested inside it: tens of kilobytes for a control
a few dozen views deep, kept for as long as the control is and hashed every frame. `ViewIdentity.path` now writes a
generic type's arguments as a 16-digit digest of its whole name (`ModifiedView<9f3a…>`), the same in every run. The
Example's peak memory over a tour of its pages fell from 82 to 69 MB, and its CPU time by nearly 4%.

**A menu bar costs a frame a quarter of what it did.** Every frame of an app with commands draws each
closed menu's items for the keyboard shortcuts they register, and throws the drawing away. Each row was measured
first, and each `Picker` among them (the display commands' palette, border and control style pickers) resolved its
options and drew every label, though a picker registers no shortcut. Neither happens now: a frame of an inbox under a
menu bar costs 30% less, and the menu bar's share of it fell from 35% to 12%.

**Documentation for readers who have never used SwiftUI.** The "New to SwiftUI" article explains views as values,
`body`, `some View`, view builders, modifiers and their order, `@State`, bindings, `@Observable`, the environment,
identity, focus and keys, each with an example to run. Getting Started, Building Your First App and the landing page
link to it. Coming from Bubble Tea maps Bubble Tea's model, messages, commands, Lip Gloss and Bubbles onto TUI, with
the same small app in both, Coming from Ratatui does the same for Ratatui's loop, layout constraints and widgets, and
Coming from Textual for Textual's widget tree, reactive attributes, messages and CSS, and Coming from Ink for Ink's
components, hooks and flexbox.

**`listRowInsets` written twice on a row: the inner one wins, as in SwiftUI.** The two added up, so a row given a
default and an override closer in got both. The inner statement now replaces the outer on the edges both name; an
edge only one names keeps its inset, and an inner `nil` sets the default on every edge.

**An edit a text binding refuses leaves the caret where it was.** A binding whose setter keeps the old text (a
digits-only field handed a letter) kept the text, but the caret moved as if the edit had been made, so the next
Delete or Backspace acted in the wrong place. In `TextField`, `SecureField` and `TextEditor`.

**`.disabled(false)` no longer re-enables a control already disabled.** `Button`, `Toggle`, `Slider`, `Stepper`,
`Picker`, `DatePicker`, radio buttons, `List`, `Table` and `ScrollView` each have a `disabled(_:)` of their own, and
the last call won: `.disabled(true).disabled(false)` was enabled. Each adds now, as SwiftUI's modifier does and the
text controls' already did.

**A focused, empty `SecureField` with a wide prompt keeps its width.** The prompt is drawn unmasked but was measured
as bullets, one cell a character, so each wide character in it pushed the field a cell wider and cut off its closing
cap.

**The graphical `DatePicker` lines up in Japanese and Chinese.** Its weekday initials and month title were cut and
padded in characters, so a two-cell initial made each weekday column four cells over a grid of three, the title
pushed its ▶ past the edge, and every Chinese initial read 周. They are measured in cells now, and where the cut
weekday names do not tell the days apart the very short ones are drawn.

**Typing a `DatePicker` component changes only that component.** Each digit was applied to the date the previous one
had written, so the partial values re-clamped the rest: typing the year 2027 in a range starting 15 March 2020 gave
15 March 2027, and typing 2024 over 29 February gave the 28th. Each digit is now applied to the date as it was before
the first.

**A click on another `DatePicker` component starts typing afresh there.** The digits half-typed into the component
left behind were kept, so the next digit was appended to them: "2" into the year, a click on the month and "5"
set the month to 25, clamped to 12.

**Two adaptive `GridItem`s fit the room they are given.** The gap between their two groups of columns was never set
aside, so the columns came to a cell more than the grid's width and the last one was cut.

**A `ZStackLayout` is as flexible as its layers.** It reported a rigid size whatever its layers were, so a filling
layer (a `Color`) could not share a row's slack with its siblings as it does in a `ZStack`.

**An `HStackLayout` row keeps a wrapped text's lines.** A subview given less than its ideal width was placed at the
narrower width but its one-line height, so a text that wrapped there lost every line after the first. It is
measured again at the width it gets, as in an `HStack`.

**`Divider(character:)` with a wide glyph draws a rule of the width it is given.** An ideograph or an emoji drew a
horizontal rule twice as wide as offered, and in a row a vertical rule two cells wide where the divider had said it
was one, over its neighbour. A glyph that takes no cell now draws the axis's own rule.

**A `scrollTo` made as a keyboard glide lands is the app's own.** It replaced the glide's parked landing but kept
its landing mark, so it was sought again by position and jumped to, whatever animation it was made in.

**Select-all and a range leave `.selectionDisabled()` rows out.** ⌃A, Shift with an arrow, Home or End, a Shift-click
and the extend mode selected every row they covered in a multi-selection `List` or `Table`, the locked ones
included, though a click or Return on such a row selected nothing. They skip it now, as SwiftUI's do.

**⌃R picks a row up in a refreshable list.** `.refreshable` took every ⌃R, ahead of the focused control, so a
reorderable `List` or `Table` (or a `.draggable` view) inside one could never pick a row up from the keyboard: the
refresh ran instead. The focused control now has the key first, and the refresh runs when it lets the key go.

**A palette's search index is built without holding up other palettes' lookups.** Building one held the
store's lock, so converting a picture with any other palette, on any thread, waited for it.

**Choosing a format in the save panel no longer keeps a trailing space before the extension.** "report "
saved as Markdown was `report .md`.

**`openDocument(at:)` no longer waits forever when Save As interrupts it.** Behind a save panel opened for
its unsaved changes, it never returned if Save As, or another save, took the panel over; it now throws
`CancellationError`.

**`Spring(duration: 0)` arrives at once.** Its `value(target:time:)` was NaN, and a negative duration
never moved.

**A root title that changes while screens are pushed keeps the breadcrumb trail.** The crumbs between
the root and the screen on top turned into "…".

**A pushed screen keeps its `@State` while another is pushed over it.** It came back reset, or with the
state of the screen that had covered it, and a screen pushed over another of its type started with that one's state.
The same in a collapsed split view's linked screens.

**A NaN or infinite fraction no longer traps.** `.presentationDetents([.fraction(x)])` and
`.scrollFollowMargin(.fraction(x))` with `x` NaN (a 0 / 0 ratio), infinite or huge crashed; the detent now resolves
within the screen and the margin to none.

**An app that has run leaves ⌃C, `kill` and ⌃Z working** (macOS). The signals it watched stayed ignored
after it stopped, for the rest of the process and anything it launched.

**Modifiers on a `Form` row keep all their settings.** On a row in a form, `.onContinuousHover` reported
whole-cell locations, `.task(name:)` lost its name, a key-titled `.alert` stopped following a subtree's `\.locale`,
and a sheet ignored its size classes.

**A JSON-file `@AppStorage` store no longer reverts another instance's newer value.** A flush wrote back
every key the instance had ever written, so after a second instance (another terminal tab) changed a setting, the
first one's next unrelated write put the old value back. A flush now writes only what changed since the last one.

**F2 opens a settings panel in every app, with or without a menu bar.** Its tabs are the app's `Settings` scene first
(a `TabView`'s `Tab`s one each, any other content one tab named after the app), then TUI's View (palette, border style,
control style) and Accessibility (the View menu's seven checks), after a divider. TUI's choices override the system,
the `TUI_*` variables and the scene's modifiers for the run, are never saved, and are the menu bar's own, so the two
agree. ⌃, opens it too where the terminal sends it (the kitty keyboard protocol), as `openSettings`, `SettingsLink` and
the menu bar's Settings… do, now in every app. An app's own binding on F2 or ⌃, comes first;
`.settingsPanelKey(_:)` moves F2, and `.builtInSettingsTab(_:visibility:)` and `.builtInSettingsTab(_:content:)` hide or
replace TUI's tabs. F1's list names F2. TUIApp links TUIPickers and TUIForms for the panel. See "The Settings Panel" in
the KeyboardShortcuts article.

**A `Divider` among a segmented picker's options sets the groups apart.** It draws a heavier rule, `┃`, between the
segments either side, where it drew nothing; a menu-style picker still draws it as a separator.

**An animated picture plays even when the frame it is first shown in draws it twice.** A geometry owner above it (a
`coordinateSpace`, a scroll view, a matched geometry effect) that drew its subtree again in that frame, as it does when
a reader inside drew from a wrong answer, left the picture on its first frame for good. The file panels' preview met it
now and then, under load.

**An active `.symbolEffect(.disappear)` hides the symbol** (macOS). The glyph's cells are left blank while it is active,
at once, where SF Symbols draws the symbol off; it was drawn as if no effect were set.

**A `List` row's `.badge(_:)` with a modifier after it is still drawn.** `Text("Inbox").badge(5).padding()`, or with a
`.foregroundStyle` or an `.onTapGesture` after the badge, drew the row with no badge; only environment writes were read
through. A `.badgeProminence(_:)` written around such a modifier reaches the badge, as SwiftUI's does.

**`.onAppear`, `.onDisappear`, `.task`, `.onChange`, the gestures and `.keyboardShortcut` on several views leave them
side by side.** `HStack { Group { a; b }.onAppear { … } }` drew `a` over `b`, and a `GridRow` carrying one of them left
the grid's columns; now the members reach the stack or grid one by one, as SwiftUI's do, and the lifecycle actions still
run once for the group (a `ForEach` of fifty rows with a `.task` starts one task). A gesture is each member's, and a
shortcut still goes to the first control among them.

**`TUI_ARROW_FOCUS=geometric` tries out arrow keys that go by the screen.** An experiment, off by default: an arrow the
focused control doesn't use moves to the nearest control in its direction, one overlapping the focused control's
columns (or rows) first, then the nearer, then the earlier in Tab order; with none it stays put, at the end of a row or
the foot of a column, rather than wrapping on in Tab order.
Tab is unchanged, and arrows still stay inside the active section and a sheet. The Example's Focus page has a grid to
try it on. See `Documentation/Input and focus/Geometric arrow focus.md`. The arrows reach controls a `ScrollView` has
scrolled out of sight too, and the scroll views around one bring it into view, so a grid much larger than its scroll
view is walked with the arrows alone.

**`TUI_PLAIN_TEXT=transliterate` tries spelling text in ASCII before layout, an experiment.** For a terminal that shows
only ASCII, every `Text`, button title, table cell and header, panel title and field prompt is spelled in Latin letters
before it's measured, so `你好` is `ni hao` in six cells, where `TUI_PLAIN_TEXT=1` (and a non-UTF-8 locale) cut it to
`niha` in the four it was laid out in. So is every string the framework draws without a `Text`: tab titles and badges,
list badges and placeholders, status bar items, tooltips, navigation crumbs, a spinner's label, a stepper's read-out, a
date picker's month. Japanese is read as Japanese (`日本語` `nippon go`, on macOS), Cyrillic by BGN/PCGN (`Имя`
`Imya`), Greek by UNGEGN, emoji as short ASCII (`🙂` `:)`, `🚀` `:rocket:`). `TestApp` and `renderOnce` honour it too.
What's typed into a field keeps its own characters. Off unless named, and free when off; the folding at output stays
for everything else. See `Documentation/Historical/Text, editing and the clipboard/ASCII
transliteration before layout.md`.

**Every menu bar's View menu turns the accessibility and display preferences on and off.** Differentiate Without Color,
Reduce Motion, Reduce Transparency, Increase Contrast, Breathing Focus, Spell Out Keys and Focus Follows Pointer, each a
check showing whether it is on. A choice there wins over the system's setting, the `TUI_*` variable and the app's own
modifiers (`.reduceMotion(_:)` and the like) until the app quits, and isn't saved. They are TUI's default commands in a
placement of their own, `CommandGroupPlacement.accessibility`, which `CommandGroup(replacing: .accessibility) {}` or
`commandsRemoved()` takes away. An app with no commands has no menu bar, and so no View menu.

**The async `KittyGraphics.withSupport(_:compression:operation:)` runs its operation on the caller's actor.** It is
`nonisolated(nonsending)`, and its `isolation:` parameter is gone; a call with a trailing closure compiles as before. It
was the cause of two of Swift 6.4's deprecation warnings, which now has none.

**`TUI_DEBUG_FOCUS` no longer writes to a fixed `/tmp/tui-debug.log`.** It writes to the file `TUI_DIAGNOSTICS_FILE`
names, else to `tui-debug-<user>.log` in the temporary directory, so people sharing a machine don't share one log.

**On Linux, `UserDefaultsStorage` keeps its file with the app's other settings.** It was
`$XDG_DATA_HOME/<app>/UserDefaults.json` (else `~/.local/share/<app>/…`), while `@AppStorage`'s default store was in
the configuration directory. It is now `UserDefaults.json` (or `UserDefaults-<suite>.json`) in
`$XDG_CONFIG_HOME/<app>` (else `~/.config/<app>`), where the XDG specification puts settings, beside `settings.json`,
and `TUI_CONFIG_DIR` moves it with them. Nothing is migrated: to keep values saved before, move the file from
`~/.local/share/<app>/` to `~/.config/<app>/`. TUI no longer reads `XDG_DATA_HOME`.

**`@SceneStorage` is kept per terminal session, falling back to the last saved.** Each value has a copy for the
terminal window, tab or pane the app runs in (a tmux pane, `TERM_SESSION_ID`, `ITERM_SESSION_ID`, `KITTY_WINDOW_ID`,
`WEZTERM_PANE`, `WT_SESSION` and the like) and a copy last saved from any session. A read takes the session's copy, else
the last saved, else the default. Running the app again in the same window puts back where it was there, two windows
running it at once no longer overwrite each other, and a new window starts from the last saved. Without a session, as
over a plain ssh connection, it works as before. A store keeps each session for 30 days after its last write, however
many there are. See `Documentation/Historical/State and dynamic properties/Scene storage per terminal session.md`.

**`@SceneStorage` uses the store `defaultAppStorage(_:)` sets, as `@AppStorage` does.** It used the process's default
store whatever the environment said, so in `TestApp` it wrote your real preferences where `@AppStorage` stayed in
memory.

**Differentiate without colour now changes how TUI's controls draw.** With macOS's setting on (when you're at the
machine the app runs on) or `TUI_DIFFERENTIATE_WITHOUT_COLOR=1`, the controls say their state as they do on a terminal
without colour, over their colours: the focus in reverse video, a disabled control faint, a `Table`'s selected rows
marked `●`, and a radio button's `●` only on the selected option. Off by default.

**A graphical `DatePicker` draws today in bold.** It was told apart by the accent colour alone, a difference of hue that
colour-vision deficiency loses and that a terminal without colour doesn't draw at all.

**A standard menu whose every group is replaced with nothing leaves the menu bar.** `CommandGroup(replacing: .help) {}`
left Help's title in the bar over an empty menu, and an empty group between two others drew a second separator. As
on macOS, where replacing each of File's groups with nothing takes File away, a declaration whose views make no row
(empty content, or an `if` that is false) now counts as nothing. A `CommandMenu` is still a menu even empty, as there.

**A disabled control stays visibly disabled in Warp's light theme.** Warp draws faint (SGR 2) darker there rather than
fainter, and its black default foreground not at all, so at no colour a disabled control looked enabled. On Warp with
a light background, disabled is now faint and italic, for a control at no colour and for a row under
`.selectionDisabled(_:)` at any depth. So is a text field's prompt at no colour, which faint alone told from text
somebody typed. Every other host, and Warp in a dark theme, draws exactly what it did.

**`TUI_TEXT_CURSOR_FOLLOWS_FOCUS=1` tries out the terminal's own text cursor on the focused control.** An experiment,
off by default, for judging what screen readers, braille displays and magnifiers make of it: after each frame the
terminal's text cursor (not the mouse pointer, which `TUI_FOCUS_FOLLOWS_POINTER` is about) goes to the focused control's
first cell (a text field's insertion point, as before) and is shown there; `hidden` puts it there and keeps it hidden.
See `Documentation/Input and focus/Text cursor follows focus (proof of concept).md`.

**The focus can follow the mouse pointer.** With `TUI_FOCUS_FOLLOWS_POINTER=1`, or the app's
`Scene.focusFollowsPointer()`, the control the pointer moves onto takes the focus, as a click there would, without
pressing it. A resting pointer takes nothing back from the keyboard; its next move does. A text field you've typed in
keeps the focus until a click or the keyboard moves it; while a sheet, an alert or a popover is up the pointer moves the
focus only within it, and while a menu is open, not at all. Off by default: it has the terminal report every move.

**`TUI_BREATHING=0` holds every focus indication still.** The control that has the keyboard is picked out by colour
and bold alone, rather than breathing or blinking; the text cursor still blinks. An app can do the same with
`Scene.focusBreathing(false)`, which can't undo the person's `0`. Reduce Motion still leaves the breath alone.

**A notification can also be posted on the desktop, through the terminal.** `post(_:desktop:)` takes
`NotificationDesktopDelivery.always`, or `.whenInactive` for only while the terminal's window doesn't have the focus.
It sends the message as `OSC 9` with the frame that draws the toast, to the terminals that post one (Ghostty and iTerm2,
or any terminal under `TUI_NOTIFICATIONS=1`). Where the terminal posts none, the machine posts it itself — `osascript`
on macOS, `notify-send` on a Linux desktop — but only when TUI can tell you're at this machine, never over ssh; one
route or the other, never both. `TUI_SYSTEM_NOTIFICATIONS=0` turns that off, and `1` turns it on where TUI can't tell.
Unlike `requestAttention(_:)`, it never rings the bell instead. It is one-way: the desktop notification has no buttons,
and nothing reports whether the person saw it.

**Notifications can carry buttons, and the keyboard reaches them.** `post(_:actions:)` takes `NotificationAction`s, each
a title, an optional `ButtonRole` and an action; choosing one runs it and dismisses the toast. F6 moves the focus to the
newest toast with a button, F6 again to the next older one, and past the oldest back where it was. Escape dismisses the
toast holding the focus, and Tab reaches toasts after the page. The status bar shows "F6 notification" while a toast has
a button. A toast does not fade while its button has the focus. A toast posted with `duration: nil` and no actions gets a
Close button.

**A notification can go above or below sheets, alerts and dialogs.** `post(_:layer:)` takes `.abovePresentations`, drawn
over anything presented with its buttons reachable by F6 while it's up (Escape still closes the sheet unless the toast
has the focus), or `.belowPresentations`, drawn under it with its buttons out of reach and its timer stopped until it
closes. Without one, a post through `NotificationService.current` goes above; one through a view's
`@Environment(\.notificationService)` belongs to that view's window, or to the sheet or alert it's in, and goes under
whatever is presented over that. A toast posted for a window that isn't in front waits for it the same way.

**A notification can draw any views.** `post(style:duration:placement:content:)` takes a `@ViewBuilder` closure in place
of a message. It is called each frame the toast is drawn, so the toast shows what its content reads now, such as a
download's progress.

**Notifications can go to any of six places, several at once.** `post(_:placement:)` takes a `NotificationPlacement`:
a corner, or the middle of the top or bottom edge. Each placement stacks its own toasts with the newest nearest its edge,
so an app can show progress at the bottom and errors at the top right. `defaultPlacement` sets where posts that name
none go (top right unless changed), `width` sets how wide toasts are, and `dismissAll(at:)` clears one placement. A
stack taller than the window shows its newest toasts that fit, and no toast is cut in half.

**A notification can stay until it is dismissed, and code can dismiss it.** `post` returns a `NotificationID`;
`dismiss(_:)` fades that toast out at once, and `dismissAll()` fades out every one. `duration: nil` keeps a toast up
until something dismisses it. While toasts are up but none is fading, TUI no longer redraws the screen four times a second.

**A notification can say what it is about.** `post("Upload failed", style: .error)` draws the toast's border and a
leading emoji: `.info` (ℹ️), `.success` (✅), `.warning` (⚠️) or `.error` (❌), the border in the palette's colour for
it. The glyph's shape means the style never rests on colour alone; a terminal that shows only ASCII gets `i`, `ok`, `!`
and `X`. `.plain`, the default, looks as toasts did. A long message now wraps as any `Text` does.

**Notifications show with no host to add.** Every scene draws the toasts `NotificationService` holds over its content,
between the window's bars and above any sheet or alert, so a post shows whatever the app's views are. A page smaller
than the window no longer moves when a toast appears. `.notificationHost(width:)` is gone: delete it from your root
view, where it would now draw every toast twice.

**A sheet can be resized and moved from the keyboard, and shows where to grab it.** A sheet's bottom and right edges
and its corner carry the grips a `.userResizable()` view draws, lit under the pointer. Tab now ends a sheet's focus
order with two more stops. On **Resize** the grips breathe, the arrows change the size as dragging the edge does (Shift
for five), and Home puts the sheet back at its own size, which also makes an open or save panel forget the size it
saved. On **Move** the border breathes, the arrows move the sheet within the screen, and Home centres it. The status bar
names the keys while either stop has the focus. A one-row sheet has only Move. Alerts and confirmation dialogs have
neither stop and no grips.

**`Self._printChanges()` and `_logChanges()` say why a body ran, as in SwiftUI.** Called in a view's `body` or a
modifier's `body(content:)`, each evaluation writes a line such as `Counter: _count changed.`, naming the `@State` written,
`@self` for a new value from the parent, `@identity` for a new view, an `@Environment` property whose value moved
(`_colorScheme`), `an @Observable property` for one the body read being written (SwiftUI names it, `\Model.count`,
through API private to SwiftUI), or `unchanged.`. It never says
`unchanged.` when it can't tell: where only something it can't compare could have changed, such as a closure or a
`Binding` in the view, it says `@self may have changed.`. The lines go to `TUI_DIAGNOSTICS_FILE`, or to stderr once the
app quits; `_logChanges()` uses the unified log on a Mac. Code that calls them now compiles.

**`.onScrollWheel { direction in … }` can decline a wheel tick.** Return `false` and the `ScrollView` or `List` behind
the view scrolls instead, so a pane that scrolls something itself can give way at its ends. `.onScrollGesture` still takes
every tick.

**`renderOnceToString(width:height:output:colorDepth:content:)` returns what `renderOnce` would print.** For a test,
a log or a table inside your own output: plain text by default, at the width and height you give, or with its escape
sequences at a colour depth you choose.

**`Path.interpolated(towards:amount:)` morphs one outline into another.** Give a custom `Shape` a progress as its
`animatableData` and return the interpolated path from `path(in:)`. Paths built the same way move point by point, control
points included; paths built differently swap at the halfway mark rather than being resampled. TUI's own; SwiftUI's `Path`
doesn't animate, and TUI's still doesn't by itself.

**OKLab and OKLCh are public on `Color`.** `Color.oklab(_:_:_:)` and `Color.oklch(_:_:_:)` make a colour from CSS's
numbers, `Color.rgbToOKLab(red:green:blue:)` and `Color.rgbToOKLCh(red:green:blue:)` go the other way, and
`color.deltaE(other)` says how different two colours look (ΔEOK: 1 is black against white, about 0.02 the least
anyone sees). They're the conversions TUI's gradients and colour mapping already used.

**`TUI_REDUCE_MOTION`, `COLUMNS` and `LINES` beat what TUI reads from the system.** `TUI_REDUCE_MOTION=0`, and `=0` on `TUI_REDUCE_TRANSPARENCY`, `TUI_DIFFERENTIATE_WITHOUT_COLOR` and `TUI_INCREASE_CONTRAST`, turns off a
machine-wide Reduce Motion, as `=1` already turned it on. `COLUMNS` and `LINES`, each on its own axis, now win over the size
the terminal reports, where they used to be only a fallback, so an export left over from a window since resized pins the size:
if a program draws at the wrong size, look there first. An in-band resize report still outranks them, so the browser page's
guest goes on following the page.

**A terminal can play an animated picture by itself, if you ask.** With `TUI_GRAPHICS_PLAYBACK=1`, the frames are handed
to the terminal after one pass, and from then on a tick costs no bytes and no wake (7,243 bytes a tick for a picture of
40 x 16 cells before). The picture still stops when nothing on screen shows it. This is off by default: Ghostty 1.4.0 and
kitty both take the commands, but nobody has yet seen them draw this way. iTerm2 3.7.6 and Warp ignore or refuse them.

**An animated picture can play under Reduce Motion.** It still shows its first frame by default, which suits chrome.
`.imageAnimationRespectsReduceMotion(false)`, on a picture or a subtree, says this one is the app's content and should
play regardless. To choose for yourself, read `\.accessibilityReduceMotion`, as in SwiftUI.

**Pictures draw in real pixels on a terminal with Sixel and no Kitty graphics.** TUI asks: no answer to its Kitty
questions and attribute 4 in the terminal's device attributes, outside tmux. Foot, mintty, mlterm and, once TUI runs on
Windows, Windows Terminal should all get pictures this way; it has only been run on iTerm2, with Kitty hidden from it.
`TUI_GRAPHICS=sixel` asks for it anywhere. A picture is sent again only for the cells that need it, so a menu opening
over one costs nothing and closing it costs what it uncovered, and at most about a megabyte a second goes out: a picture
moving faster than that keeps its last frame, or shows text characters, until it can catch up. Other terminals write the
same bytes as before, apart from one short question at startup on a terminal with no Kitty graphics.

**On Warp, a picture partly covered or clipped draws the part that shows.** Warp ignores a placement's source rectangle, so
a picture with a view over it, or scrolled partly out of sight, used to be blank until it was whole again. What is left of it
now goes as images of just those pixels, one for each rectangle of cells, kept for when they are asked for again. No other
terminal is sent a byte more.

**A view of yours doesn't run `body` on a frame where nothing it depends on changed, as in SwiftUI.** What it holds is
compared, field by field, with no `Equatable` asked of it, and the picture it drew is handed back: two sibling bodies of
50 ms beside a written leaf took 201 ms a key before this and take 1 ms. A closure or a `Binding` it holds counts as
changed only below a write. A read in `body` that nothing tracks, of a global, a plain class or the clock, now stays as it
was drawn, as in SwiftUI, and a body's side effects don't happen on a frame that serves it. If part of a screen goes
stale, `TUI_RUN_BODY_ON_EVERY_FRAME=1` runs every `body` on every frame, and `TUI_VERIFY_RENDER_MEMO=1` names the view.

**`App.run()` runs an app you made yourself.** A program that works something out before starting its app, such as from
its command line, makes the app with those values and calls `await Viewer(path: path).run()`, with no global to carry
them. See `Starting an App Yourself` in `Scenes and Quitting`.

**`maxFrameRate` counts from the start of a frame.** It counted from the end, so a frame's own time was added to the
interval: a screen taking 22 ms a frame drew 25 frames a second under a cap of 60, and a key pressed in the gap waited
for it. With a ticker keeping the program busy, key to frame on a 1,920-cell screen goes from about 42 to 24 ms, and
with a 50 ms body from 99 to 51. A program that asks for frames without pause now draws in the time it was leaving idle,
so it uses more CPU (52% to 90% on that screen). A lower `maxFrameRate` gives that back.

**`TUI_FRAME_TRACE=<path>` says what each frame was for.** One tab-separated line per frame: when it began, how long
it took, the bytes it sent, its render cache hits and misses, and what caused it. See `Keeping Your App Fast`.

**A page on keeping an app fast.** What an author can do, and how to find out which of it a screen needs:
`Keeping Your App Fast` in the documentation.

**A terminal that can only show ASCII gets the best ASCII we can give it.** Where the locale names a character
set other than UTF-8, each character goes out as ASCII in the cells it had: `é` as `e`, a box's corners as `+`, and
`你` as `ni`. This isn't a mode to choose.

**The pointer's locations have SwiftUI's types.** `DragGesture.Value` (`location`, `startLocation`: `CGPoint`;
`translation`, `velocity` and the predictions: `CGPoint` and `CGSize`), `DragGesture.minimumDistance` (`CGFloat`),
`SpatialTapGesture.Value.location`, `HoverPhase.active`, the action of `onTapGesture(count:coordinateSpace:perform:)`,
and `DragSession`, `DropSession`, `DropInfo` and `onDrop`'s locations, all measured in cells. A ported drag compiles
untouched, with new overloads `offset(_: CGSize)`, `offset(x: CGFloat, y: CGFloat)` and `position(_: CGPoint)`.
Code that wants a cell writes `CellPoint(location)`, the cell a location falls in, or `CellSize(translation)`.

**The pixel mouse.** Where a terminal can report the mouse in pixels (xterm's SGR-Pixels, `?1016`), a gesture's or a
`onContinuousHover`'s location is fractional, in cells. Measured on Ghostty 1.4.0 and iTerm2 3.7.6; asked by DECRQM of
those, of xterm.js, and of kitty, WezTerm, foot and xterm when the environment names them; every other terminal reports
whole cells as before. It is on only while such a view is on screen, or under the new `MouseSupport.subCellLocations`
for an `onMouseEvent` handler, which reads the new `MouseEvent.preciseX` and `preciseY`. Hit tests stay on whole cells.
`TUI_PIXEL_MOUSE=0` turns it off.

These notes cover the change from the single-module package (a `TUI` target plus `TUICore`, `TUIStyling`, `TUIView` and `TUIImage`, as of 1 October 2026) to current `main` (29 October 2026). The module split itself landed between 8 and 19 October. If you were already building against a commit from after 8 October, skip the parts that describe things you already have. What changed from 23 to 29 October that an existing app may notice, and is not described elsewhere, is under "Since 23 October" in the upgrade-affecting changes.

### TUIkit is now TUI

The project, its package, products and modules are renamed (25 October 2026). Every name drops the "kit": the
package `TUIkit` is `TUI`, the umbrella `import TUIkit` is `import TUI`, and each module `TUIkitX` is `TUIX`
(`TUIkitApp` is `TUIApp`, `TUIkitTables` is `TUITables`, and so on). Type names are unchanged. These notes use the
new names throughout, for the package as it was on 1 October as well.

- Change each `import TUIkit…` to `import TUI…`, and each `.product(name: "TUIkit…", …)` to
  `.product(name: "TUI…", …)`. The repository is renamed too (29 October): depend on
  `https://github.com/wadetregaskis/TUI.git`. The `package:` argument is the package's identity, which SwiftPM
  takes from that URL, so it is `"TUI"`: `.product(name: "TUI", package: "TUI")`. GitHub redirects the old URL,
  but a dependency that still names it keeps the identity `TUIkit`, and its `package:` arguments must say so.
- The trait `UnexportTUIkitSymbols` is `UnexportTUISymbols`. A dependency that names its traits
  (`traits: […]`) must use the new name.
- The resource bundle that ships beside an app is `TUI_TUIStrings.bundle`, not `TUIkit_TUIkitStrings.bundle`.
- The documentation's paths are `/documentation/tui/…`, not `/documentation/tuikit/…`.
- Every environment variable's `TUIKIT_` prefix is `TUI_` (`TUIKIT_CONFIG_DIR` is `TUI_CONFIG_DIR`, and so on), and
  so is the `TUIKIT_TEST_SUPPORT` compilation condition; the old names are not read.
- Unchanged: the folders and defaults keys where an app's settings are kept, so nothing a user saved is lost.

### `DocumentGroup`, and `FileDocument` on Linux

`DocumentGroup` is new (product `TUIDocuments`, in the umbrella), with SwiftUI's signatures: `DocumentGroup(newDocument:editor:)`
and `DocumentGroup(viewing:viewer:)`, for a `FileDocument` and a `ReferenceFileDocument`; `FileDocumentConfiguration`,
`ReferenceFileDocumentConfiguration`, `DocumentConfiguration`, and the `newDocument`, `openDocument` and `documentConfiguration`
environment values. File has New, Open…, Save and Save As…, through the file panels. A terminal has one window, so one document
is open at a time: opening or creating another replaces it, after asking Save, Don't Save or Cancel, and so does quitting.

- `FileDocument`, and the `fileExporter` forms that write one, now exist on Linux, over a `FileWrapper` of TUI's with
  Foundation's API. Remove any `#if canImport(ObjectiveC)` around them. Apple platforms keep Foundation's.
- `ReferenceFileDocument` is new, and so are the four `fileExporter` forms that write one.
- `swift run DocumentEditor` is a small text editor written with it.

### If you only need the short version

- If your target depends on the `TUI` product and writes `import TUI`, it still compiles the same framework with the same names. Nothing about the split forces a change.
- Check the "Upgrade-affecting changes" list below. The ones most likely to bite are the renamed resource bundle, the opt-in status bar and toolbars, the AppKit bridges that need `import TUIAppKit`, and the removed spellings.
- If you want a smaller app, depend on the module products you use instead of `TUI`.
- Two package traits are on by default and change how your macOS release build is linked. They are described below, with the opt-outs.

### The module split

TUI is now 32 library products. Before, there were five (`TUI`, `TUICore`, `TUIStyling`, `TUIView`, `TUIImage`).

#### The umbrella still works

- `import TUI` is the whole framework, as `import SwiftUI` is SwiftUI. The `TUI` module declares nothing itself. It re-exports every other module except `TUIAppKit`, `TUIFilePanelsAppKit` and `TUIMacros`, which you import separately.
- `import TUI` also re-exports Foundation, as `import SwiftUI` does, so a file ported from SwiftUI that names `CGRect`, `URL` or `Date` needs no `import Foundation`. The module products do not re-export it.
- Qualified names such as `TUI.Label` or `TUI.ColorPicker` still resolve, through the umbrella's re-exports. The test suite pins this for types from many of the modules.
- `TUI` is still the right default for an app. The README and the docs assume it.

#### Depending on fewer modules

- Each module an app might want alone is a library product with the module's own name. List the products you use in your target's `dependencies:` and import those modules.
- SwiftPM compiles and links the products your target lists, plus what they are built on. Your `import` lines decide only which names your files can see. A target that depends on `TUI` and imports only `TUITables` still builds and links all of TUI.
- Every app needs `TUIApp` (`App`, `Scene`, `WindowGroup`, the run loop and the terminal). Add the product of each module whose names you use.
- Each module re-exports the modules it is built on, so `import TUITables` also gives you `List`.
- Measured on a hello-world app with Swift 6.4.0, stripped, default traits: `TUI` is 9,241,968 bytes. `TUIApp` alone is 5,751,768 bytes (-37.8%), compiling 8 TUI modules instead of 25.
- If you forget a product, the compiler says `cannot find 'Table' in scope` or `value of type 'Text' has no member 'tableStyle'`, and does not name a module. The documentation has a "Which Module Provides It" page that lists every public name with its module and product.
- Mixing `TUI` with module products in one app is safe. Each module is linked once.
- If you write a library on top of TUI, depend on module products (or `TUIFoundation`), never on `TUI`. Anything in an app's graph that depends on `TUI` gives that app the whole framework.
- Do not build a `.dynamic` library product from TUI's modules while an app also links a TUI product statically. SwiftPM's own build system gives the app two copies of the shared modules. Swift Build makes them dynamic libraries the app must ship.
- Module and product names are now part of what you depend on. Before 1.0, types can move between modules, and a `Package.swift` that lists a module changes if that module is renamed or split. An app on `TUI` never sees such a change.

```swift
.executableTarget(
    name: "YourApp",
    dependencies: [
        .product(name: "TUIApp", package: "TUI"),
        .product(name: "TUITables", package: "TUI"),
    ]
)
```

```swift
import TUIApp
import TUITables
```

#### The products

Foundation and app:

- `TUI`: the umbrella. Everything below except `TUIAppKit`, `TUIFilePanelsAppKit`, `TUIMacros` and `TUITesting`.
- `TUIApp`: `App`, `Scene`, `WindowGroup` and the scene modifiers, the run loop, the terminal (POSIX only), and `renderOnce`. Re-exports `TUIChrome` and `TUIFoundation`.
- `TUIFoundation`: what everything else is built on: `View`, `Text`, stacks, `ScrollView`, `Button`, `Toggle`, `Label`, `Image(systemName:)`, layout, state, the environment, focus and rendering. It cannot run an app on its own. It re-exports `TUICore`, `TUIStyling`, `TUIView`, and two modules that have no product of their own: `TUIStrings` (localization, string tables, SF Symbols names, the resource bundle) and `TUITerminalHost` (the terminal's identity, quirks and capabilities).

Feature modules:

- `TUIBitmaps`: `Image` from a file, URL or bundle, `AsyncImage`, the `.image*` options. Re-exports `TUIImage`.
- `TUIChrome`: the `StatusBar` view, toolbars, notifications, tooltips and `.help`. `TUIApp` and `TUIPresentation` re-export it.
- `TUIColorPicker`: `ColorPicker`, `ColorPickerPanel`, `GradientEditorPanel`.
- `TUICommands`: `Commands`, `CommandMenu`, `CommandGroup` and the placements, and the menu bar they draw. Re-exports `TUIApp` and `TUIPresentation`.
- `TUICurveEditors`: the tone-curve and channel-curve editor panels.
- `TUIEffects`: transitions, content transitions, `.symbolEffect`, `.visualEffect`, `.scrollTransition`, matched geometry.
- `TUIFilePanels`: `fileImporter`, `fileExporter`, `fileMover`, the `fileDialog` modifiers, and the open and save panels. Re-exports the modules its panels are built from: `TUINavigation`, `TUIPickers`, `TUIPresentation`, `TUITables` and `TUITextInput`.
- `TUIFilePanelImages`: `fileDialogPicturePreviews()`, which previews a selected picture in the file panels. Re-exports `TUIBitmaps` and `TUIFilePanels`, and is a product of its own so that an app with file panels and no pictures carries no image decoders, and one showing pictures no file panels.
- `TUIForms`: `Form`, `LabeledContent`, `GroupBox`, `Card`, `Panel`.
- `TUIGrid`: `Grid`, `GridRow`, `LazyVGrid`, `LazyHGrid`.
- `TUILists`: `List`, `OutlineGroup`, `EditMode`, list styles and row modifiers.
- `TUIMenus`: `Menu`, `ControlGroup`, `.contextMenu`, menu styles.
- `TUINavigation`: `NavigationStack`, `NavigationPath`, `NavigationLink`, split views, the inspector.
- `TUINumericControls`: `Slider`, `Stepper`, `Gauge`, `ProgressView`.
- `TUIPickers`: `Picker`, `RadioButtonGroup`, `DatePicker`.
- `TUIPresentation`: `alert`, `confirmationDialog`, `Dialog`, `sheet`, `fullScreenCover`, `modal`.
- `TUIScenes`: the `Settings` scene (shown as a sheet) and `AlertScene`.
- `TUISearch`: `.searchable`, search tokens and scopes, `searchSuggestions`, `dismissSearch`.
- `TUITables`: `Table`, columns, rows, styles, row drag and drop. Re-exports `TUILists`.
- `TUITabs`: `TabView`, `Tab`, `TabSection`, tab styles. Re-exports `TUILists`, and `TUIPresentation`, whose sheet a tab's popover becomes in a compact size class.
- `TUITabImages`: `Tab(_:image:…)`, the tabs whose picture is an image resource named by a string. Re-exports `TUIBitmaps` and `TUITabs`, and is a product of its own so that an app showing images pays nothing for tabs, and one using tabs nothing for image decoding.
- `TUITextInput`: `TextField`, `SecureField`, `TextEditor`.

Opt-in (not in the umbrella):

- `TUIAppKit`: `Color(nsColor:)`, `NSColor(_:)` and `Image(nsImage:)`, and compiled asset catalogue reading. Apple platforms only; empty elsewhere.
- `TUIFilePanelsAppKit`: `fileDialogSystemIcons()`, which draws the file panels' items with the Finder's icons. Built on `TUIAppKit` and `TUIFilePanels`, and a product of its own so that an app that takes `TUIAppKit` for `Color(nsColor:)` does not link the file panels (+29% in an app that does). Apple platforms only; empty elsewhere.
- `TUIMacros`: the `@Animatable`, `@AnimatableIgnored` and `@Entry` macros.
- `TUITesting`: `TestApp`, which runs an app or a view in a unit test with no terminal: press keys, click, move a clock by hand and read the screen. For test targets, so a shipping app carries none of it. See [Testing Your App](https://swift-tui.com/docs/documentation/tui/testingyourapp).

Low-level, as before:

- `TUICore`, `TUIStyling`, `TUIView`, `TUIImage`. These four build on Windows. `TUIView` and `TUIImage` now re-export the lower modules their API names, so one import covers either.

Executable products for trying things out: `Example`, `Stress`, and the development tools `EmojiBugScanner`, `EmojiBenchmark`, `RenderHarness` and `ImageHarness`.

### Package traits: smaller macOS release builds

Two traits are enabled by default. Both apply only to macOS release builds. Debug builds, `swift test` and documentation builds compile and link as before. Neither is applied on Linux or Windows, where they have not been measured. Both apply to every module that a library product ships.

**`DeadStripUnusedAPI`**

- Swift marks every public symbol so the linker keeps it, called or not. With this trait TUI's modules are compiled with `-internalize-at-link`, and your app's linker keeps only the TUI API your app reaches.
- `swift build -c release` passes `-dead_strip`. An Xcode app needs `DEAD_CODE_STRIPPING = YES`, which is not Xcode's default.
- Measured (stripped, 2026-10-11): a hello-world app is 14.7% smaller and `Stress` 12.1% smaller on Swift 6.4.0. On Xcode's Swift 6.2.4 it is 14.9% and 12.3%.
- What it breaks: a statically linked app that `dlopen`s a plugin which calls TUI API the app never calls itself. That symbol is gone from the app and the plugin fails to load.

**`UnexportTUISymbols`**

- A program exports every external symbol it defines, including TUI's. This trait passes one `-unexported_symbol` pattern per TUI module to the linker, which removes them from the export table (bytes that `strip` leaves in place).
- Measured (stripped, 2026-10-12, on top of `DeadStripUnusedAPI`): a hello-world app is a further 3.2% smaller and `Stress` 2.9%, on both toolchains.
- What it breaks:
  - A plugin loaded with `dlopen` into a statically linked app that calls any TUI API through the app fails to load ("symbol not found in flat namespace").
  - A `.dynamic` library that contains TUI exports none of TUI's symbols. A client that uses TUI through it fails to link, or fails at launch if it was linked against an older build of the library.
  - Your own extensions of TUI's types and protocols (`extension View { func card() }`, `extension Color { static var brand }`), and your conformances of TUI types to your protocols, are not exported either, because Swift names those symbols after the TUI module. A client in another module that calls one fails to link, unless the compiler copied its body into the client.
  - The linker refuses `-unexported_symbol` beside an export list. A link that passes `-no_exported_symbols`, `-exported_symbol` or `-exported_symbols_list` (as Xcode's `LD_EXPORT_SYMBOLS = NO` and `EXPORTED_SYMBOLS_FILE` do) stops with "-unexported_symbol cannot be used with -exported_symbol*".

**Opting out**

- `traits: []` on the dependency turns off every default trait of TUI's (today these two).
- `traits: ["DeadStripUnusedAPI"]` keeps dead stripping and turns off the symbol-hiding trait. Use this if your link needs an export list.
- No compiler or linker flag undoes what the traits do. The traits are the only way out.

```swift
.package(url: "https://github.com/wadetregaskis/TUI.git", branch: "main", traits: [])
```

```swift
.package(url: "https://github.com/wadetregaskis/TUI.git", branch: "main", traits: ["DeadStripUnusedAPI"])
```

### Upgrade-affecting changes

#### Because of the module split

- **The resource bundle is now `TUI_TUIStrings`.** It was `TUIkit_TUIkit` when the resources belonged to the umbrella target, and `TUIkit_TUIkitStrings` from the module split to the rename. It is `TUI_TUIStrings.bundle` on macOS and `TUI_TUIStrings.resources` elsewhere. If you ship TUI's bundle beside your executable (an archive, an installer, a Homebrew formula), copy the new name. The bundle holds the translations (German, French, Italian, Spanish, Chinese, Japanese) and the version.
- **A missing bundle no longer stops the program at launch.** TUI's words then read in English, whatever language the user asks for, and `tuiVersion` reads `unknown`. A program copied out of `.build` no longer finds the bundle left in `.build`. It reads the bundle beside it or none.
- **Type names seen at runtime name the declaring module, not `TUI`.** `String(reflecting:)`, `dump` and the debugger show `TUILists.List<...>`, `TUIApp.WindowGroup<...>` and `TUIFoundation.Text`. This is true whichever products you depend on. Code that matches on those strings needs updating.
- **A saved `NavigationPath.codable` representation is tied to module names.** It stores each value's type by its mangled name, which includes the module. A saved path holding a TUI type that has moved to another module stops decoding. This already affected `LocalizationService.Language` and the system format styles, which moved to `TUIStrings`. Types can still move before 1.0, so do not keep such a path across versions.
- **`renderOnce(content:)` is in `TUIApp`.** A tool that uses only it depends on `TUIApp`. With `import TUI` nothing changes.
- **`ASCIIConverter` and the rest of `TUIImage` are not re-exported by `TUIFoundation`.** With `import TUI` you still get them. An app on module products adds `TUIImage` (or `TUIBitmaps`, which re-exports it).
- **MemberImportVisibility is on for TUI's own modules.** Every carved module, `TUIFoundation`, `TUIAppKit` and `TUIFilePanelsAppKit` compile with Swift's `MemberImportVisibility` upcoming feature. It does not apply to your code unless you enable it yourself. If you do, a call to a member that a module adds in an extension needs `import` of the module that declares it in that file. `import TUI` covers every module except `TUIAppKit`, `TUIFilePanelsAppKit` and `TUIMacros`. On an app built from module products, the compiler's fix-it names the module to add, but only when that module is already loaded. One effect you get without turning anything on: because TUI's modules use it, SwiftUICore's extension members no longer reach an app through TUI.
- **The AppKit bridges need `import TUIAppKit`.** `Color(nsColor:)`, `NSColor(_:)` and `Image(nsImage:)` (and compiled asset catalogue reading) are in the separate `TUIAppKit` product, because a module that imports AppKit makes every importing app see SwiftUICore's extension members. Without this split, `FormatStyle.offset(to:)` and similar SwiftUI members were ambiguous in apps importing TUI. The Core Graphics bridges (`Color(cgColor:)`, `Color.Resolved.cgColor`, `Image(_:scale:orientation:label:)`, `Image(decorative:scale:orientation:)`) need only TUI.
- **swift-syntax is resolved for every client**, although only apps that depend on `TUIMacros` build it (see Dependencies).

#### API removed or renamed before the split began (3 to 7 October)

All of these are pre-1.0 changes with no old spelling kept.

- **Window chrome is opt-in.** The status bar no longer draws itself. Place `StatusBar()` in the window's bottom bar, for example `ToolbarItem(placement: .bottomBar) { StatusBar() }`. A bare `WindowGroup` now draws on every row with no key-hint line. The `a` (appearance) key is opt-in too.
- **`.appHeader` is removed.** Use `.navigationTitle`, `.navigationSubtitle` and `.toolbar` items.
- **`Scene.chromeStyle(_:)` and `chromeStyle(appHeader:statusBar:)` are removed.** Use `.windowToolbarStyle(_:)`.
- **`onDragGesture` and `DragGestureEvent` are removed.** Use `DragGesture(minimumDistance: 0)` with `onChanged` and `onEnded`, or `updating`.
- **`onRowActivate` on `List` and `Table` is removed.** Use `primaryAction` of `contextMenu(forSelectionType:menu:primaryAction:)`.
- **`onTapGesture`'s `(x, y)` overload is removed.** Use the closure that takes a `CellPoint`, or one with no argument.
- **TUI's focus-blind key handlers are renamed `onKeyEvent`.** `onKeyPress` is now SwiftUI's: focus-gated, with `KeyPress` and `KeyPress.Result`.
- **TUI's buffer-level modifier protocol is renamed `BufferModifier`.** `ViewModifier` is SwiftUI's, with `body(content:)`.
- **Button styles use SwiftUI's names:** `automatic`, `bordered`, `borderedProminent`, `borderless`, `plain`, `link`, `accessoryBar`, `accessoryBarAction`. TUI's `.default` and `.primary` are gone. `.plain` now means SwiftUI's undecorated plain; the old accent-tinted `.plain` is `.borderless`.
- **`ProgressViewStyle` is SwiftUI's protocol.** A bar's track is set with `trackStyle(_:)`, not `progressViewStyle(_:)`.
- **`TabViewStyle` is a protocol** (`DefaultTabViewStyle`, `CompactTabViewStyle`, `BorderedTabViewStyle`), no longer an enum.
- **`PresentationDetent` is a struct**, no longer an enum.
- **`Table` columns have SwiftUI's shape.** `TableColumn<RowValue, Sort, Content, Label>` with a content closure that builds a view. The String-returning closure columns are gone. `Table` no longer requires `Sendable` rows. A column's alignment is a `TableColumnAlignment`.
- **`Gauge` has SwiftUI's fourth type parameter.** The three-parameter spelling is gone.
- **`onHover` takes its closure as `perform:`.**
- **A popover attaches to any rectangle:** `attachmentAnchor` takes `.rect(...)`, and `PopoverAttachmentRect` is gone.
- **`ScrollGranularity.row` is replaced by `.scrollTargetBehavior(.viewAligned)`.** `.paging` is built in too.
- **Keys are drawn with macOS's symbols** (`⌃ ⌥ ⇧ ⌘`, then the key). `Shortcut.returnKey` is gone, and `Shortcut.enter`, `.home`, `.end`, `.shiftTab` and `.space` have new glyphs or words.
- **`ContextMenuModifier` is no longer public.**
- **The AppKit bridges moved to `TUIAppKit`** (see above).

#### API removed or renamed with and after the split (8 to 23 October)

- **`AppState.shared` is removed**, along with `AppState.setLanguage(_:)` and `currentLanguage`. Every app owns its render state. `DismissAction()` and `LocalizationService.setLanguage(_:)` act on the running app. Still process-wide: the localization service, the notification queue and the default `@AppStorage` store.
- **`Text + Text` is removed** (see the deprecated list below). Interpolate a styled `Text` into another `Text` instead.
- **The row-level drop closure takes its payloads first, then the index:** `([Payload], Int)`. This applies to `ForEach`, `DynamicTableRowContent` and the `Table`-level `dropDestination`. Before it was `(Int, [Payload])`.
- **`@AppStorage` on `UserDefaults` keeps property-list values as themselves.** A `Bool`, `Int`, `Double`, `String`, `Date`, `Data`, `URL`, a raw-representable value, or an optional of these is stored natively, so `UserDefaults.standard.bool(forKey:)` reads what `@AppStorage` wrote. Values written earlier (as JSON) read as absent. There is no migration. `@AppStorage` and `@SceneStorage` take raw-representable values, stored as their raw value. Other `Codable` values are still JSON.
- **`.automatic` picker style's type is `DefaultPickerStyle`**, not `AutomaticPickerStyle`.
- **`.memoized(id:)` returns `_MemoizedView<Self, ID>`**, not `EquatableView<_MemoizedView<Self, ID>>`, and `_MemoizedView` is no longer `Equatable`. The token is the memo's key, not the view's equality, so nothing can mistake it for a re-check of the view. Code that spelled out the old type names the new one; code that used `some View` is unaffected.
- **`TextContentType.url` is `.URL`.** Every `NSTextContentType` is now a `TextContentType`.
- **`Spacer.minLength` is a public `var`** under SwiftUI's name. `SpacerProtocol`'s requirement is `minLength`, not `spacerMinLength`.
- **`UnitCurve.easeInEaseOut`, `WindowGroup.init(content:)` and the `CoordinateSpace`-enum overloads are removed or made internal** (see below).
- **TUI's alert panel view is `AlertPanel`**, no longer `Alert`, whose name read as SwiftUI's retired value type. `.alert(…)` is unchanged; only code that names the view (`Alert(title:message:)`, `Alert.warning(…)`) changes. Its `.warning`, `.error`, `.info` and `.success` presets now start their titles with ⚠️, 🛑, ℹ️ and ✅.
- **`\.terminalFeatures` (`TerminalFeatures`) and `\.keyboardReporting` (`KeyboardReporting`) are no longer public.** `\.terminalCapabilities` answers what they did: `.pointerShapes`, `.progressReports` and `.notifications` for `pointerShapes`, `showsProgress` and `postsNotifications`, and `.disambiguatedKeys`, `.shiftedKeys`, `.keyRepeats`, `.keyReleases`, `.modifierKeys`, `.capsLock` and `.numericPad` for the seven `reports…`/`disambiguatesKeys` properties. Ask `terminal.supports(.keyReleases)` where you read `keyboard.reportsReleases`. A feature can also be undetermined where nobody knows, such as pointer shapes under tmux, where `pointerShapes` read `true` or `false` by what TUI sends. `KeyboardReporting.isEnhanced` has no single replacement: ask about the feature you need, as a terminal can speak the kitty protocol and take only some of it.
- **`URLImageCache.shared` is removed.** Each app has its own URL image cache, which `Image` and `AsyncImage` find through the environment; `.urlImageCache(_:)` hands a subtree a different one (a test's own, say). The cache is bounded now, at `URLImageCache.defaultByteLimit` (64 MiB) unless made with `URLImageCache(byteLimit:)`, the least recently used images going first. `PlatformImageLoader.loadImage(fromURL:cache:…)` takes an optional cache, and caches nothing without one. Outside an app (a one-off render) nothing is cached.
- **`UndoShortcuts.hint(for:on:commandKey:)` takes the `TerminalCapabilities`** (`\.terminalCapabilities`) where it took a `KeyboardReporting`.

#### Behaviour changes you may notice

- A `ForEach` row whose view is `Equatable`, or a view in `.equatable()`, is kept when its parent writes — its own `@State`, or an `@Observable` property its body read — and served if its rebuilt value compares equal and its environment is unchanged, as SwiftUI does; before, every row below the write was drawn again. A long log or chat draws in about three quarters of the time or less. A row's `==` must cover everything the row draws: one that leaves something out now shows the old picture after its parent writes, as it would in SwiftUI. `TUI_VERIFY_RENDER_MEMO=1` finds such a row, and `TUI_OPTION_C=0` turns the re-check off to compare. See "Re-checking Rows After a Parent Writes" in the render cycle article.

- The Violet palette draws success green, warning amber and error red, as every other palette does. Its semantic colours were colour-theory offsets from violet, so success was orange and error lime green.

- Inside GNU screen a copy is sent to the terminal through screen's passthrough and reported "Sent", where it was "Not copied". In a tmux pane whose `allow-passthrough` is on, a copy goes through tmux's passthrough when `set-clipboard` is not `on`, and is reported "Sent". Measured on screen 4.00.03 and tmux 3.7c with `Tools/TerminalProbes/keeper_passthrough_probe.py`.

- The page behind a sheet or an alert stays visible: everything on it keeps its glyphs and attributes, and each colour keeps 40% of its saturation (`FrameBuffer.modalVeilSaturation`) and is then laid at a quarter strength (`FrameBuffer.modalVeilOpacity`) over the palette's overlay colour, where the page used to be redrawn as plain text in two colours, with pictures drawn in text cells, bars and borders left blank. A terminal picture on the page is veiled the same way, pixel by pixel. It is still inert. `.dimmed()` keeps the two-colour look.

- `TextEditor` selects from the keyboard, as `TextField` does: Shift-←/→ a character, Shift-Option-←/→ a word, Shift-↑/↓ a line, Shift-Page Up/Down a page, Shift-Home/End to the document's ends. A plain ← or → with a selection lands at its start or end. It used to select only with the mouse, and Shift-arrows just moved the caret.

- A focused radio group, or a segmented picker, moves its cursor onto a selection made elsewhere: a menu, a shortcut, another control over the same binding. It used to keep its cursor where it was and mark two options, the new selection and the focused one, with the same bullet.

- A view with a `@Bindable` property is made with the model itself, `AccountView(account: account)`, as in SwiftUI. Its memberwise initialiser used to ask for a `Bindable<Account>`.

- On Apple Terminal and Warp a flag emoji is drawn as its country code, `JP` for 🇯🇵, in the same two cells. Terminal 455.1 draws the flag either as a boxed letter (after the repair TUI used to send) or shifted, with the rest of its row one cell left (sent bare), and Warp draws its two letters in boxes. Other terminals draw the flag. `TerminalQuirks.flagsAsCountryCodes` asks for this on a terminal you describe yourself.

- `.textSelection(.enabled)` on one `Table` cell's `Text` makes that cell's text selectable and nothing else: a click on another column's text selects the row again, and a drag there selects nothing. Around the whole table, a drag still selects across a row's columns.

- A drag selection begun inside a bordered container (`.border()`, `Box`, `Card`, `Panel`, `GroupBox`, a dialog, an alert) keeps to the container's interior, leaving out its border, its title and the page around it. A drag begun on the border or outside the container crosses it, and `.textSelectionScope(.pane)` turns the rule off for a subtree. As an experiment, a drag that goes more than 3 rows above or below the interior, or more than 6 columns beside it, widens to what the container sits in (the box around it, an enabled `textSelection`, or the pane) and stays widened until the release.

- A title key that reads the clock — `Button("Ends \(deadline, style: .relative)") {}` — stays live in a button's and a colour picker's title, a text, secure or value field's placeholder (and a `prompt:` `Text`), and a table column's header, as SwiftUI's does: each draws the frame's reading and wakes at the next change. A navigation title, an alert's title and message, help and a tab's title still read it once. `SecureField` and `TextField(_:value:format:)` parse their title key's Markdown, as `TextField` does.

- A number interpolated into a key with no specifier is written in the locale, as SwiftUI writes it: `Text("\(count) rows")` draws `1,234,567 rows` in English, `1.234.567` in German and `1 234 567` (a narrow no-break space) in French, where it drew `1234567`. A floating-point number has at most six fraction digits and no trailing zeros, so `\(3.5)` is `3.5` (`3,5` in German), not SwiftUI's `3.500000`, a deliberate deviation. The locale is `\.locale`: the app's, or the one a subtree sets for its `Text`s. The key is unchanged (`%lld`, `%lf` as SwiftUI spells it), so translations still match. Interpolate a `String` (`\(String(year))`) or use `Text(verbatim:)` for a number that must not be grouped, such as a year or a port.

- A number interpolated with a specifier, `Text("\(price, specifier: "%.2f")")`, follows `\.locale` too: it is written by exactly that conversion (`String(format:locale:)`) in the app's locale, `3.14` in English and `3,14` in German, and again in a subtree's own `\.locale` where its `Text` draws, as a bare number is. It was written once in the process's locale, so under an app-chosen language its numbers could differ from a bare one's. The key keeps the specifier as SwiftUI's does, so translations match.

- `Text("… \(value)")` (and every other key) of a value SwiftUI has no interpolation for — a `Bool`, an `Optional`, an enum, an array, a value typed `Any` — warns, as SwiftUI 26 does: "Localized string interpolation produces an unlocalized, debug description for this type of value." It still writes the description. Interpolate a `String` (`\(String(flag))`, `\(value.name)`) to say what you mean. SwiftUI's typed interpolations are all there: a `Substring`, an `AttributedString` (its looks kept), a `Date`, `URL` or other `ReferenceConvertible` value or an `NSObject` with an optional `formatter:`, and a `TimeDataSource` with `format:` are new. `\(value, specifier:)` takes a number only, as SwiftUI's does, where it took any `CVarArg`.

- On Ghostty, a `List` draws SwiftUI's separators by default: a line a pixel or two thick along the top of each row, drawn with Kitty graphics and taking no row, under `.automatic`, `.inset`, `.bordered`, `.plain` and `.surface` (not `.sidebar` or `.insetGrouped`), and not beside the focused or a selected row. A separator an app asks for with `.listRowSeparator(.visible)` is such a line there too, where it was a rule line of its own. Every other terminal draws lists as before. `.listSeparatorStyle(.line)` keeps the rule line on every terminal, `.listSeparatorStyle(.hairline)` asks for the thin line everywhere (drawn only where the terminal can), and `TUI_HAIRLINES=1` or `0` answers for a terminal TUI has not measured (decisions A-D6L-2). A prototype: the lines are hidden, not dimmed, under a fade or a sheet's backdrop.
- A `Table` stripes every other row by default.
- A sheet's, full-screen cover's or popover's content is built only while it is presented, and a dismissed one loses its `@State`, as in SwiftUI.
- `onChange(of:)` on an optional that starts set no longer fires on its first render.
- Effects run after the walk of a frame, as SwiftUI runs them after its update, and their state shows in the same frame. `onAppear`, `onChange`, `onPreferenceChange`, `onGeometryChange`, a `.task`'s start, the scroll observers and a bound `ScrollPosition`'s report used to run where their view was in the walk, so a view drawn before one showed the old state for a frame beside views after it that showed the new, and an `onChange`'s derived value or a size fed back through a preference reached the screen a frame late. Now they run once the walk is done — geometry first, then preferences, then `onAppear`, then `onChange`, as SwiftUI orders them — and if they wrote state the frame is walked again before it is written, at most twice. The first frame of a page that loads in `onAppear` shows what it loaded. A view drawn after an effect no longer sees what the effect wrote in that same walk, only in the walk made again. A chain of effects longer than two continues a step a frame, as before. An `onChange` or `onPreferenceChange` action that keeps triggering itself runs twice a frame and then not again for that change, and an `onGeometryChange` whose action sends its view back to the size before last is cut off, each with SwiftUI's warning ("… tried to update multiple times per frame.", "Geometry action is cycling between duplicate values.") on the diagnostic channel; such a loop used to run a step a frame until it ended. A trigger-less `PhaseAnimator`'s first frame shows its second phase's content, its animated values starting from the first phase.
- A view in a subtree that geometry correction draws twice in one frame acts once, for the drawing that reaches the screen. This is a reader of a named space, `.scrollView` or `.global` on its first frame, or on a frame something its prediction does not follow moves it. Its `onChange`, `onPreferenceChange`, `onGeometryChange`, `onAppear`, `onDisappear`, `.task`, `onModifierKeysChanged`, `onInteractiveResizeChange`, scroll observers and bound `ScrollPosition` used to act for both drawings. A reader's first frame no longer fires `.onChange(of: proxy.frame(in: …).minY)` from its guess to its answer, as SwiftUI fires nothing, and a view only the guess drew no longer appears.
- `Animation.default` is SwiftUI's: the no-bounce spring at the default pace.
- A `ScrollView`'s `proxy.scrollTo(_:anchor:)` (a row, or a purely horizontal view's column), `ScrollPosition` request (a row, an edge or an offset, either axis) or written `anchorPosition` edge made inside `withAnimation` glides to its target a line or column at a time along the animation's curve, as SwiftUI's animates, where it jumped, and `onScrollPhaseChange` reports `.animating` until it lands. `withAnimation`'s completion fires when it lands. The wheel, a key or a focus move stops it where it is. A `List`'s or a `Table`'s glides too, a row at a time, leaving the cursor and the selection, and both now report their scroll phases to `onScrollPhaseChange`. Under reduce motion it still jumps.
- `.scrollKeyboardAnimation(_:)` (TUI-specific) makes a `ScrollView`'s Page Up/Down, Home and End glide to where they land — the page a scroll target behaviour picks, an edge, the tail — rather than jump, and a `List`'s or a `Table`'s glide the rows to where the cursor's reveal puts them, the cursor moving at once; a key pressed during the glide counts from its target. Without it the keys jump, as before.
- Controls' faces — bordered buttons, pop-up pickers, combo boxes, text fields' caps — follow a new `ControlStyle` (`.controlStyle(_:)`), apart from the border's `Appearance`: filled by default (`.automatic`), or `.lines` in the border's own lines, `.braille(thickness:)` or `.blank`. Under `.automatic` the `.braille` and `.blank` appearances still set the controls' look too. For a week from 15 October the face followed the appearance, lines by default; `.controlStyle(.lines)` brings that look back.
- Segmented and palette pickers, and a compact `TabView`'s chips (the colour picker's mode tabs among them), end in the caps a button has in the control style and `buttonBorderShape` in force. By default nothing changes; under `.controlStyle(.lines)` a segmented picker is `( S │ M │ L )` with no field, and the selected tab's chip `( title )`. A focused strip's selected chip breathes those caps with its title, as a lines button breathes its caps with its label.
- A `.switch` toggle under `.controlStyle(.lines)` is a knob between the caps of the `buttonBorderShape` in force, four cells in every shape: `(○ )` off and `( ●)` on in a capsule (the default shape), `⦗● ⦘` / `⦗ ●⦘` in a rounded rectangle, `│● │` / `│ ●│` with square corners, and between a `.brackets` pair's glyphs. The caps breathe the accent while it holds the focus. Under Braille it takes the shape's dotted ends, under `.blank` the knob alone (`○ ` / ` ●`). Filled controls, the default, keep the coloured track, and the `.ascii` character set keeps `[o ]` everywhere.
- A `.bordered` (or `.grouped`) `TabView` draws its folder tabs and content box in the border of the `Appearance` in force — square under `.line`, heavy, double, Braille dots, blocks or nothing — where it was always rounded lines.
- A `ControlGroup` draws its buttons as one segmented face, as a segmented picker is drawn: caps only at the two ends and a rule between buttons, `▐ − │ 100% │ + ▌`, where each button drew its own caps (`▐ − ▌▐ 100% ▌▐ + ▌`). Its buttons stay one row at `.large` and `.extraLarge`, as a segmented picker does.
- A `List` row's `.standard` (and `.increased`) badge sits in a capsule, as macOS draws it: on a tinted field a cell wider each side, ` 12 `, or between the control family's caps under `.controlStyle(.lines)`, `(12)`. A badged row's badge is two cells wider, so a list that hugs its rows is two cells wider for it; a `.decreased` badge stays plain text.
- A `.buttonBorderShape(.underline)` button drawn in lines keeps its underline at `.controlSize(.mini)`, where it was the bare label: the line takes no cell.
- A large or extra-large filled `.circle` button is a disc rather than a plus: its label's row is the one-row circle's `▐ + ▌`, and the rows above and below are cut on the diagonal with `◢ ◣` / `◥ ◤` (Ghostty, iTerm2), `▄`/`▀` half blocks (Warp), or whole cells (Apple Terminal).
- On Apple Terminal, a large or extra-large rounded or capsule button keeps its shape: its face leaves out the corner cells the curve only nicks, where it was drawn as the same square block as a square button.
- A branch an `if`/`else` flips to, a `switch` case or a `ForEach` row that a change puts in under an animation fades in. One taken out goes at once, unless it carries a transition of its own.
- `.contentTransition(_:)` is read by each `Text` and image inside it, as in SwiftUI, rather than dissolving everything it wraps: an inner `.contentTransition(.identity)` now exempts its part, and a shape or colour under the modifier animates its own change instead of dissolving.
- On terminals whose Block Elements fill the line (all but Apple Terminal), a gradient or mesh that changes down a column draws each blank cell it fills as two samples, `▄` in the bottom half's colour over the top half's: gradient views, `.background(gradient)` behind blank cells and rectangle-family gradient fills. Copying such a region gives `▄` rather than spaces.
- A material (and glass) frosts what is behind it: the glyphs beneath are dropped and each cell takes the average of a box of its neighbours' colours before the tint is laid over, so text behind a material reads as a wash of colour rather than as letters. A thicker material blurs a larger box, as SwiftUI's do: 3 × 1 cells for `.ultraThinMaterial` up to 11 × 5 for `.ultraThickMaterial`; glass blurs as a material one thickness thinner. `.materialFrost(_:)` (TUI-specific) sets the box for a subtree: `.radius(columns:rows:)`, or `.none` for the glyphs dropped and nothing blurred. Over the page alone a material looks as before.
- `\.accessibilityReduceTransparency`, `\.accessibilityDifferentiateWithoutColor` and `\.colorSchemeContrast` follow the user: `TUI_REDUCE_TRANSPARENCY=1`, `TUI_DIFFERENTIATE_WITHOUT_COLOR=1`, `TUI_INCREASE_CONTRAST=1`, or the macOS (or GNOME high-contrast) setting where TUI is sure the session is local, as reduce motion does. Under reduced transparency materials and glass are opaque. `\.colorSchemeContrast` is no longer always `.standard`.
- A paste of any size now arrives whole. The earlier 16 MiB limit is gone.
- A popover attached with `.rect(.rect(_:))` that is wider than its rectangle starts where the rectangle starts, as a menu and a tooltip do, rather than centring on it: a link's destination popover inside a `Text` now lines up with the link as a `Link`'s does.
- A link inside a `Text` (from Markdown or an attributed string) is a control, as a `Link` is: Tab reaches it, Return or a click opens it and shows its destination in a popover, and Shift+F10 or a right-click opens `Link`'s menu. A page with inline links gains a Tab stop per link. Not where `.linkDisplay` writes the URL out, in a disabled subtree, or in a list's row.
- The status bar draws an item's one-letter key as a macOS menu draws it: `Q quit` for `"q"`, `⇧N` for an item on `"N"`, matching `⌃Z undo` beside it. The item's string still binds the key. `.keyLetterCase(.asTyped)` draws a letter pressed alone as typed (`q quit`), Shift still as `⇧N`.
- ⌃Y redoes, the one redo key every terminal sends, except in a focused text field or editor, where it is still the yank. The status bar's and the menu bar's redo hint names ⌃Y, and another redo key while a text control has the focus.
- While a `List`, a `Table`, an open `Picker` drop-down or an open menu has the keyboard, its type select takes every bare character, the first of a prefix included. TUI's `q`, `t`, `a` and help key, an app's bare `.keyboardShortcut`, a menu row's bare key equivalent and a status-bar item's bare key no longer fire there, and the status bar leaves those items out meanwhile. Before, the first character of a prefix gave way to such a binding. A modified key, an F-key or the menu bar still reaches its command.
- Under the kitty keyboard protocol, a ⌘ chord the terminal lets through (kitty and Ghostty pass some) reaches `onKeyPress` with `.command` in its modifiers, where it was dropped. It reaches nothing that matches a bare key, so ⌘K types nothing into a field. A `.keyboardShortcut` written with ⌘ still fires on its `.commandKey(_:)` stand-in (Control by default), and on a real ⌘ as well only under the new `.keyboardShortcutsMatchCommand()`. `KeyEvent` has a `command` field.
- A hierarchical `Table(_:children:)` keeps its outline from frame to frame while its rows (the same array) and its open branches are the same, so a frame costs what a flat table's does: 1.66 ms where it took 41.8 ms at 20,000 rows (debug build). A file panel's list view is now an outline for a folder of any size, where one of more than 5,000 items was drawn flat.
- A paused drag activates a spring-loaded control after the user's spring-loading delay (System Settings ▸ Accessibility ▸ Pointer Control) where TUI is sure the user is at the machine the app runs on, and after half a second elsewhere, as before. `TUI_SPRING_LOADING_DELAY=0.3` (seconds) sets it for a run, and the new `.springLoadingDelay(_:)` sets it for a subtree. A `ColorPicker`'s well no longer spring-loads under `.springLoadingBehavior(.enabled)`, as SwiftUI's does not.
- A spring-loaded control a paused drag rests on draws as hovered while the pause runs, and as pressed for a tenth of a second as it fires, as macOS highlights it. A button style of your own sees it as `isHovered` and `isPressed`.
- A debug build stops (a `SoftTrap`) where a `Picker` leaves out a member of its content with no tag of the selection's type, and where an alert or confirmation dialog leaves out a `TextField`, `SecureField` or `Toggle` among its actions. SwiftUI shows both, so they were silent gaps. A release build reports each once and draws as before. Tag a picker's items with values of the selection's type.
- A list section's `.sectionActions` show only while the section is in use: the focused list's cursor is on one of its rows, the focus is on one of the actions, or the pointer is over the section. They were always shown, each a Tab stop. Tab from the list reaches the actions of the section the cursor is in. Hidden, their cells stay blank, so nothing moves as they come and go.
- An empty `List`'s or `Table`'s placeholder ("No items", or `.listEmptyPlaceholder(_:)`'s) is in the secondary ink and starts where a row's text would, no longer flush against the border.
- A `Stepper` with bounds reserves the width of the wider of its two ends, so ▶ no longer moves as the value gains a digit; a narrower value stands at the trailing edge. `.stepperValueWidth(_:)` sets the reservation (`0` for none).
- `Color.red`, `.blue` and the other named colours (all but `.white`, `.black` and TUI's `.magenta`) take Apple's dark values where they are drawn under a dark colour scheme, as SwiftUI's do: on a dark palette, and in a subtree pinned with `.environment(\.colorScheme, .dark)`. Most palettes are dark, so `.red` draws `#FF453A` there, not `#FF3B30`. What a body computes from one (`rgbComponents`, `opacity(_:over:)`, `mix(with:by:)`) still uses the light value. A named colour no longer equals the RGB it was (`Color.red != Color.hex(0xFF3B30)`), and it describes itself by name (`"red"`).
- A colour from an asset catalogue (`Color(_:bundle:)`, compiled catalogues included) and a dynamic `NSColor` (`Color(nsColor:)`) draw their light or dark variant by the colour scheme where they are drawn, as SwiftUI's do: the palette's, or a `.environment(\.colorScheme, …)` pin's, even when the colour was made outside the pinned subtree. Before, the variant was chosen when the colour was made, by the default palette's scheme. A body that measures one reads its light variant. Two variants that differ in opacity, or that are not plain colours, are still chosen when the colour is made, as is every new pair once a process has made 65,536 different ones. Such a colour no longer equals either variant's RGB, and describes itself by both (`"#CC6633FF light, #1080FFFF dark"`).

#### Since 23 October

What landed from 23 to 29 October that an existing app may notice, beyond the rename at the top and the lists above. Nothing here keeps an old spelling.

API, environment and requirements:

- **An app with no terminal says so and exits.** With stdout or stdin not a terminal, or `TERM=dumb`, `App.main()` used to enter the alternate screen anyway and sit there, writing escape codes down the pipe. It now prints one line to stderr and exits with status 1. An app with an alternate way of running implements `App.runWithoutTerminal(_:)`, which is told what is missing (`NoTerminal`) and returns an exit status, or `.drawOnControllingTerminal` to draw on `/dev/tty` while its pipes stay reachable, as `fzf` does.
- **`renderOnce` draws where the cursor is.** It no longer moves the cursor to the top of the screen and draws over what was there: it draws from the current line, gives the view the height it asks for rather than the screen's, and ends with a newline, so what the program prints next follows on. When stdout isn't a terminal it writes plain text. `renderOnce(output: .escapeSequences)`, `TUI_FORCE_ESCAPES` and `FORCE_COLOR` keep the escape sequences down a pipe, and `NO_COLOR` leaves the colours out (`RenderOnceOutput`).
- **⌃\\ asks before it quits.** It raised `SIGQUIT` at once. Where nothing of the app's takes it, it now puts up a dialog (Return or Escape stays; Tab then Return quits). Pressing it again while it's up quits at once, and a ⌃\\ at an app that doesn't read it within two seconds quits too, with the terminal restored; `kill -QUIT` never asks. While it is to ask, the app has the key rather than the driver, so the first ⌃\\ leaves the app's child processes alone and pasted text holding 0x1C no longer quits. `Scene.quitConfirmation(.whenWarned)` gives the key back, `.always` has ⌃Q and the menu's Quit ask too, and `View.quitWarning(_:isActive:)` has every quit ask and name what would be lost. `TUIApp` now links `TUIPresentation` for the alert.
- **Control-Q quits, not `q`.** A bare `q` was typed by a focused text field and searched for by a focused list, so an app could have no way to quit from where it opened. The status bar and the menu bar's Quit now say ⌃Q. For an app with nothing to type into, `.quitShortcut(.q)` on the scene gives the old key back; `QuitShortcut.q` is still there. Raw mode already had flow control off, so ⌃Q reaches the app rather than being taken for XON.
- **`TUI_POINTER_SHAPES` takes `1`, `0` or `apps`.** `1` and `0` turn pointer shapes on or off whatever TUI detected; `apps` turns them on and keeps them to the app's own `pointerStyle(_:)`. The value `all` is gone: TUI's own shapes (the I-beam over a text field, the hand over a link, the resize arrows over dividers, column edges, grips and a sheet's grabber) are now on wherever the terminal takes shapes, where they were on only for iTerm2 or under `all`. `TerminalClient.pointerShapeSupport` still overrides the variable.
- **The pointing hand is over links only, by default.** A button no longer turns the pointer into a hand; a `Link`, a link inside a `Text` and a `.link`-styled button do, as on a Mac. `.pointingHandCursor(over: .everythingClickable)` gives the hand to everything that acts on a click, as a web page does (`PointingHandCursorScope`, `\.pointingHandCursorScope`). A view's own `pointerStyle(_:)` wins over either.
- **`import TUI` re-exports Foundation** (see "The umbrella still works").
- **The framework's working parts are no longer public.** 78 types and functions that only TUI's own modules use are now `package`, along with what names them: the stores (`StateStorage`, `RenderCache`, `AppState` and the like), the `*Modifier` wrappers behind the modifiers (`PaddingModifier`, `OverlayModifier`), the child helpers (`renderChild`, `measureChild`), `.onRenderPass`, `String.hyperlinked(to:)` and `TerminalQuirks.widthTraits`. The modifiers themselves are unchanged, and a custom view has every route in the Custom Views article: composition, `ViewModifier`, `BufferModifier` and `Renderable`, with `FrameBuffer` and `RenderContext`.
- **On macOS, TUI supports only an SDK from Xcode 26 or Command Line Tools 26 or later.** The macOS 15 SDKs (Command Line Tools 16.x) carry Swift 6.1's interfaces and are neither built nor tested.
- **The app's language is its scene's root `\.locale`.** `WindowGroup { … }.environment(\.locale, Locale(identifier: "de"))` now also sets the language of the words TUI reads where no view is drawing: the bars' labels, undo titles, clipboard notes. A scene that sets no locale is unchanged.
- **More words follow a subtree's `\.locale`**, where they were read once in the app's language: `Text(localized:)` of TUI's own keys, a `Button` titled from a key (TUI's own buttons among them), an `AlertPanel`'s title and message and its presets' titles, and the key-titled `.alert`, `.confirmationDialog` and `.dismissalConfirmationDialog` forms.

Keys:

- **Behind a sheet, an alert or another modal, only the modal's own keyboard shortcuts and status-bar items work**, as behind macOS's app-modal alert. A shortcut or status-bar item declared outside the view that presents the sheet used to show and fire behind it. The menu bar is drawn faint, as a disabled control is, while a modal holds the input.
- **Ctrl-U kills from the caret to the start of its line, and Ctrl-W kills the word before the caret**, in every text control, as readline does: each one undo step, kept for Ctrl-Y (a `SecureField` keeps nothing). Ctrl-U used to erase a field's whole text and do nothing in a `TextEditor`. An app's ⌘U or ⌘W, which arrive as these chords under `.commandKey(.control)`, comes first, as every Control or Command shortcut does over a text control's editing chord (select-all and the editor's Ctrl-A and Ctrl-E included); only the clipboard and undo chords stay the control's.
- **Ctrl-J (LF) is a key of its own.** A vertical `TextField` inserts a newline for it; where nothing takes it, it acts as Return, as before. Automation that sends LF to mean Return should send CR.
- **Under the kitty keyboard protocol, Ctrl-Return goes to the app first** (its key handlers and shortcuts, so an app's ⌘↩ fires under `.commandKey(.control)`), then opens a context menu on the focused view, then makes a vertical `TextField` insert a line break, and only then acts as Return. It used to be Return.
- **F10 enters the menu bar's bar mode.** It lights the first title and opens nothing, with every title's letter underlined; ↓, Return, Space or a title's letter opens a menu. F10 then ↓ is what F10 alone used to do.
- **View ▸ Customize Toolbar… is in the menu bar wherever the page shows a customizable toolbar** (`toolbar(id:)`), so F10, then View, reaches the customization panel from the keyboard. It needed `ToolbarCommands`, as on macOS; an app with a menu bar and a customizable toolbar but no `ToolbarCommands` now has a View menu holding it. With `ToolbarCommands` the menu still has one. A scene with no `commands` has no menu bar: the bar's right-click, or Shift+F10 on one of its items, opens it there.
- **Each menu-bar title has an Option letter of its own**: in bar order, the first letter of its title that no earlier title has taken, so two titles that start alike (File and Format) no longer share one. While a text control has the focus, a title whose letter the control edits with (Option-F, Option-B) takes its next free letter. Where the terminal reports Option held on its own, the letters are underlined while it is held.
- **Find (⌃F under the default command key) moves the focus to a `.searchable` view's field**, as ⌘F does in a Mac window. An app's own shortcut on those keys wins, and so do a text field's ⌃F (forward a character) and a `TextEditor`'s own find.
- **Where the terminal composes a character with Option** (Ghostty's default, under the kitty keyboard protocol: ⌥F arrives as `ƒ`), **the Option chord on its key still fires** when nothing takes the character: a menu's letter, ⌥? for every tooltip, ⌥⇧- for redo, an app's ⌥ shortcut. A focused text field still types the character, and a list's or a menu's type select leaves it to the chord.
- **Built-in controls register undo steps.** A person's change to a `Toggle`, a menu, segmented or radio `Picker`, a `Slider`, a `Stepper`, a `DatePicker` (its fields and its graphical calendar), a `ColorPicker`'s grids or a tone curve editor's stops is undone by ⌃Z and Edit ▸ Undo; a run of changes to a continuous control is one step. The app's own writes are not steps. SwiftUI's controls register nothing.

Pointer, drag and drop:

- **A control's action is drawn before the next input event is read.** A `.disabled(isSaving)` an action writes now stops a second press that arrived with the first, by keyboard, mouse or shortcut, as in SwiftUI, where a burst used to run the action twice. An alert or menu an action opens is what the next key reaches, too. Typing, arrow keys, scrolling, drags and pastes still batch. A key held on a button that stays enabled gets a frame per press, up to a quarter of a second behind.
- **A press released off a control acts on nothing.** A `Button`, a `Toggle`, a radio or segmented option, a link in a `Text`, a tab, a swatch, a status-bar item or a calendar day used to act on a release anywhere after its press. Now, as on macOS, a release elsewhere cancels it, and a button's pressed look follows the pointer off and back. A gesture attached to the control hears the press once the control's click fails.
- **Dragging a selected row of a `List` or `Table` with a `Set` selection carries every selected row**, in the container's order, as Finder does, and each destination is handed all the payloads in one call: a destination that expected one value per drop can now get several. Shift held as the drag starts extends the selection to the row first. From the keyboard, Ctrl-R on a selected row carries the whole selection too; Copy takes the focused row alone.
- **The preview of a selection's drag shows the grabbed row and a "+N more" line for the rest.** The new `.dragPreviewRowLimit(_:)`, on the `List` or `Table` or a view around it, lets up to that many of the carried rows ride the pointer, stacked in the container's order with the grabbed row still under the pointer, before the rest are counted; `nil` shows every row, and a limit below 1 is taken as 1.
- **Ctrl-R on a `.draggable` row of a `List` or `Table`, or on a `.draggable` tab, carries it from the keyboard** (it used to need the mouse), and Copy copies its payload. On such a row Ctrl-R always carries, as the pointer's drag does; where the list also accepts its own rows, the list is one of the carry's places, so Up and Down choose the landing slot and Return reorders. Rows without a drag keep the old keyboard move.
- **`.tabViewSearchActivation(.searchTabSelection)` goes back to the previous tab only when the search is dismissed**: when the field gives up the focus with nothing in it, as `dismissSearch` and Escape leave it. Tab from a field that holds a query into the search tab's results keeps the tab.
- **A drop's operation follows macOS's three-party model.** The source states what it allows with the new `dragConfiguration(_:)` (a copy by default; a list's, table's or sidebar's reorder is a move); a drop into the container the drag came from proposes a move and anywhere else a copy; the modifier the terminal delivers flips the two. A plain `dropDestination` now shows the + badge for a copy.

Drawing and layout:

- **A faint level is never invisible.** At 16 colours, a `foregroundStyle`'s `.secondary` and fainter levels that would land on their own background, or at full strength, are drawn in their own colour with SGR 2 (faint); at 256 colours such an ink steps toward full strength until the palette has an entry apart from the background. At 16 colours `.tertiary` and below drew as the page and `.secondary` as `.primary`. Truecolour is unchanged, and a layer's `.opacity` still fades to nothing.
- **A list separator with no `listRowSeparatorTint(_:edges:)` is fainter**: the border's ink faded half way into the page, where it was the border's own.
- **`.redacted(reason: .privacy)` masks text with ●**, as a `SecureField` masks its text, so hidden data no longer looks like a loading placeholder (░). Where both reasons apply, the placeholder wins. SwiftUI draws both alike.
- **A `.graphical` `DatePicker` draws the weekend in the secondary text colour**, its days taken from the environment's calendar (Friday and Saturday in Saudi Arabia). `.datePickerDistinguishesWeekends(false)` turns it off, and `.datePickerDistinguishesPastDays()` draws the days before today faint.
- **A column shares an overfull height by flexibility**, as SwiftUI's does: children of one layout priority each give up room, where the leading ones took their height and the trailing ones were cut. A `Table` reports a flexible height, as a `List` does, so it takes the share it is offered and scrolls the rest; one whose rows fit still hugs them.
- **A column that has room for all its children keeps each at its natural height**, and only views that grow share what is left; the flexibility rule above applies only once the column is overfull. A column beside a view that fills any height was shrunk, and a `ScrollView`'s content cut (the Example's Colors page lost its mesh gradient).
- **Lengths an app states are held to 65,536 cells.** A frame, padding, offset, position, spacing, a `Spacer`'s minimum, a grid's or a table's widths past that, and NaN or infinite values, used to trap or build strings of billions of blanks. A negative stack `spacing` overlaps the neighbour, as SwiftUI's does.
- **A negative `padding` works as SwiftUI's does.** The view reports a frame that many cells smaller on each edge (never below zero), its content is offered that many more and is drawn at its full size past the frame: over the views before it, under the views after it. `Text("Hello").padding(.horizontal, -1)` is three columns wide and draws all five letters. A negative inset used to trap.
- **A bare `Button` in a `Form` goes where SwiftUI's does**: in a `.columns` form's control column, and at a `.grouped` form's row's leading edge. It stood at the trailing edge; `.formRowAlignment(.trailing)` gives that look.
- **A background on a bordered view reaches the border's line.** `.background(m).border()` left the blank cell TUI keeps inside the line unfilled; `.backgroundStopsAtContent()` keeps it clear.
- **A focus section's breathing ● is drawn only by a border around the whole section**, no longer by each bordered view inside one.
- **A dialog's footer is laid out across its whole inner width**, so an alert's buttons stand as far from the right border as from the left, where they stood two cells further in. The "Do not ask again" toggle is centred over the buttons, with a blank row between.
- **A circular `Gauge` centres its value in the ring** (`│ 7% │`), by its figures: a sign or a unit hangs outside them, and where the range goes below zero a minus's cell is kept so the figures stand still. Its label is centred under the ring. The value was right-aligned.
- **A stated `.tint` colours gauges and progress bars**, and `.tint` takes any `ShapeStyle`: a gradient runs along a bar or around a ring. With no tint they keep their quiet secondary ink.
- **Glass and materials stay frosted in an inactive window**, their surface half way to opaque, where they went flat, and a tinted glass greys toward a quarter of its colour rather than brightening.
- **Under a scroll target behaviour, an "N more" line with nothing past it is blank** rather than "▲ 0 more". Under `.paging`, the pair comes and goes over content that does not size itself against the scroll view, so each page starts on the line after the last one read; over a `scrollTargetLayout` whose rows are taller than a line, a page never cuts a row, but leaves it blank and starts the next page on it.
- **A later view shows an unclipped scroll view's overflow through the blank cells between its words**, as SwiftUI shows it between its glyphs, where it hid the overflow from its first painted cell to its last on each line.
- **A `Tab` whose label is a view of its own draws that view whole in its chip**, several rows tall if it is, where only its first line was taken as text.
- **`TrackStyle.threeSegment`'s background pattern stays put as the fill grows**, laid from the track's first cell, where it was laid again from wherever the fill ended.

Pictures:

- **`Image(.file(path))` of an animated file plays by itself.** GIF everywhere (ImageIO on Apple platforms, the bundled stb_image elsewhere), APNG and animated WebP on Apple platforms only, with the file's delays and loop count. On the animation clock, so nothing wakes for a picture that is not drawn or has finished, or for a page with none. Reduce Motion shows the first frame. An animated file that holds more than 64 MiB of frames has them scaled down to fit, and past 1,024 frames some are dropped. No new API. A URL's picture, or a format with no decoder on the platform, shows its first frame as before.
- **A picture keeps its own aspect at every size.** `.scaledToFit()`, and a picture at its natural size, letterbox within the cell box (up to half a cell shows the page); `.scaledToFill()` crops to the box; `.resizable()` with no aspect ratio stretches. Each used to be stretched slightly to the box's aspect, differently at each size.
- **A picture file of up to 256 KB draws on the frame that first shows it**, as SwiftUI's `Image` of a local file does, where it showed a placeholder while a task decoded it. `.imageSynchronousDecodeLimit(_:)` sets the size in bytes, `0` for every file in a task. A picture another view has already shown draws at once, whatever the size of its file.
- **Braille in colour paints each cell's background** in the average of its unlit pixels, so tones below the threshold no longer vanish into the page. Shape-aware glyphs ink a cell by its brightness, as the character ramps do, where a white ground drew black.

Fixes an app may have worked around:

- **A long list of pictures holds at most the image cache's bytes of pixels** (64 MiB unless `.urlImageCache(_:)` gives another). A row keeps its state for as long as its list lives, as in SwiftUI, and that state used to hold the row's decoded picture, so every picture a list had ever drawn stayed in memory. A picture loaded from a file or a URL is now kept by the cache, and its view holds it only while drawn. One drawn again after the cache let it go loads again: a small file on that frame, as before; a larger file or a URL in a task, the row showing what it last drew meanwhile (its placeholder, where the terminal drew it as a picture). A picture made from pixels in memory is kept by its view, as before.
- **The app's own image cache can be given another bound without code**: `TUI_IMAGE_CACHE_SIZE=256M` (bytes, or KiB, MiB or GiB with a `K`, `M` or `G` suffix; `0` keeps nothing). In code, an app hands its views a cache of its own with `.urlImageCache(_:)`, made once (a `let` on the `App`, or `@State`), not in a `body`, which would make a new, empty one on each evaluation.
- **An app that calls `exit()` hands the terminal back** (raw mode, the alternate screen, the cursor, mouse reporting, the kitty keyboard flags) as a quit does; so does a stack overflow in a frame, and resuming after an external `SIGSTOP` takes the terminal back as resuming after ⌃Z does. Quitting puts xterm's `modifyCursorKeys` back to its initial value, where it set it to 0.
- **`TimelineView(.periodic(from:by:))` with an interval of 0, below 0 or NaN gives one entry** instead of stopping the app, and one too long or too short for the date to move ends its entries instead of hanging. Animations, timelines and notifications take any duration without trapping.
- **A picture file that is a named pipe or a device is refused** rather than opened, which froze the app waiting for a writer.
- **An `Image` whose source changes is laid out at the new picture's size on that frame.** A viewer stepping from one photo to the next drew each new one in the last one's box for a frame, then snapped it to its own.
- **An `.offset` view that comes or goes with a transition moves and stays in place as it should.** Under `.move` or `.offset` its picture stood still where it ended and a blank box of its size was drawn where it was laid out; under a fade, an overlay that centred it drew it half its width aside until the fade was over (a toast `.offset` into place and moved in from the bottom jumped sideways as it settled).
- **A focused toggle's breathing no longer flickers in Ghostty**: every frame that draws a row now holds the terminal's display (synchronized output), one row included.
- **A `@FocusState` set before its control has registered focuses the control when it does**: `.onAppear { field = .email }` on a view that has just appeared takes the focus from another control, as in SwiftUI. The write was dropped.
- **A write made outside an event (a timer, a `Task`, a network reply) asks for a frame** when what it changed was read only by a top-level control's `Binding`, a custom style's `makeBody` or the app's body. The control used to show the old value until something else drew.
- **Where several views hold one object, an `@Environment` the object reads in a closure** (a key or mouse handler, a gesture's callback, a `.task`) is the environment of the view the closure runs for, where it was the first holder's: a sheet sharing its page's object now dismisses the sheet. Timers, detached tasks and hover handlers still read the first holder's.
- **A URL image answered with a failure status fails as a download.** A 404's page used to go to the decoder, which reported `ImageLoadError.decodingFailed`; it is now `.downloadFailed`, naming the status, even when the response's body is a picture.

#### Since 29 October

- **A page nested too deeply to draw is no longer blank, and no longer crashes.** Past the depth the stack allows (about 800 levels of `VStack` in a release build, 700 through `AnyView`), the part of the page above draws as usual, and "⋯ nested too deeply to draw" takes the place of what is below, or the last row of the screen where that place has no room. It is reported once, through `TUI_DIAGNOSTICS_FILE` or stderr, with why and what to do. A view below the limit keeps its `@State`, and comes back when the page is shallower. Before this, a page that held nothing above the limit drew nothing, with no message, and a recursive view with no container in it (a `body` that is itself with a modifier, a `Group`, an `if`, a `Section`, a `GeometryReader`, a `NavigationStack`) ran off the end of the stack and crashed. A recursive view that holds itself more than once, or a `ForEach` in itself, no longer hangs on its first frame. The Troubleshooting article has what to do about it.
- **`List(data, selection:)` takes a selection of any type**, as SwiftUI's does, in every form: `Identifiable` data, an `id:` key path, a `Range<Int>`, a tree (`children:`), a binding to a tree or to editable data (`editActions:`), and the non-optional selection. A row's value for the selection is its `.tag(_:)` or link value, else its element's `id` where that is of the selection's type. One source change: `List(items, selection: nil) { … }` can no longer infer a selection type from the `id`, as in SwiftUI; write `selection: nil as Binding<MyID?>?`, or leave the argument out.
- **A `NavigationLink(value:)` names its row in a selecting `List`**, so `List(categories, selection: $category) { NavigationLink($0.name, value: $0) }` selects with Return, Space or a click and a `NavigationSplitView`'s next column switches. Such a row draws the link as its label, with no button and no Tab stop. In a `NavigationStack`, selecting the row also follows its link.
- **Return or Space on a `List`'s cursor follows a `NavigationLink` in that row**, in a list with no selection, with no Tab to the link first. The link keeps its button there, and Tab still reaches it.
- **A row of a windowed `List` whose tag or link value says nothing for the selection, after row 0 said something, no longer stops the app.** It draws and selects nothing.
- **The geometry of a custom `Layout` fits together.** `LayoutSubview.place(at:anchor:proposal:)` takes a `CellPoint`, such as `bounds.origin`, beside its tuple; `CellSize.zero` and `ViewSize.zero` exist; `ProposedSize(_:)` makes a proposal of a `ViewSize` or a `CellSize`, and `ProposedViewSize` is SwiftUI's name for `ProposedSize`. `ViewSize` and `CellSize` stay apart, since a `ViewSize` also says which axes can grow, and `CellSize(_:)` and `ViewSize(_:)` convert.
- **`.overlay(.red)` takes a style with no `in:`**, as `.background(.red)` does, filling the view's frame.
- **`.refreshable`'s action inherits the actor it is written on**, as SwiftUI's does. Written in a `body` it can write `@State`, and it runs on the main actor, so long synchronous work belongs in a `Task` of its own or a `nonisolated` function.
- **`onAppear(perform:)` and `onDisappear(perform:)` take an optional closure, defaulting to none**, as SwiftUI's do.
- **No synchronized output under tmux.** tmux answers the end of a held frame by repainting the whole pane at its client, so one changed cell cost 6,198 bytes against 38, and an idle Example 153 KB/s against 2 KB/s. `TUI_SYNCHRONIZED_OUTPUT=1` asks for it anyway.
- **F1 lists the keyboard shortcuts in force.** A sheet, with no code from you: the page's `.keyboardShortcut`s, the menu bar's commands, the status bar's items and TUI's own keys, by section, keyboard-scrollable, taken down by Escape or F1, and also at Help ▸ Keyboard Shortcuts. Anything of the app's on F1 comes first, and `Scene.keyboardShortcutOverlayDisabled()` turns it off. On a default Mac keyboard the key is fn-F1.
- **A `KeyboardShortcut` can name a function key,** by AppKit's scalars, as SwiftUI source does: `KeyEquivalent("\u{F704}")` is F1, up to F20. They fired nothing before.
- **xterm.js is a known host.** Named by `TERM_PROGRAM=xterm.js` or its Device Attributes, it gets OSC 8 hyperlinks, its underline styles, and CUF repairs for what it advances short of TUI's widths (SF Symbols, bare pictographs, a lone regional indicator, emoji of Unicode 15 and later, spacing vowel signs).
- **A running app reads `NO_COLOR`, `FORCE_COLOR`, `CLICOLOR_FORCE` and `CLICOLOR`.** `ColorDepth.detect` reads them before `TERM` and `COLORTERM`, and `renderOnce` now goes by the same reading. `NO_COLOR` keeps bold, underline and italics, and beats `FORCE_COLOR`. `FORCE_COLOR=1`, `2` or `3` asks for at least 16, 256 or millions of colours, and never lowers what the terminal has. Set `ColorDepth.current` to overrule the environment, as for a `--color=always` flag; `ColorDepth.cap` still only lowers. A full app still needs a terminal whatever `FORCE_COLOR` says. The Terminal Support article has the whole table.
- **`renderOnce` changes that follow.** `NO_COLOR` with `FORCE_COLOR` down a pipe is plain text: `FORCE_COLOR` used to win. `FORCE_COLOR=1` down a pipe is 16 colours. `TUI_FORCE_ESCAPES=1` no longer brings back the colours `NO_COLOR` took away.
- **Controls show their state without colour.** At `.noColor`, however it was reached, most controls showed neither the focus nor being disabled. The focus is now reverse video, on a button's or tab's face, a toggle's or radio option's label, a stepper, a slider's arrows or a link. A disabled control is faint. A text field's caret, its selection and its prompt each show, where the first two were invisible and the prompt read as typed text. A scroll bar's thumb is a shade glyph, where it was invisible, and it turns solid with the focus. A radio option's ● no longer also means focus there, which made it look selected. An indeterminate `ProgressView` in `.pulse` or `.gradient` sweeps, where it stood still. A gradient drawn as a picture goes back to cells at `.noColor`, and a list's hairlines go. An `Image` keeps its pixels.
- **Every environment variable is on one page, with one rule for which setting wins.** What your code states wins over a variable, and a variable wins over what TUI would otherwise do. The exception is what someone asks for so that they can use the program at all, which code can add to and not take away, and an app's ordinary drawing doesn't count as choosing: `.foregroundStyle(.red)` stays colourless under `NO_COLOR`, whereas assigning `ColorDepth.current` overrides it. See the Environment Variables article, which also lists what code can do about each one.
- **`TERM=` counts as unset**, as every other variable's empty value does: millions of colours, where it was 16.
- **Only `TUI_RECORD_SNAPSHOTS=1` records snapshots.** `0` and an empty value used to record too, writing over every snapshot and passing.
- **Your app's man page can list them.** `swift run tui-environment-docs --format man` prints an ENVIRONMENT section in `man(7)`, and `--format mdoc` or `--format markdown` the others, so upgrading TUI updates your documentation when your build script regenerates it. `TUIEnvironmentVariables`, in the new `TUIEnvironmentDocs` product, returns the same text. An app that uses neither carries nothing for them. See "Documenting Environment Variables" in the Building and Shipping an App article.

### Removed deprecated spellings

The project removes SwiftUI API that SwiftUI itself has deprecated, and does not add it. The spellings real code uses most, and the modifiers a terminal can't honour, now get a compile error saying what to use instead (`'cornerRadius(_:antialiased:)' is unavailable: A cell has square corners...`), on the line that used them, in under a second. They were 10 to 20 seconds of "unable to type-check this expression" at `var body`. They don't appear in code completion or the documentation. These went:

- `Text + Text`, deprecated in SwiftUI on macOS 26. An interpolated `Text` keeps its fragments' styling, which replaces it.
- `UnitCurve.easeInEaseOut`, renamed `easeInOut` in SwiftUI.
- `WindowGroup.init(content:)`, replaced by `init(makeContent:)`. A call written `WindowGroup { ... }` binds either.
- The `CoordinateSpace`-enum overloads of `GeometryProxy.frame(in:)`, `onTapGesture(count:coordinateSpace:perform:)`, `onContinuousHover(coordinateSpace:perform:)`, `DragGesture.init` and `SpatialTapGesture.init`. They are internal now. The `some CoordinateSpaceProtocol` forms are public, and `.local`, `.global`, `.named(_:)` and `.scrollView` bind to them.

Deprecated SwiftUI spellings TUI still has, on purpose:

- The soft-deprecated `dropDestination(for:action:isTargeted:)`, until the drag-session work.
- The catch-all `Text("... \(anything)")` string interpolation, deprecated as SwiftUI deprecates it on the macOS 26 SDK: it compiles and warns.
- The `.roundedBorder` and `.squareBorder` text field styles, which SwiftUI deprecates in macOS 27. TUI's parity baseline is the macOS 26 SDK.

`Tools/APIParity/api_parity.py --deprecated` lists the SwiftUI declarations deprecated on macOS that TUI still implements (23 against the macOS 26.2 SDK). Most are cases where TUI has the live overload and SwiftUI's deprecated one shares its name.

### Concurrency

The compiler now checks what `@unchecked Sendable` used to assert. If your code stops compiling, it was relying on one of these:

- `EnvironmentValues`, `DropInfo`, `ToolbarItemPlacement`, `ToolbarPlacement` and `RenameAction` are not `Sendable`, as SwiftUI declares them not to be. Their built-in placements are computed, so `static let favorites = ToolbarItemPlacement.accessoryBar(id: "f")` of your own needs to be a `static var`, as it does on SwiftUI in Swift 6 mode. So are `PreferenceValues`, `ThemeManager`, `FocusManager`, `StateStorage`, `RenderCache`, `TUIContext`, `TooltipState`, `StatusBarState`, `StatusBarItem`, and `RequestAttentionAction`, and an `EnvironmentKey`'s default of one of them has to be computed.
- `GestureState` is no longer `Sendable`, where SwiftUI's is `@unchecked` when its value is. It holds a `State`, which never was.
- `Focusable.handleKeyEvent(_:)` and `MouseEventDispatcher.dispatch(_:)` are `@MainActor`, where the run loop always called them.
- An animation completion is `@MainActor`. `withAnimation(_:completionCriteria:_:completion:isolation:)`, and `withTransaction(_:_:isolation:)`, have a defaulted `isolation:`, so a completion can run at once where the caller is on the main actor; elsewhere it runs as soon as the main actor can take it. A closure literal compiles as before. A completion held in a variable is written `{ done() }`.
- `Lock` is built on `Mutex`, and is no longer re-entrant anywhere, as it was not on macOS. On macOS re-entering one ends the process with a SIGKILL.
- `CustomPresentationDetent` refines `SendableMetatype`.

### Dependencies and requirements

- Swift: `swift-tools-version: 6.2`. The README says Swift 6.2 or later. CI builds with Xcode 26 and 27 on macOS and with Swift 6.2, 6.3 and 6.4 on Linux. The tools version is unchanged by the split. On macOS the SDK must be Xcode 26's or Command Line Tools 26's or newer; the macOS 15 SDKs are not supported.
- Platforms: macOS 15 or later (`.macOS(.v15)`, raised from macOS 14: a package below it gets SwiftPM's "requires macos 15.0" error, and adding the line, or raising it, is the fix), and Linux (no platform declaration needed). The package also builds for `wasm32-unknown-wasip1` (the README describes a browser build of the Example app). On Windows, the four lowest modules (`TUICore`, `TUIStyling`, `TUIView`, `TUIImage`) build, and the rest do not yet.
- **swift-docc-plugin** (from 1.4.3): documentation. No target uses it.
- **swift-syntax** (`602.0.0` up to, not including, `700.0.0`): added for the compiler plugin behind `TUIMacros`. It is built only for an app that depends on that product. Every client still resolves and fetches it, because SwiftPM resolves by package. The range is wide so that TUI does not refuse an app whose other packages want a newer swift-syntax. SwiftPM uses a prebuilt swift-syntax only where one is published for the version and toolchain: 602.0.0 on Swift 6.2, and 604.0.0 on swift.org's Swift 6.4.0 on macOS. An app on Swift 6.2 that wants prebuilts can pin `exact: "602.0.0"`.
- **swift-collections** is no longer a dependency. TUI used its `UniqueDeque` for input buffering. Linking swift-collections' `DequeModule` pulled in a reference to `libswiftCompatibilitySpan.dylib`, which macOS has only from version 26, so a release program copied out of `.build` failed at launch on macOS 14 and 15. `TUIApp` now has its own input buffers. If your own program uses the standard library's `Span` types or links swift-collections 1.4 or later, see [Building and Shipping an App](https://swift-tui.com/docs/documentation/tui/shippinganapp) for what to ship.
- `ordo-one/benchmark` is added only when `TUI_BENCHMARKS` is set in the environment.
- The repository no longer tracks `Package.resolved`. SwiftPM never read a dependency's pins, so nothing changes for an app.
- The `tuikit` project generator (`project-template/`, installed with `curl … | bash`) is removed. A new app needs only the two lines of `Package.swift` that the README's "Getting started" gives, and the README's sample is a whole app. A `tuikit` command already installed goes on working, as it was; nothing will update it.

### Highlights since the split

- A slow `body` runs once a frame, where it ran twice: to be measured, and again to be drawn. Two sibling bodies of 50 ms beside a written leaf cost 101 ms a key where they cost 201. Only a view of the app's own, seen to take the time. `TUI_KEEP_BODIES=0` turns it off. A `body` that counts its runs sees the difference.
- A menu bar. A scene that declares `commands` gets a menu bar on the window's top row, with `CommandMenu`, `CommandGroup`, the standard command sets, and TUI's own app, File (Close and Close All, for an app that can have more than one window), Edit, View, Window and Help menus. Menus open by click, by F10 and the arrows, or by Option and a title's letter. As on a Mac, a press on a title dragged down its menu runs the item it is let go on, and with one menu open the pointer on another title opens that title's. About shows the app's name, version, credits and copyright, as the scene's `aboutPanel(applicationName:applicationVersion:version:copyright:credits:)` or the bundle's Info.plist states them. Help ▸ Show Tooltips turns tooltips off and on, and Show All Tooltips (⌥?, or Shift-F1 on any terminal) shows every one on the screen at once. TUI's own `DisplayCommands()` adds View ▸ Palette, Border Style and Control Style, each a submenu of the built-in choices: it chooses through the app's palette and appearance managers and a new control style manager (`\.controlStyleManager`), disables a submenu whose value the scene sets itself, and writes the app's own state instead where it is given a binding (`DisplayCommands(palette:appearance:controlStyle:)`).
- Several scenes and windows. A body can declare more than one scene. `openWindow`, `dismissWindow`, windows presenting data, a `Settings` scene shown as a sheet (`openSettings`), `AlertScene`, per-window `@SceneStorage`, and the terminal's title following the window in front.
- Toolbars. SwiftUI's `.toolbar` places items in the top and bottom bars by placement. Window toolbar styles, accessory bars, title menus, `toolbar(id:)` customization from a panel, and tab view sidebar toolbars. While the Customize Toolbar panel is open, the bar's customizable items are dragged in the bar to move them, or off it to take them out (in macOS's puff of smoke), and each of the panel's rows has a grip to drag it into place.
- File panels. `fileImporter`, `fileExporter`, `fileMover` and the `fileDialog` modifiers present open and save panels that TUI draws, in the new `TUIFilePanels` module. Each item is drawn after an icon of its kind; `fileDialogIcon(_:)` draws an app's own instead, and `fileDialogSystemIcons()`, from `TUIFilePanelsAppKit`, the Finder's, where the terminal draws pictures. A panel browsing a machine the user is not at (over ssh or mosh, or from a tmux client attached from one) says so in a line above the path, which `fileDialogRemoteNotice(_:)` hides.
  - The path is a segmented path control, a segment per folder, after a ↰ button to the enclosing folder.
  - The list view is an outline: → opens a folder in place, ← closes it, Backspace goes up. A switcher beside the path chooses it or a column view, as Finder's, and the choice is kept per app (per `fileDialogCustomizationID(_:)` where one is set). In the column view → opens a folder, and going up keeps the way back down beside the folder come from.
  - A preview pane shows the item selected: behind a splitter in the list view (open by default where the panel is wide enough, and kept as chosen), and as a column of its own in the column view. It shows a text file's opening lines and the item's name, kind, size and date, with an app's own view above them from `fileDialogPreview(_:)`, or a picture under `fileDialogPicturePreviews()`, from `TUIFilePanelImages`.
  - A panel with more than one type has a pop-up of them, Show to open and Format to save; `fileDialogContentTypePicker(_:)` shows or hides it.
  - A save panel, and a mover's, has New Folder (or `+` in the folder). An open panel has none, even one that chooses folders. A folder that can't be made says why in the sheet, which stays up with the name to change.
  - Finder's chords, written with ⌘ and resolved through the command key (⌃ by default): ⌘2 and ⌘3 for the views, ⇧⌘P the preview, ⌘↑ and ⌘↓, ⇧⌘G to go to a folder, ⇧⌘H, ⇧⌘D, ⌥⌘L, ⇧⌘O and ⇧⌘A for the home, Desktop, Downloads, Documents and Applications folders, ⇧⌘N New Folder, ⇧⌘. hidden files and ⌘. cancel. The status bar names only those the terminal can send.
  - Two TUI-only `fileExporter` forms save on every platform, Linux included, where SwiftUI's take a `Transferable` or a `FileDocument`: `fileExporter(isPresented:contents:contentType:defaultFilename:onCompletion:onCancellation:)` takes `Data`, a `String` or a type of the app's own (`FileExportContents`), and `fileExporter(isPresented:encoding:contentType:defaultFilename:onCompletion:onCancellation:)` any `Encodable` value, written as JSON or a property list.
- Shapes and paths. Shapes are views, drawn in box glyphs or rasterized, with `Path`, container shapes, and shapes as backgrounds, overlays, clips and hit areas. `mask(alignment:_:)` keeps a view's cells where another view draws (`gradient.mask { Text(…) }` draws gradient text), and `drawingGroup(opaque:colorMode:)` blends in linear light inside the group under `ColorRenderingMode.linear`.
- `Canvas` and the whole of `GraphicsContext`: paths, shadings, images, text, symbols, clips, layers, blend modes and filters. It draws in the terminal's own pixels where it places pictures, and otherwise in a cell's two colours over a grain of glyphs. `.canvasGrain(_:)` chooses the glyphs (half blocks, quadrants, sextants, octants, Braille), and `pixelGrid`, `setPixel(x:y:to:)`, `drawLine(from:to:with:)`, `drawPixels(_:width:height:in:)` and `setCell(column:row:to:foreground:background:)` reach the grid directly. A `TextRenderer` can now `fill` and `stroke` too. A layer in a `TextRenderer`'s context now starts at an opacity of 1 and takes the context's own as it lands, as SwiftUI's does.
- Materials, glass, shadows and blend modes. Materials as translucent surfaces, `GlassEffectContainer` that joins glass, drop and inner shadows (animatable), `View.blendMode`, `ShapeStyle.blendMode`, and image paints. A material or glass over a terminal picture frosts the picture itself, and `.materialFrostResolution(_:)` (TUI-specific) draws that frost at more of the terminal's pixels: `.native`, or `.downsampled(by:)` a factor.
- Stacks of fades. A `ZStack` of translucent layers that each cover it, blended or not, is drawn in cells rather than through their bytes. The same cells come out, and thirty blended gradients at 200 × 48 render about thirteen times faster.
- Animation. Branch fades, matched geometry, the zoom navigation transition, `.blurReplace` (its scale and a fade, the blur drawn as the fade), `CustomAnimation`, animations that carry their motion when interrupted, and stacks whose children glide when a view comes or goes. A grid's cells glide when its lattice changes, a view leaving a `Layout` gives its room back at once while the others glide over it, a strikethrough changed under an animation is drawn along its text and taken back, and a navigation zoom scales and moves the terminal pictures it reveals or folds away.
- Scrolling. Scroll target behaviours (`.paging`, `.viewAligned`), bound scroll positions that `List` and `Table` follow, and horizontal scroll fixes. `.scrollIndicatorPlacement(.overContent)` (TUI-specific) takes no room for the indicators and draws them over the content's edge while the pointer is over a `ScrollView`, `List`, `Table` or `TextEditor` whose content overflows, and beside the content, as `.besideContent` draws them, while the view has the focus; `.besideContent`, the default, keeps them in room of their own.
- Pictures. Each cell's background in coloured braille, `.imageInkThreshold(_:)` to state where braille's dots and a mono picture's ink begin (measured from the picture by default), `.imageAdjustments(_:)` (`ImageAdjustments`: exposure, black point, highlights and contrast), and `.imagePosterization(levels:)`, which reduces each channel to a few levels and gives `.imageDithering(_:)` something to spread in true colour, all TUI-specific. A terminal picture that changes is swapped in one held update without a blank frame, and one at rest is sent again at its box's exact size. A terminal picture faded with `.opacity`, recoloured by a colour effect, under glass or behind a modal draws a changed copy of itself instead of being left as it was or blanked.
- Lists, tables and navigation. SwiftUI-shaped `Table` columns, `OutlineGroup` over a binding to a tree, `sidebarAdaptable` tab views with a customizable sidebar, `HSplitView`, `VSplitView` and the inspector, and compact-size adaptation for popovers, tables, split views and tab bars (`tabBarMinimizeBehavior`). A list row's `swipeActions(edge:allowsFullSwipe:content:)` are revealed by ⇧→ and ⇧← (or ⌃L and ⌃T, rebindable as `RowAction`s), again for the full swipe, or by a sideways swipe where the terminal reports one as the horizontal wheel. An `HSplitView`'s or `VSplitView`'s divider takes Home and End.
- Drag and drop. A focused `.draggable` copies its payload with Copy and a focused drop destination takes it with Paste, and Ctrl-R picks a `.draggable` up to carry it from the keyboard: Tab and the arrows move among the places that accept it, each marked ‹, Return drops it, Space flips copy and move, and Escape puts it back.
- Search. `tabViewSearchActivation(_:)` with `.searchTabSelection` (SwiftUI's `TabSearchActivation`) moves the focus to the search field when a `Tab(role: .search)` is selected, and selects the tab before it again when that search ends. Find (⌃F) reaches a `.searchable` field from anywhere in its view.
- Controls. A radio group's option can be disabled alone (`RadioButtonItem.disabled(_:)`). A `.graphical` `DatePicker` tells the weekend and, where asked, past days apart. A slider's fill from its neutral value starts within a cell under `.blockFine`.
- Control sizes. Text fields, sliders, steppers and segmented pickers follow `controlSize` from mini to extra large, and a bare picker, slider or stepper in a `Form` is a field row.
- Text. `AttributedString` runs, `Text` that keeps its styling when interpolated, Markdown in control titles, underline patterns and colours, and `MeshGradient`. SwiftUI's `TextRenderer` (`View.textRenderer(_:)`, `TextProxy`), `Text.Layout` with its lines, runs and glyphs, `Text.customAttribute(_:)` and the part of `GraphicsContext` that text needs, in cells: a renderer redraws a text from its layout, glyph by glyph, and is interpolated under an animation. TUI adds `GraphicsContext.drawSubstituting(_:for:options:)`, which draws a glyph as another character, and `textAttributes` for bold, italic, underline and the rest per glyph. Inline Markdown reaches everything a `Text` can do to its words, through Apple's `^[text](key: value)` syntax with TUI's own keys (colours, underline and strikethrough styles and colours, font, weight, dim, blink, inverse and text scale), decodes all 2,125 of HTML's named character references, and reads link reference definitions as Foundation does.
- Text input and undo. Typing is grouped into undo steps as macOS does, Ctrl-Z and the undo and redo keys, Option-drag block selection in `TextEditor`, and content-type filters. `TextEditor`'s find bar (`findNavigator`) opens with Ctrl-F, finds the next match with Ctrl-G, tints every match and has macOS's options; the wheel scrolls an editor and a capped vertical field; a search field shows a ✗ that empties it. Selected text dragged elsewhere in a `TextEditor` moves there, as one undo step. A caret at a soft wrap leans to the end of the earlier row or the start of the later one as macOS's does, by the key or click that put it there.
- Screen selection. A drag selection's highlight keeps to the text it crosses: each `Text` it crosses lights its own frame, so a card's padding, the blanks past a short line and the gap between two texts side by side stay unlit. What is copied is unchanged.
- Tasks. SwiftUI's `task(name:priority:file:line:_:)`, `task(id:name:priority:file:line:_:)` and `task(name:executorPreference:priority:file:line:action:)`, which name the task they start.
- Terminal integration. Pointer shapes (`pointerStyle`, and TUI's own over its controls, with the hand placed by `pointingHandCursor(over:)`), a progress bar on the terminal's tab (`.terminalProgress`), desktop attention notifications, OSC 52 and OSC 5522 clipboard with HTML, RTF and images, and the kitty keyboard protocol. `\.terminalCapabilities` tells an app what the terminal can do, feature by feature (curly underlines, pictures, links, key releases, Option as Meta and more), as supported, unsupported or undetermined, so a page can say "this terminal does not draw that" only where it is true.
- Platforms. GNOME Terminal (VTE) is recognized and compensated for, and there are fixes for Linux and WebAssembly (WASI).
- Macros. The `TUIMacros` product adds `@Animatable`, `@AnimatableIgnored` and `@Entry`.
- Documentation. A "Choosing Products" article, a generated "Which Module Provides It" page, and CI that builds one small app for each library product.
