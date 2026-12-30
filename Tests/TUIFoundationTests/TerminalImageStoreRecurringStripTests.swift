//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalImageStoreRecurringStripTests.swift
//
//  Tests bounded retention for tile strips that alternate between a small set
//  of pictures (shivering rows, pulsing hints, glowing tiles).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation

/// A store and a simulated Kitty terminal, driven frame by frame.
@MainActor
private final class RecurringScreen {
    let store = TerminalImageStore()
    var terminal = ModelTerminal()
    var sent = ""
    var edits = ""
    var deletes = ""

    @discardableResult
    func frame(_ picture: EditedPicture, for token: String = "a") -> [String] {
        let rows =
            store.placeholderRows(
                token: token, signature: picture, columns: picture.columns, rows: picture.rows, tiles: true,
                pixels: { (picture.bytes, .rgba, picture.width, picture.height) }) ?? []
        sent = store.takePending()
        terminal.read(sent)
        edits = store.takeEdits()
        terminal.read(edits)
        deletes = store.takeDeletes()
        terminal.read(deletes)
        return rows
    }

    func shows(_ rows: [String], _ picture: EditedPicture) -> Bool {
        terminal.shown(by: rows, in: store) == picture.bytes
    }

    var newImages: Int { sent.components(separatedBy: "a=t,").count - 1 }
    var editCount: Int { edits.components(separatedBy: "a=f,r=1,").count - 1 }
}

/// Builds a two-strip picture (6×8 cells) whose bottom strip is filled with a
/// distinct pattern keyed by `variant`, so switching variants changes the full
/// bottom strip while leaving the top strip untouched.
private func stripPicture(columns: Int = 6, rows: Int = 8, bottomVariant: UInt8) -> EditedPicture {
    var picture = EditedPicture(columns: columns, rows: rows)
    let half = picture.bytes.count / 2
    for offset in stride(from: half, to: picture.bytes.count, by: 4) {
        let pixelIndex = (offset - half) / 4
        picture.bytes[offset] = bottomVariant &+ UInt8(truncatingIfNeeded: pixelIndex)
        picture.bytes[offset + 1] = bottomVariant &* 3
        picture.bytes[offset + 2] = 0x40
        picture.bytes[offset + 3] = 0xFF
    }
    return picture
}

@MainActor
@Suite("Terminal image store recurring strips")
struct TerminalImageStoreRecurringStripTests {

    @Test("A-B-A-B alternating strip retains prior images and switches by cells alone", arguments: [true, false])
    func alternatingStripSwitchesWithoutResendingPixels(editsPictures: Bool) {
        KittyGraphics.withEditsPictures(editsPictures) {
            let screen = RecurringScreen()
            let pictureA = stripPicture(bottomVariant: 10)
            let pictureB = stripPicture(bottomVariant: 90)

            let rows1 = screen.frame(pictureA)
            #expect(screen.shows(rows1, pictureA))
            #expect(screen.newImages == 2)

            let rows2 = screen.frame(pictureB)
            #expect(screen.shows(rows2, pictureB))
            #expect(editsPictures ? screen.editCount == 1 : screen.newImages == 1)

            // Returning to A spots recurrence: B is retained in the terminal and A goes as a fresh image.
            let rows3 = screen.frame(pictureA)
            #expect(screen.shows(rows3, pictureA))
            #expect(screen.newImages == 1 && screen.editCount == 0)

            // Every subsequent B <-> A turn switches by placeholder cells with zero pixel traffic.
            for _ in 0..<4 {
                let rowsB = screen.frame(pictureB)
                #expect(screen.sent.isEmpty && screen.edits.isEmpty)
                #expect(screen.shows(rowsB, pictureB))
                #expect(rowsB != rows3)

                let rowsA = screen.frame(pictureA)
                #expect(screen.sent.isEmpty && screen.edits.isEmpty)
                #expect(screen.shows(rowsA, pictureA))
                #expect(rowsA == rows3)
            }
            #expect(screen.store.imageCount == 3, "unchanged top strip + active bottom + 1 retained bottom")
        }
    }

