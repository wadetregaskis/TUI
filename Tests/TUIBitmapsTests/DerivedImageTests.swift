//  🖥️ TUI — A Terminal UI framework for Swift
//  DerivedImageTests.swift
//
//  Copies of a picture the terminal draws, changed for a translucent layer
//  over it: transmitted once, re-pointed at by the cells under the layer
//  (`Terminal graphics protocols.md` §14).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIBitmaps
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("Derived copies of a terminal picture")
struct DerivedImageTests {
    private func signature(_ label: String) -> TerminalImageSignature {
        TerminalImageSignature(
            source: .file(label), rawWidth: 8, rawHeight: 8, pixelWidth: 8, pixelHeight: 8,
            colorMode: .trueColor, toneCurve: nil, edgeContrast: 0, dithering: .none,
            monoInk: RGBA(r: 255, g: 255, b: 255), monoPaper: RGBA(r: 0, g: 0, b: 0),
            terminalColors: .unknown)
    }

    /// A store holding one 4 × `rows` picture, its pending escapes taken.
    private func storeWithPicture(rows count: Int = 2) -> (TerminalImageStore, [String]) {
        let store = TerminalImageStore()
        let rows = store.placeholderRows(
            token: "a", signature: signature("one"), columns: 4, rows: count,
            pixels: { ([UInt8](repeating: 0x80, count: 8 * 8 * 4), .rgba, 8, 8) })
        _ = store.takePending()
        return (store, rows ?? [])
    }

    /// Whether `escapes` name image `id` — exactly, not as the start of a longer id.
    private func names(_ escapes: String, _ id: KittyGraphics.ImageID) -> Bool {
        [",", ";", "\u{1B}"].contains { escapes.contains("i=\(id)\($0)") }
    }

    /// The image cells of `line`, read back.
    private func pictureCells(_ line: String) -> [KittyGraphics.PlaceholderCell?] {
        FrameBuffer.cells(in: line, through: line.strippedLength, defaultForeground: .white, surface: .black).map { cell in
            guard let cell, let ink = cell.foreground?.rgbComponents else { return nil }
            return KittyGraphics.placeholderCell(cell.character, foreground: ink)
        }
    }

