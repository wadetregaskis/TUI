# Theming Guide

Customise the visual appearance of your TUI application with palettes.

## Overview

A ``Palette`` names the 17 semantic colour roles your whole app is drawn with: backgrounds, text tiers, accents and control chrome. This guide covers applying, switching and authoring palettes, what each semantic token controls, and runtime colour editing.

- For the full catalogue, colour swatches and cycling order of TUI's 17 built-in palettes, see <doc:PaletteReference>.
- For ``Color`` modes (named, ANSI, 256-colour, RGB, OKLCh), gradients, opacity, shadows and border appearances, see <doc:AppearanceAndColors>.

To use a palette, set it on your app's root view:

```swift
ContentView()
    .palette(SystemPalette(.amber))
```

This works on any view, and applies to everything inside it.

## Built-in Palettes

Six are classic-phosphor presets inspired by CRT terminals:

| Palette | Preset | Inspiration |
|---------|--------|-------------|
| Green | `.green` | IBM 5151, Apple II |
| Amber | `.amber` | IBM 3278, Wyse 50 |
| Red | `.red` | Military terminals |
| Violet | `.violet` | Retro sci-fi displays |
| Blue | `.blue` | VFD displays |
| White | `.white` | DEC VT100, VT220 |

They are instances of ``SystemPalette``.

In addition, TUI ships recreations of the ten built-in **macOS Terminal.app**
profiles as ``AppleTerminalPalette`` — Basic, Grass, Homebrew, Man Page, Novel,
Ocean, Pro, Red Sands, Silver Aerogel and Solid Colors — built from the exact
colours those profiles ship with.

And one palette that states no colour of its own: ``LiveTerminalPalette`` draws every
role in the terminal's — its page, its foreground and its sixteen ANSI slots — so an app
takes the colours of the user's terminal profile and follows them when it changes. What
it draws before the terminal has answered TUI's startup query for those colours is in
<doc:PaletteReference>.

