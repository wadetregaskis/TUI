//  🖥️ TUI — A Terminal UI framework for Swift
//  FlushingMemo.swift
//
//  A bounded process-wide memo of a pure function: emptied when full.
//
//  Created by Wade Tregaskis
//  License: MIT

import Synchronization

/// A bounded process-wide memo of a pure function: emptied whole when it
/// reaches ``limit``.
///
/// Centralises the lock-and-cap pattern so no store path can skip the cap.
/// Every declaration still documents its own key (why it holds everything the
/// function reads), its bound (why that limit), and that it is emptied whole
/// when full.
@usableFromInline
package final class FlushingMemo<Key: Hashable & Sendable, Value: Sendable>: Sendable {
    /// Maximum entries kept before the table is emptied whole on the next store.
    @usableFromInline package let limit: Int

    @usableFromInline let storage: Mutex<[Key: Value]>

    @inlinable
    package init(limit: Int) {
        self.limit = limit
        self.storage = Mutex([:])
    }

    /// Returns the memoised value for `key`, or `nil` if not present.
    @inlinable
    package func lookup(_ key: Key) -> Value? {
        storage.withLock { $0[key] }
    }

    /// Stores `value` for `key`, emptying the table first when it has reached
    /// ``limit``.
    @inlinable
    package func store(_ value: Value, for key: Key) {
        storage.withLock { cache in
            if cache.count >= limit { cache.removeAll(keepingCapacity: true) }
            cache[key] = value
        }
    }

    /// Returns the memoised value for `key`, or computes it with `make` outside
    /// the lock, stores it under the cap, and returns it.
    @inlinable
    package func value(for key: Key, make: () -> Value) -> Value {
        if let hit = storage.withLock({ $0[key] }) { return hit }
        let answer = make()
        storage.withLock { cache in
            if cache.count >= limit { cache.removeAll(keepingCapacity: true) }
            cache[key] = answer
        }
        return answer
    }

    /// Number of entries currently kept, for cap tests.
    @inlinable
    package var count: Int {
        storage.withLock { $0.count }
    }
}
