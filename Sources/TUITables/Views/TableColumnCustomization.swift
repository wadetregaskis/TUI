//  🖥️ TUI — A Terminal UI framework for Swift
//  TableColumnCustomization.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

// MARK: - TableColumnCustomization

// Decisions B-D4T-7: every column of every macOS table resizes (measured).
/// What the user has done to a table's columns: hidden, shown, moved or
/// resized them.
///
/// Bind a table to one with a `columnCustomization:` initialiser, and give the
/// columns that may be customised a ``TableColumnContent/customizationID(_:)``.
/// The value records what has been changed and nothing else: a column's
/// visibility reads `.automatic` until something sets it, and then the
/// column follows what was set rather than its
/// ``TableColumnContent/defaultVisibility(_:)``.
///
/// ```swift
/// @State private var columnCustomization = TableColumnCustomization<BugReport>()
///
/// Table(reports, columnCustomization: $columnCustomization) {
///     TableColumn("Title", value: \.title)
///         .customizationID("title")
///     TableColumn("Reporter", value: \.reporter)
///         .customizationID("reporter")
///         .defaultVisibility(.hidden)
/// }
/// ```
///
/// It is `Codable`, so it can be persisted as is. The encoding is TUI's own
/// — a column's stated visibility and width by identifier, and an order when
/// one has been set — not SwiftUI's, which is private.
///
/// The user changes it as they would a SwiftUI table's: a right-click (or
/// Ctrl-click) on the header opens a menu that hides or shows a column;
/// dragging a header moves its column; dragging the gap after a column's
/// header resizes it, within its bounds — and the width it is given is kept
/// here, as SwiftUI keeps it. From the keyboard, **Ctrl-K** on the focused
/// table picks a column (←/→ choose another): `<` and `>` move it, `-` and
/// `+` resize it, Return opens the menu on it, Escape lets it go. Only a
/// column with a ``TableColumnContent/customizationID(_:)`` is moved, hidden
/// or shown, and a column's ``TableColumnContent/disabledCustomizationBehavior(_:)``
/// takes away the gestures it names.
///
/// Resizing needs neither a binding nor an identifier, matching macOS, where
/// every column of every table resizes: a width given to a column this records
/// nothing for — a column with no identifier, or any column of a table bound
/// to none — is kept by the table itself, for as long as it is shown, by the
/// column's identifier, or by its place in the table's column closure.
public struct TableColumnCustomization<RowValue: Identifiable>: Equatable, Sendable, Codable {
    /// Each customisable column's stated visibility, by identifier. A column
    /// with no entry is `.automatic`.
    private var visibilities: [String: Visibility] = [:]

    /// The order of the customisable columns, by identifier, once something
    /// has reordered them; `nil` while they keep their declared order.
    private var order: [String]?

    /// Each resized column's width, in cells, by identifier. A column with no
    /// entry is as wide as its declaration makes it.
    private var widths: [String: Int] = [:]

    /// Makes a customisation that records no changes.
    ///
    /// An empty customisation changes no column: each is visible or hidden as
    /// its `defaultVisibility(_:)` says, in the order it was declared.
    public init() {}

    /// Whether the column named `id` was shown or hidden.
    ///
    /// A column takes its name from
    /// ``TableColumnContent/customizationID(_:)``.
    ///
    /// Reads `.automatic` for a column nothing has set, whatever its default
    /// visibility. Setting `.automatic` forgets what was set before.
    public subscript(visibility id: String) -> Visibility {
        get { visibilities[id] ?? .automatic }
        set { visibilities[id] = newValue == .automatic ? nil : newValue }
    }

    /// Puts the columns back in the order they were declared in, and leaves
    /// which are shown as it is.
    public mutating func resetOrder() {
        order = nil
    }

    // MARK: What the gestures change

