//  🖥️ TUI — A Terminal UI framework for Swift
//  InlineMarkdownAttributeCommentTests.swift
//
//  Verifies InlineMarkdown attribute parsing rejects unterminated block
//  comments.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIStrings

@MainActor
@Suite("InlineMarkdown attribute block comments")
struct InlineMarkdownAttributeCommentTests {
    @Test("InlineMarkdown attribute lists reject unterminated block comments")
    func inlineMarkdownRejectsUnterminatedBlockComment() {
        let spans = InlineMarkdown.parse("^[hello](dim: true /* unclosed)")
        let hasAttributes = spans.contains { !$0.attributes.isEmpty }
        #expect(!hasAttributes, "unterminated /* comment must reject attributes, got: \(spans)")
    }
}
