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

    /// Calls `body` with this string's UTF-8 and returns what it returns: in place where the string's storage
    /// is contiguous, as a native string's is, and from a copy where it is not (a lazily bridged `NSString`).
    ///
    /// The one way a byte-level scan gets its bytes, so that it has one answer for every string, and no second
    /// piece of code for the string that is not contiguous.
    ///
    /// A call is marked `unsafe`, as one of `withUnsafeBufferPointer` is: the buffer is valid for exactly the
    /// call of `body`. (Swift 6.4 asks for the mark at the call and for none in here.)
    @inlinable
    package func withUTF8Buffer<Result>(_ body: (UnsafeBufferPointer<UInt8>) throws -> Result) rethrows -> Result {
        if let result = try utf8.withContiguousStorageIfAvailable(body) { return result }
        return try Array(utf8).withUnsafeBufferPointer(body)
    }
}
