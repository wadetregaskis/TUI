//  🖥️ TUI — A Terminal UI framework for Swift
//  Stepper.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation

// MARK: - Stepper

/// A control that nudges a value up or down by a step at a time.
///
/// A stepper shows its value between a left and a right arrow; the arrow keys
/// and a click on either arrow move the value down or up.
///
/// ## Rendering
///
/// ```
/// ◀ 5 ▶    (the arrows breathe the accent while it holds the focus)
/// ```
///
/// The ``ControlSize`` sets the space round the value, as it sets a bordered
/// button's padding: `◀5▶` at `.small` and `.mini`, `◀ 5 ▶` at `.regular`
/// and `.large`, `◀  5  ▶` at `.extraLarge`.
///
/// ## Keyboard Controls
///
/// | Key | Action |
/// |-----|--------|
/// | `->` or `+` | Increment by step |
/// | `<-` or `-` | Decrement by step |
/// | `Home` | Jump to minimum (if range defined) |
/// | `End` | Jump to maximum (if range defined) |
///
/// ## Basic Example
///
/// ```swift
/// @State var quantity: Int = 1
///
/// Stepper("Quantity", value: $quantity)
/// ```
///
/// ## With Range and Step
///
/// ```swift
/// @State var rating: Int = 3
///
/// Stepper("Rating", value: $rating, in: 1...5, step: 1)
/// ```
///
/// ## With Custom Callbacks
///
/// ```swift
/// Stepper("Color") {
///     nextColor()
/// } onDecrement: {
///     previousColor()
/// }
/// ```
nonisolated public struct Stepper<Label: View>: View {
    /// The label view describing the stepper's purpose.
    let label: Label?

    /// The current value rendered for display, with the value type erased.
    /// SwiftUI's `Stepper<Label>` never shows the value, so it can erase `V`
    /// outright; TUI *does* show it, so it captures a formatter here.
    ///
    /// An empty answer means there is no value to show and the slot between the
    /// arrows collapses — which is what a callbacks-only stepper has, and what
    /// ``stepperValueText(_:)`` fills in when the caller's value is not a number
    /// this could format.
    var display: () -> String

    /// How many cells the read-out of the wider of the bounds' two ends takes,
    /// formatted as the value is: what the read-out reserves by default, so
    /// that ▶ stays put as the value gains a digit (``View/stepperValueWidth(_:)``).
    /// 0 for a stepper with no bounds, or one showing ``stepperValueText(_:)``.
    var boundsWidth: (TextSpelling) -> Int

    /// Builds the (value-type-erased) focus handler from a focusID and whether
    /// it may take focus. Captures the value binding, bounds, and step in `V`.
    let makeHandler: (String, Bool) -> any StepperDriving

    /// Re-points the persisted handler at this render's value binding — the only
    /// `V`-typed state that must be refreshed each frame.
    let syncValue: any StepperValueSync

    /// Custom increment callback.
    let onIncrement: (() -> Void)?

    /// Custom decrement callback.
    let onDecrement: (() -> Void)?

    /// The unique focus identifier.
    var focusID: String?

    /// Whether the stepper is disabled.
    var isDisabled: Bool

    /// Callback when editing begins or ends.
    let onEditingChanged: ((Bool) -> Void)?

    /// Designated initialiser over the value-type-erased representation. The
    /// public inits below capture a `Binding<V>` into these closures via
    /// ``eraseStepperValue(value:bounds:step:)``.
    fileprivate init(
        label: Label?,
        display: @escaping () -> String,
        boundsWidth: @escaping (TextSpelling) -> Int = { _ in 0 },
        makeHandler: @escaping (String, Bool) -> any StepperDriving,
        syncValue: any StepperValueSync,
        onIncrement: (() -> Void)?,
        onDecrement: (() -> Void)?,
        onEditingChanged: @escaping (Bool) -> Void
    ) {
        self.label = label
        self.display = display
        self.boundsWidth = boundsWidth
        self.makeHandler = makeHandler
        self.syncValue = syncValue
        self.onIncrement = onIncrement
        self.onDecrement = onDecrement
        self.focusID = nil
        self.isDisabled = false
        self.onEditingChanged = onEditingChanged
    }

    @MainActor public var body: some View {
        // The label renders inline to the left of the control (SwiftUI parity):
        // "Qty ◀ 5 ▶". An empty/absent label collapses so there's no stray
        // leading space ("◀ 5 ▶"). The control's mouse regions are offset by the
        // composing HStack. `controlKind` lets the label resolve
        // `.style(.control(.stepper))` like the value.
        _LabelledControlRow {
            HStack(spacing: 0) {
                _CollapsingLabel(label: label, controlDisabled: isDisabled)
                _StepperCore(
                    display: display,
                    boundsWidth: boundsWidth,
                    makeHandler: makeHandler,
                    syncValue: syncValue,
                    onIncrement: onIncrement,
                    onDecrement: onDecrement,
                    focusID: focusID,
                    isDisabled: isDisabled,
                    onEditingChanged: onEditingChanged
                )
            }
        }
        .environment(\.controlKind, .stepper)
    }
}

