//  🖥️ TUI — A Terminal UI framework for Swift
//  RenderCacheKeys.swift
//
//  The keys ``RenderCache``'s four tables are probed by, and how each one
//  hashes. Split from the cache itself because they are a self-contained
//  subject — what identifies a cached answer, and what a collision would and
//  would not cost — and because every one of them now folds its fields before
//  `Hasher` sees any of them (see `CacheKeyHashing.swift`), which is a decision
//  a reader should be able to find in one place.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

extension RenderCache {

    /// Where a subtree's registrations were recorded, which is where a hit
    /// replaying them has to be too — or the served buffer and the replayed
    /// registrations describe a render that did not happen there.
    ///
    /// No part of it is in the memo's key, because each is written straight
    /// into the environment and nothing notices it change. So they are
    /// compared here, for an entry that has registrations, and only there: a
    /// subtree that registers nothing draws no control and no focus.
    package struct EffectScope: Equatable {
        /// The focus section the registrations were filed in.
        package var section: String?

        /// Whether the subtree was drawn as a backdrop
        /// (`EnvironmentValues.drawsBackdrop`). Its controls registered with a
        /// manager that focuses nothing, so the buffer shows none of them
        /// focused. Served to the live page after a sheet with no focusables of
        /// its own was dismissed, it would show the control the focus returned
        /// to as unfocused: no focused id moved, so nothing would invalidate
        /// it. That used to be prevented by never storing a backdrop render at
        /// all, and so everything behind a modal, or under a navigation stack's
        /// pushed screen, was drawn afresh on every frame it was up.
        package var isBackdrop: Bool

        /// Whether the whole subtree was kept from the focus
        /// (`EnvironmentValues.isFocusSuppressed`), by a `.hidden()` or a
        /// `.focusable(false)` round it. Its controls then registered nothing,
        /// and shown again they have to.
        package var isFocusSuppressed: Bool

        /// No registrations, or a lookup made without a scope.
        package static let none = Self(section: nil, isBackdrop: false, isFocusSuppressed: false)

        package init(section: String?, isBackdrop: Bool, isFocusSuppressed: Bool) {
            self.section = section
            self.isBackdrop = isBackdrop
            self.isFocusSuppressed = isFocusSuppressed
        }
    }

