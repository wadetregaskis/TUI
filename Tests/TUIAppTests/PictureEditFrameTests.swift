//  🖥️ TUI — A Terminal UI framework for Swift
//  PictureEditFrameTests.swift
//
//  A frame that changes part of a picture the terminal holds: the pixels that changed, in
//  the frame's synchronized update with the cells, and the picture's own cells not written.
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
private final class Game {
    var ball = 1
    var score = 0
}

private struct GameApp: App {
    let game: Game
    init() { game = Game() }
    init(_ game: Game) { self.game = game }

    var body: some Scene {
        WindowGroup {
            VStack(alignment: .leading, spacing: 0) {
                Text("score \(game.score)")
                Canvas { context, size in
                    context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.rgb(10, 20, 30)))
                    context.fill(Path(CGRect(x: game.ball, y: 1, width: 1, height: 1)), with: .color(.rgb(250, 240, 20)))
                }
                .frame(width: 20, height: 8)
            }
        }
    }
}

@MainActor
@Suite("A frame that edits a picture")
struct PictureEditFrameTests {
    private static let begin = "\u{1B}[?2026h"
    private static let end = "\u{1B}[?2026l"
    /// A scalar, not a string: a cell's marks make one character of it with them.
    private let placeholder: Unicode.Scalar = "\u{10EEEE}"

    /// What each of three frames writes: the first, one that moves the ball and changes the
    /// score, and one that moves the ball alone.
    private func frames(editing: Bool) -> [String] {
        let game = Game()
        let (terminal, output) = ScriptedTerminalOutput.terminal()
        let loop = RenderLoopHarness().loop(GameApp(game), on: terminal)
        return KittyGraphics.withSupport(true, compression: false) {
            KittyGraphics.withEditsPictures(editing) {
                [{}, { (game.ball, game.score) = (4, 1) }, { game.ball = 7 }].map { change in
                    change()
                    output.clear()
                    _ = loop.render()
                    return output.bytes
                }
            }
        }
    }

    @Test("The edit is held with the cells, and the picture's cells aren't written")
    func editIsHeld() throws {
        let frames = frames(editing: true)
        #expect(frames[0].contains("a=t,") && frames[0].unicodeScalars.contains(placeholder), "the first sends the picture")

        for (index, frame) in frames.enumerated().dropFirst() {
            #expect(!frame.contains("a=t,") && !frame.contains("a=d,"), "frame \(index)")
            #expect(!frame.unicodeScalars.contains(placeholder), "frame \(index) writes the picture's cells")
            let edit = try #require(frame.range(of: "a=f,r=1,"), "frame \(index)")
            let begin = try #require(frame.range(of: Self.begin), "frame \(index) isn't held")
            let end = try #require(frame.range(of: Self.end), "frame \(index)'s hold isn't ended")
            #expect(begin.upperBound < edit.lowerBound && edit.upperBound < end.lowerBound, "frame \(index)")
        }
        // The score's one cell, in the same hold as the edit.
        #expect(frames[1].hasSuffix("m1" + Self.end))
        // The last writes no row at all: the hold and the edit are the whole of it.
        #expect(frames[2].hasPrefix(Self.begin + "\u{1B}_Ga=f,r=1,") && frames[2].hasSuffix("\u{1B}\\" + Self.end))
    }

    @Test("Where the terminal isn't known to edit pictures, the changed tile and its cells are sent")
    func newImageElsewhere() {
        for frame in frames(editing: false).dropFirst() {
            #expect(frame.contains("a=t,") && frame.unicodeScalars.contains(placeholder) && frame.contains("a=d,"))
            #expect(!frame.contains("a=f"))
        }
    }
}
