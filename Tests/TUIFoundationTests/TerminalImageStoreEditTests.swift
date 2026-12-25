//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalImageStoreEditTests.swift
//
//  A tile that changes is edited in the terminal where it stands, where the terminal does
//  that and nothing but its own cells has to do with its image: only the pixels that differ
//  are sent, and its cells are as they were. Anywhere else it goes as a new image.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation

/// A store and the terminal it sends to, a frame at a time.
@MainActor
private final class Screen {
    let store = TerminalImageStore()
    var terminal = ModelTerminal()
    /// The last frame's transmissions and edits.
    var sent = ""
    var edits = ""

    /// Draws `picture` for `token`, as a view does.
    @discardableResult
    func draw(_ picture: EditedPicture, for token: String = "a") -> [String] {
        store.placeholderRows(
            token: token, signature: picture, columns: picture.columns, rows: picture.rows, tiles: true,
            pixels: { (picture.bytes, .rgba, picture.width, picture.height) }) ?? []
    }

    /// Ends a frame, as the run loop writes one: what is sent, then the edits with the cells, then the deletes.
    func endFrame() {
        sent = store.takePending()
        terminal.read(sent)
        edits = store.takeEdits()
        terminal.read(edits)
        terminal.read(store.takeDeletes())
    }

    /// Draws `picture` for `token` in a frame of its own.
    @discardableResult
    func frame(_ picture: EditedPicture, for token: String = "a") -> [String] {
        let rows = draw(picture, for: token)
        endFrame()
        return rows
    }

    func shows(_ rows: [String], _ picture: EditedPicture) -> Bool {
        terminal.shown(by: rows, in: store) == picture.bytes
    }

    var newImages: Int { sent.components(separatedBy: "a=t,").count - 1 }
    var editCount: Int { edits.components(separatedBy: "a=f,r=1,").count - 1 }
}

@MainActor
@Suite("Terminal image store edits")
struct TerminalImageStoreEditTests {
    /// Two tiles of 6 cells by 4, no two pixels the same.
    private let picture = EditedPicture(columns: 6, rows: 8)

    /// Runs `body` on a screen whose terminal edits pictures, `picture` drawn and sent for `a`.
    private func editing(_ body: (Screen, [String]) throws -> Void) rethrows {
        try KittyGraphics.withEditsPictures(true) {
            let screen = Screen()
            let rows = screen.frame(picture)
            #expect(screen.shows(rows, picture))
            try body(screen, rows)
        }
    }

    @Test("Only the pixels that changed are sent, over the image its cells still name")
    func sendsWhatChanged() {
        editing { screen, rows in
            // (3, 9) to (5, 10), in the second tile, which starts 8 pixels down.
            let changed = picture.setting(3, 9).setting(5, 10)
            #expect(screen.frame(changed) == rows, "the same cells, so the frame writer has nothing to write")
            #expect(screen.sent.isEmpty)
            #expect(screen.edits.hasPrefix("\u{1B}_Ga=f,r=1,X=1,x=3,y=1,q=2,f=32,t=d,s=3,v=2,i=2;"), "\(screen.edits)")
            #expect(screen.editCount == 1)
            #expect(screen.shows(rows, changed))
            #expect(screen.store.imageCount == 2)
        }
    }

    /// A board drawn in bands, a progress bar, a slider's track: four rows of cells or fewer.
    @Test("A picture that fits in one tile is edited too, from its second change", arguments: [1, 3, 4])
    func shortPictures(height: Int) {
        KittyGraphics.withEditsPictures(true) {
            let screen = Screen()
            let picture = EditedPicture(columns: 6, rows: height)
            screen.frame(picture)
            #expect(screen.newImages == 1)
            // The first change makes it a tile, which says what its pixels are.
            let first = picture.setting(3, 1)
            let rows = screen.frame(first)
            #expect(screen.newImages == 1 && screen.editCount == 0)
            #expect(screen.shows(rows, first))
            let second = first.setting(1, 0)
            #expect(screen.frame(second) == rows)
            #expect(screen.newImages == 0 && screen.editCount == 1, "\(screen.sent) \(screen.edits)")
            #expect(screen.shows(rows, second))
            #expect(screen.store.imageCount == 1)
            // The same again costs nothing.
            #expect(screen.frame(second) == rows)
            #expect(screen.sent.isEmpty && screen.edits.isEmpty)
        }
    }