    /// Key for a memoised *measurement* (one identity can be measured at several
    /// proposals per frame, so — unlike the buffer cache — this is keyed by the
    /// proposal and available extent as well as the identity).
    package struct SizeKey: Hashable {
        /// The identity's structural hash, not the identity.
        ///
        /// The bargain ``RenderCache/MeasureKey`` documents, struck here for the
        /// same reason: a `ViewIdentity` is a chain of class nodes, so every copy
        /// of the key retains and releases it, and comparing two *equal* ones
        /// walks it step for step — the `===` shortcut inside
        /// `IdentityNode.structurallyEqual` cannot fire, because the walk that
        /// stored the key and the walk that probes it built their chains
        /// separately, and here they are a whole frame apart.
        ///
        /// The collision argument is NOT inherited from `MeasureKey`, whose own
        /// rests on "nothing here outlives the pass": this table is cross-frame.
        /// Made afresh, it is that a false hit needs two distinct identity paths
        /// to hash identically AND to carry the same proposal, the same two
        /// extents and the same two explicit flags, AND for the snapshot
        /// comparison in ``RenderCache/lookupSize(key:view:)`` to find the two
        /// views' values equal. It would show as one subtree sized from a twin
        /// until that value next changed — never as aliased state, since nothing
        /// is keyed from here but a size.
        ///
        /// The measure generation is NOT folded into this word, unlike the one
        /// `MeasureWalk.measureIdentityHash` folds into `MeasureKey`: it has a stored field
        /// of its own, ``measureGeneration`` below, for the reason given there.
        /// Set from `structuralHash` and nothing else, the word this hashes is
        /// bit-identical to the one the identity-carrying key hashed, so not one
        /// probe changes bucket.
        package let identityHash: Int
        package let proposalWidth: Int?
        package let proposalHeight: Int?
        package let availableWidth: Int
        package let availableHeight: Int
        package let hasExplicitWidth: Bool
        package let hasExplicitHeight: Bool
        /// The measure generation this size was taken in — see
        /// ``RenderContext/measureGeneration``.
        ///
        /// A STORED field, where ``RenderCache/MeasureKey`` folds its generation
        /// into the identity hash instead. That key cannot afford an eighth
        /// field; this one already carries seven and compares them all — and a
        /// generation that reached only the hash would be unsound here, because
        /// `Hashable`'s synthesised `==` is built from the stored properties and
        /// would still call two keys equal, which a `Dictionary`'s linear probe
        /// can act on when it meets the old entry on its way past its bucket.
        ///
        /// It costs nothing to carry: the two `Bool`s above end the struct at 58
        /// bytes of a 64-byte stride, so this lands in padding already there.
        ///
        /// Without it ``RenderContext/invalidatingMeasureMemo()`` did not mean
        /// what it says. `MeasureKey` misses on a bump, so a value-memoized
        /// wrapper IS re-entered — and then `ValueMemo.measureMemoized`'s probe hit on
        /// the pre-change size and short-circuited before the subtree was
        /// measured at all. This table is the cross-frame one (only
        /// `clearAffected`/`clearAll` drop an entry), so the stale size stood
        /// until the memoised value itself changed.
        package let measureGeneration: UInt8

        package init(
            identityHash: Int,
            proposalWidth: Int?,
            proposalHeight: Int?,
            availableWidth: Int,
            availableHeight: Int,
            hasExplicitWidth: Bool,
            hasExplicitHeight: Bool,
            measureGeneration: UInt8
        ) {
            self.identityHash = identityHash
            self.proposalWidth = proposalWidth
            self.proposalHeight = proposalHeight
            self.availableWidth = availableWidth
            self.availableHeight = availableHeight
            self.hasExplicitWidth = hasExplicitWidth
            self.hasExplicitHeight = hasExplicitHeight
            self.measureGeneration = measureGeneration
        }

        /// The fields folded into one word before `Hasher` sees any of them —
        /// see ``HashFold/mix(_:_:)``, and ``RenderCache/MeasureKey`` for why a
        /// process-local cache key does not need SipHash per field.
        package func hash(into hasher: inout Hasher) {
            var folded = HashFold.mix(HashFold.seed, UInt64(bitPattern: Int64(identityHash)))
            folded = HashFold.mix(folded, UInt64(bitPattern: Int64(proposalWidth ?? -1)))
            folded = HashFold.mix(folded, UInt64(bitPattern: Int64(proposalHeight ?? -1)))
            folded = HashFold.mix(folded, UInt64(bitPattern: Int64(availableWidth)))
            folded = HashFold.mix(folded, UInt64(bitPattern: Int64(availableHeight)))
            // The generation rides in the flags word rather than a seventh mix
            // round: it is one byte, the two flags occupy bits 0 and 1, so bits
            // 8…15 are free and folding it in costs a shift and an or.
            folded = HashFold.mix(
                folded,
                (hasExplicitWidth ? 1 : 0) | (hasExplicitHeight ? 2 : 0)
                    | (UInt64(measureGeneration) << 8))
            hasher.combine(HashFold.finalize(folded))
        }
    }

