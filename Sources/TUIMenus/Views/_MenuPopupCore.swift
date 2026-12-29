//  🖥️ TUI — A Terminal UI framework for Swift
//  _MenuPopupCore.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

/// The open/closed state of one pop-up ``Menu`` — a manual StateStorage box
/// (not `@State`) marked active each frame, the same pattern the context menu
/// and the Picker drop-down use.
@MainActor
final class MenuPopupState {
    /// Whether the menu is currently shown.
    var isOpen = false {
        didSet {
            guard oldValue != isOpen else { return }
            lastBoundPresented = isOpen
            if let presentedBinding, presentedBinding.wrappedValue != isOpen {
                presentedBinding.wrappedValue = isOpen
            }
            if let stateBox { stateBox.value = self }
        }
    }
    /// The menu's `isPresented:` binding, as of the latest render pass.
    var presentedBinding: Binding<Bool>?
    /// The last value synced with ``presentedBinding``.
    var lastBoundPresented: Bool?
    /// The open menu's highlight and its rows — see ``MenuPopupController``.
    let controller = MenuPopupController()
    /// Back-reference to the owning `StateBox`, so flipping ``isOpen`` bumps the
    /// box's revision and invalidates `.equatable()` ancestors.
    weak var stateBox: StateBox<MenuPopupState>?
    /// Whether a menu section was active on an earlier frame and may still need
    /// tearing down once closed.
    var needsSectionTeardown = false

    /// Closes the menu — chosen from, dismissed, or let go of — dropping its
    /// highlight. Idempotent.
    func close() {
        isOpen = false
        controller.closed()
    }

    /// The menu, as the press that opens it hands it to the dispatcher for the
    /// rest of its gesture (``MouseEventDispatcher/pressOpenedPopup(_:)``).
    ///
    /// Built once, on first use, rather than on every read: the trigger button
    /// carries it on every frame (``Button/menuTrigger(_:)``), and one object
    /// for the menu's life keeps that button's value the same from frame to
    /// frame. Weak, because this state holds it: a strong capture would be a
    /// cycle, and the dispatcher may hold it past the menu's removal.
    private(set) lazy var openedPopup = MouseEventDispatcher.OpenedPopup(
        isOpen: { [weak self] in self?.isOpen ?? false },
        close: { [weak self] in self?.close() })
}

/// The body of ``DefaultMenuStyle``: a collapsed label that opens the items as
/// a floating menu.
///
/// The label is an ordinary ``Button`` — so it takes focus, activates on Enter
/// or a click, and picks up whatever ``ButtonStyle`` is in force — and the open
/// menu is the same presentation `.contextMenu` uses, anchored directly beneath
/// it. Clicking the label while the menu is open closes it: the presentation's
/// dismiss backdrop covers the whole screen and takes that press first, which is
/// exactly the toggle behaviour a pop-up button has everywhere else.
struct _MenuPopupCore: View, Renderable, Layoutable {
    let label: MenuStyleConfiguration.Label
    let content: MenuStyleConfiguration.Content

    /// What a primary interaction does, or `nil` when every interaction opens
    /// the menu — see `trigger`.
    var primaryAction: (() -> Void)?

    /// Whether the menu is open, where the app keeps that — `Menu`'s
    /// `isPresented:` — or `nil`. Read as a pop-up button only: a menu drawn
    /// as a submenu's row has no state of its own to open.
    var isPresented: Binding<Bool>?

    /// StateStorage property indices. A free enum on the type because the
    /// state box is fetched from two different methods.
    private enum StateIndex {
        static let state = 0
    }

    /// Child-identity indices, so the trigger's `@State` and focus slots never
    /// collide with the items'.
    private enum ChildIndex {
        static let trigger = 0
        static let items = 1
    }

    var body: Never {
        fatalError("_MenuPopupCore renders via Renderable")
    }

