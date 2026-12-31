//  🖥️ TUI — A Terminal UI framework for Swift
//  FocusManagerPresentedSectionTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation

@MainActor
@Suite("FocusManager presented section activation")
struct FocusManagerPresentedSectionTests {
    @Test("Outer modal does not steal focus from a sibling modal opened over a child focusSection")
    func outerModalDoesNotStealFromSiblingOverChildSection() {
        let manager = FocusManager()

        // Frame 1: outer modal A is active, with non-modal child section S drawn inside A.
        manager.beginRenderPass()
        manager.registerSection(id: "A")
        manager.markSectionModal(id: "A")
        manager.activatePresentedSection(id: "A")
        manager.beginPresentedContent(sectionID: "A")
        manager.registerSection(id: "S")
        manager.endPresentedContent()
        manager.endRenderPass()

        // Frame 2: focus moves into child section S, then sibling modal B opens over S.
        manager.beginRenderPass()
        manager.registerSection(id: "A")
        manager.markSectionModal(id: "A")
        manager.beginPresentedContent(sectionID: "A")
        manager.registerSection(id: "S")
        manager.endPresentedContent()
        manager.activateSection(id: "S")
        manager.registerSection(id: "B")
        manager.markSectionModal(id: "B")
        manager.activatePresentedSection(id: "B")
        manager.endRenderPass()
        #expect(manager.activeSectionIdentifier == "B")

        // Frame 3: outer modal A renders first and calls activatePresentedSection(id: "A").
        // It must yield to B (whose revert chain passes through S, drawn inside A).
        manager.beginRenderPass()
        manager.registerSection(id: "A")
        manager.markSectionModal(id: "A")
        manager.activatePresentedSection(id: "A")
        #expect(manager.activeSectionIdentifier == "B", "outer modal A stole focus back from B")
        manager.beginPresentedContent(sectionID: "A")
        manager.registerSection(id: "S")
        manager.endPresentedContent()
        manager.registerSection(id: "B")
        manager.markSectionModal(id: "B")
        manager.activatePresentedSection(id: "B")
        manager.endRenderPass()
        #expect(manager.activeSectionIdentifier == "B")
    }
}
