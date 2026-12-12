//  🖥️ TUI — A Terminal UI framework for Swift
//  ToolbarBar.swift
//
//  A window toolbar as the chrome host draws it: the items placed in it, laid
//  out, each in the environment and at the identity of the view that declared
//  it.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// MARK: - A Bar's Items

/// The items of one of the window's toolbars, laid out in a row: the leading
/// items, the title (or the principal items in its place), and the trailing
/// items, secondary before primary.
///
/// Pure composition — every item is drawn by ``_ToolbarEntryView``, which puts
/// it back where it was declared. The chrome host frames the row and gives it
/// a focus section of its own.
struct _ToolbarBarRow: View {
    /// The bar's items, in declaration order.
    let entries: [WindowChromeState.ToolbarEntry]

    /// The window's title, shown at the leading end when nothing is principal.
    let title: String

    /// The window's subtitle, shown under the title.
    let subtitle: String

    /// Whether the title keeps its place beside principal items
    /// (`.toolbarRole(.editor)`) rather than giving it to them.
    var keepsTitleBesidePrincipal = false

    /// Whether this is a row of presented content's, where a modal interface's
    /// actions lie as in a sheet's button row: the destructive ones leading,
    /// the cancellation then the confirmation ones last.
    var isPresentation = false

    var body: some View {
        let items = entries.filter { !$0.isTitleMenu }
        let leading = items.filter { region(of: $0) == .leading }
        let principal = items.filter { region(of: $0) == .principal }
        let trailing =
            items.filter { region(of: $0) == .secondary }
            + inButtonRowOrder(items.filter { region(of: $0) == .trailing })
        HStack(spacing: 1) {
            _ToolbarItemRun(entries: leading)
            if principal.isEmpty || keepsTitleBesidePrincipal, !title.isEmpty {
                // The first title menu declared makes the title its pull-down.
                if let menu = entries.first(where: \.isTitleMenu) {
                    _ToolbarEntryView(entry: menu, titleSlot: _ToolbarTitleSlot(title: title, subtitle: subtitle))
                } else {
                    _ToolbarTitle(title: title, subtitle: subtitle)
                }
            }
            Spacer(minLength: 0)
            if !principal.isEmpty {
                _ToolbarItemRun(entries: principal)
                Spacer(minLength: 0)
            }
            _ToolbarItemRun(entries: trailing)
        }
    }
}

extension _ToolbarBarRow {
    /// Where `entry` sits in this row.
    private func region(of entry: WindowChromeState.ToolbarEntry) -> ToolbarItemPlacement.Region {
        isPresentation && entry.placement.role == .destructiveAction ? .leading : entry.placement.region
    }

    /// `entries` in the order a sheet's button row lays them out — the rest,
    /// then the cancellation items, then the confirmation items — in presented
    /// content; as declared elsewhere.
    private func inButtonRowOrder(_ entries: [WindowChromeState.ToolbarEntry]) -> [WindowChromeState.ToolbarEntry] {
        guard isPresentation else { return entries }
        func rank(_ entry: WindowChromeState.ToolbarEntry) -> Int {
            switch entry.placement.role {
            case .cancellationAction: 1
            case .confirmationAction: 2
            default: 0
            }
        }
        return entries.enumerated()
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
            .map(\.element)
    }
}

// MARK: - A Run of Items

/// One region's items, handed to the row's stack one child per item: a
/// flexible ``ToolbarSpacer`` as a `Spacer`, which the stack shares its spare
/// room with, and anything else as the item drawn where it was declared
/// (``_ToolbarEntryView``).
///
/// A provider, because a stack tells a spacer by its child's TYPE. Drawn
/// inside an item, a spacer was an item of no width, and the items either side
/// of it stayed together; chosen by an `if` in a `ForEach` row it was the same,
/// since a stack flattens a conditional only where it is the stack's own
/// child. Each child here is built as the type it is.
struct _ToolbarItemRun: View, Renderable, ChildViewProvider {
    /// The region's items, in order.
    let entries: [WindowChromeState.ToolbarEntry]