    /// The width the column identified by `id` was resized to, in cells, or
    /// `nil` when it keeps its declared width. Setting `nil` forgets it.
    ///
    /// Not public: SwiftUI's customisation keeps a resized width too, and says
    /// nothing about it in its API — it travels in the encoding.
    subscript(width id: String) -> Int? {
        get { widths[id] }
        set { widths[id] = newValue.map { max(1, $0.heldToStatedLength) } }
    }

    /// Moves the column identified by `id` to the place `target` holds, the
    /// columns between them shifting one place toward where it came from —
    /// what dropping a dragged header on another does.
    ///
    /// The columns of a group share one identifier, and move together: all of
    /// `id`'s go past all of `target`'s.
    ///
    /// - Parameter declared: The identifiers of the table's customisable
    ///   columns, in declaration order: what an order is laid over.
    mutating func move(_ id: String, toPlaceOf target: String, declared: [String]) {
        var current = currentOrder(declared: declared)
        guard id != target, let from = current.firstIndex(of: id), let to = current.firstIndex(of: target)
        else { return }
        let moved = current.filter { $0 == id }
        current.removeAll { $0 == id }
        // What `target` holds is still there, `id` being another.
        let place = from < to ? current.lastIndex(of: target).map { $0 + 1 } : current.firstIndex(of: target)
        current.insert(contentsOf: moved, at: place!)
        order = current
    }

    /// The customisable columns' order as it stands: the columns the stated
    /// order names take the places such columns were declared in, in the
    /// stated order, and a declared column it does not name keeps the place
    /// it was declared in. Any it names that is no longer declared is left
    /// out.
    ///
    /// A column the order does not name is one declared since the order was
    /// saved. Put after the others here, while the table drew it in its own
    /// place, a move started from an order that was not the one on screen:
    /// the column moved one place went to the end.
    ///
    /// An order that names every declared column is the order, as stated.
    func currentOrder(declared: [String]) -> [String] {
        guard let order else { return declared }
        var declaredCount: [String: Int] = [:]
        for id in declared { declaredCount[id, default: 0] += 1 }
        var named = Set<String>()
        var stated: [String] = []
        // Each name once, as often as it is declared: a group's columns share
        // one identifier, and each of them has a place.
        for id in order where named.insert(id).inserted {
            stated += Array(repeating: id, count: declaredCount[id] ?? 0)
        }
        var next = stated.makeIterator()
        return declared.map { named.contains($0) ? (next.next() ?? $0) : $0 }
    }

    // MARK: Applying it

    /// The columns of a table bound to this customisation that are shown, in
    /// the order they are shown.
    ///
    /// A column is shown when its stated visibility is `.visible`, or when
    /// nothing was stated and its default visibility is not `.hidden` — and
    /// a column with no identifier has nothing to be stated about it.
    ///
    /// A width a user gave a column is held to what its declaration allows
    /// now (``_TableColumnSpec/resize(to:)``), and kept as it is, so that a
    /// declaration that allows it again has it back. A user's choice to hide
    /// a column stands, whatever its `disabledCustomizationBehavior` has come
    /// to say, as in SwiftUI.
    func shownColumns(_ columns: [_TableColumnSpec<RowValue>]) -> [_TableColumnSpec<RowValue>] {
        if visibilities.isEmpty, widths.isEmpty, order == nil,
            !columns.contains(where: { $0.defaultVisibility == .hidden })
        {
            return columns
        }
        var shown = columns.filter { column in
            let stated = column.customizationID.map { self[visibility: $0] } ?? .automatic
            return Self.isShown(stated: stated, default: column.defaultVisibility)
        }
        if !widths.isEmpty {
            for index in shown.indices {
                if let id = shown[index].customizationID, let width = widths[id] {
                    shown[index].resize(to: width)
                }
            }
        }
        guard order != nil else { return shown }
        // The identified columns take the slots identified columns have, in
        // the order a move starts from (``currentOrder(declared:)``), which
        // counts the hidden ones too: a column keeps its place while it is
        // hidden, and the others do not change places when it is shown. Any
        // column with no identifier keeps its own slot.
        let current = currentOrder(declared: columns.compactMap(\.customizationID))
        let rank = Dictionary(current.enumerated().map { ($1, $0) }) { first, _ in first }
        let slots = shown.indices.filter { shown[$0].customizationID != nil }
        // By place in the order, then by declaration: columns that share an
        // identifier stay as they were declared.
        let arranged = slots.sorted { first, second in
            let firstRank = shown[first].customizationID.flatMap { rank[$0] } ?? 0
            let secondRank = shown[second].customizationID.flatMap { rank[$0] } ?? 0
            return firstRank == secondRank ? first < second : firstRank < secondRank
        }
        .map { shown[$0] }
        for (slot, column) in zip(slots, arranged) {
            shown[slot] = column
        }
        return shown
    }

