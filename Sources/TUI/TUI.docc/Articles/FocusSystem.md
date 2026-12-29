# Focus System

Navigate between interactive elements using the keyboard, and decide where the focus goes.

## Overview

One control at a time has the keyboard focus, and people move it with Tab, Shift-Tab and the arrow keys. Every button, field, toggle and list joins in by itself, in the order they're drawn, and the first control on a screen starts with the focus. You only need this page to say where the focus goes, or to make a view of your own focusable.

## Navigation Keys

These keys move the focus, once the focused control has let them go:

| Key | Action |
|-----|--------|
| ⇥ | Move focus to the next element, unless the app has a shortcut on the key, as for each key below |
| ⇧⇥ | Move focus to the previous element |
| ⌃⇥, ⌃⇧⇥ | The same, even out of a text editor that indents |
| F7, ⇧F7 | The same, from anywhere, including a view that keeps Tab for itself |
| Arrow Down / Right | Move focus to the next element |
| Arrow Up / Left | Move focus to the previous element |

With `TUI_ARROW_FOCUS=geometric` (<doc:EnvironmentVariables>), or Arrows
Follow Layout in the settings panel (F2) or the View menu, which wins until the
app quits, an arrow moves the focus to the nearest control in its direction
instead, on screen or scrolled out of sight, so Down goes to the button below
rather than the next one in Tab order; where there is none the focus stays. In a
`ScrollView` an arrow along an axis it scrolls goes on through the scroll view's
content, scrolling the next control into sight, before it leaves for a control
outside the scroll view: Up from the top row on screen goes to the row above it,
not to a button above the scroll view, while Right from a row of a vertical one
goes to the button beside it. Tab is unchanged, and the arrows still stay inside the active focus
section.

F6 moves the focus to the newest toast, again to the next older one, and past
the oldest back where it came from; Tab also reaches the toasts after the page.
On a toast with buttons the focus lands on the first; a toast without any is a
stop in its own right. A toast never moves the focus to itself, and it waits
while it has the focus. See
<doc:Presentation#Notifications>.

Inside a `NavigationSplitView`, Arrow Left and Right move focus to the
neighbouring column instead — landing on what was last focused there — while Up
and Down keep stepping within the column. A focused control that uses Left and
Right itself, such as an outline's disclosure or a slider, still gets them first.

## Choosing Where the Focus Goes

``FocusState`` is a property wrapper that holds which control has the focus: it
binds a value to *where focus is*, and `focused(_:)` /
`focused(_:equals:)` attach a control to it. `defaultFocus(_:_:)` says what
should start focused when the scope appears:

```swift
enum Field { case username, password }

struct SignIn: View {
    @FocusState private var field: Field?
    @State private var user = ""
    @State private var secret = ""

    var body: some View {
        VStack {
            TextField("Username", text: $user)
                .focused($field, equals: .username)
            SecureField("Password", text: $secret)
                .focused($field, equals: .password)
            Button("Sign in") { submit() }
        }
        .defaultFocus($field, .username)
    }
}
```

The default focus is applied once, when the scope appears, and from then on the
user moves the focus. `priority: .userInitiated` does the same, as it does in
SwiftUI on macOS 15: no later render takes the focus back from where Tab, a click or a
`@FocusState` write put it. Of two defaults that want the initial focus, a
`.userInitiated` one wins. A default
naming a row far down a long grouped `Form`, a `GroupBox` or a `LazyVStack`
focuses that row and scrolls it into view, however long the container, as does
a `@FocusState` set to it. A lazy stack, whose rows off screen have not been
built, first builds the row whose `ForEach` id is the value, and looks through
every row, out from the screen, only where that row does not bind it: a few
milliseconds of them each frame, the frames drawing on meanwhile, until it finds
the row or has looked at them all, and not again for the same value while the
rows stay the same. A key or a click that moves the focus meanwhile ends the
search, so a late find never takes the focus from where you put it. A default whose
control has not been drawn yet waits a frame, with nothing focused, so that only
the stack holding its control looks. SwiftUI's lazy stack does not find the row,
and leaves the focus where it was, or to the first control.

