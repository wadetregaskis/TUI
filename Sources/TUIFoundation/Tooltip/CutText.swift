//  🖥️ TUI — A Terminal UI framework for Swift
//  CutText.swift
//
//  A text that was cut to fit shows the whole of itself as a tooltip: how it
//  leaves the whole where it is drawn, and how a view that draws its texts
//  itself answers for the ones it cut.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

// MARK: - How it is shown

/// How a cut text's tooltip is shown: the subtree's tooltip settings where the
/// text is drawn, small enough to travel in its region's identifier.
package struct CutTextSettings: Equatable, Sendable {
    /// Whether it also shows when the control it is in takes the focus.
    package let revealsOnFocus: Bool
    /// How it is presented.
    package let style: TooltipStyle
    /// How long the pointer rests on it first, in seconds; infinite for never.
    package let delaySeconds: Double

    /// The settings in force in `environment`, or `nil` where tooltips are
    /// off. Every one at once (``TooltipTrigger/always``) is for the help an
    /// app wrote: a panel for each cut cell of a table would cover the table,
    /// so a cut text shows there as it does by default.
    package init?(_ environment: EnvironmentValues) {
        let trigger = environment.tooltipTrigger
        guard trigger != .never else { return nil }
        revealsOnFocus = trigger.revealsOnFocus
        style = trigger.presentation(environment.tooltipStyle)
        delaySeconds = environment.tooltipDelay
    }

    /// Whole microseconds, which hold every delay up to an hour as it was
    /// written, and a longer one, an infinite one or no number as never.
    private static let never = UInt32.max

    /// The settings as a cut text's region carries them.
    var packed: UInt64 {
        let micros = (delaySeconds * 1_000_000).rounded()
        let delay = micros < Double(Self.never) ? UInt32(max(0, micros)) : Self.never
        return UInt64(delay) | (style == .statusBar ? 1 << 32 : 0) | (revealsOnFocus ? Self.focusBit : 0)
    }

    /// The settings a region carries, ``packed``.
    init(packed: UInt64) {
        let delay = UInt32(truncatingIfNeeded: packed)
        delaySeconds = delay == Self.never ? .infinity : Double(delay) / 1_000_000
        style = packed & 1 << 32 != 0 ? .statusBar : .popover
        revealsOnFocus = packed & Self.focusBit != 0
    }

    /// The bit of ``packed`` that is ``revealsOnFocus``.
    private static let focusBit: UInt64 = 1 << 33

    /// Whether `region`, if it is a cut text's own, carries ``revealsOnFocus``.
    static func revealsOnFocus(packed region: HitTestRegion.HandlerID) -> Bool {
        region.isWrittenCutText && region.cutTextSettings & focusBit != 0
    }
}

// MARK: - Leaving it

extension FrameBuffer {
    /// Leaves `whole` over this buffer, the drawing of a text that was cut to
    /// fit it, for a tooltip to show: nothing while measuring, where tooltips
    /// are off, or for a text drawn redacted.
    ///
    /// The string goes by reference, and is laid out only if it is shown.
    ///
    /// - Parameters:
    ///   - whole: All of the text, as it is drawn: cased, spelled for the
    ///     terminal, and with no escape sequences.
    ///   - frame: Where in this buffer the text is; all of it where `nil`.
    ///   - context: The context the text is drawn in.
    package mutating func fileCutText(_ whole: String, over frame: CellRect? = nil, context: RenderContext) {
        let frame = frame ?? CellRect(x: 0, y: 0, width: width, height: height)
        guard !context.isMeasuring, frame.width > 0, frame.height > 0,
            context.environment.effectiveRedactionReasons.isEmpty,
            let settings = CutTextSettings(context.environment)
        else { return }
        hitTestRegions.append(
            .cutText(whole, width: frame.width, height: frame.height, settings: settings.packed)
                .shifted(byX: frame.x, y: frame.y))
    }
}

/// A view that draws many texts itself, such as a table, and finds the ones
/// it cut only when a tooltip wants them.
package struct CutTextSource {
    /// How its texts' tooltips are shown.
    let settings: CutTextSettings
    /// The cut texts that touch a part of the view's region, and where each
    /// is, in the region's own cells.
    let texts: (CellRect) -> [(text: String, frame: CellRect)]

    /// - Parameters:
    ///   - settings: How the texts' tooltips are shown.
    ///   - texts: ``texts``, which the dispatcher, having no actor of its own,
    ///     asks on the main actor's thread, where the input it handles is.
    init(settings: CutTextSettings, texts: @escaping @MainActor (CellRect) -> [(text: String, frame: CellRect)]) {
        self.settings = settings
        self.texts = { part in
            guard MainActorCheck.isCurrent else { return [] }
            return MainActor.assumeIsolated { texts(part) }
        }
    }

    /// The journal kind of ``MouseEventDispatcher/registerCutTexts(_:over:in:)``.
    static let kind = EffectJournal.Kind("cutTexts")
}

// MARK: - Finding it

