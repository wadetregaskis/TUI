//  🖥️ TUI — A Terminal UI framework for Swift
//  PureRowBuilder.swift
//
//  A memoised row's builder that captures nothing, named by its function: what
//  lets a re-check after a parent's write serve a row built from the same key
//  without building it again to compare it (CHAT-SHAPES-2).
//
//  Created by Wade Tregaskis
//  License: MIT

/// A row builder that captures nothing, by its function: a re-check of a
/// suspect row (Option C) built by one from a source equal to its key knows
/// the row it would build without building it.
///
/// A `ForEach` row is `content(element)`, and the value memo serves it by its
/// element (`_MemoizedRow`). After a parent's write the row is a suspect, and
/// its re-check built the row again from its builder and compared it, part by
/// part, with the row it was drawn from — because the builder may have captured
/// what the parent wrote (a body's `self`, a model), and a key that is only the
/// element cannot see that. A builder that captures nothing has nothing to see:
/// its closure context is empty, so what it builds is a function of its
/// argument alone, and the same function given an equal argument builds an
/// equal row. That is the memo's own premise — a row is a pure function of its
/// element — with the one known hole (captured data, see `_MemoizedRow`)
/// closed by the builder's empty context rather than by a comparison.
///
/// What it does NOT rule out is a builder that reads shared state no capture
/// shows: an `@Observable` object held in a global. Such a read arms the
/// build's observation scope, which teaches the cache that rows of the key's
/// type read (`RenderCache.readingTypes`), and a re-check of a row of a type
/// that reads always builds and compares (`RenderCache.recheckRow`). A global
/// that is not observed is a value no memo can see change at all, and the
/// rebuild only ever caught it by accident of a parent's write.
///
/// Named by the function's address, which is the same for every closure made
/// from one literal: `app-shapes/chat-eager`'s bubbles are built by
/// `{ message in HStack { … } }`, made afresh each time the page's body runs,
/// and the same function every time. A closure that captures anything — the
/// common `{ item in Row(item, model: model) }` — has a context, and is never
/// one of these: its rows are built and compared as before.
package struct PureRowBuilder: Equatable {
    /// The builder's function.
    private let function: UInt

    /// `build`'s function, when its context is empty; `nil` when it captures
    /// anything (or is not laid out as a closure's two words).
    package init?<Source, Row>(_ build: @escaping (Source) -> Row) {
        guard MemoryLayout<(Source) -> Row>.size == 2 * MemoryLayout<UInt>.size else { return nil }
        let (function, context) = withUnsafeBytes(of: build) { bytes in
            unsafe (bytes.load(as: UInt.self), bytes.load(fromByteOffset: MemoryLayout<UInt>.size, as: UInt.self))
        }
        guard context == 0 else { return nil }
        self.function = function
    }
}
