//  🖥️ TUI — A Terminal UI framework for Swift
//  ItemListHandler+RowLookup.swift
//
//  Created by Wade Tregaskis
//  License: MIT

extension ItemListHandler {
    /// The index of the row whose id equals `id`, or `nil`.
    ///
    /// Checks the last resolved row hint first, then O(1) integer direct/offset
    /// probes, then an O(log n) binary-search probe when `SelectionValue` is
    /// `Comparable` and `count > 64` (ascending or descending), falling back to
    /// a linear scan when rows are not ordered by id.
    package func findRowIndex(
        of id: SelectionValue, count: Int, idAt: (Int) -> SelectionValue?
    ) -> Int? {
        guard count > 0 else { return nil }
        if let cached = lastFoundRow, cached.id == id, cached.index >= 0, cached.index < count,
            idAt(cached.index) == id
        {
            return cached.index
        }
        guard let found = Self.findRowIndex(of: id, count: count, idAt: idAt) else { return nil }
        lastFoundRow = (id, found)
        return found
    }

    /// Stateless O(1) integer / O(log n) monotonic `Comparable` / linear fallback
    /// row lookup, usable even when no `ItemListHandler` is in scope.
    package static func findRowIndex(
        of id: SelectionValue, count: Int, idAt: (Int) -> SelectionValue?
    ) -> Int? {
        guard count > 0 else { return nil }
        if let intID = (id as? any BinaryInteger).flatMap({ Int(exactly: $0) }) {
            if intID >= 0, intID < count, idAt(intID) == id {
                return intID
            }
            if let firstInt = (idAt(0) as? any BinaryInteger).flatMap({ Int(exactly: $0) }) {
                let offset = intID &- firstInt
                if offset >= 0, offset < count, idAt(offset) == id {
                    return offset
                }
            }
        }
        if count > 64, let comparable = id as? any Comparable,
            let index = binarySearchIndex(of: comparable, count: count, idAt: idAt)
        {
            return index
        }
        for index in 0..<count where idAt(index) == id {
            return index
        }
        return nil
    }

    private static func binarySearchIndex<ID: Comparable>(
        of target: ID, count: Int, idAt: (Int) -> SelectionValue?
    ) -> Int? {
        guard let first = idAt(0) as? ID, let last = idAt(count - 1) as? ID, first != last else {
            return nil
        }
        let ascending = first < last
        var low = 0
        var high = count - 1
        while low <= high {
            let mid = low + (high - low) / 2
            guard let midID = idAt(mid) as? ID else { return nil }
            if midID == target {
                var earliest = mid
                while earliest > 0, (idAt(earliest - 1) as? ID) == target { earliest -= 1 }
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
