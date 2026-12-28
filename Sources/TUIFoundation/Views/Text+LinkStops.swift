//  🖥️ TUI — A Terminal UI framework for Swift
//  Text+LinkStops.swift
//
//  A link inside a `Text` as a control (the owner's ruling B85-KEYBOARD,
//  2026-10-23, "full control"): each link is a focus stop that Tab reaches,
//  breathes while it holds the focus as a `Link` does, and does what a `Link`
//  does on Return, Space or a click — opens or copies its destination and
//  shows it in a popover — with `Link`'s menu on Shift+F10, the Menu key or a
//  right-click.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore

// MARK: - Where the links were drawn

/// The cells each link of a text was drawn in, noted as the text draws
/// (`Text.rendered(context:linkSpans:routesLinks:)`).
///
/// A link is a run of the text, or several side by side where its words are
/// in several styles, and is named by the first of them
/// (`Text.linkStarts(in:)`). The text wraps, so a link is one span per row it
/// reaches: a span is a row and the columns of that row the link takes.
final class TextLinkSpans {
    /// One row's piece of a link.
    struct Span: Equatable {
        /// Index in the text's laid-out lines before `lineSpacing` / `gaps` interleaving.
        let line: Int
        var row: Int
        let column: Int
        var width: Int

        /// The span as a rectangle of cells.
        var rect: CellRect { CellRect(x: column, y: row, width: width, height: 1) }
    }

    /// Pre-attributed per-line fragments and resolved styles captured during the
    /// initial unramped draw, allowing `_TextLinksCore.breathing` to recolour only
    /// the rows containing the focused link instead of re-rendering the whole text.
    struct LinkRecolourRecipe {
        let fragments: [[(text: String, run: Int)]]
        let resolvedRunStyles: [TextStyle]
        let baseSequences: [String?]
        let openings: [String?]?
        let hasTranslucentRun: Bool
    }

    /// Each link's spans, by the index of its first run, top row first.
    private(set) var byLink: [Int: [Span]] = [:]

    /// The recolouring recipe from the initial unramped draw, or `nil` when the
    /// text used a ramp, shadow, or whole-text shape and must fall back to full renders.
    var recipe: LinkRecolourRecipe?

    func recordRecipe(
        fragments: [[(text: String, run: Int)]],
        resolvedRunStyles: [TextStyle],
        sequences: [String?],
        openings: [String?]?
    ) {
        let hasTranslucent = resolvedRunStyles.contains {
            $0.foregroundColor?.isOpaque == false || $0.backgroundColor?.isOpaque == false
        }
        recipe = LinkRecolourRecipe(
            fragments: fragments, resolvedRunStyles: resolvedRunStyles,
            baseSequences: sequences, openings: openings, hasTranslucentRun: hasTranslucent)
    }

    /// The blank rows a paragraph's `lineHeight` put after each line, as the
    /// text drew them, or `nil` for none (``space(by:)``).
    private var gaps: [Int]?

    /// Notes where each link's fragments are in the pre-attributed `fragments`
    /// of the text's laid-out lines, sharing the single attribution pass with
    /// `Text.concatenatedLines`.
    func note(_ fragments: [[(text: String, run: Int)]], runs: [Text.Run], gaps: [Int]?) {
        byLink.removeAll(keepingCapacity: true)
        self.gaps = gaps
        let starts = Text.linkStarts(in: runs)
        for (lineIndex, line) in fragments.enumerated() {
            var column = 0
            for fragment in line {
                let width = fragment.text.strippedLength
                defer { column += width }
                guard width > 0, runs.indices.contains(fragment.run), runs[fragment.run].link != nil else { continue }
                let link = starts[fragment.run]
                // The next style of the same link carries its span on.
                if let spans = byLink[link], let last = spans.last,
                    last.line == lineIndex, last.column + last.width == column
                {
                    byLink[link]?[spans.count - 1].width += width
                } else {
                    byLink[link, default: []].append(
                        Span(line: lineIndex, row: lineIndex, column: column, width: width))
                }
            }
        }
    }

    /// Moves each span from its line to its row, `spacing` blank rows
    /// standing between lines and a paragraph's line height's after them
    /// (`LineSpacingRows`).
    func space(by spacing: Int) {
        guard spacing > 0 || gaps != nil else { return }
        for link in byLink.keys {
            byLink[link] = byLink[link]?.map { span in
                var spaced = span
                spaced.row = LineSpacingRows.row(ofLine: span.row, spacing: spacing, gaps: gaps)
                return spaced
            }
        }
    }
}

