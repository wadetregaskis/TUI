//  🖥️ TUI — A Terminal UI framework for Swift
//  ImageResizingTests.swift
//
//  `Image.resizable(capInsets:resizingMode:)`: a resizable image fills its
//  frame unless a content mode keeps its aspect, and its caps keep their
//  scale while the middle stretches or tiles.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing
@testable import TUIBitmaps
import TUIImage

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("Resizable images")
struct ImageResizingTests {

    private static let red = RGBA(r: 255, g: 0, b: 0)
    private static let blue = RGBA(r: 0, g: 0, b: 255)

    /// A solid square, already decoded.
    private func square(_ side: Int = 8) -> Image {
        Image(
            .url("tui-test://square-\(side)"),
            decoded: _DecodedImage(
                RGBAImage(width: side, height: side, pixels: Array(repeating: Self.red, count: side * side))))
    }

    /// The box `view` draws in, offered `width` × `height` at a cell aspect of 2.
    private func box(_ view: some View, width: Int, height: Int) -> (width: Int, height: Int) {
        let buffer = draw(view, width: width, height: height)
        return (buffer.width, buffer.height)
    }

    /// `view` drawn, offered `width` × `height` at a cell aspect of 2.
    private func draw(_ view: some View, width: Int, height: Int) -> FrameBuffer {
        let tui = TUIContext(
            lifecycle: LifecycleManager(firesEffects: false), keyEventDispatcher: KeyEventDispatcher(),
            preferences: PreferenceStorage(), stateStorage: StateStorage())
        var environment = EnvironmentValues()
        environment.focusManager = FocusManager()
        environment.applyRuntimeServices(from: tui)
        environment.imageCellAspect = 2
        let context = RenderContext(
            availableWidth: width, availableHeight: height, environment: environment, tuiContext: tui)
        tui.stateStorage.beginRenderPass()
        defer { tui.stateStorage.endRenderPass() }
        return renderToBuffer(view, context: context)
    }

    @Test("An image fits its frame; a resizable one fills it; a content mode keeps the aspect")
    func resizableStretches() {
        #expect(box(square(), width: 20, height: 4) == (8, 4))
        #expect(box(square().resizable(), width: 20, height: 4) == (20, 4))
        #expect(box(square().resizable().scaledToFit(), width: 20, height: 4) == (8, 4))
    }

    /// An app's own view that is an image and nothing else.
    private struct Portrait: View {
        let image: Image
        var body: some View { image.resizable() }
    }

    /// One whose body is a modifier's view round the image.
    private struct DisabledPortrait: View {
        let image: Image
        var body: some View { image.resizable().disabled(true) }
    }

    /// One whose image is in an `if`, and in a modifier or two.
    private struct TouchedUpPortrait: View {
        let image: Image
        var isShown = true
        var body: some View {
            if isShown { image.resizable().disabled(false).onAppear {} }
        }
    }