    @Test("Three-state shiver cycle (-1, 0, +1) retains all three states without re-transmitting")
    func threeStateShiverRetainsAllThreeStates() {
        KittyGraphics.withEditsPictures(true) {
            let screen = RecurringScreen()
            let rest = stripPicture(bottomVariant: 1)
            let left = stripPicture(bottomVariant: 2)
            let right = stripPicture(bottomVariant: 3)

            _ = screen.frame(rest)
            _ = screen.frame(left)
            _ = screen.frame(right)
            // First recurrence: back to `left` -> retains `right`, sends `left` fresh.
            let rowsLeft = screen.frame(left)
            #expect(screen.newImages == 1 && screen.editCount == 0)
            #expect(screen.shows(rowsLeft, left))
            // Next: `right` is already held -> 0 bytes.
            let rowsRight = screen.frame(right)
            #expect(screen.sent.isEmpty && screen.edits.isEmpty)
            #expect(screen.shows(rowsRight, right))
            // Return to `rest`: recurring mode holds `right`, sends `rest` once.
            let rowsRest = screen.frame(rest)
            #expect(screen.newImages == 1 && screen.editCount == 0)
            #expect(screen.shows(rowsRest, rest))

            // All three states are now resident: cycling any order sends zero pixels.
            for picture in [left, right, left, right, rest, left] {
                let rows = screen.frame(picture)
                #expect(screen.sent.isEmpty && screen.edits.isEmpty)
                #expect(screen.shows(rows, picture))
            }
            #expect(screen.store.imageCount == 4, "top strip + 3 bottom states")
        }
    }

    @Test("Small blinking edit stays on in-place edits instead of retaining extra images")
    func smallBlinkingEditPrefersInPlaceEditing() {
        KittyGraphics.withEditsPictures(true) {
            let screen = RecurringScreen()
            let base = EditedPicture(columns: 6, rows: 8)
            // Single pixel toggle on a 12×8 bottom strip (1 / 96 = 1.0% of strip pixels).
            let blinked = base.setting(3, 9)

            let rows1 = screen.frame(base)
            #expect(screen.shows(rows1, base))
            for _ in 0..<4 {
                let rowsB = screen.frame(blinked)
                #expect(rowsB == rows1)
                #expect(screen.sent.isEmpty && screen.editCount == 1)
                #expect(screen.shows(rowsB, blinked))

                let rowsA = screen.frame(base)
                #expect(rowsA == rows1)
                #expect(screen.sent.isEmpty && screen.editCount == 1)
                #expect(screen.shows(rowsA, base))
            }
            #expect(screen.store.imageCount == 2)
            #expect(screen.store.recurringCache.retainedBytes == 0)
        }
    }