/// Captures a `Binding<V>` (plus optional bounds and step) into the value-type-
/// erased closures ``Stepper`` stores, so `Stepper<Label>` need not be generic
/// over `V` — exactly as SwiftUI's `Stepper<Label>` is not. The persisted
/// ``StepperHandler`` carries all the `V` arithmetic; only its value binding
/// needs refreshing each frame (`syncValue`).
nonisolated private func eraseStepperValue<V: Strideable>(
    value: Binding<V>,
    bounds: ClosedRange<V>?,
    step: V.Stride,
    format: ((V) -> String)? = nil
) -> (
    display: () -> String,
    boundsWidth: (TextSpelling) -> Int,
    makeHandler: (String, Bool) -> any StepperDriving,
    syncValue: any StepperValueSync
) {
    let text: (V) -> String = { value in format.map { $0(value) } ?? "\(value)" }
    let display: () -> String = { text(value.wrappedValue) }
    // A closure, not a number: it runs where the read-out is drawn, so a
    // stepper that is built but never drawn formats nothing.
    let boundsWidth: (TextSpelling) -> Int = { spelling in
        bounds.map {
            max(
                TextTransliteration.spelled(text($0.lowerBound), as: spelling).strippedLength,
                TextTransliteration.spelled(text($0.upperBound), as: spelling).strippedLength)
        } ?? 0
    }
    let makeHandler: (String, Bool) -> any StepperDriving = { focusID, canBeFocused in
        StepperHandler(focusID: focusID, value: value, bounds: bounds, step: step, canBeFocused: canBeFocused)
    }
    return (display, boundsWidth, makeHandler, DeclaredStepperValue(value: value, bounds: bounds, step: step))
}

// MARK: - Stepper Initializers (Value Binding)

extension Stepper where Label == Text {
    /// Creates a stepper with a title and value binding.
    ///
    /// The value is generic over any `Strideable` (`Int`, `Double`, `Float`, …),
    /// mirroring SwiftUI — a stepper's value is data-model data, not an interface
    /// measurement, so it is not pinned to `Int`.
    ///
    /// A string **literal** binds here, so it is a lookup key — see
    /// ``LocalizedStringKey``.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the stepper's title.
    ///   - value: The binding to the current value.
    ///   - step: The step size. Defaults to `1`.
    ///   - onEditingChanged: Called with `true` when a press of an arrow or a
    ///     key starts changing the value, and with `false` when that stops.
    public init<V: Strideable>(
        _ titleKey: LocalizedStringKey,
        value: Binding<V>,
        step: V.Stride = 1,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        let erased = eraseStepperValue(value: value, bounds: nil, step: step)
        self.init(
            label: Text(titleKey),
            display: erased.display, boundsWidth: erased.boundsWidth, makeHandler: erased.makeHandler, syncValue: erased.syncValue,
            onIncrement: nil, onDecrement: nil, onEditingChanged: onEditingChanged)
    }

    /// Creates a stepper with a title displayed as written.
    ///
    /// - Parameters:
    ///   - title: The title of the stepper.
    ///   - value: The binding to the current value.
    ///   - step: The step size. Defaults to `1`.
    ///   - onEditingChanged: Called with `true` when a press of an arrow or a
    ///     key starts changing the value, and with `false` when that stops.
    @_disfavoredOverload
    public init<S: StringProtocol, V: Strideable>(
        _ title: S,
        value: Binding<V>,
        step: V.Stride = 1,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        let erased = eraseStepperValue(value: value, bounds: nil, step: step)
        self.init(
            label: Text(String(title)),
            display: erased.display, boundsWidth: erased.boundsWidth, makeHandler: erased.makeHandler, syncValue: erased.syncValue,
            onIncrement: nil, onDecrement: nil, onEditingChanged: onEditingChanged)
    }

    /// Creates a stepper with a localised title, value binding, and range.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the stepper's title.
    ///   - value: The binding to the current value.
    ///   - bounds: The range of valid values.
    ///   - step: The step size. Defaults to `1`.
    ///   - onEditingChanged: Called with `true` when a press of an arrow or a
    ///     key starts changing the value, and with `false` when that stops.
    public init<V: Strideable>(
        _ titleKey: LocalizedStringKey,
        value: Binding<V>,
        in bounds: ClosedRange<V>,
        step: V.Stride = 1,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        let erased = eraseStepperValue(value: value, bounds: bounds, step: step)
        self.init(
            label: Text(titleKey),
            display: erased.display, boundsWidth: erased.boundsWidth, makeHandler: erased.makeHandler, syncValue: erased.syncValue,
            onIncrement: nil, onDecrement: nil, onEditingChanged: onEditingChanged)
    }

    /// Creates a stepper with a title displayed as written, and a range.
    ///
    /// - Parameters:
    ///   - title: The title of the stepper.
    ///   - value: The binding to the current value.
    ///   - bounds: The range of valid values.
    ///   - step: The step size. Defaults to `1`.
    ///   - onEditingChanged: Called with `true` when a press of an arrow or a
    ///     key starts changing the value, and with `false` when that stops.
    @_disfavoredOverload
    public init<S: StringProtocol, V: Strideable>(
        _ title: S,
        value: Binding<V>,
        in bounds: ClosedRange<V>,
        step: V.Stride = 1,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        let erased = eraseStepperValue(value: value, bounds: bounds, step: step)
        self.init(
            label: Text(String(title)),
            display: erased.display, boundsWidth: erased.boundsWidth, makeHandler: erased.makeHandler, syncValue: erased.syncValue,
            onIncrement: nil, onDecrement: nil, onEditingChanged: onEditingChanged)
    }
}

// MARK: - Stepper Initializers (Custom Callbacks)

