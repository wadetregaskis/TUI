# Ghostty draws each run of a picture on its own

*2026-12-21, Ghostty 1.4.0. A draft for Ghostty's maintainers, for the owner to post or not. Nobody else posts it. TUI's own
way round it is in [Pictures sent as tiles](../Images%20and%20terminal%20graphics/Pictures%20sent%20as%20tiles.md).*

## What happens

A picture drawn by Kitty's Unicode placeholders slows Ghostty down by the number of **runs** of placeholder cells on
screen, whatever changed and however many images there are. With about a thousand runs the renderer thread holds a whole
core and shows 20 frames a second, 0.2 s late; with 4,480 it shows 6, 0.6 s late. Output is still read at full speed, so
an app can't tell.

An app reaches a thousand runs easily: a picture cut into 8 x 4-cell images, so that only what changes is sent, has 1,120
in 160 x 56 cells.

## How to see it

`Tools/Profiling/picture_streams.py` writes a still picture in images of a given width, and one line of text that changes
40 times a second; `Tools/Profiling/ghostty_e2e.py --replay` plays it in a Ghostty with default settings, 193 x 66 cells:

| Image width in cells | Runs | Shown a second | Median lateness | CPU |
|---|---|---|---|---|
| 160 | 56 | 38 | 16 ms | 10% |
| 20 | 448 | 39 | 30 ms | 61% |
| 8 | 1,120 | 20 | 195 ms | 98% |
| 2 | 4,480 | 6 | 597 ms | 98% |

One image with its cells out of order, in runs of 2, does the same as 4,480 images of 2 cells (6 a second).

**These are from a macOS VM on an M4 Max, with a paravirtual GPU.** There, making a buffer is a call out of the VM. It
has not been measured on a Mac's own GPU, where it should be much cheaper; that should be checked before anything is posted.

## Why

`State.draw` in `src/renderer/image.zig` loops over the placements and, for each, makes a buffer of one instance
(`Buffer(shaders.Image).initFill`, then `deinit`) and calls `pass.step` once. Each run of placeholder cells is a placement.
`sample` over 4.8 s of a game with about 7,600 runs: about 2.4 s of the renderer thread was in
`-[IOGPUMetalBuffer initWithDevice:pointer:length:…]`, and 1.85 s in a wait, taken to be for a free frame of the swap chain.

The code says as much: a comment there notes that instances of one image could be drawn together.

## A patch

Not written or built: this is from reading the source on the web.

1. **One buffer a layer.** In `State.draw`, fill one `[]shaders.Image` with the layer's drawable placements and make one
   buffer from it, or keep a growing one in the frame's state, as the cell buffers are.
2. **One draw for neighbours of the same image.** The list is already sorted by layer, then z, then image id, so equal
   images are adjacent at one z. Draw each such stretch with `Step.Draw.instance_count`. `Step` has no first instance, so
   it needs a base-instance or buffer-offset field; and the image shader has to read its instance by instance id, if it
   does not already.
3. **Join rows.** Where a run covers the same columns of the same image as the run above it, and the next row of it, make
   the one placement taller. A whole picture is then one placement rather than one a row, on any GPU.

The first alone removes most of the cost seen here. The third helps every app that draws pictures by placeholders.