// MARK: - Drawing a text

@MainActor extension Text {
    /// Whether this text could register a focus stop (`TextLinkStops`): a
    /// localised text may expand to markdown links, and a multi-run text may
    /// carry link or live runs. A plain text with none of those never
    /// registers focus and can skip layout/wrapping/escaping during a focus
    /// walk probe.
    var mayRegisterFocus: Bool {
        if localization != nil { return true }
        guard let runs else { return false }
        return runs.contains { $0.link != nil || $0.live != nil }
    }

    /// The text drawn.
    ///
    /// - Parameters:
    ///   - linkSpans: Where to note the cells each link run is drawn in, for
    ///     the link stops (`TextLinkStops`); `nil` to note nothing.
    ///   - routesLinks: Whether a text whose links are focus stops here is
    ///     drawn by them: `false` when they are what is drawing it.
    func rendered(context: RenderContext, linkSpans: TextLinkSpans?, routesLinks: Bool) -> FrameBuffer {
        // A text whose links are focus stops is drawn by them, which draw it
        // through here again with `routesLinks` off (decisions B85). Only a
        // text with runs can have a link: every other pays a nil check.
        if routesLinks, let runs, let routed = TextLinkStops.render(self, runs: runs, context: context) {
            return routed
        }
        // A style of the whole text that is neither a colour nor a level
        // (`Text+ForegroundStyle.swift`): the plain text, drawn with it in
        // force. A text with no runs pays a nil check.
        if runs != nil, let (plain, styled) = inWholeTextShape(context) {
            return plain.rendered(context: styled, linkSpans: linkSpans, routesLinks: routesLinks)
        }
        var shadowing: Paint?
        let buffer = drawn(context: context, shadowing: &shadowing, linkSpans: linkSpans, routesLinks: routesLinks)
        guard let shadowing else { return buffer }
        linkSpans?.recipe = nil
        // A shadowed foreground style's shadows, cast from the letters drawn
        // in it (``ShapeStyle/shadow(_:)``).
        return buffer.castingShadows(of: shadowing, context: context, owner: Text.self)
    }
}

// MARK: - The route

/// Whether a text's links are focus stops here, and the drawing of one whose
/// links are.
@MainActor
enum TextLinkStops {
    /// The text drawn with its links as focus stops, or `nil` where they are
    /// none: the text has no link, or this is a measure, or the links are not
    /// controls here.
    ///
    /// Not controls:
    ///
    /// - where the destination is written on the row
    ///   (``LinkDisplay/urlInParentheses``, ``LinkDisplay/urlOnly``), as a
    ///   ``Link`` is not one there;
    /// - in a disabled subtree, or one whose focus is suppressed
    ///   (`.focusable(false)`, `.allowsHitTesting(false)`);
    /// - in a list's or table's row, where the list is the stop and the row
    ///   reports to it (as a context menu in a row does);
    /// - outside a running app, with no focus system to be stops in.
    ///
    /// A focus system is what makes them stops, as it is for a `Button`: not
    /// a mouse dispatcher, which only the pointer's regions need
    /// (`_TextLinksCore.pointerRegions`). The lazy stack's walk for the row
    /// Tab lands on draws its rows with the dispatcher taken away
    /// (`_VStackCore.probeContext`), so no row it merely looks at leaves a
    /// click region or a hover in the live one; while a link was a stop only
    /// where there was a dispatcher, that walk never found one, and Tab passed
    /// a link 300 rows down a `LazyVStack` that a `VStack`'s Tab lands on.
    static func render(_ text: Text, runs: [Text.Run], context: RenderContext) -> FrameBuffer? {
        guard !context.isMeasuring, runs.contains(where: { $0.link != nil }) else { return nil }
        let environment = context.environment
        guard environment.linkDisplay == .popover, environment.isEnabled, !environment.isFocusSuppressed,
            environment.focusManager != nil, context.stateStorage != nil,
            environment.listRowEditRestrictions?.currentRowIndex == nil
        else { return nil }
        // The stops are the runs of the words drawn, so they are read here,
        // once: read again in a subtree's language, and a live run as what it
        // reads at this frame. Drawn as they were, through the text as made,
        // the spans were noted under the runs of the words drawn and looked up
        // in the runs of the text as made: a translation that put its link in
        // another run trapped, one that swapped two links opened the other,
        // and a live run read as several styled runs moved every link after
        // it (LEAF-1, RICH-16). And a focused link did not breathe there: its
        // recoloured copy was read again from the key, and lost the colour.
        let shown = text.reading(in: context)
        let read = shown.readingLive(declaringIn: context, measuring: false) ?? shown
        guard let readRuns = read.runs, readRuns.contains(where: { $0.link != nil }) else { return nil }
        // A child identity for the links' state: the text is a leaf, and
        // whatever renders it may keep `@State` at the text's own identity.
        return TUIView.renderToBuffer(
            _TextLinks(text: read), context: context.withChildIdentity(type: _TextLinks.self, index: 0))
    }

