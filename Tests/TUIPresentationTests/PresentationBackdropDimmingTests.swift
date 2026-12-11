//  🖥️ TUI — A Terminal UI framework for Swift
//  PresentationBackdropDimmingTests.swift
//
//  `presentationBackdropDimming(_:)`: `.automatic` and `.visible` dim the page
//  behind a sheet, whereas `.hidden` keeps backdrop cells and glyphs undimmed
//  on both centred and detented sheets while leaving the backdrop inert.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
import TUIPresentation
import TUITesting
@testable import TUITestSupport
import TUIView

@MainActor
@Suite("Presentation backdrop dimming", .rendersEnglishUI)
struct PresentationBackdropDimmingTests {
    private func backdropLines(_ view: some View, width: Int = 50, height: Int = 14) -> (buffer: FrameBuffer, lines: [String]) {
        let context = RenderContext(
            availableWidth: width, availableHeight: height, tuiContext: TUIContext()
        ).isolatingRenderCache()
        let raw = renderToBuffer(view, context: context)
        let composited = raw.compositingOverlays(
            maxWidth: width, maxHeight: height, palette: context.environment.palette)
        return (raw, composited.lines)
    }

    private func previewPage<Content: View>(@ViewBuilder sheet: @escaping () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("████").foregroundStyle(.red)
            Button("Behind") {}
        }
        .sheet(isPresented: .constant(true), content: sheet)
    }

    private func trimTrailingSpaces(_ line: String) -> String {
        String(line.reversed().drop { $0 == " " }.reversed())
    }

    @Test("Default and .visible sheets dim backdrop cells; .hidden preserves exact undimmed output")
    func sheetDimmingVisibility() {
        let bare = backdropLines(
            VStack(alignment: .leading, spacing: 0) {
                Text("████").foregroundStyle(.red)
                Button("Behind") {}
            })
        let defaultSheet = backdropLines(previewPage {
            Dialog(title: "Inspector") { Text("body") }
        })
        let visibleSheet = backdropLines(previewPage {
            Dialog(title: "Inspector") { Text("body") }
                .presentationBackdropDimming(.visible)
        })
        let hiddenSheet = backdropLines(previewPage {
            Dialog(title: "Inspector") { Text("body") }
                .presentationBackdropDimming(.hidden)
        })

        #expect(defaultSheet.lines[0] != bare.lines[0], "default sheet dims backdrop row 0")
        #expect(visibleSheet.lines[0] == defaultSheet.lines[0], ".visible matches default dimming")
        #expect(trimTrailingSpaces(hiddenSheet.lines[0]) == trimTrailingSpaces(bare.lines[0]), ".hidden preserves exact red blocks")
        #expect(hiddenSheet.lines[0].contains("████"), ".hidden does not flatten backdrop blocks")
    }

    @Test("Detented sheets respect .presentationBackdropDimming(.hidden) and compose with other traits")
    func detentedSheetRespectsDimmingAndComposesTraits() {
        let bare = backdropLines(
            VStack(alignment: .leading, spacing: 0) {
                Text("████").foregroundStyle(.red)
                Button("Behind") {}
            })
        let detentedHiddenFirst = backdropLines(previewPage {
            Dialog(title: "Inspector") { Text("body") }
                .presentationBackdropDimming(.hidden)
                .presentationDetents([.height(5)])
                .presentationBackground(.blue)
        })
        let detentedHiddenLast = backdropLines(previewPage {
            Dialog(title: "Inspector") { Text("body") }
                .presentationDetents([.height(5)])
                .presentationBackground(.blue)
                .presentationBackdropDimming(.hidden)
        })

        #expect(trimTrailingSpaces(detentedHiddenFirst.lines[0]) == trimTrailingSpaces(bare.lines[0]))
        #expect(trimTrailingSpaces(detentedHiddenLast.lines[0]) == trimTrailingSpaces(bare.lines[0]))
    }

    @Test("Undimmed sheet backdrop still removes background hit targets")
    func undimmedBackdropStaysInertToPointer() {
        let context = RenderContext(
            availableWidth: 50, availableHeight: 14, tuiContext: TUIContext()
        ).isolatingRenderCache()
        let rendered = renderToBuffer(
            previewPage {
                Dialog(title: "Inspector") { Text("body") }
                    .presentationBackdropDimming(.hidden)
            },
            context: context)
        // Base buffer removed hit targets so only overlay controls/borders are hit-testable.
        #expect(rendered.hitTestRegions.isEmpty, "background button hit targets must remain stripped:\n\(rendered.hitTestRegions)")
    }

    @Test("Undimmed sheet blocks clicks on sibling controls outside the presenting subtree")
    func undimmedSheetBlocksSiblingControlsOutsideSubtree() {
        final class Counter { var taps = 0 }
        let counter = Counter()
        let app = TestApp(width: 60, height: 24) {
            VStack(alignment: .leading) {
                Button("Outside") { counter.taps += 1 }
                Spacer()
                Text("Host")
                    .sheet(isPresented: .constant(true)) {
                        Dialog(title: "Inspector") {
                            VStack {
                                Text("Body")
                                Button("Cancel", role: .cancel) {}
                            }
                        }
                        .presentationBackdropDimming(.hidden)
                    }
            }
        }
        let point = app.screen.location(of: "Outside")
        #expect(point != nil, "undimmed backdrop still shows Outside button:\n\(app.screen)")
        if let point {
            app.click(at: point)
        }
        #expect(counter.taps == 0, "clicking Outside behind an undimmed sheet must not trigger it")
    }

    @Test("Full-screen cover blocks clicks on sibling controls outside the presenting subtree")
    func fullScreenCoverBlocksSiblingControlsOutsideSubtree() {
        final class Counter { var taps = 0 }
        let counter = Counter()
        let app = TestApp(width: 50, height: 14) {
            VStack(alignment: .leading) {
                Button("Outside") { counter.taps += 1 }
                Spacer()
                Text("Host")
                    .fullScreenCover(isPresented: .constant(true)) {
                        VStack {
                            Text("Cover")
                            Button("Close", role: .cancel) {}
                        }
                    }
            }
        }
        let point = app.screen.location(of: "Outside") ?? CellPoint(x: 2, y: 0)
        app.click(at: point)
        #expect(counter.taps == 0, "clicking Outside behind a fullScreenCover must not trigger it")
    }
}