extension Stepper where Label == Text {
    /// Creates a stepper with a localised title and increment/decrement callbacks.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the stepper's title.
    ///   - onIncrement: Called for each step up. With `nil`, the stepper's
    ///     increment arrow is disabled.
    ///   - onDecrement: Called for each step down. With `nil`, the stepper's
    ///     decrement arrow is disabled.
    ///   - onEditingChanged: Called with `true` when a press of an arrow or a
    ///     key starts changing the value, and with `false` when that stops.
    public init(
        _ titleKey: LocalizedStringKey,
        onIncrement: (() -> Void)?,
        onDecrement: (() -> Void)?,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        self.init(
            label: { Text(titleKey) }, onIncrement: onIncrement, onDecrement: onDecrement,
            onEditingChanged: onEditingChanged)
    }

    /// Creates a stepper with a title displayed as written, and callbacks.
    ///
    /// - Parameters:
    ///   - title: The title of the stepper.
    ///   - onIncrement: Called for each step up. With `nil`, the stepper's
    ///     increment arrow is disabled.
    ///   - onDecrement: Called for each step down. With `nil`, the stepper's
    ///     decrement arrow is disabled.
    ///   - onEditingChanged: Called with `true` when a press of an arrow or a
    ///     key starts changing the value, and with `false` when that stops.
    @_disfavoredOverload
    public init<S: StringProtocol>(
        _ title: S,
        onIncrement: (() -> Void)?,
        onDecrement: (() -> Void)?,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        self.init(
            label: { Text(String(title)) }, onIncrement: onIncrement, onDecrement: onDecrement,
            onEditingChanged: onEditingChanged)
    }
}

// MARK: - Stepper Initializers (ViewBuilder Label)

extension Stepper {
    /// Creates a stepper with a custom label and value binding.
    ///
    /// - Parameters:
    ///   - value: The binding to the current value.
    ///   - step: The step size. Defaults to `1`.
    ///   - label: A view describing the purpose of the stepper.
    ///   - onEditingChanged: Called with `true` when a press of an arrow or a
    ///     key starts changing the value, and with `false` when that stops.
    public init<V: Strideable>(
        value: Binding<V>,
        step: V.Stride = 1,
        @ViewBuilder label: () -> Label,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        let erased = eraseStepperValue(value: value, bounds: nil, step: step)
        self.init(
            label: label(),
            display: erased.display, boundsWidth: erased.boundsWidth, makeHandler: erased.makeHandler, syncValue: erased.syncValue,
            onIncrement: nil, onDecrement: nil, onEditingChanged: onEditingChanged)
    }

    /// Creates a stepper with a custom label, value binding, and range.
    ///
    /// - Parameters:
    ///   - value: The binding to the current value.
    ///   - bounds: The range of valid values.
    ///   - step: The step size. Defaults to `1`.
    ///   - label: A view describing the purpose of the stepper.
    ///   - onEditingChanged: Called with `true` when a press of an arrow or a
    ///     key starts changing the value, and with `false` when that stops.
    public init<V: Strideable>(
        value: Binding<V>,
        in bounds: ClosedRange<V>,
        step: V.Stride = 1,
        @ViewBuilder label: () -> Label,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        let erased = eraseStepperValue(value: value, bounds: bounds, step: step)
        self.init(
            label: label(),
            display: erased.display, boundsWidth: erased.boundsWidth, makeHandler: erased.makeHandler, syncValue: erased.syncValue,
            onIncrement: nil, onDecrement: nil, onEditingChanged: onEditingChanged)
    }

    /// Creates a stepper with a custom label and increment/decrement callbacks.
    ///
    /// - Parameters:
    ///   - label: A view describing the purpose of the stepper.
    ///   - onIncrement: Called for each step up. With `nil`, the stepper's
    ///     increment arrow is disabled.
    ///   - onDecrement: Called for each step down. With `nil`, the stepper's
    ///     decrement arrow is disabled.
    ///   - onEditingChanged: Called with `true` when a press of an arrow or a
    ///     key starts changing the value, and with `false` when that stops.
    public init(
        @ViewBuilder label: () -> Label,
        onIncrement: (() -> Void)?,
        onDecrement: (() -> Void)?,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        // SwiftUI's callbacks stepper has no value at all, so there is none to
        // step, to undo or to DISPLAY: showing a `0` that never moves however
        // many times you press is a read-out that lies. The slot collapses
        // instead; `stepperValueText(_:)` fills it when the caller has
        // something to put there, which for this init — a stepper over
        // colours, fonts, enum cases — it usually does. A direction with no
        // callback is disabled (`StepperHandler.canIncrement`).
        self.init(
            label: label(),
            display: { "" },
            makeHandler: { focusID, canBeFocused in
                StepperHandler<Int>(focusID: focusID, onIncrement: nil, onDecrement: nil, canBeFocused: canBeFocused)
            },
            syncValue: CallbackStepperSteps(),
            onIncrement: onIncrement, onDecrement: onDecrement, onEditingChanged: onEditingChanged)
    }
}

// MARK: - Stepper Modifiers

extension Stepper {
    /// Creates a disabled version of this stepper.
    ///
    /// As with `View.disabled(_:)`, what the stepper draws of yours sees it:
    /// its label reads `\.isEnabled` as `false`.
    ///
    /// - Parameter disabled: Whether the stepper is disabled.
    /// - Returns: A new stepper with the disabled state.
    public func disabled(_ disabled: Bool = true) -> Stepper {
        var copy = self
        copy.isDisabled = isDisabled || disabled
        return copy
    }

