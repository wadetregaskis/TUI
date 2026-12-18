//  🖥️ TUI — A Terminal UI framework for Swift
//  StoragePlaceResolutionTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
import TUITesting
@testable import TUITestSupport

private struct SharedStorageCounter: View {
    let label: String
    @AppStorage("count") private var count = 0
    @SceneStorage("tag") private var tag = "init"

    var body: some View {
        HStack(spacing: 1) {
            Text(verbatim: "\(label):\(count):\(tag)")
            Button("Bump \(label)") {
                count += 1
                tag = "\(label)-\(count)"
            }
        }
    }
}

@MainActor
@Suite("Shared view values with @AppStorage and @SceneStorage resolve per place")
struct StoragePlaceResolutionTests {

    @Test("One view value drawn under two defaultAppStorage stores keeps each place's store")
    func sharedViewValueKeepsDistinctStoresPerPlace() {
        let storeA = MockStorageBackend()
        let storeB = MockStorageBackend()
        storeA.setValue(10, forKey: "count")
        storeB.setValue(90, forKey: "count")
        let shared = SharedStorageCounter(label: "S")

        let app = TestApp(width: 40, height: 6) {
            VStack(alignment: .leading, spacing: 0) {
                shared.defaultAppStorage(storeA)
                shared.defaultAppStorage(storeB)
            }
        }

        #expect(app.screen.contains("S:10:init"))
        #expect(app.screen.contains("S:90:init"))

        // First button belongs to place 1 (storeA). Pressing it must update storeA, not storeB.
        app.press(.space)
        #expect(storeA.value(forKey: "count") == 11, "first place wrote to the wrong AppStorage backend")
        #expect(storeB.value(forKey: "count") == 90, "second place's AppStorage backend was overwritten")
        #expect(storeA.sceneStateStore.value(forKey: "tag") == "S-11", "first place wrote to the wrong SceneStorage backend")
        #expect(storeB.sceneStateStore.value(forKey: "tag") as String? == nil, "second place's SceneStorage backend was overwritten")
    }

    @Test("Views holding @AppStorage and @SceneStorage memoize across parent redraws and still invalidate")
    func storageViewsStabilizeAndInvalidate() {
        @MainActor final class Spy { var bodyRuns = 0 }

        struct StorageLeaf: View {
            @AppStorage private var count: Int
            @SceneStorage private var tag: String
            let spy: Spy

            init(key: String = "leaf.count", spy: Spy) {
                _count = AppStorage(wrappedValue: 1, key)
                _tag = SceneStorage(wrappedValue: "init", "leaf.tag")
                self.spy = spy
            }

            var body: some View {
                spy.bodyRuns += 1
                return Text(verbatim: "leaf:\(count):\(tag)")
            }
        }

        struct Parent: View {
            let spy: Spy
            let storeA: MockStorageBackend
            let storeB: MockStorageBackend
            @State private var tick = 0
            @State private var useB = false
            @State private var key = "leaf.count"

            var body: some View {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: "tick:\(tick)")
                    Button("Tick") { tick += 1 }
                    Button("SwapStore") { useB.toggle() }
                    Button("SwapKey") { key = "leaf.other" }
                    StorageLeaf(key: key, spy: spy)
                        .defaultAppStorage(useB ? storeB : storeA)
                }
            }
        }

        let storeA = MockStorageBackend()
        let storeB = MockStorageBackend()
        storeA.setValue(10, forKey: "leaf.count")
        storeB.setValue(20, forKey: "leaf.count")
        storeB.setValue(99, forKey: "leaf.other")
        let spy = Spy()

        let app = TestApp(width: 40, height: 8) {
            Parent(spy: spy, storeA: storeA, storeB: storeB)
        }
        #expect(app.screen.contains("leaf:10:init"))
        let runsAfterLaunch = spy.bodyRuns

        app.press(.space)  // Tick -> parent redraws, leaf must be served from memo
        #expect(app.screen.contains("tick:1"))
        #expect(spy.bodyRuns == runsAfterLaunch, "leaf body should not rerun on unrelated parent state change")

        storeA.setValue(11, forKey: "leaf.count")  // stored write invalidates leaf
        app.advance(by: .milliseconds(20))
        #expect(app.screen.contains("leaf:11:init"))
        #expect(spy.bodyRuns > runsAfterLaunch)

        app.press(.tab)
        app.press(.space)  // SwapStore -> switches defaultAppStorage to storeB
        #expect(app.screen.contains("leaf:20:init"))

        app.press(.tab)
        app.press(.space)  // SwapKey -> switches AppStorage key
        #expect(app.screen.contains("leaf:99:init"))
    }
}
