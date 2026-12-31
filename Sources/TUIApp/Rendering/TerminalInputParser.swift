//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalInputParser.swift
//
//  Created by Wade Tregaskis
//  License: MIT

/// Encapsulates the terminal input parser's mutually exclusive mode, wait
/// timestamp, and incremental sequence-walk cursor.
struct TerminalInputParser {
    enum Mode: Equatable {
        case normal
        case pasting(scanCursor: Int)
        case skipping(Terminal.AbandonedSequence)
        case deferredEscape(alt: Bool)
    }

    var mode: Mode = .normal
    var heldSince: UInt64?
    var sequenceWalk = (frontGeneration: -1, stoppedAt: 0)

    var isPasting: Bool {
        if case .pasting = mode { true } else { false }
    }

    var pasteScanCursor: Int {
        get { if case .pasting(let cursor) = mode { cursor } else { 0 } }
        set { if case .pasting = mode { mode = .pasting(scanCursor: newValue) } }
    }

    var abandonedSequence: Terminal.AbandonedSequence? {
        get { if case .skipping(let family) = mode { family } else { nil } }
        set {
            if let newValue {
                mode = .skipping(newValue)
            } else if case .skipping = mode {
                mode = .normal
            }
        }
    }

    mutating func beginPaste() {
        mode = .pasting(scanCursor: 0)
    }

    mutating func endPaste() {
        if case .pasting = mode { mode = .normal }
    }
}
