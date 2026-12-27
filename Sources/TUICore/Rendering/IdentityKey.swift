//  🖥️ TUI — A Terminal UI framework for Swift
//  IdentityKey.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation

// MARK: - Per-app identity key table

/// Maps arbitrary `Hashable` row identifiers (those not covered by the
/// one-to-one primitive fast paths or ``IdentityKeySpelling``) to stable string
/// keys by `Hashable` equality (`==`), without consulting `String(describing:)`.
///
/// Each ``AppRenderState`` owns its own table so parallel apps and tests never
/// share state. Bounded to ``maxEntries`` so long-running apps cannot grow
/// without limit.
@MainActor
package final class IdentityKeyTable {
    private struct BucketKey: Hashable {
        let typeID: ObjectIdentifier
        let hash: Int
    }

    private static let maxEntries = 65_536
    private var buckets: [BucketKey: [(value: AnyHashable, key: String)]] = [:]
    private var count = 0

    nonisolated package init() {}

    func key(for value: AnyHashable, type: Any.Type) -> String {
        let typeID = ObjectIdentifier(type)
        let hash = value.hashValue
        let bucketKey = BucketKey(typeID: typeID, hash: hash)
        // A value that is not equal to itself (a NaN `Double`, or a struct
        // holding one) is never found by the scan below, so each ask gave it
        // the bucket's next key and a new entry: an identity that differed
        // from the measure to the draw. It is keyed by its type and hash
        // alone, the same every time, and kept out of the table. (Through a
        // copy, because the comparison of a value with itself reads as a
        // mistake to the linter; here it is the question.)
        let itself = value
        guard value == itself else {
            return "#\(String(UInt(bitPattern: typeID), radix: 36))#\(String(UInt(bitPattern: hash), radix: 36))#unequal"
        }
        if let entries = buckets[bucketKey] {
            for item in entries where item.value == value {
                return item.key
            }
        }
        if count >= Self.maxEntries {
            buckets.removeAll(keepingCapacity: true)
            count = 0
        }
        let slot = buckets[bucketKey]?.count ?? 0
        let typeHex = String(UInt(bitPattern: typeID), radix: 36)
        let hashHex = String(UInt(bitPattern: hash), radix: 36)
        let key = slot == 0 ? "#\(typeHex)#\(hashHex)" : "#\(typeHex)#\(hashHex)#\(slot)"
        buckets[bucketKey, default: []].append((value, key))
        count += 1
        return key
    }
}

/// Bounded fallback table used only when ``identityKey(_:)`` is called outside
/// any running app (e.g. standalone unit tests without a `TestApp`).
@MainActor
private let detachedIdentityKeyTable = IdentityKeyTable()

// MARK: - Element identity keys

/// The stable string key for a data element's `id`.
///
/// `ForEach` keys each row's identity by its element's id rather than its
/// position, so a row's `@State`, focus and lifecycle follow the element across
/// reorders and insertions. Scroll targeting (`ScrollViewReader.scrollTo(_:)`,
/// `ScrollPosition`, `ScrollAnchor`) addresses the same rows by the same key.
/// **Every one of those sites must derive the key the same way**, or a scroll
/// request silently fails to match the row it names — which is the first reason
/// this is one function rather than a conversion at each call site.
///
/// **Distinct ids get distinct keys, as SwiftUI tells ids apart by their
/// `Hashable` value.** The key used to be `String(describing:)` alone, and a
/// description is not an identity: two `Date`s within one second print alike,
/// so the second row read the first's `@State`. A type whose description is
/// one-to-one with its values (`String`, the integers, `UUID`, `Bool`,
/// `Character`) is keyed by it alone; any other id by its description followed
/// by `#` and its hash value. Two distinct ids would have to agree on both to
/// share a key. The hash is seeded per process, which is fine: a key lives no
/// longer than the process (nothing persists one).
///
/// **Ids of different types get distinct keys too**, since one loop can hold
/// both: a `ForEach` whose id type is `AnyHashable` may have a row `5` and a
/// row `"5"`. So text that spells what an id of another type would (a number,
/// `true`, a UUID, or a key from the table, which starts with `#`) is not its
/// own key: it is marked as text (``textIdentityKey(_:)``). That is decided
/// from the value alone, here, so a row, a row's members, a list's and a
/// form's extracted rows and a scroll request all arrive at the one key
/// whatever the static type they hold the id by. (A mark made by the loop,
/// from the id's type, was one the scroll requests could not make: they hold
/// an erased id, and cannot tell a loop of `Int` from one of `AnyHashable`.)
///
/// The second reason for one function is cost. `String(describing:)` cannot
/// print anything until it has probed the value for `TextOutputStreamable`,
/// `CustomStringConvertible` and `CustomDebugStringConvertible` — three runtime
/// conformance lookups, then an existential box, then the formatting itself.
/// It runs once per row per layout pass. In a Time Profiler trace of the
/// `fanout` stress scenario it was **5.1% of all CPU**, effectively all of it
/// inside `swift_dynamicCast`. So the common id types are matched by a metatype
/// comparison — a pointer compare, no conformance lookup — and printed
/// directly.
///
/// - Important: The metatype comparison is not redundant with the cast that
///   follows it. A dynamic cast looks *through* `Optional` and `AnyHashable`,
///   so `id as? Int` alone would succeed for an `Int?` id and yield `"5"` where
///   an `Int?` is keyed as `"Optional(5)#…"` — silently re-keying every row
///   that uses an optional id. Requiring `ID.self == Int.self` first pins the
///   fast path to ids that genuinely are that type.
///
/// - Note: An id that arrives ERASED — scroll targeting passes an
///   `AnyHashable`'s `base`, typed `Any` — is keyed by its dynamic type, so it
///   gets the key its row got from the id's own type. An `AnyHashable` is
///   keyed as the value it wraps.
///
/// - Parameter id: The element's identifier.
/// - Returns: The key: `String(describing: id)`, followed by `#` and the id's
///   hash value unless its type describes each value differently.
@MainActor
package func identityKey<ID>(_ id: ID) -> String {
    if ID.self == String.self, let value = id as? String { return textIdentityKey(value) }
    if ID.self == Int.self, let value = id as? Int { return String(value) }
    if ID.self == UUID.self, let value = id as? UUID { return value.uuidString }
    // A process's id, a database's row: `String(describing:)` finds its way to
    // the same digits in about 0.35 µs, and this in 0.02.
    if ID.self == Int32.self, let value = id as? Int32 { return String(value) }
    if ID.self == Int64.self, let value = id as? Int64 { return String(value) }
    if ID.self == UInt32.self, let value = id as? UInt32 { return String(value) }
    if ID.self == UInt64.self, let value = id as? UInt64 { return String(value) }
    return erasedIdentityKey(id)
}