    var body: Never { fatalError("_ToolbarItemRun renders via Renderable") }

    func childViews(context: RenderContext) -> [ChildView] {
        entries.indices.map { index in
            entries[index].isFlexibleSpace
                ? ChildView(Spacer(minLength: 0), childIndex: index)
                : ChildView(_ToolbarEntryView(entry: entries[index]), childIndex: index)
        }
    }

    /// Outside a stack — where the row never puts it — the items side by side.
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        TUIView.renderToBuffer(HStack(spacing: 1) { self }, context: context)
    }
}

// MARK: - One Item

/// One toolbar item, drawn in the environment of the view that declared it and
/// at the identity it was given there — so a `.disabled(_:)` written above
/// `.toolbar` disables it, its `@State` survives from frame to frame, and its
/// focus ID is derived from where it was declared, not from where the bar is.
///
/// What it keeps from the bar is what the bar is to it: the focus section its
/// controls join, the bar's key channels, and the bar's width and height.
///
/// ## Inert items
///
/// An item is drawn INERT — its controls in no focus ring, its keys and
/// shortcuts registered nowhere that dispatches, its click regions dropped —
/// when either side says so:
///
/// - the bar, while a modal holds the input: the chrome host draws the whole
///   bar through `isolatedForBackground()`;
/// - the declaration, when the view that declared it was drawn as a backdrop
///   (the same isolation: a `.dimmed()` subtree, the page beneath a modal).
///   Its environment carries the backdrop's throwaway channels, and they are
///   kept rather than swapped for the bar's live ones — swapped, a `.toolbar`
///   inside `.dimmed()` was the one live part of a subtree drawn as inert.
///
/// While its customizable toolbar is customized, an item is no control
/// either, but a thing to drag (``_ToolbarItemDrag``).
///
/// The one region an inert item keeps is the app's line of key hints
/// (``StatusBar``'s `init()`, see ``WindowChromeState/appLineHandlerIDs``):
/// it shows the keys the app answers now, and a click there does what the key
/// does. Every other region went, in both bars — the bottom bar used to keep
/// all of its regions under a modal, a rule written when nothing but the line
/// of key hints could be in it, so a `Button` placed there stayed clickable
/// behind a sheet.
struct _ToolbarEntryView: View, Renderable, Layoutable {
    let entry: WindowChromeState.ToolbarEntry

    /// The title a title menu shows, when this item is the title's.
    var titleSlot: _ToolbarTitleSlot?