Writing to `field` moves focus; reading it tells you where focus is. A `Bool`
`@FocusState` binds a single control the same way, via `focused($isEditing)`.
Setting it to `nil` (a `Bool` one to `false`) while one of its controls has the
focus resigns it, as in SwiftUI: nothing is focused until Tab, an arrow or a
click puts the focus somewhere, and the first control does not take it back by
itself.

Three more modifiers shape the order that Tab follows:

- `focusable(_:interactions:)` makes any view a Tab stop — `.edit`, one of
  its default interactions, also makes a click focus it, and the click still
  reaches the view's own tap gestures and mouse handlers — so a custom view
  joins the ring without adopting ``Focusable``.
- `focusSection(_:)` groups a region. ⇥ and ⇧⇥ step through a section's
  controls and, from its last (or first), move to the next (or previous)
  section, entering it at its edge — its first control going forward, its last
  going back — rather than at whatever was last focused inside it. The arrow
  keys stay within the section. While a section holds the keyboard, the border
  that encloses all of it draws a breathing ●; a section with no such border
  draws none.
  Inside a sheet, an alert or a popover, a section is the presentation's: Tab
  goes round the presentation's sections and no others, and the keys and
  shortcuts of the controls in them work while the presentation holds the
  keyboard. The same goes for the sections a `NavigationSplitView`'s columns
  and a `NavigationStack`'s pushed screens make.
- `focusID(_:)` pins an explicit identity on a control, instead of the one
  derived from its position in the tree. A `focused(_:equals:)` outside it
  binds to the control under that identity, so a named control still answers
  to its `@FocusState`.