``PaletteRegistry/all`` lists every built-in palette (the six presets, then the ten
profiles, then the terminal's own); ``PaletteRegistry/phosphorPresets``,
``PaletteRegistry/appleTerminalProfiles`` and ``PaletteRegistry/terminalPalettes``
expose the three groups separately.

## Palette Colours in Views

Use ``Color/palette`` to access the current palette's colours:

```swift
Text("Styled text")
    .foregroundStyle(.palette.foreground)
    .background(.palette.background)
```

Or read the palette directly from the environment:

```swift
@Environment(\.palette) var palette

Text("Hello").foregroundStyle(palette.accent)
```

## Changing Palettes at Runtime

Read `\.choosePalette` from the environment, and call it with a palette, or go to the next of the built-in ones:

```swift
struct PaletteSwitcher: View {
    @Environment(\.palette) private var palette
    @Environment(\.choosePalette) private var choosePalette

    var body: some View {
        VStack {
            Text("Current: \(palette.name)")
            Button("Next Palette") { choosePalette.next() }
            Button("My Palette") { choosePalette(MyCustomPalette()) }
        }
    }
}
```

`\.chooseAppearance` does the same for the border style, and `\.chooseControlStyle` for the control style. The choice holds everywhere until the next one or the end of the run. It isn't saved: to start in it next time, keep it yourself, with `@AppStorage` say, and state it on the scene. Outside a running app, the actions do nothing.

A `.palette(_:)` modifier wins over the choice for the views inside it, so an app that switches palettes this way leaves the modifier off its scene and its root view.

People can choose a palette themselves, too, in any app: the settings panel's View tab (F2) makes the same three choices among the built-in ones, as the menu bar's View menu does, and its other tabs the rest of TUI's settings (see <doc:BuiltInSettings>). A palette the app states at the scene can't be overridden there: the choice is disabled, and says why, unless the app hands its own state to ``DisplayCommands`` (`DisplayCommands(palette: $palette)`), which the panel then chooses into as the menu does. To offer no choice at all, and to pass over a palette someone saved for every TUI program, leave the setting out: `.builtInSettings(excluding: [.palette])`.

## Creating Custom Palettes

Implement the ``Palette`` protocol for a palette with just the essential colours:

```swift
struct MyCustomPalette: Palette {
    let id = "custom"
    let name = "Custom"

    let background = Color.hex(0x1A1A2E)
    let foreground = Color.hex(0xE0E0E0)
    let accent = Color.hex(0x00D4FF)
    let success = Color.hex(0x00FF88)
    let warning = Color.hex(0xFFCC00)
    let error = Color.hex(0xFF4444)
    let info = Color.hex(0x44AAFF)
    let border = Color.hex(0x333355)

    // Optional: override defaults for statusBarBackground,
    // appHeaderBackground, overlayBackground,
    // foregroundSecondary, foregroundTertiary, foregroundQuaternary,
    // focusBackground, cursorColor, fieldBackground
}
```

## Palette Colour Properties

A ``Palette`` defines 17 colour tokens — 8 required (`background`, `foreground`, `accent`, `border`, `success`, `warning`, `error`, `info`) and 9 optional with defaults derived from them:

| Category | Tokens | Purpose |
|----------|--------|---------|
| **Background** | `background`, `statusBarBackground`, `appHeaderBackground`, `overlayBackground` | App background, chrome bars, overlays |
| **Foreground** | `foreground`, `foregroundSecondary`, `foregroundTertiary`, `foregroundQuaternary` | Primary through quaternary (dimmest) text, plus control tracks |
| **Accent** | `accent` | Interactive elements, highlights, status bar shortcut keys, an on switch's track |
| **Semantic** | `success`, `warning`, `error`, `info` | Status indicators, alert titles, destructive actions (`error`), and default indeterminate `.gradient` stops |
| **UI Elements** | `border`, `focusBackground`, `cursorColor`, `fieldBackground` | Borders, focused-row highlight, text cursor, editable-field surface |
| **Scheme** | `colorScheme` | Whether the palette paints a light page or a dark one |

The header and the status bar are one material: `statusBarBackground` defaults to `appHeaderBackground` (which in turn defaults to `background`), so a palette states its chrome tone once and both ends of the page take it. Override `statusBarBackground` only when the two ends should differ.

Semantic colours such as `Color.palette.accent` resolve against `EnvironmentValues.palette` at render time, so switching palettes restyles every view without changing view code.

## Light and dark

A palette is light or dark by its page: its `colorScheme` defaults to whatever its
`background` reads as, and is what ``EnvironmentValues/colorScheme`` answers, so a
view that reads `\.colorScheme` follows the palette in force. Pin it for a subtree
with `.environment(\.colorScheme, .dark)`.

The person running the app can ask for more from the colours too, with the View
menu's Increase Contrast and Differentiate Without Colour items (or
`TUI_INCREASE_CONTRAST` and `TUI_DIFFERENTIATE_WITHOUT_COLOR`, see
<doc:EnvironmentVariables>). Increase Contrast sets
``EnvironmentValues/colorSchemeContrast`` to `.increased` for your views to read;
Differentiate Without Colour makes TUI's own controls mark focus, selection and
disabled state as they do on a terminal with no colour, over their colours. See
<doc:AppearanceAndColors> for the colour system itself.

## What built-in controls draw with

Every built-in control draws with the palette's roles, so a palette you write, or
one of the built-ins, restyles all of them. A control uses a literal colour only
when the colour is its content, not its chrome.

- **Text and labels**: `foreground`. It is text's default colour, and a
  ``StatusBar``'s labels use it while ``StatusBar/labelColor`` is `nil`.
- **Shortcut keys in the status bar**: `accent`, while
  ``StatusBar/highlightColor`` is `nil`. A colour you set there, on the view or on
  ``StatusBarState``, is drawn as you set it.
- **The unlit part of a track**: `foregroundTertiary`, in a ``Slider``, a
  ``ProgressView`` and a ``Gauge``; their filled part is `foregroundSecondary`.
