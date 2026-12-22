//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollRequestOverFocusTests.swift
//
//  A "Back to top" button at the foot of a page, pressed with Return. The
//  button holds the focus and has just taken a key, which is all the reveal of
//  the focused control waits for; a bound position's edge or offset, and an
//  edge written into a bound anchor, resolve no seek, and only a seek held the
//  reveal off. So the frame that went to the top came straight back down to
//  the button, and the key seemed to do nothing. A click worked.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("A scroll the app asks for wins over the reveal of the focused control")
struct ScrollRequestOverFocusTests {
    private static let viewport = 6
    private static let lineCount = 40

    /// What the button at the foot of the page does with the page's position.
    private enum Request {
        case edge, offset, anchor
    }

    /// A page with its button, the state the button writes, and its frames.
    @MainActor
    private final class Page {
        let tui = TUIContext()
        let focusManager = FocusManager()
        var position = ScrollPosition()
        var anchor: ScrollAnchor<Int>?
        let request: Request
        let lazy: Bool

        init(_ request: Request, lazy: Bool = false) {
            self.request = request
            self.lazy = lazy
        }

        private func press() {
            switch request {
            case .edge: position.scrollTo(edge: .top)
            case .offset: position.scrollTo(y: 0)
            case .anchor: anchor = .top
            }
        }

        @ViewBuilder private var lines: some View {
            ForEach(0..<ScrollRequestOverFocusTests.lineCount, id: \.self) { Text("line \($0)") }
            Button("Back to top") { [self] in press() }.focusID("back-to-top")
        }

        private var positionBinding: Binding<ScrollPosition> {
            Binding(get: { self.position }, set: { self.position = $0 })
        }

        /// The page: its position bound, or for ``Request/anchor`` its anchor.
        @ViewBuilder private var view: some View {
            if lazy {
                ScrollView { LazyVStack(alignment: .leading, spacing: 0) { lines } }
                    .scrollPosition(positionBinding)
            } else if request == .anchor {
                ScrollView { VStack(alignment: .leading, spacing: 0) { lines } }
                    .anchorPosition(Binding(get: { self.anchor }, set: { self.anchor = $0 }))
            } else {
                ScrollView { VStack(alignment: .leading, spacing: 0) { lines } }
                    .scrollPosition(positionBinding)
            }
        }

        /// Sends the page to its foot, where the button is, by the means the
        /// button itself uses.
        func goToTheFoot() {
            if request == .anchor { anchor = .bottom } else { position.scrollTo(edge: .bottom) }
        }

        /// Draws a frame, fenced as the loop fences one, and answers its lines.
        @discardableResult
        func frame() -> [String] {
            var environment = EnvironmentValues()
            environment.focusManager = focusManager
            environment.applyRuntimeServices(from: tui)
            let context = RenderContext(
                availableWidth: 30, availableHeight: ScrollRequestOverFocusTests.viewport,
                environment: environment, tuiContext: tui)
            tui.preferences.beginRenderPass()
            tui.stateStorage.beginRenderPass()
            tui.renderCache.beginRenderPass()
            focusManager.beginRenderPass()
            let buffer = renderToBuffer(view, context: context)
            focusManager.endRenderPass()
            tui.stateStorage.endRenderPass()
            tui.renderCache.removeInactive()
            return buffer.lines.map { $0.stripped.trimmingCharacters(in: .whitespaces) }
        }
    }

    /// Whether the first line drawn is the page's first: "line 0", with
    /// whatever the scroll indicator draws beside it.
    private func isAtTheTop(_ lines: [String]) -> Bool {
        lines.first?.split(separator: " ").prefix(2).joined(separator: " ") == "line 0"
    }

    /// Goes to the foot of the page, focuses the button there, presses Return
    /// and draws one frame: the page must then be at its top.
    private func expectReturnGoesToTheTop(_ page: Page, _ label: String) {
        page.frame()
        page.goToTheFoot()
        page.frame()
        page.frame()
        page.focusManager.focus(id: "back-to-top")
        var lines: [String] = []
        for _ in 0..<3 { lines = page.frame() }
        #expect(page.focusManager.currentFocusedID == "back-to-top", "\(label): the button did not take the focus")
        #expect(lines.contains { $0.contains("Back to top") }, "\(label): the button is not on screen: \(lines)")
        #expect(!lines.contains("line 0"), "\(label): the page is not at its foot: \(lines)")

        #expect(page.focusManager.dispatchKeyEvent(KeyEvent(key: .enter)), "\(label): Return was not taken")
        lines = page.frame()
        #expect(isAtTheTop(lines), "\(label): the page came back down to the button: \(lines)")
        // And stays there: the reveal put off must not run a frame later.
        lines = page.frame()
        #expect(isAtTheTop(lines), "\(label): the page left the top a frame later: \(lines)")
    }

    @Test("Return on a button that scrolls to the top edge goes to the top")
    func edgeRequest() {
        expectReturnGoesToTheTop(Page(.edge), "scrollTo(edge: .top)")
    }

    @Test("Return on a button that scrolls to an offset goes to it")
    func offsetRequest() {
        expectReturnGoesToTheTop(Page(.offset), "scrollTo(y: 0)")
    }

    @Test("Return on a button that writes the top edge into a bound anchor goes to the top")
    func writtenAnchor() {
        expectReturnGoesToTheTop(Page(.anchor), "anchor = .top")
    }

    @Test("Return on a button in a lazy stack that scrolls to the top edge goes to the top")
    func edgeRequestInALazyStack() {
        expectReturnGoesToTheTop(Page(.edge, lazy: true), "scrollTo(edge: .top), lazy")
    }
}
