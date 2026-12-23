//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollPositionTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

/// `.scrollPosition` in both directions: writing it moves the scroll view,
/// and the scroll view writes back the row it is actually showing.
///
/// The read direction is the half that needed new machinery. A seek matches on
/// a stringified key, which is a one-way trip — fine for finding a row, useless
/// for handing one back to a `Binding<ID?>`. So the id VALUE now travels
/// alongside the key, and these tests are mostly about that trip.
@MainActor
@Suite("ScrollPosition")
struct ScrollPositionTests {
    private static let viewport = 6
    private static let rowCount = 40

    /// Renders one frame of a windowed list, driving the render-pass hooks the
    /// way the real loop does — the write-back is a render-time side effect, so
    /// a single `renderToBuffer` would not exercise it honestly.
    @discardableResult
    private func renderFrame<V: View>(
        _ view: V, tuiContext: TUIContext, focusManager: FocusManager
    ) -> [String] {
        var environment = EnvironmentValues()
        environment.focusManager = focusManager
        environment.applyRuntimeServices(from: tuiContext)
        let context = RenderContext(
            availableWidth: 30, availableHeight: Self.viewport,
            environment: environment, tuiContext: tuiContext)

        tuiContext.preferences.beginRenderPass()
        tuiContext.stateStorage.beginRenderPass()
        tuiContext.renderCache.beginRenderPass()
        focusManager.beginRenderPass()
        let buffer = renderToBuffer(view, context: context)
        focusManager.endRenderPass()
        tuiContext.stateStorage.endRenderPass()
        tuiContext.renderCache.removeInactive()
        return buffer.lines.map { $0.stripped.trimmingCharacters(in: .whitespaces) }
    }