    @Test("An aspect ratio on a container leaves the images inside it alone, and one on an image's own view does not")
    func containersAspectIsItsOwn() {
        /// The cells of the widest line that show the picture. It is solid, so
        /// they are spaces on its colour.
        func pictureWidth(_ view: some View) -> Int {
            draw(view, width: 40, height: 20).lines.map { line in
                paintedCells(line).filter { !$0.background.isEmpty }.count
            }.max() ?? 0
        }
        let banner = square().resizable().frame(width: 40, height: 4)
        #expect(pictureWidth(VStack { banner }.aspectRatio(1, contentMode: .fit)) == 40)
        #expect(pictureWidth(VStack { banner; Text("a") }.scaledToFit()) == 40)
        #expect(pictureWidth(Color.clear.frame(width: 40, height: 4).background { square().resizable() }.scaledToFit()) == 40)
        #expect(pictureWidth(Color.clear.frame(width: 40, height: 4).overlay { square().resizable() }.scaledToFit()) == 40)
        // A container of one view is a container still, however the view is
        // written in it.
        let isShown = true
        #expect(pictureWidth(HStack { banner }.aspectRatio(1, contentMode: .fit)) == 40)
        #expect(pictureWidth(ZStack { banner }.aspectRatio(1, contentMode: .fit)) == 40)
        #expect(pictureWidth(AnyView(VStack { banner }).aspectRatio(1, contentMode: .fit)) == 40)
        #expect(pictureWidth(VStack { AnyView(banner) }.aspectRatio(1, contentMode: .fit)) == 40)
        #expect(pictureWidth(VStack { if isShown { banner } }.aspectRatio(1, contentMode: .fit)) == 40)
        #expect(pictureWidth(ScrollView { banner }.aspectRatio(1, contentMode: .fit)) == 40)
        #expect(pictureWidth(ScrollView { ScrollView { banner } }.aspectRatio(1, contentMode: .fit)) == 40)
        #expect(pictureWidth(HStackLayout().callAsFunction { banner }.aspectRatio(1, contentMode: .fit)) == 40)
        #expect(pictureWidth(LazyVStack { banner }.aspectRatio(1, contentMode: .fit)) == 40)
        #expect(pictureWidth(GeometryReader { _ in banner }.aspectRatio(1, contentMode: .fit)) == 40)
        // One on the image's own view still keeps its shape, and an image in a
        // shaped stack still takes its own.
        #expect(box(Portrait(image: square()).scaledToFit(), width: 20, height: 4) == (8, 4))
        #expect(box(TouchedUpPortrait(image: square()).scaledToFit(), width: 20, height: 4) == (8, 4))
        #expect(box(DisabledPortrait(image: square()).scaledToFit(), width: 20, height: 4) == (8, 4))
        #expect(box(AnyView(square().resizable()).scaledToFit(), width: 20, height: 4) == (8, 4))
        #expect(box(Group { if isShown { square().resizable() } }.scaledToFit(), width: 20, height: 4) == (8, 4))
        #expect(pictureWidth(VStack { square().resizable().scaledToFit().frame(width: 40, height: 4) }.scaledToFill()) == 8)
    }

    @Test("On an axis with no frame to fill, a resizable image takes the extent its aspect gives it")
    func openAxisFollowsTheAspect() {
        let budget = NaturalExtent.startingBudget(forVisible: 0)
        #expect(box(square().resizable(), width: 20, height: budget) == (20, 10))
        #expect(box(square().resizable(), width: budget, height: 5) == (10, 5))
    }

    @Test("Resizable images that differ are unequal")
    func equality() {
        #expect(square() != square().resizable())
        #expect(square().resizable() == square().resizable(resizingMode: .stretch))
        #expect(square().resizable() != square().resizable(resizingMode: .tile))
        #expect(square().resizable() != square().resizable(capInsets: EdgeInsets(all: 2)))
    }

    /// A 12-pixel square: a 4-pixel red frame around a blue middle.
    private func framed() -> RGBAImage {
        let pixels = (0..<144).map { index -> RGBA in
            let (x, y) = (index % 12, index / 12)
            return (4..<8).contains(x) && (4..<8).contains(y) ? Self.blue : Self.red
        }
        return RGBAImage(width: 12, height: 12, pixels: pixels)
    }

    @Test("Caps keep the scale the whole image fits at; the middle stretches between them")
    func capsKeepTheirScale() {
        // 24 × 3 cells fits the whole square at 6 × 3: two pixels a column,
        // four a row. So a 4-pixel cap is two columns across and one row down.
        let insets = EdgeInsets(all: 4)
        let sliced = framed().sliced(
            _ImageResizing(capInsets: insets, mode: .stretch), columns: 24, rows: 3, cellAspect: 2)
        // Two samples a column, four a row.
        #expect(sliced.width == 48 && sliced.height == 12)
        let middleRow = Array(sliced.pixels[(6 * 48)..<(7 * 48)])
        #expect(middleRow.prefix(4).allSatisfy { $0 == Self.red })
        #expect(middleRow.dropFirst(4).prefix(40).allSatisfy { $0 == Self.blue })
        #expect(middleRow.suffix(4).allSatisfy { $0 == Self.red })
        #expect(sliced.pixels.prefix(4 * 48).allSatisfy { $0 == Self.red }, "the top cap is one row")

        // Stretched whole, the frame would be a third of the width each side.
        let stretched = framed().sliced(
            _ImageResizing(capInsets: EdgeInsets(), mode: .stretch), columns: 24, rows: 3, cellAspect: 2)
        let wholeRow = Array(stretched.pixels[(6 * 48)..<(7 * 48)])
        #expect(wholeRow.prefix(16).allSatisfy { $0 == Self.red } && wholeRow[16] == Self.blue)
    }

