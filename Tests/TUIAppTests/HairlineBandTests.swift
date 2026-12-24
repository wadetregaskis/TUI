//  🖥️ TUI — A Terminal UI framework for Swift
//  HairlineBandTests.swift
//
//  A band of rows that moves with hairlines in it, on a host that moves a
//  placement with the cells it lies on: what the terminal shows after each
//  frame, in a model of one, against what the frame asked for.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUITerminalHost
@testable import TUITestSupport

// MARK: - A terminal's placements

/// What a terminal that moves placements with a scrolled region holds: enough
/// of the protocol for what the writer and the layer send.
private struct PlacementModel {
    struct Key: Hashable {
        var image: Int
        var placement: Int
    }

    struct Line: Hashable {
        var row: Int
        var column: Int
        var pixels: Int
        var image: Int
    }

    let height: Int
    private(set) var placements: [Key: Line] = [:]
    private(set) var images: Set<Int> = []
    /// Placements a region scrolled past its edge. Hosts may differ in what they
    /// do with one, so none should be left to them.
    private(set) var pushedOut = 0
    /// Placements of an image the terminal does not hold.
    private(set) var orphans = 0
    private(set) var placed = 0
    private var row = 1
    private var column = 1
    private var region: ClosedRange<Int>

    init(height: Int) {
        self.height = height
        region = 1...height
    }

    var lines: Set<Line> { Set(placements.values) }

    /// Reads `output`, and returns it without its graphics commands.
    mutating func feed(_ output: String) -> String {
        var rest = ""
        var pieces = output.components(separatedBy: "\u{1B}_G")
        control(pieces[0])
        rest += pieces.removeFirst()
        for piece in pieces {
            let parts = piece.components(separatedBy: "\u{1B}\\")
            graphics(parts[0])
            let text = parts.dropFirst().joined(separator: "\u{1B}\\")
            control(text)
            rest += text
        }
        return rest
    }

    private mutating func control(_ text: String) {
        for piece in text.components(separatedBy: "\u{1B}[").dropFirst() {
            guard let end = piece.firstIndex(where: { $0.isLetter }) else { continue }
            let numbers = piece[..<end].split(separator: ";").compactMap { Int($0) }
            switch piece[end] {
            case "H":
                row = numbers.first ?? 1
                column = numbers.count > 1 ? numbers[1] : 1
            case "r": region = numbers.count == 2 ? numbers[0]...numbers[1] : 1...height
            case "S": move(by: -(numbers.first ?? 1))
            case "T": move(by: numbers.first ?? 1)
            default: break
            }
        }
    }

    private mutating func move(by rows: Int) {
        for (key, line) in placements where region.contains(line.row) {
            if region.contains(line.row + rows) {
                placements[key]?.row += rows
            } else {
                placements[key] = nil
                pushedOut += 1
            }
        }
    }

    private mutating func graphics(_ command: String) {
        var keys: [String: String] = [:]
        for pair in command.prefix(while: { $0 != ";" }).split(separator: ",") {
            let sides = pair.split(separator: "=")
            if sides.count == 2 { keys[String(sides[0])] = String(sides[1]) }
        }
        let image = keys["i"].flatMap { Int($0) } ?? 0
        let key = Key(image: image, placement: keys["p"].flatMap { Int($0) } ?? 0)
        switch (keys["a"], keys["d"]) {
        case ("t", _): images.insert(image)
        case ("p", _):
            placed += 1
            if !images.contains(image) { orphans += 1 }
            placements[key] = Line(
                row: row, column: column, pixels: keys["w"].flatMap { Int($0) } ?? 0, image: image)
        case ("d", "i"): placements[key] = nil
        case ("d", "I"):
            images.remove(image)
            placements = placements.filter { $0.key.image != image }
        default: break
        }
    }
}

// MARK: - A frame with lines

/// The writer, the layer and the terminal they draw on.
@MainActor
private final class LinedScreen {
    let writer: FrameDiffWriter
    let layer = HairlineLayer(z: 1)
    let terminal = MockTerminal()
    let width: Int
    var screen: VTScreenModel
    var model: PlacementModel
    /// What the frame last drawn sent.
    var lastBytes = 0

