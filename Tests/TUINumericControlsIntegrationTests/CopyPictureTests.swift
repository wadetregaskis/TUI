//  🖥️ TUI — A Terminal UI framework for Swift
//  CopyPictureTests.swift
//
//  `\.copyToClipboard` called with a picture: where it goes, what stands in for
//  it, whether the action says it can be copied, and what a `TestApp` keeps.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIBitmaps
@testable import TUIFoundation
@testable import TUIImage
@testable import TUITerminalHost
import TUITesting

/// A picture two cells of colour wide.
private let picture = RGBAImage(
    width: 2, height: 1, pixels: [RGBA(r: 255, g: 0, b: 0), RGBA(r: 0, g: 0, b: 255)])

@MainActor
@Suite("Copying a picture from an app's own command")
struct CopyPictureTests {
    private func action(_ writer: ClipboardWriter) -> CopyToClipboardAction {
        CopyToClipboardAction(clipboard: ClipboardAccess(writer: writer))
    }

    private func png(in text: String = "") -> String? {
        ClipboardSequence.write(
            text, representations: [ClipboardRepresentation(type: "image/png", data: picture.pngData())])
    }

    @Test("A terminal that takes types is sent the PNG, and the text with it")
    func sentToTheTerminal() {
        let writer = ClipboardWriter.stated(terminal: .honoured, isLocal: true, mime: true)
        let copy = action(writer)
        #expect(copy.copiesPictures)
        copy(picture)
        #expect(writer.takePendingSequences() == png())
        #expect(writer.statusNote(atNanos: 0)?.text == ClipboardWriteResult.copied.statusLine)
        copy(picture, text: "42%")
        #expect(writer.takePendingSequences() == png(in: "42%"))
    }

    @Test("Where only text can be copied, the text stands in; with none, the status bar says nothing was copied")
    func textStandsIn() {
        let log = SystemClipboardLog()
        let writer = ClipboardWriter.stated(terminal: .unsupported, isLocal: true, log: log)
        let copy = action(writer)
        #expect(!copy.copiesPictures)
        copy(picture, text: "42%")
        #expect(log.writes == ["42%"])
        copy(picture)
        #expect(log.writes == ["42%"], "nothing, rather than an empty copy")
        #expect(writer.statusNote(atNanos: 0)?.text == ClipboardWriteResult.unavailable.statusLine)

        let remote = ClipboardWriter.stated(terminal: .honoured, isLocal: false)
        action(remote)(picture, text: "42%")
        #expect(remote.takePendingSequences() == ClipboardSequence.write("42%"))
    }

    @Test("A picture with no pixels copies its text, or nothing")
    func emptyPicture() {
        let writer = ClipboardWriter.stated(terminal: .honoured, isLocal: false, mime: true)
        let copy = action(writer)
        copy(RGBAImage(width: 0, height: 0, pixels: []))
        #expect(writer.takePendingSequences().isEmpty)
        copy(RGBAImage(width: 0, height: 0, pixels: []), text: "42%")
        #expect(writer.takePendingSequences() == ClipboardSequence.write("42%", representations: []))
    }

    @Test("It says pictures can be copied only where one is known to arrive")
    func whereItSaysSo() {
        struct Route {
            var terminal: TerminalClient.ClipboardWriteSupport
            var passthrough: TerminalClient.ClipboardPassthrough = .none
            var isLocal = false
            var mime = true
            var expected = false
        }
        for route in [
            Route(terminal: .honoured, expected: true),
            Route(terminal: .honoured, isLocal: true, expected: true),
            Route(terminal: .honoured, mime: false),
            // This machine's helper takes text alone.
            Route(terminal: .unsupported, isLocal: true),
            Route(terminal: .unconfirmed, isLocal: true),
            // tmux with `set-clipboard on`, then its passthrough, then GNU screen's.
            Route(terminal: .unconfirmed),
            Route(terminal: .unconfirmed, passthrough: .tmux),
            Route(terminal: .honoured, passthrough: .screen),
            Route(terminal: .unsupported),
        ] {
            let writer = ClipboardWriter.stated(
                terminal: route.terminal, passthrough: route.passthrough, isLocal: route.isLocal, mime: route.mime)
            #expect(action(writer).copiesPictures == route.expected, "\(route)")
        }
        #expect(!CopyToClipboardAction(clipboard: .unavailable).copiesPictures)
    }

    @Test("Where the terminal takes no types, saying so asks a keeper nothing")
    func asksNoKeeper() {
        var asked = 0
        let writer = ClipboardWriter(
            terminal: {
                asked += 1
                return TerminalClient.ClipboardDelivery(.honoured)
            }, isLocal: { false }, mimeSupport: { false },
            system: StatedClipboard(isAvailable: true, helperWorks: true, log: SystemClipboardLog()), requestFrame: {})
        #expect(!writer.copiesPictures)
        #expect(asked == 0)
    }

    // MARK: In a test

    private struct Page: View {
        @Environment(\.copyToClipboard) private var copyToClipboard

        var body: some View {
            VStack {
                Button("Picture") { copyToClipboard(picture) }.disabled(!copyToClipboard.copiesPictures)
                Button("Both") { copyToClipboard(picture, text: "42%") }
                Button("Text") { copyToClipboard("plain") }
            }
        }
    }

    @Test("A TestApp keeps the picture beside the text, until text is copied")
    func inATestApp() throws {
        let app = TestApp(width: 30, height: 8) { Page() }
        #expect(app.copiedPicture == nil)
        try app.click("Picture")
        let copied = try #require(app.copiedPicture)
        #expect(try PlatformImageLoader().loadImage(from: copied).pixels == picture.pixels)
        #expect(app.clipboard == nil)
        try app.click("Both")
        #expect(app.copiedPicture == copied)
        #expect(app.clipboard == "42%")
        try app.click("Text")
        #expect(app.copiedPicture == nil)
        #expect(app.clipboard == "plain")
    }

    @Test("A TestApp keeps what an image's own Copy Image copies")
    func copyImageInATestApp() throws {
        let app = TestApp(width: 40, height: 10) {
            VStack(spacing: 0) {
                Image(pixels: picture).resizable().terminalGraphics(false).frame(width: 8, height: 4)
                Text("below")
            }
        }
        let below = try #require(app.screen.location(of: "below"))
        app.click(at: CellPoint(x: below.x + 2, y: below.y - 2), button: .right)
        app.press(.down)
        app.press(.enter)
        let copied = try #require(app.copiedPicture, "\(app.screen)")
        #expect(try PlatformImageLoader().loadImage(from: copied).pixels == picture.pixels)
    }
}