    @Test("Short pictures with one signature share an image, the second's pixels never made")
    func shortPicturesShare() {
        KittyGraphics.withEditsPictures(true) {
            let screen = Screen()
            let picture = EditedPicture(columns: 6, rows: 2)
            let rows = screen.draw(picture)
            var made = 0
            let other = screen.store.placeholderRows(
                token: "b", signature: picture, columns: 6, rows: 2, tiles: true,
                pixels: {
                    made += 1
                    return (picture.bytes, .rgba, picture.width, picture.height)
                })
            screen.endFrame()
            #expect(other == rows && made == 0)
            #expect(screen.newImages == 1 && screen.store.imageCount == 1)
        }
    }

    @Test("A clear pixel is drawn over what was there, not blended with it")
    func clearPixels() {
        editing { screen, rows in
            let changed = picture.setting(4, 4, to: [0, 0, 0, 0])
            screen.frame(changed)
            #expect(screen.editCount == 1)
            #expect(screen.shows(rows, changed))
        }
    }

    @Test("A terminal that hasn't been shown to edit pictures is sent a new image")
    func offByDefault() {
        let screen = Screen()
        let rows = screen.frame(picture)
        let changed = picture.setting(3, 9)
        let after = screen.frame(changed)
        #expect(after.prefix(4) == rows.prefix(4) && after.suffix(4) != rows.suffix(4))
        #expect(screen.newImages == 1 && screen.edits.isEmpty)
        #expect(screen.shows(after, changed))
    }

    @Test("A host that draws by classic placements is sent a new image")
    func notByClassicPlacement() {
        KittyGraphics.withEditsPictures(true) {
            KittyGraphics.withClassicPlacements(true) {
                let screen = Screen()
                screen.frame(picture)
                screen.frame(picture.setting(3, 9))
                #expect(screen.newImages == 1 && screen.edits.isEmpty)
            }
        }
    }

    @Test("An image another view draws is left as that view has it")
    func sharedByAView() {
        editing { screen, rows in
            #expect(screen.frame(picture, for: "b") == rows, "shared")
            let changed = picture.setting(3, 9)
            let after = screen.frame(changed)
            #expect(screen.newImages == 1 && screen.edits.isEmpty)
            #expect(screen.shows(after, changed))
            #expect(screen.shows(rows, picture), "the other view's")
            // Its own now, so the next change is an edit; and the other view's image is that view's alone.
            let again = changed.setting(3, 10)
            #expect(screen.frame(again) == after)
            #expect(screen.newImages == 0 && screen.editCount == 1)
            #expect(screen.shows(after, again) && screen.shows(rows, picture))
        }
    }

    @Test("An image another tile of the same picture draws is left as that tile has it")
    func sharedByATile() {
        KittyGraphics.withEditsPictures(true) {
            let screen = Screen()
            var plain = EditedPicture(columns: 6, rows: 8)
            plain.bytes = [UInt8](repeating: 0x80, count: plain.bytes.count)
            screen.frame(plain)
            #expect(screen.store.imageCount == 1, "both tiles are one image")
            let changed = plain.setting(3, 1)
            let after = screen.frame(changed)
            #expect(screen.newImages == 1 && screen.edits.isEmpty)
            #expect(screen.shows(after, changed))
        }
    }

    @Test("An image held for a drawing that stays on screen is left as it was")
    func held() {
        editing { screen, rows in
            screen.store.hold(picturesIn: rows, for: "still")
            let changed = picture.setting(3, 9)
            let after = screen.frame(changed)
            #expect(screen.newImages == 1 && screen.edits.isEmpty)
            #expect(screen.shows(after, changed) && screen.shows(rows, picture))
        }
    }

    @Test("What moves down a tile shares the image it was in, which isn't edited under it")
    func pinnedForALaterTile() {
        editing { screen, rows in
            var moved = EditedPicture(columns: 6, rows: 8, seed: 1)
            let tile = moved.bytes.count / 2
            moved.bytes.replaceSubrange(tile..., with: picture.bytes[..<tile])
            let after = screen.frame(moved)
            #expect(screen.newImages == 1 && screen.edits.isEmpty, "the first tile's new pixels")
            // The second tile's cells are the first's of before.
            #expect(Array(after.suffix(4)) == Array(rows.prefix(4)))
            #expect(screen.shows(after, moved))
        }
    }