    private func list(position: Binding<ScrollPosition>) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(0..<Self.rowCount, id: \.self) { Text("row \($0)") }
            }
        }
        .scrollPosition(position)
    }

    // MARK: - Writing

    @Test("Scrolling to a row brings it into view")
    func scrollToIDMoves() {
        let tuiContext = TUIContext()
        let focusManager = FocusManager()
        var position = ScrollPosition()
        let binding = Binding(get: { position }, set: { position = $0 })

        let first = renderFrame(list(position: binding), tuiContext: tuiContext, focusManager: focusManager)
        #expect(first.contains { $0.contains("row 0") })

        position.scrollTo(id: 30, anchor: .top)
        let after = renderFrame(list(position: binding), tuiContext: tuiContext, focusManager: focusManager)
        #expect(after.contains { $0.contains("row 30") })
        #expect(!after.contains { $0.contains("row 0") })
    }

    @Test("After a request and a scroll within its row, the view's id is still that row", arguments: [false, true])
    func viewIDAfterARequest(asked: Bool) throws {
        let tuiContext = TUIContext()
        let focusManager = FocusManager()
        var position = asked ? ScrollPosition(id: 30, anchor: .top) : ScrollPosition(idType: Int.self)
        let binding = Binding(get: { position }, set: { position = $0 })
        let view = ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(0..<Self.rowCount, id: \.self) { Text("row \($0)").frame(height: 3) }
            }
            .scrollTargetLayout()
        }
        .scrollPosition(binding, anchor: .top)
        renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        if !asked { position.scrollTo(id: 30, anchor: .top) }
        renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        #expect(position.viewID(type: Int.self) == 30)
        let handler = try #require(
            focusManager.activeSection?.focusables.compactMap { $0 as? ScrollViewHandler }.first)
        _ = handler.userScrollFine(by: 1)
        renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        #expect(position.isPositionedByUser, "precondition: the request was dropped")
        #expect(position.viewID(type: Int.self) == 30)
    }

    @Test("Up, Page Up or the wheel in the same frame as End counts", arguments: [Key.up, .pageUp, .home])
    func keyAfterEnd(_ key: Key) throws {
        let tuiContext = TUIContext()
        let focusManager = FocusManager()
        let view = ScrollView {
            VStack(spacing: 0) { ForEach(0..<Self.rowCount, id: \.self) { Text("row \($0)") } }
        }
        renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        let handler = try #require(
            focusManager.activeSection?.focusables.compactMap { $0 as? ScrollViewHandler }.first)
        _ = handler.handleKeyEvent(KeyEvent(key: .end))
        let end = handler.scrollOffset
        _ = handler.handleKeyEvent(KeyEvent(key: key))
        let asked = handler.scrollOffset
        #expect(asked < end, "precondition: the key moved it")
        renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        #expect(handler.scrollOffset == asked)
    }

    @Test("Scrolling to an edge goes all the way")
    func scrollToEdge() {
        let tuiContext = TUIContext()
        let focusManager = FocusManager()
        var position = ScrollPosition()
        let binding = Binding(get: { position }, set: { position = $0 })

        renderFrame(list(position: binding), tuiContext: tuiContext, focusManager: focusManager)
        position.scrollTo(edge: .bottom)
        let bottom = renderFrame(list(position: binding), tuiContext: tuiContext, focusManager: focusManager)
        #expect(bottom.contains { $0.contains("row \(Self.rowCount - 1)") })

        position.scrollTo(edge: .top)
        let top = renderFrame(list(position: binding), tuiContext: tuiContext, focusManager: focusManager)
        #expect(top.contains { $0.contains("row 0") })
    }

    @Test("A request is acted on once, not re-applied every frame")
    func requestIsNotSticky() {
        // The property that makes a bound position usable at all: after a
        // scrollTo lands, the user has to be able to scroll away and STAY away.
        // A naive implementation re-applies the still-present target forever.
        let tuiContext = TUIContext()
        let focusManager = FocusManager()
        var position = ScrollPosition()
        let binding = Binding(get: { position }, set: { position = $0 })

        renderFrame(list(position: binding), tuiContext: tuiContext, focusManager: focusManager)
        position.scrollTo(id: 20, anchor: .top)
        renderFrame(list(position: binding), tuiContext: tuiContext, focusManager: focusManager)

        // Move away again, then render twice with that target still sitting in
        // the binding: the earlier row request must not reassert itself.
        position.scrollTo(edge: .top)
        let afterManual = renderFrame(list(position: binding), tuiContext: tuiContext, focusManager: focusManager)
        #expect(afterManual.contains { $0.contains("row 0") })
        let settled = renderFrame(list(position: binding), tuiContext: tuiContext, focusManager: focusManager)
        #expect(settled.contains { $0.contains("row 0") })
    }

    @Test("A standing target does not undo the user's scroll")
    func standingTargetDoesNotFight() {
        // The binding's environment box is rebuilt with every body
        // evaluation, so the freshness memory must live on the persistent
        // handler. Kept on the box, every frame saw a "new" request and
        // re-pinned the offset: the user could scroll away from a standing
        // scrollTo(edge: .bottom) and be dragged straight back.
        let tuiContext = TUIContext()
        let focusManager = FocusManager()
        var position = ScrollPosition()
        let binding = Binding(get: { position }, set: { position = $0 })

        renderFrame(list(position: binding), tuiContext: tuiContext, focusManager: focusManager)
        position.scrollTo(edge: .bottom)
        let bottom = renderFrame(list(position: binding), tuiContext: tuiContext, focusManager: focusManager)
        #expect(bottom.contains { $0.contains("row \(Self.rowCount - 1)") })

        // The user scrolls back to the top; the target still sits in the
        // binding, and must stay spent.
        let handler = focusManager.activeSection?.focusables
            .compactMap { $0 as? ScrollViewHandler }.first
        #expect(handler != nil, "the ScrollView registered its handler")
        handler?.scrollOffset = 0
        tuiContext.renderCache.clearAll()
        let after = renderFrame(list(position: binding), tuiContext: tuiContext, focusManager: focusManager)
        #expect(after.contains { $0.contains("row 0") }, "\(after)")
        #expect(!after.contains { $0.contains("row \(Self.rowCount - 1)") })
    }

    // MARK: - Reading

    @Test("The scroll view reports the row it is showing")
    func reportsVisibleID() {
        let tuiContext = TUIContext()
        let focusManager = FocusManager()
        var position = ScrollPosition()
        let binding = Binding(get: { position }, set: { position = $0 })

        renderFrame(list(position: binding), tuiContext: tuiContext, focusManager: focusManager)
        // Frame 1 showed row 0 at the top, and said so — the id VALUE, not the
        // key string the seek matches on.
        #expect(position.viewID(type: Int.self) == 0)
        // Reported, but nobody scrolled it: SwiftUI leaves the flag false until
        // the user does (measured), and so does a drawn frame here.
        #expect(!position.isPositionedByUser)

        position.scrollTo(id: 25, anchor: .top)
        let landed = renderFrame(list(position: binding), tuiContext: tuiContext, focusManager: focusManager)
        // The row is reported the SAME frame the seek lands, and the frame
        // after it does not drift — the sample is the first row a person can
        // actually see, not the one the "N more above" indicator is covering.
        #expect(position.viewID(type: Int.self) == 25)
        let settled = renderFrame(list(position: binding), tuiContext: tuiContext, focusManager: focusManager)
        #expect(landed == settled)
        #expect(position.viewID(type: Int.self) == 25)
    }

    /// An eager column marked as the scroll target layout, as SwiftUI's
    /// documentation writes `.scrollPosition(id:)`'s content — and the same
    /// column unmarked, which a windowed stack's rows are reported without.
    private func eagerColumn(position: Binding<ScrollPosition>, marked: Bool) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(0..<Self.rowCount, id: \.self) { Text("row \($0)") }
            }
            .scrollTargetLayout(isEnabled: marked)
        }
        .scrollPosition(position)
    }

    @Test("An eager column reports the row it is showing, marked or not", arguments: [true, false])
    func eagerColumnReportsVisibleID(marked: Bool) {
        let tuiContext = TUIContext()
        let focusManager = FocusManager()
        var position = ScrollPosition()
        let binding = Binding(get: { position }, set: { position = $0 })

        renderFrame(eagerColumn(position: binding, marked: marked), tuiContext: tuiContext, focusManager: focusManager)
        #expect(position.viewID(type: Int.self) == 0)
        #expect(!position.isPositionedByUser)

        position.scrollTo(id: 25, anchor: .top)
        renderFrame(eagerColumn(position: binding, marked: marked), tuiContext: tuiContext, focusManager: focusManager)
        #expect(position.viewID(type: Int.self) == 25)
        let screen = renderFrame(
            eagerColumn(position: binding, marked: marked), tuiContext: tuiContext, focusManager: focusManager)
        #expect(position.viewID(type: Int.self) == 25, "\(screen)")
    }

    /// A purely horizontal scroll view of columns, eager or lazy.
    @ViewBuilder
    private func columns(position: Binding<ScrollPosition>, lazy: Bool) -> some View {
        if lazy {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 1) { ForEach(0..<Self.rowCount, id: \.self) { Text("c\($0)") } }
            }
            .scrollPosition(position)
        } else {
            ScrollView(.horizontal) {
                HStack(spacing: 1) { ForEach(0..<Self.rowCount, id: \.self) { Text("c\($0)") } }
            }
            .scrollPosition(position)
        }
    }

    @Test("A horizontal scroll view reports the column it is showing, eager or lazy", arguments: [false, true])
    func columnsReportVisibleID(lazy: Bool) {
        let tuiContext = TUIContext()
        let focusManager = FocusManager()
        var position = ScrollPosition()
        let binding = Binding(get: { position }, set: { position = $0 })

        renderFrame(columns(position: binding, lazy: lazy), tuiContext: tuiContext, focusManager: focusManager)
        #expect(position.viewID(type: Int.self) == 0)

        position.scrollTo(id: 25, anchor: .leading)
        renderFrame(columns(position: binding, lazy: lazy), tuiContext: tuiContext, focusManager: focusManager)
        let screen = renderFrame(
            columns(position: binding, lazy: lazy), tuiContext: tuiContext, focusManager: focusManager)
        #expect(screen.first?.hasPrefix("c25") == true, "precondition: the seek landed: \(screen)")
        #expect(position.viewID(type: Int.self) == 25, "\(screen)")
    }

    @Test("An unchanged position is not written back every frame")
    func writeBackSettles() {
        // A render-time write to a binding invalidates the subtree that wrote
        // it. Writing unconditionally would schedule a frame from every frame
        // and never settle, so the write is gated on the value CHANGING —
        // `onPreferenceChange`'s discipline, for the same reason.
        let tuiContext = TUIContext()
        let focusManager = FocusManager()
        var writes = 0
        var position = ScrollPosition()
        let binding = Binding(get: { position }, set: { position = $0; writes += 1 })

        renderFrame(list(position: binding), tuiContext: tuiContext, focusManager: focusManager)
        let afterFirst = writes
        renderFrame(list(position: binding), tuiContext: tuiContext, focusManager: focusManager)
        renderFrame(list(position: binding), tuiContext: tuiContext, focusManager: focusManager)
        #expect(afterFirst == 1)
        #expect(writes == afterFirst)
    }

    @Test("The anchor decides which row is reported")
    func anchorChoosesTheSample() {
        // `.top` reports the first visible row; `.bottom` the last. Same
        // scroll position, different question.
        func reported(anchor: UnitPoint) -> Int? {
            let tuiContext = TUIContext()
            let focusManager = FocusManager()
            var position = ScrollPosition()
            let binding = Binding(get: { position }, set: { position = $0 })
            let view = ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(0..<Self.rowCount, id: \.self) { Text("row \($0)") }
                }
            }
            .scrollPosition(binding, anchor: anchor)
            renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
            return position.viewID(type: Int.self)
        }
        #expect(reported(anchor: .top) == 0)
        #expect((reported(anchor: .bottom) ?? 0) > 0)
    }

    @Test("At the very bottom the LAST row is reported, not the one above it")
    func bottomOfContentReportsTheFinalRow() {
        // With text indicators the viewport's last line is an indicator only
        // while content remains below. At the tail it is readable content —
        // the sample must not step past the final row on account of an
        // indicator that is not there.
        let tuiContext = TUIContext()
        let focusManager = FocusManager()
        var position = ScrollPosition()
        let binding = Binding(get: { position }, set: { position = $0 })
        let view = ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(0..<Self.rowCount, id: \.self) { Text("row \($0)") }
            }
        }
        .scrollPosition(binding, anchor: .bottom)
        .scrollIndicatorStyle(.text)

        renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        position.scrollTo(edge: .bottom)
        renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        let landed = renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        #expect(
            landed.contains { $0.contains("row \(Self.rowCount - 1)") },
            "precondition: the final row is on screen: \(landed)")
        #expect(position.viewID(type: Int.self) == Self.rowCount - 1)
    }

    @Test("Variable-height content reports the visible row too (the exact-walk path)")
    func variableHeightContentReportsVisibleID() {
        // Heights 1/2/3 repeating falsify the uniform hypothesis, sending
        // every frame after the first down the exact viewport-window walk —
        // which never sampled a row at all, so the binding went silent for
        // precisely the composition ScrollPosition's own doc example shows.
        let tuiContext = TUIContext()
        let focusManager = FocusManager()
        var position = ScrollPosition()
        let binding = Binding(get: { position }, set: { position = $0 })
        let view = ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(0..<30, id: \.self) { index in
                    Text(
                        Array(repeating: "row \(index)", count: 1 + index % 3)
                            .joined(separator: "\n"))
                }
            }
        }
        .scrollPosition(binding)

        renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        #expect(position.viewID(type: Int.self) == 0)

        position.scrollTo(id: 15, anchor: .top)
        renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        let landed = renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        #expect(
            landed.contains { $0.contains("row 15") },
            "precondition: the target row is on screen: \(landed)")
        #expect(position.viewID(type: Int.self) == 15)
    }

    @Test(
        "A line between two rows is read back as the row below it, on every path",
        arguments: ["uniform", "exact walk", "anchored"])
    func gapLineReportsTheRowBelow(path: String) {
        // Spaced rows leave a line between each two. Scrolled one line, the
        // top line is the gap below row 0: the exact walk named row 1, the
        // uniform window row 0 — the row it had already reported, so nothing
        // was written and the binding, moved to a line, named none — and the
        // anchored window no row at all.
        let tuiContext = TUIContext()
        let focusManager = FocusManager()
        var position = ScrollPosition()
        let binding = Binding(get: { position }, set: { position = $0 })
        let count = path == "exact walk" ? 30 : 300
        let view = ScrollView {
            LazyVStack(spacing: 1) {
                ForEach(0..<count, id: \.self) { index in
                    Text(
                        Array(repeating: "row \(index)", count: path == "uniform" ? 1 : 1 + index % 3)
                            .joined(separator: "\n"))
                }
            }
        }
        .scrollPosition(binding)

        renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        position.scrollTo(y: 1)
        renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        let landed = renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        #expect(landed.first?.hasPrefix("row") == false, "precondition: the top line is the gap: \(landed)")
        #expect(
            landed.dropFirst().first?.split(separator: " ").prefix(2) == ["row", "1"],
            "precondition: row 1 below it: \(landed)")
        #expect(position.viewID(type: Int.self) == 1, "\(landed)")
    }

    // MARK: - The id: binding

    @Test("scrollPosition(id:) writes the id back")
    func idBindingRoundTrips() {
        let tuiContext = TUIContext()
        let focusManager = FocusManager()
        var visible: Int?
        let binding = Binding<Int?>(get: { visible }, set: { visible = $0 })
        let view = ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(0..<Self.rowCount, id: \.self) { Text("row \($0)") }
            }
        }
        .scrollPosition(id: binding)

        renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        // A binding that starts nil stays nil as the view appears, as SwiftUI's
        // does (`Tools/SwiftUIProbes/Bug-hunt parity items (1116B)/scrollid.swift`, step 1).
        #expect(visible == nil)
        let handler = focusManager.activeSection?.focusables.compactMap { $0 as? ScrollViewHandler }.first
        handler?.userScrollFine(by: 5)
        renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        #expect(visible == 5, "the user's scroll is read back: \(String(describing: visible))")

        // …and writing it scrolls there.
        visible = 18
        let after = renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        #expect(after.contains { $0.contains("row 18") })
    }

    /// The same binding on a view that scrolls BOTH ways.
    ///
    /// The read-back rides the same visible-row window a `scrollTo` seek does
    /// (`reportsIDAt:`), and one boolean used to withhold that window from any
    /// axis set containing `.horizontal` — so on a two-axis view the binding was
    /// never written and never obeyed, silently. Fixed with the seek; pinned
    /// here because it is a second consumer of the same handshake and would
    /// regress without a word.
    @Test("scrollPosition(id:) round-trips when BOTH axes scroll")
    func idBindingRoundTripsOnTwoAxes() {
        let tuiContext = TUIContext()
        let focusManager = FocusManager()
        var visible: Int?
        let binding = Binding<Int?>(get: { visible }, set: { visible = $0 })
        let view = ScrollView([.horizontal, .vertical]) {
            LazyVStack(spacing: 0) {
                ForEach(0..<Self.rowCount, id: \.self) {
                    Text("row \($0) " + String(repeating: "-", count: 60))
                }
            }
        }
        .scrollPosition(id: binding)

        renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        // A binding that starts nil stays nil as the view appears, as SwiftUI's
        // does (`Tools/SwiftUIProbes/Bug-hunt parity items (1116B)/scrollid.swift`, step 1).
        #expect(visible == nil, "\(String(describing: visible))")
        let handler = focusManager.activeSection?.focusables.compactMap { $0 as? ScrollViewHandler }.first
        handler?.userScrollFine(by: 5)
        renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        #expect(visible == 5, "the user's scroll is read back: \(String(describing: visible))")

        visible = 18
        let after = renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        #expect(after.contains { $0.contains("row 18") }, "…and writing it scrolls there: \(after)")
    }

    // MARK: - The value type

    @Test("ScrollPosition records what it was last asked for")
    func positionValueSemantics() {
        var position = ScrollPosition()
        #expect(position.viewID(type: Int.self) == nil)
        #expect(position.edge == nil)
        #expect(!position.isPositionedByUser)

        position.scrollTo(edge: .bottom)
        #expect(position.edge == .bottom)
        // Asking for an edge is not asking for a row.
        #expect(position.viewID(type: Int.self) == nil)

        position.scrollTo(id: 7)
        #expect(position.viewID(type: Int.self) == 7)
        #expect(position.edge == nil)
        // A wrong-typed read is nil, not a crash.
        #expect(position.viewID(type: String.self) == nil)
        // Code asking is not the user scrolling.
        #expect(!position.isPositionedByUser)

        #expect(ScrollPosition(edge: .top).edge == .top)
        #expect(ScrollPosition(id: 3).viewID(type: Int.self) == 3)
    }

    @Test("An offset request reads back as asked, and a point only when both axes were asked")
    func offsetRequestsReadBack() {
        var position = ScrollPosition()
        position.scrollTo(y: 12)
        #expect(position.y == 12)
        #expect(position.x == nil)
        // SwiftUI's own answer after `scrollTo(y:)` alone (measured): no point.
        #expect(position.point == nil)

        position.scrollTo(x: 4)
        #expect(position.x == 4)
        #expect(position.y == nil)

        position.scrollTo(x: 4, y: 9)
        #expect(position.point == CellPoint(x: 4, y: 9))
        position.scrollTo(point: CellPoint(x: 1, y: 2))
        #expect(position.x == 1 && position.y == 2)
        #expect(position.edge == nil)

        #expect(ScrollPosition(y: 5).y == 5)
        #expect(ScrollPosition(x: 6).x == 6)
        #expect(ScrollPosition(idType: Int.self, x: 1, y: 2).point == CellPoint(x: 1, y: 2))
        #expect(ScrollPosition(point: CellPoint(x: 3, y: 4)).point == CellPoint(x: 3, y: 4))
        #expect(ScrollPosition(idType: Int.self, edge: .bottom).edge == .bottom)
    }

    @Test("Saying the user positioned it drops a requested edge or offset, as SwiftUI's setter does")
    func positionedByUserSetterDropsRequest() {
        var edge = ScrollPosition(edge: .bottom)
        edge.isPositionedByUser = true
        #expect(edge.edge == nil)

        var offset = ScrollPosition(y: 3)
        offset.isPositionedByUser = true
        #expect(offset.y == nil)

        // A row is not a position the user's scroll replaces by fiat.
        var row = ScrollPosition(id: 4)
        row.isPositionedByUser = true
        #expect(row.viewID(type: Int.self) == 4)

        // And any request clears it again.
        row.scrollTo(y: 1)
        #expect(!row.isPositionedByUser)
    }

    @Test("viewID hands back a reported row only when the position knows its id type")
    func typeErasedViewID() {
        let tuiContext = TUIContext()
        let focusManager = FocusManager()
        var typed = ScrollPosition(idType: Int.self)
        let typedBinding = Binding(get: { typed }, set: { typed = $0 })
        renderFrame(list(position: typedBinding), tuiContext: tuiContext, focusManager: focusManager)
        #expect(typed.viewID as? Int == 0)

        let otherContext = TUIContext()
        var untyped = ScrollPosition()
        let untypedBinding = Binding(get: { untyped }, set: { untyped = $0 })
        renderFrame(list(position: untypedBinding), tuiContext: otherContext, focusManager: FocusManager())
        // Reported, and readable by type…
        #expect(untyped.viewID(type: Int.self) == 0)
        // …but an id nobody vouched for cannot be handed out as `Sendable`.
        #expect(untyped.viewID == nil)

        // An id the app asked for arrives `Sendable`, so it is returned as is.
        #expect(ScrollPosition(id: "r7").viewID as? String == "r7")
    }

    @Test("A programmatic scroll keeps its request; the user's scroll replaces it")
    func userScrollReplacesTheRequest() {
        let tuiContext = TUIContext()
        let focusManager = FocusManager()
        var position = ScrollPosition()
        let binding = Binding(get: { position }, set: { position = $0 })

        renderFrame(list(position: binding), tuiContext: tuiContext, focusManager: focusManager)
        position.scrollTo(y: 10)
        let landed = renderFrame(list(position: binding), tuiContext: tuiContext, focusManager: focusManager)
        renderFrame(list(position: binding), tuiContext: tuiContext, focusManager: focusManager)
        #expect(landed.first?.hasPrefix("row 10 ") == true, "\(landed)")
        // The scroll view reported the row it shows, and the request survived it:
        // a report is not the user scrolling.
        #expect(position.y == 10)
        #expect(!position.isPositionedByUser)
        #expect(position.viewID(type: Int.self) == 10)

        let handler = focusManager.activeSection?.focusables
            .compactMap { $0 as? ScrollViewHandler }.first
        #expect(handler != nil, "the ScrollView registered its handler")
        handler?.userScrollFine(by: 3)
        let scrolled = renderFrame(list(position: binding), tuiContext: tuiContext, focusManager: focusManager)
        #expect(scrolled.first?.hasPrefix("row 13 ") == true, "\(scrolled)")
        #expect(position.isPositionedByUser)
        #expect(position.y == nil)
        #expect(position.viewID(type: Int.self) == 13)
    }

    @Test("A user scroll moves an id binding to the row shown, and never empties it")
    func userScrollUpdatesTheIDBinding() {
        let tuiContext = TUIContext()
        let focusManager = FocusManager()
        var visible: Int?
        let binding = Binding<Int?>(get: { visible }, set: { visible = $0 })
        let view = ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(0..<Self.rowCount, id: \.self) { Text("row \($0)") }
            }
        }
        .scrollPosition(id: binding)

        renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        // A binding that starts nil stays nil as the view appears, as SwiftUI's
        // does (`Tools/SwiftUIProbes/Bug-hunt parity items (1116B)/scrollid.swift`, step 1).
        #expect(visible == nil)
        let handler = focusManager.activeSection?.focusables
            .compactMap { $0 as? ScrollViewHandler }.first
        handler?.userScrollFine(by: 5)
        renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        #expect(visible == 5)
    }

    @Test("SwiftUI's pairing — scrollPosition(id:) over a scrollTargetLayout() stack — seeks and reads back")
    func scrollTargetLayoutPairing() {
        let tuiContext = TUIContext()
        let focusManager = FocusManager()
        var visible: Int?
        let binding = Binding<Int?>(get: { visible }, set: { visible = $0 })
        let view = ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(0..<Self.rowCount, id: \.self) { Text("row \($0)") }
            }
            .scrollTargetLayout()
        }
        .scrollPosition(id: binding)

        renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        // A binding that starts nil stays nil as the view appears, as SwiftUI's
        // does (`Tools/SwiftUIProbes/Bug-hunt parity items (1116B)/scrollid.swift`, step 1).
        #expect(visible == nil)
        visible = 22
        let after = renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        #expect(after.contains { $0.contains("row 22") }, "\(after)")
    }

    @Test("A column offset and the leading and trailing edges scroll the horizontal axis")
    func horizontalRequestsScrollColumns() {
        let tuiContext = TUIContext()
        let focusManager = FocusManager()
        var position = ScrollPosition()
        let binding = Binding(get: { position }, set: { position = $0 })
        let view = ScrollView([.horizontal, .vertical]) {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(0..<Self.rowCount, id: \.self) {
                    Text("row \($0) " + (0..<10).map { "c\($0)-------" }.joined())
                }
            }
        }
        .scrollPosition(binding)

        renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        position.scrollTo(x: 6)
        let shifted = renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        #expect(shifted.first?.hasPrefix("c0-------c1") == true, "\(shifted)")

        position.scrollTo(edge: .trailing)
        let trailing = renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        #expect(trailing.first?.contains("c9") == true, "\(trailing)")
        #expect(trailing.first?.contains("row 0") == false, "\(trailing)")

        position.scrollTo(edge: .leading)
        let leading = renderFrame(view, tuiContext: tuiContext, focusManager: focusManager)
        #expect(leading.first?.hasPrefix("row 0") == true, "\(leading)")
    }
}
