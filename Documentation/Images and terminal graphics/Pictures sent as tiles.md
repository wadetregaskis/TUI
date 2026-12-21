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

- A picture larger than one tile (`tileCells`, 8 × 4 cells) whose pixels divide exactly into its cells is cut into
  tiles of whole cells. Each tile goes through the ordinary path under its own token, `"<token>#<index>"`, with a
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

## What goes whole

- **Sixel:** there are no held images to address.
- **Pictures of one tile or less:** a tile would be the whole picture anyway.
- **Pixels that don't divide into the cells:** an `Image` resampled to an uneven size, for example.
- **`Image`, for now.** Its machinery works per image: a partly covered picture is cropped per image id (classic
  placements), a growing picture is sent at its drawn size only a few times (`Pictures kept at their drawn size.md`),
  and copies are made from one picture. Tiling it would mean redesigning all three, and a photograph rarely changes
  pixel by pixel. A first attempt failed 11 tests in those areas. Revisit after the Ghostty measurement, if a changing
  `Image` turns out to matter. A playing `Image` stays whole regardless: playback swaps the image a token names.
- **A frame of the indeterminate progress sweep:** the terminal cycles the frames by itself and nothing redraws them,
  so tiles would only add escapes and ids. Tiling turned the 72 sends into 176. It doesn't opt in.

## Open

- **Tile size: measured, 8 × 4 stays.** Lanternwick in real Ghostty (deflated), 15 moves, debug build, bytes per
  board frame: whole picture 109 KB (4.47 MB in all); tiles of 2 × 1 cells 89 KB (3.23 MB); 4 × 2 50 KB (2.43 MB);
  8 × 4 51 KB (2.34 MB); 16 × 8 51 KB (1.87 MB, fewer frames in the run). From 4 × 2 up, the size hardly matters;
  a board square's own size (2 × 1, which tuiarcade's art study, `arcade2/art/DESIGN-STUDY.md`, proposed for
  instancing) costs 75% more than 8 × 4: each tile's escape, id and deflate header outweigh what sharing saves.
  Still unmeasured: a photograph (the reason for not going smaller), and art drawn to the tile grid.
- **An unplaced-tile cache.** A tile hidden for a frame (under a falling piece) is let go and resent when it shows
  again. A small cache of recently unplaced tiles would keep it. This needs measurement too.
- **CPU.** The whole picture is still rasterised each changed frame (T4 makes rasterising cheaper). Only the tiles
  that changed are sliced and hashed. Keeping the last frame's pixels costs one picture's bytes more, as long as
  the canvas that drew them holds no copy of its own.
