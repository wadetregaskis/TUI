//  🖥️ TUI — A Terminal UI framework for Swift
//  FocusableModifier.swift
//
//  Created by LAYERED.work
//  License: MIT

/// The interactions a focusable view supports. Mirrors SwiftUI's
/// `FocusInteractions`.
public struct FocusInteractions: OptionSet, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    /// The view has a primary action that focus can activate. SwiftUI makes
    /// such a view focusable only under macOS's all-controls keyboard
    /// navigation; a terminal is always navigated by keyboard, so here it is
    /// always a Tab stop. A click does not focus it, as a click on a macOS
    /// button does not.
    public static let activate = Self(rawValue: 1 << 0)

    /// The view captures keyboard input, and is focused when it is clicked as
    /// well as when Tab reaches it — SwiftUI's "become focused when the user
    /// taps or clicks on them, or when the user issues a focus movement
    /// command".
    ///
    /// The click still reaches what is inside the view, as on macOS: a tap
    /// gesture on it runs as the view takes the focus, and its hover, help and
    /// mouse handlers hear the pointer. A control inside it that takes the
    /// click as its own — a `Button` — keeps it, and the view doesn't take
    /// the focus from it.
    public static let edit = Self(rawValue: 1 << 1)

    /// The default set of interactions.
    public static let automatic: FocusInteractions = [.activate, .edit]
}

extension View {
    // The `.focusable` entry: `Documentation/SwiftUI parity/SwiftUI compatibility guide.md`.
    /// Marks this view as able to receive focus.
    ///
    /// A focusable view becomes a Tab stop and can be bound with `@FocusState`
    /// via `.focused(_:)` / `.focused(_:equals:)` — which is what makes those
    /// modifiers work on an otherwise non-interactive view like `Text`.
    ///
    /// `false` is the other half of the parameter and not merely the absence of
    /// the first: it takes the content OUT of the ring, so a control that
    /// registers a stop of its own — a `Button`, a `TextField` — stops being a
    /// Tab stop and stops answering Return. Differs from SwiftUI in two ways,
    /// both of which follow from a terminal modifier addressing a subtree where
    /// SwiftUI addresses one node: it reaches every control inside, and it is
    /// additive — an inner `.focusable(true)` does not re-open a subtree an
    /// ancestor closed, exactly as `.disabled(false)` cannot re-enable one
    /// (see <doc:DifferencesFromSwiftUI>).
    ///
    /// While the view holds the focus it draws the standard focus tint behind
    /// its cells, breathing on the shared clock as a list's cursor row does:
    /// TUI's rendering of the focus ring SwiftUI draws round a focused view on
    /// macOS, which would need a cell on every side of it. A cell that paints
    /// its own background keeps it, so a view that fills every cell, such as a
    /// filled `Canvas`, shows no tint. ``View/focusEffectDisabled(_:)`` written
    /// outside this modifier turns it off; to draw a look of your own instead,
    /// from `@FocusState` or from `\.isFocused` read inside the view, see
    /// "Your own focus look" in <doc:FocusSystem>. A control inside the view
    /// draws its own focus when it holds the focus, and the view then draws
    /// none.
    ///
    /// - Parameter isFocusable: Whether the view can receive focus.
    nonisolated public func focusable(_ isFocusable: Bool = true) -> some View {
        FocusableModifier(content: self, isFocusable: isFocusable, interactions: .automatic)
    }

    /// Marks this view as able to receive focus, with the given interactions.
    ///
    /// `false` suppresses the content's own focus stops as it does on
    /// ``View/focusable(_:)``; `interactions` then names nothing, there being no
    /// stop to interact with.
    ///
    /// A focused view draws the focus tint behind its cells, as under
    /// ``View/focusable(_:)``; "Your own focus look" in <doc:FocusSystem> says
    /// how to replace it.
    ///
    /// - Parameters:
    ///   - isFocusable: Whether the view can receive focus.
    ///   - interactions: The interactions the view supports. `.edit` adds
    ///     click-to-focus.
    nonisolated public func focusable(_ isFocusable: Bool = true, interactions: FocusInteractions) -> some View {
        FocusableModifier(content: self, isFocusable: isFocusable, interactions: interactions)
    }

