//  🖥️ TUI — A Terminal UI framework for Swift
//  ExchangeReads.swift
//
//  Created by Wade Tregaskis
//  License: MIT

// MARK: - What an exchange read, and when

/// The bytes a startup exchange read (`Terminal.fencedExchange(request:timeout:sawFence:)`),
/// and when each read of them arrived.
///
/// An exchange holds what it reads until it ends, and only then hands the
/// keystrokes among it to the input parser, all at once. The parser tells the
/// Escape key from the Option prefix of the key after it by the pause after a
/// lone `ESC` (`Terminal.bareEscWaitNanos`), and a hand-back has no pauses:
/// Escape and, half a second later, ⌃Q, both typed while the terminal was being
/// asked its colours, reached the parser side by side and were read as one
/// chord, ⌥⌃Q, so the app did not quit. A terminal that answers no question
/// holds the keyboard for two seconds at startup, every exchange running to its
/// timeout; one that answers takes a round trip each, which over a slow link is
/// long enough to type in.
///
/// So the exchange settles each lone `ESC` it read as the parser would have,
/// from when the reads arrived, and spells one that was the Escape key so that
/// no pause is needed to read it (``escapeKey``).
@MainActor
struct ExchangeReads {
    /// Everything read, in arrival order.
    private(set) var bytes: [UInt8] = []

    /// Where each read begins in ``bytes``, and when it arrived, on the
    /// parser's clock (`Terminal.nowNanos`).
    private var reads: [(start: Int, arrival: UInt64)] = []

    /// The Escape key as the kitty keyboard protocol spells it, `CSI 27 u`:
    /// a spelling no pause is needed to read, which the input parser reads as
    /// the Escape key whether or not the protocol is on
    /// (`KeyEvent.parseModifiedOtherKey(_:)`). Not a reply to any startup
    /// question: the protocol's answer is `CSI ? flags u`.
    static let escapeKey: [UInt8] = [0x1B, 0x5B, 0x32, 0x37, 0x75]  // ESC [ 2 7 u

    /// Adds a read that arrived at `arrival`.
    mutating func append(_ read: ArraySlice<UInt8>, arrivedAt arrival: UInt64) {
        guard !read.isEmpty else { return }
        reads.append((start: bytes.count, arrival: arrival))
        bytes.append(contentsOf: read)
    }

    /// How much longer, at `now`, the lone `ESC` that ends ``bytes`` has to
    /// wait before it is the Escape key, or `nil` if none ends them or its wait
    /// has run out.
    ///
    /// The exchange waits that long for more before it ends, so it never hands
    /// over an `ESC` whose meaning a later read would settle: the next
    /// exchange, or the run loop, would read what came next straight after it.
    func waitLeft(forTrailingEscapeAt now: UInt64) -> UInt64? {
        guard let last = TerminalQueryReplies.loneEscapes(in: bytes).last, last.index == bytes.count - 1 else {
            return nil
        }
        let waited = now &- arrival(of: last.index)
        return waited < Terminal.bareEscWaitNanos ? Terminal.bareEscWaitNanos - waited : nil
    }

    /// ``bytes``, each lone `ESC` that was the Escape key spelt as
    /// ``escapeKey``, for an exchange that ended at `end`.
    func settlingEscapes(endedAt end: UInt64) -> [UInt8] {
        var settled = bytes
        for lone in TerminalQueryReplies.loneEscapes(in: bytes).reversed()
        where isEscapeKey(at: lone.index, sequenceAfterItEnds: lone.followingSequenceEnd, exchangeEnded: end) {
            settled.replaceSubrange(lone.index...lone.index, with: Self.escapeKey)
        }
        return settled
    }

    /// Whether the lone `ESC` at `index` was the Escape key, as the parser
    /// reads one:
    ///
    /// - before a sequence that is not a key (a reply, the fence, a report),
    ///   which it cannot be the Option prefix of;
    /// - or with nothing after it for the parser's wait, unless what then
    ///   arrives continues it into a sequence (`[`, `O`, a reply's introducer),
    ///   whose rest a slow link held back.
    ///
    /// Bytes that arrived in one read with it are not apart: `ESC a` is ⌥A.
    private func isEscapeKey(at index: Int, sequenceAfterItEnds sequenceEnd: Int?, exchangeEnded end: UInt64) -> Bool {
        let next = index + 1
        if let sequenceEnd, !Terminal.takesMetaPrefix(Array(bytes[next..<sequenceEnd])) { return true }
        let escapeArrival = arrival(of: index)
        guard next < bytes.count else { return end &- escapeArrival >= Terminal.bareEscWaitNanos }
        guard let following = reads.first(where: { $0.start == next }) else { return false }
        return following.arrival &- escapeArrival >= Terminal.bareEscWaitNanos
            && !Terminal.continuesEscapeSequence(bytes[next])
    }

    /// When the read that brought the byte at `index` arrived.
    private func arrival(of index: Int) -> UInt64 {
        reads.last(where: { $0.start <= index })?.arrival ?? 0
    }
}