    var body: Never { fatalError("_ToolbarEntryView renders via Renderable") }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // Never stored by a memo around the bar: the item renders at the
        // identity it was declared at, which is not under the bar's, so a
        // change to its `@State` would invalidate nothing the bar's memo is
        // keyed under, and the memo would go on serving the old picture.
        context.environment.volatileReadTracker?.recordRenderSideEffect()
        let entryContext = entryContext(context)
        if context.availableWidth <= 0, !context.isMeasuring {
            return renderedForShortcutsAlone(entryContext)
        }
        var buffer = TUIView.renderToBuffer(entry.view, context: entryContext)
        if let item = entry.customizableItem, let chrome = context.environment.windowChrome,
            chrome.customizingToolbarID == item.toolbarID
        {
            // While its toolbar is customized, dragged rather than used.
            _ToolbarItemDrag.make(item, of: &buffer, chrome: chrome, context: entryContext)
        } else if isInert(in: context), !buffer.hitTestRegions.isEmpty {
            let live = context.environment.windowChrome?.appLineHandlerIDs ?? []
            // The targets, not the geometry markers: an inert item is still
            // drawn where it is (`HitTestRegion.geometryMarker(_:)`).
            buffer.hitTestRegions.removeAll { !$0.isGeometryMarker && !live.contains($0.handlerID) }
        }
        return buffer
    }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(entry.view, proposal: proposal, context: entryContext(context))
    }

    /// An item the row had no cell left for — a bar too narrow for its items
    /// cuts the last of them to nothing — drawn nowhere: rendered at the width
    /// it asks for, for the keyboard shortcuts it registers alone, as a closed
    /// menu's items are (`withRegistrationOnlyChannels()`), so it takes no
    /// focus and no click, and its shortcut still works.
    ///
    /// Not left unrendered, which is not the same: the focus went to the
    /// button nobody could see, and Return pressed it. Nor dropped, which
    /// would take its shortcut away with the cells.
    private func renderedForShortcutsAlone(_ entryContext: RenderContext) -> FrameBuffer {
        entryContext.withThrowawayFrameDemand { quiet in
            var unseen = quiet.withRegistrationOnlyChannels()
            unseen.availableWidth = max(1, measureChild(entry.view, proposal: .unspecified, context: quiet).width)
            unseen.hasExplicitWidth = false
            _ = TUIView.renderToBuffer(entry.view, context: unseen)
        }
        return FrameBuffer()
    }

    /// Whether the item is drawn inert: see the type's discussion.
    private func isInert(in context: RenderContext) -> Bool {
        entry.environment.drawsBackdrop || context.environment.drawsBackdrop
    }

    /// `context`, under the declaring view's environment and identity, with the
    /// bar's own channels put back — unless the declaration was a backdrop's,
    /// whose throwaway channels stay.
    private func entryContext(_ context: RenderContext) -> RenderContext {
        let bar = context.environment
        var environment = Self.withBarChannels(entry.environment, from: bar)
        // The window's toolbar label style, over the declaring view's label
        // style — the bar is where the label is drawn — and under any the item
        // states itself. Not a presentation's rows: a sheet's buttons are not
        // the window's toolbar.
        if !bar.presentationHostsToolbar { environment.toolbarLabelStyle?.apply(to: &environment) }
        if let titleSlot { environment.toolbarTitleSlot = titleSlot }
        var entryContext = context.withEnvironment(environment)
        entryContext.identity = entry.identity
        // At a depth of its own, as at an identity of its own: the bar is
        // reached by more than one route — its rows measured bare for their
        // heights, drawn through a stack — and the depth a route had come to
        // was the item's. Measured one application shallower than drawn, an
        // item's erased content noted its type at a second depth, and with
        // `AnyView`s nested in one item the measure's outer note was the
        // drawing's inner one, so each pass cleared what the other kept
        // (HUNT-DEPTH, 2026-12-05). Nothing else is drawn at the item's
        // identity, so no other slot is at its depths to tell apart.
        entryContext.environmentApplicationDepth = 0
        return entryContext
    }

    /// `environment`, a declaring view's, with the bar's live channels from
    /// `bar` put back: the active focus section and the volatile-read tracker
    /// always, and the focus manager, key dispatcher and shortcut registry
    /// unless the declaration was a backdrop's, whose throwaway channels stay.
    /// Marked as drawn in a toolbar, where `.toolbarItemHidden(_:)` hides a
    /// view.
    ///
    /// What every view a bar draws from another subtree's environment starts
    /// from: its items here, a `DefaultToolbarItem`'s search field, and the
    /// customisation panel's previews.
    static func withBarChannels(_ environment: EnvironmentValues, from bar: EnvironmentValues) -> EnvironmentValues {
        var environment = environment
        environment.activeFocusSectionID = bar.activeFocusSectionID
        if !environment.drawsBackdrop {
            environment.focusManager = bar.focusManager
            environment.keyEventDispatcher = bar.keyEventDispatcher
            environment.keyboardShortcutRegistry = bar.keyboardShortcutRegistry
            environment.drawsBackdrop = bar.drawsBackdrop
        }
        environment.volatileReadTracker = bar.volatileReadTracker
        environment.drawsToolbarItem = true
        return environment
    }
}

// MARK: - The Title

/// The window's title as a bar draws it: bold, with the subtitle under it in
/// the secondary colour. In the top bar's title slot, or wherever a
/// `DefaultToolbarItem(kind: .title)` places it.
struct _ToolbarTitle: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: title).bold()
            if !subtitle.isEmpty {
                Text(verbatim: subtitle).foregroundStyle(.palette.foregroundSecondary)
            }
        }
    }
}
