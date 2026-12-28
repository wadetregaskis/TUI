# Palette Reference

A reference for all built-in colour palettes, their tokens, and their cycling order.

## Overview

This is the reference catalogue for TUI's **17 built-in palettes** and their cycling order: 6 classic-phosphor presets via ``SystemPalette``, 10 ``AppleTerminalPalette`` recreations of the built-in macOS Terminal.app profiles, and ``LiveTerminalPalette``, which states no colour of its own and draws in the user's terminal's.

- To apply, switch or author custom palettes, and to see all 17 semantic ``Palette`` tokens and which controls draw with each, see <doc:ThemingGuide> (<doc:ThemingGuide#Palette-Colour-Properties>, <doc:ThemingGuide#What-built-in-controls-draw-with>).
- For ``Color`` modes, gradients, opacity, shadows and border appearances, see <doc:AppearanceAndColors>.

People can cycle through these palettes at runtime by pressing `t` once the app turns that on with `statusBarSystemItems(theme: true)`, or pick one in the settings panel (F2; see <doc:BuiltInSettings>).

On a terminal with 256 or 16 colours, every colour is drawn as the nearest one the terminal has, and at 16 two of a palette's colours can become the same one: some palettes' grey becomes their text. None becomes the page: text, a border or an accent that would is drawn in the nearest colour that shows. Where the colour a control says a state in becomes the colour it rests in, the control says the state as it does on a terminal with no colour: a focused control shows its label in reverse video, and a disabled one is drawn faint. This needs nothing from your palette, built-in or your own.

## Classic-Phosphor Presets

``SystemPalette`` generates six classic-phosphor presets from hand-tuned HSL parameters:

@Image(source: "palette-phosphor-swatches.svg", alt: "Colour swatches for TUI's six classic-phosphor SystemPalette presets: Green, Amber, Red, Violet, Blue and White, showing background, foreground, secondary and tertiary foreground, accent, success, warning, error and info colours.")

### Green (Default)

Inspired by P1 phosphor CRT monitors (IBM 5151, Apple II). This is the default palette.

**Preset:** ``SystemPalette/Preset/green`` · **ID:** `"green"`

#### Core Colours

| Token | Description |
|-------|-------------|
| `background` | Near-black with green tint |
| `foreground` | Classic phosphor green |
| `foregroundSecondary` | Dimmer green |
| `foregroundTertiary` | Subtle green |
| `accent` | Bright green highlight |

#### Semantic Colours

| Token | Description |
|-------|-------------|
| `success` | Same hue as foreground |
| `warning` | Yellow-green shift |
| `error` | Orange-red contrast |
| `info` | Cyan-green tint |

#### UI Elements

| Token | Description |
|-------|-------------|
| `border` | Dark green |
| `statusBarBackground` | Very dark green |

### Amber

Inspired by P3 phosphor CRT monitors (IBM 3278, Wyse 50). Warm amber tones reminiscent of 1980s terminals.

**Preset:** ``SystemPalette/Preset/amber`` · **ID:** `"amber"`

#### Core Colours

| Token | Description |
|-------|-------------|
| `background` | Near-black with warm tint |
| `foreground` | Classic amber phosphor |
| `foregroundSecondary` | Dimmer amber |
| `foregroundTertiary` | Subtle amber |
| `accent` | Bright amber highlight |

#### Semantic Colours

| Token | Description |
|-------|-------------|
| `success` | Bright gold |
| `warning` | Light amber |
| `error` | Orange-red contrast |
| `info` | Warm yellow |

### White

Inspired by P4 phosphor CRT monitors (DEC VT100, VT220). Clean monochrome with cool undertones.

**Preset:** ``SystemPalette/Preset/white`` · **ID:** `"white"`

#### Core Colours

| Token | Description |
|-------|-------------|
| `background` | Near-black with blue tint |
| `foreground` | Off-white text |
| `foregroundSecondary` | Light grey |
| `foregroundTertiary` | Medium grey |
| `accent` | Pure white highlight |

#### Semantic Colours

| Token | Description |
|-------|-------------|
| `success` | Pastel green |
| `warning` | Pastel amber |
| `error` | Pastel red |
| `info` | Pastel blue |

### Red

Inspired by military and night-vision-friendly displays. Preserves scotopic (night) vision.

**Preset:** ``SystemPalette/Preset/red`` · **ID:** `"red"`

#### Core Colours

| Token | Description |
|-------|-------------|
| `background` | Near-black with red tint |
| `foreground` | Bright red text |
| `foregroundSecondary` | Dimmer red |
| `foregroundTertiary` | Subtle red |
| `accent` | Light red highlight |

#### Semantic Colours

| Token | Description |
|-------|-------------|
| `success` | Light orange, lighter than `warning` |
| `warning` | Orange tint |
| `error` | Pure white (maximum contrast) |
| `info` | Soft pink |

### Violet

An algorithmically generated palette based on HSL colour theory with a base hue of 270°. All colours are derived from this single hue using saturation and lightness variations.

**Preset:** ``SystemPalette/Preset/violet`` · **ID:** `"violet"`

#### How the Violet Preset Works

The violet preset takes a base hue (270°) and derives all colour tokens using HSL relationships:

- **Background**: Base hue at very low lightness (3%) with reduced saturation
- **Foregrounds**: Base hue at medium-high lightness (40–70%)
- **Accent**: Base hue at high lightness (78%) with high saturation
- **Semantic colours**: green, amber and red for success, warning and error, as every other preset reads them, and `info` at base − 60° (analogous cool).

#### Violet Token Values

| Token | HSL | Description |
|-------|-----|-------------|
| `background` | hsl(270, 30%, 3%) | Near-black with violet tint |
| `foreground` | hsl(270, 80%, 70%) | Light violet text |
| `foregroundSecondary` | hsl(270, 70%, 55%) | Medium violet |
| `foregroundTertiary` | hsl(270, 60%, 40%) | Dim violet |
| `accent` | hsl(270, 85%, 78%) | Bright lavender |
| `success` | hsl(150, 70%, 65%) | Green |
| `warning` | hsl(45, 80%, 70%) | Amber |
| `error` | hsl(355, 85%, 65%) | Red |
| `info` | hsl(210, 70%, 70%) | Sky blue (270−60=210°) |
| `border` | hsl(270, 55%, 25%) | Dark purple border |
| `statusBarBackground` | hsl(270, 35%, 7%) | Very dark violet (the header's tone too) |

### Blue

Inspired by vintage vacuum fluorescent displays (VFDs). The characteristic bright cyan-blue glow.

**Preset:** ``SystemPalette/Preset/blue`` · **ID:** `"blue"`

#### Core Colours

| Token | Description |
|-------|-------------|
| `background` | Near-black with blue tint |
| `foreground` | Bright VFD blue |
| `foregroundSecondary` | Medium blue |
| `foregroundTertiary` | Dim blue |
| `accent` | Lighter blue highlight |

#### Semantic Colours

| Token | Description |
|-------|-------------|
| `success` | Cyan-blue |
| `warning` | Light cyan |
| `error` | Orange-red contrast |
| `info` | Pale blue |

## Terminal.app Profiles

``AppleTerminalPalette`` recreates the ten profiles that ship with macOS Terminal.app. The defining colours — background, text, bold text, cursor and selection — are the exact sRGB values from Terminal.app's bundled profile files; TUI derives the remaining semantic roles from them (the foreground ladder steps toward the background, `accent` comes from the bold/cursor/selection colours, `focusBackground` is the profile's selection colour, and `success`/`warning`/`error`/`info` are readable green/amber/red/blue tuned to the background's lightness).

@Image(source: "palette-terminal-swatches.svg", alt: "Colour swatches for TUI's ten AppleTerminalPalette profiles: Basic, Grass, Homebrew, Man Page, Novel, Ocean, Pro, Red Sands, Silver Aerogel and Solid Colors, showing background, foreground, secondary and tertiary foreground, accent, success, warning, error and info colours.")

| Profile | Case | ID | Scheme |
|---------|------|----|--------|
| Basic | ``AppleTerminalPalette/Profile/basic`` | `"appleTerminal.basic"` | Light |
| Grass | ``AppleTerminalPalette/Profile/grass`` | `"appleTerminal.grass"` | Dark |
| Homebrew | ``AppleTerminalPalette/Profile/homebrew`` | `"appleTerminal.homebrew"` | Dark |
| Man Page | ``AppleTerminalPalette/Profile/manPage`` | `"appleTerminal.manPage"` | Light |
| Novel | ``AppleTerminalPalette/Profile/novel`` | `"appleTerminal.novel"` | Light |
| Ocean | ``AppleTerminalPalette/Profile/ocean`` | `"appleTerminal.ocean"` | Dark |
| Pro | ``AppleTerminalPalette/Profile/pro`` | `"appleTerminal.pro"` | Dark |
| Red Sands | ``AppleTerminalPalette/Profile/redSands`` | `"appleTerminal.redSands"` | Dark |
| Silver Aerogel | ``AppleTerminalPalette/Profile/silverAerogel`` | `"appleTerminal.silverAerogel"` | Light |
| Solid Colors | ``AppleTerminalPalette/Profile/solidColors`` | `"appleTerminal.solidColors"` | Light |

```swift
ContentView()
    .palette(AppleTerminalPalette(.homebrew))
```

A light profile is a light palette: ``EnvironmentValues/colorScheme`` answers `.light` under it, for every view that reads it. None of these palettes changes with Increase Contrast (`TUI_INCREASE_CONTRAST`); that sets ``EnvironmentValues/colorSchemeContrast`` for your own views to read, as <doc:ThemingGuide> says.

## Terminal

``LiveTerminalPalette`` is the one built-in that names no colour of its own: every role is a colour the user's terminal decides, so an app drawn with it matches the rest of their terminal and follows their profile when they change it.

**ID:** `"terminal.live"` · **Name:** `"Terminal"`

| Token | Value | Emitted as |
|-------|-------|------------|
| `background`, `statusBarBackground`, `appHeaderBackground` | ``Color/clear`` — the terminal's own page | SGR 49 |
| `overlayBackground`, `foreground` | ``Color/default`` | 49 as a fill, 39 as ink |
| `foregroundSecondary` / `foregroundTertiary` / `foregroundQuaternary` | ``Color/default`` at 75% / 55% / 38% | 39, a real dimming once the terminal reports its page |
| `accent`, `cursorColor` | ``Color/ansi(_:)`` blue | SGR 34 |
| `success` / `warning` / `error` / `info` | ``Color/ansi(_:)`` green / yellow / red / cyan | 32 / 33 / 31 / 36 |
| `border` | ``Color/ansi(_:)`` bright black | SGR 90 |

`focusBackground` and `fieldBackground` are left to their derived defaults, which step off that page once it is known.

TUI asks the terminal for these colours at startup (OSC 10, 11 and 4). Until it answers — and some hosts never do — none of them can be *measured*: a colour with no RGB cannot be dimmed, tinted, blended or checked for contrast. The framework then draws what it can state exactly rather than guessing a value:

- the three dimmer text tiers are the terminal's plain foreground, SGR 39, undimmed;
- a control's face is the page, so it shows nothing, and a hover lifts the label's ink to another *name* (a slot's bright twin) instead of tinting a fill;
- a highlight that would have been a tint — a cursor row, a text selection, a menu's highlight bar — is drawn in reverse video over the palette's own pair;
- a focus breath holds still at its bright end, and a control that rests in that colour (a checked checkbox, a link) reverses its label instead;
- a disabled control, whose grey can't be mixed either, is drawn faint, as on a terminal with no colour.

Once the terminal answers, every one of those measures and the palette behaves like any other. Where the terminal's bright black is its page's own colour, as in Solarized Dark, borders take the faintest text tier's colour instead, so they can be seen. The colours are still *emitted* as slots and 39/49, so they keep following the user's profile; the report only says what they paint.

```swift
ContentView()
    .palette(LiveTerminalPalette())
```

## Palette Cycling Order

When pressing `t` to cycle themes (opt-in — see above), palettes rotate in this order: the phosphor presets first, then the Terminal.app profiles, then the terminal's own colours.

| # | Palette | Preset / Profile |
|---|---------|------------------|
| 1 | Green (default) | `.green` |
| 2 | Amber | `.amber` |
| 3 | Red | `.red` |
| 4 | Violet | `.violet` |
| 5 | Blue | `.blue` |
| 6 | White | `.white` |
| 7 | Basic | `.basic` |
| 8 | Grass | `.grass` |
| 9 | Homebrew | `.homebrew` |
| 10 | Man Page | `.manPage` |
| 11 | Novel | `.novel` |
| 12 | Ocean | `.ocean` |
| 13 | Pro | `.pro` |
| 14 | Red Sands | `.redSands` |
| 15 | Silver Aerogel | `.silverAerogel` |
| 16 | Solid Colors | `.solidColors` |
| 17 | Terminal | `LiveTerminalPalette()` |

## Topics

### Protocols

- ``Palette``

### Palettes

- ``SystemPalette``
- ``AppleTerminalPalette``
- ``LiveTerminalPalette``

### Colour System

- ``Color``
- ``StyleAttributes``

