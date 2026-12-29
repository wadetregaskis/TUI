//  🖥️ TUI — A Terminal UI framework for Swift
//  PictureBesideLastColumnFrameTests.swift
//
//  A picture whose last cell is in the column before the terminal's last, with a blank
//  cell after it: a chart in a header padded by one cell. When that cell changes, its row
//  is written whole, behind the row's erase, and never as a span.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Observable
private final class Feed {
    var level = 0.3
}

/// A chart of 30 cells, four rows of it, ending `padding` cells short of the terminal's right
/// edge, as in a view padded by that much: a bar at its left, and its newest reading in a
/// sliver of its last cell, all four rows of it, with clear cells between.
private struct ChartApp: App {
    let feed: Feed
    let padding: Int
    init() { (feed, padding) = (Feed(), 1) }
    init(_ feed: Feed, padding: Int) { (self.feed, self.padding) = (feed, padding) }

    var body: some Scene {
        WindowGroup {
            HStack(spacing: 0) {
                Text("x").frame(maxWidth: .infinity, alignment: .leading)
                Canvas { context, size in
                    context.fill(Path(CGRect(x: 0, y: 1, width: 1, height: size.height - 1)), with: .color(.rgb(250, 40, 80)))
                    let live = CGRect(x: size.width - 0.125, y: 0, width: 0.125, height: size.height)
                    context.fill(Path(live), with: .color(.rgb(90, 90, 90)))
                    let top = CGRect(x: size.width - 0.125, y: size.height * (1 - feed.level), width: 0.125, height: 0.25)
                    context.fill(Path(top), with: .color(.rgb(40, 120, 250)))
                }
                .frame(width: 30, height: 4)
            }
            .padding(.trailing, padding)
        }
    }
}

@MainActor
@Suite("A picture's cell beside the last column")
struct PictureBesideLastColumnFrameTests {
    private let placeholder: Unicode.Scalar = "\u{10EEEE}"

    /// What each of three frames writes to Ghostty: the first, and two that change the
    /// chart's last cell.
    private func frames(padding: Int) -> [String] {
        let feed = Feed()
        let (terminal, output) = ScriptedTerminalOutput.terminal()
        let loop = RenderLoopHarness().loop(ChartApp(feed, padding: padding), on: terminal, program: .ghostty)
        return KittyGraphics.withSupport(true, compression: false) {
            KittyGraphics.withEditsPictures(false) {
                [0.3, 0.6, 0.9].map { level in
                    feed.level = level
                    output.clear()
                    _ = loop.render()
                    return output.bytes
                }
            }
        }
    }

    /// The frame's writes that hold a picture's cell, each from the move that begins it.
    private func pictureWrites(_ frame: String) -> [String] {
        frame.components(separatedBy: "\u{1B}[").reduce(into: [String]()) { writes, piece in
            // A move to a row and column begins a write; anything else carries the last on.
            let isMove = piece.firstIndex(of: "H").map { piece[..<$0].allSatisfy { $0.isNumber || $0 == ";" } } ?? false
            if isMove || writes.isEmpty { writes.append("") }
            writes[writes.count - 1] += "\u{1B}[" + piece
        }
        .filter { $0.unicodeScalars.contains(placeholder) }
    }

    /// How far the last picture cell of `frame`'s first row with one is from the row's end:
    /// 0 in the last column. `frame` is one written in whole rows, whose blank ends may be left
    /// to the erase.
    private func cellsAfterLastPictureCell(_ frame: String) throws -> Int? {
        let width = ScriptedTerminalOutput.terminal().0.getSize().width
        let escapes = try Regex("\u{1B}_[^\u{1B}]*\u{1B}\\\\|\u{1B}\\[[0-9;?]*[A-Za-z]")
        for row in frame.components(separatedBy: "\u{1B}[2K").dropFirst() {
            let cells = Array(row.replacing(escapes, with: ""))
            if let last = cells.lastIndex(where: { $0.unicodeScalars.first == placeholder }) {
                return width - 1 - last
            }
        }
        return nil
    }

    @Test("Its row is written whole, behind the row's erase")
    func rowIsWrittenWhole() throws {
        let frames = frames(padding: 1)
        #expect(try cellsAfterLastPictureCell(frames[0]) == 1, "the chart isn't in the column before the last")
        for (index, frame) in frames.enumerated().dropFirst() {
            let writes = pictureWrites(frame)
            #expect(!writes.isEmpty, "frame \(index) writes no picture cell: the test changes none")
            for write in writes {
                #expect(write.contains("\u{1B}[2K"), "frame \(index) writes a picture cell in a span: \(write.debugDescription)")
            }
        }
    }

    @Test("Two cells from the edge, its cells are still written alone")
    func furtherInIsWrittenInSpans() throws {
        let frames = frames(padding: 2)
        #expect(try cellsAfterLastPictureCell(frames[0]) == 2, "the chart isn't two columns from the last")
        for (index, frame) in frames.enumerated().dropFirst() {
            let writes = pictureWrites(frame)
            #expect(!writes.isEmpty, "frame \(index) writes no picture cell: the test changes none")
            #expect(!writes.contains { $0.contains("\u{1B}[2K") }, "frame \(index) writes a whole row")
        }
    }
}
