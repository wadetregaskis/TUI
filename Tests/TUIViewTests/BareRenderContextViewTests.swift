//  🖥️ TUI — A Terminal UI framework for Swift
//  BareRenderContextViewTests.swift
//
//  Regression coverage: composite views render and measure cleanly in a bare
//  RenderContext whose `stateStorage` is nil, without trapping on
//  `context.stateStorage!.markActive(context.identity)`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIView

@MainActor
@Suite("Composite views render safely in a bare RenderContext without stateStorage")
struct BareRenderContextViewTests {
    private struct Leaf: View, Renderable {
        let text: String
        var body: Never { fatalError("Leaf renders via Renderable") }
        func renderToBuffer(context: RenderContext) -> FrameBuffer {
            FrameBuffer(lines: [text])
        }
    }

    private struct CompositeChild: View {
        let label: String
        var body: some View {
            Leaf(text: label)
        }
    }

    private struct CompositeParent: View {
        @State private var prefix = "hello"
        var body: some View {
            CompositeChild(label: "\(prefix) world")
        }
    }

    @Test("Composite view renders and measures with nil stateStorage")
    func compositeRendersWithNilStateStorage() {
        let context = RenderContext(availableWidth: 40, availableHeight: 10)
        #expect(context.stateStorage == nil)

        let measured = measureChild(
            CompositeParent(),
            proposal: ProposedViewSize(width: 40, height: 10),
            context: context)
        #expect(measured.width == 11 && measured.height == 1)

        let buffer = renderToBuffer(CompositeParent(), context: context)
        #expect(buffer.lines.map(\.stripped) == ["hello world"])
    }

    @Test("A context with a storage answers it when a control requires one")
    func requiredStorageIsTheContextsOwn() {
        let storage = StateStorage()
        var environment = EnvironmentValues()
        environment.stateStorage = storage
        let context = RenderContext(availableWidth: 40, availableHeight: 10, environment: environment)
        #expect(context.requiredStateStorage === storage)
    }

    #if !os(WASI)  // An exit test needs a child process, which WASI cannot start.
        @Test("Requiring a storage of a bare context stops the program, and makes none to throw away")
        func requiredStorageOfABareContextStops() async {
            await #expect(processExitsWith: .failure) {
                await MainActor.run {
                    _ = RenderContext(availableWidth: 40, availableHeight: 10).requiredStateStorage
                }
            }
        }
    #endif
}
