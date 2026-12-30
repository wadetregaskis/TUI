# Pictures sent as tiles

*2026-12-15. Owner ruling (PICTURE-TILING, 12-15): content-addressed tiles live in the picture store, for every
source; a tile-map or sprite API stays in fun for now.*

## Why

The store already skipped a picture whose signature had not changed. But any change resent the whole picture under
a fresh id. A game board drawn with `Canvas` changes a few cells a tick, so fun's Lanternwick resent its whole
board, about 190,000 pixels, on every move (`arcade2/perf/README.md` in the working notes). Tiling makes the cost of
a change proportional to what changed.

## What the store does

`TerminalImageStore+Tiles.swift`, called from the erased `placeholderRows(token:signature:bucket:…:tiles:pixels:)`
for a caller that passes `tiles: true`: `Canvas`, gradient backgrounds and views (`BackgroundModifier`) and picture
tracks (`TrackRenderer`: block progress bars, sliders). Those are the pictures that are redrawn as they change.

- A picture taller than one tile (`tileRows`, 4 rows of cells) whose pixels divide exactly into its cells is cut into
  tiles, each as wide as the picture (or split horizontally into bands of at most 297 columns on Kitty virtual-placement
  terminals when wider than `KittyGraphics.maximumCellExtent`, since each strip already indexes its own rows from 0).
  Each tile goes through the ordinary path under its own token, `"<token>#<index>"`, with a `TileSignature`: its own
  bytes, hashed.
