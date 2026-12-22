//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalImageStoreEditStormTests.swift
//
//  Three views' pictures changed, shared, moved, held, tinted, frosted and given back at
//  random, for hundreds of frames, against a terminal that keeps what it is sent: every
//  cell on screen shows the pixels it should, whether the terminal edits pictures or not.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation

/// The same numbers on every run.
private struct Dice {
    var state: UInt64

    mutating func roll(_ sides: Int) -> Int {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int((state >> 33) % UInt64(sides))
    }
}

/// One view: the picture it draws, and its cells as the last frame had them.
private struct Drawer {
    var picture: EditedPicture?
    var before: EditedPicture?
    var rows: [String] = []
}

@MainActor
private struct Storm {
    let store = TerminalImageStore()
    var terminal = ModelTerminal()
    var dice: Dice
    var drawers: [String: Drawer] = ["a": Drawer(), "b": Drawer(), "c": Drawer()]
    /// Cells held for a drawing whose view has moved on, and what they showed.
    var still: (rows: [String], picture: EditedPicture)?
    /// What a layer over the page made of each line last frame, kept by the line alone, as
    /// `OpacityRowReuse` and its like keep a row: the tint's copy cells, and a frost's pixels.
    var keptTints: [String: [KittyGraphics.PlaceholderCell]] = [:]
    var keptFrosts: [String: [UInt8]] = [:]
    var edits = 0

    static let tint = ImageTransform(blurs: false, toward: (0x20, 0x40, 0xFF), fraction: 0.4)
    static let size = (columns: 5, rows: 10)

    /// A few colours, one of them clear, so tiles turn out alike now and then.
    mutating func pixel() -> [UInt8] {
        [[0, 0, 0, 0], [200, 40, 40, 0xFF], [40, 200, 40, 0xFF], [40, 40, 200, 0x80]][dice.roll(4)]
    }

    mutating func changed(_ picture: EditedPicture) -> EditedPicture {
        var picture = picture
        for _ in 0...dice.roll(4) { picture[dice.roll(picture.width), dice.roll(picture.height)] = pixel() }
        return picture
    }

    mutating func act(on token: String) {
        guard var drawer = drawers[token] else { return }
        defer { drawers[token] = drawer }
        guard let picture = drawer.picture else {
            var plain = EditedPicture(columns: Self.size.columns, rows: Self.size.rows)
            plain.bytes = [UInt8](repeating: 0x55, count: plain.bytes.count)
            drawer.picture = dice.roll(2) == 0 ? plain : changed(plain)
            return
        }
        switch dice.roll(12) {
        case 0..<6: drawer.picture = changed(picture)
        case 6: drawer.picture = drawer.before
        case 7:
            // Down a tile: 4 rows of cells, 8 of pixels.
            let tile = picture.width * 8 * 4
            drawer.picture?.bytes = Array(picture.bytes[..<tile] + picture.bytes[..<(picture.bytes.count - tile)])
        case 8: drawer.picture = drawers[["a", "b", "c"][dice.roll(3)]]?.picture ?? picture
        case 9:
            store.release(token: token)
            drawer = Drawer()
            return
        default: break
        }
        drawer.before = picture
    }

    mutating func frame() {
        // What a still holds is what was on screen, before anything draws.
        if dice.roll(12) == 0, let drawer = drawers["a"], let picture = drawer.picture, !drawer.rows.isEmpty {
            store.hold(picturesIn: drawer.rows, for: "still")
            still = (drawer.rows, picture)
        } else if still != nil, dice.roll(8) == 0 {
            store.release(token: "still")
            still = nil
        }
        if dice.roll(60) == 0 {
            terminal.read(store.handBack())
            #expect(terminal.images.isEmpty)
            (still, keptTints, keptFrosts) = (nil, [:], [:])
        }
        for token in ["a", "b", "c"] {
            act(on: token)
            guard let picture = drawers[token]?.picture else { continue }
            drawers[token]?.rows =
                store.placeholderRows(
                    token: token, signature: picture, columns: picture.columns, rows: picture.rows, tiles: true,
                    pixels: { (picture.bytes, .rgba, picture.width, picture.height) }) ?? []
        }
        let (tinted, frosted) = (dice.roll(4) == 0, dice.roll(6) == 0)
        let lines = drawers.values.flatMap(\.rows)
        keptTints = tinted ? tints(of: lines) : [:]
        keptFrosts = frosted ? frosts(of: lines) : [:]
        terminal.read(store.takePending())
        let written = store.takeEdits()
        if !written.isEmpty { edits += 1 }
        terminal.read(written)
    }

    private func tints(of lines: [String]) -> [String: [KittyGraphics.PlaceholderCell]] {
        var made: [String: [KittyGraphics.PlaceholderCell]] = [:]
        for line in lines {
            var cells: [KittyGraphics.PlaceholderCell] = []
            store.forEachPictureCell(in: [line]) { cells.append(store.derived($0, by: Self.tint) ?? $0) }
            made[line] = keptTints[line] ?? cells
        }
        return made
    }

    private func frosts(of lines: [String]) -> [String: [UInt8]] {
        var made: [String: [UInt8]] = [:]
        for line in lines {
            var pixels: [UInt8] = []
            store.forEachPictureCell(in: [line]) { pixels += store.cellPixels(of: $0) ?? [] }
            made[line] = pixels
            #expect(keptFrosts[line] == nil || keptFrosts[line] == pixels, "kept by its line, and of other pixels")
        }
        return made
    }

    /// Everything on screen, as a frame's cells leave it.
    func check(_ frame: Int) {
        for (token, drawer) in drawers {
            guard let picture = drawer.picture else { continue }
            #expect(terminal.shown(by: drawer.rows, in: store) == picture.bytes, "frame \(frame), view \(token)")
            for (row, line) in drawer.rows.enumerated() {
                guard let cells = keptTints[line] else { continue }
                let from = row * 2 * picture.width * 4
                let plain = Array(picture.bytes[from..<(from + 2 * picture.width * 4)])
                let wanted = DerivedImages.applying(Self.tint, to: plain, width: picture.width, height: 2)
                let shown = terminal.shown(by: [cells.map(\.spelled).joined()], in: store)
                #expect(shown == wanted, "frame \(frame), view \(token) under a tint, row \(row)")
            }
        }
        if let still {
            #expect(terminal.shown(by: still.rows, in: store) == still.picture.bytes, "frame \(frame), the still")
        }
    }
}

@MainActor
@Suite("Terminal image store edits, at random")
struct TerminalImageStoreEditStormTests {
    @Test("Every cell shows what it should, frame after frame", arguments: [true, false], [1, 2, 3, 4] as [UInt64])
    func storm(edits: Bool, seed: UInt64) {
        KittyGraphics.withEditsPictures(edits) {
            var storm = Storm(dice: Dice(state: seed))
            for frame in 0..<250 {
                storm.frame()
                storm.check(frame)
                storm.terminal.read(storm.store.takeDeletes())
                // And with what the frame let go of deleted.
                storm.check(frame)
            }
            #expect(edits ? storm.edits > 50 : storm.edits == 0, "\(storm.edits) frames edited a picture")
            for token in ["a", "b", "c", "still"] { storm.store.release(token: token) }
            storm.terminal.read(storm.store.takePending() + storm.store.takeEdits())
            storm.terminal.read(storm.store.takeDeletes())
            #expect(storm.terminal.images.isEmpty, "nothing left behind")
        }
    }
}