    /// Sets a custom focus identifier for this stepper.
    ///
    /// - Parameter id: The unique focus identifier.
    /// - Returns: A stepper with the specified focus identifier.
    public func focusID(_ id: String) -> Stepper {
        var copy = self
        copy.focusID = id
        return copy
    }

    /// What this stepper shows between its arrows, instead of its value.
    ///
    /// TUI-specific, and there is no SwiftUI spelling because there is nothing
    /// to spell: SwiftUI's stepper draws no value, so a value it could not
    /// format never arises. TUI's does draw one, which makes the
    /// `onIncrement:`/`onDecrement:` stepper — the one whose steps are not
    /// arithmetic on a number — the case with a slot and nothing to put in it.
    /// This is that: a stepper over colours, fonts, or enum cases says what it
    /// is on, and the arrows say it can be changed.
    ///
    /// A plain `String` rather than a closure: a view is rebuilt every frame, so
    /// what is written here is re-evaluated every frame like any other body
    /// expression.
    ///
    /// ```swift
    /// Stepper("Color", onIncrement: next, onDecrement: previous)
    ///     .stepperValueText(colors[index])
    /// ```
    ///
    /// - Parameter text: The read-out. Empty collapses the slot, which is what a
    ///   callbacks stepper does by default.
    /// - Returns: A stepper showing `text` where its value would go.
    public func stepperValueText(_ text: String) -> Stepper {
        var copy = self
        copy.display = { text }
        // The bounds' formatted ends say nothing about how wide `text` is.
        copy.boundsWidth = { _ in 0 }
        return copy
    }
}

// MARK: - Internal Core View

/// StateStorage property indices for ``_StepperCore``. Lifted
/// out of the generic struct because Swift does not allow
/// static stored properties in generic types.
private enum StepperStateIndex {
    static let handler = 0
    static let focusID = 1
    static let isHovered = 2
    static let incrementRepeat = 3
    static let decrementRepeat = 4
    // 5: the undo, `StepperUndoIndex`, where the type-erased value is wrapped.
}

/// The stepper's undo slot (``ControlValueUndo``), where the type-erased value
/// is wrapped (`eraseStepperValue`) as well as in the core's table.
enum StepperUndoIndex {
    static let undo = 5
}

/// Which of a stepper's two sides step: both, but for a callbacks stepper
/// given no callback for one.
private struct StepperSides {
    let decrement: Bool
    let increment: Bool
}

/// Internal view that handles the actual rendering of Stepper. The value type is
/// erased into `display`/`makeHandler`/`syncValue` (see ``Stepper``), so this
/// core is not generic over it. The label is a separate `_CollapsingLabel`
/// sibling in ``Stepper``'s body, so the core has none of its own.
private struct _StepperCore: View, Renderable, Layoutable {
    let display: () -> String
    let boundsWidth: (TextSpelling) -> Int
    let makeHandler: (String, Bool) -> any StepperDriving
    let syncValue: any StepperValueSync
    let onIncrement: (() -> Void)?
    let onDecrement: (() -> Void)?
    let focusID: String?
    let isDisabled: Bool
    let onEditingChanged: ((Bool) -> Void)?

    var body: Never {
        fatalError("_StepperCore renders via Renderable")
    }

