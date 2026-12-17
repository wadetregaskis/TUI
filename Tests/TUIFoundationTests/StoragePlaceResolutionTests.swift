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
}
