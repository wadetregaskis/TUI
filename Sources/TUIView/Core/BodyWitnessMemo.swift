//  🖥️ TUI — A Terminal UI framework for Swift
//  BodyWitnessMemo.swift
//
//  A static witness that a view of the app's own answers with its body's
//  answer, asked once per type and kept, so the question ends even where a
//  body holds its own type.
//
//  Created by Wade Tregaskis
//  License: MIT

/// One static witness's answers, per view type, for the views that answer
/// with their `body`'s: kept for the life of the process, as a declaration
/// never changes.
///
/// A witness whose default is `Body.<the same witness>` cannot be left to the
/// type system when the framework's providers forward it — `Optional`, the
/// conditional view and the stacks answer with their content's. A view whose
/// body holds its own type (`Tree`, whose body is `if depth > 0 { Tree(…) }`)
/// would then ask itself through its `Optional` for ever: a stack overflow,
/// and with an `if`/`else` of itself in both arms, 2ⁿ questions on the way
/// there (memory: static-witness-body-recursion). So the default asks through
/// ``answer(in:for:_:)``, which ends the question where it comes back round
/// and keeps each type's answer, so the walk under a type is made once, not on
/// every `ChildView` built for it.
///
/// The question is an OR over the types a body reaches, so a type met again
/// while its own body is being asked adds nothing: answered `false` there,
/// the answer further out is exact. An answer worked out under such a cut is
/// exact for the type that was cut, and for a type it reached only if that
/// type's answer is `true` (an OR only grows) or it reached no type cut
/// further out than itself; anything else is answered but not kept, and is
/// asked again on its own next time (Tarjan's rule for a strongly connected
/// component, which every type of a cycle belongs to: kept once its root is
/// done).
///
/// A kept answer is read first from a direct-mapped table indexed by the
/// type's metadata address — a shift, a mask and one comparison — and only on
/// a miss from the dictionary behind it. It is read every time a container
/// builds a child of a composite type, on every walk, which a dictionary's
/// hashing would make a per-child cost every app pays, guides or none.
///
/// Held through a pointer kept as a constant, for the reason `PropertyPlans`
/// keeps its tables that way: a static variable is checked for exclusivity on
/// every read and write, where a load through a constant pointer is a plain
/// load. No access to the memo is held across the body's question, which
/// asks this memo again.
@MainActor
@unsafe package struct BodyWitnessMemo {
    /// One entry of the direct-mapped table: a type and its kept answer.
    private struct FrontEntry {
        var type: ObjectIdentifier?
        var answer = false
    }

    /// How many entries the direct-mapped table has: a power of two.
    private static let frontCount = 512

    /// The direct-mapped table in front of ``answers``.
    private let front: UnsafeMutablePointer<FrontEntry>

    /// The answers kept, by type.
    private var answers: [ObjectIdentifier: Bool] = [:]

    /// The types whose body is being asked now, each with how many were
    /// open further out when it was opened.
    private var open: [ObjectIdentifier: Int] = [:]

    /// The outermost open type met again since the question being asked now
    /// began, as its depth in ``open`` — `Int.max` when none was.
    private var outermostMet = Int.max

    /// How many bodies have been asked, ever: for a test to read that the
    /// walk under a type is made once.
    package private(set) var bodiesAsked = 0

    private init() {
        unsafe front = .allocate(capacity: Self.frontCount)
        unsafe front.initialize(repeating: FrontEntry(), count: Self.frontCount)
    }

    /// The memo for ``View/_providesAlignmentGuide``.
    package static let alignmentGuide = unsafe permanentMemo()

    /// The memo for whether a view type may report an edge or centre guide
    /// out of itself (TUIFoundation's `GuideKind.mayBeReported(by:)`).
    package static let edgeOrCentreGuide = unsafe permanentMemo()

    /// The memo for whether a view type may report a custom guide — neither
    /// an edge, the centre nor a text baseline — out of itself
    /// (TUIFoundation's `GuideKind.mayBeReported(by:)`).
    package static let customGuide = unsafe permanentMemo()

    /// The memo for ``View/_statesSpacingPreference``.
    package static let spacingPreference = unsafe permanentMemo()

    /// The memo for whether a view type may state a spacing preference on
    /// its leading and trailing edges (TUIFoundation's
    /// `mayStateSpacing(_:along:)`).
    package static let spacingAlongHorizontal = unsafe permanentMemo()

    /// The memo for whether a view type may state a spacing preference on
    /// its top and bottom edges.
    package static let spacingAlongVertical = unsafe permanentMemo()

    /// The memo for ``View/_handsOverChildren``.
    package static let handsOverChildren = unsafe permanentMemo()

    /// The memo for whether a view type is statically one view
    /// (``isStaticallyOneView(_:)``).
    package static let staticallyOneView = unsafe permanentMemo()

    /// The memo for whether a view type is drawn at its own size whatever it
    /// is offered (TUIFoundation's `drawsAtItsOwnSize(_:)`).
    package static let ownSize = unsafe permanentMemo()

    /// The memo for whether a view type's width follows the height it is given
    /// (TUIFoundation's `widthFollowsItsHeight(_:)`).
    package static let widthFollowsItsHeight = unsafe permanentMemo()

    /// The memo for whether a view type carries a `.badge(_:)` under any
    /// number of single-content wrappers (TUIFoundation's
    /// `View.carriesBadge`). Not a body's answer: a wrapper's, through
    /// its content's type, kept here for the direct-mapped read.
    package static let listRowBadge = unsafe permanentMemo()

    /// The memo for whether a view type states a minimum length under any
    /// number of single-content wrappers (TUIFoundation's
    /// `viewTypeStatesMinimumLength(_:)`): a wrapper's answer, through its
    /// content's type, as ``listRowBadge`` is.
    package static let minimumLength = unsafe permanentMemo()

    /// The memo for whether a container resolving content of a type gets its
    /// views themselves, each one child (TUIFoundation's
    /// `contentIsItsElements(_:)`). Not a body's answer either: a tuple's,
    /// through its elements' types, kept for the direct-mapped read, which an
    /// eager row asks on every measure.
    package static let contentIsItsElements = unsafe permanentMemo()

    /// The memo for whether a child of a view type may be a section
    /// (TUIFoundation's `typeMayBeSection(_:)`): its type's conformance, or the
    /// type behind `ForEach`'s value memo. Not a body's answer either: kept for
    /// the direct-mapped read, which a menu asks of each of its items on every
    /// frame it is drawn.
    package static let sectionParts = unsafe permanentMemo()

    /// The memo for whether a view type is a section under any number of
    /// modifiers (TUIFoundation's `View.isSectionType`): a wrapper's answer,
    /// through its content's type, as ``listRowBadge`` is.
    package static let sectionType = unsafe permanentMemo()

    private static func permanentMemo() -> UnsafeMutablePointer<Self> {
        let pointer = UnsafeMutablePointer<Self>.allocate(capacity: 1)
        unsafe pointer.initialize(to: Self())
        return unsafe pointer
    }

    /// Where `key` sits in the direct-mapped table: its metadata address,
    /// past the alignment bits, folded once so types allocated a page apart
    /// do not all collide.
    @inline(__always)
    private static func frontIndex(_ key: ObjectIdentifier) -> Int {
        let bits = UInt(bitPattern: key)
        return unsafe Int(truncatingIfNeeded: (bits >> 4) ^ (bits >> 13)) & (frontCount - 1)
    }

    /// `V`'s answer, which is `ask()` — its body's, or its content's — kept
    /// once worked out, and `false` where `V` is met again while its own
    /// answer is being asked.
    ///
    /// - Parameters:
    ///   - memo: The witness's memo (``alignmentGuide``).
    ///   - type: The view type asked about.
    ///   - ask: Its answer, asked once: `V.Body.<witness>` for a view of the
    ///     app's own, `false` for one drawn procedurally (``Renderable``),
    ///     whose body is not what is drawn.
    @inline(__always)
    package static func answer<V: View>(
        in memo: UnsafeMutablePointer<Self>, for type: V.Type, _ ask: () -> Bool
    ) -> Bool {
        let key = ObjectIdentifier(type)
        let entry = unsafe memo.pointee.front + frontIndex(key)
        if unsafe entry.pointee.type == key { return unsafe entry.pointee.answer }
        return unsafe workedOut(in: memo, for: type, key: key, ask)
    }

    /// ``answer(in:for:_:)`` past a miss in the direct-mapped table.
    @inline(never)
    private static func workedOut<V: View>(
        in memo: UnsafeMutablePointer<Self>, for type: V.Type, key: ObjectIdentifier,
        _ ask: () -> Bool
    ) -> Bool {
        if let known = unsafe memo.pointee.answers[key] {
            unsafe memo.pointee.keep(known, for: key)
            return known
        }
        if let depth = unsafe memo.pointee.open[key] {
            unsafe memo.pointee.outermostMet = unsafe min(memo.pointee.outermostMet, depth)
            return false
        }
        let depth = unsafe memo.pointee.open.count
        unsafe memo.pointee.open[key] = depth
        let metFurtherOut = unsafe memo.pointee.outermostMet
        unsafe memo.pointee.outermostMet = Int.max
        unsafe memo.pointee.bodiesAsked += 1

        let answer = ask()

        unsafe memo.pointee.open[key] = nil
        let met = unsafe memo.pointee.outermostMet
        if answer || met >= depth { unsafe memo.pointee.keep(answer, for: key) }
        // What this question met further out than `V` is still open, so the
        // question that opened it must not keep a `false` worked out under it.
        unsafe memo.pointee.outermostMet = min(metFurtherOut, met < depth ? met : Int.max)
        return answer
    }

    /// Keeps `answer` as `key`'s, in the dictionary and the direct-mapped
    /// table, where it takes the entry of whichever type held it.
    private mutating func keep(_ answer: Bool, for key: ObjectIdentifier) {
        unsafe answers[key] = answer
        unsafe front[Self.frontIndex(key)] = FrontEntry(type: key, answer: answer)
    }
}
