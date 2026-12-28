//  🖥️ TUI — A Terminal UI framework for Swift
//  Transaction.swift
//
//  Created by Wade Tregaskis
//  License: MIT

/// The context of a state change: how — and whether — the resulting update
/// should be animated.
///
/// A transaction travels with a change rather than with a view. That is the
/// distinction that makes ``withAnimation(_:_:)`` work at all: the *caller*
/// decides that this particular change is worth animating, and every view
/// affected by it animates, without any of them having been told in advance
/// which changes to expect.
///
/// Two transactions are equal when every field and every custom value is.
/// A custom value whose type is not `Equatable` is equal only to itself.
public struct Transaction: Sendable, Equatable {
    /// The values set through ``subscript(_:)``, and the completions waiting
    /// on the change, held by reference and copied on write. `nil` for every
    /// transaction that sets neither, which is nearly all of them: they cost
    /// one word.
    ///
    /// First, and a word: the animation after it is 73 bytes and the switches
    /// after that are bytes, so leading with the reference keeps the struct
    /// free of interior padding (84 bytes). Put after them it would have cost
    /// seven undefined bytes in every `Binding`.
    private var extras: TransactionExtras?

    /// The animation to apply to the change, or `nil` for an immediate one.
    public var animation: Animation?

    // Every field after the animation is a byte, and the booleans share one,
    // so the struct has no interior padding and is 84 bytes: every `Binding`
    // carries one inline, and the per-pass memos hash a view's bytes, padding
    // included unless it is skipped (`ControlLayoutPaddingTests`). The scroll
    // members cost two bytes, the anchor's; as three `Bool`s and two
    // `Double`s they cost twenty-four and left five undefined.

    /// The transaction's switches, one bit each.
    private var flags: UInt8 = 0

    /// `scrollTargetAnchor`'s point in hundredths, with `Int8.min` in `x` for
    /// none.
    private var scrollAnchorX: Int8 = .min
    private var scrollAnchorY: Int8 = 0

    private static let disablesAnimationsBit: UInt8 = 1 << 0
    private static let preservesVelocityBit: UInt8 = 1 << 1
    private static let disablesScrollAdjustmentBit: UInt8 = 1 << 2
    private static let isContinuousBit: UInt8 = 1 << 3
    private static let tracksVelocityBit: UInt8 = 1 << 4
    private static let dismissesDestructivelyBit: UInt8 = 1 << 5

    private func flag(_ bit: UInt8) -> Bool { flags & bit != 0 }

    private mutating func setFlag(_ bit: UInt8, _ on: Bool) {
        flags = on ? flags | bit : flags & ~bit
    }

    /// Whether animations in the affected subtree are suppressed.
    ///
    /// Set on a *subtree* (via `View.transaction(_:)`) to opt part of the tree
    /// out of an ambient animation — the header should not slide just because
    /// the list below it did.
    public var disablesAnimations: Bool {
        get { flag(Self.disablesAnimationsBit) }
        set { setFlag(Self.disablesAnimationsBit, newValue) }
    }

    /// Whether a programmatic change to a scroll position, made under this
    /// transaction, leaves a scroll already in progress moving. Matches
    /// SwiftUI's property of the same name; `false` by default, as there.
    ///
    /// Recorded, and met by the medium: a terminal's scrolling comes in
    /// discrete steps and keeps no momentum, so no scroll is ever still moving
    /// for a programmatic change to stop or to spare.
    public var scrollPositionUpdatePreservesVelocity: Bool {
        get { flag(Self.preservesVelocityBit) }
        set { setFlag(Self.preservesVelocityBit, newValue) }
    }

    /// Whether the change is one of a stream of them, rather than a single
    /// step.
    ///
    /// `true` if a continuous action created the transaction — dragging a
    /// slider, holding a stepper's arrow — and `false` for a single one, like
    /// a button press. Set by whoever makes the change, and read by whatever
    /// wants to treat a stream of changes differently from one.
    public var isContinuous: Bool {
        get { flag(Self.isContinuousBit) }
        set { setFlag(Self.isContinuousBit, newValue) }
    }

