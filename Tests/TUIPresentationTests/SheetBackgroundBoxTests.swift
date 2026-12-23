//  🖥️ TUI — A Terminal UI framework for Swift
//  SheetBackgroundBoxTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUIPresentation
@testable import TUITestSupport

/// A sheet with a `presentationBackground` is the size of its box, as the
/// same sheet without one is: its detent's height, or the size the user gave
/// it.
///
/// The background was put behind the content alone, before the box was sized,
/// and the box was then skipped: the sheet was as tall as its two lines at
/// every detent, and dragging its grabber changed the detent and drew nothing
/// taller.
@MainActor
@Suite("A sheet's background and its box", .rendersEnglishUI)
struct SheetBackgroundBoxTests {
    private static let width = 40
    private static let height = 20

    /// A page under a sheet of two lines, with or without a background.
    private struct Page: View {
        var filled = true
        var detent: PresentationDetent?
        var userHeight: Int?

        var body: some View {
            Text("PAGE").sheet(isPresented: .constant(true)) { sheet }
        }

        @ViewBuilder private var sheet: some View {
            if filled {
                sized.presentationBackground(Color.blue)
            } else {
                sized
            }
        }

        @ViewBuilder private var sized: some View {
            let lines = VStack(spacing: 0) {
                Text("One")
                Text("Two")
            }
            if let detent {
                lines.presentationDetents([.medium, .large], selection: .constant(detent))
            } else if let userHeight {
                lines.presentationPersistedSize(width: nil, height: userHeight)
            } else {
                lines
            }
        }
    }

    /// The sheet's layer after two frames of `page`.
    private func sheet(_ page: Page) throws -> FrameBuffer {
        let harness = InputChainHarness(width: Self.width, height: Self.height) { environment in
            environment.terminalWidth = Self.width
            environment.overlayContentHeight = Self.height
        }
        harness.frame(page)
        return try #require(harness.frame(page).overlays.first { $0.level == .modal }).content
    }

    /// Expects `page`'s sheet, filled, to be the box the unfilled one is, and
    /// filled in every row of it.
    private func expectsTheBox(_ page: Page, atLeast rows: Int) throws {
        var plain = page
        plain.filled = false
        let box = try sheet(plain)
        let filled = try sheet(page)
        #expect(box.height >= rows, "the sheet without a background is \(box.height) rows")
        #expect(filled.height == box.height, "with a background the sheet is \(filled.height) rows, not \(box.height)")
        #expect(filled.width == box.width)
        #expect(filled.lines.map(\.stripped) == box.lines.map(\.stripped), "the fill changes no text")
        // But for the grabber's rule, which is over the box and not of it.
        let unfilled = zip(filled.lines, box.lines).filter { $0 == $1 }.count
        #expect(unfilled <= (page.detent == nil ? 0 : 1), "\(unfilled) of the box's rows are not filled")
    }

    @Test("A filled sheet is its detent's height", arguments: [PresentationDetent.medium, .large])
    func detentHeight(_ detent: PresentationDetent) throws {
        try expectsTheBox(Page(detent: detent), atLeast: 8)
    }

    @Test("A filled sheet grows from one detent to the next")
    func growsWithItsDetent() throws {
        let medium = try sheet(Page(detent: .medium))
        let large = try sheet(Page(detent: .large))
        #expect(large.height > medium.height, "medium \(medium.height) rows, large \(large.height)")
    }

    @Test("A filled sheet with no detents is the height the user gave it")
    func userHeight() throws {
        try expectsTheBox(Page(userHeight: 9), atLeast: 9)
    }

    @Test("A filled sheet with neither is as tall as its content")
    func contentHeight() throws {
        #expect(try sheet(Page()).height == 2)
    }

    @Test("A filled dialog is not padded past its border")
    func dialogKeepsItsBorder() throws {
        let harness = InputChainHarness(width: Self.width, height: Self.height) { environment in
            environment.terminalWidth = Self.width
            environment.overlayContentHeight = Self.height
        }
        func dialog(filled: Bool) -> some View {
            Text("PAGE").sheet(isPresented: .constant(true)) {
                if filled {
                    Dialog(title: "Edit") { Text("body") }.presentationBackground(Color.blue)
                } else {
                    Dialog(title: "Edit") { Text("body") }
                }
            }
        }
        let plain = try #require(harness.frame(dialog(filled: false)).overlays.first { $0.level == .modal }).content
        let filled = try #require(harness.frame(dialog(filled: true)).overlays.first { $0.level == .modal }).content
        #expect(filled.lines.map(\.stripped) == plain.lines.map(\.stripped))
    }
}
