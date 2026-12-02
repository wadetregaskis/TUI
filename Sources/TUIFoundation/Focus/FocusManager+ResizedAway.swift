//  🖥️ TUI — A Terminal UI framework for Swift
//  FocusManager+ResizedAway.swift
//
//  The focus across a resize (`Documentation/Layout and scrolling/Scroll
//  anchoring.md` §6): a control a smaller terminal has no room for — a sheet's
//  Resize stop, a split view's divider — gives its focus to a neighbour, and
//  takes it back when it is there again, if the focus is still where the
//  resize put it. A Tab, a click or the app moving it meanwhile chooses again.
//
//  Created by Wade Tregaskis
//  License: MIT

/// The focus a resize took away: the control that held it, the section it is
/// in, and the control the resize left it on (`nil` for none).
struct FocusResizedAway {
    let from: String
    let sectionID: String
    let to: String?

    /// A focus a pass dropped: the control that held it, and its section.
    struct Drop {
        let id: String
        let sectionID: String
    }
}

/// What the focus manager keeps of the focus across a resize
/// (``FocusManager/resizeFocus``).
struct ResizeFocusState {
    /// The screen size the last pass was laid out at; `nil` before the first.
    var size: CellSize?

    /// How many passes ago the screen size changed, up to
    /// ``FocusManager/resizeSettlePasses``, which is where it stays.
    var passesSinceResize = FocusManager.resizeSettlePasses

    /// The focus a resize took from a control it left no room for, and where
    /// it went.
    var away: FocusResizedAway?

    /// Whether ``FocusManager/endRenderPass()`` is settling the focus.
    var isSettling = false

    /// How many times the focus has moved other than by a pass's end.
    var choiceGeneration: UInt64 = 0

    /// A focus this pass dropped before its end: a section gone from the ring
    /// that the render left for another (``FocusManager/noteResizeDrop(leavingFor:)``).
    var pendingDrop: FocusResizedAway.Drop?

    /// The arrangements views drew this pass in place of the ones they drew
    /// on the last (``FocusManager/noteArrangementChange(from:to:)``): the
    /// identity paths of the one left and the one drawn.
    var arrangementChanges: [(left: String, drawn: String)] = []
}

extension FocusManager {
    /// The passes a resize is taken to go on settling for: its own, and the
    /// two after it. What a size moves can settle a frame or two after the
    /// frame drawn at it — a measure the next frame reads, a state a view
    /// writes as it draws — and a control that leaves the ring then has lost
    /// its focus to the resize all the same.
    static let resizeSettlePasses = 3

    /// Notes the screen size a pass is laid out at, as it begins: what tells a
    /// pass a resize set off from any other (``passIsResized``). Called by the
    /// run loop.
    package func notePassSize(width: Int, height: Int) {
        let size = CellSize(width: width, height: height)
        let resized = resizeFocus.size.map { $0 != size } ?? false
        resizeFocus.size = size
        resizeFocus.passesSinceResize =
            resized ? 0 : min(resizeFocus.passesSinceResize + 1, Self.resizeSettlePasses)
    }

    /// Whether this pass is laid out at a new screen size, or is one of the
    /// two after it that settle what the size moved. A focus such a pass drops
    /// is a resize's doing, and handed back when the control returns
    /// (``focusResizedAway``).
    var passIsResized: Bool { resizeFocus.passesSinceResize < Self.resizeSettlePasses }

    /// The focus a resize took from a control it left no room for, and where
    /// it went: handed back when the control is there again, if nothing has
    /// moved it meanwhile (``returnFocusResizedAway()``).
    var focusResizedAway: FocusResizedAway? {
        get { resizeFocus.away }
        set { resizeFocus.away = newValue }
    }

    /// How many times the focus has moved other than by a pass's end — by a
    /// key, a click, the pointer or the app, never by the recovery, default or
    /// hand-back a pass's end makes, which a resize can set off. What a scroll
    /// view reads as the person moving the focus.
    package var focusChoiceGeneration: UInt64 { resizeFocus.choiceGeneration }

