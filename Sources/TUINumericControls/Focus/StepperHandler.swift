//  🖥️ TUI — A Terminal UI framework for Swift
//  StepperHandler.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation

/// The value-type-erased surface of a stepper's focus handler.
///
/// This lets ``Stepper`` and `_StepperCore` stay non-generic over the value
/// type `V` — matching SwiftUI's `Stepper<Label>`, which also erases `V` — while
/// still driving the generic ``StepperHandler`` for keyboard/mouse stepping.
/// The one `V`-typed piece (the value binding) is refreshed separately through
/// a closure captured where `V` is statically known.
protocol StepperDriving: Focusable {
    var canBeFocused: Bool { get set }
    var shiftStepMultiplier: Int { get set }
    var onIncrement: (() -> Void)? { get set }
    var onDecrement: (() -> Void)? { get set }
    var onEditingChanged: ((Bool) -> Void)? { get set }
    /// Whether a step up does anything: see ``StepperHandler/canIncrement``.
    var canIncrement: Bool { get }
    /// Whether a step down does anything: see ``StepperHandler/canDecrement``.
    var canDecrement: Bool { get }
    func increment(times: Int)
    func decrement(times: Int)
    /// See ``StepperHandler/beginEditingIfNeeded()`` — a requirement so the
    /// view's mouse closure, which holds this existential rather than the
    /// concrete handler, can report the gesture it is driving.
    func beginEditingIfNeeded()
    func endEditingIfNeeded()
}

/// A focus handler for stepper components.
///
/// `StepperHandler` manages value changes and keyboard input for `Stepper`.
/// It handles:
/// - Increment/decrement via arrow keys or +/-
/// - Jump to min/max via Home/End (when bounds are defined)
/// - Clamping values to the defined range
///
/// ## Keyboard Controls
///
/// | Key | Action |
/// |-----|--------|
/// | `->` or `+` | Increment by step |
/// | `<-` or `-` | Decrement by step |
/// | `Home` | Jump to minimum (if bounds defined) |
/// | `End` | Jump to maximum (if bounds defined) |
final class StepperHandler<V: Strideable>: PersistedFocusable where V.Stride: SignedNumeric {
    /// The unique identifier for this focusable element.
    var focusID: String

    /// ``PersistedFocusable``: answers to `focusID` from now on.
    func repoint(focusID: String) { self.focusID = focusID }

    /// The binding to the current value.
    var value: Binding<V>

    /// The optional range of valid values.
    ///
    /// Mutable because the handler PERSISTS across renders while the view's
    /// declared range may not: a `Stepper(value:in:)` whose range derives
    /// from other state (e.g. a ceiling that depends on a mode picker) must
    /// clamp against the range the CURRENT render declared, not the one in
    /// force when the handler was first created. Refreshed every render via
    /// `syncValue` alongside the value binding.
    var bounds: ClosedRange<V>?

    /// The step size for increment/decrement. Mutable for the same reason
    /// as ``bounds``.
    var step: V.Stride

    /// How many steps a Shift-accelerated arrow press takes. Set from
    /// `environment.shiftStepMultiplier` during render (default 5); a plain arrow
    /// (and the `+`/`-` keys) take one. See ``View/shiftStepMultiplier(_:)``.
    var shiftStepMultiplier: Int = 5

    /// Whether this element can currently receive focus.
    var canBeFocused: Bool

    /// Callback triggered when increment is requested.
    var onIncrement: (() -> Void)?

    /// Callback triggered when decrement is requested.
    var onDecrement: (() -> Void)?

    /// Callback triggered when editing begins or ends.
    ///
    /// A span, not an event: a pointer HOLD on an arrow (press to release), a wheel notch, or an
    /// arrow key. The pointer's span ends with its
    /// release; a wheel notch and a key have no release, so theirs ends when
    /// the control loses focus. Idempotent at both edges — see
    /// ``beginEditingIfNeeded()``.
    var onEditingChanged: ((Bool) -> Void)?

    /// Whether this is the handler of a stepper made from callbacks, with no
    /// value of its own.
    ///
    /// Said at creation, not read off the callbacks: a value stepper has
    /// neither callback and steps its value both ways, where a callbacks
    /// stepper with one callback steps one way and not the other.
    let stepsByCallbacks: Bool