    init(program: TerminalClient.Program = .ghostty, level: ScrollOutput?, width: Int, height: Int) {
        writer = FrameDiffWriter(program: program)
        writer.scrollOutput = level
        writer.framesAreHeld = true
        self.width = width
        screen = VTScreenModel(width: width, height: height)
        model = PlacementModel(height: height)
    }

    /// Draws `rows` as the run loop does: the strips, the cells, the lines.
    func draw(_ rows: [String]) {
        terminal.reset()
        let lines = writer.buildReusingOutputLines(
            buffer: FrameBuffer(lines: rows), terminalWidth: width, terminalHeight: rows.count,
            bgCode: "\u{1B}[48;5;235m", reset: "\u{1B}[0m")
        terminal.write(
            layer.prepare(
                rows: writer.hairlineRows,
                geometry: HairlineLayer.Geometry(cellWidth: 10, cellHeight: 20, columns: width), compressed: false))
        writer.writeContentDiff(
            newLines: lines, terminal: terminal, startRow: 1, terminalWidth: width,
            bgCode: "\u{1B}[48;5;235m", reset: "\u{1B}[0m", hairlines: layer)
        layer.place(on: terminal, startRow: 1)
        lastBytes = terminal.allOutput.utf8.count
        screen.feed(model.feed(terminal.allOutput))
    }

    /// Where the frame last drawn asked for lines, as the terminal counts, by
    /// the colour's strip.
    var asked: Set<[Int]> {
        Set(writer.hairlineRows.enumerated().flatMap { row, runs in
            runs.map { [row + 1, $0.column + 1, $0.width * 10] }
        })
    }

    var shown: Set<[Int]> { Set(model.lines.map { [$0.row, $0.column, $0.pixels] }) }
}

@MainActor
@Suite("Hairlines in a band that moves")
struct HairlineBandTests {
    private let words = ["lorem", "ipsum", "dolor", "sit", "amet", "consectetur", "adipiscing", "elit", "sed", "do"]

    /// Row `index` of a list, two lines to an item, a line along the top of
    /// each item but the first.
    private func listRow(_ index: Int, width: Int, tint: Int = 1, full: Bool = true) -> String {
        var text = "\(index * 7919 % 1000)"
        for word in 0..<(full ? 9 : 2) { text += " " + words[(index * (word + 3) + index / 10) % 10] }
        text = String((text + " \(index * 104_729 % 9973)").prefix(width - 2))
        let line = " " + text + String(repeating: " ", count: max(0, width - 1 - text.count))
        guard index.isMultiple(of: 2), index > 0 else { return line }
        let ink = UInt8(100 + index / 2 % tint)
        return HairlineMarker.marking(line, columns: 2..<(width - 2), red: ink, green: ink, blue: ink)
    }

    private func page(offset: Int, width: Int, height: Int, tint: Int = 1, full: Bool = true) -> [String] {
        let header = "Header" + String(repeating: " ", count: width - 6)
        return [header] + (0..<(height - 2)).map { listRow(offset + $0, width: width, tint: tint, full: full) } + [header]
    }

    @Test("A wheel notch moves the rows with their lines, and places only what came into view")
    func notch() {
        KittyGraphics.withHairlineSupport(true) {
            let screen = LinedScreen(level: nil, width: 60, height: 22)
            screen.draw(page(offset: 0, width: 60, height: 22))
            let before = screen.model.placed
            screen.draw(page(offset: 4, width: 60, height: 22))
            #expect(screen.screen.scrolls == 1)
            #expect(screen.shown == screen.asked)
            #expect(screen.model.placed - before == 2, "the two lines of the four rows that came")
            #expect(screen.model.pushedOut == 0, "a line that leaves is deleted, not left to the host")

            let plain = LinedScreen(level: .off, width: 60, height: 22)
            plain.draw(page(offset: 0, width: 60, height: 22))
            plain.draw(page(offset: 4, width: 60, height: 22))
            #expect(screen.lastBytes * 2 < plain.lastBytes, "\(screen.lastBytes) bytes, \(plain.lastBytes) in place")
        }
    }