    /// The id of the focus stop of the link whose first run is `run` of the text drawn at
    /// `identity`: `text-link-<identity path>#<run>`.
    static func focusID(identity: ViewIdentity, run: Int) -> String {
        "text-link-\(identity.path)#\(run)"
    }
}

// MARK: - State across frames

/// What a text's link stops keep from one frame to the next.
///
/// A reference, held in `@State`, so the closures made in one frame read
/// what the next frame drew: where the links are, for the popover's anchor,
/// and which holds the focus, for the menu, which opens on the focused link.
@MainActor
final class TextLinkStopState {
    nonisolated init() {}

    /// Each link's spans as last drawn on the live page, by its first run, as
    /// everything here names a link.
    var spans: [Int: [TextLinkSpans.Span]] = [:]

    /// The link that held the focus when the page last drew, by run.
    var focused: Int?

    /// Each link's gate against a held Return's repeats, by run
    /// (``LinkActivationGate``).
    private var gates: [Int: LinkActivationGate] = [:]

    /// The gate of the link at `run`.
    func gate(_ run: Int) -> LinkActivationGate {
        if let gate = gates[run] { return gate }
        let gate = LinkActivationGate()
        gates[run] = gate
        return gate
    }

    /// Where the popover of the link at `run` attaches: its first span, or
    /// the text's origin before it has drawn.
    func anchor(of run: Int?) -> CellRect {
        guard let run, let first = spans[run]?.first else { return CellRect(x: 0, y: 0, width: 1, height: 1) }
        return first.rect
    }
}

// MARK: - The links' presentations

/// A text whose links are controls: the text and its stops
/// (``_TextLinksCore``), the menu a link opens, and the popover that shows a
/// link's destination — `Link`'s two presentations, for the link that holds
/// the focus.
private struct _TextLinks: View {
    let text: Text

    /// The run whose destination the popover shows, if it is up.
    @State private var shown: Int?

    @State private var stops = TextLinkStopState()

    @Environment(\.openURL) private var openURL
    @Environment(\.clipboardAccess) private var clipboard
    @Environment(\.linkActivation) private var activation
    /// The app's event clock, which a held Return's repeats are timed on
    /// (``LinkActivationGate``).
    @Environment(\.eventClockNanos) private var eventClockNanos

    var body: some View {
        // Resolved now, in the render, and captured: a closure that ran later
        // and read `@Environment` would read it outside a render pass.
        let open = openURL
        let clipboard = self.clipboard
        let activation = self.activation
        let clock = eventClockNanos ?? { MonotonicClock.nowNanoseconds }
        let stops = self.stops
        let showing = $shown
        // As `Link`'s activation: opens or copies, as `.linkActivation(_:)`
        // says, and either way raises the popover, which shows where the link
        // goes on a machine that may not be the user's.
        let activate: (Int, URL) -> Void = { run, destination in
            guard stops.gate(run).allows(nowNanos: clock()) else { return }
            AmbientApp.renderState?.noteControlActivated()
            switch activation {
            case .open: open(destination)
            case .copy: _ = clipboard.write(destination.absoluteString, announcingSuccess: true)
            }
            showing.wrappedValue = run
        }
        let destination = shown.flatMap { run in text.runs?.indices.contains(run) == true ? text.runs?[run].link : nil }
        return PopoverPresentationModifier(
            content: ContextMenuModifier(
                content: _TextLinksCore(text: text, stops: stops, activate: activate),
                menuItems: _TextLinkMenu(
                    text: text, stops: stops, clipboard: clipboard,
                    show: { if let run = stops.focused { showing.wrappedValue = run } }),
                keyboardRoute: .contentStopRegions),
            isPresented: Binding(get: { showing.wrappedValue != nil }, set: { if !$0 { showing.wrappedValue = nil } }),
            // `verbatim`: a URL is content, not a lookup key. A right-click on
            // it offers Copy Link, as on a `Link`'s.
            popover: ContextMenuModifier(
                content: Text(verbatim: destination?.absoluteString ?? ""),
                menuItems: Button(localized: LocalizationKey.Menu.copyLink) { [clipboard] in
                    if let destination { _ = clipboard.write(destination.absoluteString, announcingSuccess: true) }
                },
                keyboardRoute: .contentStops),
            attachmentAnchor: .rect(.rect(stops.anchor(of: shown))),
            arrowEdge: .bottom,
            ownsPresentation: true)
    }
}

