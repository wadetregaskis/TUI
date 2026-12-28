# Focus effect on a focusable view: what the probe could and could not read

Asked by the owner on 2026-12-27 (TUI-DEVIATIONS-UNRULED b): measure SwiftUI for deviation I15 before it is ruled
on. I15 says that on macOS a view made focusable with `focusable(_:interactions:)` is drawn with a focus ring
round it while it has the focus, on the word of Apple's documentation of `focusEffectDisabled(_:)`.

`focusring.swift` ran on macOS 15.8.5 (24H350) with Xcode's Swift 6.2.4 on 2026-12-27; `focusring.out` is what
it printed.

## Read

- A `focusable()` view takes the focus without being asked: with nothing written to the `@FocusState`, SwiftUI
  already says it is focused, and the window's first responder is SwiftUI's own `KeyViewProxy`.
- `focusable(true, interactions: .edit)` is focused likewise. `focusable(true, interactions: .activate)` is not,
  even when the `@FocusState` is written: the window stays its own first responder. (That is the documented
  rule that a view focusable only for activation takes the focus only with keyboard navigation turned on in
  System Settings, which it is not on this Mac.)
- The first responder's `focusRingType` is the default and its `focusRingMaskBounds` is empty, so AppKit is not
  asked to draw a ring for it: if SwiftUI draws one, it draws it itself.
- No view and no layer is added under the window's frame view for the focused `focusable()` view, and no pixel
  of the bitmap `cacheDisplay` draws is other than white, inside the view, in a 6-point band round it or
  anywhere else. `focusEffectDisabled()` changes none of that.

## Not read: the ring itself

Every case prints `window is key: false`. A focus ring is drawn only in the key window of the active app, and a
probe run from a shell is not made active: `NSApp.activate(ignoringOtherApps: true)` was tried under both
`.accessory` and `.regular` activation policies and left `NSApp.isActive` false, with the window not key. The
comparison case shows what that costs: a focused `TextField`, which certainly has a ring in a key window, has
no pixel in the band either. So the absence of a ring here says nothing about a key window, and whether SwiftUI
draws a ring round a focused `focusable()` view was **not measured**.

To measure it a person has to run the probe's first two cases in a window on screen and look, or the probe has
to be run from an app the system will make active (and the screen captured, which needs the Screen Recording
permission): neither can be done from a lane.
