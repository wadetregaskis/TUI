//  🖥️ TUI — A Terminal UI framework for Swift
//  RowIDLookup.swift
//
//  Shared row-by-id / row-by-key locator used by Table, List, and lazy stacks.
//
//  Created by Wade Tregaskis
//  License: MIT

/// Locates the first row index matching a target id or key using cheap exact
/// probes before falling back to a linear scan.
///
/// Probe order:
/// 1. Row `0` (O(1) head follow).
/// 2. `±64` ring around `origin` when provided (O(k) top-row hold / anchor rebind).
/// 3. Row `count - 1` (O(1) tail follow).
/// 4. O(1) integer direct (`index == id`) and offset (`index == id - firstID`) probes.
/// 5. O(log n) monotonic `Comparable` binary search (ascending or descending) when `count > 64`.
/// 6. Linear scan over `0..<count`.
///
/// Every probe confirms equality with `==` on the row it lands on and walks
/// backward over any consecutive equal run (e.g. multi-view `ForEach` rows) so
/// the first matching ordinal in the run is returned. Probes are exact for
/// unique row ids (and consecutive multi-view runs); unordered or non-monotonic
/// data falls through to the linear scan.
nonisolated package enum RowIDLookup {
    package static func findIndex<ID: Equatable>(
        of target: ID,
        count: Int,
        near origin: Int? = nil,
        idAt: (Int) -> ID?
    ) -> Int? {
        guard count > 0 else { return nil }

        // Nearby ring probe first when a caller supplies a hint (top-row hold,
        // anchor rebind) so a nearby match avoids touching row 0.
        if let origin,
            let found = findNearbyIndex(
                of: target, count: count, near: origin, returningEarliest: true, idAt: idAt)
        {
            return found
        }

        // Head probe: exact even with duplicate ids.
        if idAt(0) == target { return 0 }

        // Tail probe: O(1) tail-follow (`scrollTo(items.last?.id, anchor: .bottom)`).
        if count > 1, idAt(count - 1) == target {
            return earliestMatch(at: count - 1, matching: target, idAt: idAt)
        }

        // O(1) integer direct and offset probes (unwrapping `AnyHashable` when needed).
        if let intID = integerValue(of: target) {
            if intID > 0, intID < count, idAt(intID) == target {
                return earliestMatch(at: intID, matching: target, idAt: idAt)
            }
            if let first = idAt(0), let firstInt = integerValue(of: first) {
                let offset = intID &- firstInt
                if offset > 0, offset < count, idAt(offset) == target {
                    return earliestMatch(at: offset, matching: target, idAt: idAt)
                }
            }
        }

        // O(log n) monotonic `Comparable` binary search (ascending or descending).
        if count > 64, let comparable = unwrappedValue(of: target) as? any Comparable,
            let index = binarySearchIndex(of: comparable, count: count, idAt: idAt)
        {
            return index
        }

        // Linear fallback for unordered or non-Comparable ids.
        for index in 0..<count where idAt(index) == target {
            return index
        }
        return nil
    }

    /// Scans outward up to `radius` slots around `origin` (clamped to
    /// `0..<count`), checking `clamped - distance` before `clamped + distance`.
    ///
    /// When `returningEarliest` is `true`, walks backward over any consecutive
    /// equal run so the first matching ordinal is returned.
    package static func findNearbyIndex<ID: Equatable>(
        of target: ID,
        count: Int,
        near origin: Int,
        radius: Int = 64,
        returningEarliest: Bool = false,
        idAt: (Int) -> ID?
    ) -> Int? {
        guard count > 0, radius >= 0 else { return nil }
        let clamped = min(max(0, origin), count - 1)
        for distance in 0...radius {
            let before = clamped - distance
            if before >= 0, idAt(before) == target {
                return returningEarliest ? earliestMatch(at: before, matching: target, idAt: idAt) : before
            }
            if distance > 0 {
                let after = clamped + distance
                if after < count, idAt(after) == target {
                    return returningEarliest ? earliestMatch(at: after, matching: target, idAt: idAt) : after
                }
            }
        }
        return nil
    }

    private static func earliestMatch<ID: Equatable>(
        at index: Int, matching target: ID, idAt: (Int) -> ID?
    ) -> Int {
        var earliest = index
        while earliest > 0, idAt(earliest - 1) == target {
            earliest -= 1
        }
        return earliest
    }

    private static func unwrappedValue<ID>(of value: ID) -> Any {
        if let box = value as? AnyHashable { return box.base }
        return value
    }

    private static func integerValue<ID>(of value: ID) -> Int? {
        let raw = unwrappedValue(of: value)
        return (raw as? any BinaryInteger).flatMap { Int(exactly: $0) }
    }

    private static func binarySearchIndex<C: Comparable, ID: Equatable>(
        of target: C, count: Int, idAt: (Int) -> ID?
    ) -> Int? {
        guard let first = idAt(0).flatMap({ unwrappedValue(of: $0) as? C }),
            let last = idAt(count - 1).flatMap({ unwrappedValue(of: $0) as? C }),
            first != last
        else {
            return nil
        }
        let ascending = first < last
        var low = 0
        var high = count - 1
        while low <= high {
            let mid = low + (high - low) / 2
            guard let midID = idAt(mid).flatMap({ unwrappedValue(of: $0) as? C }) else { return nil }
            if midID == target {
                var earliest = mid
                while earliest > 0,
                    idAt(earliest - 1).flatMap({ unwrappedValue(of: $0) as? C }) == target
                {
                    earliest -= 1
                }
                return earliest
            }
            if ascending ? (midID < target) : (midID > target) {
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return nil
    }
}
