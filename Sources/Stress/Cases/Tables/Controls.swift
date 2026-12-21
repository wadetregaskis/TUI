//  🖥️ TUI — A Terminal UI framework for Swift
//  Controls.swift
//
//  Perf cases: grids, forms, focus traversal, the value controls (stepper,
//  slider, date picker) and menus. See `CaseTable.swift` for the columns, and
//  `CaseVocabulary.swift` for the words.
//
//  Created by Wade Tregaskis
//  License: MIT

extension CaseTables {
    // grid-scroll / grid-edit: a `Grid` of n rows in a scroll view, scrolled (never to its end, at n or 2n), and its
    //   middle row edited. A grid is eager (every row laid out), so `linear`; what an edit of one row rebuilds is the
    //   question. (Scrolled to its end at n and not at 2n, as `wheel:+5*10` over 100 rows was, it broke `linear`.)
    // grid-buttons-timeline: a `LazyVGrid` of buttons, each bound to a `@FocusState` value, beside a timeline at ten
    //   entries a second, as a game launcher is (fun's (née tuiarcade) feedback, "The launcher's grid"). At each entry only the
    //   timeline and the focused button should be drawn: a button claiming the id its `.focused` offers declined the
    //   memo, so every button on screen was. Not rerun (`-`): a count of a few views plus one per row is neither `flat`
    //   nor `linear`.
    // grid-lazy-wheel: `grid.buttons` with 1,500 buttons, wheeled and Tab walked. Past the lazy stack's threshold a
    //   `LazyVGrid` in scroll content is a lazy stack of its rows (`LayoutLineWindowing.swift`), so a step builds the
    //   rows it brings on screen and the first frame a screenful and the stack's samples, the same at 10n: `flat`.
    //   Laid out whole, every button was measured and drawn on every frame. 1,500, not more: from 2,000 to 10,000
    //   buttons the counts are these, and from 20,000 to 50,000 a line more (4 bodies) on the first frame and in
    //   each phase, a step between 2,500 and 5,000 rows, not growth, which is not traced yet.
    // form-grouped-tab / form-columns-tab: a form of the value controls and a toggle per row, Tab walked through 10
    //   controls and one toggled, in both styles: a focus move must cost the controls it moves between.
    // focus-tab-200 / focus-tab-scaling: Tab through 200 buttons in a scroll view, the page scrolling to follow, to
    //   the last and never round to the first. Not rerun (`-`): at 2n it cost the check about 40 s, debug, for the
    //   class focus-tab-scaling checks over 150 buttons at a third of the price. `linear`: the stack is eager.
    // values-stepper / values-slider / values-date: each value control driven by its keys, alone on the page.
    // form-slider: the slider moved in a form of 5 toggles (50 at 10n): a value change must not rebuild them.
    // form-grouped-long: a grouped form of 300 toggles (3,000 at 10n), past the lazy stack's threshold, wheeled and Tab
    //   walked: a windowed grouped form (GROUPED-FORM), which builds only the sections on screen, and of its one long
    //   section only the rows on screen (FORM-WINDOW-2), as SwiftUI's list-backed form builds only the rows.
    // menu-walk: a menu of 40 items opened, walked and closed. `linear`: a menu's items are made when it opens.
    // menu-walk-500: the same menu of 500 items: what an open pop-up's frame costs at the size H-92 asked about.
    // picker-sibling / picker-focused / picker-walk: a menu picker of 500 options under a stepper, the stepper changed
    //   with the picker closed and unfocused, the picker focused and left idle, and the picker opened, walked and
    //   closed (H-92, CTRLS-2). `linear`: a picker resolves every option to find its tags and its width.
    static let controls = CaseTableSource(file: #fileID, line: #line, """
        id                 composition   in     size    n    script                                      scales  timed  tags
        grid-scroll        grid          title  80x24   120  open;wheel:+3*5                             linear  -      grid,scroll
        grid-edit          grid          title  80x24   60   open;edit:mid*5                             linear  -      grid,invalidate
        grid-buttons-timeline  grid.buttons  alone  80x24  30  open;tick:100*20                        -       t      grid,focus,memo
        grid-lazy-wheel    grid.buttons  alone  80x24   1500 open;wheel:+3*5;key:tab*5                flat    -      grid,lazy,scroll,window
        form-grouped-tab   form.grouped  alone  80x24   10   open;key:tab*10;key:space                   flat    t      form,focus
        form-columns-tab   form.columns  alone  120x40  10   open;key:tab*10;key:space                   flat    -      form,focus
        focus-tab-200      controls      title  80x24   200  open;key:tab*199                            -       -      focus,scroll
        focus-tab-scaling  controls      title  80x24   150  open;key:tab*50                             linear  -      focus,scroll
        values-stepper     values        alone  80x24   1    open;key:right*10;key:left*5                flat    -      values
        values-slider      values        alone  80x24   1    open;key:tab;key:right*20;key:left*5        flat    -      values
        values-date        values        alone  80x24   1    open;key:tab*2;key:up*5;key:right;key:up*3  flat    -      values
        form-slider        form.grouped  alone  80x24   5    open;key:tab;key:right*10                   flat    -      form,values,invalidate
        form-grouped-long  form.grouped  alone  80x24   300  open;wheel:+5*5;key:tab*10                  flat    -      form,scroll,focus
        menu-walk          menu          alone  80x24   40   open;key:space;key:down*20;key:esc          linear  -      menu
        menu-walk-500      menu          alone  80x24   500  open;key:space;key:down*20;key:esc          linear  t      menu
        picker-sibling     picker        alone  80x24   500  open;key:right*10                           linear  t      menu,values
        picker-focused     picker        alone  80x24   500  open;key:tab;idle*10                        linear  t      menu,focus
        picker-walk        picker        alone  80x24   500  open;key:tab;key:space;key:down*20;key:esc  linear  t      menu
        """)
}