    // See `SwiftUI API completion decisions.md`, B55.
    /// Whether values changed under this transaction should have their speed
    /// noted, for a later animation to start from.
    ///
    /// SwiftUI accumulates the velocity of values changed under such a
    /// transaction, so that a later animation can start from it. TUI's
    /// animations are closed-form functions of elapsed time that start at
    /// rest — a spring retargeted mid-flight restarts from where its picture
    /// is, without its speed — so there is no velocity to track, and this is
    /// recorded for whoever reads the transaction and changes nothing else.
    public var tracksVelocity: Bool {
        get { flag(Self.tracksVelocityBit) }
        set { setFlag(Self.tracksVelocityBit, newValue) }
    }

    /// Where `dismissBehavior` keeps its one bit — whether a window is
    /// dismissed under this transaction even with a presentation up — the
    /// property and its type being declared above this module, beside the
    /// window actions they qualify.
    package var dismissesDestructively: Bool {
        get { flag(Self.dismissesDestructivelyBit) }
        set { setFlag(Self.dismissesDestructivelyBit, newValue) }
    }

    /// Where TUI's `scrollContentOffsetAdjustmentBehavior` keeps its one
    /// bit: whether a scroll view's own offset adjustments are off for the
    /// change.
    package var disablesScrollContentOffsetAdjustment: Bool {
        get { flag(Self.disablesScrollAdjustmentBit) }
        set { setFlag(Self.disablesScrollAdjustmentBit, newValue) }
    }

    /// Where TUI's `scrollTargetAnchor` keeps its point: the property is
    /// declared beside `UnitPoint`, which lives above this module.
    ///
    /// Kept to a hundredth, within ±1.27 — a hundredth of a viewport is finer
    /// than a row of any terminal, and an anchor is a fraction of one.
    package var scrollTargetAnchorStorage: (x: Double, y: Double)? {
        get {
            guard scrollAnchorX != .min else { return nil }
            return (Double(scrollAnchorX) / 100, Double(scrollAnchorY) / 100)
        }
        set {
            guard let point = newValue else {
                (scrollAnchorX, scrollAnchorY) = (.min, 0)
                return
            }
            func hundredths(_ value: Double) -> Int8 {
                guard value.isFinite else { return 0 }
                // -127, not -128: `Int8.min` is the "no anchor" mark.
                return Int8(clamping: max(-127, min(127, Int(clamping: (value * 100).rounded()))))
            }
            (scrollAnchorX, scrollAnchorY) = (hundredths(point.x), hundredths(point.y))
        }
    }

    /// The switches two updates may differ in and still be one: `isContinuous`
    /// and the velocity switches say how a change came about, and start or
    /// stop nothing a frame draws.
    private static let bitsOfOneUpdate = ~(isContinuousBit | tracksVelocityBit | preservesVelocityBit)

    // Probe: Tools/SwiftUIProbes/Transactions of observed changes/txn2.out
    // (SwiftUI merges two `withAnimation` scopes of one animation).
    /// Whether a change made under this transaction and one made under `other`
    /// can be drawn by one update: they animate alike, as SwiftUI merges two
    /// `withAnimation` scopes of one animation, and
    /// carry nothing else that tells them apart.
    ///
    /// Not `==`. A slider's every tick is made under `isContinuous`, which is
    /// no reason to draw it apart from a plain change beside it.
    package func updatesAlike(_ other: Self) -> Bool {
        effectiveAnimation == other.effectiveAnimation
            && flags & Self.bitsOfOneUpdate == other.flags & Self.bitsOfOneUpdate
            && scrollAnchorX == other.scrollAnchorX && scrollAnchorY == other.scrollAnchorY
            && TransactionExtras.equal(extras, other.extras)
    }

    /// Creates a transaction with no animation.
    public init() {}

    /// Creates a transaction that animates its change.
    public init(animation: Animation?) {
        self.animation = animation
    }