    /// Fixed-size: the arrows plus the value read-out. The label (and any
    /// flexibility it carries) lives in the sibling `_CollapsingLabel`.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        MeasureWalk.measureFixedByRendering(self, proposal: proposal, context: context)
    }

    private typealias StateIndex = StepperStateIndex

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let isDisabled = self.isDisabled || !context.environment.isEnabled
        let stateStorage = context.requiredStateStorage
        let palette = context.environment.palette

        let persistedFocusID = FocusRegistration.persistFocusID(
            context: context,
            explicitFocusID: focusID,
            defaultPrefix: "stepper",
            propertyIndex: StateIndex.focusID
        )

        // Get or create the persistent (value-type-erased) handler.
        let handlerKey = StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.handler)
        let newHandler = { makeHandler(persistedFocusID, !isDisabled) }
        var handlerBox: StateBox<any StepperDriving> = stateStorage.storage(for: handlerKey, default: newHandler())

        // Keep handler in sync with current values. `syncValue` refreshes the
        // one `V`-typed field (the value binding); the rest are value-type-free.
        //
        // A handler made for a value of another type — another stepper drawn
        // at this place, an `AnyView` choosing between an `Int`'s and a
        // `Double`'s — cannot be pointed at this one's binding, and is
        // replaced by this one's own. Left as it was, the arrows stepped the
        // old binding within the old bounds while the read-out showed the new
        // value (CTRLS-9).
        if !syncValue.sync(handlerBox.value, context) {
            stateStorage.removeValues(forKeys: [handlerKey])
            handlerBox = stateStorage.storage(for: handlerKey, default: newHandler())
            _ = syncValue.sync(handlerBox.value, context)
        }
        let handler = handlerBox.value
        handler.canBeFocused = !isDisabled
        // Captured at render so Shift+arrow can accelerate at event time.
        handler.shiftStepMultiplier = context.environment.shiftStepMultiplier
        handler.onIncrement = onIncrement
        handler.onDecrement = onDecrement
        handler.onEditingChanged = onEditingChanged
        // After the callbacks are set: a callbacks stepper's side with none is
        // disabled, so it is drawn so, does not breathe and takes no press.
        let live = StepperSides(decrement: handler.canDecrement, increment: handler.canIncrement)

        FocusRegistration.register(
            context: context, handler: handler, focusID: persistedFocusID)
        // Drawing only — see `RenderContext.indicatesFocus(_:)`. The
        // registered handler still has the focus and still takes the keys.
        let isFocused = context.indicatesFocus(
            FocusRegistration.isFocused(context: context, focusID: persistedFocusID))

        let hoverKey = StateStorage.StateKey(
            identity: context.identity, propertyIndex: StateIndex.isHovered)
        let hoverBox: StateBox<Bool> = stateStorage.storage(
            for: hoverKey, default: false)
        let isHovered = !isDisabled && hoverBox.value

        // The whole cycle, not the live phase. Asking for the phase is a
        // VOLATILE read: it tells the run loop this frame consumed the clock,
        // so every tick re-renders the entire page to repaint two arrows. The
        // cycle is computed from the static formula instead, and the arrows are
        // left behind as ``AnimatedCellRun``s for the loop to advance alone.
        // Still asked for only when the pulse is actually drawn — an unfocused
        // stepper animates nothing, and a still cycle earns no runs.
        let cycle = context.environment.selectionEmphasis.cycle(
            isFocused && !isDisabled && !context.isMeasuring)

        // Build the stepper content
        let (content, valueClaim) = buildContent(
            isFocused: isFocused,
            isHovered: isHovered,
            palette: palette,
            emphasis: cycle,
            valueStyle: context.environment.styleCascade.resolve(
                for: [.all, .text, .control(.stepper)]),
            legibilityWeight: context.environment.legibilityWeight,
            isDisabled: isDisabled,
            readOut: (
                // The bordered button's density table, round the value.
                padding: context.environment.controlSize.padding(regular: 1),
                width: context.environment.stepperValueWidth ?? boundsWidth(context.textSpelling),
                spelling: context.textSpelling, live: live)
        )

        // The arrows breathe the accent from their dimmed grey, and the value turns
        // from the secondary tier to the foreground; disabled, the value is in the
        // tertiary. Where those draw alike at the terminal's depth, the state is said
        // as without colour (THEME-16).
        let focusUnseen = isFocused && context.arrowFocusDrawsAsResting && context.drawsAsResting(palette.foreground, palette.foregroundSecondary)
        var buffer = FrameBuffer(text: content).statingWithoutColor(
            focused: isFocused, disabled: isDisabled, focusDrawsAsResting: focusUnseen,
            greyDrawsAsEnabled: context.drawsAsResting(palette.foregroundTertiary, palette.foregroundSecondary), context: context)
        buffer.opacityRegions += valueClaim.map { [$0] } ?? []
        // No runs where the breath draws only the arrows' resting colour: they would
        // repaint that colour, unreversed, over the reversal above.
        if !context.isMeasuring, !focusUnseen {
            buffer.animatedCells = arrowRuns(
                cycle: cycle, palette: palette, totalWidth: buffer.width, live: live)
        }

        attachMouseHandlers(
            to: &buffer,
            context: context,
            handler: handler,
            hoverBox: hoverBox,
            persistedFocusID: persistedFocusID,
            stateStorage: stateStorage
        )

        return buffer
    }

    // MARK: - Mouse handler wiring

    /// Registers the whole-row, increment-arrow, and decrement-
    /// arrow mouse handlers and appends their hit-test regions
    /// to `buffer`. Splitting the row into discrete left-arrow /
    /// value / right-arrow regions mirrors the macOS / SwiftUI
    /// behaviour: clicking the numeric area moves the keyboard
    /// caret into the control without perturbing its value.
    @MainActor
    private func attachMouseHandlers(
        to buffer: inout FrameBuffer,
        context: RenderContext,
        handler: any StepperDriving,
        hoverBox: StateBox<Bool>,
        persistedFocusID: String,
        stateStorage: StateStorage
    ) {
        // Own AND cascaded — `renderToBuffer`'s shadowing local does not reach
        // this helper, so a stepper disabled by a container rather than by its
        // own modifier kept every mouse handler it had.
        let isDisabled = self.isDisabled || !context.environment.isEnabled
        if isDisabled, !context.isMeasuring {
            stateStorage.stopAutoRepeatTimers(context: context, StateIndex.incrementRepeat, StateIndex.decrementRepeat)
            handler.endEditingIfNeeded()
            return
        }
        guard !isDisabled, !context.isMeasuring,
            let mouseDispatcher = context.environment.mouseEventDispatcher
        else { return }
        mouseDispatcher.requestFeature(.motion, in: context)

        let focusManager = context.environment.focusManager
        let totalWidth = buffer.width

        // Whole-row region: scroll-wheel anywhere, focus-only
        // click on the value area, hover state for the whole
        // row. Tagged with the persistent focusID so a
        // surrounding ScrollView's snap-to-focus locates the
        // entire stepper (the narrower arrow regions below
        // intentionally don't carry a focusID).
        let rowID = mouseDispatcher.register(
            in: context, hoverBox: hoverBox,
            wholeRowHandler(
                handler: handler,
                focusManager: focusManager,
                focusID: persistedFocusID
            )
        )
        buffer.hitTestRegions.append(
            HitTestRegion(
                offsetX: 0, offsetY: 0,
                width: totalWidth, height: buffer.height,
                handlerID: rowID,
                focusID: persistedFocusID
            )
        )

        // Per-arrow auto-repeat timers, persisted across renders.
        let incrementTimer = stateStorage.autoRepeatTimer(
            context: context, propertyIndex: StateIndex.incrementRepeat)
        let decrementTimer = stateStorage.autoRepeatTimer(
            context: context, propertyIndex: StateIndex.decrementRepeat)

        // A callbacks stepper's side with no callback is disabled: it has no
        // arrow region, so a click there is the row's (it takes the focus and
        // steps nothing). A callback can go while its arrow is held
        // (`onDecrement: page > 0 ? { page -= 1 } : nil`, at the first page),
        // and the release then has no region to come to: the hold, and the
        // edit it began, end here.
        for (isLive, timer) in [(handler.canIncrement, incrementTimer), (handler.canDecrement, decrementTimer)]
        where !isLive && timer.isRunning {
            timer.stop()
            handler.endEditingIfNeeded()
        }

        // Right-arrow region — single cell at x = totalWidth - 1.
        // Closure literals (rather than bare `handler.increment`
        // method references) give Swift a proper
        // @MainActor @Sendable () -> Void to capture; an
        // unapplied method reference isn't Sendable on its own.
        if handler.canIncrement {
            let incrementID = mouseDispatcher.register(
                in: context, hoverBox: hoverBox,
                arrowHandler(
                    handler: handler,
                    timer: incrementTimer,
                    focusManager: focusManager,
                    focusID: persistedFocusID,
                    action: { handler.increment(times: 1) }
                )
            )
            buffer.hitTestRegions.append(
                HitTestRegion(
                    offsetX: totalWidth - 1, offsetY: 0,
                    width: 1, height: buffer.height,
                    handlerID: incrementID
                )
            )
        }

        // Left-arrow region — single cell at x = 0.
        if handler.canDecrement {
            let decrementID = mouseDispatcher.register(
                in: context, hoverBox: hoverBox,
                arrowHandler(
                    handler: handler,
                    timer: decrementTimer,
                    focusManager: focusManager,
                    focusID: persistedFocusID,
                    action: { handler.decrement(times: 1) }
                )
            )
            buffer.hitTestRegions.append(
                HitTestRegion(
                    offsetX: 0, offsetY: 0,
                    width: 1, height: buffer.height,
                    handlerID: decrementID
                )
            )
        }
    }

    /// Builds the row-wide mouse handler closure: scroll-wheel and
    /// focus-only clicks on the value area. (The hover is the registration's:
    /// `MouseEventDispatcher.register(in:hoverBox:_:)`.)
    private func wholeRowHandler(
        handler: any StepperDriving,
        focusManager: FocusManager?,
        focusID: String
    ) -> @MainActor (MouseEvent) -> Bool {
        { event in
            switch event.button {
            case .scrollUp:
                // Wheel up matches "scrolling up through the
                // values" — towards smaller / earlier.
                // A notch is a discrete adjustment like an arrow KEY, not a
                // hold: it begins the edit and, like a key, leaves the end to
                // focus loss. There is no release to end it on. Towards a
                // side with no callback it is no edit at all.
                if handler.canDecrement {
                    handler.beginEditingIfNeeded()
                    handler.decrement(times: 1)
                }
                focusManager?.focus(id: focusID)
                return true
            case .scrollDown:
                if handler.canIncrement {
                    handler.beginEditingIfNeeded()
                    handler.increment(times: 1)
                }
                focusManager?.focus(id: focusID)
                return true
            case .left:
                guard event.phase == .released else {
                    // Press / drag: claim so subsequent release
                    // routes here, but don't move the value.
                    return event.phase == .pressed
                }
                focusManager?.focus(id: focusID)
                return true
            default:
                return false
            }
        }
    }

    /// Builds an arrow-cell mouse handler closure. Press-and-
    /// hold drives the supplied timer (which fires the action
    /// once immediately, then repeats at a fixed cadence).
    /// Release or drag-off stops the timer.
    /// The arrow regions sit INSIDE the row region, and the dispatcher hands
    /// entry/exit to the innermost one — so crossing onto an arrow told the row
    /// it had been left, and the stepper lost its hover highlight exactly when
    /// the pointer reached the thing it was aiming for. Each arrow keeps the
    /// row's hover flag in step: it is registered with the row's hover box.
    private func arrowHandler(
        handler: any StepperDriving,
        timer: AutoRepeatTimer,
        focusManager: FocusManager?,
        focusID: String,
        action: @escaping @MainActor () -> Void
    ) -> @MainActor (MouseEvent) -> Bool {
        // SwiftUI: "the user may touch and hold the increment or decrement
        // button" — that hold IS the edit, so it begins with the press and
        // ends with the release, exactly as the auto-repeat does.
        timer.heldPress(
            focus: { focusManager?.focus(id: focusID) }, began: { handler.beginEditingIfNeeded() },
            ended: { handler.endEditingIfNeeded() }, action: action)
    }

    /// The runs that breathe the two arrows, so the loop can advance them
    /// without walking the view tree. Empty unless the stepper is focused and
    /// the indicator style actually animates.
    ///
    /// The offsets are the same two cells the arrow hit-test regions claim —
    /// `0` and `width - 1` — because the arrows are what those regions are
    /// drawn over.
    @MainActor
    private func arrowRuns(
        cycle: SelectionEmphasisCycle, palette: any Palette, totalWidth: Int, live: StepperSides
    ) -> [AnimatedCellRun] {
        guard cycle.isAnimating, totalWidth > 1 else { return [] }
        let (dim, bright) = palette.accentPulse()
        // A disabled side's arrow keeps its grey: no run to repaint it.
        return [
            live.decrement
                ? cycle.run(TerminalSymbols.leftArrow, dim: dim, bright: bright, offsetX: 0, offsetY: 0) : nil,
            live.increment
                ? cycle.run(
                    TerminalSymbols.rightArrow, dim: dim, bright: bright,
                    offsetX: totalWidth - 1, offsetY: 0) : nil,
        ].compactMap { $0 }
    }

    /// Builds the rendered stepper content.
    private func buildContent(
        isFocused: Bool,
        isHovered: Bool,
        palette: any Palette,
        emphasis: SelectionEmphasisCycle,
        valueStyle: StyleAttributes,
        legibilityWeight: LegibilityWeight?,
        isDisabled: Bool,
        readOut: (padding: Int, width: Int, spelling: TextSpelling, live: StepperSides)
    ) -> (content: String, valueClaim: OpacityRegion?) {
        // Arrow and value colors:
        //   - Focused: pulsing accent
        //   - Hovered: static accent at the hoverBackground tint, or where that
        //     tint cannot be measured the dimmed arrow lifted (`hoveredGlyph`).
        //     Focus wins on these cells, as it does on a Slider's arrows and for
        //     the same reason — a hover must not freeze the pulse.
        //   - Otherwise: dimmed
        // The arrow of a side with no callback is drawn as a disabled
        // stepper's, whatever the other is doing.
        let dimmedArrow = palette.disabledInk
        let arrowColor: Color
        let valueColor: Color
        if isDisabled {
            arrowColor = dimmedArrow
            valueColor = palette.foregroundTertiary
        } else if isFocused {
            let (dimAccent, brightAccent) = palette.accentPulse()
            arrowColor = emphasis.colorNow(dim: dimAccent, bright: brightAccent)
            valueColor = palette.foreground
        } else if isHovered {
            arrowColor = palette.hoveredGlyph(resting: dimmedArrow)
            valueColor = palette.foregroundSecondary
        } else {
            // Dimmed arrows when unfocused
            arrowColor = dimmedArrow
            valueColor = palette.foregroundSecondary
        }

        // Build arrows
        let leftArrow = ANSIRenderer.colorize(
            TerminalSymbols.leftArrow, foreground: readOut.live.decrement ? arrowColor : dimmedArrow)
        let rightArrow = ANSIRenderer.colorize(
            TerminalSymbols.rightArrow, foreground: readOut.live.increment ? arrowColor : dimmedArrow)

        // Build value display — its colour/weight inherit the stepper's scoped
        // style cascade (`.style(.control(.stepper)) { … }`) as soft overrides.
        //
        // No value, no cells: an empty read-out collapses the slot to `◀▶`
        // rather than drawing two blanks between the arrows. A callbacks-only
        // stepper has nothing to show unless `.stepperValueText(_:)` gives it
        // something, and two dead cells there are a click target that does
        // nothing and a gap that looks like a missing value.
        var shown = TextTransliteration.spelled(display(), as: readOut.spelling)
        guard !shown.isEmpty else { return ("\(leftArrow)\(rightArrow)", nil) }
        // Narrower than the width reserved, the read-out stands at its trailing
        // edge, so ▶ stays put as the value gains a digit and the digits keep
        // their places: `◀  9 ▶`, `◀ 10 ▶`.
        shown = String.spaces(max(0, readOut.width - shown.strippedLength)) + shown
        let padding = readOut.padding
        let effectiveValueColor =
            isDisabled ? valueColor : (valueStyle.foreground?.resolve(with: palette) ?? valueColor)
        let pad = String.spaces(padding)
        let valueText = ANSIRenderer.colorize(
            pad + shown + pad,
            foreground: effectiveValueColor.opaqueSpelling,
            // A tier heavier under a bold legibility weight: the read-out is text.
            bold: legibilityWeight.applied(bold: !isDisabled && (valueStyle.bold ?? false), faint: false).bold,
            underline: !isDisabled && (valueStyle.underline ?? false))

        // Pulsing arrows indicate focus - no extra markers needed
        //
        // The read-out's rectangle starts past the left arrow, MEASURED rather
        // than assumed to be one cell: `◀` is U+25C0, East Asian Ambiguous (see
        // `TerminalWidthCorpus`), which is exactly why `_ToggleCore.claims`
        // measures its own runs. Its pad spaces are INSIDE the styled run —
        // unlike a Slider's, which are appended bare — so `.style(.control(.stepper))
        // { $0.underline = true }` puts ink on them and they are part of the claim.
        // The arrows themselves are opaque on every arm and animate besides.
        return (
            "\(leftArrow)\(valueText)\(rightArrow)",
            OpacityRegion.claim(
                offsetX: TerminalSymbols.leftArrow.strippedLength,
                width: shown.strippedLength + 2 * padding, height: 1, ink: effectiveValueColor))
    }
}