extension _TextLinks: ResolvesOwnEnvironment {
    func resolveOwnEnvironment(_ environment: EnvironmentValues) {
        _openURL.resolveEnvironment(environment)
        _clipboard.resolveEnvironment(environment)
        _activation.resolveEnvironment(environment)
        _eventClockNanos.resolveEnvironment(environment)
    }
}

/// The menu of the link that holds the focus: `Link`'s, with Show Link and
/// the copies. A right-click on a link gives it the focus before the menu
/// opens (``_TextLinksCore``), so the focused link is the one asked about.
private struct _TextLinkMenu: View {
    let text: Text
    let stops: TextLinkStopState
    let clipboard: ClipboardAccess
    let show: () -> Void

    var body: some View {
        if let run = stops.focused, let runs = text.runs, runs.indices.contains(run), let destination = runs[run].link {
            LinkContextMenu(
                destination: destination, label: Self.label(Text.linkWords(from: run, in: runs)),
                clipboard: clipboard, show: show)
        }
    }

    /// The link's words, for Copy Label and Copy as Markdown.
    private static func label(_ words: String) -> LinkLabelText {
        let label = LinkLabelText()
        label.text = words.trimmingCharacters(in: .whitespaces)
        return label
    }
}

// MARK: - The stops

/// The text, and a focus stop for each of its links: registered with the
/// focus system, breathing while it holds the focus, and answering the
/// pointer over each row's piece of it.
private struct _TextLinksCore: View, Renderable {
    let text: Text
    let stops: TextLinkStopState
    let activate: (Int, URL) -> Void

    var body: Never {
        fatalError("_TextLinksCore renders via Renderable")
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let spans = TextLinkSpans()
        let drawn = text.rendered(context: context, linkSpans: spans, routesLinks: false)
        // Noted by line; a line is a row apart from the spacing between them,
        // which is the environment's, as `Text` reads it.
        spans.space(by: context.environment.lineSpacing)
        // Where it is drawn, as `Text` files it (`FrameBuffer.filingTextFrame(context:)`).
        guard !context.isMeasuring, let runs = text.runs else { return drawn.filingTextFrame(context: context) }
        // The page beneath an open menu is a picture drawn unfocused into a
        // throwaway focus system: what it says is not where the focus is.
        // Nor is a draw with no mouse dispatcher, which no pointer reaches: a
        // lazy stack's walk looking for a row to focus (`probeContext`), into a
        // focus system of its own, or the menu bar's unseen commands. Either
        // would leave its own spans and no focused link for the menu.
        let live = context.environment.focusManager?.isBackdrop != true
            && context.environment.mouseEventDispatcher != nil
        var focused: Int?
        var regions: [HitTestRegion] = []
        for run in spans.byLink.keys.sorted() {
            // Bounded all the same: the spans are noted against the runs drawn,
            // which are these (``TextLinkStops/render(_:runs:context:)``).
            guard runs.indices.contains(run), let destination = runs[run].link, let runSpans = spans.byLink[run],
                !runSpans.isEmpty
            else { continue }
            let focusID = TextLinkStops.focusID(identity: context.identity, run: run)
            let activate = self.activate
            FocusRegistration.register(
                context: context,
                handler: ActionHandler(focusID: focusID, action: { activate(run, destination) }),
                focusID: focusID)
            if FocusRegistration.isFocused(context: context, focusID: focusID) { focused = run }
            let stops = self.stops
            regions += Self.pointerRegions(
                runSpans, focusID: focusID, activate: { activate(run, destination) },
                pointedAt: { stops.focused = run }, context: context)
        }
        if live {
            stops.spans = spans.byLink
            stops.focused = focused
        }
        var buffer = drawn
        if let focused, let focusedSpans = spans.byLink[focused] {
            buffer = breathing(
                focused, spans: focusedSpans, drawn: drawn, recipe: spans.recipe,
                runs: runs, context: context)
        }
        buffer.hitTestRegions += regions
        return buffer.filingTextFrame(context: context)
    }