    // Not public. Could be public, as a read-only property, if a view that draws its own cells needs to know
    // which transaction is in force.
    /// The animation this transaction actually applies — `nil` when it names
    /// none, or when the subtree has opted out.
    @usableFromInline package var effectiveAnimation: Animation? {
        disablesAnimations ? nil : animation
    }

    /// Reads or writes the value a custom key stores in this transaction, or
    /// the key's default if it stores none.
    ///
    /// Create custom transaction values by defining a key that conforms to
    /// ``TransactionKey``, and then using that key with this subscript:
    ///
    /// ```swift
    /// private struct MyTransactionKey: TransactionKey {
    ///     static let defaultValue = false
    /// }
    ///
    /// extension Transaction {
    ///     var myCustomValue: Bool {
    ///         get { self[MyTransactionKey.self] }
    ///         set { self[MyTransactionKey.self] = newValue }
    ///     }
    /// }
    /// ```
    public subscript<K: TransactionKey>(key: K.Type) -> K.Value {
        get {
            guard let stored = extras?.values[ObjectIdentifier(key)]?.value as? K.Value else {
                return K.defaultValue
            }
            return stored
        }
        set {
            uniqueExtras().values[ObjectIdentifier(key)] = TransactionValue(newValue, of: key)
        }
    }

    /// The completions waiting on this change, in the order they were added.
    package var completions: [AnimationCompletion] { extras?.completions ?? [] }

    /// Adds `completion` — see ``addAnimationCompletion(criteria:_:)``.
    mutating func appendCompletion(_ completion: AnimationCompletion) {
        uniqueExtras().completions.append(completion)
    }

    /// The extras, made unique to this copy and created if there were none —
    /// the copy-on-write step of every mutation that reaches them.
    private mutating func uniqueExtras() -> TransactionExtras {
        if let extras, isKnownUniquelyReferenced(&self.extras) { return extras }
        let unique = extras.map(TransactionExtras.init(copying:)) ?? TransactionExtras()
        extras = unique
        return unique
    }

    // Not `==`: an explicit `==` is one more overload in every `a == b` an importer type-checks (Q-API-1, 2026-12-13).
    /// Two transactions are equal when every field is, and every custom value
    /// is: the same value set once (a copy of the transaction), or two values
    /// their key's `_valuesEqual(_:_:)` calls equal. A value
    /// whose type is not `Equatable` is equal only to itself.
    @_implements(Equatable, ==(_:_:))
    public static func _isEqual(_ lhs: Self, _ rhs: Self) -> Bool {
        lhs.animation == rhs.animation && lhs.flags == rhs.flags
            && lhs.scrollAnchorX == rhs.scrollAnchorX && lhs.scrollAnchorY == rhs.scrollAnchorY
            && TransactionExtras.equal(lhs.extras, rhs.extras)
    }
}

// MARK: - Custom values

/// A key that names a value of your own carried by a ``Transaction``, with
/// the value it has when none was set.
///
/// You can create custom transaction values by extending ``Transaction`` with
/// new properties. First declare a new transaction key type and specify a value
/// for the required ``defaultValue`` property:
///
/// ```swift
/// private struct MyTransactionKey: TransactionKey {
///     static let defaultValue = false
/// }
/// ```
///
/// Then use the key to define a new transaction value property, and set it for
/// a change with ``withTransaction(_:_:_:)``:
///
/// ```swift
/// withTransaction(\.myCustomValue, true) {
///     isActive.toggle()
/// }
/// ```
///
/// To use the value from inside a view or one of its descendants, read it in a
/// ``View/transaction(_:)`` modifier.
public protocol TransactionKey {
    /// The associated type representing the type of the transaction key's
    /// value.
    associatedtype Value

    /// The default value for the transaction key.
    static var defaultValue: Value { get }

    /// Whether two values of this key are the same — what makes two
    /// transactions equal. Not to be implemented by hand: a key whose `Value`
    /// is `Equatable` compares with `==`, and any other compares unequal (a
    /// value set once is still equal to itself, as a copy of the transaction
    /// carries the same value).
    static func _valuesEqual(_ lhs: Value, _ rhs: Value) -> Bool
}