    /// Marks this view as a focus stop registered as `id`, with the given
    /// interactions: for the framework's own chrome, which moves the focus to
    /// the stop by its id, as a notification toast with no buttons is reached
    /// from F6.
    nonisolated package func focusable(id: String, interactions: FocusInteractions) -> some View {
        FocusableModifier(content: self, isFocusable: true, interactions: interactions, explicitFocusID: id)
    }
}

/// `StateStorage` property indices for ``FocusableModifier`` (a static index on
/// the generic type isn't allowed, so it lives at file scope).
private enum FocusableStateIndex {
    // Negative: infrastructure slots share the wrapped content's identity,
    // and 0... belongs to a composite content view's own @State. See
    // `StateStorage.StateKey`'s reserved-range table.
    static let focusID = -10
}

/// Registers its content as a focus stop (see ``View/focusable(_:)``). It
/// measures as `content`, told what it tells it when it draws: under
/// `.focusable(false)` a plain button keeps no cells for a focus bullet
/// (``EnvironmentValues/declinesFocus``).
nonisolated struct FocusableModifier<Content: View>: View {
    let content: Content
    let isFocusable: Bool
    let interactions: FocusInteractions
    /// The id it registers under, or `nil` for one made from its identity.
    var explicitFocusID: String?

    @MainActor var body: Never {
        fatalError("FocusableModifier renders via Renderable")
    }
}

// MARK: - Renderable