    /// The text with the link at `run` breathing, as a focused `Link`'s words
    /// do: drawn once for each colour of the breath, its rows that the link
    /// reaches replayed from those drawings (``BreathingLabel``). The other
    /// rows stand still.
    ///
    /// Where a breath can't say it — without colour, and where the focus holds
    /// still at the bright end the link rests at — the link's spans are
    /// reversed instead, as a focused `Link`'s label is, and nothing breathes.
    ///
    /// - Parameter spans: Where the link is, one span per row it reaches.
    private func breathing(
        _ run: Int, spans: [TextLinkSpans.Span], drawn: FrameBuffer,
        recipe: TextLinkSpans.LinkRecolourRecipe?, runs: [Text.Run], context: RenderContext
    ) -> FrameBuffer {
        let palette = context.environment.palette
        let resting = (runs[run].styleStatingLink(in: context.environment).foregroundColor ?? .palette.accent)
            .resolve(with: palette)
        let ends = BorderRenderer.breathEnds(from: resting, on: context.environment.enclosingSurface)
        let cycle = context.environment.selectionEmphasis.cycle(true)
        if let recipe, !recipe.hasTranslucentRun {
            return breathingWithRecipe(
                run, spans: spans, drawn: drawn, recipe: recipe, runs: runs,
                ends: ends, cycle: cycle, context: context)
        }
        if context.statesWithoutColor || context.focusHoldsStill {
            // Reversed spans replace any breath, so skip rendering the 16 breath frames entirely.
            var buffer = text.recolouringLink(from: run, to: ends.bright)
                .rendered(context: context, linkSpans: nil, routesLinks: false)
            for span in spans {
                buffer = buffer.reversedWithoutBreath(
                    if: true, rows: span.row..<(span.row + 1), columns: span.column..<(span.column + span.width),
                    context: context)
            }
            return buffer
        }
        let ownRuns = drawn.animatedCells.count
        var buffer = BreathingLabel.draw(ends: ends, cycle: cycle, indicating: true, isMeasuring: false) { colour in
            text.recolouringLink(from: run, to: colour).rendered(context: context, linkSpans: nil, routesLinks: false)
        }
        // The breath's runs come after the text's own; only the link's rows
        // need one.
        let own = buffer.animatedCells.prefix(ownRuns)
        let rows = Set(spans.map(\.row))
        let breath = buffer.animatedCells.dropFirst(ownRuns).filter { rows.contains($0.offsetY) }
        buffer.animatedCells = Array(own) + breath
        return buffer
    }

    /// Row-scoped recolouring fast path: updates only the lines spanned by the
    /// focused link across the breath's distinct colours, leaving every other
    /// row of the paragraph untouched.
    private func breathingWithRecipe(
        _ run: Int, spans: [TextLinkSpans.Span], drawn: FrameBuffer,
        recipe: TextLinkSpans.LinkRecolourRecipe, runs: [Text.Run],
        ends: (dim: Color, bright: Color), cycle: SelectionEmphasisCycle, context: RenderContext
    ) -> FrameBuffer {
        let palette = context.environment.palette
        let link = runs[run].link
        var linkEnd = run + 1
        while linkEnd < runs.count, runs[linkEnd].link == link { linkEnd += 1 }

        var targetRows: [(line: Int, row: Int)] = []
        for span in spans where targetRows.last?.row != span.row {
            targetRows.append((span.line, span.row))
        }

        func recolour(_ colour: Color) -> [String] {
            let resolved = colour.resolve(with: palette)
            var sequences = recipe.baseSequences
            for index in run..<linkEnd {
                var style = recipe.resolvedRunStyles[index]
                style.foregroundColor = resolved
                sequences[index] = ANSIRenderer.styleSequence(for: style.opaqueColours)
            }
            return targetRows.map {
                Text.styledLine(recipe.fragments[$0.line], sequences: sequences, openings: recipe.openings)
            }
        }

        var buffer = drawn
        if context.statesWithoutColor || context.focusHoldsStill {
            let brightLines = recolour(ends.bright)
            for (index, target) in targetRows.enumerated() where target.row < buffer.lines.count {
                buffer.lines[target.row] = brightLines[index]
            }
            for span in spans {
                buffer = buffer.reversedWithoutBreath(
                    if: true, rows: span.row..<(span.row + 1), columns: span.column..<(span.column + span.width),
                    context: context)
            }
            return buffer
        }

        let breath = cycle.colors(dim: ends.dim, bright: ends.bright)
        let now = breath.isEmpty ? ends.bright : breath[cycle.step % breath.count]
        let nowLines = recolour(now)
        for (index, target) in targetRows.enumerated() where target.row < buffer.lines.count {
            buffer.lines[target.row] = nowLines[index]
        }
        guard cycle.isAnimating(dim: ends.dim, bright: ends.bright) else { return buffer }

        var made: [(ink: Color, lines: [String])] = [(now, nowLines)]
        let framed: [[String]] = breath.map { ink in
            if let same = made.first(where: { $0.ink == ink }) { return same.lines }
            let lines = recolour(ink)
            made.append((ink, lines))
            return lines
        }
        for (index, target) in targetRows.enumerated() where target.row < buffer.lines.count {
            let rowFrames = framed.map { $0[index] }
            guard let first = rowFrames.first else { continue }
            buffer.animatedCells.append(
                AnimatedCellRun(
                    offsetX: 0, offsetY: target.row, width: first.strippedLength,
                    frames: rowFrames, frameTicks: cycle.frameTicks, clock: cycle.clock))
        }
        return buffer
    }

