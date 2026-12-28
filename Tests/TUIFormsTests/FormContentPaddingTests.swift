//  🖥️ TUI — A Terminal UI framework for Swift
//  FormContentPaddingTests.swift
//
//  A form asks whether content it cannot compare by value is what it was last
//  pass. The answer reads the bytes every value defines, never the padding
//  between fields, which nothing writes.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIForms
import TUIFoundation
@testable import TUIView

@MainActor
@Suite("A form's uncomparable content is compared without its padding")
struct FormContentPaddingTests {
    /// A flag, seven bytes of padding, then a closure.
    private struct Padded: View {
        var flag: Bool
        var action: () -> Void

        var body: some View { Text("row") }
    }

    @Test("Two values equal in every field match, whatever their padding holds")
    func paddingIsNotRead() {
        let action: () -> Void = {}
        let first = Padded(flag: true, action: action)
        var second = first
        withUnsafeMutableBytes(of: &second) { bytes in
            for offset in 1..<MemoryLayout<Int>.size { unsafe bytes[offset] = 0xA5 }
        }
        #expect(second.flag)
        #expect(_FormLayout<Padded>.definedBytesMatch(first, second, plans: ValueHashPlans()))
    }

    @Test("A field that differs does not match")
    func aFieldThatDiffers() {
        let action: () -> Void = {}
        let first = Padded(flag: true, action: action)
        #expect(
            !_FormLayout<Padded>.definedBytesMatch(first, Padded(flag: false, action: action), plans: ValueHashPlans()))
        #expect(_FormLayout<Padded>.definedBytesMatch(first, first, plans: ValueHashPlans()))
    }
}
