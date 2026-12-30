//  🖥️ TUI — A Terminal UI framework for Swift
//  SGRState+Resets.swift
//
//  Where an SGR sequence resets, read as `SGRState` reads it: one rule for
//  every walk that has to find a reset without folding the whole state.
//
//  Created by Wade Tregaskis
//  License: MIT

extension SGRState {

    /// Where the parameters that follow the LAST SGR 0 in an SGR sequence begin,
    /// or `nil` when it holds no reset.
    ///
    /// `parameters` is what lies between `ESC[` and the final `m`. A parameter is
    /// SGR 0 exactly where ``apply(_:)`` reads one: empty (`ESC[m`, the first slot
    /// of `ESC[;1m`, a trailing `;`) or every digit a zero (`0`, `00`), and only
    /// at a parameter's own start, so the `0` of `38;5;0` — a colour's index, in
    /// the semicolon form whose arguments are parameters of their own — is never
    /// read as one. The span of such a colour is ``apply(_:)``'s too: `5` takes
    /// one argument, `2` three, and anything else none.
    ///
    /// The terminal applies the parameters in order, so everything before the
    /// last reset is undone by it: the sequence is a reset, then the parameters
    /// from the returned offset. Before this, the walks that put a fill back
    /// after a reset matched the literal `ESC[0m` (and the collapsed `ESC[0;`),
    /// and git's and grep's `ESC[m` went by unseen.
    ///
    /// - Parameter parameters: The bytes between `ESC[` and `m`.
    /// - Returns: The offset just past the last reset parameter and the `;`
    ///   after it (`parameters.count` when nothing follows it), or `nil` for a
    ///   sequence with no reset in it.
    package static func endOfLastReset(inParameters parameters: UnsafeBufferPointer<UInt8>) -> Int? {
        let count = parameters.count
        var found: Int?
        unsafe forEachParameter(in: parameters) { parameter, range in
            if case .code(0) = parameter {
                found = range.upperBound == count ? count : range.upperBound + 1
            }
            return true
        }
        return found
    }

    /// The parameters an SGR sequence states after its last reset — empty when
    /// nothing follows it — or `nil` when `sequence` is not an SGR sequence
    /// holding a reset. `endOfLastReset(inParameters:)` for a whole sequence,
    /// for the walks that fold sequences into states rather than copy bytes.
    ///
    /// - Parameter sequence: An escape, `ESC [ … m`.
    package static func parametersAfterReset(in sequence: String) -> String? {
        func read(_ bytes: UnsafeBufferPointer<UInt8>) -> String? {
            guard bytes.count >= 3, unsafe bytes[0] == 0x1B, unsafe bytes[1] == 0x5B,
                unsafe bytes[bytes.count - 1] == 0x6D
            else { return nil }
            let parameters = unsafe UnsafeBufferPointer(rebasing: bytes[2..<(bytes.count - 1)])
            guard let after = unsafe endOfLastReset(inParameters: parameters) else { return nil }
            guard after < parameters.count else { return "" }
            return unsafe String.utf8Decoded(UnsafeBufferPointer(rebasing: parameters[after...]))
        }
        return unsafe sequence.withUTF8Buffer { unsafe read($0) }
    }
}
