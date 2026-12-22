//  🖥️ TUI — A Terminal UI framework for Swift
//  EmojiPictureTests.swift
//
//  An emoji's picture: that there is one, its size and its clear ground. Never
//  what it looks like: the artwork is the system's, and none of it is kept here.
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import Synchronization
import Testing

@testable import TUIBitmaps
@testable import TUIFoundation
@testable import TUITestSupport

@Suite("Emoji pictures")
struct EmojiPictureTests {
    private func alpha(_ picture: EmojiPicture, _ x: Int, _ y: Int) -> UInt8 {
        picture.pixels.rgba[(y * picture.pixels.width + x) * 4 + 3]
    }

    #if canImport(CoreText)
    @Test("An emoji is drawn at the size asked for, in colour, with clear corners", arguments: [16, 32, 96, 240])
    func drawn(side: Int) throws {
        #expect(EmojiPicture.isAvailable)
        let picture = try #require(EmojiPicture("🐌", width: side, height: side))
        #expect(picture.pixels.width == side && picture.pixels.height == side)
        #expect(picture.pixels.rgba.count == side * side * 4)
        #expect(alpha(picture, side / 2, side / 2) == 255)
        for corner in [(0, 0), (side - 1, 0), (0, side - 1), (side - 1, side - 1)] {
            #expect(alpha(picture, corner.0, corner.1) < 4, "\(corner)")
        }
        let middle = (side / 2 * side + side / 2) * 4
        #expect(picture.pixels.rgba[middle] != picture.pixels.rgba[middle + 2], "a snail isn't grey")
        // It reaches the sides: as large as fits.
        #expect((0..<side).contains { alpha(picture, side / 16, $0) > 0 })
    }

    @Test("It is the right way up")
    func upright() throws {
        // A bust: a head above, and shoulders, wider, below.
        let picture = try #require(EmojiPicture("👤", width: 64, height: 64))
        func inked(row: Int) -> Int { (0..<64).count { alpha(picture, $0, row) > 127 } }
        #expect(inked(row: 58) > inked(row: 8), "\(inked(row: 58)) and \(inked(row: 8))")
    }

    @Test("In a box that isn't square it keeps its shape, in the middle")
    func fitted() throws {
        let tall = try #require(EmojiPicture("🟥", width: 40, height: 80))
        #expect((0..<20).allSatisfy { row in (0..<40).allSatisfy { alpha(tall, $0, row) == 0 } })
        #expect((61..<80).allSatisfy { row in (0..<40).allSatisfy { alpha(tall, $0, row) == 0 } })
        #expect(alpha(tall, 20, 25) == 255 && alpha(tall, 20, 55) == 255)
        let wide = try #require(EmojiPicture("🟥", width: 80, height: 40))
        #expect(alpha(wide, 10, 20) == 0 && alpha(wide, 40, 20) == 255 && alpha(wide, 70, 20) == 0)
    }

    @Test("A flag, a keycap, a family and a text character asked for as an emoji are each one picture",
        arguments: ["🇬🇧", "1️⃣", "👨‍👩‍👧", "♥️", "⚔️", "🧑🏿‍🚀", "☝🏽"] as [Character])
    func sequences(_ character: Character) {
        #expect(EmojiPicture(character, width: 32, height: 32) != nil)
    }

    @Test("Equal by emoji and size")
    func equality() {
        let snail = EmojiPicture("🐌", width: 32, height: 32)
        #expect(snail != nil && snail == EmojiPicture("🐌", width: 32, height: 32))
        #expect(snail != EmojiPicture("🌕", width: 32, height: 32))
        #expect(snail != EmojiPicture("🐌", width: 32, height: 34))
    }

    @MainActor
    @Test("A canvas copies a picture made for its pixels, and draws nothing where it is clear")
    func onACanvas() throws {
        let context = makeRenderContext(width: 4, height: 2)
        let surface = GraphicsContext.Surface(
            canvasOf: 4, 2, unitsPerRow: 2, grid: (across: 8, down: 16), grain: .automatic, backdrop: nil, isLinear: false,
            symbols: [], context: context)
        let picture = try #require(EmojiPicture("🌕", width: 32, height: 32))
        GraphicsContext(surface: surface).draw(picture, in: CGRect(x: 0, y: 0, width: 4, height: 4))
        #expect(surface.raster.bytes == picture.pixels.rgba)
    }

    // MARK: The memo

    private func pixels(_ key: EmojiPicture.Memo.Key) -> ImagePaintPixels {
        ImagePaintPixels(
            width: key.width, height: key.height, rgba: [UInt8](repeating: 9, count: key.width * key.height * 4),
            pointWidth: 1, pointHeight: 1)
    }

    @Test("A picture is drawn once while it's remembered, and so is there being none")
    func remembered() {
        let memo = EmojiPicture.Memo(byteLimit: 1 << 20)
        let drawings = Mutex(0)
        let key = EmojiPicture.Memo.Key(character: "🐌", width: 8, height: 8)
        let none = EmojiPicture.Memo.Key(character: "a", width: 8, height: 8)
        func ask(_ key: EmojiPicture.Memo.Key, has: Bool) -> ImagePaintPixels? {
            memo.pixels(of: key) { key in
                drawings.withLock { $0 += 1 }
                return has ? pixels(key) : nil
            }
        }
        let first = ask(key, has: true)
        #expect(first != nil && ask(key, has: true) === first)
        #expect(ask(none, has: false) == nil && ask(none, has: false) == nil)
        #expect(drawings.withLock { $0 } == 2)
    }

    @Test("It keeps to its bytes, letting go of what was used longest ago")
    func bounded() {
        // Room for three: each is 4,096 bytes and what an entry is counted as.
        let memo = EmojiPicture.Memo(byteLimit: 16_000)
        var drawings = 0
        func ask(_ side: Int, _ character: Character) {
            _ = memo.pixels(of: EmojiPicture.Memo.Key(character: character, width: side, height: side)) { key in
                drawings += 1
                return pixels(key)
            }
        }
        for character in ["a", "b", "c"] as [Character] { ask(32, character) }
        ask(32, "a")
        #expect(drawings == 3)
        ask(32, "d")
        #expect(memo.byteCount <= 16_000)
        ask(32, "a")
        #expect(drawings == 4, "a was used after b")
        ask(32, "b")
        #expect(drawings == 5, "b was let go")
        let before = memo.byteCount
        ask(100, "e")
        ask(100, "e")
        #expect(drawings == 7 && memo.byteCount == before, "one larger than the limit isn't kept")
    }
    #else
    @Test("There are none here, and it says so")
    func unavailable() {
        #expect(!EmojiPicture.isAvailable)
        #expect(EmojiPicture("🐌", width: 32, height: 32) == nil)
    }
    #endif

    @Test("There is no picture of what isn't an emoji", arguments: ["a", "1", "♥", " ", "\u{FFFF}", "🇽🇽", "🐌\u{200D}🐌"] as [Character])
    func notEmoji(_ character: Character) {
        #expect(EmojiPicture(character, width: 32, height: 32) == nil)
    }

    @Test("Nor at a size of no pixels, or of far too many")
    func sizes() {
        for size in [(0, 32), (32, 0), (-32, -32), (Int.max, 2), (Int.max, Int.max), (4_096, 1_025)] {
            #expect(EmojiPicture("🐌", width: size.0, height: size.1) == nil, "\(size)")
        }
    }
}