    /// A `measureChild` memo key: what a measurement is *of*, with nothing in it
    /// about the space it was offered vertically.
    ///
    /// The type is what an identity-only key was missing. Transparent wrappers
    /// descend under their parent's identity, so several distinct views share
    /// one identity within a pass; keying on identity alone returned one view's
    /// size for another (the abandoned cross-frame cache — it got Panel/Card/
    /// Dialog wrong, and the equivalence harness caught it).
    ///
    /// The two widths are both here and both matter. `effectiveWidth` is
    /// `proposal.width ?? availableWidth`, the number a measure actually lays out
    /// against; `availableWidth` stays beside it because a container measures
    /// its children against the *available* extent while sizing itself against
    /// the proposal, so two calls that share one and not the other are two
    /// different questions. What is NOT here is the vertical budget or whether
    /// the width arrived as a proposal — those live in `RenderCache.MeasureEntry`, which is
    /// where a ``ViewSize/isNaturalSize`` answer gets to ignore them.
    package struct MeasureKey: Hashable {
        /// The identity's structural hash, not the identity.
        ///
        /// Two probes per measured view, and a `ViewIdentity` is a chain of
        /// class nodes: hashing walks it, comparing two *equal* ones walks it
        /// step for step (the `===` shortcut misses, because the two walks that
        /// meet here built their chains separately), and every copy of the key
        /// retains and releases it. Keyed by the chain's cached hash the whole
        /// key is plain data — no ARC, no walk — which is what makes a memo
        /// probed on every measured view affordable. (Measured: keying the
        /// identity itself cost `deep` +45%, all of it in `structurallyEqual`
        /// and retain/release.)
        ///
        /// This is the same bargain ``valueHash`` already strikes one field
        /// down, with the same shape of failure: a collision would need two
        /// distinct identity paths to hash identically *within one pass* AND to
        /// carry the same view type, the same value hash and the same two
        /// widths — and it would show as one frame sized from a twin, never as
        /// aliased state, because nothing here outlives the pass.
        /// The identity's structural hash — with the measure generation folded
        /// in when there is one, which is almost never (see
        /// ``RenderContext/measureGeneration``).
        ///
        /// Folded rather than carried beside: this key is probed around two
        /// thousand times a frame and copied on every probe, and an eighth field
        /// grew it by a word — measured **+2.1% on the `anyview` stress
        /// scenario**, the shape with the most probes, for a field that is 0 for
        /// every view in almost every pass. Folded it costs one compare and one
        /// mix, at the one call site, only when a container has opted in.
        ///
        /// The bargain is the one this field already strikes: a wrong answer
        /// needs two distinct (identity, generation) pairs to hash identically
        /// WITHIN one pass and to carry the same view type, the same value hash
        /// and the same two widths.
        let identityHash: Int
        let effectiveWidth: Int
        let availableWidth: Int
        let hasExplicitWidth: Bool
        let hasExplicitHeight: Bool
        let viewType: ObjectIdentifier
        // Reused addresses: the 2026-08 performance profile, §60 and §62 (§60 found
        // the erased view's box in a key).
        /// A hash of the view's value — the discriminator that makes this memo
        /// sound. `ValueHashPlans.viewValueHash(_:leavingOutActions:)`.
        ///
        /// Identity + type + proposal is *not* enough: two different view
        /// values can share an identity within one pass (a transparent wrapper
        /// descends under its parent's identity, and a `Form` measures every
        /// label at its own), and without this the memo serves the first one's
        /// size for the second.
        ///
        /// It hashes the bytes the value DEFINES, by the type's
        /// ``ValueHashPlan``, and never any other: not a struct's padding, not
        /// an enum's inactive payload, not the half of an optional its `nil`
        /// leaves unwritten, not the unused words of an existential's buffer.
        /// Those hold whatever the memory held before, so reading them split
        /// equal values — differently by platform and run: Linux missed where
        /// macOS hit — and was reading uninitialised memory. What typed Swift
        /// must read (an optional's case, a conditional's branch, an
        /// existential's payload and its type) typed Swift reads; a view whose
        /// type holds something neither can read — a payload enum that has not
        /// opted in, a metatype, which a struct may store in no bytes, or a
        /// tuple the plan could not read whole, which may hide one — has no
        /// hash, and is measured and not kept, as is a value nested through
        /// its existentials too deep for the stack to hash.
        ///
        /// Bytes work here for a reason that does **not** hold across frames.
        /// The cross-frame byte key was abandoned because `@State`,
        /// `@Environment`, `Binding` and closures each embed a freshly-allocated
        /// pointer every frame, so nothing ever matched. Within a single pass
        /// those allocations are fixed: the same view value, copied down the
        /// tree, has the same defined bytes, its pointers included. Two
        /// *different* values differ in the bytes, cases or types that make them
        /// different — the plan mixes a case before its payload and an opened
        /// existential's type before its value, so its encoding of a type's
        /// values is unambiguous.
        ///
        /// The failure mode is asymmetric, which is what makes it safe — with
        /// one exception. Equal values whose defined bytes differ (a class
        /// reference, a closure, a string stored two ways) **miss**, and the
        /// view is measured again — correct, just not saved. So a closure a
        /// type declares an action (``_SizedWithoutItsActions``: a `Button`'s)
        /// is left out of this hash, and only this one: it never sizes the
        /// view, and its bytes are new each time the body making it runs, so
        /// a button made again within a pass missed at every measure of it.
        /// A false *hit*
        /// needs two different values to hash identically: a 64-bit collision
        /// among the few hundred entries a pass stores. An ADDRESS names a
        /// value only while that value lives — a class instance or a closure's
        /// context freed during a pass can have its address handed straight
        /// back to the next allocation, and a view holding the newcomer has the
        /// old view's bytes — so
        /// the memo keeps every value it stored a size for alive until its
        /// entries are emptied (`RenderCache.measuredValues`), and no address
        /// in a key can name another value while the entry stands. An erased
        /// view's box, the one such address found in a key, is never
        /// hashed: its content is.
        let valueHash: Int

        /// The six fields folded into one word before `Hasher` sees any of them
        /// — see ``HashFold/mix(_:_:)``. This key is probed around two thousand
        /// times a frame, and the synthesised conformance made that six SipHash
        /// rounds where one does.
        package func hash(into hasher: inout Hasher) {
            var folded = HashFold.mix(HashFold.seed, UInt64(bitPattern: Int64(identityHash)))
            folded = HashFold.mix(folded, UInt64(bitPattern: Int64(effectiveWidth)))
            folded = HashFold.mix(folded, UInt64(bitPattern: Int64(availableWidth)))
            folded = HashFold.mix(folded, UInt64(bitPattern: Int64(valueHash)))
            folded = HashFold.mix(folded, UInt64(UInt(bitPattern: viewType)))
            folded = HashFold.mix(
                folded, (hasExplicitWidth ? 1 : 0) | (hasExplicitHeight ? 2 : 0))
            hasher.combine(HashFold.finalize(folded))
        }

        package init(
            identityHash: Int,
            effectiveWidth: Int,
            availableWidth: Int,
            hasExplicitWidth: Bool,
            hasExplicitHeight: Bool,
            viewType: ObjectIdentifier,
            valueHash: Int
        ) {
            self.identityHash = identityHash
            self.effectiveWidth = effectiveWidth
            self.availableWidth = availableWidth
            self.hasExplicitWidth = hasExplicitWidth
            self.hasExplicitHeight = hasExplicitHeight
            self.viewType = viewType
            self.valueHash = valueHash
        }
    }

