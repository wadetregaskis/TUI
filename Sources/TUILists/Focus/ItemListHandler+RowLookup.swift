//  🖥️ TUI — A Terminal UI framework for Swift
//  ItemListHandler+RowLookup.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIView

extension ItemListHandler {
    /// The index of the row whose id equals `id`, or `nil`.
    ///
    /// Checks the last resolved row hint first, then delegates to
    /// ``RowIDLookup/findIndex(of:count:near:idAt:)`` (head/tail, O(1) integer
    /// direct/offset, O(log n) monotonic `Comparable` binary search, linear
    /// fallback).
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

    /// Stateless O(1) head/tail/integer, O(log n) monotonic `Comparable`, and
    /// linear fallback row lookup, usable even when no `ItemListHandler` is in
    /// scope.
    package static func findRowIndex(
        of id: SelectionValue, count: Int, idAt: (Int) -> SelectionValue?
    ) -> Int? {
        RowIDLookup.findIndex(of: id, count: count, idAt: idAt)
    }
}