/// A cut text on the screen: the whole of it, where it is, and how to show it.
package struct CutText: Sendable {
    package let text: String
    package let frame: CellRect
    package let settings: CutTextSettings

    /// What names it to the tooltip state: itself, wherever it is drawn.
    package var owner: String { "cut text \(text)" }
}

extension MouseEventDispatcher {
    /// The cut texts the frame on screen holds, besides those written in its
    /// regions.
    struct CutTexts {
        /// The views that find theirs when asked, by the identifiers of their
        /// regions.
        var sources: [HitTestRegion.HandlerID: CutTextSource] = [:]
        /// Whether the frame has a cut text at all, or a view that may, so
        /// that where clicks are reported the pointer's moves are too.
        var onScreen = false
        /// The one the pointer was last found on.
        var hovered: CutText?
    }

    /// Files a view that answers for the texts it cut, and returns the region
    /// for it, `frame` in the view's own cells; `nil` where tooltips are off
    /// or the view is drawn redacted.
    ///
    /// - Parameters:
    ///   - texts: The cut texts touching a part of `frame`, whose origin is
    ///     `frame`'s, in reading order. Called between frames, so it registers nothing.
    ///   - frame: Where the texts are.
    ///   - context: The view's context.
    @MainActor
    package func registerCutTexts(
        _ texts: @escaping @MainActor (CellRect) -> [(text: String, frame: CellRect)], over frame: CellRect,
        in context: RenderContext
    ) -> HitTestRegion? {
        guard !context.isMeasuring, frame.width > 0, frame.height > 0,
            context.environment.effectiveRedactionReasons.isEmpty,
            let settings = CutTextSettings(context.environment)
        else { return nil }
        let source = CutTextSource(settings: settings, texts: texts)
        let id = HitTestRegion.HandlerID.cutTextSource(handlerIDs.id(registeredIn: context))
        cutTexts.sources[id] = source
        context.environment.volatileReadTracker?.recordReplayableEffect()
        context.recordingEffectJournal?.append(
            EffectJournal.Entry(kind: CutTextSource.kind, channelToken: context.environment.keyChannelToken) {
                $0.environment.mouseEventDispatcher?.cutTexts.sources[id] = source
            })
        return HitTestRegion(
            offsetX: frame.x, offsetY: frame.y, width: frame.width, height: frame.height, handlerID: id)
    }

    /// Notes whether the frame about to be shown holds a cut text
    /// (``effectiveSupport(baseConfig:)``).
    ///
    /// - Returns: Whether it does, and whether one of them shows as the
    ///   control it is in takes the focus.
    package func noteCutTexts(in regions: [HitTestRegion]) -> (any: Bool, onFocus: Bool) {
        // One pass that reads no text, as every frame makes it.
        var (any, onFocus) = (false, false)
        for region in regions where region.isCutText {
            any = true
            onFocus = onFocus || CutTextSettings.revealsOnFocus(packed: region.handlerID)
        }
        cutTexts.onScreen = any
        if any, !onFocus { onFocus = cutTexts.sources.values.contains(where: \.settings.revealsOnFocus) }
        return (any, onFocus)
    }

    /// The cut texts of `regions` that touch `rect`, in reading order.
    package func cutTexts(touching rect: CellRect, in regions: [HitTestRegion]) -> [CutText] {
        var found: [CutText] = []
        for region in regions where region.isCutText {
            guard let part = rect.intersection(region.frame) else { continue }
            if let text = region.cutText {
                found.append(
                    CutText(
                        text: text, frame: region.frame,
                        settings: CutTextSettings(packed: region.handlerID.cutTextSettings)))
            } else if let source = cutTexts.sources[region.handlerID] {
                let (dx, dy) = (region.localOriginX, region.localOriginY)
                found += source.texts(CellRect(x: part.x - dx, y: part.y - dy, width: part.width, height: part.height))
                    .map {
                        CutText(
                            text: $0.text,
                            frame: CellRect(
                                x: $0.frame.x + dx, y: $0.frame.y + dy, width: $0.frame.width, height: $0.frame.height),
                            settings: source.settings)
                    }
            }
        }
        return found.enumerated().sorted {
            ($0.element.frame.y, $0.element.frame.x, $0.offset) < ($1.element.frame.y, $1.element.frame.x, $1.offset)
        }.map(\.element)
    }

    /// The cut text of `regions` drawn at a cell: the last drawn there.
    package func cutText(at x: Int, y: Int, in regions: [HitTestRegion]) -> CutText? {
        let cell = CellRect(x: x, y: y, width: 1, height: 1)
        for region in regions.reversed() where region.isCutText && region.contains(x: x, y: y) {
            if let found = cutTexts(touching: cell, in: [region]).last { return found }
        }
        return nil
    }

    // MARK: Under the pointer