- A shorter picture is sent whole at first, so that equal ones (a list of the same gradient) share an image without
  their pixels being made or hashed. Where the terminal edits pictures, its first change makes it one tile, and each
  change after that is [edited in place](#edited-in-place): a board drawn in bands, a progress bar, a slider's track.
- So, per tile:
  - An unchanged tile costs no bytes, and next to no time. `tiled[token]` keeps the last frame's pixels and each
    tile's cells, so a tile whose pixels compare equal (`memcmp`, row by row, in place) is its cells again: not
    sliced, hashed or looked up.
  - A tile identical to one held under any other token is shared through the store's bucket lookup, sent once (T6,
    "instancing").
  - A changed tile is sent under a fresh id, and the old one deleted after the frame's cells, as for whole pictures; or
    it is [edited in place](#edited-in-place).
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

## Edited in place

*2026-12-22. `TUI_GRAPHICS_EDITS=0` turns it off.*

A changed strip under a new id costs its four rows of cells too, about 8 bytes a cell, which is most of what a game
sends. So where the terminal can draw over a picture it holds (`a=f,r=1,X=1`, with a box), the strip keeps its image and
its cells, and only the pixels that changed are sent: the smallest box that holds every one of them, deflated
(`TerminalImageStore+Edits.swift`).

**Compressed quickly** (2026-12-23; large-payload probe 2026-12-30). What takes the last frame's place, as an edit or
under a new id, is deflated at zlib's level 3; a picture sent for the first time at 6 (`SystemZlib.Effort`), except
payloads over 256 KB, which probe a 64 KB middle slice at level 3 first and send raw if it shrinks by less than 10%
(high-entropy photographs) or deflate whole at level 3 otherwise. Three of fun's games at 193 × 66 cells in Ghostty,
160 strips each, zlib alone, for one strip:

| Game | Raw | Level 6 | Level 3 | Level 1 |
|---|---|---|---|---|
| Lightfoot | 66 KB | 0.9 KB, 0.20 ms | 1.1 KB, 0.06 ms | 1.3 KB, 0.06 ms |
| Flower Defence | 138 KB | 1.5 KB, 0.39 ms | 2.0 KB, 0.12 ms | 2.1 KB, 0.14 ms |
| Watchfire | 307 KB | 2.1 KB, 0.68 ms | 3.6 KB, 0.30 ms | 3.8 KB, 0.28 ms |

So level 1 is no quicker and larger. What it costs is bytes: at most 1.7 times as many (Watchfire), which matters only
over a slow connection.

**When.** An image named by a cell anywhere shows the edit, and nothing that was made from it does. So an image is edited
only if one strip's own cells are all it has to do with. The strip takes a new image, as before, if:

- another view or strip draws its image, or one is held for a zoom's still (`hold(picturesIn:for:)`). A strip that wants
  pixels an image already has shares it: this is looked for first, and such an image is pinned before any strip is sent,
  so one strip's edit can't take the pixels a later one is about to share;
- it has a copy (a tint, a veil), or ever lent its pixels to a frost or a scaled placement. The copy could be made again,
  but the rows a layer drew over it may be kept from one frame to the next by the text of the row beneath, and an edit
  leaves that text as it was. A new id changes it. The new image has no copy, so once the layer has gone, the strip is
  edited from its second change on;
- the terminal plays it, or hasn't been sent it yet (a picture drawn twice before a frame is written);
- its size changed, or pictures go by classic placement or Sixel, or the terminal isn't known to edit.

**Sharing.** The edited image is filed under its new pixels in the same step. In the same frame, the next to ask for those
shares it, and the next to ask for the old ones is sent them.

**In the frame.** A new image goes ahead of the frame's synchronized update, since it shows nothing until a cell names it.
An edit shows as it is read, so it goes inside, with the cells and before the deletes: otherwise a board would change
before its score, and one strip of it before the next. A frame that only edits has no row to write, and is held all the
same. A terminal with no synchronized updates shows the strips change one by one, as it shows rows.

**Sent again.** The hand-back (a suspend, an external stop, a program given the terminal) forgets every image, and drops
the edits not yet written. The next frame sends each strip whole, from the pixels its view draws then.

**Asking.** The handshake adds a frame to a one-pixel picture and then edits the first, and believes only a terminal that
names both. A terminal may acknowledge what it doesn't draw, and here the picture would then be wrong and stay so, so
the answer was not acted on until an edited picture had been seen on Ghostty's screen
(`TerminalClient.pictureEditsTrustHandshake`). What is known of each terminal:
[the terminal survey](../Terminals/Terminal%20compatibility%20survey.md#editing-a-picture-where-it-stands). To check
another, run `Tools/TerminalProbes/picture_edit_probe.py` in it and look: each pair must be the same.

**Measured** (release build, a `Canvas` of 160 × 56 cells redrawn 30 times a second, 16 × 34 pixels a cell stated, a
pseudo-terminal that answers nothing; the median of three 10-second runs each, alternated. What the app writes and the
time it takes, not what a terminal does with it):

| | New image | Edited |
|---|---|---|
| A 6-cell block moves: KB a frame | 8.8 | 0.23 |
| CPU a frame | 7.4 ms | 5.8 ms |
| All of it changes: KB a frame | 119 | 27.6 |
| CPU a frame | 27.6 ms | 20.7 ms |

In Ghostty 1.4.0 (2026-12-22, macOS 15.8.4 in a VM), games of 193 × 66 cells that draw one `Canvas`, a key held, read off the
screen; two alternated runs each, their mean:

| | New images: KB a frame, frames shown a second, Ghostty's CPU | Edited |
|---|---|---|
| A runner in pixel art, 156 × 54 cells | 42, 36, 22% | 4.2, 42, 15% |
| The same with large emoji | 22, 40, 15% | 7.0, 36, 12% |
| A board of 64 large emoji, a cursor moved over it | 453, 18, 50% | 76, 35, 24% |

The pixels are the same bytes when all of it changes: what goes is the cells. The box is worth finding: deflated, an
edit of the moving block was 118 bytes, and the whole rows holding it 1,281. With all of it changing they were level.

**Leaving marks out of the cells instead** (not built), for a terminal without edits. Kitty's protocol lets a cell omit
its row and column where it follows on from the cell to its left, and Ghostty 1.4.0's source does the same. Two doubts
stop it: iTerm2 draws nothing for a cell short of its third mark, and whether it takes a cell with none was never
measured; and a cell that leans on its left neighbour is wrong once something else is written over that neighbour, which
the frame writer's cell-by-cell diff does.

## What goes whole

- **Sixel:** there are no held images to address.
- **Pictures of 4 rows or fewer:** a tile would be the whole picture anyway.
- **Pixels that don't divide into the cells:** an `Image` resampled to an uneven size, for example.
- **`Image`, for now.** Its machinery works per image: a partly covered picture is cropped per image id (classic
  placements), a growing picture is sent at its drawn size only a few times ([Pictures kept at their drawn size](<Pictures kept at their drawn size.md>)),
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
