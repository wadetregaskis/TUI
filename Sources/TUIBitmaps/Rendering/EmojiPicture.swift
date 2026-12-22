//  🖥️ TUI — A Terminal UI framework for Swift
//  EmojiPicture.swift
//
//  A picture of an emoji, for a canvas to draw larger than the cells the
//  terminal draws one in. A TUI addition.
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(CoreText)
import CoreText
import Synchronization
#endif
import Foundation
import TUICore
import TUIFoundation
import TUIImage

/// A picture of an emoji, at a size you choose — a TUI addition.
///
/// A terminal draws an emoji two cells wide and one tall, and no larger. Where
/// the terminal shows pictures, a ``Canvas`` can draw one at any size:
///
/// ```swift
/// Canvas { context, size in
///     // A canvas's units are columns: this is how many pixels one has.
///     let pixels = context.pixelGrid.width / Int(size.width)
///     if let snail = EmojiPicture("🐌", width: 8 * pixels, height: 8 * pixels) {
///         context.draw(snail, in: CGRect(x: 0, y: 0, width: 8, height: 8))
///     }
/// }
/// .canvasGrain(.pixels())
/// ```
///
/// ``CanvasGrain/pixels(downsampledBy:)`` gives the canvas every pixel the
/// terminal has, so the emoji is as sharp as it can be.
///
/// The emoji is drawn by the system's own emoji font, on the Mac your program
/// runs on. That may not be the font your terminal uses, nor, over `ssh`, the
/// machine it's on, so the two can look a little different side by side.
///
/// There's no picture on Linux, Windows or WebAssembly yet, so have something
/// else to draw there, such as the emoji as text. ``isAvailable`` says whether
/// there are any.
///
/// Make one whenever you need it, every frame if you like. TUI remembers the
/// pictures it made lately, so the next one of the same emoji at the same size
/// costs next to nothing.
public struct EmojiPicture: Sendable, Equatable {
    /// The emoji.
    let character: Character
    /// Its picture, clear all round it.
    let pixels: ImagePaintPixels

    /// Draws `character` as large as fits in `width` by `height` pixels, in the
    /// middle of them, on a clear ground.
    ///
    /// The result is `nil` where there's no picture to be had:
    ///
    /// - on a system TUI can't draw emoji on (``isAvailable``);
    /// - for a character that isn't an emoji, or that's drawn as text unless you
    ///   ask otherwise: `"♥"` is text, and `"♥\u{FE0F}"` an emoji;
    /// - for an emoji newer than the system's font;
    /// - for a size of no pixels, or of more than four million, which is more
    ///   than a canvas has.
    ///
    /// The font's own pictures are 160 pixels square at their largest. A larger
    /// one is that enlarged, and a little soft.
    ///
    /// - Parameters:
    ///   - character: The emoji.
    ///   - width: How many pixels across.
    ///   - height: How many pixels down.
    public init?(_ character: Character, width: Int, height: Int) {
        #if canImport(CoreText)
        guard let pixels = Memo.shared.pixels(of: Memo.Key(character: character, width: width, height: height)) else { return nil }
        self.character = character
        self.pixels = pixels
        #else
        return nil
        #endif
    }

    /// Whether this system can draw any emoji as a picture: `true` on Apple's
    /// platforms, and `false` elsewhere.
    ///
    /// It says nothing of the terminal, which may not show pictures.
    public static var isAvailable: Bool {
        #if canImport(CoreText)
        EmojiFont.isInstalled
        #else
        false
        #endif
    }

    // Not `==`: an explicit `==` is one more overload in every `a == b` an importer type-checks (Q-API-1, 2026-12-13).
    /// The same emoji at the same size: its pixels follow from those.
    @_implements(Equatable, ==(_:_:))
    public static func _isEqual(_ lhs: Self, _ rhs: Self) -> Bool {
        lhs.character == rhs.character && lhs.pixels.width == rhs.pixels.width && lhs.pixels.height == rhs.pixels.height
    }
}

extension GraphicsContext {
    /// Draws `picture` to fill `rect` — a TUI addition, for an emoji larger
    /// than the terminal draws one.
    ///
    /// Make the picture as many pixels as `rect` has (``pixelGrid``), and it's
    /// copied as it is, sharp, at the nearest whole pixel: it stays sharp as it
    /// moves. At any other size, or turned, it's stretched to `rect`, as an
    /// image is.
    ///
    /// - Parameters:
    ///   - picture: The emoji's picture.
    ///   - rect: Where to draw it, in the context's coordinates.
    public func draw(_ picture: EmojiPicture, in rect: CGRect) {
        draw(picture.pixels, in: rect)
    }
}

#if canImport(CoreText)
// MARK: - The font

/// The system's colour emoji font.
private enum EmojiFont {
    /// Its name on every Apple platform.
    private static let name = "AppleColorEmoji"