    /// The region of the cut text under the pointer, which hears the pointer
    /// as a view with help does, inside every view round it
    /// (``registerHoverObserver(in:_:)``): its handler is filed here, when the
    /// pointer is found on it, so that a cut text costs a frame no handler.
    func hoveredCutText(at x: Int, y: Int) -> HitTestRegion? {
        guard regions.contains(where: { $0.isCutText && $0.contains(x: x, y: y) }), let tooltips = tooltipState,
            let cut = cutText(at: x, y: y, in: regions)
        else { return nil }
        cutTexts.hovered = cut
        let id = HitTestRegion.HandlerID.hoveredCutText(hash: cut.text.hashValue)
        noteHoverObserver(id)
        _ = register(id: id) { [weak self, weak tooltips] event in
            guard let tooltips else { return false }
            let now = Int64(bitPattern: self?.nowNanos() ?? MonotonicClock.nowNanoseconds)
            switch event.phase {
            case .entered:
                let tookPlace = tooltips.hovering(
                    cut.text, owner: cut.owner, handlerID: id, nowNanos: now, style: cut.settings.style,
                    delaySeconds: cut.settings.delaySeconds, isCutText: true)
                return tookPlace || tooltips.isCandidateDue(owner: cut.owner, text: cut.text, nowNanos: now)
            case .exited:
                return tooltips.leaving(cut.text, owner: cut.owner, nowNanos: now)
            default:
                return false
            }
        }
        return HitTestRegion(
            offsetX: cut.frame.x, offsetY: cut.frame.y, width: cut.frame.width, height: cut.frame.height,
            handlerID: id)
    }

    /// Where the text the hover knows by `id` is on the screen, or `nil`
    /// where it is nowhere on it: asked for a tooltip the status bar holds up
    /// (``TooltipState/held``), which is the only time every cut text is
    /// looked through.
    func region(ofHoveredCutText id: HitTestRegion.HandlerID) -> HitTestRegion? {
        for region in regions where region.isCutText {
            for cut in cutTexts(touching: region.frame, in: [region])
            where HitTestRegion.HandlerID.hoveredCutText(hash: cut.text.hashValue) == id {
                return HitTestRegion(
                    offsetX: cut.frame.x, offsetY: cut.frame.y, width: cut.frame.width, height: cut.frame.height,
                    handlerID: id)
            }
        }
        return nil
    }

    // MARK: At the focus

    /// Claims the cut texts of the control that holds the focus as its help,
    /// for the help key to show, where it has no help of its own: a button's
    /// label, or the row of a list or a table the keyboard is on, one text a
    /// line.
    ///
    /// - Parameters:
    ///   - regions: The frame's regions.
    ///   - focusID: What holds the focus.
    ///   - nowNanos: The frame's instant.
    /// - Returns: Where the text is, or the control or row where there are
    ///   several, for the tooltip to hang from; `nil` where nothing is cut or
    ///   the control has help.
    @discardableResult
    package func claimCutTexts(in regions: [HitTestRegion], focusID: String?, nowNanos: Int64) -> CellRect? {
        guard let focusID, let tooltips = tooltipState, tooltips.focused.map({ $0.text.isEmpty || $0.isCutText }) ?? true,
            regions.contains(where: \.isCutText),
            // The least of its regions: a list's or a table's row on which the
            // cursor is, beside the whole of it.
            let place = regions.lazy.filter({ $0.focusID == focusID && !$0.isGeometryMarker && $0.width > 0 && $0.height > 0 })
                .min(by: { $0.height < $1.height })?.frame
        else { return nil }
        let cuts = cutTexts(touching: place, in: regions)
        guard let first = cuts.first else { return nil }
        var lines: [String] = []
        for cut in cuts where !lines.contains(cut.text) { lines.append(cut.text) }
        tooltips.focusing(
            lines.joined(separator: "\n"), owner: "cut texts \(focusID)", focusID: focusID, handlerID: nil,
            nowNanos: nowNanos, style: first.settings.style, delaySeconds: first.settings.delaySeconds,
            revealsItself: first.settings.revealsOnFocus, isCutText: true)
        return cuts.count == 1 ? first.frame : place
    }

    /// Whether the frame on screen has any cut text: looked for each time it
    /// is asked, as a table has to look at its cells.
    var hasCutTextOnScreen: Bool {
        regions.contains { $0.isCutText && ($0.cutText != nil || !cutTexts(touching: $0.frame, in: [$0]).isEmpty) }
    }

    /// ``claimCutTexts(in:focusID:nowNanos:)`` of the frame on screen, for a
    /// press of the help key between frames.
    package func claimCutTextsOnScreen(focusID: String?) {
        claimCutTexts(in: regions, focusID: focusID, nowNanos: Int64(bitPattern: nowNanos()))
    }
}

extension HitTestRegion {
    /// The cells the region covers.
    fileprivate var frame: CellRect { CellRect(x: offsetX, y: offsetY, width: width, height: height) }
}

extension CellRect {
    /// The part of this rectangle inside `other`; `nil` where they share no cell.
    fileprivate func intersection(_ other: Self) -> Self? {
        let (left, top) = (max(x, other.x), max(y, other.y))
        let (right, bottom) = (min(x + width, other.x + other.width), min(y + height, other.y + other.height))
        return left < right && top < bottom ? Self(x: left, y: top, width: right - left, height: bottom - top) : nil
    }
}