    /// A stack's resolved children for the pass — see
    /// `resolveChildViews(from:context:)`. The identity's hash plus the
    /// content's type and value hash, like ``MeasureKey`` without a proposal:
    /// which children a content value has does not depend on the space it is
    /// offered. As a measure entry's value is, an entry's content value is kept
    /// alive for the pass, so an address its value hash read cannot be handed
    /// to another content value while the entry stands (see
    /// `RenderCache.ChildViewsEntry`).
    package struct ChildViewsKey: Hashable {
        /// The identity's structural hash, not the identity — the trade
        /// ``RenderCache/MeasureKey`` documents, made here with the stronger of
        /// the two safety arguments: this table is per-pass scratch (emptied by
        /// every ``RenderCache/beginRenderPass()``), and nothing ever reads the
        /// identity back out of the key, so the chain of class nodes bought
        /// nothing but ARC on every copy and a step-for-step walk on every equal
        /// key (`IdentityNode.structurallyEqual`'s `===` shortcut cannot fire —
        /// the walk that stored the key and the walk that probes it built their
        /// chains separately).
        package let identityHash: Int
        package let viewType: ObjectIdentifier
        package let valueHash: Int

        /// Mixed into ``identityHash`` for a walk that keeps sections whole
        /// (`RenderContext.keepsSectionsWhole`), which resolves the same content
        /// at the same identity to different children. An arbitrary odd
        /// constant; a structural hash that differs from another by exactly it
        /// is the collision the hash-only key already accepts. Written as a
        /// `UInt64` truncated to `Int`: the literal overflows a 32-bit `Int`
        /// (wasm32), where the three salts keep their distinct odd low words.
        package static let sectionsWholeSalt = Int(truncatingIfNeeded: 0x5EC7_10E5_A5ED_0001 as UInt64)

        /// Mixed into ``identityHash`` for a walk that keeps only a loop's
        /// section rows whole (`SectionWholeness.loopRows`), for the same
        /// reason; another arbitrary odd constant.
        package static let loopedSectionsWholeSalt = Int(truncatingIfNeeded: 0x5EC7_10E5_100F_0003 as UInt64)

        /// Mixed into ``identityHash`` for a pinned lazy stack's walk
        /// (`SectionWholeness.pinned`), which keeps every section whole as a
        /// `List`'s does but resolves a loop of sections of the app's own to
        /// different children; another arbitrary odd constant.
        package static let pinnedSectionsWholeSalt = Int(truncatingIfNeeded: 0x5EC7_10E5_917E_0005 as UInt64)

        /// Mixed into ``identityHash`` for a child provider spliced into a
        /// `TupleView` (`TupleViews.appendChildViews`), keeping its spliced,
        /// slot-namespaced entries separate from a whole-content resolution.
        package static let splicedSalt = Int(truncatingIfNeeded: 0x5EC7_10E5_5F11_CE07 as UInt64)

        package static func saltedIdentityHash(
            for identity: ViewIdentity,
            sectionWholeness: SectionWholeness,
            spliced: Bool = false
        ) -> Int {
            var hash = identity.structuralHash
            switch sectionWholeness {
            case .apart: break
            case .loopRows: hash ^= loopedSectionsWholeSalt
            case .pinned: hash ^= pinnedSectionsWholeSalt
            case .all: hash ^= sectionsWholeSalt
            }
            if spliced { hash ^= splicedSalt }
            return hash
        }

        package init(identityHash: Int, viewType: ObjectIdentifier, valueHash: Int) {
            self.identityHash = identityHash
            self.viewType = viewType
            self.valueHash = valueHash
        }

        /// The fields folded into one word before `Hasher` sees any of them —
        /// see ``HashFold/mix(_:_:)``, and ``RenderCache/MeasureKey`` for why a
        /// process-local cache key does not need SipHash per field.
        package func hash(into hasher: inout Hasher) {
            var folded = HashFold.mix(HashFold.seed, UInt64(bitPattern: Int64(identityHash)))
            folded = HashFold.mix(folded, UInt64(UInt(bitPattern: viewType)))
            folded = HashFold.mix(folded, UInt64(bitPattern: Int64(valueHash)))
            hasher.combine(HashFold.finalize(folded))
        }
    }