    @Test("A tiled middle repeats at the scale the whole image fits at")
    func tilingRepeats() {
        // 12 pixels fitted to 6 cells, drawn into 12: two samples a cell, so
        // the image repeats once across.
        let map = RGBAImage.sliceMap(source: 12, leading: 0, trailing: 0, cells: 12, fittedCells: 6, tiles: true)
        #expect(map == Array(0..<12) + Array(0..<12))
        let stretched = RGBAImage.sliceMap(
            source: 12, leading: 0, trailing: 0, cells: 12, fittedCells: 6, tiles: false)
        #expect(stretched == (0..<24).map { $0 / 2 })
    }

    @Test("Where its natural size is known, a tile repeats at it, not at the size it fits the frame at")
    func tilesAtTheNaturalSize() {
        func tiled(_ box: _ImageResizing.SliceBox?) -> RGBAImage {
            var resizing = _ImageResizing(capInsets: EdgeInsets(), mode: .tile)
            resizing.sliceBox = box
            return framed().sliced(resizing, columns: 24, rows: 3, cellAspect: 2)
        }
        // Fitted to 24 × 3, the square is 6 × 3 cells: two tiles across.
        let fitted = tiled(nil)
        #expect(fitted.width == 48, "two samples a column")
        // Its natural size 3 × 3 cells: four samples a column, a tile every
        // twelve, eight across.
        let natural = tiled(.init(width: 3, height: 3, pixelsPerPoint: 1))
        #expect(natural.width == 96)
        let row = Array(natural.pixels[(6 * 96)..<(7 * 96)])
        #expect(Array(row[0..<12]) == Array(row[12..<24]) && Array(row[0..<12]) == Array(row[84..<96]))
        #expect(row[0..<12].contains(Self.blue), "one tile holds the image's middle")
    }

    @Test("Cap insets are points: a @2x image's are twice as many pixels")
    func capInsetsArePoints() {
        func capped(_ points: Int, perPoint: Double) -> RGBAImage {
            var resizing = _ImageResizing(capInsets: EdgeInsets(all: points), mode: .stretch)
            resizing.sliceBox = .init(width: 6, height: 3, pixelsPerPoint: perPoint)
            return framed().sliced(resizing, columns: 24, rows: 3, cellAspect: 2)
        }
        #expect(capped(2, perPoint: 2).pixels == capped(4, perPoint: 1).pixels)
        #expect(capped(2, perPoint: 2).pixels != capped(2, perPoint: 1).pixels)
    }

    @Test("Caps wider than the frame share it in proportion")
    func capsShareASmallFrame() {
        let map = RGBAImage.sliceMap(source: 12, leading: 6, trailing: 6, cells: 2, fittedCells: 6, tiles: false)
        // Three cells of cap each side, in two cells: one each, no middle.
        #expect(map.count == 4)
        #expect(map.prefix(2).allSatisfy { $0 < 6 } && map.suffix(2).allSatisfy { $0 >= 6 })
    }

    @Test("A drawn image in slices differs from the same image stretched whole")
    func slicesDraw() {
        let image = Image(.url("tui-test://framed"), decoded: _DecodedImage(framed()))
        let harness = InputChainHarness(width: 24, height: 3)
        let whole = harness.frame(image.resizable().imageColorMode(.trueColor).frame(width: 24, height: 3)).lines
        let capped = InputChainHarness(width: 24, height: 3).frame(
            image.resizable(capInsets: EdgeInsets(all: 4)).imageColorMode(.trueColor)
                .frame(width: 24, height: 3)).lines
        #expect(whole != capped)
    }
}