extension TransactionKey {
    /// A value that cannot be compared is not known to equal another.
    public static func _valuesEqual(_ lhs: Value, _ rhs: Value) -> Bool {
        false
    }
}

extension TransactionKey where Value: Equatable {
    /// An `Equatable` value compares with `==`.
    public static func _valuesEqual(_ lhs: Value, _ rhs: Value) -> Bool {
        lhs == rhs
    }
}

/// One custom value, with its key's comparison.
private struct TransactionValue {
    let value: Any

    /// Whether `value` equals another value of the same key, erased.
    let equals: (Any) -> Bool

    /// The value set once: what a copy of the transaction shares, so a value
    /// that cannot be compared is still equal to itself.
    let identity = TransactionValueIdentity()

    init<K: TransactionKey>(_ value: K.Value, of _: K.Type) {
        self.value = value
        equals = { other in
            guard let other = other as? K.Value else { return false }
            return K._valuesEqual(value, other)
        }
    }
}

/// What tells one setting of a value from another.
private final class TransactionValueIdentity {}

/// The part of a ``Transaction`` held by reference: its custom values.
///
/// `@unchecked Sendable` because a key's value need not be `Sendable`, as in
/// SwiftUI, whose `TransactionKey.Value` is unconstrained and whose `Transaction`
/// is explicitly not `Sendable`, while a transaction here must be, to be the
/// task local ``Transaction/ambient``: the scope a `withTransaction` has to
/// reach a state write in, on whatever thread that runs. A lock would not do:
/// a `Mutex` will not hand a non-`Sendable` value out, and a key's value has to
/// come out of it.
final class TransactionExtras: @unchecked Sendable {  // swiftlint:disable:this concurrency_escape
    fileprivate var values: [ObjectIdentifier: TransactionValue] = [:]

    /// The completions waiting on the change. See `AnimationCompletion`.
    var completions: [AnimationCompletion] = []

    init() {}

    /// A copy, for a transaction about to change what it shares.
    init(copying other: TransactionExtras) {
        values = other.values
        completions = other.completions
    }

    /// Whether two transactions' extras say the same thing — `nil` and empty
    /// alike saying nothing. Completions are the same only if they are the
    /// same handlers.
    static func equal(_ lhs: TransactionExtras?, _ rhs: TransactionExtras?) -> Bool {
        if lhs === rhs { return true }
        let leftCompletions = lhs?.completions ?? []
        let rightCompletions = rhs?.completions ?? []
        guard leftCompletions.count == rightCompletions.count,
            zip(leftCompletions, rightCompletions).allSatisfy({ $0 === $1 })
        else { return false }
        let left = lhs?.values ?? [:]
        let right = rhs?.values ?? [:]
        guard left.count == right.count else { return false }
        for (key, value) in left {
            guard let other = right[key] else { return false }
            guard value.identity === other.identity || value.equals(other.value) else { return false }
        }
        return true
    }
}

// MARK: - The ambient transaction

extension Transaction {
    /// The transaction in force for changes made right now, or `nil` outside
    /// any ``withTransaction(_:_:isolation:)`` scope.
    ///
    /// A task local rather than a global for the reason
    /// `StateRegistration.activeEnvironment` is: the scoping the mechanism
    /// wants *is* "for the duration of this call, and nested", and a global
    /// cannot express that safely under concurrency. It also means a change
    /// made from a different task — a `.task` firing mid-animation — is
    /// correctly *not* part of the transaction, which is what SwiftUI does too.
    @usableFromInline @TaskLocal package static var ambient: Transaction?
}