    /// One `.environment(keyPath, value)` application site in the tree.
    ///
    /// Keyed by key path as well as identity because nested environment
    /// modifiers can share one identity — and by application depth as well as
    /// key path, because two modifiers injecting the SAME key path can too
    /// (`.environment(\.x, a).environment(\.x, b)` with no identity node
    /// between). On a shared slot only the first-visited modifier was ever
    /// compared, so the inner one's changes went unseen.
    package struct EnvironmentSlot: Hashable {
        package let identity: ViewIdentity
        package let keyPath: AnyKeyPath
        package let depth: Int

        package init(identity: ViewIdentity, keyPath: AnyKeyPath, depth: Int) {
            self.identity = identity
            self.keyPath = keyPath
            self.depth = depth
        }

        /// The fields folded into one word before `Hasher` sees any of them —
        /// see ``HashFold/mix(_:_:)``, and ``RenderCache/MeasureKey`` for why a
        /// process-local cache key does not need SipHash per field.
        package func hash(into hasher: inout Hasher) {
            var folded = HashFold.mix(
                HashFold.seed, UInt64(bitPattern: Int64(identity.structuralHash)))
            // The key path's own hash: it has to be the VALUE's, not the
            // object's, because two `\.foregroundStyle` literals from different
            // call sites are equal and must hash alike. No two key paths a fold
            // could make equal share one (identity, depth): manifest.json in
            // Tools/DedupCheck, `RenderCache.EnvironmentSlot`.
            // swiftlint:disable:next key_path_identity
            folded = HashFold.mix(folded, UInt64(bitPattern: Int64(keyPath.hashValue)))
            folded = HashFold.mix(folded, UInt64(bitPattern: Int64(depth)))
            hasher.combine(HashFold.finalize(folded))
        }
    }