    @Test("Per-token cap and global byte budget bound retained images and delete evicted ones")
    func boundsPerTokenAndTotalRetainedBytes() {
        KittyGraphics.withEditsPictures(true) {
            let screen = RecurringScreen()
            let variants = (1...6).map { stripPicture(bottomVariant: UInt8($0 * 20)) }
            let stripBytes = variants[0].bytes.count / 2

            // Trigger recurring mode on token `a#1`.
            _ = screen.frame(variants[0])
            _ = screen.frame(variants[1])
            _ = screen.frame(variants[0])
            #expect(screen.store.recurringCache.retainedBytes == stripBytes)

            // Push 4 more distinct states while recurring: held count never exceeds per-token limit (3).
            for index in 2..<6 {
                let rows = screen.frame(variants[index])
                #expect(screen.shows(rows, variants[index]))
                let heldCount = screen.store.recurringCache.states["a#1"]?.held.count ?? 0
                #expect(heldCount <= TerminalImageStore.recurringHeldPerTokenLimit)
                #expect(
                    screen.store.recurringCache.retainedBytes
                        <= TerminalImageStore.recurringHeldPerTokenLimit * stripBytes)
            }
            #expect(screen.store.imageCount == 1 + 1 + TerminalImageStore.recurringHeldPerTokenLimit)
            #expect(screen.terminal.images.count == screen.store.imageCount)

            // Tighten global byte budget to 1 strip and trigger recurring retention on a second token `b`.
            screen.store.recurringCache.retainedByteLimit = stripBytes
            _ = screen.frame(variants[0], for: "b")
            _ = screen.frame(variants[1], for: "b")
            _ = screen.frame(variants[0], for: "b")
            #expect(screen.store.recurringCache.retainedBytes <= stripBytes)
            #expect(screen.terminal.images.count == screen.store.imageCount)
        }
    }

    @Test("Idle recurring strip expires its unshown images and returns to in-place edits")
    func idleRecurringStripExpiresBackToEdits() {
        KittyGraphics.withEditsPictures(true) {
            let screen = RecurringScreen()
            screen.store.recurringCache.idleFrameLimit = 3
            let pictureA = stripPicture(bottomVariant: 10)
            let pictureB = stripPicture(bottomVariant: 90)
            let pictureC = stripPicture(bottomVariant: 170)

            _ = screen.frame(pictureA)
            _ = screen.frame(pictureB)
            let rowsA = screen.frame(pictureA)
            #expect(screen.store.imageCount == 3)
            #expect(screen.store.recurringCache.retainedBytes > 0)

            // Advance past the idle frame limit while the picture stands still.
            for _ in 0..<4 {
                let rows = screen.frame(pictureA)
                #expect(rows == rowsA)
            }
            #expect(screen.store.recurringCache.retainedBytes == 0)
            #expect(screen.store.imageCount == 2, "unshown held B was deleted")
            #expect(screen.terminal.images.count == 2)

            // Next change edits in place rather than transmitting a new image.
            let rowsC = screen.frame(pictureC)
            #expect(rowsC == rowsA)
            #expect(screen.sent.isEmpty && screen.editCount == 1)
            #expect(screen.shows(rowsC, pictureC))
        }
    }

    @Test("Unshown recurring images are deleted on release, resize, and handBack")
    func cleanupOnReleaseResizeAndHandBack() {
        KittyGraphics.withEditsPictures(true) {
            // 1. release(token:)
            let releaseScreen = RecurringScreen()
            let pictureA = stripPicture(bottomVariant: 10)
            let pictureB = stripPicture(bottomVariant: 90)
            _ = releaseScreen.frame(pictureA)
            _ = releaseScreen.frame(pictureB)
            _ = releaseScreen.frame(pictureA)
            #expect(releaseScreen.store.imageCount == 3)

            releaseScreen.store.release(token: "a")
            releaseScreen.terminal.read(releaseScreen.store.takeDeletes())
            #expect(releaseScreen.store.imageCount == 0)
            #expect(releaseScreen.store.recurringCache.retainedBytes == 0)
            #expect(releaseScreen.terminal.images.isEmpty)

            // 2. resize (changing column width)
            let resizeScreen = RecurringScreen()
            _ = resizeScreen.frame(pictureA)
            _ = resizeScreen.frame(pictureB)
            _ = resizeScreen.frame(pictureA)
            #expect(resizeScreen.store.imageCount == 3)

            let wider = stripPicture(columns: 8, rows: 8, bottomVariant: 10)
            let widerRows = resizeScreen.frame(wider)
            #expect(resizeScreen.shows(widerRows, wider))
            #expect(resizeScreen.store.recurringCache.retainedBytes == 0)
            #expect(resizeScreen.store.imageCount == 2)
            #expect(resizeScreen.terminal.images.count == 2)

            // 3. handBack()
            let handBackScreen = RecurringScreen()
            _ = handBackScreen.frame(pictureA)
            _ = handBackScreen.frame(pictureB)
            _ = handBackScreen.frame(pictureA)
            #expect(handBackScreen.store.imageCount == 3)

            handBackScreen.terminal.read(handBackScreen.store.handBack())
            #expect(handBackScreen.store.imageCount == 0)
            #expect(handBackScreen.store.recurringCache.retainedBytes == 0)
            #expect(handBackScreen.terminal.images.isEmpty)
        }
    }

    @Test("96×8 alternating strips save the vast majority of wire bytes over 20 turns")
    func wideStripAlternatingByteSavings() {
        let cols = 96
        let rows = 8
        let width = cols * 16
        let height = rows * 34
        let stride = 3
        let half = (height / 2) * width * stride

        func makePixels(shift: Int) -> [UInt8] {
            var bytes = [UInt8](repeating: 0, count: width * height * stride)
            for y in 0..<height {
                let rowStart = y * width * stride
                let xShift = y >= height / 2 ? shift : 0
                for x in 0..<width {
                    let sx = (x + xShift) & 255
                    let off = rowStart + x * stride
                    bytes[off] = UInt8((sx &* 7 &+ y &* 3) & 255)
                    bytes[off + 1] = UInt8((sx ^ (y &* 5)) & 255)
                    bytes[off + 2] = UInt8(((sx &+ y) &* 11) & 255)
                }
            }
            return bytes
        }

        struct RawPicture: ImageStoreSignature {
            let id: Int
            var storeBucket: Int { id }
        }

        let pixelsA = makePixels(shift: 0)
        let pixelsB = makePixels(shift: 5)
        precondition(pixelsA.count == half * 2 && pixelsB.count == half * 2)

        func runTurns(byteLimit: Int) -> (steadyPixelBytes: Int, steadyCellBytes: Int, totalWireBytes: Int) {
            var steadyPixelBytes = 0
            var steadyCellBytes = 0
            var totalWireBytes = 0
            KittyGraphics.withSupport(true, compression: true) {
                KittyGraphics.withEditsPictures(true) {
                    let store = TerminalImageStore()
                    store.recurringCache.retainedByteLimit = byteLimit
                    var prevRows: [String] = []
                    for turn in 0..<20 {
                        let isA = turn.isMultiple(of: 2)
                        let pixels = isA ? pixelsA : pixelsB
                        let sig = RawPicture(id: isA ? 1 : 2)
                        let cellRows =
                            store.placeholderRows(
                                token: "board", signature: sig, columns: cols, rows: rows, tiles: true,
                                pixels: { (pixels, .rgb, width, height) }) ?? []
                        let pixelTraffic = store.takePending().utf8.count + store.takeEdits().utf8.count
                        let deleteTraffic = store.takeDeletes().utf8.count
                        var cellTraffic = 0
                        if !prevRows.isEmpty {
                            for (oldRow, newRow) in zip(prevRows, cellRows) where oldRow != newRow {
                                cellTraffic += newRow.utf8.count
                            }
                        }
                        prevRows = cellRows
                        totalWireBytes += pixelTraffic + deleteTraffic + cellTraffic
                        if turn >= 4 {
                            steadyPixelBytes += pixelTraffic
                            steadyCellBytes += cellTraffic
                        }
                    }
                }
            }
            return (steadyPixelBytes, steadyCellBytes, totalWireBytes)
        }

        let withRetention = runTurns(byteLimit: TerminalImageStore.defaultRecurringRetainedByteLimit)
        // Steady-state turns 4..<20 (16 turns) send zero pixel traffic with recurring retention.
        #expect(withRetention.steadyPixelBytes == 0)
        #expect(withRetention.steadyCellBytes > 0)
        // Verify cell switching is dramatically smaller than resending compressed edits each turn.
        let editBoxBytes =
            KittyGraphics.edit(
                pixels: Array(pixelsB[half...]), format: .rgb, x: 0, y: 0, width: width, height: height / 2, id: 2,
                compressed: true
            ).utf8.count
        let perTurnCells = withRetention.steadyCellBytes / 16
        #expect(perTurnCells * 10 < editBoxBytes, "cell switch (\(perTurnCells) B) vs edit (\(editBoxBytes) B)")
    }

    @Test("Sparse unsampled edits in a large strip do not falsely trigger recurring-strip retention")
    func sparseUnsampledEditsDoNotTriggerFalseRecurrence() {
        // 24x4 strip at 16x16 px/cell = 384x64 RGB = 73,728 bytes (> 4,096 B, so TileSignature
        // samples 256 evenly spaced 8-byte words every ~289 bytes).
        let cols = 24
        let rows = 4
        let width = 384
        let height = 64
        let rowBytes = width * 3
        let totalBytes = rowBytes * height
        let sampleCount = 256
        let lastWord = totalBytes - 8

        // Build a set of byte offsets covered by any of the 256 sampled 8-byte words.
        var sampled = [Bool](repeating: false, count: totalBytes)
        for i in 0..<sampleCount {
            let offset = (i * lastWord) / (sampleCount - 1)
            for b in offset..<(offset + 8) { sampled[b] = true }
        }
        // Pick unsampled pixels spaced every 24px across rows 2 and 58 so the edit box
        // is not split by `splitColumnIntervals` and spans >= 25% of the strip while
        // every mutated byte lies strictly between TileSignature's 256 sampled words.
        var mutatedOffsets: [Int] = []
        for row in [2, 58] {
            for col in stride(from: 6, to: width - 6, by: 24) {
                let target = row * rowBytes + col * 3
                var pos = target
                while pos + 3 <= (row + 1) * rowBytes {
                    if !sampled[pos] && !sampled[pos + 1] && !sampled[pos + 2] {
                        mutatedOffsets.append(pos)
                        break
                    }
                    pos += 3
                }
            }
        }
        #expect(mutatedOffsets.count >= 20)

        struct FrameSig: ImageStoreSignature {
            let id: Int
            var storeBucket: Int { id }
        }
        let base = [UInt8](repeating: 0x20, count: totalBytes)
        let sig0 = TerminalImageStore.TileSignature(width: width, height: height, format: .rgb, bytes: base)

        KittyGraphics.withSupport(true, compression: false) {
            KittyGraphics.withEditsPictures(true) {
                let store = TerminalImageStore()
                var totalEditBytes = 0
                var totalFreshBytes = 0
                for frame in 0..<6 {
                    var pixels = base
                    let v = UInt8(10 + frame * 37)
                    for (idx, pos) in mutatedOffsets.enumerated() {
                        pixels[pos] = v &+ UInt8(truncatingIfNeeded: idx)
                    }
                    let sig = TerminalImageStore.TileSignature(width: width, height: height, format: .rgb, bytes: pixels)
                    // Confirm our fixture genuinely collides on TileSignature's sampled hash.
                    #expect(sig.hash == sig0.hash)
                    _ = store.placeholderRows(
                        token: "sparse", signature: FrameSig(id: frame + 1), columns: cols, rows: rows, tiles: true,
                        pixels: { (pixels, .rgb, width, height) })
                    let pending = store.takePending()
                    let edits = store.takeEdits()
                    _ = store.takeDeletes()
                    if frame >= 2 {
                        totalFreshBytes += pending.utf8.count
                        totalEditBytes += edits.utf8.count
                    }
                }
                // Every frame is distinct: must stay on in-place edits with zero false recurring retention.
                #expect(totalFreshBytes == 0, "unexpected whole-strip retransmits: \(totalFreshBytes) B vs edits \(totalEditBytes) B")
                #expect(totalEditBytes > 0)
                #expect(store.recurringCache.retainedBytes == 0)
            }
        }
    }

    @Test("Sharing a strip image and transitioning fresh clears lastExactDigest so the new image is recorded")
    func staleLastExactDigestAfterSharedImageTransition() {
        KittyGraphics.withEditsPictures(true) {
            let screen = RecurringScreen()
            let picA = stripPicture(bottomVariant: 10)
            let picB = stripPicture(bottomVariant: 20)
            let picC = stripPicture(bottomVariant: 30)
            let picD = stripPicture(bottomVariant: 40)

            // Frame 1 -> 2: "a" edits in place A -> B, caching lastExactDigest = digest(B).
            _ = screen.frame(picA, for: "a")
            _ = screen.frame(picB, for: "a")
            #expect(screen.editCount == 1)

            // Token "b" shares picB's bottom strip so "a" is no longer the sole holder.
            _ = screen.frame(picB, for: "b")

            // Frame 3: "a" moves B -> C via fresh transmit (candidateEdit declined because shared).
            _ = screen.frame(picC, for: "a")
            #expect(screen.newImages == 1 && screen.editCount == 0)

            // Frame 4: "a" edits in place C -> D; must record digest(C), not stale digest(B).
            _ = screen.frame(picD, for: "a")
            #expect(screen.editCount == 1)

            // Frame 5: "a" returns to C -> must detect recurrence and retain D.
            let rowsC = screen.frame(picC, for: "a")
            #expect(screen.shows(rowsC, picC))
            #expect(screen.newImages == 1 && screen.editCount == 0, "returning to C must trigger recurring mode")
            #expect(screen.store.recurringCache.retainedBytes > 0)
        }
    }
}