    /// Whether a step up does anything. `false` only for a callbacks stepper
    /// with no `onIncrement`: that side is disabled, as SwiftUI's button is.
    var canIncrement: Bool { !stepsByCallbacks || onIncrement != nil }

    /// Whether a step down does anything. See ``canIncrement``.
    var canDecrement: Bool { !stepsByCallbacks || onDecrement != nil }

    /// Whether the stepper is currently being edited.
    private var isEditing = false

    /// Creates a stepper handler with a value binding.
    ///
    /// - Parameters:
    ///   - focusID: The unique focus identifier.
    ///   - value: The binding to the current value.
    ///   - bounds: The optional range of valid values.
    ///   - step: The step size for changes.
    ///   - canBeFocused: Whether this element can receive focus. Defaults to `true`.
    init(
        focusID: String,
        value: Binding<V>,
        bounds: ClosedRange<V>? = nil,
        step: V.Stride,
        canBeFocused: Bool = true
    ) {
        self.focusID = focusID
        self.value = value
        self.bounds = bounds
        self.step = step
        self.canBeFocused = canBeFocused
        self.stepsByCallbacks = false
    }

    /// Creates a stepper handler with custom increment/decrement callbacks.
    ///
    /// A direction with no callback does nothing: its key, its wheel notch and
    /// its arrow are dead, and no edit begins for them.
    ///
    /// - Parameters:
    ///   - focusID: The unique focus identifier.
    ///   - onIncrement: Callback when increment is requested.
    ///   - onDecrement: Callback when decrement is requested.
    ///   - canBeFocused: Whether this element can receive focus. Defaults to `true`.
    init(
        focusID: String,
        onIncrement: (() -> Void)?,
        onDecrement: (() -> Void)?,
        canBeFocused: Bool = true
    ) where V: ExpressibleByIntegerLiteral, V.Stride: ExpressibleByIntegerLiteral {
        self.focusID = focusID
        // A value nothing reads or writes: every step is a callback's, or
        // nothing (`canIncrement`, `canDecrement`).
        var dummy: V?
        self.value = Binding(
            get: { dummy ?? 0 },
            set: { dummy = $0 }
        )
        self.bounds = nil
        self.step = 1
        self.canBeFocused = canBeFocused
        self.stepsByCallbacks = true
        self.onIncrement = onIncrement
        self.onDecrement = onDecrement
    }
}

// MARK: - Key Event Handling

extension StepperHandler {
    func handleKeyEvent(_ event: KeyEvent) -> Bool {
        // The symbol keys are taken bare only. A Control or Option chord on one
        // is never that symbol: Ctrl-minus (the legacy byte 0x1F, which Ctrl-_
        // and Ctrl-/ also send) is the app's undo, and Option-_ its redo.
        if case .character = event.key, event.ctrl || event.alt { return false }
        // Holding Shift with an arrow steps by the (env-configured) multiplier,
        // for coarse adjustment. (Only the arrow keys carry an explicit Shift
        // flag from the terminal; a typed symbol's Shift is its case, so
        // `+`/`-` keep the single step.)
        let times = event.shift ? max(1, shiftStepMultiplier) : 1
        switch event.key {
        // A direction a callbacks stepper has no callback for is disabled: the
        // key is still the stepper's (it must not move the focus on, any more
        // than at a value's bound), and it neither steps nor begins an edit.
        case .right, .character("+"), .character("="):
            guard canIncrement else { return true }
            beginEditingIfNeeded()
            increment(times: times)
            return true

        case .left, .character("-"), .character("_"):
            guard canDecrement else { return true }
            beginEditingIfNeeded()
            decrement(times: times)
            return true

        case .home:
            if bounds != nil {
                beginEditingIfNeeded()
                jumpToMinimum()
                return true
            }
            return false

        case .end:
            if bounds != nil {
                beginEditingIfNeeded()
                jumpToMaximum()
                return true
            }
            return false

        default:
            return false
        }
    }
}

// MARK: - Value Manipulation