/// ``identityKey(_:)`` past its static fast paths: the id's dynamic type
/// decides, so `5`, `5 as Any` and `AnyHashable(5)` key alike.
@MainActor
private func erasedIdentityKey(_ id: Any) -> String {
    let type = Swift.type(of: id)
    if type == AnyHashable.self, let erased = id as? AnyHashable { return erasedIdentityKey(erased.base) }
    if type == String.self, let value = id as? String { return textIdentityKey(value) }
    if type == Int.self, let value = id as? Int { return String(value) }
    if type == UUID.self, let value = id as? UUID { return value.uuidString }
    if let spelled = id as? any IdentityKeySpelling { return spelled.identityKey }
    if type == Character.self || type == Substring.self { return textIdentityKey(String(describing: id)) }
    if describesEachValueDifferently(type) { return String(describing: id) }
    guard let hashable = id as? AnyHashable else { return String(describing: id) }
    let table = AmbientApp.renderState?.identityKeyTable ?? detachedIdentityKeyTable
    return table.key(for: hashable, type: type)
}

/// The key of an id that is text: the text itself, unless an id of another
/// type could be keyed by the same characters, when it is marked.
///
/// Marked more widely than it need be, for the price of one byte's look in
/// the usual case: any text that starts with a digit, a minus sign or `#`,
/// the two `Bool`s, and text of a UUID's length that is one. A mark where
/// none was needed costs nothing, since every site keys text through here.
private func textIdentityKey(_ text: String) -> String {
    guard let first = text.utf8.first else { return text }
    switch first {
    case UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "-"), UInt8(ascii: "#"):
        return "#text:" + text
    case UInt8(ascii: "t"), UInt8(ascii: "f"):
        return text == "true" || text == "false" ? "#text:" + text : text
    default:
        return text.utf8.count == 36 && UUID(uuidString: text) != nil ? "#text:" + text : text
    }
}

// PROFILE-ROUND-3 (2026-12-05): the Time Profiler trace behind this.
/// An id of the framework's own that spells its ``identityKey(_:)`` itself,
/// for an id that is neither one of the types keyed by their own spelling nor
/// cheap to describe.
///
/// `String(describing:)` of an enum with a payload prints it by reflection —
/// the case's name, each field's label and value, through `Mirror` — and an
/// id that is not one-to-one with its description pays the hash on top. A
/// `Form` keys each of its rows by such an id (`_FormRowID`), every row, every
/// pass, so a form spelled its rows' keys that way on every frame: 13% of
/// Stress `session/settings`'s main thread and 5% of `case:form-narrow`'s, in
/// a Time Profiler trace.
///
/// Checked after the static fast paths, so an `Int`, a `String` or a `UUID`
/// pays nothing for it; any other id pays one conformance check on a path that
/// then describes the id, which is three.
///
/// - Important: The spelling must be one-to-one with the id's values, as a
///   key is: two distinct ids that spell alike share a row's `@State`.
@MainActor
package protocol IdentityKeySpelling: Hashable {
    /// The key: distinct for distinct values, the same for equal ones.
    var identityKey: String { get }
}

/// Whether `type`'s description is one-to-one with its values, so the
/// description alone is a key.
private func describesEachValueDifferently(_ type: Any.Type) -> Bool {
    type == Int8.self || type == Int16.self || type == Int32.self || type == Int64.self
        || type == UInt.self || type == UInt8.self || type == UInt16.self || type == UInt32.self
        || type == UInt64.self || type == Bool.self || type == Character.self || type == Substring.self
}
