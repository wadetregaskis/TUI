//  🖥️ TUI — A Terminal UI framework for Swift
//  GestureState.swift
//
//  SwiftUI's `@GestureState`: view state a gesture writes while it runs and
//  that goes back to its initial value when the gesture ends, however it ends.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

/// View state that a gesture writes while it runs, and that springs back to
/// its initial value as soon as the gesture is over.
///
/// Mark a property `@GestureState`, then give its projected value (`$name`) to
/// a gesture's ``Gesture/updating(_:body:)``, whose closure writes to it. You
/// never reset it yourself, so it suits short-lived state such as "the
/// pointer is down here" or "this row is being dragged".
///
/// ```swift
/// struct SimpleLongPressGestureView: View {
///     @GestureState private var isDetectingLongPress = false
///
///     var longPress: some Gesture {
///         LongPressGesture(minimumDuration: 3)
///             .updating($isDetectingLongPress) { currentState, gestureState, transaction in
///                 gestureState = currentState
///             }
///     }
///
///     var body: some View {
///         Text(isDetectingLongPress ? "Pressing" : "Press me")
///             .gesture(longPress)
///     }
/// }
/// ```
///
/// The reset happens when the gesture ends, fails or is cancelled by another
/// gesture taking the pointer, before any `onEnded` action runs (the order
/// measured on macOS 15.8) — and only for a gesture that wrote the state.
@propertyWrapper
public struct GestureState<Value>: DynamicProperty {
    /// The storage, bound to the view's identity like any `@State`.
    fileprivate var state: State<Value>

    /// What the property goes back to.
    fileprivate let initialValue: Value

    /// Called with the value being reset, to choose the reset's transaction.
    fileprivate let reset: (Value, inout Transaction) -> Void

    /// Makes gesture state that starts at, and returns to, `wrappedValue`.
    ///
    /// - Parameter wrappedValue: The value the property holds whenever no
    ///   gesture is writing it.
    public init(wrappedValue: Value) {
        self.init(wrappedValue: wrappedValue, resetTransaction: Transaction())
    }

    /// Makes gesture state that starts at, and returns to, `initialValue`.
    ///
    /// - Parameter initialValue: The value the property holds whenever no
    ///   gesture is writing it.
    public init(initialValue: Value) {
        self.init(wrappedValue: initialValue, resetTransaction: Transaction())
    }

    /// Makes gesture state that is reset in a transaction of your choosing.
    ///
    /// - Parameters:
    ///   - wrappedValue: The value the property holds whenever no gesture is
    ///     writing it.
    ///   - resetTransaction: The transaction the reset is made in, which
    ///     decides whether it animates.
    public init(wrappedValue: Value, resetTransaction: Transaction) {
        self.init(wrappedValue: wrappedValue) { _, transaction in transaction = resetTransaction }
    }

    /// Makes gesture state that is reset in a transaction of your choosing.
    ///
    /// - Parameters:
    ///   - initialValue: The value the property holds whenever no gesture is
    ///     writing it.
    ///   - resetTransaction: The transaction the reset is made in, which
    ///     decides whether it animates.
    public init(initialValue: Value, resetTransaction: Transaction) {
        self.init(wrappedValue: initialValue, resetTransaction: resetTransaction)
    }

    /// Makes gesture state whose reset transaction a closure decides.
    ///
    /// - Parameters:
    ///   - wrappedValue: The value the property holds whenever no gesture is
    ///     writing it.
    ///   - reset: A closure that is handed the value being reset and may
    ///     adjust the transaction the reset is made in.
    public init(wrappedValue: Value, reset: @escaping (Value, inout Transaction) -> Void) {
        self.state = State(wrappedValue: wrappedValue)
        self.initialValue = wrappedValue
        self.reset = reset
    }

    /// Makes gesture state whose reset transaction a closure decides.
    ///
    /// - Parameters:
    ///   - initialValue: The value the property holds whenever no gesture is
    ///     writing it.
    ///   - reset: A closure that is handed the value being reset and may
    ///     adjust the transaction the reset is made in.
    public init(initialValue: Value, reset: @escaping (Value, inout Transaction) -> Void) {
        self.init(wrappedValue: initialValue, reset: reset)
    }

    /// The current value: whatever the gesture last wrote, or the initial
    /// value when no gesture is under way.
    public var wrappedValue: Value {
        state.wrappedValue
    }

    /// A binding to the gesture state property — the gesture state itself,
    /// which ``Gesture/updating(_:body:)`` takes.
    public var projectedValue: GestureState<Value> {
        self
    }

    /// Nothing to do before the body runs: the storage is bound with the
    /// view's other state.
    public mutating func update() {}

    // MARK: Writing

    /// Writes `value` as a gesture's update, in `transaction`.
    @MainActor
    func write(_ value: Value, transaction: Transaction) {
        let state = self.state
        withTransaction(transaction) { state.wrappedValue = value }
    }