@MainActor extension FocusableModifier: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // Register the focus stop BEFORE rendering content, so this view precedes
        // any focusable children in the ring (as a control registers before its
        // label). Returns the id only when a stop was actually registered.
        let focusID = registerFocusStop(context: context)

        var contentContext = declining(context)

        // `.focusable(false)` is not "add no stop of my own" — SwiftUI's
        // parameter is documented as "`false` otherwise", the view not taking
        // part in focus at all — so the content's OWN registrations have to stop
        // too, or a `Button` told it is not focusable goes on taking Tab and
        // Return. `isFocusSuppressed` is that, and centrally: every control
        // reaches the ring through `FocusRegistrar.register`, which consults it,
        // and a replay out of a value memo consults the serving frame's copy.
        //
        // One-way, and deliberately so. This is the same flag `.hidden()` sets,
        // and a `.focusable()` inside a hidden subtree must STAY out of the ring
        // — there is no picture for Tab to land on — so the `true` case must not
        // write `false` here. An inner `.focusable(true)` therefore does not
        // re-open a subtree an ancestor closed, which is how `.disabled(_:)`
        // composes two files over, and is recorded as a deviation in
        // `Documentation/SwiftUI parity/SwiftUI compatibility guide.md`.
        if !isFocusable { contentContext.environment.isFocusSuppressed = true }

        // Tell the content whether it holds the focus, the way SwiftUI's
        // `.focusable()` does. Without this the modifier makes a view reachable
        // by Tab and gives it no way to SAY so: `\.isFocused` stayed false
        // however the ring moved, and an app's own control could be focused
        // while drawing exactly as it does when it is not. `.contextMenu` had
        // been publishing it for its own content all along; this is the same
        // thing, from the modifier that actually owns the focus stop.
        // Published, not assigned: a bare assignment is invisible to a memo
        // inside the content, which then served the unfocused frame after Tab
        // arrived (see `FocusRegistration.publishIsFocused`).
        let isFocused = focusID.map { FocusRegistration.isFocused(context: context, focusID: $0) }
        FocusRegistration.publishIsFocused(isFocused, context: context, into: &contentContext)

        // The help written INSIDE the view is its help too, for the help key,
        // as SwiftUI's view has one help however its modifiers are ordered:
        // a focused stop gathers it as its content draws, and an unfocused
        // one keeps an outer stop's gathering away from its own content, so a
        // help reaches the stop nearest it (`EnvironmentValues.focusStopHelp`).
        // So are the pictures inside it, for its Shift+F10 to open the Copy
        // Image menu of the one it holds (`EnvironmentValues.focusStopPictures`).
        let gathered: FocusStopHelp?
        let pictures: FocusStopPictures?
        if isFocused == true {
            gathered = FocusStopHelp()
            pictures = FocusStopPictures()
            contentContext.environment.focusStopHelp = gathered
            contentContext.environment.focusStopPictures = pictures
        } else {
            gathered = nil
            pictures = nil
            if contentContext.environment.focusStopHelp != nil { contentContext.environment.focusStopHelp = nil }
            if contentContext.environment.focusStopPictures != nil {
                contentContext.environment.focusStopPictures = nil
            }
        }
        contentContext.environment.outerFocusStop = focusID.map { OuterFocusStop(id: $0, identity: context.identity) }
        if let focusID,
            context.environment.enclosingContextMenuFocusCapture?.share(focusID, at: context.identity) == true
        {
            // A render side effect: a memo between here and the enclosing
            // `ContextMenuModifier` must not serve a frame that would not share
            // the stop again (see `EnclosingContextMenuFocusCaptureKey`).
            context.environment.volatileReadTracker?.recordRenderSideEffect()
        }
        contentContext.environment.enclosingContextMenuFocusCapture = nil

        var buffer = TUIView.renderToBuffer(content, context: contentContext)

        // A focused stop says so: the standard focus tint behind its cells, where
        // SwiftUI on macOS draws a focus ring round the view (the owner's ruling
        // A-FOCUSABLE-1 (b), 2026-11-20; a ring needs a cell on every side, which a
        // terminal layout has no spare cells for). Until then the view took Tab and
        // the keys and looked exactly as it did unfocused.
        //
        // Only for this stop's OWN focus, which is what keeps nesting from drawing
        // it twice: a control inside registers a stop of its own, so while it
        // holds the focus this one does not, and draws nothing, and while this one
        // does, the control draws unfocused over the tint.
        if isFocused == true, context.indicatesFocus(true) {
            buffer = focusTinted(buffer, context: context)
        }

        // Published once the content has drawn, so an inner `.help` inside a
        // focused `.focusable()` wins over an outer `.help` without the outer
        // one temporarily clobbering `TooltipState.focused` while the inner
        // `HelpModifier` checks whether to attach its `.popover` panel. Not
        // where a control inside the view carries a focus id of its own: a
        // `Button("…").help("…")` in a focusable container explains the
        // button, which hasn't the focus.
        if let focusID {
            pictures?.registerOpenKey(focusID: focusID, context: context)
            let hasInnerControl = buffer.hitTestRegions.contains(where: { $0.focusID != nil })
            if let text = gathered?.text, !hasInnerControl {
                FocusRegistration.publishHelpText(
                    text, owner: gathered?.owner, context: context, focusID: focusID)
            } else if let text = context.environment.helpText {
                FocusRegistration.publishHelpText(
                    text, owner: context.environment.helpOwner, context: context, focusID: focusID)
            }
        }

        // `.edit` → a left press anywhere on the view focuses it. Not while an
        // ancestor suppresses focus: `registerFocusStop` still hands back an id
        // there (it must — the id's `StateStorage` slot has to stay marked
        // active, and the ring's own guard lives one call further in), but
        // nothing filed it, so the click would land on `FocusManager.focus(id:)`
        // with an id no section holds — a pending intent, re-rendering for a
        // couple of passes to look for a control that is not coming.
        if let focusID, interactions.contains(.edit),
            !context.environment.isFocusSuppressed,
            let mouseDispatcher = context.environment.mouseEventDispatcher,
            let focusManager = context.environment.focusManager
        {
            // The region goes BEHIND the content's, as a container's does, so
            // what is inside the view hears the pointer first, as in SwiftUI:
            // a tap gesture, a hover or a help, a mouse handler, a button. In
            // front of them, as it was until 2026-11-20, it took every left
            // press and the hover, and none of them heard anything. It takes
            // a press nothing inside took, so that the press doesn't go on to
            // what lies behind the view (a scroll view's viewport would focus
            // the scroll view), and it captures the press so the release comes
            // back here. The focusing is the dispatcher's, done for every left
            // press on the view whoever takes it
            // (`MouseEventDispatcher.focusPressedView(_:)`); a press that
            // reaches the region by another way, passed through by a drag
            // handle in front, focuses the view here.
            let handlerID = mouseDispatcher.register(in: context) { event in
                guard event.button == .left else { return false }
                switch event.phase {
                case .pressed:
                    focusManager.focus(id: focusID)
                    return true
                case .released:
                    return true
                default:
                    return false
                }
            }
            mouseDispatcher.fileClickFocus(focusID, manager: focusManager, for: handlerID, in: context)
            // Behind the content, its pointer shapes are in front of the region,
            // and show without being filed as seen through it.
            buffer.hitTestRegions.insert(
                contentsOf: buffer.frameHitRegions(handlerID: handlerID, focusID: focusID), at: 0)
        }

        return buffer
    }

    /// `buffer`, the focused view's content, on the focus tint.
    ///
    /// The tint is the neutral focus wash a list's cursor row breathes on a row
    /// the selection does not include (`Palette.focusWashEmphasis(appearsActive:)`):
    /// one focus identity with every other focus on screen, in the palette, on the
    /// shared clock, reversed where the wash cannot be drawn (without colour,
    /// breathing by weight where the host draws bold), and held still in the
    /// plain wash while the view does not appear active. Painted behind the
    /// finished content by the painter a menu's focused row uses
    /// (`FrameBuffer.onHighlight`), so a cell that states its own background keeps
    /// it, the content's fades are spent against the tint, and the content's own
    /// runs are dropped for as long as it breathes, their next steps rendered on
    /// their behalf, as on a cursor row.
    ///
    /// Where the person asks for cues that don't rest on colour (Differentiate
    /// Without Color) the tint is reverse video over the palette's pair, still,
    /// as a focused button's is (`FrameBuffer.reversedWithoutColor`); without
    /// colour the wash is already that reversal.
    private func focusTinted(_ buffer: FrameBuffer, context: RenderContext) -> FrameBuffer {
        guard !buffer.lines.isEmpty else { return buffer }
        let palette = context.environment.palette
        let tint: HighlightFill =
            context.statesWithoutColor && ColorDepth.current != .noColor
            ? .reversed(ink: palette.foreground, field: palette.background)
            : palette.focusWashEmphasis(appearsActive: context.environment.appearsActive)
        return buffer.onHighlight(
            tint, width: buffer.width, wakeToken: "focusable-dropped-run-\(context.identity.path)", context: context)
    }

    /// Registers a bare focus stop unless the view is disabled, not focusable, or
    /// this is a measurement pass. Returns the persisted focusID, or `nil` if no
    /// stop was registered.
    private func registerFocusStop(context: RenderContext) -> String? {
        // Disabled views MUST NOT register — they neither steal focus nor
        // participate in the ring.
        guard isFocusable,
            context.environment.isEnabled,
            !context.isMeasuring,
            context.environment.focusManager != nil
        else { return nil }

        let id = FocusRegistration.persistFocusID(
            context: context,
            explicitFocusID: explicitFocusID,
            defaultPrefix: "focusable",
            propertyIndex: FocusableStateIndex.focusID)

        // `triggerKeys: []` → a focus stop that consumes no keys, so the content
        // keeps whatever key behaviour it already has (Enter/Space fall through).
        // Help is published after `content` renders so an inner `.help` is not
        // clobbered mid-walk by an outer `.help` on the stop.
        var registrationContext = context
        registrationContext.environment.helpText = nil
        registrationContext.environment.helpOwner = nil
        FocusRegistration.register(
            context: registrationContext,
            handler: ActionHandler(focusID: id, action: {}, triggerKeys: []),
            focusID: id)
        return id
    }
}

