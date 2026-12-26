//  🖥️ TUI — A Terminal UI framework for Swift
//  Binding.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Binding

/// A two-way connection to a mutable value.
///
/// `Binding` provides read and write access to a value owned elsewhere,
/// connecting interactive controls to state owned by a parent view or model.
///
/// ```swift
/// struct PreferencesView: View {
///     @State private var autoSave = true
///
///     var body: some View {
///         Toggle("Auto-save", isOn: $autoSave)
///     }
/// }
/// ```
@propertyWrapper
@dynamicMemberLookup
public struct Binding<Value> {
    /// The getter for the value.
    private let getValue: () -> Value

    /// The setter for the value.
    private let setValue: (Value) -> Void

    /// The transaction writes through this binding are made under, or `nil`
    /// for "whatever is ambient".
    ///
    /// Optional, where ``transaction`` is not: an empty `Transaction` is a
    /// STATEMENT — "this change is not animated, whatever the caller said" —
    /// and a plain binding must not make it. Stored as `nil`, a write inside
    /// `withAnimation { … }` is animated; stored as `Transaction()`, it would
    /// silently override the caller. Same third-state shape as `\.font`'s
    /// `Font??`.
    private var declaredTransaction: Transaction?

    /// The transaction writes through this binding are made under.
    ///
    /// Reads as an empty transaction until one is set, which is what SwiftUI
    /// reports for a binding that has never been given one.
    public var transaction: Transaction {
        get { declaredTransaction ?? Transaction() }
        set { declaredTransaction = newValue }
    }

    /// The current value.
    public var wrappedValue: Value {
        get {
            // A control reads its binding in its core, outside any body: noted,
            // during a walk, to be read again under a scope that asks for a
            // frame when it changes (`BindingReads`, FrameObservation.swift).
            BindingReads.note(getValue)
            return getValue()
        }
        nonmutating set {
            guard let declaredTransaction else {
                setValue(newValue)
                return
            }
            withTransaction(declaredTransaction) { setValue(newValue) }
        }
    }

    /// The binding itself (for projectedValue access).
    public var projectedValue: Binding<Value> {
        self
    }

    /// Creates a binding with custom getter and setter.
    ///
    /// - Parameters:
    ///   - get: The getter closure.
    ///   - set: The setter closure.
    public init(get: @escaping () -> Value, set: @escaping (Value) -> Void) {
        self.getValue = get
        self.setValue = set
    }

    /// Creates a binding whose setter is handed the transaction each write is
    /// made under — mirrors SwiftUI's `init(get:set:)` with a
    /// `(Value, Transaction)` setter.
    ///
    /// The transaction is this binding's own where it was given one
    /// (``transaction(_:)``, ``animation(_:)``), else the one in force where
    /// the write was made — a `withAnimation` around it — else an empty one.
    ///
    /// - Parameters:
    ///   - get: The getter closure.
    ///   - set: The setter closure, handed the value and its transaction.
    public init(get: @escaping () -> Value, set: @escaping (Value, Transaction) -> Void) {
        self.getValue = get
        // A binding's own transaction is in force here too: `wrappedValue`
        // writes through `withTransaction` when it has one.
        self.setValue = { set($0, Transaction.ambient ?? Transaction()) }
    }

    /// Creates a constant binding that never changes.
    ///
    /// - Parameter value: The constant value.
    /// - Returns: A binding that always returns the given value.
    public static func constant(_ value: Value) -> Binding<Value> {
        Self(get: { value }, set: { _ in })
    }

    /// Creates a binding from an existing binding's projected value.
    ///
    /// Mirrors SwiftUI's `Binding(projectedValue:)`; used by generic code and
    /// macros that re-wrap a `$value` projection.
    ///
    /// - Parameter projectedValue: The binding to wrap.
    public init(projectedValue: Binding<Value>) {
        self = projectedValue
    }

    /// A binding whose writes are made under `animation`, so a control that
    /// knows nothing about animation still animates what it changes.
    ///
    /// ```swift
    /// Toggle("Expanded", isOn: $isExpanded.animation(.easeInOut))
    /// ```
    ///
    /// The third place an animation can be stated, and the one for when
    /// neither the change nor the view is yours to annotate: the *binding* is.
    /// Reads are untouched — only the write is wrapped.
    ///
    /// - Parameter animation: How to animate changes made through the returned
    ///   binding. `nil` makes them explicitly un-animated.
    /// - Returns: A binding that writes inside ``withAnimation(_:_:)``.
    public func animation(_ animation: Animation? = .default) -> Self {
        // Through the transaction, because that is what it IS —
        // `withAnimation(a)` is `withTransaction(Transaction(animation: a))`,
        // so writing the wrapping by hand here was the same mechanism spelled
        // twice. `nil` still means explicitly un-animated: it is a stated
        // transaction whose animation is none, not the absence of one.
        transaction(Transaction(animation: animation))
    }

    /// A binding whose writes are made under `transaction`.
    ///
    /// The general form of ``animation(_:)`` — reach for it when the thing to
    /// state is not the animation but `disablesAnimations`, so a control's
    /// writes opt out of whatever the caller is animating.
    ///
    /// Reads are untouched; only the write is wrapped.
    ///
    /// - Parameter transaction: The context to write under.
    /// - Returns: A binding that writes inside ``withTransaction(_:_:isolation:)``.
    public func transaction(_ transaction: Transaction) -> Binding<Value> {
        var copy = self
        copy.transaction = transaction
        return copy
    }

    /// Derives a binding to a sub-property of the wrapped value via key path.
    ///
    /// This is what makes `$model.field` work: writing to the derived binding
    /// reads the parent value, mutates the addressed member, and writes the
    /// whole value back through this binding's setter. Matches SwiftUI's
    /// `@dynamicMemberLookup` `Binding` exactly. A `ReferenceWritableKeyPath`
    /// is a `WritableKeyPath`, so reference members work through this subscript
    /// too.
    public subscript<Subject>(
        dynamicMember keyPath: WritableKeyPath<Value, Subject>
    ) -> Binding<Subject> {
        Binding<Subject>(
            get: { self.wrappedValue[keyPath: keyPath] },
            set: { newValue in self.wrappedValue[keyPath: keyPath] = newValue }
        )
    }
}