    /// Puts the initial value back, in the transaction `reset` chooses.
    @MainActor
    func resetToInitialValue() {
        var transaction = Transaction()
        reset(state.wrappedValue, &transaction)
        write(initialValue, transaction: transaction)
    }
}

/// Its `@State` is bound with the view's, but its `update()` does nothing, so
/// a view holding it is not one whose app properties are updated.
extension GestureState: FrameworkPropertyContainer {}

extension GestureState where Value: ExpressibleByNilLiteral {
    /// Makes optional gesture state that starts at, and returns to, `nil`.
    ///
    /// - Parameter resetTransaction: The transaction the reset is made in,
    ///   which decides whether it animates.
    public init(resetTransaction: Transaction = Transaction()) {
        self.init(wrappedValue: nil, resetTransaction: resetTransaction)
    }

    /// Makes optional gesture state that returns to `nil`, in a transaction
    /// a closure decides.
    ///
    /// - Parameter reset: A closure that is handed the value being reset and
    ///   may adjust the transaction the reset is made in.
    public init(reset: @escaping (Value, inout Transaction) -> Void) {
        self.init(wrappedValue: nil, reset: reset)
    }
}

// MARK: - updating(_:body:)

extension Gesture {
    /// Lets this gesture write a ``GestureState`` property while it runs.
    ///
    /// - Parameters:
    ///   - state: The projected value (`$name`) of a view's ``GestureState``
    ///     property.
    ///   - body: Called with each new value the gesture reports. Its
    ///     arguments are that value, the property's current value to change
    ///     in place, and the transaction the change is made in.
    /// - Returns: This gesture, writing `state` through `body` while it runs.
    ///   However it finishes — success, failure or cancellation — `state`
    ///   goes back to its initial value.
    nonisolated public func updating<State>(
        _ state: GestureState<State>,
        body: @escaping (Value, inout State, inout Transaction) -> Void
    ) -> GestureStateGesture<Self, State> {
        GestureStateGesture(base: self, state: state, body: body)
    }
}

/// A gesture that writes a ``GestureState`` property as it runs — what
/// ``Gesture/updating(_:body:)`` returns.
nonisolated public struct GestureStateGesture<Base: Gesture, State>: Gesture {
    /// The same value as ``base`` reports.
    public typealias Value = Base.Value

    /// This gesture is primitive, so it has no body.
    public typealias Body = Never

    /// The gesture whose values are written.
    public var base: Base

    /// The property written while the gesture runs.
    public var state: GestureState<State>

    /// The closure that turns each of `base`'s values into a change to
    /// `state`, in a transaction it may adjust.
    public var body: (GestureStateGesture<Base, State>.Value, inout State, inout Transaction) -> Void

    /// Makes a gesture that writes `state` through `body` while `base` runs.
    ///
    /// - Parameters:
    ///   - base: The gesture to follow.
    ///   - state: The ``GestureState`` property to write.
    ///   - body: Called with each new value `base` reports, to change the
    ///     state.
    public init(
        base: Base, state: GestureState<State>,
        body: @escaping (GestureStateGesture<Base, State>.Value, inout State, inout Transaction) -> Void
    ) {
        self.base = base
        self.state = state
        self.body = body
    }

    @MainActor public static func _makeGesture(gesture: Self, inputs: _GestureInputs) -> _GestureOutputs<Value> {
        let node = inputs.node { GestureStateGestureNode<Value, State>() }
        node.child = Base._makeGesture(gesture: gesture.base, inputs: inputs.child(0)).node
        node.state = gesture.state
        node.update = gesture.body
        return _GestureOutputs(node)
    }
}

// MARK: - Recognizer

/// Writes the gesture's value into a `@GestureState` while it runs, and resets
/// it when the gesture is over.
final class GestureStateGestureNode<Value, State>: PassThroughGestureNode<Value> {
    var state: GestureState<State>?
    var update: (Value, inout State, inout Transaction) -> Void = { _, _, _ in }

    /// The child's report this node last wrote.
    private var writtenVersion: Int?

    /// Whether the gesture under way has written the state, and so owes it a
    /// reset.
    private var touched = false

    override func deliverOwn() {
        guard let state else { return }
        switch phase {
        case .possible, .active:
            guard let value, writtenVersion != version else { return }
            writtenVersion = version
            var current = state.wrappedValue
            var transaction = Transaction()
            update(value, &current, &transaction)
            state.write(current, transaction: transaction)
            touched = true
        case .ended, .failed, .idle:
            writtenVersion = nil
            guard touched else { return }
            touched = false
            state.resetToInitialValue()
        }
    }

    override func receive(_ input: GestureInput, deliver: Bool) {
        super.receive(input, deliver: deliver)
        // A reset is owed whatever is holding delivery back: it undoes a write
        // that was delivered, never one that was not.
        if !deliver, phase.isTerminal, touched { deliverOwn() }
    }
}