    /// Hands the focus back to the control a resize took it from, now that it
    /// can take it again, if nothing has moved it since. A focus anywhere else
    /// lets the memory go: whoever moved it chose.
    ///
    /// Called by ``endRenderPass()`` once the ring is complete, before this
    /// pass drops a focus of its own.
    func returnFocusResizedAway() {
        guard var away = focusResizedAway else { return }
        if currentFocusedID != away.to {
            // The manager's own choice since — the first control of a section
            // that took the keyboard a frame later — is the size's doing too.
            guard let focused = currentFocusedID, focused == focusScopes.autoFocusedID else {
                focusResizedAway = nil
                return
            }
            away = FocusResizedAway(from: away.from, sectionID: away.sectionID, to: focused)
            focusResizedAway = away
        }
        // In its own section first, and in any other where it came back in one
        // of its own (a split view's divider, its columns expanded again).
        let ids = [away.sectionID] + sectionIDs.filter { $0 != away.sectionID }
        guard let (sectionID, element) = ids.lazy.compactMap({ id in
            self.section(id: id)?.focusables.first { $0.focusID == away.from }.map { (id, $0) }
        }).first, element.canBeFocused
        else { return }
        focusResizedAway = nil
        if activeSectionIdentifier != sectionID { activateSection(id: sectionID) }
        focus(element)
    }

    /// The focus `id` held in section `sectionID`, dropped by this pass: a
    /// resize's doing where the pass is laid out at a new size
    /// (``passIsResized``), and `nil` otherwise, or where nothing was focused.
    func resizeDrop(of id: String?, in sectionID: String) -> FocusResizedAway.Drop? {
        guard passIsResized, let id else { return nil }
        return FocusResizedAway.Drop(id: id, sectionID: sectionID)
    }

    /// The focus `id` held in the active section, where that section has left
    /// the ring this pass: ``resizeDrop(of:in:)``'s answer for it, `nil` where
    /// the section is still registered.
    func vanishedSectionDrop(of id: String?) -> FocusResizedAway.Drop? {
        guard let activeID = activeSectionIdentifier, section(id: activeID) == nil else { return nil }
        return resizeDrop(of: id, in: activeID)
    }

    /// Notes, as the render activates section `id`, a focus it takes from a
    /// section that has left the ring on a frame a resize set off: a split
    /// view collapsing hands the keyboard from its divider's section to its
    /// column's while it draws (`NavigationSplitView`'s `endToggleRender`),
    /// before the pass's end could see the divider go.
    func noteResizeDrop(leavingFor id: String) {
        guard resizeFocus.pendingDrop == nil, let leaving = activeSectionIdentifier, leaving != id,
            section(id: leaving) == nil
        else { return }
        resizeFocus.pendingDrop = resizeDrop(of: currentFocusedID, in: leaving)
    }

    /// Notes that this pass dropped the focus `drop` names — or one the render
    /// dropped before the pass's end (``noteResizeDrop(leavingFor:)``) — on a
    /// frame laid out at a new size, and where the pass left it. Called by
    /// ``endRenderPass()`` once the focus is settled. A second resize that
    /// moves it on keeps the first control: it is the one the person chose.
    func noteFocusResizedAway(_ drop: FocusResizedAway.Drop?) {
        let drop = resizeFocus.pendingDrop ?? drop
        resizeFocus.pendingDrop = nil
        if !resizeFocus.arrangementChanges.isEmpty { resizeFocus.arrangementChanges.removeAll() }
        guard let drop, currentFocusedID != drop.id else { return }
        let from = focusResizedAway.map { Drop(id: $0.from, sectionID: $0.sectionID) } ?? drop
        focusResizedAway = FocusResizedAway(from: from.id, sectionID: from.sectionID, to: currentFocusedID)
    }

    private typealias Drop = FocusResizedAway.Drop
}
