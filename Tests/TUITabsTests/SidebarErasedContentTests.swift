//  🖥️ TUI — A Terminal UI framework for Swift
//  SidebarErasedContentTests.swift
//
//  Every walk of a frame finds one erased type at each `AnyView`'s place: a
//  tab view sidebar's collapsible section header ("Folders") noted `AnyView`
//  on one walk and `Text` on another at one place, and each change cleared
//  the sidebar's kept widest rows (ANYVIEW-FLIP).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUITabs
import TUITesting
@testable import TUITestSupport
@testable import TUIView

/// Stress `app-shapes/sidebar-tabs` in small: two loose tabs, then a section
/// of tabs under a `Text` header, which the sidebar draws collapsible.
private struct FolderTabs: View {
    var body: some View {
        TabView(selection: .constant(0)) {
            Tab("Inbox", systemImage: "tray", value: 0) { Text("INBOX BODY") }
                .badge(3)
            Tab("Sent", systemImage: "paperplane", value: 1) { Text("SENT BODY") }
            TabSection("Folders") {
                Tab("Work", systemImage: "folder", value: 2) { Text("WORK BODY") }
                Tab("Home", systemImage: "folder", value: 3) { Text("HOME BODY") }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        // Regular, so 70 columns keep the sidebar rather than the strip.
        .inRegularSizeClasses()
    }
}

@MainActor
@Suite("Every walk finds one erased type at each AnyView's place")
struct SidebarErasedContentTests {
    /// One erased type's note: where, and of what.
    private struct Place: Hashable {
        let identity: ViewIdentity
        let depth: Int
    }

    @Test("A sidebar's section header notes one type at its place on every walk, and draws as an app with no cache")
    func sectionHeaderNotesOneType() {
        let warm = TestApp(width: 70, height: 12) { FolderTabs() }
        let cold = TestApp(width: 70, height: 12) { FolderTabs() }
        cold.clearsRenderCacheEachFrame = true
        // The types each walk saw at each place, by walk.
        var seen: [UInt64: [Place: Set<ObjectIdentifier>]] = [:]
        var names: [ObjectIdentifier: String] = [:]
        warm.renderCache.erasedContentWitness = { type, identity, depth, walk in
            seen[walk, default: [:]][Place(identity: identity, depth: depth), default: []].insert(type)
        }
        var now: Int64 = 0
        for _ in 0..<4 {
            now += 16_666_667
            warm.frame(atNanos: now)
            cold.frame(atNanos: now)
        }
        warm.renderCache.erasedContentWitness = nil
        names[ObjectIdentifier(Text.self)] = "Text"
        names[ObjectIdentifier(AnyView.self)] = "AnyView"
        #expect(!seen.isEmpty, "no AnyView was drawn")
        var mixed: [String] = []
        for (walk, places) in seen.sorted(by: { $0.key < $1.key }) {
            for (place, types) in places where types.count > 1 {
                let spelled = types.map { names[$0] ?? "\($0)" }.sorted().joined(separator: ", ")
                mixed.append("walk \(walk), \(place.identity.path) at depth \(place.depth): \(spelled)")
            }
        }
        #expect(mixed.isEmpty, "\(mixed.joined(separator: "\n"))")
        #expect(warm.screen.styledLines == cold.screen.styledLines)
        #expect(warm.screen.contains("Folders"))
    }
}
