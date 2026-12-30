//  🖥️ TUI — A Terminal UI framework for Swift
//  SurfaceLadderMemo.swift
//
//  A palette's derived surfaces, kept by everything the derivation reads.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

// Hunt H-93: the page's field alone had been 7.4% of a page of 200 fields.
/// The rungs of the surface ladder a palette has derived — its field, its
/// plane and every step `Palette.surface(steppedFrom:separation:)` has taken —
/// keyed on everything the derivation reads, by value, as `RowFills.ruled`
/// keeps a palette's row fills.
///
/// Each rung is a function of exactly these. The page, the stated chrome tone
/// and the text, as the palette resolves them: `isVisiblySeparate`,
/// `surface(steppedFrom:separation:)` and `surfacesRunLighter` read nothing else
/// of the palette, and the separations, the step and the limit are statics of a
/// protocol extension, not requirements a palette could override. The rung:
/// which question, and for a step the base it is taken from and how far. The
/// depth, which `isVisiblySeparate` and `quietest` measure in. And the
/// terminal's report, through what a terminal or ANSI colour measures as. So a
/// key that matches is the same derivation, and a palette that changes a role,
/// a depth pin or a terminal report that moves is a different key — never a
/// stale surface. By value rather than `TerminalColors.generation`, because a
/// task-local pin changes the report without moving the generation.
///
/// Every rung, not the page's field alone. A field in a tab's body or a sheet
/// steps off the surface it is on, a list's header takes two steps up from its
/// rows, a lifted surface and a stripe's fallback one each, on every render,
/// for the same answer every time; with the page's field alone kept, they
/// walked the ladder a step at a time, each step quantised and measured, on
/// every frame (the page's case alone had been 7.4% of a page of 200 fields).
///
/// A dictionary rather than the last answer alone, so the rungs under two
/// palettes in one frame — a theme preview — do not thrash it into a silent
/// cliff; cleared past 512 entries, a few dozen palettes' worth of rungs at a
/// depth, where an app has a handful.
enum SurfaceLadderMemo {
    /// Which rung of the ladder.
    enum Rung: Hashable {
        /// `Palette.derivedFieldBackground()`: the page's field.
        case field
        /// `Palette.liftedBackground`: the page's plane.
        case plane
        /// `Palette.surface(steppedFrom:separation:)`: `base`, as given,
        /// stepped by `separation`.
        case stepped(from: Color, separation: Double)
    }

    /// What a rung of the ladder is a function of.
    struct Key: Hashable {
        /// The palette's page, resolved.
        let page: Color
        /// The palette's stated chrome tone (`appHeaderBackground`), resolved.
        let stated: Color
        /// The palette's text, resolved: the walk's direction and its
        /// readability guard.
        let text: Color
        let depth: ColorDepth
        let terminal: TerminalColors
        let rung: Rung
    }

    // Process-wide memo of a pure function. Key: resolved page, chrome tone, text, colour depth,
    // terminal colour report, and rung (everything the ladder walk reads). Bound: 512 entries
    // (a few dozen palettes' worth of rungs at a depth). Dropped: emptied whole when full.
    private static let cache = FlushingMemo<Key, Color>(limit: 512)

    /// Told of every walk of the ladder (`Palette.surfaceWalk`), while a task
    /// binds it: the test seam that counts what a render asks of the ladder
    /// against what the memo serves (`SurfaceLadderWorkTests`), as
    /// `TabLayout.walkReporter` counts an editor's walks.
    @TaskLocal static var walkReporter: TaskLocalReporter<Void>?

    /// The surface kept for `key`, or `derive`'s answer, kept.
    ///
    /// `derive` runs outside the lock: it is a pure function of `key`, so two
    /// threads deriving the same key at once store the same answer.
    static func surface(for key: Key, derive: () -> Color) -> Color {
        cache.value(for: key, make: derive)
    }
}
