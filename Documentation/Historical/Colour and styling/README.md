# Colour and styling: how it came to be

Colours and how text is styled. The live designs are in [Colour and styling](<../../Colour and styling/>). Each story has the record of its decisions below it (see the [Historical README](../README.md) for the arrangement).

| Story | In short |
|---|---|
| [Content levels, foreground styles and legibility weight](<Content levels, foreground styles and legibility weight.md>) | With no foreground style above, the levels are the palette's; under one, they are that style at decreasing strength, composited at the cell (at 16 colours the faintest vanish: A-EFFECTS-1, in the pixel effects story).  |
| [Named colours, asset catalogues and dark values](<Named colours, asset catalogues and dark values.md>) | SwiftUI's named colours take Apple's dark values under a dark colour scheme, resolved where they are drawn (NAMED-COLOURS-DARK, reversing the 09-15 "light values for now").  |
| [Opacity as composition (build log)](<Opacity as composition (build log).md>) | Full chronological build log (§1–§125) for opacity composition, three-channel blending, glyph contest rules, non-RGB fallbacks, breathing-run claims, blend modes, and materials. Live architectural reference: [Opacity as composition](<../../Colour and styling/Opacity as composition.md>). |
| [Gradients where a colour is accepted (build log)](<Gradients where a colour is accepted (build log).md>) | Full chronological build log (§1–§23) for `ShapeStyle`, gradient resolution, extents, colour-space interpolation, container coverage, and animations. Live architectural reference: [Gradients where a colour is accepted](<../../Colour and styling/Gradients where a colour is accepted.md>). |