    @Test("An image with a copy is sent as a new one, so nothing kept of the old one's cells is used again")
    func copied() throws {
        try editing { screen, rows in
            let tint = ImageTransform(blurs: false, toward: (255, 0, 0), fraction: 0.5)
            let cell = KittyGraphics.PlaceholderCell(id: 2, row: 0, column: 0)
            let copy = try #require(screen.store.derived(cell, by: tint)).id
            screen.endFrame()
            let changed = picture.setting(3, 9)
            let after = screen.frame(changed)
            #expect(screen.newImages == 1 && screen.edits.isEmpty)
            #expect(after != rows)
            #expect(screen.terminal.images[copy] == nil, "gone with the image it was made of")
            // The new image has none, so it can be edited; and a copy made after that is of what it shows.
            let again = changed.setting(4, 9)
            #expect(screen.frame(again) == after)
            #expect(screen.editCount == 1)
            let next = try #require(screen.store.derived(.init(id: 4, row: 0, column: 0), by: tint)).id
            screen.endFrame()
            let tile = Array(again.bytes.suffix(again.bytes.count / 2))
            #expect(
                screen.terminal.images[next]?.pixels == DerivedImages.applying(tint, to: tile, width: 12, height: 8))
        }
    }

    @Test("An image a frost took its pixels from, or placed again scaled, is sent as a new one")
    func drawnFrom() {
        editing { screen, _ in
            _ = screen.store.cellPixels(of: .init(id: 2, row: 0, column: 0))
            screen.frame(picture.setting(3, 9))
            #expect(screen.newImages == 1 && screen.edits.isEmpty)
        }
        editing { screen, _ in
            #expect(screen.store.scaledPlaceholderRows(of: 2, columns: 3, rows: 2) != nil)
            screen.frame(picture.setting(3, 9))
            #expect(screen.newImages == 1 && screen.edits.isEmpty)
        }
    }

    @Test("An image the terminal plays is sent as a new one")
    func played() {
        editing { screen, _ in
            screen.store.played[2] = PlayedPicture(durationNanos: 1, plays: nil)
            screen.frame(picture.setting(3, 9))
            #expect(screen.newImages == 1 && screen.edits.isEmpty)
        }
    }

    @Test("A picture drawn twice before the terminal has it isn't edited before it is sent")
    func notYetSent() {
        KittyGraphics.withEditsPictures(true) {
            let screen = Screen()
            screen.draw(picture)
            let changed = picture.setting(3, 9)
            let rows = screen.frame(changed)
            #expect(screen.edits.isEmpty)
            #expect(screen.shows(rows, changed))
        }
    }

    @Test("An edited image is filed under what it shows now, at once")
    func refiled() {
        editing { screen, rows in
            let changed = picture.setting(3, 9)
            // All in one frame: `b` wants what `a` shows from now on, `c` what it showed.
            screen.draw(changed)
            #expect(screen.draw(changed, for: "b") == rows, "shares the edited image")
            let old = screen.draw(picture, for: "c")
            #expect(old.suffix(4) != rows.suffix(4), "the old pixels are in no image now")
            screen.endFrame()
            #expect(screen.newImages == 1 && screen.editCount == 1)
            #expect(screen.shows(rows, changed) && screen.shows(old, picture))
        }
    }

    @Test("Sent again after the terminal is handed back, a picture is what it shows now")
    func sentAgainAsItIs() {
        editing { screen, _ in
            let changed = picture.setting(3, 9).setting(1, 1)
            screen.frame(changed)
            #expect(screen.editCount == 2)
            // An edit not yet written goes with the images it was for.
            let last = changed.setting(2, 2)
            screen.draw(last)
            screen.terminal.read(screen.store.handBack())
            #expect(screen.terminal.images.isEmpty)
            let rows = screen.frame(last)
            #expect(screen.edits.isEmpty && screen.newImages == 2)
            #expect(screen.shows(rows, last))
        }
    }

    @Test("A picture of another size is sent as new images")
    func resized() {
        editing { screen, _ in
            let wider = EditedPicture(columns: 7, rows: 8)
            let rows = screen.frame(wider)
            #expect(screen.newImages == 2 && screen.edits.isEmpty)
            #expect(screen.shows(rows, wider))
        }
    }

    @Test("As many pixels in another box of cells are sent as new images")
    func anotherBox() {
        editing { screen, _ in
            // Both tiles changed, or one of them would only be placed again.
            let changed = picture.setting(1, 1).setting(1, 9)
            let rows = screen.store.placeholderRows(
                token: "a", signature: changed, columns: 12, rows: 8, tiles: true,
                pixels: { (changed.bytes, .rgba, changed.width, changed.height) })
            screen.endFrame()
            #expect(screen.newImages == 2 && screen.edits.isEmpty)
            #expect(rows?.map { $0.unicodeScalars.count { $0 == "\u{10EEEE}" } } == Array(repeating: 12, count: 8))
        }
    }

    #if !canImport(WASILibc) && !os(Windows)  // no zlib there, so nothing is compressed
    @Test("A first picture is compressed for its size, and what takes its place quickly", arguments: [true, false])
    func effort(edits: Bool) throws {
        try #require(SystemZlib.isAvailable)
        // zlib's second byte says how hard it tried: a stream from its default level is `eJ` in base64, and
        // one from a quick level `eF`.
        let (thorough, quick) = (",o=z;eJ", ",o=z;eF")
        /// Two tiles of 6 cells by 4, each all of one shade.
        func picture(_ upper: UInt8, _ lower: UInt8) -> EditedPicture {
            var picture = EditedPicture(columns: 6, rows: 8)
            let tile = picture.bytes.count / 2
            picture.bytes = Array(repeating: upper, count: tile) + Array(repeating: lower, count: tile)
            return picture
        }
        KittyGraphics.withSupport(true, compression: true) {
            KittyGraphics.withEditsPictures(edits) {
                let store = TerminalImageStore()
                func sends(_ picture: EditedPicture) -> String {
                    _ = store.placeholderRows(
                        token: "a", signature: picture, columns: picture.columns, rows: picture.rows, tiles: true,
                        pixels: { (picture.bytes, .rgba, picture.width, picture.height) })
                    return store.takePending() + store.takeEdits() + store.takeDeletes()
                }
                let first = sends(picture(10, 20))
                #expect(first.components(separatedBy: thorough).count == 3 && !first.contains(quick), "\(first)")
                let second = sends(picture(10, 30))
                #expect(second.components(separatedBy: quick).count == 2 && !second.contains(thorough), "\(second)")
                #expect(second.contains("a=f,r=1,") == edits)
            }
        }
    }
    #endif

    @Test("The box of what differs", arguments: [(0, 0), (11, 7), (5, 3), (0, 7), (11, 0)])
    func box(x: Int, y: Int) throws {
        let tile = EditedPicture(columns: 6, rows: 4)
        func signature(_ picture: EditedPicture) -> TerminalImageStore.TileSignature {
            .init(width: picture.width, height: picture.height, format: .rgba, bytes: picture.bytes)
        }
        // One byte of the pixel alone, the last.
        var pixel = tile[x, y]
        pixel[3] = 0x7F
        let change = try #require(
            TerminalImageStore.change(from: signature(tile), to: signature(tile.setting(x, y, to: pixel))))
        #expect((change.x, change.y, change.width, change.height) == (x, y, 1, 1))
        #expect(change.pixels == pixel)
        #expect(TerminalImageStore.change(from: signature(tile), to: signature(tile)) == nil)
    }

    @Test("Two disjoint edits at opposite ends of a wide strip split into two tight boxes")
    func disjointStripEditsSplitIntoSeparateBoxes() {
        let width = 1_544
        let height = 17
        let stride = 3
        let oldBytes = Array(repeating: UInt8(0x20), count: width * height * stride)
        var newBytes = oldBytes
        // Edit two 16×17 sprites at x = 0 and x = 1528.
        for y in 0..<height {
            for x in 0..<16 {
                let offset = (y * width + x) * stride
                newBytes[offset] = 0xFF
            }
            for x in (width - 16)..<width {
                let offset = (y * width + x) * stride
                newBytes[offset + 1] = 0xEE
            }
        }
        let oldSig = TerminalImageStore.TileSignature(width: width, height: height, format: .rgb, bytes: oldBytes)
        let newSig = TerminalImageStore.TileSignature(width: width, height: height, format: .rgb, bytes: newBytes)
        let boxes = TerminalImageStore.changes(from: oldSig, to: newSig)
        #expect(boxes.count == 2)
        #expect((boxes[0].x, boxes[0].y, boxes[0].width, boxes[0].height) == (0, 0, 16, 17))
        #expect((boxes[1].x, boxes[1].y, boxes[1].width, boxes[1].height) == (width - 16, 0, 16, 17))
        let splitBytes = boxes.reduce(0) { $0 + $1.pixels.count }
        #expect(splitBytes == 2 * 16 * 17 * stride, "1,632 B vs 78,744 B for a single spanning box (48× reduction)")
    }

    @Test("Sampled TileSignature hash keeps exact byte equality across large strips")
    func sampledTileSignatureKeepsExactEquality() {
        let base = [UInt8](repeating: 0x33, count: 64_000)
        var modified = base
        // Pick an interior byte between sample strides so even if hashes collide, `==` distinguishes them.
        modified[137] = 0x34
        let sigA = TerminalImageStore.TileSignature(width: 200, height: 100, format: .rgb, bytes: base)
        let sigB = TerminalImageStore.TileSignature(width: 200, height: 100, format: .rgb, bytes: base)
        let sigC = TerminalImageStore.TileSignature(width: 200, height: 100, format: .rgb, bytes: modified)
        #expect(sigA == sigB)
        #expect(sigA.hash == sigB.hash)
        #expect(sigA != sigC)
    }
}