extension StepperHandler {
    /// Increments the value by `times` step sizes (default one). Stepping one at a
    /// time clamps to `bounds` at each move and fires `onIncrement` per step, so a
    /// Shift-accelerated press behaves exactly like that many ordinary presses.
    func increment(times: Int = 1) {
        guard canIncrement else { return }
        for _ in 0..<max(1, times) {
            if let onIncrement {
                onIncrement()
            } else if let bounds {
                // Saturate, then clamp — this does NOT test for overshoot
                // first, as it used to. That guard pivoted off the BOUND
                // (`upperBound - step`), which is trapping arithmetic in its
                // own right: it underflowed whenever the ceiling sat within
                // `step` of the type's MINIMUM, and on an unsigned value type
                // an ordinary `0...2` with `step: 5` was enough. Saturating
                // costs nothing here because a sum that saturated is past
                // every representable bound, so it and the true
                // (unrepresentable) sum clamp to the same answer. The final
                // `min`/`max` still pins the bound and neutralises a NaN value
                // the way it always did.
                let previous = Self.clamped(value.wrappedValue, to: bounds)
                let next = Self.clamped(previous.advancedSaturating(by: step), to: bounds)
                value.wrappedValue = next
                if next == previous { break }
            } else {
                // Unbounded, so there is no clamp to fall back on: saturating
                // is the whole answer, and pins a value already at the type's
                // extreme instead of trapping on the press.
                let previous = value.wrappedValue
                let next = previous.advancedSaturating(by: step)
                value.wrappedValue = next
                if next == previous { break }
            }
        }
    }

    /// Decrements the value by `times` step sizes (default one). See ``increment(times:)``.
    func decrement(times: Int = 1) {
        guard canDecrement else { return }
        let negativeStep = step.negatedSaturating
        for _ in 0..<max(1, times) {
            if let onDecrement {
                onDecrement()
            } else if let bounds {
                // Mirror of `increment`: a step that runs off the bottom of
                // the type saturates at the type's minimum, which is at or
                // below `lowerBound`, so the clamp lands on the floor.
                let previous = Self.clamped(value.wrappedValue, to: bounds)
                let next = Self.clamped(previous.advancedSaturating(by: negativeStep), to: bounds)
                value.wrappedValue = next
                if next == previous { break }
            } else {
                let previous = value.wrappedValue
                let next = previous.advancedSaturating(by: negativeStep)
                value.wrappedValue = next
                if next == previous { break }
            }
        }
    }

    /// Jumps to the minimum value.
    func jumpToMinimum() {
        guard let bounds else { return }
        value.wrappedValue = bounds.lowerBound
    }

    /// Jumps to the maximum value.
    func jumpToMaximum() {
        guard let bounds else { return }
        value.wrappedValue = bounds.upperBound
    }

    /// `value`, or the nearer of `bounds`; the lower for one that isn't a number.
    ///
    /// Where a step starts from. Drawing a stepper writes nothing, as in
    /// SwiftUI, so the app's value can be outside the bounds until a person
    /// steps it: 12 in `1...10` steps down to 9 and up to 10.
    private static func clamped(_ value: V, to bounds: ClosedRange<V>) -> V {
        value > bounds.lowerBound ? min(value, bounds.upperBound) : bounds.lowerBound
    }
}

// MARK: - Overflow-Safe Stepping

extension Strideable where Stride: SignedNumeric {
    /// `advanced(by:)` with the value type's own extremes as a floor and
    /// ceiling instead of a trap.
    ///
    /// This is NOT the stepper's bounds clamp — the caller still pins the
    /// result to its `bounds`; this is the arithmetic underneath that clamp.
    /// `advanced(by:)` on a fixed-width integer is ordinary trapping addition,
    /// so a sum landing past the type's maximum kills the process before there
    /// is a number left to clamp. Saturating first loses nothing: a sum that
    /// saturated is past every representable bound, so it and the true
    /// (unrepresentable) sum clamp to the same answer.
    ///
    /// The runtime cast is what finds the trapping types, and a `where` clause
    /// could not: the stepper's value type is only known to be `Strideable`,
    /// and Swift picks between protocol-extension overloads at compile time,
    /// so a `where Self: FixedWidthInteger` twin would never be the one that
    /// generic context calls. Types whose arithmetic cannot trap (`Double`,
    /// `Date`, …) take the plain `advanced(by:)` — as does a fixed-width
    /// integer with a custom `Stride`, which no standard integer type has.
    ///
    /// - Parameter n: How far to advance, as for `advanced(by:)`.
    /// - Returns: The advanced value, or the nearer of the type's extremes
    ///   when that value is not representable.
    fileprivate func advancedSaturating(by n: Stride) -> Self {
        guard let integer = self as? any FixedWidthInteger, let step = n as? any SignedInteger,
            let saturated = integer.addingSaturating(step) as? Self
        else { return advanced(by: n) }
        return saturated
    }
}

