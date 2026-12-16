//  🖥️ TUI — A Terminal UI framework for Swift
//  KeptRowPresenceMemoTests.swift
//
//  A row the render cache keeps while it is not drawn has left the frame: its
//  picture is deleted from the terminal and its disappear action runs. When
//  it is drawn again it is drawn, not served from the memo, so its picture is
//  sent again rather than its cells naming the deleted one, and its appear
//  action is the one its body has now. Two containers keep such rows: a
//  windowed flow keeps what is cached of the items scrolled off screen
//  (`FlowLayoutWindowing.swift`), and a lazy stack's walk window the rows
//  around where a walk for the focus ring stopped, off screen until Tab lands
//  there (`StackWalkWindow.swift`).
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUIApp
@testable import TUIBitmaps
@testable import TUICore
@testable import TUIFoundation
import TUITesting
@testable import TUITestSupport

/// What a row draws as a picture.
enum KeptRowPicture: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case image, gradient
    var testDescription: String { rawValue }
}

/// A picture a line high.
private struct PictureRow: View, Equatable {
    let index: Int
    let kind: KeptRowPicture

    @ViewBuilder var body: some View {
        switch kind {
        case .image:
            Image(.url("tui-test://kept-\(index)"), decoded: _DecodedImage(Self.pixels(index)))
                .frame(width: 8, height: 1)
        case .gradient:
            LinearGradient(
                colors: [.rgb(255, 0, UInt8(index % 256)), .rgb(0, 0, 255)], startPoint: .leading, endPoint: .trailing
            )
            .frame(width: 8, height: 1)
        }
    }

    private static func pixels(_ index: Int) -> RGBAImage {
        var pixels: [RGBA] = []
        for row in 0..<16 {
            for column in 0..<16 {
                pixels.append(RGBA(r: UInt8(column * 16), g: UInt8(row * 16), b: UInt8(index % 256)))
            }
        }
        return RGBAImage(width: 16, height: 16, pixels: pixels)
    }
}

/// What the rows' appear actions say, and the label they are drawn with.
@Observable
@MainActor
private final class Labels {
    var label = "first"
    @ObservationIgnored var appeared: [String] = []
}

/// A line of text memoized by its index alone, whose appear action notes the
/// label its body was drawn with.
private struct LabelRow: View {
    let index: Int
    let label: String
    let labels: Labels

    var body: some View {
        Text(verbatim: "t\(index)").onAppear { [labels, label] in labels.appeared.append(label) }
    }
}

extension LabelRow: @MainActor Equatable {
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.index == rhs.index }
}

/// A button at each end of `count` rows of a lazy stack in a scroll view ten
/// lines tall, `row` at every other.
private struct WalkPage<Row: View>: View {
    let count: Int
    let row: (Int) -> Row

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { } label: { Text(verbatim: "top") }.focusID("top")
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<count, id: \.self) { index in
                        Group {
                            if index == 0 || index == count - 1 {
                                Button { } label: { Text(verbatim: "b\(index)") }.focusID("b\(index)")
                            } else {
                                row(index)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(height: 10)
        }
    }
}

@MainActor
@Suite("A row kept while not drawn is drawn again when it comes back")
struct KeptRowPresenceMemoTests {
    private static let count = 201

    @Test("A windowed flow's item scrolled away and back has its picture sent again", arguments: KeptRowPicture.allCases)
    func flowItemPictureIsSentAgain(kind: KeptRowPicture) {
        KittyGraphics.withSupport(true) {
            let app = TestApp(width: 40, height: 12) {
                ScrollView {
                    FlowLayout(spacing: 1) {
                        ForEach(0..<300, id: \.self) { PictureRow(index: $0, kind: kind) }
                    }
                }
            }
            app.headless.recordsGraphics = true
            app.advance(by: .milliseconds(100))
            #expect(app.headless.graphicsWritten.contains("a=t") || app.headless.graphicsWritten.contains("a=T"))
            // Away: the flow keeps what is cached of the items it no longer
            // draws, and their pictures go.
            app.scroll(.down, by: 10, at: CellPoint(x: 4, y: 4))
            app.advance(by: .milliseconds(100))
            #expect(app.headless.graphicsWritten.contains("a=d"), "the items scrolled away gave their pictures back")

            app.headless.clearGraphicsWritten()
            app.scroll(.up, by: 10, at: CellPoint(x: 4, y: 4))
            app.advance(by: .milliseconds(100))
            let sent = app.headless.graphicsWritten
            #expect(sent.contains("a=t") || sent.contains("a=T"), "the items back on screen name pictures that were deleted")
        }
    }

    @Test("A walk window's row comes back running the appear action its body has now")
    func appearActionIsTheCurrentOne() {
        let labels = Labels()
        let app = TestApp(width: 40, height: 14) {
            let label = labels.label
            WalkPage(count: Self.count) { LabelRow(index: $0, label: label, labels: labels).equatable() }
        }
        app.advance(by: .milliseconds(30))
        _ = app.press(.tab)
        app.advance(by: .milliseconds(100))
        #expect(app.focusedID == "b0", "\(app.focusedID ?? "nil")")
        labels.label = "second"
        app.advance(by: .milliseconds(30))
        let before = labels.appeared.count
        _ = app.press(.tab)
        app.advance(by: .milliseconds(30))
        #expect(app.focusedID == "b\(Self.count - 1)", "\(app.focusedID ?? "nil")")
        let landed = labels.appeared[before...]
        #expect(!landed.isEmpty && landed.allSatisfy { $0 == "second" }, "\(Array(landed))")
    }
}
