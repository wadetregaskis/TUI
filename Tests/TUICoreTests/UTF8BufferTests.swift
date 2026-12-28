//  🖥️ TUI — A Terminal UI framework for Swift
//  UTF8BufferTests.swift
//
//  A byte-level scan gets its bytes through `String.withUTF8Buffer`, which has
//  to hand over the same bytes for a string whose storage is not contiguous (a
//  lazily bridged `NSString`) as for a native one, so the scans above it have
//  one answer for both.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUICore

@Suite("A string's UTF-8 as a buffer")
struct UTF8BufferTests {
    /// Texts a scan meets: plain, styled, wide, combining, empty.
    private static let texts = [
        "", "plain", "\u{1B}[1;31mbold red\u{1B}[0m tail", "\u{1B}[38;2;1;2;3mdirect", "日本語 and café",
        "e\u{301}\u{1B}[m", String(repeating: "long enough not to be a small string ", count: 4),
    ]

    /// `text` as a string bridged from an `NSString` of UTF-16, which has no contiguous UTF-8 on Apple
    /// platforms; elsewhere, where there is no such bridge, a copy made from its characters.
    private func bridged(_ text: String) -> String {
        #if canImport(Darwin)
            // From UTF-16 data, so no pointer is handed over here.
            guard let data = text.data(using: .utf16),
                let bridged = NSString(data: data, encoding: String.Encoding.utf16.rawValue)
            else { return text }
            return bridged as String
        #else
            return String(Array(text))
        #endif
    }

    @Test("The bytes are the string's, contiguous storage or not", arguments: texts)
    func sameBytes(text: String) {
        let native = unsafe text.withUTF8Buffer { unsafe Array($0) }
        let other = unsafe bridged(text).withUTF8Buffer { unsafe Array($0) }
        #expect(native == Array(text.utf8))
        #expect(other == Array(text.utf8))
    }

    #if canImport(Darwin)
        @Test("The bridged strings of this suite are ones with no contiguous storage")
        func bridgedIsNotContiguous() {
            let other = bridged("日本語 and café, long enough not to be a small string")
            #expect(other.utf8.withContiguousStorageIfAvailable { _ in true } == nil)
        }
    #endif

    @Test("The scans that read through it answer alike for a bridged string", arguments: texts)
    func scansAgree(text: String) {
        let other = bridged(text)
        #expect(other.strippedLength == text.strippedLength)
        #expect(other.leavesSGROpen == text.leavesSGROpen)
        #expect(String.isSGRReset(other) == String.isSGRReset(text))
        var native = SGRState()
        var viaBridge = SGRState()
        native.apply(text)
        viaBridge.apply(other)
        #expect(native == viaBridge)
    }
}
