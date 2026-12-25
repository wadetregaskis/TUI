//  🖥️ TUI — A Terminal UI framework for Swift
//  String+UTF8Decoded.swift
//
//  Centralises UTF-8 byte decoding for byte buffers and slices that do not
//  carry Foundation `Data`.
//
//  Created by Wade Tregaskis
//  License: MIT

extension String {
    /// Decodes a collection of UTF-8 code units into a `String`, replacing any
    /// ill-formed subsequences with U+FFFD.
    ///
    /// Centralises `String(decoding:as: UTF8.self)` so callers operating on
    /// `[UInt8]`, slices, or `UnsafeBufferPointer<UInt8>` do not repeat
    /// SwiftLint's `optional_data_string_conversion` suppression.
    @inlinable
    package static func utf8Decoded<Bytes: Collection>(_ bytes: Bytes) -> String where Bytes.Element == UInt8 {
        // swiftlint:disable:next optional_data_string_conversion
        String(decoding: bytes, as: UTF8.self)
    }
}