    /// The size a character is laid out at, whatever the size it's drawn at:
    /// the font's largest pictures, so that the layout is exact. Core Graphics
    /// picks the picture nearest the size it's drawn at (compared: the same
    /// pixels as a font of that size gives).
    private static let layoutSize: CGFloat = 160

    /// Whether the system has it. Core Text gives another font for a name it
    /// doesn't know, which has no colours.
    static let isInstalled: Bool = hasColour(CTFontCreateWithName(name as CFString, layoutSize, nil))

    private static func hasColour(_ font: CTFont) -> Bool {
        CTFontGetSymbolicTraits(font).contains(.traitColorGlyphs)
    }

    /// `character`'s pixels, or `nil` where the font has none for it.
    static func draw(_ character: Character, width: Int, height: Int) -> ImagePaintPixels? {
        let text = String(character) as CFString
        let base = CTFontCreateWithName(name as CFString, layoutSize, nil)
        // The font the character would be drawn in: another, without colours,
        // where this one hasn't got it.
        let font = CTFontCreateForString(base, text, CFRange(location: 0, length: CFStringGetLength(text)))
        guard hasColour(font),
            let string = CFAttributedStringCreate(nil, text, [kCTFontAttributeName: font] as CFDictionary)
        else { return nil }
        let line = CTLineCreateWithAttributedString(string)
        let box = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        // One square picture. A bare digit's is narrower, and has no colours;
        // a flag of no country and a sequence the font doesn't know are wider,
        // drawn as their parts side by side.
        guard box.width > 0, box.height > 0, abs(box.width - box.height) < box.height / 8 else { return nil }
        let image = try? PlatformImageLoader().rasterized(width: width, height: height) { context in
            let scale = min(CGFloat(width) / box.width, CGFloat(height) / box.height)
            context.translateBy(
                x: (CGFloat(width) - box.width * scale) / 2, y: (CGFloat(height) - box.height * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            context.textPosition = CGPoint(x: -box.minX, y: -box.minY)
            CTLineDraw(line, context)
        }
        return image.map { ImagePaintPixels($0, pointSize: (Double(width), Double(height))) }
    }
}

// MARK: - The memo

extension EmojiPicture {
    /// The pictures made lately.
    ///
    /// A static, and not a singleton in the sense of the project's "No
    /// Singletons" rule: it's a private, bounded memo of a pure function.
    /// The same character at the same size is the same picture for as long as
    /// the process runs, and nothing outside can tell a hit from a miss, so
    /// there's nothing for an app or a test to inject.
    final class Memo: Sendable {
        /// Everything a picture is made from, besides the system's font.
        struct Key: Hashable {
            let character: Character
            let width: Int
            let height: Int
        }

        private struct Entry {
            /// `nil`: the font has none, which is worth remembering too.
            let pixels: ImagePaintPixels?
            var lastUsed: Int
        }

        private struct State {
            var entries: [Key: Entry] = [:]
            var bytes = 0
            var clock = 0
        }

        static let shared = Memo(byteLimit: 8 << 20)

        /// What an entry is counted as beside its pixels, so that entries
        /// without any are bounded as well.
        private static let entryBytes = 1 << 10

        private let state = Mutex(State())
        private let byteLimit: Int

        init(byteLimit: Int) { self.byteLimit = byteLimit }

        /// The bytes the entries are counted as, at most the limit.
        var byteCount: Int { state.withLock { $0.bytes } }

        /// The picture `key` names. Drawn outside the lock, so a thread that
        /// wants one already drawn never waits for a drawing.
        func pixels(of key: Key, draw: (Key) -> ImagePaintPixels? = Memo.draw) -> ImagePaintPixels? {
            let known = state.withLock { state -> Entry? in
                state.clock += 1
                state.entries[key]?.lastUsed = state.clock
                return state.entries[key]
            }
            if let known { return known.pixels }
            let pixels = draw(key)
            let cost = Self.cost(of: pixels)
            guard cost <= byteLimit else { return pixels }
            state.withLock { state in
                if let raced = state.entries[key] { state.bytes -= Self.cost(of: raced.pixels) }
                state.entries[key] = Entry(pixels: pixels, lastUsed: state.clock)
                state.bytes += cost
                while state.bytes > byteLimit, let oldest = state.entries.min(by: { $0.value.lastUsed < $1.value.lastUsed }) {
                    state.entries[oldest.key] = nil
                    state.bytes -= Self.cost(of: oldest.value.pixels)
                }
            }
            return pixels
        }

        private static func cost(of pixels: ImagePaintPixels?) -> Int { entryBytes + (pixels?.rgba.count ?? 0) }

        /// The picture itself, or `nil` where there's none to be had.
        private static func draw(_ key: Key) -> ImagePaintPixels? {
            let (count, overflow) = key.width.multipliedReportingOverflow(by: key.height)
            guard key.width > 0, key.height > 0, !overflow, count <= 1 << 22, key.character.isEmojiPresented else { return nil }
            return EmojiFont.draw(key.character, width: key.width, height: key.height)
        }
    }
}
#endif