// MARK: - Layoutable

@MainActor extension FocusableModifier: Layoutable {
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: modifiedContext(context))
    }

    /// One environment application deeper, as the render walk hands its
    /// content — bumped by hand, never through `publishIsFocused`, which must
    /// not note from a measure (see there).
    fileprivate func modifiedContext(_ context: RenderContext) -> RenderContext {
        var contentContext = declining(context)
        contentContext.environmentApplicationDepth += 1
        return contentContext
    }

    /// `context`, telling the content under `.focusable(false)` that it can
    /// never hold the focus (``EnvironmentValues/declinesFocus``), in the
    /// measure and the render alike, since what it changes is a width: a plain
    /// button there keeps no cells for a focus bullet. One-way, as
    /// `isFocusSuppressed` is.
    ///
    /// Noted on every pass, `true` and `false` alike, and not assigned: a
    /// memoised button below is compared by its own value, which a flip of
    /// `isFocusable` up here leaves as it was, so only the note tells its memo
    /// that its width moved.
    fileprivate func declining(_ context: RenderContext) -> RenderContext {
        context.settingNotedEnvironment(\.declinesFocus, to: context.environment.declinesFocus || !isFocusable)
    }
}

// MARK: - Seeing Through the Wrapper (the READ direction)

// Groups: `Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/`.
/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it. It also hands on
/// the members of a group it is written on, each inside a copy of it, as
/// SwiftUI puts a modifier written on a group round each member.
@MainActor extension FocusableModifier: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View { rewrappingFormRow(view) }

    var wrappedContent: Content { content }

    /// Its content's context: the environment depth its measure gives it (``SingleContentWrapper/wrappedContentContext(_:)``).
    func wrappedContentContext(_ context: RenderContext) -> RenderContext? { modifiedContext(context) }
}