    @Test("A placeholder cell reads back as the image, row and column it names")
    func placeholderRoundTrip() {
        let rows = KittyGraphics.placeholderRows(id: 0x0A_0B0C, columns: 3, rows: 2)
        for (row, line) in rows.enumerated() {
            #expect(
                pictureCells(line) == (0..<3).map { KittyGraphics.PlaceholderCell(id: 0x0A_0B0C, row: row, column: $0) })
        }
        let cell = KittyGraphics.PlaceholderCell(id: 7, row: 1, column: 2)
        #expect(pictureCells(cell.spelled) == [cell])
        #expect(KittyGraphics.placeholderCell("a", foreground: (0, 0, 7)) == nil)
    }

    @Test("A copy has an id of its own, at the same cell, and is made once")
    func copyMadeOnce() throws {
        let (store, rows) = storeWithPicture()
        let picture = try #require(pictureCells(rows[1])[2])
        let transform = ImageTransform(blurs: true, toward: (20, 30, 40), fraction: 0.5)
        let copy = try #require(store.derived(picture, by: transform))
        #expect(copy.id != picture.id)
        #expect(copy.row == 1 && copy.column == 2)
        let pending = store.takePending()
        #expect(names(pending, copy.id), "the copy is transmitted")
        #expect(pending.contains("a=p,U=1"), "and placed in the picture's box")
        #expect(store.derived(picture, by: transform) == copy)
        #expect(store.takePending().isEmpty, "asked again, it costs nothing")
        #expect(store.average(of: picture, by: transform) != nil)
    }

    /// The oldest goes once two frames have ended without asking for it: one the
    /// frame being built asked for is named by its cells, and one the frame
    /// before asked for is likely to be asked for again.
    @Test("A picture keeps a few copies, and the oldest goes")
    func copiesAreCapped() throws {
        let (store, rows) = storeWithPicture()
        let picture = try #require(pictureCells(rows[0])[0])
        let first = try #require(store.derived(picture, by: ImageTransform(blurs: false, toward: (0, 0, 0), fraction: 1 / 64)))
        for step in 2...DerivedImages.limit {
            _ = store.derived(picture, by: ImageTransform(blurs: false, toward: (0, 0, 0), fraction: Double(step) / 64))
        }
        _ = store.takePending()
        #expect(store.takeDeletes().isEmpty, "the frame that made them ends")
        #expect(store.takeDeletes().isEmpty, "and one that asked for none of them")
        _ = store.derived(picture, by: ImageTransform(blurs: true, toward: (0, 0, 0), fraction: 0))
        let delete = "a=d,d=I,q=2,i=\(first.id)\u{1B}"
        // After the frame's cells, not before them: a cell may still name it.
        #expect(!store.takePending().contains(delete), "not ahead of the cells")
        #expect(store.takeDeletes().contains(delete), "the oldest copy is deleted after them")
    }

    /// A gradient over a picture is a translucent field of another alpha on each
    /// of its rows, so a copy of the picture for each: twenty for a scrim twenty
    /// rows tall. The store kept eight, and each copy past them pushed out one an
    /// earlier row of the same frame had just been pointed at. Its delete went
    /// after the frame's cells, and those rows drew nothing.
    @Test("Every copy one frame asks for outlives that frame's cells")
    func copiesOfOneFrameAllStay() throws {
        let (store, rows) = storeWithPicture()
        let picture = try #require(pictureCells(rows[0])[0])
        let asked = 20
        let copies = try (1...asked).map { step in
            try #require(store.derived(picture, by: ImageTransform(blurs: false, toward: (0, 0, 0), fraction: Double(step) / 64)))
        }
        #expect(Set(copies.map(\.id)).count == asked, "a copy for each")
        _ = store.takePending()
        let deletes = store.takeDeletes()
        for copy in copies {
            #expect(!names(deletes, copy.id), "copy \(copy.id), which the frame's cells name, was deleted after them")
        }
        // The next frame, the same picture under the same gradient: nothing is
        // made again, and nothing goes.
        let again = try (1...asked).map { step in
            try #require(store.derived(picture, by: ImageTransform(blurs: false, toward: (0, 0, 0), fraction: Double(step) / 64)))
        }
        #expect(again == copies, "the same copies")
        #expect(store.takePending().isEmpty, "none sent again")
        #expect(store.takeDeletes().isEmpty)
    }

    /// The scenario itself: a caption scrim, clear at the top and black at the
    /// bottom, over a picture twenty rows tall.
    @Test("A translucent gradient over a picture leaves every row it covers a copy the terminal still holds")
    func gradientScrimOverPicture() throws {
        let (store, rows) = storeWithPicture(rows: 20)
        let context = makeRenderContext(width: 4, height: 20)
        let composite = ColorDepth.withCurrent(.truecolor) {
            let scrim = renderToBuffer(
                LinearGradient(colors: [.clear, .rgb(0, 0, 0)], startPoint: .top, endPoint: .bottom)
                    .frame(width: 4, height: 20),
                context: context)
            // As a layer is spent over the finished page, at the root.
            return FrameBuffer(lines: rows).compositedResolvingOpacity(
                with: scrim, at: (x: 0, y: 0), palette: context.environment.palette, images: store)
        }
        let named = Set(composite.lines.flatMap(pictureCells).compactMap { $0?.id })
        try #require(named.count > DerivedImages.limit, "a copy for most rows: \(named.count) images named")
        _ = store.takePending()
        let deletes = store.takeDeletes()
        for id in named.sorted() {
            #expect(!names(deletes, id), "image \(id), named by a row, was deleted after the frame's cells")
        }
    }

    /// A copy used every frame stays: the one pushed out is the least lately
    /// used, not the first made (2026-10-29 review: a greyscale picture beside
    /// an animated hue rotation lost its copy every eighth frame).
    @Test("A copy in use is not the one pushed out")
    func usedCopyStays() throws {
        let (store, rows) = storeWithPicture()
        let picture = try #require(pictureCells(rows[0])[0])
        let kept = ImageTransform(blurs: false, toward: (0, 0, 0), fraction: 1 / 64)
        let first = try #require(store.derived(picture, by: kept))
        var deletes = ""
        // A frame a step: the copy in use, and another of its own.
        for step in 2...(DerivedImages.limit + 5) {
            #expect(store.derived(picture, by: kept) == first, "reused at step \(step)")
            _ = store.derived(picture, by: ImageTransform(blurs: false, toward: (0, 0, 0), fraction: Double(step) / 64))
            _ = store.takePending()
            deletes += store.takeDeletes()
        }
        #expect(deletes.contains("a=d"), "the copies no frame asks for any more do go")
        #expect(!deletes.contains("i=\(first.id)\u{1B}"))
        #expect(store.derived(picture, by: kept) == first)
    }

    @Test("A copy that is itself faded a step a frame is not pushed out by the fade's copies")
    func fadedCopyStays() throws {
        let (store, lines) = storeWithPicture()
        let cell = try #require(pictureCells(lines[0]).compactMap { $0 }.first)
        let tint = ImageTransform(blurs: false, toward: (0, 0, 0), fraction: 0.25)
        let tinted = try #require(store.derived(cell, by: tint))
        for step in 1...20 {
            _ = store.takePending()
            let fade = ImageTransform(blurs: false, toward: (255, 255, 255), fraction: Double(step) / 64)
            let faded = store.derived(tinted, by: fade)
            #expect(faded != nil, "step \(step)")
            #expect(!names(store.takeDeletes(), tinted.id), "step \(step)")
        }
    }

    @Test("Letting a picture go deletes its copies")
    func releaseDeletesCopies() throws {
        let (store, rows) = storeWithPicture()
        let picture = try #require(pictureCells(rows[0])[0])
        let copy = try #require(store.derived(picture, by: ImageTransform(blurs: true, toward: (0, 0, 0), fraction: 0)))
        _ = store.takePending()
        store.release(token: "a")
        let deletes = store.takeDeletes()
        #expect(deletes.contains("a=d,d=I,q=2,i=\(picture.id)\u{1B}") && deletes.contains("a=d,d=I,q=2,i=\(copy.id)\u{1B}"))
    }

    @Test("Translucent paint composited over a picture re-points the cells it covers")
    func compositeRePoints() throws {
        let (store, rows) = storeWithPicture()
        let base = FrameBuffer(lines: rows)
        let context = makeRenderContext(width: 2, height: 1)
        let pane = renderToBuffer(Color.rgb(0, 0, 255).opacity(0.5).frame(width: 2, height: 1), context: context)
        let composite = base.compositedCarryingClaimsOverNothing(
            with: pane, at: (x: 1, y: 0),
            in: CompositeEnvironment(palette: context.environment.palette, linearLight: false, images: store))
        let cells = pictureCells(composite.lines[0])
        let original = try #require(cells[0])
        let covered = try #require(cells[1])
        #expect(covered.id != original.id, "a covered cell draws the copy")
        #expect(covered.row == 0 && covered.column == 1, "at its own cell of it")
        #expect(cells[3]?.id == original.id, "an uncovered cell draws the picture")
        #expect(names(store.takePending(), covered.id), "the copy reaches the terminal")
    }

    /// A glyph cannot be a picture's cell. Where the terminal draws a picture
    /// under text, it stands on the terminal's own field and carries the mark
    /// that lays its cell of the copy under it; elsewhere it stands on the
    /// copy's average colour, a block behind the letter.
    @Test("A glyph over a picture is marked for the copy under it, where the terminal draws one there", arguments: [true, false])
    func glyphOverPicture(underText: Bool) throws {
        let (store, rows) = storeWithPicture()
        let base = FrameBuffer(lines: rows)
        let context = makeRenderContext(width: 2, height: 1)
        let pane = renderToBuffer(Text("ab").background(Color.rgb(0, 0, 255).opacity(0.5)), context: context)
        let line = KittyGraphics.withPictureUnderTextSupport(underText) {
            base.compositedCarryingClaimsOverNothing(
                with: pane, at: (x: 1, y: 0),
                in: CompositeEnvironment(palette: context.environment.palette, linearLight: false, images: store)
            ).lines[0]
        }
        #expect(line.stripped.contains("ab"))
        let (_, runs) = PictureUnderTextMarker.extracting(line)
        if underText {
            let run = try #require(runs.first)
            #expect(run.column == 1 && run.columns == 2, "the two glyphs, one run")
            #expect(run.width == 2 * DerivedImages.pixelsAcross && run.height == DerivedImages.pixelsDown)
            #expect(run.x == DerivedImages.pixelsAcross, "from the copy's second cell")
            #expect(line.contains("49"), "on the terminal's own field")
        } else {
            #expect(runs.isEmpty)
        }
    }

    /// The screen root's route: a layer lifted off the page — an `.offset` panel, a
    /// popover — is spent over the finished page (`compositingOverlays`), not at a
    /// compositor inside the tree, and found the picture there just the same.
    @Test("A floating layer spent over a picture at the root re-points the cells it covers")
    func rootCompositeRePoints() throws {
        let (store, rows) = storeWithPicture()
        let page = FrameBuffer(lines: rows)
        let context = makeRenderContext(width: 2, height: 1)
        let pane = renderToBuffer(Color.rgb(0, 0, 255).opacity(0.5).frame(width: 2, height: 1), context: context)
        let composite = page.compositedResolvingOpacity(
            with: pane, at: (x: 1, y: 0), palette: context.environment.palette, images: store)
        let cells = pictureCells(composite.lines[0])
        let original = try #require(cells[0])
        #expect(cells[1].map { $0.id != original.id } == true, "a covered cell draws the copy")
        #expect(cells[3]?.id == original.id, "an uncovered cell draws the picture")
    }

    /// A material is a painter: its translucent field is under the content, and its
    /// alpha is the painter's claim, not the cell's own. Read from the cell, a thin
    /// material mixed the copy all the way to its tint — a solid panel over a photo.
    @Test("A painter's field mixes the copy by the painter's alpha")
    func painterMixesByItsAlpha() throws {
        let (store, rows) = storeWithPicture()
        let behind = try #require(
            FrameBuffer.cells(in: rows[0], through: 4, defaultForeground: .white, surface: .black)[1])
        let picture = try #require(pictureCells(rows[0])[1])
        var alpha = FrameBuffer.CellAlpha(layer: 1)
        let tint = Color.rgb(200, 190, 170)
        alpha.painterFields = [FrameBuffer.PainterField(colour: tint, layer: 1, field: 0.5)]
        alpha.frosts = true
        let blank = FrameBuffer.RowCell(character: " ", style: SGRState())
        let drawn = try #require(FrameBuffer.overPicture(behind, under: blank, alpha: alpha, surface: .black, images: store))
        let ink = try #require(drawn.foreground?.rgbComponents)
        let copy = try #require(KittyGraphics.placeholderCell(drawn.character, foreground: ink))
        #expect(copy.id != picture.id && copy.row == picture.row && copy.column == picture.column)
        let halfWay = ImageTransform(blurs: true, toward: (200, 190, 170), fraction: 0.5)
        #expect(store.average(of: picture, by: halfWay) != nil, "the copy made is the one mixed half-way")
        #expect(store.average(of: picture, by: ImageTransform(blurs: true, toward: (200, 190, 170), fraction: 1)) == nil)
    }

    @Test("What stands on a material over a picture keeps its own fill")
    func ownFieldOverAPainter() throws {
        let (store, rows) = storeWithPicture()
        let behind = try #require(
            FrameBuffer.cells(in: rows[0], through: 4, defaultForeground: .white, surface: .black)[1])
        let picture = try #require(pictureCells(rows[0])[1])
        let blue = Color.rgb(0, 0, 255)
        let filled = FrameBuffer.RowCell(
            character: " ", style: SGRState().settingBackground(blue), background: blue)
        var alpha = FrameBuffer.CellAlpha(layer: 1)
        alpha.painterFields = [FrameBuffer.PainterField(colour: .rgb(200, 190, 170), layer: 1, field: 0.5)]
        alpha.frosts = true
        // Solid: no picture shows, and the ordinary blend draws the fill.
        #expect(FrameBuffer.overPicture(behind, under: filled, alpha: alpha, surface: .black, images: store) == nil)
        // Half there: the material, then the fill.
        alpha.field = 0.5
        #expect(FrameBuffer.overPicture(behind, under: filled, alpha: alpha, surface: .black, images: store) != nil)
        let both = ImageTransform(blurs: true, toward: (200, 190, 170), fraction: 0.5)
            .followed(by: ImageTransform(blurs: false, toward: (0, 0, 255), fraction: 0.5))
        #expect(store.average(of: picture, by: both) != nil)
    }

    @Test("Of two panels over a picture, both tint it")
    func nestedPainters() throws {
        let (store, rows) = storeWithPicture()
        let behind = try #require(
            FrameBuffer.cells(in: rows[0], through: 4, defaultForeground: .white, surface: .black)[1])
        let picture = try #require(pictureCells(rows[0])[1])
        var alpha = FrameBuffer.CellAlpha(layer: 1)
        alpha.painterFields = [
            FrameBuffer.PainterField(colour: .rgb(10, 20, 30), layer: 1, field: 0.25),
            FrameBuffer.PainterField(colour: .rgb(200, 190, 170), layer: 1, field: 0.5),
        ]
        let blank = FrameBuffer.RowCell(character: " ", style: SGRState())
        _ = try #require(FrameBuffer.overPicture(behind, under: blank, alpha: alpha, surface: .black, images: store))
        let both = ImageTransform(blurs: false, toward: (200, 190, 170), fraction: 0.5)
            .followed(by: ImageTransform(blurs: false, toward: (10, 20, 30), fraction: 0.25))
        #expect(store.average(of: picture, by: both) != nil)
    }

    @Test("A turning glyph on a translucent panel over a picture draws, a step at a time, what the line draws")
    func runOverAPicture() throws {
        let (store, rows) = storeWithPicture()
        let page = FrameBuffer(lines: rows)
        let field = "\u{1B}[48;2;0;0;255m"
        var pane = FrameBuffer(lines: ["\(field)a \u{1B}[0m"])
        pane.opacityRegions = [OpacityRegion(offsetX: 0, offsetY: 0, width: 2, height: 1, opacity: 0.5)]
        pane.animatedCells = [
            AnimatedCellRun(
                offsetX: 0, offsetY: 0, width: 2, frames: ["\(field)a \u{1B}[0m", "\(field)b \u{1B}[0m"], clock: .content)
        ]
        let palette = makeRenderContext(width: 4, height: 2).environment.palette
        let composite = page.compositedResolvingOpacity(with: pane, at: (x: 1, y: 0), palette: palette, images: store)
        let run = try #require(composite.animatedCells.first)
        let line = pictureCells(composite.lines[0])
        let blank = try #require(line[2], "the panel's blank cell shows the picture: \(composite.lines[0].debugDescription)")
        for frame in run.frames {
            #expect(pictureCells(frame)[1] == blank, "\(frame.debugDescription)")
        }
    }

    /// A picture inside a fade: its rows were left at full strength, since the
    /// resolution read each cell's id as a colour. Each cell now draws a copy mixed
    /// toward what is behind it by the fade.
    @Test("A faded picture draws a copy mixed toward the ground")
    func fadedPictureDrawsCopy() throws {
        let (store, rows) = storeWithPicture()
        var page = FrameBuffer(lines: rows)
        page.opacityRegions = [OpacityRegion(offsetX: 0, offsetY: 0, width: 4, height: 2, opacity: 0.5)]
        let context = makeRenderContext(width: 4, height: 2)
        let ground = Color.rgb(10, 20, 30)
        let faded = page.resolvingOpacity(surface: ground, palette: context.environment.palette, images: store)
        let original = try #require(pictureCells(rows[1])[3])
        let drawn = try #require(pictureCells(faded.lines[1])[3])
        #expect(drawn.id != original.id && drawn.row == 1 && drawn.column == 3, "the copy, at the same cell")
        let halfWay = ImageTransform(blurs: false, toward: (10, 20, 30), fraction: 0.5)
        #expect(store.average(of: original, by: halfWay) != nil, "mixed half-way toward the ground")
    }

    @Test("Unfaded, or with no store to copy from, a picture is drawn as it is")
    func unfadedPictureUnchanged() throws {
        let (store, rows) = storeWithPicture()
        var page = FrameBuffer(lines: rows)
        page.opacityRegions = [OpacityRegion(offsetX: 0, offsetY: 0, width: 4, height: 2, opacity: 0.5)]
        let palette = makeRenderContext(width: 4, height: 2).environment.palette
        let withoutStore = page.resolvingOpacity(surface: .rgb(10, 20, 30), palette: palette, images: nil)
        #expect(pictureCells(withoutStore.lines[0]) == pictureCells(rows[0]))
        page.opacityRegions = [OpacityRegion(offsetX: 0, offsetY: 0, width: 4, height: 2, opacity: 1)]
        let unfaded = page.resolvingOpacity(surface: .rgb(10, 20, 30), palette: palette, images: store)
        #expect(pictureCells(unfaded.lines[0]) == pictureCells(rows[0]))
    }

    /// A fade keeps the picture's detail: its copy is made from the picture's own
    /// pixels at their own size, where a frost's is the small copy, blurred.
    @Test("An unblurred copy is sent at the picture's size; a frosted one small")
    func copyResolution() throws {
        let store = TerminalImageStore()
        let rows = try #require(
            store.placeholderRows(
                token: "a", signature: signature("big"), columns: 4, rows: 2,
                pixels: { ([UInt8](repeating: 0x80, count: 16 * 16 * 4), .rgba, 16, 16) }))
        _ = store.takePending()
        let picture = try #require(pictureCells(rows[0])[0])
        _ = store.derived(picture, by: ImageTransform(blurs: false, toward: (0, 0, 0), fraction: 0.5))
        #expect(store.takePending().contains("s=16,v=16"), "the picture's own 16 × 16")
        _ = store.derived(picture, by: ImageTransform(blurs: true, toward: (0, 0, 0), fraction: 0.5))
        #expect(store.takePending().contains("s=8,v=8"), "the small copy: 4 cells × 2 across, 2 × 4 down")
    }

    /// The page behind a sheet: its colours veiled toward the scrim, and a picture
    /// on it, which kept its own brightness, now a copy veiled the same way — in
    /// linear light, as `Color.compositing(_:over:)` veils the page's colours.
    @Test("A picture behind a sheet draws a copy veiled toward the scrim")
    func veiledPictureDrawsCopy() throws {
        let (store, rows) = storeWithPicture()
        let palette = makeRenderContext(width: 8, height: 2).environment.palette
        let page = FrameBuffer(lines: rows.map { $0 + "abc" })
        let scrim = Color.rgb(0, 0, 0)
        let veiled = page.veiledAsBackdrop(by: scrim, surface: .rgb(250, 250, 250), palette: palette, images: store)
        let original = try #require(pictureCells(rows[0])[2])
        let drawn = try #require(pictureCells(veiled.lines[0])[2])
        #expect(drawn.id != original.id && drawn.row == 0 && drawn.column == 2)
        let veil = FrameBuffer.modalVeilTransform(toward: (0, 0, 0))
        #expect(store.average(of: original, by: veil) != nil, "veiled as the page's colours are")
        // The text after the picture is veiled as it would be on its own.
        let text = FrameBuffer(lines: ["abc"]).veiledAsBackdrop(by: scrim, surface: .rgb(250, 250, 250), palette: palette)
        let after = paintedCells(veiled.lines[0])
        #expect(after[4].glyph == "a")
        #expect(after[4].visibleState == paintedCells(text.lines[0])[0].visibleState)
        // Without the store, the picture keeps its own.
        let unknowing = page.veiledAsBackdrop(by: scrim, surface: .rgb(250, 250, 250), palette: palette)
        #expect(pictureCells(unknowing.lines[0])[2] == original)
    }

    /// The row a coloured card draws: its field stated once, at the start, since
    /// a picture's cells leave it in force.
    @Test("The field round a picture behind a sheet is veiled after the picture as before it")
    func veiledFieldAfterAPicture() throws {
        let (store, rows) = storeWithPicture()
        let palette = makeRenderContext(width: 8, height: 2).environment.palette
        let page = FrameBuffer(lines: ["\u{1B}[48;2;0;0;255mab" + rows[0] + "cd\u{1B}[0m"])
        let veiled = page.veiledAsBackdrop(
            by: .rgb(0, 0, 0), surface: .rgb(250, 250, 250), palette: palette, images: store)
        #expect(!veiled.lines[0].contains("48;2;0;0;255"), "\(veiled.lines[0].debugDescription)")
        let fields = paintedCells(veiled.lines[0]).map(\.visibleState.backgroundColour)
        #expect(Set(fields.map { "\(String(describing: $0))" }).count == 1, "\(fields)")
    }

    @Test("A glyph over a transparent part of a picture stands on what is behind the picture")
    func glyphOverClearPixels() throws {
        let store = TerminalImageStore()
        let clear = [UInt8](repeating: 0, count: 4 * 2 * 4)
        let rows = try #require(
            store.placeholderRows(
                token: "clear", signature: signature("clear"), columns: 4, rows: 2, pixels: { (clear, .rgba, 4, 2) }))
        let base = FrameBuffer(lines: rows.map { "\u{1B}[48;2;255;255;255m" + $0 + "\u{1B}[0m" })
        let context = makeRenderContext(width: 2, height: 1)
        let pane = renderToBuffer(Text("ab").opacity(0.9), context: context)
        let line = ColorDepth.withCurrent(.truecolor) {
            KittyGraphics.withPictureUnderTextSupport(false) {
                base.compositedCarryingClaimsOverNothing(
                    with: pane, at: (x: 1, y: 0),
                    in: CompositeEnvironment(palette: context.environment.palette, linearLight: false, images: store)
                ).lines[0]
            }
        }
        let cell = paintedCells(line)[1]
        #expect(cell.glyph == "a")
        #expect(cell.visibleState.backgroundColour == .rgb(255, 255, 255), "\(line.debugDescription)")
    }

    @Test("A translucent layer covers the clear parts of a picture as it covers the page beside it")
    func scrimOverClearPixels() throws {
        let store = TerminalImageStore()
        let clear = [UInt8](repeating: 0, count: 4 * 2 * 4)
        let rows = try #require(
            store.placeholderRows(
                token: "clear", signature: signature("clear"), columns: 4, rows: 2, pixels: { (clear, .rgba, 4, 2) }))
        let white = "\u{1B}[48;2;255;255;255m"
        let base = FrameBuffer(lines: rows.map { white + $0 + white + "  \u{1B}[0m" })
        let context = makeRenderContext(width: 6, height: 2)
        let line = ColorDepth.withCurrent(.truecolor) {
            let scrim = renderToBuffer(Color.rgb(0, 0, 0).opacity(0.5).frame(width: 6, height: 2), context: context)
            return base.compositedCarryingClaimsOverNothing(
                with: scrim, at: (x: 0, y: 0),
                in: CompositeEnvironment(palette: context.environment.palette, linearLight: false, images: store)
            ).lines[0]
        }
        #expect(pictureCells(line)[1] != nil, "precondition: the picture is still drawn")
        let fields = paintedCells(line).map(\.visibleState.backgroundColour)
        #expect(fields[1] == fields[5], "\(line.debugDescription)")
    }

    /// The veil's strength (the owner, 2026-10-28): each colour keeps 40% of its
    /// colour toward its Rec. 709 grey, then a quarter of it over the scrim in
    /// linear light; a picture's pixels take the same two steps. Red over black
    /// is (135, 33, 33) muted, then (70, 12, 12).
    @Test("The veil mutes a colour and a picture's pixels alike, then keeps a quarter")
    func veilStrength() {
        let palette = makeRenderContext(width: 8, height: 1).environment.palette
        let page = FrameBuffer(lines: ["\u{1B}[38;2;255;0;0mx\u{1B}[0m"])
        let veiled = page.veiledAsBackdrop(by: .rgb(0, 0, 0), surface: .rgb(0, 0, 0), palette: palette)
        #expect(veiled.lines[0].contains("38;2;70;12;12"), "\(veiled.lines[0].debugDescription)")
        let pixels = DerivedImages.applying(
            FrameBuffer.modalVeilTransform(toward: (0, 0, 0)), to: [255, 0, 0, 255], width: 1, height: 1)
        #expect(pixels == [70, 12, 12, 255])
    }

    /// Layers stack: a faded picture under a sheet is a copy veiled again. The
    /// store makes that from the picture itself, by the fade and then the veil —
    /// a copy's own id names no picture the store holds, and its row's colours,
    /// id included, were rewritten by the veil, so left alone it drew nothing.
    @Test("A copy is copied again from the picture, by both transforms in turn")
    func copyOfACopy() throws {
        let (store, rows) = storeWithPicture()
        let picture = try #require(pictureCells(rows[0])[1])
        let fade = ImageTransform(blurs: false, toward: (250, 250, 250), fraction: 0.6)
        let veil = ImageTransform(blurs: false, toward: (0, 0, 0), fraction: 0.5, linearLight: true)
        let faded = try #require(store.derived(picture, by: fade))
        let veiled = try #require(store.derived(faded, by: veil))
        #expect(veiled.id != faded.id && veiled.id != picture.id)
        #expect(veiled.row == picture.row && veiled.column == picture.column)
        #expect(store.average(of: picture, by: fade.followed(by: veil)) != nil, "made from the picture, fade then veil")
        let throughTheCopy = store.average(of: faded, by: veil).map { [$0.red, $0.green, $0.blue] }
        let fromThePicture = store.average(of: picture, by: fade.followed(by: veil)).map { [$0.red, $0.green, $0.blue] }
        #expect(throughTheCopy == fromThePicture)
    }

    /// A picture inside a repeating fade, or behind one, is replayed from frames
    /// built for every phase of every row at each render. Each frame's cells asked
    /// the store for a copy at that phase, rows outermost, so with more levels than
    /// the store keeps of one picture each row made them all again, evicting the
    /// last row's: about rows × levels transmits in one render, and frames naming
    /// copies deleted after it (hunt 11-20, H-15). Under a cycle a picture's copy
    /// is now taken at one of `DerivedImages.limit` levels, so the cycle's copies
    /// fit the store and every frame names one it still holds.
    @Test("A picture in or behind a repeating fade is copied once per level, and every frame names a copy still held",
        arguments: [false, true])
    func cyclingFadeOverPicture(behind: Bool) throws {
        let (store, rows) = storeWithPicture(rows: 4)
        // A 20-phase breath from 1 down to 0.3 and back, eleven levels, drawn at its fourth.
        let phases = (0..<20).map { (step: Int) -> Double in 1 - 0.07 * Double(min(step, 20 - step)) }  // Typed, for the type checker.
        let cycle = OpacityCycle(phases: phases, clock: .content)
        let context = makeRenderContext(width: 4, height: 4)
        let palette = context.environment.palette
        let resolved: FrameBuffer
        if behind {
            var scrim = renderToBuffer(Color.rgb(0, 0, 255).opacity(0.5).frame(width: 4, height: 4), context: context)
            // As `.opacity` stamps its cycle: on its rectangle and on the claim inside.
            scrim.opacityRegions = OpacityFading.fading(
                scrim.opacityRegions, by: phases[3], cycle: cycle, wholeOf: scrim, appendingRectangle: true)
            resolved = FrameBuffer(lines: rows).compositedResolvingOpacity(
                with: scrim, at: (x: 0, y: 0), palette: palette, images: store)
        } else {
            var page = FrameBuffer(lines: rows)
            page.opacityRegions = [
                OpacityRegion(offsetX: 0, offsetY: 0, width: 4, height: 4, opacity: phases[3], cycle: cycle)
            ]
            resolved = page.resolvingOpacity(surface: .rgb(10, 20, 30), palette: palette, images: store)
        }
        #expect(resolved.animatedCells.count == 4, "every row still replays its cycle")
        let transmits = store.takePending().components(separatedBy: "a=t,q=2").count - 1
        #expect(transmits <= DerivedImages.limit, "one copy per level, not per row")
        let named = Set(
            (resolved.lines + resolved.animatedCells.flatMap(\.frames)).flatMap(pictureCells).compactMap { $0?.id })
        #expect(named.count > 1, "the frames draw copies")
        let deletes = store.takeDeletes()
        for id in named.sorted() {
            #expect(!names(deletes, id), "image \(id), named by a frame, is still held")
        }
    }

    private struct PictureView: View, Renderable {
        let signature: TerminalImageSignature
        var body: Never { fatalError("Renderable test view") }
        func sizeThatFits(_ proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
            ViewSize(width: 4, height: 2)
        }
        func renderToBuffer(context: RenderContext) -> FrameBuffer {
            let rows = context.environment.terminalImageStore?.placeholderRows(
                token: "vr-pic", signature: signature, columns: 4, rows: 2,
                pixels: { ([UInt8](repeating: 0x80, count: 8 * 8 * 4), .rgba, 8, 8) }) ?? []
            return FrameBuffer(lines: rows)
        }
    }

    @Test("ViewRenderer transmits derived images produced while compositing overlays before cells")
    func viewRendererFlushesDerivedImagesCreatedDuringOverlayComposition() {
        withColorDepth(.truecolor) {
            KittyGraphics.withSupport(true) {
                KittyGraphics.withClassicPlacements(false) {
                    KittyGraphics.withSixel(false) {
                        let mock = MockTerminal()
                        mock.size = (20, 4)
                        ViewRenderer(terminal: mock).render(
                            PictureView(signature: signature("vr-fade")).opacity(0.5), plainText: false)
                        let transmits = mock.allOutput.components(separatedBy: "a=t,").count - 1
                        #expect(transmits >= 2, "expected original and opacity-derived a=t, got \(transmits)")

                        KittyGraphics.withSixel(true) {
                            let sixelMock = MockTerminal()
                            sixelMock.size = (20, 4)
                            ViewRenderer(terminal: sixelMock).render(
                                PictureView(signature: signature("vr-sixel")), plainText: false)
                            #expect(!sixelMock.allOutput.unicodeScalars.contains(.terminalImagePlaceholder))
                        }
                    }
                }
            }
        }
    }
}