/// Runs `body` with `transaction` in force, so any state change it makes is
/// rendered under that transaction.
///
/// The mechanism ``withAnimation(_:_:)`` is built from. Use it directly to set
/// something other than the animation — `disablesAnimations`, most usefully:
///
/// ```swift
/// var transaction = Transaction()
/// transaction.disablesAnimations = true
/// withTransaction(transaction) { selection = item }   // no animation, ever
/// ```
///
/// Nesting works by construction: the inner scope shadows the outer one, and
/// the outer transaction is restored when it returns.
///
/// A completion on `transaction` (``Transaction/addAnimationCompletion(criteria:_:)``)
/// that no state change in `body` claimed — `body` changed nothing, so the
/// change started no animations — runs as soon as `body` returns, as SwiftUI
/// documents. One the enclosing transaction already carried belongs to the
/// enclosing call, which decides.
///
/// Changes made under different transactions are drawn by different updates,
/// in the order they were made, as SwiftUI's are: each animates under its own
/// transaction, whichever body reads them. So the app whose work this is
/// (`AmbientApp`) hears of the scope as it begins, when a change waiting under
/// another transaction is walked before `body` runs, and as it ends, when an
/// `@Observable` change `body` made is walked before anything after the scope
/// can write again (`AppState.transactionScopeWillBegin(_:)`).
///
/// `isolation` is beyond SwiftUI's signature, and defaulted: it tells this
/// function, which is not itself on the main actor, whether a completion that
/// has to run now can.
///
/// - Returns: Whatever `body` returns.
public func withTransaction<Result>(
    _ transaction: Transaction, _ body: () throws -> Result,
    isolation: isolated (any Actor)? = #isolation
) rethrows -> Result {
    let enclosing = transaction.completions.isEmpty ? [] : Transaction.ambient?.completions ?? []
    let app = AmbientApp.renderState
    app?.transactionScopeWillBegin(transaction)
    defer {
        // First: the walk of what `body` changed places the completions, or
        // the app claims them for the change it takes this transaction for.
        app?.transactionScopeEnded(transaction)
        for completion in transaction.completions
        where !completion.isClaimed && !enclosing.contains(where: { $0 === completion }) {
            completion.fire(from: isolation)
        }
    }
    return try Transaction.$ambient.withValue(transaction, operation: body)
}

/// Runs `body` with one property of the transaction set to `value`, and
/// returns what `body` returned.
///
/// The transaction in force is the one around the call, if there is one, with
/// `keyPath` set — so the value composes with an enclosing
/// ``withAnimation(_:_:)`` rather than replacing it:
///
/// ```swift
/// withTransaction(\.myCustomValue, true) {
///     isActive.toggle()
/// }
/// ```
///
/// - Parameters:
///   - keyPath: The property of ``Transaction`` to set.
///   - value: What to set it to while `body` runs.
///   - body: The code that makes the change.
/// - Returns: Whatever `body` returns.
public func withTransaction<R, V>(
    _ keyPath: WritableKeyPath<Transaction, V>, _ value: V, _ body: () throws -> R
) rethrows -> R {
    var transaction = Transaction.ambient ?? Transaction()
    transaction[keyPath: keyPath] = value
    return try withTransaction(transaction, body)
}

/// Runs `body` with `animation` in force, so any state change it makes is
/// rendered as a movement from the old value to the new one rather than as a
/// jump.
///
/// ```swift
/// withAnimation(.easeInOut(duration: 0.3)) {
///     isExpanded.toggle()
/// }
/// ```
///
/// The change itself is immediate — `isExpanded` is `true` the instant the
/// closure returns, and every event handler and every `if` in every body sees
/// `true`. What lags is the *picture*: views that nominated something
/// continuous about themselves (see ``Animatable``) are rendered at values
/// between the old and the new until the animation ends.
///
/// Only changes made *synchronously, on this task*, inside the closure are part
/// of the animation. An `await` inside it, or work handed to another task, is
/// a separate change and is not animated — the same rule SwiftUI has, and for
/// the same reason: the transaction is scoped to the call, not to the clock.
///
/// - Parameters:
///   - animation: How to animate the change. `nil` makes the change explicitly
///     *un*-animated, overriding any surrounding ``withAnimation(_:_:)``.
///   - body: The changes to animate.
/// - Returns: Whatever `body` returns.
public func withAnimation<Result>(
    _ animation: Animation? = .default, _ body: () throws -> Result
) rethrows -> Result {
    try withTransaction(Transaction(animation: animation), body)
}
