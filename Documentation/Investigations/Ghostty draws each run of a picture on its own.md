# Ghostty draws each run of a picture on its own

*2026-12-21, Ghostty 1.4.0. A draft for Ghostty's maintainers, for the owner to post or not. Nobody else posts it. TUI's own
way round it is in [Pictures sent as tiles](../Images%20and%20terminal%20graphics/Pictures%20sent%20as%20tiles.md).*

## What happens

A picture drawn by Kitty's Unicode placeholders slows Ghostty down by the number of **runs** of placeholder cells on
screen, whatever changed and however many images there are. On a Mac, a still picture of 4,480 runs costs Ghostty 1.2 to
1.5 cores and a frame of lateness while one line of text changes; one of 1,120, a third of a core. In a macOS VM it's far
worse: 1,120 runs show 20 frames a second, 0.2 s late, and 4,480 show 6, 0.6 s late. Output is still read at full speed,
so an app can't tell.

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
is cheaper on a Mac's own GPU, but not cheap: see [On a Mac itself](#on-a-mac-itself).

## Why

`State.draw` in `src/renderer/image.zig` loops over the placements and, for each, makes a buffer of one instance
(`Buffer(shaders.Image).initFill`, then `deinit`) and calls `pass.step` once. Each run of placeholder cells is a placement.
`sample` over 4.8 s of a game with about 7,600 runs: about 2.4 s of the renderer thread was in
`-[IOGPUMetalBuffer initWithDevice:pointer:length:…]`, and 1.85 s in a wait, taken to be for a free frame of the swap chain.

The code says as much: a comment there notes that instances of one image could be drawn together.

## A patch

Written against Ghostty main at 8f8705b5d, on the local branch `image-instancing` of the clone (56152614a).

1. **One buffer a frame.** Each frame's state keeps one buffer of instances, as it does for the cells, and every
   placement's parameters are copied to it once before drawing.
2. **One draw for neighbours of the same image.** The list is already sorted by layer, then z, then image id. Each stretch
   of one image is one instanced draw that starts at a base instance, which Metal and OpenGL 4.2 both have (Ghostty asks
   for 4.3). The image shaders already read their input per instance, so they don't change. Only neighbours are joined, so
   nothing is drawn in another order.

Different images still take a draw each: the patch saves them the buffer, not the draw. A picture cut into 8 x 4-cell
images has 1,120 runs in 280 images, so it goes from 1,120 buffers and draws a frame to one buffer and 280 draws.

### What it does to the numbers

Measured on 2026-12-21: main and the patch built the same way (ReleaseFast, crash reports off, no app icon), each case run
A B B A twice, so four runs of each. Medians, with the lowest and highest in brackets. The streams send 40 frames a second;
the games draw at their own pace, about 40 to 50. The games are fun's, with TUI's tiles as they were at b908a884b.

| Case | Runs of cells | Shown a second, before | after | Late in ms, before | after | CPU before | after |
|---|---|---|---|---|---|---|---|
| Plain text, the whole screen each frame | 0 | 16 (14-16) | 16 (15-16) | 58 | 58 | 112% | 113% |
| Strips 160 x 4, 5 of 14 sent again a frame | 56 | 38 (38-39) | 38 (38-39) | 14 | 15 | 26% | 24% |
| Tiles 8 x 4, still | 1,120 | 18 (16-21) | 30 (10-40) | 190 | 15 | 98% | 4% |
| One image in runs of 2 cells | 4,480 | 6 (5-6) | 37 (16-40) | 598 | 16 | 100% | 4% |
| 4,480 different images of 2 cells | 4,480 | 6 (6-6) | 38 (36-38) | 602 | 29 | 103% | 16% |
| Lightfoot | about 7,600 | 7 (7-7) | 38 (38-40) | 492 | 18 | 110% | 15% |
| Duskwing | not counted | 10 (8-11) | 46 (41-50) | 374 | 18 | 110% | 18% |

From a key to the glass: Lightfoot 612 ms before, 30 after; Duskwing 403 before, 27 after.

**Three patched runs in the first round were shown at only 10, 16 and 21 frames a second** (two of tiles, one of the one
image), with CPU at 4% and lateness as low as in the others. They are in the table. It hasn't come back in 30 more patched
runs of those two cases (36 to 40 a second). Waits of more than 100 ms were looked for in the last 36 runs: 2 of 12 unpatched
runs of strips had one, and 1 of 24 patched runs, so they aren't the patch's alone.

**The cause isn't known.** The three were at about 21:28, by the order of the runs. fun's full test suite was running then
(21:18:12 to 21:32:44 in the slot log), but it ran through nearly all of the first round, whose other 11 patched runs were
fine. The load beside the three was 4 to 5, among the lowest of the evening, and later runs were clean at loads up to 34. So
load alone doesn't explain them; something else the suite did can't be ruled out.

### On a Mac itself

The owner ran the same two builds on their own Mac on 2026-12-22 (193 x 66 cells, A B B A, so two runs of each). Every
stream sent 40 frames a second. Lateness is the median; CPU is Ghostty's, as a share of one core.