// MARK: - Stepper Initializers (Format Style)

extension Stepper where Label == Text {
    /// Creates a stepper with a localised title, whose value is shown through
    /// a format style.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the stepper's title.
    ///   - value: The binding to the current value.
    ///   - bounds: The range of valid values.
    ///   - step: The step size. Defaults to `1`.
    ///   - format: The format style the value is shown in.
    ///   - onEditingChanged: Called with `true` when a press of an arrow or a
    ///     key starts changing the value, and with `false` when that stops.
    public init<F: ParseableFormatStyle>(
        _ titleKey: LocalizedStringKey, value: Binding<F.FormatInput>,
        in bounds: ClosedRange<F.FormatInput>, step: F.FormatInput.Stride = 1, format: F,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where F.FormatInput: BinaryFloatingPoint, F.FormatOutput == String {
        self.init(value: value, in: bounds, step: step, format: format,
                  label: { Text(titleKey) }, onEditingChanged: onEditingChanged)
    }

    /// Creates a stepper with a title shown as written, whose value is shown
    /// through a format style.
    ///
    /// - Parameters:
    ///   - title: The stepper's title.
    ///   - value: The binding to the current value.
    ///   - bounds: The range of valid values.
    ///   - step: The step size. Defaults to `1`.
    ///   - format: The format style the value is shown in.
    ///   - onEditingChanged: Called with `true` when a press of an arrow or a
    ///     key starts changing the value, and with `false` when that stops.
    @_disfavoredOverload
    public init<S: StringProtocol, F: ParseableFormatStyle>(
        _ title: S, value: Binding<F.FormatInput>,
        in bounds: ClosedRange<F.FormatInput>, step: F.FormatInput.Stride = 1, format: F,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where F.FormatInput: BinaryFloatingPoint, F.FormatOutput == String {
        self.init(value: value, in: bounds, step: step, format: format,
                  label: { Text(String(title)) }, onEditingChanged: onEditingChanged)
    }

    /// Creates an unbounded stepper with a localised title, whose value is
    /// shown through a format style.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the stepper's title.
    ///   - value: The binding to the current value.
    ///   - step: The step size. Defaults to `1`.
    ///   - format: The format style the value is shown in.
    ///   - onEditingChanged: Called with `true` when a press of an arrow or a
    ///     key starts changing the value, and with `false` when that stops.
    public init<F: ParseableFormatStyle>(
        _ titleKey: LocalizedStringKey, value: Binding<F.FormatInput>,
        step: F.FormatInput.Stride = 1, format: F,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where F.FormatInput: BinaryFloatingPoint, F.FormatOutput == String {
        self.init(value: value, step: step, format: format,
                  label: { Text(titleKey) }, onEditingChanged: onEditingChanged)
    }

    /// Creates an unbounded stepper with a title shown as written, whose value
    /// is shown through a format style.
    ///
    /// - Parameters:
    ///   - title: The stepper's title.
    ///   - value: The binding to the current value.
    ///   - step: The step size. Defaults to `1`.
    ///   - format: The format style the value is shown in.
    ///   - onEditingChanged: Called with `true` when a press of an arrow or a
    ///     key starts changing the value, and with `false` when that stops.
    @_disfavoredOverload
    public init<S: StringProtocol, F: ParseableFormatStyle>(
        _ title: S, value: Binding<F.FormatInput>, step: F.FormatInput.Stride = 1, format: F,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where F.FormatInput: BinaryFloatingPoint, F.FormatOutput == String {
        self.init(value: value, step: step, format: format,
                  label: { Text(String(title)) }, onEditingChanged: onEditingChanged)
    }
}

extension Stepper {
    /// Creates a stepper with a custom label and a range, whose value is shown
    /// through a format style.
    ///
    /// The value is shown formatted; it is changed with the arrows, not typed —
    /// TUI's stepper has no text field. The format is a
    /// `ParseableFormatStyle` because SwiftUI's is.
    ///
    /// - Parameters:
    ///   - value: The binding to the current value.
    ///   - bounds: The range of valid values.
    ///   - step: The step size. Defaults to `1`.
    ///   - format: The format style the value is shown in.
    ///   - label: A view describing the purpose of the stepper.
    ///   - onEditingChanged: Called with `true` when a press of an arrow or a
    ///     key starts changing the value, and with `false` when that stops.
    public init<F: ParseableFormatStyle>(
        value: Binding<F.FormatInput>, in bounds: ClosedRange<F.FormatInput>,
        step: F.FormatInput.Stride = 1, format: F, @ViewBuilder label: () -> Label,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where F.FormatInput: BinaryFloatingPoint, F.FormatOutput == String {
        let erased = eraseStepperValue(
            value: value, bounds: bounds, step: step, format: { format.format($0) })
        self.init(
            label: label(),
            display: erased.display, boundsWidth: erased.boundsWidth, makeHandler: erased.makeHandler, syncValue: erased.syncValue,
            onIncrement: nil, onDecrement: nil, onEditingChanged: onEditingChanged)
    }

    /// Creates an unbounded stepper with a custom label, whose value is shown
    /// through a format style.
    ///
    /// - Parameters:
    ///   - value: The binding to the current value.
    ///   - step: The step size. Defaults to `1`.
    ///   - format: The format style the value is shown in.
    ///   - label: A view describing the purpose of the stepper.
    ///   - onEditingChanged: Called with `true` when a press of an arrow or a
    ///     key starts changing the value, and with `false` when that stops.
    public init<F: ParseableFormatStyle>(
        value: Binding<F.FormatInput>, step: F.FormatInput.Stride = 1, format: F,
        @ViewBuilder label: () -> Label, onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where F.FormatInput: BinaryFloatingPoint, F.FormatOutput == String {
        let erased = eraseStepperValue(
            value: value, bounds: nil, step: step, format: { format.format($0) })
        self.init(
            label: label(),
            display: erased.display, boundsWidth: erased.boundsWidth, makeHandler: erased.makeHandler, syncValue: erased.syncValue,
            onIncrement: nil, onDecrement: nil, onEditingChanged: onEditingChanged)
    }
}