    /// The menu floats *over* the page, so the layout footprint is the
    /// collapsed label — open or closed.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        if context.environment.isInPopUpMenu {
            return measureChild(submenuRow, proposal: proposal, context: context)
        }
        if context.environment.rendersForRegistrationsOnly {
            return ViewSize(width: 0, height: 0)
        }
        return measureChild(
            trigger(
                state(in: context), focusManager: context.environment.focusManager,
                // Measuring only: nothing can open, so nothing to report.
                onOpen: nil, indicator: context.environment.menuIndicatorVisibility),
            proposal: proposal, context: triggerContext(context))
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // Written in a pop-up menu, a menu is a submenu of it, as SwiftUI's is:
        // a row of the menu that opens its items beside it. Its primary action,
        // if it has one, is not on that row, as SwiftUI's is not on macOS
        // (`Tools/SwiftUIProbes/Menu items and alert buttons/pickers.out`).
        if context.environment.isInPopUpMenu {
            return TUIView.renderToBuffer(submenuRow, context: context)
        }
        if context.environment.rendersForRegistrationsOnly {
            if !context.isMeasuring {
                MenuPopover.registerItemShortcuts(
                    content,
                    context: context.withChildIdentity(
                        erasedType: MenuStyleConfiguration.Content.self, index: ChildIndex.items))
            }
            return FrameBuffer()
        }
        let state = state(in: context)
        if !context.isMeasuring {
            syncPresentedBinding(state, context: context)
        }
        if !context.environment.isEnabled, state.isOpen { state.close() }
        let sectionID = "menu-\(context.identity.path)"
        // Keep the box alive across the run loop's per-frame StateStorage GC.
        if !context.isMeasuring { context.stateStorage?.markActive(context.identity) }

        var buffer = TUIView.renderToBuffer(
            trigger(
                state, focusManager: context.environment.focusManager,
                onOpen: context.environment.menuOpenAction,
                indicator: context.environment.menuIndicatorVisibility),
            context: triggerContext(context))
        guard state.isOpen, !context.isMeasuring else {
            // Tear down a section left over from a just-dismissed menu so the
            // page's focus is restored rather than stranded.
            if !context.isMeasuring, state.needsSectionTeardown {
                context.environment.volatileReadTracker?.recordRenderSideEffect()
                context.environment.focusManager?.deactivateSection(id: sectionID)
                state.needsSectionTeardown = false
            }
            return buffer
        }
        context.environment.volatileReadTracker?.recordRenderSideEffect()
        state.needsSectionTeardown = true
        // Anchored on the row below the label, like every other drop-down;
        // `MenuPopover.present` nudges it back on-screen at the edges.
        MenuPopover.present(
            items: content, over: &buffer, controller: state.controller, sectionID: sectionID,
            itemsIndex: ChildIndex.items,
            anchor: MenuAnchor(x: 0, y: buffer.height, controlHeight: buffer.height),
            dismiss: { state.close() }, context: context)
        return buffer
    }

    /// Syncs `state.isOpen` two-way with ``isPresented``.
    private func syncPresentedBinding(_ state: MenuPopupState, context: RenderContext) {
        let binding = isPresented
        state.presentedBinding = binding
        guard let binding else {
            state.lastBoundPresented = nil
            return
        }
        context.environment.volatileReadTracker?.recordRenderSideEffect()
        let bound = binding.wrappedValue
        if bound != state.lastBoundPresented {
            state.lastBoundPresented = bound
            if bound, context.environment.isEnabled, !state.isOpen {
                state.isOpen = true
                state.controller.opened(withSelection: true)
                context.environment.menuOpenAction?()
            } else if !bound, state.isOpen {
                state.close()
            } else if bound, !context.environment.isEnabled {
                binding.wrappedValue = false
                state.lastBoundPresented = false
            }
        } else if bound != state.isOpen {
            binding.wrappedValue = state.isOpen
            state.lastBoundPresented = state.isOpen
        }
    }

    /// This menu as a row of the pop-up menu it is written in.
    private var submenuRow: _MenuSubmenuRow<MenuStyleConfiguration.Label, MenuStyleConfiguration.Content> {
        _MenuSubmenuRow(label: label, items: content)
    }

    /// The collapsed control: the caller's label plus the closed/open caret
    /// every TUI drop-down uses — or, for a menu with a primary action, the
    /// two split (see `splitTrigger`).
    @ViewBuilder
    private func trigger(
        _ state: MenuPopupState, focusManager: FocusManager?, onOpen: MenuOpenAction?,
        indicator: Visibility
    ) -> some View {
        if let primaryAction {
            splitTrigger(
                state, focusManager: focusManager, onOpen: onOpen, indicator: indicator,
                primaryAction: primaryAction)
        } else {
            menuTrigger(state, focusManager: focusManager, onOpen: onOpen, indicator: indicator)
        }
    }

    /// Opens or closes the menu, as the control's own activation.
    ///
    /// A `Button` erases how it was pressed (a click and a Return both just run
    /// the action), so the focus manager is asked which device drove the event —
    /// that is what decides whether the menu opens with a row highlighted.
    private func toggleOpen(
        _ state: MenuPopupState, focusManager: FocusManager?, onOpen: MenuOpenAction?
    ) {
        state.isOpen.toggle()
        if state.isOpen {
            state.controller.opened(withSelection: focusManager?.lastInputSource != .pointer)
            onOpen?()
        }
    }

    /// A menu with a primary action: the label is a button that performs it —
    /// Return, Space or a click — and the menu opens from the caret beside it,
    /// by a click, or from the label by the Down arrow. One focus stop: the
    /// caret takes clicks and no focus, so Tab does not stop on it twice.
    ///
    /// SwiftUI's contract is one line, "the action to perform on primary
    /// interaction with the menu"; the chevron split is how macOS draws it, and
    /// the arrow key is the keyboard's way to the rest.
    private func splitTrigger(
        _ state: MenuPopupState, focusManager: FocusManager?, onOpen: MenuOpenAction?,
        indicator: Visibility, primaryAction: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 0) {
            // As the main actor's: the public initializer would take this plain
            // value through `@isolated(any)`, at an allocation per body.
            Button(action: MainActorClosure.assumedAction(primaryAction)) { label }
                .onKeyPress(.downArrow) {
                    if !state.isOpen {
                        state.isOpen = true
                        state.controller.opened(withSelection: true)
                        // Return read right behind this is the menu's, not
                        // the primary action's.
                        MenuPopupController.noteOpenedByKey()
                        onOpen?()
                    }
                    return .handled
                }
            // `.menuIndicator(.hidden)` takes the caret away; the Down arrow
            // still opens the menu.
            if indicator != .hidden {
                // Weak: see `menuTrigger`.
                Button { [weak focusManager] in
                    toggleOpen(state, focusManager: focusManager, onOpen: onOpen)
                } label: {
                    Text(state.isOpen ? DropdownMenu.openCaret : DropdownMenu.closedCaret)
                }
                .menuTrigger(state.openedPopup)
                .focusable(false)
            }
        }
    }

    /// A menu every interaction opens: the label and caret, one button.
    private func menuTrigger(
        _ state: MenuPopupState, focusManager: FocusManager?, onOpen: MenuOpenAction?,
        indicator: Visibility
    ) -> some View {
        // Weak: the button's action is registered with the focus manager, so a
        // strong capture is a cycle, and it kept the focus manager alive after
        // the app's loop (scroll lane review 3).
        Button { [weak focusManager] in
            toggleOpen(state, focusManager: focusManager, onOpen: onOpen)
        } label: {
            HStack(spacing: 1) {
                label
                // `.menuIndicator(.hidden)` takes the caret away; the label
                // still opens the menu.
                if indicator != .hidden {
                    Text(state.isOpen ? DropdownMenu.openCaret : DropdownMenu.closedCaret)
                }
            }
        }
        // Opens on the mouse PRESS, and hands the rest of that gesture to the
        // menu — click-and-hold, drag down the rows, release on one to choose
        // it, exactly as a Mac pull-down button behaves. A plain click still
        // works: the menu simply stays up until the next click.
        .menuTrigger(state.openedPopup)
    }

    private func triggerContext(_ context: RenderContext) -> RenderContext {
        context.withChildIdentity(
            erasedType: MenuStyleConfiguration.Label.self, index: ChildIndex.trigger)
    }

    /// The persisted open/closed state, or a throwaway one outside a running
    /// app (no StateStorage — the menu then simply never opens).
    private func state(in context: RenderContext) -> MenuPopupState {
        guard let stateStorage = context.stateStorage else { return MenuPopupState() }
        let box: StateBox<MenuPopupState> = stateStorage.storage(
            for: StateStorage.StateKey(
                identity: context.identity, propertyIndex: StateIndex.state),
            default: MenuPopupState())
        if !context.isMeasuring { box.value.stateBox = box }
        return box.value
    }
}
