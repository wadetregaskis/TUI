//  🖥️ TUI — A Terminal UI framework for Swift
//  Adopted.swift
//
//  Perf cases: existing `Stress` scenarios adopted as rows, with no new code,
//  so the table can take over the timed sweep's scenarios one by one. See
//  `CaseTable.swift` for the columns.
//
//  Created by Wade Tregaskis
//  License: MIT

extension CaseTables {
    // mail-idle: the `app-shapes` mail client, at rest.
    // game-loop: the `app-shapes` game, a second of its 60 Hz loop: the canvases
    // beside the timeline are drawn when the board moves, not on every frame.
    // timeline-beside: a second of a launcher's 60 Hz loop beside static, dear
    // content and a 5 Hz preview: no body above the timelines runs, no canvas
    // is drawn, and the preview's content changes five times.
    // timeline-list: a second of a focused List of live previews, the first
    // row selected: every row is drawn at each tick, and each of them once.
    // timeline-tiles: a second of a tile launcher's previews (fun's): two
    // focusable bordered tiles, each a canvas beside its own 10 or 5 Hz timeline.
    // card-grid: a second of a card launcher's previews (fun's): 29 bordered buttons in a `LazyVGrid` in a scroll
    // view, six on screen at 120 × 40, each under a canvas preview that one clock moves while it is in view.
    // card-rows: the same cards in a `LazyVStack` of rows, the pair that prices the grid.
    // canvas-labels: a second of a treemap's 60 Hz redraw (tuidisk's): one
    // canvas of 40 fills and 40 labels drawn with `context.draw(Text, at:)`.
    // canvas-fills: the same map without its labels, the pair that prices them.
    // canvas-interleaved: the same map drawing each tile and then its label, so
    // every fill lands on a canvas holding the labels before it (H-86).
    // canvas-cells: a character plot writing every cell with `setCell` (H-86).
    // canvas-stroke: axis labels, then a 1,000-point polyline stroked (H-86).
    // breathing-panel: a second of a clock beside a panel in a `repeatForever` fade: the fade's frames are made once
    // and replayed, so the frames drawn for the clock should not make them again. (No count sees them: the time does.)
    // styled-table: a second of a process list whose every cell is a styled `Text` or a view: a cell rendered, not laid out.
    // nav-deep: a navigation stack eight screens deep, at rest and then with a write a frame to what only the
    // root reads: the seven screens under the top are drawn off-screen every frame, and none of their bodies runs.
    // nav-deep-lists: the same with a `List` of links on every screen, whose covered rows are not drawn.
    static let adopted = CaseTableSource(file: #fileID, line: #line, """
        id         composition                    in  size    n  script         scales  timed  tags
        mail-idle  stress:app-shapes/mail-client  -   120x40  1  open;idle*200  -       t      appshape
        game-loop  stress:app-shapes/game-loop    -   80x24   1  open;tick:17*60 -      t      appshape,memo
        timeline-beside  stress:app-shapes/timeline-beside  -  80x24  1  open;tick:17*60  -  t  appshape,memo
        timeline-list  stress:app-shapes/timeline-list  -  100x30  1  open;tick:17*60  -  t  appshape,list
        timeline-tiles  stress:app-shapes/timeline-tiles  -  80x24  1  open;tick:17*60  -  t  appshape,memo
        card-grid  stress:app-shapes/card-grid  -  120x40  1  open;tick:17*60  -  t  appshape,memo,grid
        card-rows  stress:app-shapes/card-rows  -  120x40  1  open;tick:17*60  -  t  appshape,memo
        canvas-labels  stress:app-shapes/canvas-labels  -  80x24  1  open;tick:17*60  -  t  appshape,canvas
        canvas-fills  stress:app-shapes/canvas-fills  -  80x24  1  open;tick:17*60  -  t  appshape,canvas
        canvas-interleaved  stress:app-shapes/canvas-interleaved  -  80x24  1  open;tick:17*60  -  t  appshape,canvas
        canvas-cells  stress:app-shapes/canvas-cells  -  80x24  1  open;tick:17*60  -  t  appshape,canvas
        canvas-stroke  stress:app-shapes/canvas-stroke  -  80x24  1  open;tick:17*60  -  t  appshape,canvas
        breathing-panel  stress:app-shapes/breathing-panel  -  80x24  1  open;tick:17*60  -  t  appshape,memo
        styled-table  stress:app-shapes/styled-table  -  120x44  1  open;tick:17*60  -  t  appshape,table
        nav-deep  stress:app-shapes/nav-deep  -  80x24  1  open;idle*20;key:enter*20  -  -  appshape,navigation
        nav-deep-lists  stress:app-shapes/nav-deep-lists  -  80x24  1  open;idle*20;key:enter*20  -  -  appshape,navigation
        """)
}