    /// Two rows to an item, moved by four: each line is where the frame wants
    /// one already, so only the words are saved, and the lines are the cost.
    @Test("Rows of a few words, whose lines cost more to move than the words to write, stay where they are")
    func priced() {
        KittyGraphics.withHairlineSupport(true) {
            let screen = LinedScreen(level: nil, width: 60, height: 10)
            screen.draw(page(offset: 20, width: 60, height: 10, full: false))
            let before = screen.model.placed
            screen.draw(page(offset: 24, width: 60, height: 10, full: false))
            #expect(screen.screen.scrolls == 0)
            #expect(screen.shown == screen.asked)
            #expect(screen.model.placed == before)
        }
    }

    @Test("On a host that leaves lines where they were, no band moves while one is up", arguments: [
        TerminalClient.Program.iTerm2, .warp,
    ])
    func othersStay(program: TerminalClient.Program) {
        KittyGraphics.withHairlineSupport(true) {
            let screen = LinedScreen(program: program, level: nil, width: 60, height: 22)
            screen.draw(page(offset: 0, width: 60, height: 22))
            screen.draw(page(offset: 4, width: 60, height: 22))
            #expect(screen.screen.scrolls == 0)
            #expect(screen.shown == screen.asked)
        }
    }

    /// A replayed breath writes with no layer to tell.
    @Test("With no layer to follow it, no band moves while a line is up")
    func noLayer() {
        KittyGraphics.withHairlineSupport(true) {
            let screen = LinedScreen(level: nil, width: 60, height: 22)
            screen.draw(page(offset: 0, width: 60, height: 22))
            let lines = screen.writer.buildReusingOutputLines(
                buffer: FrameBuffer(lines: page(offset: 4, width: 60, height: 22)), terminalWidth: 60,
                terminalHeight: 22, bgCode: "", reset: "\u{1B}[0m")
            screen.terminal.reset()
            screen.writer.writeContentDiff(
                newLines: lines, terminal: screen.terminal, startRow: 1, terminalWidth: 60, bgCode: "",
                reset: "\u{1B}[0m")
            screen.screen.feed(screen.terminal.allOutput)
            #expect(screen.screen.scrolls == 0)
        }
    }

    @Test(
        "Random scrolls, edits and colours show the cells and lines a whole repaint shows",
        arguments: [ScrollOutput.exact, .residue, .margins])
    func random(level: ScrollOutput) {
        KittyGraphics.withHairlineSupport(true) {
            var seed: UInt64 = 0x5EED &+ UInt64(level.rawValue)
            func next(_ bound: Int) -> Int {
                seed = seed &* 0x5851_F42D_4C95_7F2D &+ 0x14_0576
                return Int((seed >> 33) % UInt64(bound))
            }
            var scrolls = 0
            for _ in 0..<6 {
                let width = 40 + next(40)
                let height = 12 + next(20)
                let screen = LinedScreen(level: level, width: width, height: height)
                var offset = 40
                var tint = 1
                for step in 0..<40 {
                    switch next(6) {
                    case 0, 1: offset += 1 + next(4)
                    case 2: offset = max(0, offset - 1 - next(4))
                    case 3: offset += height - 3
                    // More colours than there are strips, at times.
                    case 4: tint = [1, 2, 5, 20][next(4)]
                    default: screen.layer.invalidate()
                    }
                    let rows = page(offset: offset, width: width, height: height, tint: tint)
                    screen.draw(rows)
                    let fresh = LinedScreen(level: .off, width: width, height: height)
                    fresh.draw(rows)
                    #expect(screen.screen.firstDifference(from: fresh.screen) == nil, "step \(step)")
                    if tint <= HairlineLayer.maximumStrips {
                        #expect(screen.shown == screen.asked, "step \(step)")
                    } else {
                        #expect(screen.shown.isSubset(of: screen.asked), "step \(step)")
                    }
                    #expect(screen.model.lines.count == screen.model.placements.count, "no line is placed twice")
                    #expect(screen.model.pushedOut == 0 && screen.model.orphans == 0)
                }
                scrolls += screen.screen.scrolls
            }
            #expect(scrolls > 20, "the bands this is about did move")
        }
    }
}
