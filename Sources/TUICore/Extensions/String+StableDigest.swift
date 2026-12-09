//  🖥️ TUI — A Terminal UI framework for Swift
//  String+StableDigest.swift
//
//  A digest of a string that is the same in every run and on every platform,
//  for names that outlive one: a type's name in a view's path, a terminal
//  session's in a stored key.
//
//  Created by Wade Tregaskis
//  License: MIT

extension String {
    /// FNV-1a over the string's UTF-8, 64 bits, as sixteen hex digits.
    ///
    /// The same from run to run and platform to platform, as Swift's own
    /// `Hasher`, seeded per process, is not; and fixed in length, so whatever
    /// follows it in a key cannot run into it. Not a defence against anyone
    /// choosing a collision.
    package var stableDigest: String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in utf8 {
            hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01b3
        }
        let hex = String(hash, radix: 16)
        return String(repeating: "0", count: 16 - hex.count) + hex
    }
}