    /// A stack's resolved children, and the content value they were resolved
    /// from: what ``ChildViewsKey`` names in the pass's table.
    ///
    /// The content is kept, alive, for as long as the entry: the key's value
    /// hash reads the addresses the value holds — an array's buffer, a
    /// closure's context, a class instance — and an address names a value
    /// only while that value lives. Freed during the pass, it could be handed
    /// straight back to a different value at the same identity, which then
    /// had the first one's key and was served its children. A grouped `Form`
    /// met it: it composes its column for its measure and again for its
    /// render, each a `ForEach` over a fresh array of its sections whose
    /// closure holds the width they are laid out at, and when the render's
    /// array and closure came back at the addresses the measure's had just
    /// freed, its sections drew at their ideal width rather than the page's.
    /// Which address the allocator hands back varies from run to run, so
    /// `frame_parity.py` found a frame or two in sixty of Stress
    /// `app-shapes/grouped-form` differing between two runs of one binary.
    struct ChildViewsEntry {
        let children: [ChildView]
        let content: Any
    }

    /// What a render reads from process-wide answers and bakes into what it
    /// draws: the colour depth, which decides how every colour is spelled and
    /// how a blend is quantised; whether the terminal takes OSC 8 links and
    /// Kitty pictures, which decide whether a `Link` emits one and whether a
    /// picture is placed or drawn in glyphs; whether a glyph over a frosted
    /// picture can stand on the picture itself; and whether it draws
    /// hairlines, which decides whether a list's separator takes a row of its
    /// own.
    ///
    /// None has a generation, and each can change while an app runs — a
    /// runtime `ColorDepth.cap`, a diagnostic override — or for one task, under
    /// the task-local pins tests use. A buffer served across the change drew
    /// the old answer: under a 256-colour cap, a memo went on spelling its
    /// colours in truecolor. So ``beginRenderPass()`` reads the effective
    /// answers, pins included, and clears everything when they moved.
    ///
    /// Links and pictures are a margin today — both renders declare side
    /// effects, so neither is ever stored — kept because six reads a pass is
    /// nothing, and a memo that could hold one some day would otherwise
    /// inherit the hole. Hairlines are not a margin: the answer changes what a
    /// list's separator costs, a row or none, in rows a memo does store.
    ///
    /// `package`, for a harness that draws only the frames an app asks for
    /// (`HeadlessApp`): a test's pin asks the app for nothing, yet changes
    /// what its next frame draws, so the harness compares these with the ones
    /// its last frame was drawn under.
    package struct RenderedUnder: Equatable {
        var colorDepth: ColorDepth
        var hyperlinks: Bool
        var pictures: Bool
        var compressedPictures: Bool
        var picturesUnderText: Bool
        var hairlines: Bool

        /// The answers in force on this task, its pins included.
        package static var now: Self {
            Self(
                colorDepth: ColorDepth.current, hyperlinks: TerminalHyperlink.isSupported,
                pictures: KittyGraphics.isSupported, compressedPictures: KittyGraphics.isCompressionSupported,
                picturesUnderText: KittyGraphics.isPictureUnderTextSupported,
                hairlines: KittyGraphics.isHairlineSupported)
        }
    }
}
