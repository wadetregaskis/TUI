//  🖥️ TUI — A Terminal UI framework for Swift
//  FindMatchesInPlaceTests.swift
//
//  The find bar's cache adds to its matches, and moves them through an edit,
//  in the array it has, not a copy of it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUITextInput

@MainActor
@Suite("The find bar's matches, changed in place")
struct FindMatchesInPlaceTests {
    /// Where the cache's array of matches is.
    private func place(_ cache: FindMatchCache) -> UInt? {
        guard case .array(let matches)? = cache.current?.matches else { return nil }
        return matches.withUnsafeBufferPointer { UInt(bitPattern: $0.baseAddress) }
    }

    @Test("An edit moves the matches in their own array, the editor's marks letting go of it first")
    func carriedInPlace() throws {
        let box = FindMatchSetTests.Box(String(repeating: "one two one\n", count: 200))
        let context = makeRenderContext(width: 20, height: 5)
        _ = renderToBuffer(TextEditor(text: box.binding).frame(width: 20, height: 5), context: context)
        let handler = try #require(
            context.environment.focusManager?.activeSection?.focusables.compactMap { $0 as? TextEditorHandler }.first)
        let cache = FindMatchCache()
        handler.findCache = cache
        handler.noteMarks(
            app: nil, find: cache.matches(of: "one", options: FindOptions(), in: box.value), environment: context.environment)
        let (before, identity) = (try #require(place(cache)), cache.current?.identity)
        handler.replace([4..<7], with: "2")
        #expect(place(cache) == before, "the matches were copied")
        #expect(cache.current?.identity !== identity, "a changed set is another set")
        #expect(cache.current?.utf8 == FindMatchSet(query: "one", options: FindOptions(), text: box.value).utf8)
        #expect(handler.findColumns(ofLine: 0) == [0..<3, 6..<9] as [Range<Int>])
        #expect(cache.searches == 1)
    }

    @Test("With the bar up and drawn, a key moves the matches in their own array")
    func inPlaceUnderTheBar() throws {
        let box = FindMatchSetTests.Box(String(repeating: "one two one\n", count: 200))
        let harness = InputChainHarness(width: 50, height: 12)
        func view() -> some View { TextEditor(text: box.binding).findNavigator(isPresented: .constant(true)) }
        harness.frame(view())
        harness.frame(view())
        for character in "one" {
            harness.press(KeyEvent(character: character))
            harness.frame(view())
        }
        let handler = try #require(
            harness.focusManager.activeSection?.focusables.compactMap { $0 as? TextEditorHandler }.first)
        let cache = try #require(handler.findCache)
        handler.selectionAnchor = nil
        handler.moveCursor(toLine: 100, column: 5)
        for round in 0..<4 {
            harness.frame(view())
            let before = try #require(place(cache))
            _ = handler.handleKeyEvent(KeyEvent(key: .character("x")))
            #expect(place(cache) == before, "the matches were copied at key \(round)")
        }
        harness.frame(view())
        #expect(cache.current?.utf8 == FindMatchSet(query: "one", options: FindOptions(), text: box.value).utf8)
    }

    @Test("A set someone else holds is left as it was")
    func copiedWhereShared() {
        let text = String(repeating: "ab ab\n", count: 50)
        let cache = FindMatchCache()
        FindMatchCache.$bytesPerSlice.withValue(60) {
            let held = cache.matches(of: "ab", options: FindOptions(), in: text)
            let (matches, searched) = (held.utf8, held.searched)
            #expect(!cache.searchMore())
            #expect(held.utf8 == matches)
            #expect(held.searched == searched)
            #expect((cache.current?.count ?? 0) > matches.count)
            #expect(cache.current?.identity !== held.identity)
            while !cache.searchMore() {}
            #expect(cache.current?.utf8 == FindMatchSet(query: "ab", options: FindOptions(), text: text).utf8)
        }
    }
}