| Case | Runs of cells | Shown a second, before | after | Late in ms, before | after | CPU before | after |
|---|---|---|---|---|---|---|---|
| Tiles 8 x 4, still | 1,120 | 40, 40 | 40, 40 | 18, 20 | 15, 13 | 35%, 35% | 11%, 10% |
| One image in runs of 2 cells | 4,480 | 40, 40 | 40, 40 | 33, 36 | 13, 17 | 121%, 124% | 6%, 7% |
| 4,480 different images of 2 cells | 4,480 | 39, 40 | 40, 40 | 41, 41 | 20, 18 | 154%, 154% | 42%, 43% |
| Strips 160 x 4, 5 of 14 sent again a frame | 56 | 40, 40 | 39, 40 | 17, 16 | 16, 16 | 29%, 29% | 27%, 26% |
| Plain text, the whole screen each frame | 0 | 17, 18 | 18, 17 | 55, 51 | 48, 51 | 105%, 104% | 104%, 105% |

**So the lost frames are the VM's.** This Mac shows nearly all of the 40 a second without the patch. What it loses there
is CPU, up to one and a half cores for a still picture, and a frame or so of lateness when there are thousands of runs.
Anything said to Ghostty should lead with these numbers, not the VM's. Rates above 40 a second weren't tried.

**The text row is something else.** It is new random characters in every cell, every frame, which no app draws, and neither
build changes it. The time is Core Text's, looking for the default font's ligatures (`sample`: OpenType GSUB lookups
under CTLine). In the VM, two runs of each, `font-feature = -calt,-liga,-dlig` takes it from 16 frames a second to 38 and
39, and from 112% of a core to 35% and 37%. Not tried on the owner's Mac. Text that repeats from frame to frame isn't
shaped again, so an ordinary app shouldn't meet this.

An earlier run that day had the same CPU within a few points, but for one unpatched run of the one image at 71%. Its watcher
had no Screen Recording permission, so it has no rates.

### That it draws the same

Five still pictures, unpatched against patched, compared pixel by pixel under the title bar: tiles, strips, one image out of
order, 240 see-through placements of six images overlapping at nine depths over and under text, and images in all three
layers, some scaled from part of an image. No pixel of a picture differs. One comparison differed by 364 pixels, all in the
line that counts frames: unpatched Ghostty was still showing frame 24 when the patched one showed the last, 39. Unpatched
against itself differs nowhere, and moving one placement one step in depth changes 95,200 pixels, so a wrong order would show.

Ghostty's own renderer tests pass on both: 117 on main, 120 with the patch's three. Joining images that differ and leaving
out the overlay each fail the test meant for it. **OpenGL is not tested:** it can't run on this Mac, and the Linux
cross-build stops in `pkg/opengl/egl.zig`, on main too.

Not written, and not needed by these numbers:

3. **Join rows.** Where a run covers the same columns of the same image as the run above it, and the next row of it, make
   the one placement taller. A whole picture is then one placement rather than one a row. It matters less after 2, which
   already draws those rows together.

## The edge of a part shows its neighbour in the image

A placement can show part of an image (`x`, `y`, `w`, `h`). Scaled up, its edges are tinged with the texels just outside
that part, because the image shader filters over the whole texture. Measured on unpatched main, with a part that has no red
in it and pure red all round it:

| Scale | Pixels tinged red |
|---|---|
| 8 x 7.65 | 4,073 of 97,920 |
| 1.2 x 1.7 | 169 of 3,264 |
| 2.8 x 2.55 | 424 of 11,424 |
| A part one texel wide, one tall, or one texel in all | 84% to 99% |
| 1:1, 0.9 x 0.85, 0.4 x 0.42 | none |

The local branch `image-sample-clamp` (025dc901c, from main) holds the sampling to the centres of the part's outermost
texels, in the Metal and the OpenGL shaders. With it, none of those parts has any red. Whole images are the same pixel for
pixel at four scales, and parts differ only within half a texel of their edges, or not at all where they aren't scaled up.

**Runs of placeholder cells are left as they were, on purpose.** The first version held those too, and a small picture scaled
up by placeholders got a seam at its rows: each run stopped at its own edge instead of blending into the next row of the same
picture. Ghostty can't tell a run whose neighbour carries on the picture from one whose neighbour is something else. So this
patch does nothing for an app that draws parts of an image out of order with placeholders, as TUI did at b908a884b.

**So it may be better not offered** (the owner's point, 2026-12-22). A part cut from a packed image wants the clamp. A
part that is a window on a larger image, as in a scroll view, wants the texels past its edge: with them it is what the
whole image would be, cropped, and two parts placed side by side have no seam. The protocol doesn't say which a part is.
The patch chooses the first for every ordinary placement, and so makes the second slightly worse where it is scaled up.
kitty blends over the whole image as unpatched Ghostty does (its master that day: `graphics.slang`, and `src_rect` in
`graphics.c`), so this is no departure from the reference. An app can avoid it by leaving a texel of padding round each
packed picture, or by sending it in an image of its own.

Ghostty's renderer tests pass (117), and the one that covers this fails when placeholder runs are held too. Both GLSL shaders
parse with the glslang that Ghostty bundles, which a misspelt name fails; they haven't run. What the clamp costs in speed
hasn't been measured.

The two patches conflict in two places in `src/renderer/image.zig`, because instancing moves the code that fills in the
shader's values. Joined by hand on the local branch `image-both` (95ff5c18f), they pass 120 tests and draw exactly what the
clamp draws alone.
