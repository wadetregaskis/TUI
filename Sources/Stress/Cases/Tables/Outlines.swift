//  🖥️ TUI — A Terminal UI framework for Swift
//  Outlines.swift
//
//  Perf cases: outlines, a tree in a `List` and in a `Table`. See
//  `CaseTable.swift` for the columns, and `CaseVocabulary.swift` for the words.
//
//  Created by Wade Tregaskis
//  License: MIT

extension CaseTables {
    // outline-list / outline-table / outline-rows / outline-section: a tree of n rows under one root
    //   (`CaseRows.tree`), opened all the way by Option-Right on the root, so n + 1 rows show; then scrolled, paged
    //   down, and a branch closed and opened again (Left walks from a leaf to its group, Left again closes it). Every
    //   step must cost the rows on screen, not the rows open (finding G1, from building bonsai (née tuitree)). outline-rows is
    //   the table bonsai draws: its rows written as `Table(of:columns:rows:)` content, a `DisclosureTableRow` for
    //   each branch; outline-rows-stacked is that table under a title in a `VStack`, as bonsai's page holds it,
    //   where the stack measures the table before it is drawn; outline-section is the list's outline inside a
    //   `Section`. outline-children-bound is outline-table with the app keeping its expansion
    //   (`Table(_:children:expansion:)`, the windowed way to a tree that starts open, G1-rows (d)): the keys write
    //   the app's set, and every count is outline-table's. outline-list-bound and outline-section-bound are the same for
    //   outline-list and outline-section (`List(_:children:expansion:)`, `OutlineGroup(_:children:expansion:)`): every
    //   count is their twin's.
    // outline-toggle: one branch opened and closed in a big open outline (finding M6-2, from bonsai, whose → and ← on
    //   200,000 open rows cost 240 ms where ↓ cost 8). `outline.open` is outline-children-bound's table with every
    //   branch open from the start, the app's set holding them all: n + 1 rows and n / 10 + 1 branches, about 5,000
    //   at n. The cursor goes to the first group, a branch of 99 rows; Left closes it, Right opens it, Option-Left
    //   closes it and the nine branches in it, Option-Right opens them all again, and Up goes back to the root, so the
    //   script loops. Each toggle must cost the rows it shows or hides, not the rows open.
    // outline-scroll: a bare `OutlineGroup` as a `ScrollView`'s whole content, its doc example's shape, over the
    //   tree's members of groups (`CaseRows.forest`, about n / 5 roots, closed): Tab from the first triangle,
    //   focused at launch, to the second and Right opens it, then scrolled, paged down, and Left closes the branch
    //   focused. Past the lazy stack's threshold the outline draws as a lazy stack does, so every step costs the
    //   rows on screen, not the roots.
    static let outlines = CaseTableSource(file: #fileID, line: #line, """
        id               composition      in     size   n     script                                                       scales  timed  tags
        outline-list     outline.list     alone  80x24  5000  open;key:oright;wheel:+5*10;key:pgdn*3;key:left*2;key:right  flat    -      list,outline,window
        outline-table    outline.table    alone  80x24  5000  open;key:oright;wheel:+5*10;key:pgdn*3;key:left*2;key:right  flat    -      table,outline,window
        outline-rows     outline.rows     alone  80x24  5000  open;key:oright;wheel:+5*10;key:pgdn*3;key:left*2;key:right  flat    -      table,outline,window
        outline-section  outline.section  alone  80x24  5000  open;key:oright;wheel:+5*10;key:pgdn*3;key:left*2;key:right  flat    -      list,outline,window
        outline-rows-stacked  outline.rows  stacked  80x24  5000  open;key:oright;wheel:+5*10;key:pgdn*3;key:left*2;key:right  flat  -  table,outline,window
        outline-children-bound  outline.bound  alone  80x24  5000  open;key:oright;wheel:+5*10;key:pgdn*3;key:left*2;key:right  flat  -  table,outline,window
        outline-toggle   outline.open     alone  80x24  50000  open;key:down;key:left;key:right;key:oleft;key:oright;key:up  flat  -  table,outline
        outline-list-bound outline.list.bound alone 80x24 5000 open;key:oright;wheel:+5*10;key:pgdn*3;key:left*2;key:right flat - list,outline,window
        outline-section-bound outline.section.bound alone 80x24 5000 open;key:oright;wheel:+5*10;key:pgdn*3;key:left*2;key:right flat - list,outline,window
        outline-scroll   outline.scroll   alone  80x24  5000  open;key:tab;key:right;wheel:+5*10;key:pgdn*3;key:left  flat  -  scroll,outline,window
        """)
}
