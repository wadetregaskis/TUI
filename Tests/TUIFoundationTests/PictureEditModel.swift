//  🖥️ TUI — A Terminal UI framework for Swift
//  PictureEditModel.swift
//
//  A picture a test can change a pixel at a time, and a terminal that keeps what the
//  image store sends it, so a test can ask what cells show rather than what was sent.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUICore
@testable import TUIFoundation

/// A picture of `columns` × `rows` cells at 2 × 2 pixels a cell, RGBA.
struct EditedPicture: ImageStoreSignature {
    let columns: Int
    let rows: Int
    var bytes: [UInt8]
    var storeBucket: Int { columns }

    var width: Int { columns * 2 }
    var height: Int { rows * 2 }

    /// Every pixel different, so no two tiles are the same; `seed` makes another such picture.
    init(columns: Int, rows: Int, seed: Int = 0) {
        self.columns = columns
        self.rows = rows
        bytes = (0..<(columns * 2 * rows * 2)).flatMap { pixel in
            [UInt8(truncatingIfNeeded: pixel), UInt8(truncatingIfNeeded: pixel >> 8), UInt8(truncatingIfNeeded: seed), 0xFF]
        }
    }

    /// The pixel `x` across and `y` down.
    subscript(x: Int, y: Int) -> [UInt8] {
        get { Array(bytes[((y * width + x) * 4)..<((y * width + x) * 4 + 4)]) }
        set { bytes.replaceSubrange(((y * width + x) * 4)..<((y * width + x) * 4 + 4), with: newValue) }
    }

    /// This picture with the pixel `x` across and `y` down changed.
    func setting(_ x: Int, _ y: Int, to pixel: [UInt8] = [9, 9, 9, 0xFF]) -> Self {
        var changed = self
        changed[x, y] = pixel
        return changed
    }
}

/// A terminal's store of images, fed the escapes it would be: what each image's pixels are.
///
/// Raw pixels only, so a test that uses it leaves compression off. An escape a terminal
/// would refuse is an issue, not an answer.
struct ModelTerminal {
    struct Image {
        let width: Int
        let height: Int
        var pixels: [UInt8]
    }

    private(set) var images: [KittyGraphics.ImageID: Image] = [:]
    private var loading: (keys: [String: String], payload: String)?

    mutating func read(_ escapes: String) {
        for part in escapes.components(separatedBy: "\u{1B}_G").dropFirst() {
            guard let end = part.range(of: "\u{1B}\\") else {
                Issue.record("an unterminated escape")
                continue
            }
            let body = part[..<end.lowerBound]
            let split = body.firstIndex(of: ";") ?? body.endIndex
            var keys: [String: String] = [:]
            for pair in body[..<split].split(separator: ",") {
                keys[String(pair.prefix(1))] = String(pair.dropFirst(2))
            }
            let payload = split < body.endIndex ? String(body[body.index(after: split)...]) : ""
            if let load = loading {
                #expect(keys["a"] == (load.keys["a"] == "f" ? "f" : nil), "a frame's every chunk says so")
                loading = (load.keys, load.payload + payload)
            } else if keys["a"] == "t" || keys["a"] == "f" {
                loading = (keys, payload)
            } else if keys["a"] == "d" {
                delete(keys)
            }
            if keys["m"] != "1", let load = loading {
                loading = nil
                finish(load.keys, load.payload)
            }
        }
    }

    private mutating func delete(_ keys: [String: String]) {
        guard keys["d"] == "I", let id = keys["i"].flatMap(KittyGraphics.ImageID.init) else { return }
        #expect(images.removeValue(forKey: id) != nil, "deleted image \(id), which it doesn't hold")
    }

    private mutating func finish(_ keys: [String: String], _ payload: String) {
        func number(_ key: String) -> Int { keys[key].flatMap(Int.init) ?? 0 }
        let id = KittyGraphics.ImageID(number("i"))
        let (width, height) = (number("s"), number("v"))
        let sent = Data(base64Encoded: payload).map(Array.init) ?? []
        let stride = number("f") / 8
        guard sent.count == width * height * stride, width > 0, height > 0 else {
            Issue.record("\(width) x \(height) pixels said, \(sent.count) bytes sent")
            return
        }
        let pixels = stride == 4 ? sent : DerivedImages.rgba((sent, .rgb, width, height))
        if keys["a"] == "t" {
            #expect(images[id] == nil, "image \(id) sent twice")
            images[id] = Image(width: width, height: height, pixels: pixels)
            return
        }
        guard var image = images[id], number("r") == 1, number("x") + width <= image.width,
            number("y") + height <= image.height
        else {
            Issue.record("an edit of an image it doesn't hold, or past its edge: \(keys)")
            return
        }
        for y in 0..<height {
            for x in 0..<width {
                let from = (y * width + x) * 4
                let to = ((number("y") + y) * image.width + number("x") + x) * 4
                // Blended unless `X=1`: a clear pixel leaves what was there.
                if keys["X"] != "1", pixels[from + 3] == 0 { continue }
                image.pixels.replaceSubrange(to..<(to + 4), with: pixels[from..<(from + 4)])
            }
        }
        images[id] = image
    }

    /// The pixels `lines` show, at 2 × 2 a cell, each cell cut from the image it names; `nil`
    /// where one names an image the terminal doesn't hold.
    func shown(by lines: [String], in store: TerminalImageStore) -> [UInt8]? {
        var rows: [[KittyGraphics.PlaceholderCell]] = []
        for line in lines {
            var cells: [KittyGraphics.PlaceholderCell] = []
            store.forEachPictureCell(in: [line]) { cells.append($0) }
            rows.append(cells)
        }
        var out: [UInt8] = []
        for cells in rows {
            for down in 0..<2 {
                for cell in cells {
                    guard let image = images[cell.id] else { return nil }
                    let start = ((cell.row * 2 + down) * image.width + cell.column * 2) * 4
                    guard start + 8 <= image.pixels.count else { return nil }
                    out += image.pixels[start..<(start + 8)]
                }
            }
        }
        return out
    }
}
