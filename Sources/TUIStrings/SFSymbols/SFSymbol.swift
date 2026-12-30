//  🖥️ TUI — A Terminal UI framework for Swift
//  SFSymbol.swift
//
//  Created by LAYERED.work
//  License: MIT

#if canImport(CoreText)
    import CoreGraphics
    import CoreText
    import Foundation
#endif

// `TUI_SF_SYMBOLS`: owner ruling O-16, 2026-11-21. The table's generator is
// `Tools/GenerateSFSymbols`.
// Not public. Image(systemName:)` and `Label(_:systemImage:)` draw a symbol, and fall back where it cannot be
// drawn. The table could be public if an app needs the glyph or the list of names itself.
/// Resolves an SF Symbol name (`"star.fill"`, `"gearshape"`) to the terminal
/// glyph that renders it, and enumerates every known symbol.
///
/// ## Very limited circumstances
///
/// SF Symbols are not normal text — they live in a private region of Unicode
/// (the Plane-16 Private Use Area) and only render where a font supplies their
/// glyphs. In a terminal that means **all** of the following must hold:
///
/// - **An Apple platform** (macOS). On Linux and Windows every lookup here returns `nil`
///   and ``all`` is empty — the baked table isn't even compiled in.
/// - **A terminal whose font carries the glyphs.** In practice that is
///   **Terminal.app with SF Mono**, with the **SF Symbols font installed**
///   (it is *not* installed by default — download it from Apple's developer
///   site). Elsewhere the codepoints render as missing-glyph boxes.
/// - **The user at that Mac.** The font TUI can ask about is the one on the
///   machine the app runs on; over ssh the terminal is the user's, on another
///   machine. So an app draws no symbols over a session from elsewhere unless
///   the user says so with `TUI_SF_SYMBOLS=1`, and none at all under
///   `TUI_SF_SYMBOLS=0`. The views read that
///   launch decision from the environment, as `drawsSFSymbols`, which an app
///   can set too.
///
/// Because most users won't have that setup, treat symbols as a progressive
/// enhancement: ``Label/init(_:systemImage:)-(LocalizedStringKey,_)`` falls back to showing just its title
/// when a symbol can't be resolved, so code that uses it stays correct
/// everywhere — the glyph simply appears only where it can.
///
/// The name → codepoint mapping is Apple's own, extracted from the SF Symbols
/// app. It is a plain functional mapping; no
/// glyph artwork is reproduced.
///
/// ```swift
/// Label("Favourite", systemImage: "star.fill")   // ★ glyph + title on Apple
/// SFSymbol.glyph(named: "gearshape")              // "􀍟" on Apple, nil elsewhere
/// ```
package enum SFSymbol {

    /// One symbol: its name and the terminal glyph (a single Private-Use
    /// grapheme) that renders it.
    package struct Entry: Sendable, Equatable {
        /// The SF Symbol name, e.g. `"square.and.arrow.up"`.
        package let name: String
        /// The glyph string — one Plane-16 Private-Use scalar.
        package let glyph: String
    }

    /// The glyph that renders the named symbol, or `nil` when it can't be
    /// resolved (an unknown name, or any non-Apple platform).
    ///
    /// The glyph is a single Private-Use grapheme; emit it in a ``Text`` and it
    /// is laid out as a 2-cell wide character (with Terminal.app cursor-advance
    /// compensation applied automatically — see
    /// `Character.terminalAppCursorAdvance`).
    ///
    /// - Parameter name: The SF Symbol name, e.g. `"star.fill"`.
    package static func glyph(named name: String) -> String? {
        #if canImport(AppKit)
        guard let scalar = scalar(forName: name) else { return nil }
        return String(scalar)
        #else
        return nil
        #endif
    }

    /// The name of the symbol `scalar` draws, or `nil` where it draws none:
    /// ``glyph(named:)`` the other way round, for text spelled in ASCII, where
    /// a symbol is written as its name. The first name in order where several
    /// share a glyph.
    ///
    /// A walk of the packed codepoints, a few microseconds, for a lookup that
    /// the spelling memoises with the words around it.
    package static func name(ofGlyph scalar: Unicode.Scalar) -> String? {
        #if canImport(AppKit)
        guard scalar.value >= puaBase, scalar.value - puaBase <= UInt32(UInt16.max) else { return nil }
        let offset = UInt16(truncatingIfNeeded: scalar.value - puaBase)
        guard let index = (0..<bakedCount).first(where: { codepointOffset(at: $0) == offset }) else { return nil }
        let name = names.name(at: index)
        return String(unsafeUninitializedCapacity: name.count) { unsafe $0.initialize(fromContentsOf: name) }
        #else
        return nil
        #endif
    }

    /// Whether the named symbol would actually appear on screen here.
    ///
    /// The two halves of the question, which have to be asked together:
    /// ``glyph(named:)`` says the name maps to a codepoint, and
    /// ``isFontAvailable`` says some installed font can draw one. Either alone
    /// is a trap — a resolved codepoint with no font behind it renders as a
    /// missing-glyph box, which is worse than no icon at all. The font is asked
    /// first, so where no font can draw a symbol the name is never looked up.
    ///
    /// It is this Mac's answer, which an app's launch decision starts from:
    /// the views — ``Label/init(_:systemImage:)-(LocalizedStringKey,_)``,
    /// ``Image/init(systemName:)``, a tab, a file panel — ask the environment's
    /// `drawsSFSymbols` with the name's glyph instead, which over ssh is
    /// `false` though this Mac has the font.
    ///
    /// - Parameter name: The SF Symbol name, e.g. `"star.fill"`.
    package static func canRender(named name: String) -> Bool {
        isFontAvailable && glyph(named: name) != nil
    }

    /// Every known symbol, sorted by name. Empty on non-Apple platforms.
    ///
    /// The names are materialised into `String`s lazily on first access — the
    /// only place this type builds a `String` (``glyph(named:)`` never does).
    /// Intended for tooling and browsers (such as the example app's symbol
    /// explorer), not per-frame use.
    package static var all: [Entry] {
        #if canImport(AppKit)
        return entries
        #else
        return []
        #endif
    }

    /// Whether the running system actually carries a font that can draw SF Symbol
    /// glyphs — in practice, whether the **SF Symbols font is installed** (it is
    /// *not* by default; users download it from Apple's developer site).
    ///
    /// ``glyph(named:)`` maps a name to its Private-Use codepoint on every Apple
    /// build whether or not that font is present, so a resolved codepoint alone
    /// doesn't mean anything will render — without the font the terminal draws a
    /// missing-glyph box. This probes CoreText's font-substitution cascade with a
    /// known anchor symbol (`star.fill`): if some installed font supplies a real
    /// glyph for its codepoint, symbols are renderable here; otherwise they are
    /// not, and callers should fall back (``Label/init(_:systemImage:)-(LocalizedStringKey,_)`` shows just its
    /// title, the example's browser shows a "not available" placeholder).
    ///
    /// The anchor's codepoint is a constant the table's generator writes beside
    /// the table, so the probe searches no names; and ``canRender(named:)`` asks
    /// this first, so on a Mac without the font it answers without reading the
    /// table at all. An app's launch decision of whether to draw symbols, and
    /// the environment's value outside an app, start from this.
    ///
    /// Whether this platform can have the SF Symbols font compiled in and
    /// probed (CoreText + AppKit). On Linux and Windows `isFontAvailable` is a
    /// compile-time constant `false`, so checking it costs nothing.
    package static var canHaveFont: Bool {
        #if canImport(CoreText) && canImport(AppKit)
        true
        #else
        false
        #endif
    }

    /// Evaluated once and cached. `false` wherever the table is not compiled in:
    /// any platform without CoreText (Linux, Windows) or without AppKit.
    package static let isFontAvailable: Bool = {
        #if canImport(CoreText) && canImport(AppKit)
        let glyph = String(fontProbeScalar)
        let utf16 = Array(glyph.utf16)  // a Plane-16 scalar → one UTF-16 surrogate pair
        guard !utf16.isEmpty else { return false }
        // A base font whose CoreText cascade the system extends: the SF Symbols
        // font, once installed, joins that cascade, so substitution finds the
        // Private-Use glyph. Menlo is Terminal.app's default and always present.
        let base = CTFontCreateWithName("Menlo" as CFString, 12, nil)
        let substitute = CTFontCreateForString(
            base, glyph as CFString, CFRange(location: 0, length: utf16.count))
        var glyphs = [CGGlyph](repeating: 0, count: utf16.count)
        _ = utf16.withUnsafeBufferPointer { buffer in
            unsafe CTFontGetGlyphsForCharacters(substitute, buffer.baseAddress!, &glyphs, utf16.count)
        }
        // For a surrogate pair CTFontGetGlyphsForCharacters puts the composed
        // glyph in [0] and 0 in [1], and reports `false` for that trailing unit —
        // so the mapped glyph in [0], not the bool return, is the real signal.
        return glyphs[0] != 0
        #else
        return false
        #endif
    }()

    #if canImport(AppKit)
    /// The Plane-16 Private Use Area base every codepoint offset is measured from.
    private static let puaBase: UInt32 = 0x10_0000

    /// The baked names, searched in place (``FrontCodedNames``).
    private static let names = FrontCodedNames(
        blocks: nameBlocks, blockStarts: blockStarts, blockSize: nameBlockSize, count: bakedCount)

    /// Name `index`'s `codepoint - 0x100000`: the generated table packs four
    /// to a `UInt64`, the first in the high 16 bits.
    private static func codepointOffset(at index: Int) -> UInt16 {
        let shift = UInt64(truncatingIfNeeded: (3 - index % 4) * 16)
        return UInt16(truncatingIfNeeded: packedCodepointOffsets[index / 4] &>> shift)
    }

    /// The glyph scalar for `name`, or `nil`: a search of the baked,
    /// front-coded names that builds no `String`.
    static func scalar(forName name: String) -> Unicode.Scalar? {
        guard let position = names.index(of: name) else { return nil }
        return Unicode.Scalar(puaBase + UInt32(codepointOffset(at: position)))
    }

    /// The position of `bytes` among the baked names, or `nil`, searched in
    /// one copy of them: the path a string without contiguous UTF-8 takes.
    /// Internal so a test reaches it directly.
    static func index(copying bytes: String.UTF8View) -> Int? {
        names.index(copying: bytes)
    }

    /// Public-facing entries (name + glyph). Built once, on first access to
    /// ``all`` — the only place a name becomes a `String`: one pass over
    /// `nameBlocks`, each name rebuilt from the one before it.
    private static let entries: [Entry] = {
        var result: [Entry] = []
        result.reserveCapacity(bakedCount)
        names.forEachName { index, name in
            let scalar = Unicode.Scalar(puaBase + UInt32(codepointOffset(at: index)))!
            let text = String(unsafeUninitializedCapacity: name.count) { unsafe $0.initialize(fromContentsOf: name) }
            result.append(Entry(name: text, glyph: String(scalar)))
        }
        return result
    }()
    #endif
}