/// `.focusable` written on a form row makes the row the form lays out a focus
/// stop, and it keeps its place, as SwiftUI's form keeps a modified row.
@MainActor extension FocusableModifier: FormRowRewrapping {
    func rewrappingFormRow<V: View>(_ row: V) -> any View {
        FocusableModifier<V>(
            content: row, isFocusable: isFocusable, interactions: interactions, explicitFocusID: explicitFocusID)
    }
}

// MARK: - Removal Transitions

/// Draws its content unchanged, at its own identity, so a removal transition
/// written inside it plays — see `DrawsContentUnchanged`. Unchanged but for the
/// focus tint behind a focused view's cells, which a departing picture does
/// without: it is the view leaving, and the focus leaves it.
@MainActor extension FocusableModifier: DrawsContentUnchanged {}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension FocusableModifier: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension FocusableModifier: GridRowProviding where Content: GridRowProviding {}

struct OuterFocusStop: Equatable {
    let id: String
    let identity: ViewIdentity
}

/// Box passed down by an enclosing `ContextMenuModifier` so an inner
/// `.focusable()` can share its focus stop with the context menu instead of
/// creating a second Tab stop.
///
/// Only one that is the menu's whole content: a menu on a container opens for
/// all of it, so it keeps a stop of its own, whatever views in it can be
/// focused.
@MainActor
final class FocusableStopCapture {
    /// The identity of the view the menu is on.
    private let content: ViewIdentity

    /// The stop that is shared, once one has drawn.
    private(set) var focusID: String?

    init(content: ViewIdentity) {
        self.content = content
    }

    /// Shares the stop `focusID`, of a view at `identity`, if that is the
    /// menu's whole content and none is shared yet. Returns `true` when the
    /// stop was recorded.
    @discardableResult
    func share(_ focusID: String, at identity: ViewIdentity) -> Bool {
        guard self.focusID == nil,
            identity.isWholeContent(of: content, withoutEntering: { $0 is any ImageAspectEnding.Type })
        else { return false }
        self.focusID = focusID
        return true
    }
}

extension RenderContext {
    /// Ends the sharing of a context menu's stop with a focusable view below
    /// (``FocusableStopCapture``), in the context a container gives its
    /// content, for one whose core is no ``ImageAspectEnding``.
    ///
    /// Writes only what is set, which is seldom.
    mutating func endFocusableStopCapture() {
        guard environment.enclosingContextMenuFocusCapture != nil else { return }
        environment.enclosingContextMenuFocusCapture = nil
    }
}

extension EnvironmentValues {
    private struct OuterFocusStopKey: EnvironmentKey {
        static let defaultValue: OuterFocusStop? = nil
    }

    /// The focus stop of an immediately enclosing `.focusable()` modifier
    /// (matched by `ViewIdentity` so it never leaks across container children),
    /// allowing a `.contextMenu` inside `.focusable()` to share that stop
    /// instead of registering a duplicate Tab stop.
    var outerFocusStop: OuterFocusStop? {
        get { self[OuterFocusStopKey.self] }
        set { self[OuterFocusStopKey.self] = newValue }
    }

    /// Render-neutral: a mailbox an inner `.focusable()` posts its focus ID
    /// into, and nothing draws from it. A new box is handed down each frame
    /// `ContextMenuModifier` renders, and compared by identity it kept every
    /// memo inside `.contextMenu` from serving; a `.focusable()` that posts
    /// into it declares a render side effect instead, so nothing that posted
    /// is stored.
    private struct EnclosingContextMenuFocusCaptureKey: EnvironmentKey, _RenderNeutralEnvironmentKey {
        static let defaultValue: FocusableStopCapture? = nil
    }

    var enclosingContextMenuFocusCapture: FocusableStopCapture? {
        get { self[EnclosingContextMenuFocusCaptureKey.self] }
        set { self[EnclosingContextMenuFocusCaptureKey.self] = newValue }
    }
}
