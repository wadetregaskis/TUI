//  🖥️ TUI — A Terminal UI framework for Swift
//  PopoverSideTests.swift
//
//  A popover opens on the side it is asked for, at the rectangle or the point it
//  is attached to, and on the other side where that one has no room.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
import TUIPresentation
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("The side a popover opens on")
struct PopoverSideTests {
    /// Where a popover's panel is drawn on a 40 by 20 screen, over a view of
    /// `size` cells at `origin`.
    private func panel(
        from edge: Edge, of size: (width: Int, height: Int), at origin: (x: Int, y: Int),
        attachedTo anchor: PopoverAttachmentAnchor = .rect(.bounds)
    ) throws -> CellRect {
        let context = makeRenderContext(width: 40, height: 20)
        let view = Color.blue.frame(width: size.width, height: size.height)
            .popover(isPresented: .constant(true), attachmentAnchor: anchor, arrowEdge: edge) {
                Color.red.frame(width: 6, height: 3)
            }
        let layer = try #require(renderToBuffer(view, context: context).overlays.first)
        let placed = layer.shifted(byX: origin.x, y: origin.y).placed(maxWidth: 40, maxHeight: 20)
        return CellRect(x: placed.x, y: placed.y, width: placed.content.width, height: placed.content.height)
    }

    @Test("Where there is room, on the side asked for", arguments: Edge.allCases)
    func asked(edge: Edge) throws {
        let panel = try panel(from: edge, of: (6, 1), at: (17, 9))
        switch edge {
        case .top: #expect(panel.maxY == 9)
        case .bottom: #expect(panel.y == 10)
        case .leading: #expect(panel.maxX == 17 && panel.y == 9)
        case .trailing: #expect(panel.x == 23 && panel.y == 9)
        }
    }

    @Test("Where there is none, on the other side, and never over the view", arguments: Edge.allCases)
    func other(edge: Edge) throws {
        let origin: (x: Int, y: Int) =
            switch edge {
            case .top: (17, 1)
            case .bottom: (17, 18)
            case .leading: (2, 9)
            case .trailing: (32, 9)
            }
        let panel = try panel(from: edge, of: (6, 1), at: origin)
        switch edge {
        case .top: #expect(panel.y == 2)
        case .bottom: #expect(panel.maxY == 18)
        case .leading: #expect(panel.x == 8 && panel.y == 9)
        case .trailing: #expect(panel.maxX == 32 && panel.y == 9)
        }
    }

    @Test("Beside a view near the bottom, it slides up and stays beside it")
    func besideAtTheBottom() throws {
        let panel = try panel(from: .trailing, of: (6, 1), at: (10, 19))
        #expect(panel.x == 16 && panel.maxY == 20)
    }

    @Test("Attached to a point, it opens at the point's own cell")
    func point() throws {
        func panel(_ point: UnitPoint, _ edge: Edge) throws -> CellRect {
            try self.panel(from: edge, of: (30, 10), at: (5, 5), attachedTo: .point(point))
        }
        #expect(try panel(.center, .bottom).y == 11)
        #expect(try panel(.center, .bottom).x == 20)
        #expect(try panel(.top, .bottom).y == 6)
        #expect(try panel(.bottom, .top).maxY == 14)
        #expect(try panel(.leading, .trailing).x == 6)
        #expect(try panel(.trailing, .leading).maxX == 34)
    }
}