- **A switch that is off** (``SwitchToggleStyle``): its track is
  `foregroundTertiary`, moved only as far as it takes to stand off both the page,
  which the knob is drawn in, and the accent, which the track turns when the
  switch is on. A disabled switch fades that track halfway toward the page.
  Under `.controlStyle(.lines)` a switch has no track: its knob is
  `foregroundTertiary` when off and `accent` when on, between caps in the
  lines' ink. A scroll track is `foregroundQuaternary`, separated the same way.
- **A label on a surface the control did not choose**: the active tab's label in
  a ``TabView``, the check mark on the swatch under the cursor in
  ``ColorPickerPanel``'s grids, and the index numbers on its 256-colour grid. These use
  ``Palette/readableText(on:)`` for the surface: whichever of `foreground` and
  `background` reads better there, or `foreground` where `background` is one the
  terminal paints, which is never drawn as text, or where the surface's colour
  can't be measured, as with ``Color/default``. A focused tab strip breathes the active label
  toward the accent. Where the two are too close to see apart, as on White, whose
  accent is white, the accent end moves just far enough to be seen.
- **The indeterminate ``IndeterminateStyle/gradient(_:)`` bar with no stops**:
  `error`, `warning`, `success`, `info` and `accent`, in that order. The accent is
  among them, so `.tint` still reaches the bar.
- **Alerts and destructive actions**: the warning, error, info and success alert
  presets draw their titles in the role of the same name. A destructive button or
  menu item is drawn in `error`.

A role's alpha comes with it, so a faded palette fades the controls drawn with
it.

These stay literal on purpose:

- **Content**: an ``Image``'s pixels; the colour being edited in a colour picker;
  the swatch sets (Greyscale, Named, Web Safe, Crayons) and the 256-colour grid's
  cells; ``GradientEditorPanel``'s preset gradients; any gradient you supply.
  The colour is what these show, so a theme must not change it.
- **Identity**: ``ChannelCurveEditorPanel``'s red, green and blue curves, and
  ``ToneCurveEditorPanel``'s strip of input greys. They say which channel or
  which tone you are looking at, which a theme would not know.
- **Fallbacks for input that has no colour**: an empty gradient, or an animated
  colour with no frames.
- **The frame-dump debug overlay** (`TUI_DEBUG_FRAME_DUMP=1`), a diagnostic.

## Editing Colours at Runtime

Two controls edit a `Binding<Color>`, mirroring SwiftUI's `ColorPicker`:

- ``ColorPicker`` — a **compact, inline** editor: a live swatch plus one slider
  per RGB channel, and one for opacity unless you pass `supportsOpacity: false`. Good for a settings row where a full panel would be overkill.

  ```swift
  @State private var tint: Color = .rgb(80, 160, 255)
  ColorPicker("Accent", selection: $tint)
  ```

- ``ColorPickerPanel`` — the **full modal editor**, the terminal analogue of
  macOS's colour panel: a live preview plus tabs for the **RGB / HSL / HSB /
  CMYK** colour models (one slider per channel), a **Semantic** tab that selects
  a palette role (`.semantic(role)`, so the colour tracks the theme), a **256**
  tab showing the xterm palette as an arrow-navigable grid, and **Greyscale**,
  **Named**, **Web Safe** and **Crayons** tabs for picking from those curated
  sets.

  Present it with ``View/modal(isPresented:onDismiss:content:)``. The modal is centred and
  dims the whole screen no matter where it is attached, so you can hang it off any
  subtree — there is no need to host it from a special root:

  ```swift
  @State private var colour: Color = .rgb(80, 160, 255)
  @State private var editing = false

  Button("Edit colour…") { editing = true }
      .modal(isPresented: $editing) {
          ColorPickerPanel("Accent", selection: $colour, isPresented: $editing)
      }
  ```

  It edits the binding **live** (the preview and anything bound to `colour`
  update as you drag). "Done" keeps the result; "Cancel", `Esc` or any other
  dismissal puts back the colour the panel opened with. See the example app's Theme
  page, which edits the live app-wide palette with both controls.