extension SignedNumeric {
    /// `-self`, or the type's largest value where `-self` is past it: an
    /// integer step of `Int.min` has no positive twin, and negating it for a
    /// decrement trapped on the press. A step that far is past every value
    /// anyway, so the largest one steps to the same saturated end.
    fileprivate var negatedSaturating: Self {
        guard let integer = self as? any FixedWidthInteger, let negated = integer.negatedSaturatingInteger as? Self
        else { return .zero - self }
        return negated
    }
}

extension FixedWidthInteger {
    /// `0 - self`, at this type's largest value where that overflows.
    fileprivate var negatedSaturatingInteger: Self {
        let (negated, overflow) = Self.zero.subtractingReportingOverflow(self)
        return overflow ? .max : negated
    }

    /// `self + n` with this type's extremes as a floor and ceiling.
    ///
    /// Handles both unsigned and signed fixed-width integers without trapping
    /// or prematurely saturating: a negative step on an unsigned type subtracts
    /// `n.magnitude` with overflow reporting (rather than failing `Self(exactly: n)`
    /// and jumping straight to `.min`), and a large signed step whose result
    /// still fits in `Self` (e.g. `Int8(100) + Int(-200) == -100`) lands on the
    /// exact value.
    fileprivate func addingSaturating<S: SignedInteger>(_ n: S) -> Self {
        if !Self.isSigned {
            guard let delta = Self(exactly: n.magnitude) else { return n > 0 ? .max : .min }
            let (result, overflow) = n >= 0 ? addingReportingOverflow(delta) : subtractingReportingOverflow(delta)
            return overflow ? (n > 0 ? .max : .min) : result
        }
        if let delta = Self(exactly: n) {
            let (sum, overflow) = addingReportingOverflow(delta)
            return overflow ? (n > 0 ? .max : .min) : sum
        }
        if n > 0 {
            guard self < 0, let maxAsS = S(exactly: Self.max) else { return .max }
            return (self + .max).addingSaturating(n - maxAsS)
        } else {
            guard self > 0, let minAsS = S(exactly: Self.min) else { return .min }
            return (self + .min).addingSaturating(n - minAsS)
        }
    }
}

// MARK: - Editing State

extension StepperHandler {
    /// Begins editing if not already editing.
    ///
    /// Internal rather than private because the POINTER path has to reach it —
    /// see the twin note on ``SliderHandler/beginEditingIfNeeded()``. SwiftUI's
    /// wording for a `Stepper` is "the user may touch and hold the increment or
    /// decrement button", which is a press and a release, and `Stepper` drives
    /// those from its own mouse closure rather than through here.
    func beginEditingIfNeeded() {
        guard !isEditing else { return }
        isEditing = true
        onEditingChanged?(true)
    }

    /// Ends editing if currently editing.
    func endEditingIfNeeded() {
        guard isEditing else { return }
        isEditing = false
        onEditingChanged?(false)
    }
}

// MARK: - Focus Lifecycle

extension StepperHandler {
    func onFocusLost() {
        endEditingIfNeeded()
    }
}

// MARK: - Value-type-erased driving

/// All requirements are met by `StepperHandler`'s existing members (including
/// `increment(times:)`/`decrement(times:)`, whose default `times` argument still
/// satisfies the non-defaulted protocol requirement).
extension StepperHandler: StepperDriving {}
