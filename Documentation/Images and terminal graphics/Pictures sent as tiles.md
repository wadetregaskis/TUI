# Pictures sent as tiles

*2026-12-15. Owner ruling (PICTURE-TILING, 12-15): content-addressed tiles live in the picture store, for every
source; a tile-map or sprite API stays in tuiarcade for now.*

## Why

The store already skipped a picture whose signature had not changed. But any change resent the whole picture under
a fresh id. A game board drawn with `Canvas` changes a few cells a tick, so tuiarcade's Lanternwick resent its whole
board, about 190,000 pixels, on every move (`arcade2/perf/README.md` in the working notes). Tiling makes the cost of
a change proportional to what changed.

## What the store does

`TerminalImageStore+Tiles.swift`, called from the erased `placeholderRows(token:signature:bucket:…:tiles:pixels:)`
for a caller that passes `tiles: true`: `Canvas`, gradient backgrounds and views (`BackgroundModifier`) and picture
tracks (`TrackRenderer`: block progress bars, sliders). Those are the pictures that are redrawn as they change.

- A picture taller than one tile (`tileRows`, 4 rows of cells) whose pixels divide exactly into its cells is cut into
  tiles, each as wide as the picture. Each tile goes through the ordinary path under its own token, `"<token>#<index>"`, with a
  `TileSignature`: its own bytes, hashed.
- So, per tile:
  - An unchanged tile costs no bytes, and next to no time. `tiled[token]` keeps the last frame's pixels and each
    tile's cells, so a tile whose pixels compare equal (`memcmp`, row by row, in place) is its cells again: not
    sliced, hashed or looked up.
  - A tile identical to one held under any other token is shared through the store's bucket lookup, sent once (T6,
    "instancing").
  - A changed tile is sent under a fresh id. The old one is deleted after the frame's cells, as for whole pictures.
- `tiled[token]` remembers the whole picture's signature, size, pixels, tile tokens, and each tile's and the
  picture's rows. An unchanged whole picture returns those rows without slicing or hashing. `release(token:)`,
  `signature(heldBy:)` and `handBack()` know about it. A picture drawn whole after being tiled (or the reverse) releases the other form.
- The pixels closure runs at most once, whichever form is chosen.
- The frame writer rewrites only the cells that changed. A placeholder cell names its image, row and column, so the
  cell-span diff (`ANSIRowCells`) takes it as one cell and writes a changed tile's cells alone, not the rows it
  crosses. Before, every row a changed tile crossed was rewritten whole: nine bytes in ten of what fun's Flower
  Defence sent Ghostty.

## Why a tile is as wide as its picture

Until 2026-12-21 a tile was 8 × 4 cells, and on that day, for a few hours, a changed tile was drawn from whatever cells
the terminal already held, wherever they were (`b908a884b`, reverted). Both sent fewer bytes. Neither had been watched on
a screen, and in Ghostty the second made fun's games in pixels unplayable.

Ghostty 1.4.0 draws each **run** of picture cells (consecutive cells of a row, naming consecutive cells of one row of one
image) on its own, every frame, changed or not: about 40 µs each in the VM this was measured in. Its parser keeps up all
the while, so nothing in the output shows it. With `Tools/Profiling/ghostty_e2e.py --glass`, a 193 × 66 window, the mean
of two rounds back to back, fun's release build:

| | Written a second | Shown a second | Late (median) | A key to the glass | KB a frame | Ghostty's CPU |
|---|---|---|---|---|---|---|
| Lightfoot, cells reused | 41 | 8 | 419 ms | 488 ms | 6 | 118% |
| Lightfoot, 8 × 4 | 29 | 22 | 176 ms | 199 ms | 22 | 138% |
| **Lightfoot, full width × 4** | 40 | **37** | **19 ms** | **34 ms** | 47 | 34% |
| Duskwing, cells reused | 44 | 9 | 403 ms | 446 ms | 4 | 115% |
| Duskwing, 8 × 4 | 39 | 22 | 173 ms | 190 ms | 7 | 128% |
| **Duskwing, full width × 4** | 42 | **39** | **19 ms** | **28 ms** | 37 | 35% |
| Launcher, cells reused | 10 | 10 | 66 ms | | 13 | 72% |
| **Launcher, full width × 4** | 10 | 10 | 28 ms | | 28 | 10% |

(Lightfoot at 8 × 4 is one round: the other was disturbed. In a later pair of rounds, on a busier machine, the strips
wrote 28 to 37 frames a second and showed 27 to 34 of them, still 18 to 21 ms late, beside 8 to 11 shown with cells reused.) Lightfoot's board was 7,608 runs of 8,411 cells with cells
reused. As strips, a row of the picture is one run, however much of it changes.

**Rows a tile.** 2, 4 and 8 rows were within the noise of one another on the glass, apart from 8 sending 20–50% more and
the app writing fewer frames. A strip of 1 row cost Ghostty twice the CPU of 4 with every strip changing. 4 stays.

**What it costs.** A frame that changes a little sends the whole strip: 2 to 10 times the bytes of cells reused. In
a terminal on the same machine that is nothing to see. Over ssh on a slow line it is, and is not measured.

**The bars.** Drawing a cell beside neighbours it did not have in its image also drew thin bars along its edges: Ghostty
scales a picture linearly, over the image. See the
[terminal survey](../Terminals/Terminal%20compatibility%20survey.md#a-scaled-pictures-cells-blend-with-their-neighbours-in-the-image).

**Next, not built: edit a strip in place** (`a=f,r=1` with the changed rectangle). It would send only what changed AND
keep one run a row, and the cells need not be written again. Ghostty draws it: a made-up picture edited 40 times a second,
1.1 KB a frame, was shown 38 times a second, 16 ms late, for 15% of a core. It needs the terminal to have said it takes
frames (the handshake asks), an image no one else draws from or has copied, and a frame that is written though none of
its cells changed.

## What goes whole

- **Sixel:** there are no held images to address.
- **Pictures of 4 rows or fewer:** a tile would be the whole picture anyway.
- **Pixels that don't divide into the cells:** an `Image` resampled to an uneven size, for example.
- **`Image`, for now.** Its machinery works per image: a partly covered picture is cropped per image id (classic
  placements), a growing picture is sent at its drawn size only a few times (`Pictures kept at their drawn size.md`),
  and copies are made from one picture. Tiling it would mean redesigning all three, and a photograph rarely changes
  pixel by pixel. A first attempt failed 11 tests in those areas. Revisit after the Ghostty measurement, if a changing
  `Image` turns out to matter. A playing `Image` stays whole regardless: playback swaps the image a token names.
- **A frame of the indeterminate progress sweep:** the terminal cycles the frames by itself and nothing redraws them,
  so tiles would only add escapes and ids. Tiling turned the 72 sends into 176. It doesn't opt in.

## Open

- **Bytes by tile size, before the glass was measured.** Lanternwick in real Ghostty (deflated), 15 moves, debug build,
  bytes per board frame: whole picture 109 KB; tiles of 2 × 1 cells 89 KB; 4 × 2 50 KB; 8 × 4 51 KB; 16 × 8 51 KB. Each
  tile's escape, id and deflate header outweigh what smaller tiles save.
- **An unplaced-tile cache.** A tile hidden for a frame (under a falling piece) is let go and resent when it shows
  again. A small cache of recently unplaced tiles would keep it. This needs measurement too.
- **CPU.** The whole picture is still rasterised each changed frame (T4 makes rasterising cheaper). Only the tiles
  that changed are sliced and hashed. Keeping the last frame's pixels costs one picture's bytes more, as long as
  the canvas that drew them holds no copy of its own.