    /// Whether a column is shown, from what was stated and its default.
    static func isShown(stated: Visibility, default defaultVisibility: Visibility?) -> Bool {
        switch stated {
        case .visible: true
        case .hidden: false
        case .automatic: defaultVisibility != .hidden
        }
    }

    // MARK: Coding

    private enum CodingKeys: String, CodingKey {
        case visibility, order, width
    }

    /// Creates a customisation by decoding one this type encoded.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let stated = try container.decodeIfPresent([String: String].self, forKey: .visibility) ?? [:]
        visibilities = stated.compactMapValues(VisibilityCoding.visibility(named:))
        order = try container.decodeIfPresent([String].self, forKey: .order)
        // Held as a stated width is: a stored `Int.max` (a corrupt or
        // hand-edited settings file) overflowed the table's width sums on every
        // launch, and 10^12 asked for a cell that wide (hunt 11-20, TABLES-7).
        widths = (try container.decodeIfPresent([String: Int].self, forKey: .width) ?? [:])
            .filter { $0.value > 0 }.mapValues(\.heldToStatedLength)
    }

    /// Encodes this customization: the stated visibilities by identifier, the
    /// order when one was set, and the widths columns were resized to, when any
    /// were.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(visibilities.mapValues(VisibilityCoding.name(of:)), forKey: .visibility)
        try container.encodeIfPresent(order, forKey: .order)
        if !widths.isEmpty { try container.encode(widths, forKey: .width) }
    }
}

/// How a column's stated visibility is spelled in a customisation's encoding.
private enum VisibilityCoding {
    static func name(of visibility: Visibility) -> String {
        switch visibility {
        case .automatic: "automatic"
        case .visible: "visible"
        case .hidden: "hidden"
        }
    }

    static func visibility(named name: String) -> Visibility? {
        switch name {
        case "visible": .visible
        case "hidden": .hidden
        default: nil
        }
    }
}

// MARK: - TableColumnCustomizationBehavior

/// The ways a user can customise a column, as a set.
///
/// ``TableColumnContent/disabledCustomizationBehavior(_:)`` takes one: the
/// behaviours a user may not perform on that column. It never stops the app
/// changing a ``TableColumnCustomization`` itself.
public struct TableColumnCustomizationBehavior: SetAlgebra, Sendable {
    public typealias Element = Self
    public typealias ArrayLiteralElement = Self

    /// The behaviours, one bit each: reorder, resize, visibility.
    private var bits: UInt8

    private init(bits: UInt8) {
        self.bits = bits & 0b111
    }

    /// Makes an empty set.
    public init() {
        bits = 0
    }

    /// Every way of customising a column.
    public static var all: Self { Self(bits: 0b111) }

    /// Moving the column to another place.
    public static let reorder = Self(bits: 0b001)

    /// Making the column wider or narrower.
    public static let resize = Self(bits: 0b010)

    /// Hiding or showing the column.
    public static let visibility = Self(bits: 0b100)

    /// Returns whether every behaviour in `member` is present in this set.
    public func contains(_ member: Self) -> Bool {
        bits & member.bits == member.bits
    }

    /// Returns the behaviours present in either this set or `other`.
    public func union(_ other: Self) -> Self {
        Self(bits: bits | other.bits)
    }

