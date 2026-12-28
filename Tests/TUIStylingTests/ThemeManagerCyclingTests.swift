//  🖥️ TUI — A Terminal UI framework for Swift
//  ThemeManagerCyclingTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Testing

@testable import TUIStyling

@MainActor
@Suite("ThemeManager Cycling Tests")
struct ThemeManagerCyclingTests {

    /// An item to choose, told from another of the same identifier by its mark.
    private struct TestItem: Sendable {
        let id: String
        var mark = 0
    }

    /// Creates a ThemeManager with the given number of TestItems.
    private func makeManager(count: Int = 3) -> ThemeManager<TestItem> {
        let items = (0..<count).map { TestItem(id: "item-\($0)") }
        return ThemeManager(items: items, id: { $0.id })
    }

    @Test("ThemeManager starts at first item")
    func startsAtFirst() {
        let manager = makeManager()
        #expect(manager.current.id == "item-0")
    }

    @Test("cycleNext advances to next item")
    func cycleNextAdvances() {
        let manager = makeManager()
        manager.cycleNext()
        #expect(manager.current.id == "item-1")
    }

    @Test("cycleNext wraps around")
    func cycleNextWraps() {
        let manager = makeManager(count: 3)
        manager.cycleNext()
        manager.cycleNext()
        manager.cycleNext()
        #expect(manager.current.id == "item-0")
    }

    @Test("cyclePrevious goes to previous item")
    func cyclePreviousGoesBack() {
        let manager = makeManager()
        manager.cycleNext()
        manager.cycleNext()
        manager.cyclePrevious()
        #expect(manager.current.id == "item-1")
    }

    @Test("cyclePrevious wraps around to last")
    func cyclePreviousWraps() {
        let manager = makeManager(count: 3)
        manager.cyclePrevious()
        #expect(manager.current.id == "item-2")
    }

    @Test("setCurrent selects item by ID")
    func setCurrentById() {
        let manager = makeManager()
        let target = TestItem(id: "item-2")
        manager.setCurrent(target)
        #expect(manager.current.id == "item-2")
    }

    // Until 2026-12-28 an item that was not in the list was ignored, so an app
    // could not choose a palette of its own.
    @Test("An item that is not in the list can be chosen, and the list keeps its place")
    func setCurrentOutsideTheList() {
        let manager = makeManager()
        manager.cycleNext()  // now at item-1
        manager.setCurrent(TestItem(id: "own"))
        #expect(manager.current.id == "own")
        manager.cycleNext()
        #expect(manager.current.id == "item-2", "on from the last of the list's own")

        manager.setCurrent(TestItem(id: "own"))
        manager.cyclePrevious()
        #expect(manager.current.id == "item-1")
    }

    @Test("An item under the identifier of one in the list is the one given, and takes its place")
    func setCurrentUnderAKnownIdentifier() {
        let manager = makeManager()
        manager.setCurrent(TestItem(id: "item-1", mark: 7))
        #expect(manager.current.mark == 7)
        manager.cycleNext()
        #expect(manager.current.id == "item-2")
        manager.cyclePrevious()
        #expect(manager.current.mark == 0, "the list's own")
    }

    @Test("Choosing by identifier chooses the list's item, and nothing for one it does not have")
    func setCurrentByIdentifier() {
        let manager = makeManager()
        manager.setCurrent(id: "item-2")
        #expect(manager.currentID == "item-2")
        manager.setCurrent(id: "unknown")
        #expect(manager.currentID == "item-2")
    }

    @Test("Every choice asks for a frame")
    func choicesAskForAFrame() {
        final class Frames: @unchecked Sendable { var asked = 0 }
        let frames = Frames()
        let manager = ThemeManager(items: [TestItem(id: "a")], id: { $0.id }, renderTrigger: { frames.asked += 1 })
        manager.cycleNext()
        manager.cyclePrevious()
        manager.setCurrent(TestItem(id: "own"))
        manager.setCurrent(id: "a")
        #expect(frames.asked == 4)
    }

    @Test("A manager of palettes, and one of appearances, go by the item's own identifier")
    func managersOfEachKind() {
        let palettes = ThemeManager(items: [SystemPalette(.green), SystemPalette(.amber)] as [any Palette])
        palettes.setCurrent(id: "amber")
        #expect(palettes.current.id == "amber")
        let appearances = ThemeManager(items: [Appearance.line, .heavy])
        appearances.setCurrent(.heavy)
        #expect(appearances.current == .heavy)
    }
}