A `LazyVStack` in a `ScrollView` draws only the rows on screen, but Tab and
Shift-Tab from one of its rows still step on to the next row off screen and
scroll it in, past any number of rows with nothing to focus, so a walk started
inside the stack reaches every row, in focus sections or not. Coming into the stack from outside its scroll view, Tab lands
on the stack's first row with something to focus and Shift-Tab on its last,
however far off screen, as they do in a `VStack`; SwiftUI's lazy stack lands on
the first or last row it has made. The stack can be the scroll view's content or
one of several views in it, under a header or over a footer: Tab passes a header
with nothing to focus on its way in, and stops on one with a control, as it
would anyway, then goes on from that control to the stack's first row with
something to focus, however far down. To find the row it lands on the stack looks at its rows
one by one from its edge, without running their `onAppear`, so a "load more" on
the last row runs only once the row comes on screen. A link inside a row's
`Text` counts as something to focus, as it does in a `VStack`, and the rows
looked at leave no click region or hover behind. It does so in the frame
before the key, whenever the focus stands where Tab or Shift-Tab would come
into the stack or pass over it, so the key lands on the row and no control on
the way is given the focus. A stack with nothing to focus is passed by, and
looked through once until its rows' data changes, as is the way to a row found:
a row that gains a control with the data unchanged, say one enabled by state
outside the rows, is not seen until then. The same goes for the way on from a
focused row past rows with nothing to focus. Where the rows' data can't be
compared (it isn't `Equatable`), the way to a row found is looked through again
on the frame after each key instead, and on no other frame. So a button over ten thousand lines
of text has all of them looked through once, on the first frame it is focused,
whether or not Tab is pressed. A Tab the frame before could not foresee — the
first key after launch, or one behind another key typed in the same instant
that moved the focus — lands on the scroll view or the control past the stack,
and the frame after it takes the focus on to the row before it is drawn, so no
frame shows it on the way; but a text field there is told it has the focus and
loses it again (`onEditingChanged`). Rows with explicit `focusID(_:)`s walk the
same way.

## When a Control Loses Focus

A focused control can stop being able to hold the focus without anyone moving
it: it is disabled, hidden with `hidden()`, or removed from the tree. At the end
of that render pass the focus manager finds the focus a new home, in this order:

1. A `defaultFocus(_:_:priority:)` that still wants the focus takes it.
2. Otherwise, if the control declared a **handoff** with
   `focusHandoff(_:_:)`, the control it names (see below).
3. Otherwise the focus goes to the control's **neighbour** in its section's
   ring: the next focusable control, else the previous one. It never wraps
   round the end, so a control at the bottom of a dialog does not send the
   keyboard back to its top.
4. If the control cannot be placed in the ring at all, the section's first
   focusable control.

A control that is still in the tree but can no longer be focused, such as a
disabled `Button`, walks from where it stands. A control that has left the ring
walks from where it stood on the last frame: just after the nearest control
before it that is still there. A disabled `focusable(_:interactions:)` view is
one of these, because it leaves the ring rather than staying in it disabled, and
it lands where a disabled `Button` in its place would. A control that an
`if`/`else` swaps for another hands the focus to its replacement, which stands
in the same place.

This applies only when the focused control lost the ability to hold focus.
Tab, the arrow keys, a click, and writing a `@FocusState` move the focus where
they say. Dismissing a modal returns the focus to the control that held it
before the modal opened, or, where that control has gone — a menu's item
removed the view the menu hung from — to its neighbour, by the rules above. A
menu opened with the pointer may rest with nothing focused.

A click on a `Button` focuses it as it presses it, but a screen the click
pushed onto a `NavigationStack`, or a sheet, full-screen cover, popover or
alert it presented, gives the focus back when it goes to where it was before
the click, not to the button: the pointer pressed the button, the user did not
move the focus there. Opened from the keyboard, or with a key pressed on the
button after the click, it comes back to the button.

### Naming where the focus goes

The neighbour is the wrong answer for controls that mirror each other. A pair
of `◀ ▶` buttons that move a selection wants ▶, disabled at the end, to hand
the focus to ◀ on its left, and ◀, disabled at the start, to hand it to ▶ on
its right. No rule based on position gives both, so each button says where its
focus goes, by `@FocusState` value:

```swift
enum Move: Hashable { case left, right }
@FocusState private var move: Move?

HStack {
    Button("◀") { selection -= 1 }
        .disabled(selection == 0)
        .focused($move, equals: .left)
        .focusHandoff($move, .right)
    Button("▶") { selection += 1 }
        .disabled(selection == last)
        .focused($move, equals: .right)
        .focusHandoff($move, .left)
}
```

`focusHandoff(_:_:)` is TUI's own; SwiftUI has no equivalent. It applies
however the control lost the ability to hold focus: its own action, or a change
anywhere else that disabled, hid or removed it. A control that has left the tree
is handed off by what it declared on its last frame.

When the named control cannot take the focus either (it is disabled too, or not
in the tree), the focus follows *that* control's handoff, and so on along the
chain, stopping at the first control that can take it. A chain that comes back
to a control it has already passed through, such as ◀ and ▶ above both being
disabled, stops there, and the focus goes to the original control's neighbour.
A handoff never leaves the focus waiting for a control to appear.

A target in another focus section moves the focus into that section, unless the
section that held the focus is a modal; the rule above then applies inside the
modal. Like `focused(_:equals:)`, a handoff written on a container belongs to the
first focusable control inside it.

## Focus Following the Pointer

By default the mouse pointer only highlights what it is over, and a click moves
the focus. With ``Scene/focusFollowsPointer(_:)``, or the person's
`TUI_FOCUS_FOLLOWS_POINTER=1` (<doc:EnvironmentVariables>), the control the
pointer moves onto takes the focus too, as a click there would, without
pressing it. What the scene says wins over the variable, and the settings
panel's (F2) and the View menu's Focus Follows Pointer win over both until the
app quits; kept for the app's next runs, the person's choice fills in only where
neither says (<doc:StateManagement#Settings-for-This-Program-and-All-Programs>). The terminal then reports every move of the mouse, wherever it reports
clicks.

- **A pointer at rest takes nothing back.** Only a move onto another cell
  counts, so Tab and the arrow keys move the focus as ever, and the pointer's
  next move moves it again.
- **An edit keeps the focus.** A text field or editor that a key, a click or the
  wheel has reached since it took the focus keeps it while the pointer wanders,
  so what you type next goes where you were typing. A click or the keyboard
  moves it on. A field the pointer merely crossed gives the focus up again.
- **The frontmost surface keeps the keyboard.** While a sheet, an alert or a
  popover is up, the pointer moves the focus only within it, as Tab does. While
  a menu is open it moves nothing: the menu follows the pointer itself.
- **A disabled control, or one under a sheet, takes nothing**, and a drag,
  by the mouse or carried by the keyboard, moves no focus on its way.
- **The pointer moves the focus, never a value or a selection.** In a `List`,
  a `Table` or an outline, the list's cursor row follows the pointer too, so
  the keys act on the row under it, but the selection stays where it is until
  you click or press Space or Return. Under ``View/selectionFollowsCursor(_:)``
  too, which makes the keys' moves select, not the pointer's: the next arrow
  selects the row after the one under the pointer. Only a move of the pointer moves the
  cursor: rows the wheel or the keys scroll under a pointer at rest leave it
  where it was. A segmented picker's and a radio group's cursor follow it the
  same way, to the segment or option under the pointer; a disabled option and
  the rule between two segments move nothing. A field-style `DatePicker`'s
  component, like a text field's caret, stays where the keys and clicks put it.
- **A control's label counts as the control.** Moving onto the label of a
  `Slider`, a `Stepper`, a `Picker`, a `DatePicker`, a `ColorPicker`, a
  `Toggle` or a `LabeledContent`, beside it or in a form's label column,
  focuses the control.
- **The menu bar is not a focus stop.** Passing over a closed menu's title
  opens nothing, as on a Mac; a click or F10 opens it. While a menu is open,
  moving onto another title opens that menu, and moving onto an item lights it.

## Focus Indicator

The visual indicator depends on the view type. Buttons and similar controls use a **highlight background bar** for the focused item. Text fields render as a bracketed field (`[ text ]`) and show a **visible text cursor** inside it when focused — a block, bar or underscore that pulses unless the `.textCursor(_:)` modifier says to blink or hold still. Lists and tables **breathe the background of the cursor row**: the accent when that row is selected, the neutral focus wash when it is not — under `.rowSelectionIndicator(.hidden)` too, where there is no ●: the focus indicator always visibly breathes.

Without colour (<doc:TerminalSupport>) there is nothing to pulse, so a control shows the focus in reverse video instead, and nothing animates but a text cursor's blink and a cursor row's weight.

The same reverse video is drawn over the colours where the person asks for cues that don't rest on colour alone: Differentiate Without Colour in the View menu or in their system's settings, or `TUI_DIFFERENTIATE_WITHOUT_COLOR=1` (<doc:EnvironmentVariables>). Then a disabled control is drawn faint as well, and a table marks its selected rows with a dot.

The pulse runs on a shared clock so everything on screen breathes together, and
it walks a discrete ramp of shades rather than lerping — the 256-colour cube has
no dark tinted colours, so a continuous fade quantises to grey partway down.

### A focusable view's tint

A view made focusable with `focusable(_:interactions:)` draws the standard
focus tint **behind its cells** while it holds the focus: the neutral focus wash
a list's cursor row breathes, on the same shared
clock, in the same colour as every other focus on screen. It is TUI's rendering
of the focus ring SwiftUI draws round a focused focusable view on macOS. A ring
needs a cell on every side of the view, which a terminal layout has no spare
cells for, so the focus goes behind the view instead and its size stays as it
is. Differs from SwiftUI, which draws a ring round the view (see <doc:DifferencesFromSwiftUI>).

It shows only where the view leaves a cell's background unset. A cell that
paints its own, such as a filled `Canvas`, a `.background(_:)` or a bordered
button's face, keeps it, so a view that fills every cell shows no tint at all:
give such a view a look of its own (below). Without colour the tint is reverse
video, breathing by weight where the terminal draws bold, as a cursor row's is;
under Differentiate Without Colour it is reverse video over the colours, still.
In a window that has lost the terminal's focus it holds still in the plain
wash, as a cursor row does.

The tint belongs to the stop that holds the focus, and to no other. A
`.focusable()` around a `Button`, or around a container of controls, adds a
stop of its own beside theirs: while the wrapper holds the focus it tints and
the controls inside draw unfocused, and while one of them holds it, that
control draws its own focus and the wrapper draws nothing. However focusables
and controls are nested, a focus is drawn once.

While the tint breathes, an animation inside the view, such as a spinner or a
`TimelineView`, is drawn by a render at each of its steps rather than replayed
between renders, as on a list's cursor row.

### Turning it off

``View/focusEffectDisabled(_:)`` suppresses the indication without
taking the view out of the focus ring — SwiftUI's modifier and SwiftUI's
contract. Tab still reaches the control, it still takes the keys, it simply
stops advertising that it has arrived. Everything goes: the pulse, a `Button`'s
caps and bold, a `Toggle`'s glyph colour, a `Slider`'s and `Stepper`'s arrows,
a `List`'s or `Table`'s cursor-row highlight, a `TabView`'s active-chip
breath, a menu `Picker`'s accent value and breathing caps, the check mark on a
`ColorPicker` grid's cursor swatch, and the breathing scrollbars and "N more"
lines of a `ScrollView` or `TextEditor` (the bars stay, in their resting
colours: where you are in the content is not which control has the keys).
A focused `.focusable()` view's tint goes too (see
<doc:FocusSystem#Your-own-focus-look> to draw your own instead).
Handles and sections go the same way: the ● an active focus section or
`NavigationSplitView` column draws in its border, the breathing background of
a split's divider or edge column, and the breath of a `userResizable` view's
grip. The divider's dots, its ◀ and the grip's marks stay, in their resting
ink.

Two things deliberately survive, and the rule behind them is worth stating
because it decides the case this document has not seen:

> Does the cell say **where you are**, or **what you can do**?

A text cursor is the second — it is the insertion point, and it tells you where
typing will go — so it stays and animates as usual. That is the whole of the
exception, and **the test is typing**: a `DatePicker`'s active-field marker
looks like a caret and is not one, because nothing is typed there and the field
is active only because the control is focused. A row highlight, a bold label, a
coloured arrow and that mark are all the first, and go.

If you write your own view, gate its focus styling on
``RenderContext/indicatesFocus(_:)`` rather than on `\.isFocused` directly.
That is the one question every built-in control asks, and it is what stops the
modifier being honoured by six controls and forgotten by two — a partial
suppression reads as a bug in whichever control kept shouting.

**It is additive.** A `true` anywhere above a control suppresses that control's
indication, and a nested ``View/focusEffectDisabled(_:)`` with `false` does not
put it back — SwiftUI's own rule ("the higher views in a view hierarchy can
override the value you set on this view"), and the rule ``View/disabled(_:)``
already follows here. So `false` adds no suppression rather than lifting one,
which is what makes `.focusEffectDisabled(isQuiet)` on a leaf behave: the flag
decides whether this subtree adds its own, and an ancestor's decision stands
either way. ``EnvironmentValues/appearsActive`` is not a suppression at all —
an inactive view keeps its indication and holds it still (below) — and it is a
plain value, so a subtree that sets it back to `true` gets its breath back.

**Know what it costs.** A terminal has no pointer to fall back on, so a subtree
with its focus effects off can be genuinely impossible to navigate by keyboard.
That is the same trade SwiftUI's modifier makes, and it is the caller's to make.

### Your own focus look

The tint is what a focusable view gets by default. To replace it, turn it off
with ``View/focusEffectDisabled(_:)``, on the focusable view or anywhere above
it, and draw the focus yourself. Write it outside the `.focusable()`, as
below: like every environment value it reaches what is inside it, and the
modifier reads it where the modifier is.

The view needs to know when it holds the focus, and there are two ways to ask.
**The recommended one is `@FocusState`** in the view that owns the state, bound
with `focused(_:)`:

```swift
struct Tile: View {
    let title: String
    @FocusState private var isFocused: Bool

    var body: some View {
        Text(title)
            .padding(.horizontal, 1)
            .border(isFocused ? .palette.accent : .palette.border)
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
    }
}
```

**Or read `\.isFocused` in content below the `.focusable()`.** The modifier
tells its content whether it holds the focus, so a view inside it can read the
environment. It has to be inside. A view that applies `.focusable()` in its own
`body` is above the modifier, and its `\.isFocused` is that of whatever
encloses it, so it never sees its own focus:

```swift
// Right: TileFace is the focusable's content, and is told its focus.
struct TileFace: View {
    let title: String
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        Text(title).bold(isFocused)
    }
}

struct Launcher: View {
    var body: some View {
        TileFace(title: "Play")
            .focusable()
            .focusEffectDisabled()
    }
}

// Wrong: this view reads \.isFocused above its own .focusable(), so the
// title never turns bold.
struct BrokenTile: View {
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        Text("Play")
            .bold(isFocused)
            .focusable()
    }
}
```

**To breathe in step with the built-in controls**, colour the look through
`\.selectionEmphasis`. ``SelectionEmphasisClock/animatedColor(_:dim:bright:)`` hands
a modifier that paints, such as a border, every frame of the shared pulse, so
your look breathes with every other focus on screen, holds still where the
app or the person said so (<doc:FocusSystem#Holding-it-still>), and holds
still half-way while the window is inactive:

```swift
struct BreathingTileFace: View {
    @Environment(\.isFocused) private var isFocused
    @Environment(\.selectionEmphasis) private var emphasis
    @Environment(\.palette) private var palette

    var body: some View {
        Text("Play")
            .border(emphasis.animatedColor(isFocused, dim: palette.border, bright: palette.accent))
    }
}
```

<doc:AnimatingYourOwnView> says how that colour reaches the screen without a
render per tick.

**In a ``Renderable`` view, or anything that draws for itself**, gate the
focus styling on ``RenderContext/indicatesFocus(_:)`` rather than on the
focus alone, so a `.focusEffectDisabled()` written above your view turns your
look off as it turns off every built-in one.

### Holding it still

The indication can stay and stop moving instead. `.selectionIndicatorStyle(.none)`
on a view holds the focus indications inside it still, at their bright end, and
a view below can set `.pulse` or `.blink` back. For the whole app there is a
switch nothing below takes back: the person running it sets `TUI_BREATHING=0`
(<doc:EnvironmentVariables>), or the app says ``Scene/focusBreathing(_:)``
with `false`, perhaps from a setting of its own; in an app with a menu bar, the
View menu's Breathing Focus overrides both until the app quits, and is kept
for the app's next runs, beneath both. Any of these makes
``EnvironmentValues/focusBreathes`` `false`, and while it is,
``EnvironmentValues/selectionIndicatorStyle`` reads `.none` whatever a view set.
The app's `true` doesn't undo the person's `0`.

It is its own switch. Reduce Motion leaves the breath alone, since a breath
moves nothing across the screen, and the breath leaves the text cursor's blink
alone, which `.textCursor(_:)` sets.

### When the view does not appear active

A view whose ``EnvironmentValues/appearsActive`` is `false` keeps its focus
indication on screen, and holds it still. That is the case whenever the scene
is not ``ScenePhase/active``: while the terminal window, tab or pane the app
runs in has lost focus, and on the frame rendered on the way into a suspend. It
is also the case inside any subtree that sets
`.environment(\.appearsActive, false)`.

The focus has not gone anywhere. It is parked on the control the user left it
on, and the keys reach that control again the moment the window comes back — so
the indication says where it is, and stops saying "now": motion is what means
the keys go here right now, and right now they do not. An indication that
vanished with the window read as the focus having been lost.

- **Anything that breathes or blinks holds still, half-way between its two
  ends**: a `Button`'s caps, a `Toggle`'s glyph, a radio button's bullet, a
  `TabView`'s chip, a scroll bar and its "N more" lines, the ● of an active
  focus section or split column, a split divider's or resize grip's breath, a
  hovered divider, an open menu's frame. Whatever the indicator style — under
  `.selectionIndicatorStyle(.none)` too, since an indication that never moved
  still has to say "not now". Half-way, because indications rest at both
  ends: a `Toggle`'s mark and a radio button's bullet breathe down from the
  colour they have unfocused, a tab chip and the "N more" lines up from
  theirs, so held at either end one pair looked exactly as if the focus had
  gone. Half-way is the resting look of nothing that rests at an end, and it
  is short of the peak. Under `.pulse` it is a shade every breath passes
  through; under `.blink` and `.none` it is one the indication never showed
  while active. Below truecolour it is taken on the shades the terminal can
  show between the ends, and where there are none — the ends one step apart,
  as close ends can be in 256 colours, and more readily in sixteen — it is the
  bright end, and a `Toggle`'s mark or a radio bullet then looks as it does
  unfocused. ``EnvironmentValues/selectionEmphasis`` gives a focused element
  that one still frame (``SelectionEmphasis/isHeld``, reporting the style in
  force as its ``SelectionEmphasis/animation``) and reads no clock, so an
  inactive window does not keep the run loop waking to animate it. A view
  that asks it for its own emphasis holds still the same way.
- **A highlighted row** — a `List`'s or `Table`'s cursor row on a selected
  row, the highlighted row of a `Menu` (inline or pop-up), a `Picker`'s
  drop-down or a field's suggestions — takes the still tint a `List` gives a
  selection it does not hold the keys for: the look an unfocused list already
  has, which is what makes it read as "here, but not now". A selected cursor
  row keeps its ● at full strength, which still tells it from a selection the
  list merely remembers.
- **A cursor row that is not selected**, and a focused `.focusable()` view's
  tint, hold still in the plain focus wash,
  ``Palette/focusBackground`` — the bottom of the breath they draw while the
  window is active, and the look a cursor row
  has always had. A palette that leaves `focusBackground` to its default, or a shipped
  palette, holds the dim end chosen with its other row fills instead. A translucent wash is held spent over the page, as the breath spends it,
  so the row stops where it was on whatever it is drawn over.
- **Nothing else changes.** The bold, the recoloured arrows and values: they
  were still to begin with, and they stay.

``View/unfocusedSelectionVisibility(_:)`` with `.hidden` does not hide an
inactive list's cursor row: the list still holds the focus, so it is not the
unfocused selection that modifier is about. The rest of its selection follows
the modifier as it does whenever the list is unfocused.

Losing focus is noticed only where the terminal reports it. While an app runs,
TUI turns on the terminal's focus reporting (DEC private mode 1004). A
terminal without that mode never reports focus, tmux reports it only when its
`focus-events` option is on before the client attaches, and a report sent as
reporting is turned on can be lost among the startup queries. So treat the
inactive look as a courtesy that may never arrive, and do not build behaviour
on it. ``ScenePhase`` has the details.

What stays exactly as it was:

- **The focus itself.** `\.isFocused` is still `true`, Tab and the keys behave
  as before, and the focus is where the user left it when input returns.
- **Selection.** Being selected is not being focused. A `List`'s or `Table`'s
  selected rows the cursor is not on are drawn exactly as they are whenever the
  list is unfocused.
- **A text cursor**, for the same reason it survives `focusEffectDisabled`. It
  stops moving: whatever its animation, it holds still at the dim end of its
  pulse, the cell-drawn counterpart of the hollow cursor a terminal draws in a
  window without focus. It picks its animation up again when the view appears
  active. Under `focusEffectDisabled` alone it animates as usual.

Progress does not stop. An unfocused terminal window is still on screen, so
spinners, indeterminate progress bars and a refresh's indicator go on
animating, where SwiftUI advises pausing timers in an inactive scene.

This is not ``View/focusEffectDisabled(_:)``: that modifier removes the
indication, and ``RenderContext/indicatesFocus(_:)`` answers `false` under it
and only under it. A view that asks that function keeps drawing its indication
while inactive, and a view that reads `\.isFocused` in its `body` and colours
itself through `\.selectionEmphasis` holds still with no change at all.

## Making Your Own View Focusable

Most views don't need any of this: `focusable(_:interactions:)`, above, makes any view a Tab stop. The types here are for a view that draws itself through ``Renderable``.

Each frame, interactive views register again as they are drawn, so the focus system always matches the views on screen. The focus goes through them in the order they come in their stack or grid. In a ``Layout`` of your own it goes by where the views are placed: along each row, from the top row down.

Views that want to receive focus conform to ``Focusable``:

```swift
public protocol Focusable: AnyObject {
    var focusID: String { get }
    var canBeFocused: Bool { get }
    func onFocusReceived()
    func onFocusLost()
    @MainActor func handleKeyEvent(_ event: KeyEvent) -> Bool
}
```

- **`focusID`**: Unique identifier for this focusable element
- **`canBeFocused`**: Whether focus can move to this element (default: `true`)
- **`onFocusReceived()`**: Called when this element gains focus (default: no-op)
- **`onFocusLost()`**: Called when this element loses focus (default: no-op)
- **`handleKeyEvent(_:)`**: Handle a key event while focused; return `true` if consumed

A default extension provides sensible defaults for `canBeFocused` (`true`), `onFocusReceived()`, and `onFocusLost()` (both no-ops). Only `focusID` and `handleKeyEvent(_:)` must be implemented.

Your `handleKeyEvent(_:)` is handed every key, chords included. Check the event's modifiers, and return `false` for a chord your view doesn't bind, so that ⌃↩ is not taken for Return. TUI's own controls do the same (<doc:KeyboardShortcuts#A-modified-key-does-only-what-asks-for-it>).

### Using FocusReference

``FocusReference`` is the imperative API for checking and requesting focus inside a view by id (the declarative `@FocusState` property wrapper is the SwiftUI-style alternative):

```swift
// The environment's focusManager is Optional: it is nil in isolated/measure
// renders and in tests that don't install a focus system.
guard let focusManager = context.environment.focusManager else { return }
let focusRef = FocusReference(id: "my-button", focusManager: focusManager)

// Check if this element is currently focused
if focusRef.isFocused {
    // render with focus indicator
}

// Programmatically request focus
focusRef.requestFocus()
```

Built-in views like ``Button`` and ``Menu`` register their own focus internally: you only need this when building custom focusable views.

## Focus in the Event Loop

The focus system handles a key in Layer 3 of the key event pipeline (<doc:KeyboardShortcuts#How-a-Key-Finds-Its-Handler> has the whole order, including the Escape pre-route and Layer 3.5):

1. A key event arrives from stdin, and the `onKeyPress` handlers on the path to the focused control are asked first, outermost first
2. Layer 0: text input, when `focusManager.hasTextInputFocus` — mutually exclusive with Layer 3
3. Layer 1 (status bar) gets first chance at everything else. A presented alert or modal publishes its own `⎋ dismiss` item here, which is what stops a page's `⎋ back` from firing underneath it
4. Layer 2: `.onKeyEvent` handlers (deepest view first); then an open pop-up menu's type select is asked (Layer 2.5), the menu holding the keyboard without the focus. In a list or a table whose current row has something for the help key to show, that key is taken here too, ahead of type select
5. Layer 3: `FocusManager` delegates to the focused view's `handleKeyEvent(_:)` (one of TUI's controls isn't offered a chord an app `.keyboardShortcut` is on, such as a list's ⌃S under your ⌘S), then handles ⇥/⇧⇥ (and ⌃⇥/⌃⇧⇥, F7/⇧F7), arrow key fallback and Page Up/Page Down/Home/End scrolling, never for another chord such as ⌥↓; an arrow, Tab, ⇧⇥, ⌃⇥, F7, ⇧F7 or paging key an app `.keyboardShortcut` is on, bare or with any modifier, goes on to Layer 3.5 instead
6. Layer 3.5: the app's `.keyboardShortcut`s, `.defaultAction` (Return) and `.cancelAction` (Escape) among them — so a default button fires only once the focused control has let the key through
7. Layer 4 (default bindings) handles quit, theme cycling, etc.

## See Also

- <doc:KeyboardShortcuts>
- <doc:CustomViews>