    /// Returns the behaviours present in both this set and `other`.
    public func intersection(_ other: Self) -> Self {
        Self(bits: bits & other.bits)
    }

    /// Returns the behaviours present in exactly one of this set or `other`.
    public func symmetricDifference(_ other: Self) -> Self {
        Self(bits: bits ^ other.bits)
    }

    /// Adds `newMember` to this set and reports whether it was not already fully present.
    @discardableResult
    public mutating func insert(_ newMember: Self) -> (inserted: Bool, memberAfterInsert: Self) {
        let inserted = !contains(newMember)
        bits |= newMember.bits
        return (inserted, newMember)
    }

    /// Removes the behaviours in `member` from this set, returning those that were present or `nil` if none were.
    @discardableResult
    public mutating func remove(_ member: Self) -> Self? {
        let present = intersection(member)
        bits &= ~member.bits
        return present.isEmpty ? nil : present
    }

    /// Inserts `newMember`, returning the overlapping behaviours that were already present or `nil` if none were.
    @discardableResult
    public mutating func update(with newMember: Self) -> Self? {
        let present = intersection(newMember)
        bits |= newMember.bits
        return present.isEmpty ? nil : present
    }

    /// Adds all behaviours in `other` to this set.
    public mutating func formUnion(_ other: Self) {
        bits |= other.bits
    }

    /// Keeps only behaviours present in both this set and `other`.
    public mutating func formIntersection(_ other: Self) {
        bits &= other.bits
    }

    /// Replaces this set with the behaviours present in exactly one of this set or `other`.
    public mutating func formSymmetricDifference(_ other: Self) {
        bits ^= other.bits
    }

    // `==` is synthesized from `bits`, the one stored property. Not a hand-written `static func ==`: a
    // public one joins the overloads that every `==` in an app's code is checked against (TC3-API-COST).
}

// MARK: - Persisting it

extension SceneStorage {
    /// Makes a property that keeps a table's column customisation.
    ///
    /// Bind the table to a `State` copy rather than to this property itself,
    /// and copy it across when it changes: every write to this property
    /// encodes the whole customisation again.
    ///
    /// - Parameters:
    ///   - wrappedValue: The customisation to use while none is saved under
    ///     `key`.
    ///   - key: The name the customisation is saved under.
    public init<RowValue>(
        wrappedValue: Value = TableColumnCustomization<RowValue>(), _ key: String
    ) where Value == TableColumnCustomization<RowValue> {
        self.init(key: key, defaultValue: wrappedValue, store: nil)
    }
}

// SwiftUI's form takes a `UserDefaults`, which TUI has only on Apple
// platforms (decisions A18): there it takes one, and elsewhere none.

#if canImport(Darwin)
    extension AppStorage {
        /// Makes a property that keeps a table's column customisation.
        ///
        /// - Parameters:
        ///   - wrappedValue: The customisation to use while none is saved under
        ///     `key`.
        ///   - key: The name the customisation is saved under.
        ///   - store: The user defaults store to save it in, or `nil` for the
        ///     store the view's environment names (`defaultAppStorage(_:)`).
        public init<RowValue>(
            wrappedValue: Value = TableColumnCustomization<RowValue>(), _ key: String, store: UserDefaults? = nil
        ) where Value == TableColumnCustomization<RowValue> {
            self.init(key: key, defaultValue: wrappedValue, store: store.map { UserDefaultsStorage($0) })
        }
    }
#else
    extension AppStorage {
        /// Makes a property that keeps a table's column customisation.
        ///
        /// - Parameters:
        ///   - wrappedValue: The customisation to use while none is saved under
        ///     `key`.
        ///   - key: The name the customisation is saved under.
        public init<RowValue>(
            wrappedValue: Value = TableColumnCustomization<RowValue>(), _ key: String
        ) where Value == TableColumnCustomization<RowValue> {
            self.init(key: key, defaultValue: wrappedValue, store: nil)
        }
    }
#endif