    /// One region per span of a link, each answering the pointer over it: a
    /// press gives the link the focus, and the release over it activates it,
    /// as a button's click does; a secondary press gives it the focus and
    /// passes on, so the menu beneath opens on it (`ContextMenuModifier`'s
    /// `.contentStopRegions`).
    ///
    /// - Parameter pointedAt: Notes the link as the one the menu is about at
    ///   once, as the press arrives: the page beneath the open menu is drawn
    ///   into a throwaway focus system, so the frame that draws the menu
    ///   cannot say which link took the focus.
    private static func pointerRegions(
        _ spans: [TextLinkSpans.Span], focusID: String, activate: @escaping () -> Void,
        pointedAt: @escaping () -> Void, context: RenderContext
    ) -> [HitTestRegion] {
        guard let dispatcher = context.environment.mouseEventDispatcher else { return [] }
        let focusManager = context.environment.focusManager
        return spans.map { span in
            let width = span.width
            // Weak: the dispatcher holds this handler, and the focus manager
            // must not live on in it after its loop.
            let handlerID = dispatcher.register(in: context) { [weak focusManager] event in
                let secondary = event.button == .right || (event.button == .left && event.ctrl)
                switch event.phase {
                case .pressed where secondary:
                    focusManager?.focus(id: focusID)
                    pointedAt()
                    return false
                case .pressed where event.button == .left:
                    focusManager?.focus(id: focusID)
                    return true
                case .released where event.button == .left && !event.ctrl:
                    // Over the piece pressed, as a button's click must end
                    // over the button.
                    if event.y == 0, (0..<width).contains(event.x) { activate() }
                    return true
                default:
                    return false
                }
            }
            // A click (decisions B89): what ranks it against a gesture around
            // the text. Its own test above stays — a release over another
            // piece of the same link is no click on this one.
            dispatcher.fileClickRecognizer(.plain, for: handlerID, in: context)
            // A pointing hand over it, where TUI's controls set their own
            // shapes, as over a `Link` (`Button`'s link style): a link is the
            // one thing the hand always marks (`pointingHandCursor(over:)`).
            // It had none, though the scope's own documentation names a link
            // inside a `Text` (found by the cursor survey, 2026-10-28).
            dispatcher.fileControlPointerShape(.link, for: handlerID, in: context)
            return HitTestRegion(
                offsetX: span.column, offsetY: span.row, width: width, height: 1, handlerID: handlerID,
                focusID: focusID)
        }
    }
}

// MARK: - Recolouring a link

@MainActor extension Text {
    /// This text with the link whose first run is `start` drawn in `colour`:
    /// a link's words, in all their styles, at one moment of its breath.
    fileprivate func recolouringLink(from start: Int, to colour: Color) -> Text {
        guard var runs, runs.indices.contains(start) else { return self }
        let link = runs[start].link
        for (index, run) in zip(runs.indices, runs).dropFirst(start) {
            guard run.link == link else { break }
            var style = run.style
            style.foregroundColor = colour
            runs[index] = Run(
                text: run.text, style: style, live: run.live, link: run.link, attributes: run.attributes,
                alignment: run.alignment, lineRows: run.lineRows)
        }
        var recoloured = self
        recoloured.runs = runs
        return recoloured
    }
}
