//  🖥️ TUI — A Terminal UI framework for Swift
//  ContainerViewCore.swift
//
//  The procedural half of ``ContainerView``: the `Renderable` + `Layoutable`
//  core that assembles a titled, bordered box out of a body and a footer. Split
//  out of `ContainerView.swift` because the two together outgrew the file-length
//  budget — the public view, its config and the shared render/measure entry
//  points stay there, and everything that draws lives here.
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Container View Core

/// Internal rendering implementation for ContainerView.
///
/// This private struct contains all the complex rendering logic, allowing
/// ContainerView to have a proper `body: some View` that enables modifiers
/// to work correctly.
struct _ContainerViewCore<Content: View, Footer: View>: View, Renderable, Layoutable {
    /// The container title (rendered in border or header section). A `var`
    /// only for ``spelled(in:)``.
    var title: String?

    /// The title colour.
    let titleColor: Color?

    /// The main content.
    let content: Content

    /// The footer content (typically buttons).
    let footer: Footer?

    /// The container style configuration.
    let style: ContainerStyle

    /// The inner padding for the body.
    let padding: EdgeInsets

    /// Padding applied around the footer. A single source of truth shared by
    /// `renderToBuffer`, `sizeThatFits` and `verticalBudget` (in
    /// `ContainerView.swift`) so they cannot disagree about the footer's width
    /// budget.
    var footerPadding: EdgeInsets { EdgeInsets(horizontal: 1, vertical: 0) }

    /// Pads `buffer` to `width` cells, offsetting its content — and its hit
    /// regions/overlays — per `alignment`. A no-op for `.leading` (offset 0) or
    /// when the buffer already fills `width`. Used to place the footer; centring
    /// it here (at render, where the final width is known) rather than with a
    /// flexible frame avoids inflating the container to the full available width.
    private func aligned(_ buffer: FrameBuffer, toWidth width: Int, alignment: HorizontalAlignment) -> FrameBuffer {
        let offset = max(0, alignment.childOffset(childWidth: buffer.width, in: width))
        guard offset > 0 else { return buffer }
        let lines = buffer.lines.map { line -> String in
            let used = line.strippedLength
            let rightPad = max(0, width - offset - used)
            // Built in place (borrowed spaces, no `String(repeating:)` temporaries
            // or `+`-chain): byte-identical to the leading/trailing concatenation.
            var aligned = ""
            aligned.reserveCapacity(line.utf8.count + offset + rightPad)
            aligned += Substring.spaces(offset)
            aligned += line
            if rightPad > 0 { aligned += Substring.spaces(rightPad) }
            return aligned
        }
        return buffer.replacingLines(lines, overlayShiftX: offset)
    }

    var body: Never {
        fatalError("_ContainerViewCore renders via Renderable")
    }

    /// Measures the container analytically — mirroring `renderToBuffer`'s
    /// geometry but *measuring* the body and footer (cheap, and recursive
    /// through `Layoutable` children) instead of rendering the whole subtree
    /// and assembling its border chrome.
    ///
    /// `.border()` is a title- and footer-less `ContainerView`, so before this
    /// every bordered measure fell through `measureChild`'s render-to-measure
    /// fallback, which rendered the entire subtree to measure it — at the time
    /// *twice* (a second render at `naturalWidth + 8` probed flexibility, since
    /// retired). Nested borders multiplied that: the layout-heavy RenderHarness
    /// trees (`alignment`, `nested` — deeply nested `.border()`s) ran ~12× and
    /// ~45× slower than the border-free `frames` tree. Measuring instead of
    /// rendering removes that cost; the measure/render equivalence tests pin the
    /// two passes together.
    /// The context a structural child gets, with the axis this box lays it out
    /// along published on it — the same thing `_VStackCore` does for a real
    /// column, and for the same reader: ``Divider``.
    ///
    /// A multi-view body is an implicit column. `@ViewBuilder` packs it into a
    /// `TupleView`, whose `renderToBuffer` stacks the children vertically, and
    /// nothing in that path publishes an axis — so the body inherited the axis
    /// of whatever stack the BOX sits in. Inside an `HStack` that made a
    /// `Divider` between two stacked children a full-height `│`, which then
    /// took the interior's whole height and pushed the children after it out of
    /// the box.
    ///
    /// Not published for a single child, which is not stacked at all: a box
    /// around one view is a modifier (`.border()` is spelled as one), so it
    /// stays transparent to the axis and `Divider().border()` in a row remains
    /// the vertical rule it is in SwiftUI.
    func publishingStackAxis(
        _ context: RenderContext, stacking child: (any View)?
    ) -> RenderContext {
        guard let child, child is any ChildInfoProvider else { return context }
        return context.publishingContainerAxis(.vertical)
    }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        if let spelled = spelled(in: context) { return spelled.sizeThatFits(proposal: proposal, context: context) }
        // Resolve the space we were offered (proposal wins over the context,
        // exactly as RenderWalk.renderChild sets availableWidth/Height before rendering).
        var base = context
        base.availableWidth = proposal.width ?? context.availableWidth
        base.availableHeight = proposal.height ?? context.availableHeight

        // Inner context between the side borders (width − 2 when bordered, full
        // width when borderless), matching render.
        let hasBorder = style.hasBorder
        var innerContext = base.forBorderedContent(hasBorder: hasBorder)
        // Cleared only where one is set, as `consumeSheetSize()` clears its
        // values: a write copies the whole environment, which the context
        // shares with its parent's (`deep`: 1.0% of a frame, one copy per
        // box measured, almost never with an indicator to clear).
        if innerContext.environment.focusIndicator != nil { innerContext.environment.focusIndicator = nil }
        // A detented sheet's height belongs to the box, and to this box only —
        // see ``EnvironmentValues/sheetDetentHeight``. Consumed here so a
        // nested container does not stretch to the sheet's height as well.
        let sheetHeight = base.environment.sheetDetentHeight.map {
            min($0, max(0, base.availableHeight))
        }
        // And a presentation sizing's width, the same way.
        let sheetInnerWidth = sheetInnerWidth(base, hasBorder: hasBorder)
        innerContext.consumeSheetSize()
        let innerWidthAvailable = innerContext.availableWidth

        // The body and footer are distinct structural children, so they get
        // distinct identities (index 0 / 1) rather than both inheriting the
        // container's. Otherwise their `@State` would share a storage slot, and
        // — since a footerless container's empty footer measures to height 0,
        // giving the body the same available height — they would collide on a
        // memoized-measurement key. Must match `renderToBuffer` exactly.
        let bodyInner = publishingStackAxis(
            innerContext.withChildIdentity(type: Content.self, index: 0), stacking: content)
        let footerInner = publishingStackAxis(
            innerContext.withChildIdentity(type: Footer.self, index: 1), stacking: footer)

        // Vertical chrome: top + bottom border (only when bordered), plus the
        // optional footer separator — the same arithmetic renderToBuffer uses.
        let hasFooter = footer != nil
        let borderRows = hasBorder ? 2 : 0
        let chromeHeight = borderRows + ((hasFooter && style.showFooterSeparator) ? 1 : 0)
        let innerAvailableHeight = RenderContext.extent(
            base.availableHeight, insideChrome: chromeHeight)

        // Footer at its natural (full inner) width: gives the height the body
        // must share and the footer's contribution to the inner-width vote.
        var footerNaturalWidth = 0
        var footerNaturalHeight = 0
        var footerFlexibleHeight = false
        if let footerView = footer {
            var footerContext = footerInner
            footerContext.availableHeight = innerAvailableHeight
            let size = measureChild(
                footerView.padding(footerPadding),
                proposal: ProposedViewSize(width: innerWidthAvailable, height: innerAvailableHeight),
                context: footerContext)
            footerNaturalWidth = min(size.width, innerWidthAvailable)
            footerNaturalHeight = min(size.height, innerAvailableHeight)
            footerFlexibleHeight = size.isHeightFlexible
        }

        // Body into the space the chrome and footer leave. A scrolling body
        // goes through the SAME routine the render uses — it measures the
        // wrapped tree and applies the preferred-width policy, and measuring it
        // any other way here would put this pass and the render back into
        // disagreement (see `scrollableBodySize`).
        let bodyAvailableHeight = RenderContext.extent(
            innerAvailableHeight, insideChrome: footerNaturalHeight)
        var bodyContext = bodyInner
        bodyContext.availableHeight = bodyAvailableHeight
        let bodyWidth: Int
        let bodyHeight: Int
        // A scrolling body is pinned to a definite height by `scrollableBody`,
        // so it does not stretch its container. (The wrapped tree cannot answer
        // this: a ScrollView always reports flexible, masking its content.)
        var bodyFlexibleHeight = false
        var pulledBody = false
        // Whether the body's answer was one no budget shaped, and whole in its
        // share: the half of this box's own claim (below) its body makes.
        var bodyIsNatural = false
        if style.scrollsOverflowingBody {
            let size = scrollableBodySize(
                availableHeight: bodyAvailableHeight, innerWidth: innerWidthAvailable,
                context: bodyContext)
            bodyWidth = min(size.width, innerWidthAvailable)
            bodyHeight = min(size.height, bodyAvailableHeight)
        } else {
            var bodySize = measureChild(
                content.padding(padding),
                proposal: ProposedViewSize(width: innerWidthAvailable, height: bodyAvailableHeight),
                context: bodyContext)
            // A pulled view in the body (`ContainerViewCore+Pulled.swift`).
            if let pulled = pulledBodySize(body: bodyContext, innerWidth: innerWidthAvailable, context: base) {
                bodySize = pulled
                pulledBody = true
            }
            bodyWidth = min(bodySize.width, innerWidthAvailable)
            bodyHeight = pulledBody ? bodySize.height : min(bodySize.height, bodyAvailableHeight)
            bodyFlexibleHeight = bodySize.isHeightFlexible
            bodyIsNatural = !pulledBody && bodySize.isNaturalSize && bodySize.height <= bodyAvailableHeight
        }

        // Bordering empty content with no footer produces nothing: render's
        // `bodyBuffer.isEmpty` short-circuit returns the (empty) body as-is,
        // WITHOUT the border chrome. A body that measures to zero width or
        // height renders to an empty buffer — e.g. `EmptyView().border()`, or
        // a border squeezed so narrow (`availableWidth <= 2`) that no content
        // column survives. Mirror that here so a collapsed border doesn't
        // measure two rows/cols taller than it renders.
        if (bodyWidth == 0 || bodyHeight == 0) && footer == nil {
            return ViewSize.fixed(bodyWidth, bodyHeight)
        }

        // Inner width: the widest of title / body / footer, capped at the
        // space between the side borders.
        let titleWidth = title.map { $0.strippedLength + 4 } ?? 0
        let contentBasedWidth = max(titleWidth, bodyWidth, footerNaturalWidth, sheetInnerWidth)
        let innerWidth = base.resolveContainerWidth(
            contentWidth: contentBasedWidth, innerAvailableWidth: innerWidthAvailable)

        // Footer re-measured at the resolved inner width — a narrower footer
        // may wrap taller, exactly as the constrained re-render does.
        var footerFinalHeight = 0
        if let footerView = footer {
            // The inner width whole: the padding below takes its own cells out,
            // and taken out here as well, the footer's content was two cells
            // narrower than the box, and drawn two cells off its centre.
            var footerContext = footerInner
            footerContext.availableWidth = innerWidth
            footerContext.availableHeight = innerAvailableHeight
            let size = measureChild(
                footerView.padding(footerPadding),
                proposal: ProposedViewSize(width: innerWidth, height: innerAvailableHeight),
                context: footerContext)
            footerFinalHeight = min(size.height, innerAvailableHeight)
        }

        let footerPresent = hasFooter && footerFinalHeight > 0
        let separator = (footerPresent && style.showFooterSeparator) ? 1 : 0
        // Top + bottom border rows / left + right border columns only when bordered.
        // A sheet's detent overrides the content's own answer — the box IS the
        // named height, and `renderToBuffer` pads its body to match.
        let totalHeight =
            sheetHeight
            ?? (borderRows / 2 + bodyHeight + separator + (footerPresent ? footerFinalHeight : 0)
                + borderRows / 2)
        let totalWidth = innerWidth + (hasBorder ? 2 : 0)

        // Width-flexibility is render-derived, not inherited from the body's
        // (sometimes soft) flag: `resolveContainerWidth` caps the inner width at
        // what's available, so the container fills exactly when its content
        // wants at least that much. Reading the child's `isWidthFlexible`
        // instead would mislabel a container whose body merely *wraps* (a
        // wrapping `Text`) as filling when it actually shrinks to content.
        let fillsWidth = contentBasedWidth >= innerWidthAvailable
        // A box taking a sheet's height is flexible in it, as a width it fills
        // is flexible above: the sheet's height is offered to every box
        // beneath it (it is cleared only INSIDE a box), so two boxes stacked
        // in one sheet each took the whole of it, rigidly — the first got it
        // all and the second none. Flexible, they share it as a stack shares
        // its surplus, and a box alone still fills it.
        //
        // Natural (``ViewSize/isNaturalSize``) for a box of a body alone, as a
        // `.border()` is: the box takes its border rows off the budget, whole,
        // and reads it for nothing else, so its answer is the body's plus those
        // rows wherever the body's is the same — every budget at least as tall
        // as the box, as for a padding (`BufferModifier.keepsNaturalSize`). A
        // body of no rows returned above, unclaimed; a box clamped to its
        // budget is the budget's answer. A footer's share, a sheet's height and
        // a scrolling or pulled body all read the budget, and keep the claim
        // off. Without it, every bordered row was measured again at each budget
        // a pass asked it at: an eager chat's bubbles, at the scroll view's
        // ladder rung and then at the content's height, every frame.
        let isNatural =
            bodyIsNatural && footer == nil && sheetHeight == nil && totalHeight <= max(0, base.availableHeight)
        return ViewSize(
            width: min(totalWidth, max(0, base.availableWidth)),
            height: pulledBody ? totalHeight : min(totalHeight, max(0, base.availableHeight)),
            isWidthFlexible: fillsWidth,
            isHeightFlexible: sheetHeight != nil || bodyFlexibleHeight || footerFlexibleHeight
        ).declaringNaturalSize(isNatural)
    }

    /// The width a presentation sizing gives this box inside its side
    /// borders, or 0 where none does: the box is at least that wide, enclosing
    /// what its content leaves as interior (``EnvironmentValues/sheetProposedWidth``).
    private func sheetInnerWidth(_ context: RenderContext, hasBorder: Bool) -> Int {
        guard let width = context.environment.sheetProposedWidth else { return 0 }
        return max(0, min(width, context.availableWidth) - (hasBorder ? 2 : 0))
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        if let spelled = spelled(in: context) { return spelled.renderToBuffer(context: context) }
        let appearance = context.environment.appearance
        // A presentation's corner radius (`presentationCornerRadius(_:)`) is
        // this box's when it is the sheet's outermost, and consumed below with
        // the sheet's size.
        let effectiveBorderStyle = (style.borderStyle ?? appearance.borderStyle)
            .withCornerRadius(context.environment.sheetCornerRadius)
        let palette = context.environment.palette
        // Every frame of the border's colour, not just the one on screen: a
        // border handed an animating colour leaves runs for its own cells
        // (`borderRuns`), which is the whole point of the type.
        let borderAnimation =
            Self.animating(style.borderColor, context: context)?.resolved(with: palette)
            ?? AnimatedColor(palette.border)
        let borderColor = borderAnimation.current
        let hasBorder = style.hasBorder

        // Inner context for content between the side borders (width − 2 when
        // bordered, full width when borderless).
        // Padding width reduction is handled by PaddingModifier.adjustContext.
        var innerContext = context.forBorderedContent(hasBorder: hasBorder)

        // Consume focus indicator so nested containers don't also show it —
        // where there is one (see `sizeThatFits`). Drawn only by a box that
        // encloses the whole of what was handed it: one among siblings is not
        // the section's border (``EnvironmentValues/focusIndicatorOriginDepth``).
        var indicator = context.environment.focusIndicator
        if indicator != nil {
            innerContext.environment.focusIndicator = nil
            if !context.identity.isDirectDescent(fromDepth: context.environment.focusIndicatorOriginDepth) {
                indicator = nil
            }
        }
        // Likewise the sheet detent's height: this box takes it, its children
        // do not (see ``EnvironmentValues/sheetDetentHeight``).
        let sheetHeight = context.environment.sheetDetentHeight.map {
            min($0, max(0, context.availableHeight))
        }
        // And a presentation sizing's width, the same way.
        let sheetInnerWidth = sheetInnerWidth(context, hasBorder: hasBorder)
        innerContext.consumeSheetSize()

        // Distinct identities for the body and footer (see `sizeThatFits` — must
        // match it exactly so the two passes agree on identity, hence on
        // `@State` slots and focus IDs).
        let bodyInner = publishingStackAxis(
            innerContext.withChildIdentity(type: Content.self, index: 0), stacking: content)
        let footerInner = publishingStackAxis(
            innerContext.withChildIdentity(type: Footer.self, index: 1), stacking: footer)

        // Vertical chrome: top + bottom border (only when bordered), plus the
        // optional footer separator. The body and footer must share whatever is
        // left so the assembled container never grows taller than `availableHeight`.
        // The footer is measured first (without side-effects) so the body knows
        // how much vertical space is left. Real focus registration happens in
        // the constrained re-render below, after the body — preserving Tab order.
        // `verticalBudget` is shared with `bodyHeight(in:)`, which a `List` sizes
        // its rows by before it hands them over, so the two cannot disagree.
        let (chromeHeight, innerAvailableHeight, measuredFooter, bodyAvailableHeight) = verticalBudget(
            availableHeight: context.availableHeight, innerWidth: innerContext.availableWidth,
            footerContext: footerInner)
        let footerHeight = measuredFooter?.height ?? 0

        // Render the body into the space the chrome and footer leave — inside
        // the wall and below the top border, or below a borderless title's own
        // row (`renderBorderless`), which is where a ramp spanning the box and
        // the carried geometry origin place it (`placingChild`).
        // (The identity when neither is in force.)
        var bodyContext = bodyInner.placingChild(
            gradient: bodyInner.gradientFrame, x: hasBorder ? 1 : 0, y: hasBorder || title != nil ? 1 : 0)
        bodyContext.availableHeight = bodyAvailableHeight
        // A pulled view in the body is handed this box's request below its
        // top line, and the box is drawn round the band it answers
        // (`ContainerViewCore+Pulled.swift`).
        let relay = pulledRelay(body: bodyContext, footerHeight: footerHeight, context: context)
        var bodyBuffer =
            style.scrollsOverflowingBody
            ? scrollableBody(
                availableHeight: bodyAvailableHeight, innerWidth: innerContext.availableWidth,
                context: bodyContext)
            : TUIView.renderToBuffer(content.padding(padding), context: relay?.contentContext(bodyContext) ?? bodyContext)
                .clamped(toWidth: innerContext.availableWidth, height: bodyAvailableHeight)

        // A sheet's detent names a height for the box, so a body that does not
        // fill it gets the rest as empty interior — rows the border encloses,
        // rather than blank rows below the box. Content that CAN fill already
        // did: it was offered `bodyAvailableHeight`, which the host set from
        // the detent.
        if let sheetHeight, relay == nil {
            let bodyTarget = max(0, sheetHeight - chromeHeight - footerHeight)
            if bodyBuffer.height < bodyTarget, !bodyBuffer.isEmpty {
                bodyBuffer.lines.append(
                    contentsOf: repeatElement(
                        String.spaces(bodyBuffer.width),
                        count: bodyTarget - bodyBuffer.height))
            }
        }

        // Bordering empty content with no footer produces nothing
        // (e.g. `EmptyView().border()`).
        if bodyBuffer.isEmpty && footer == nil {
            return bodyBuffer
        }

        // Inner width: the widest of title / body / footer, capped at the
        // space available between the side borders.
        let titleWidth = title.map { $0.strippedLength + 4 } ?? 0  // " Title " + borders
        let footerNaturalWidth = measuredFooter?.width ?? 0
        // A band is as wide as the rows it holds; the box is as wide as the
        // body measured, so it keeps its width as the page scrolls.
        let bandFloor = relay == nil ? 0 : pulledBodyWidth(bodyContext, innerWidth: innerContext.availableWidth)
        let contentBasedWidth = max(titleWidth, bodyBuffer.width, footerNaturalWidth, sheetInnerWidth, bandFloor)
        let innerWidth = context.resolveContainerWidth(
            contentWidth: contentBasedWidth,
            innerAvailableWidth: innerContext.availableWidth
        )

        // Re-render the footer constrained to the final inner width — this is
        // the real render and registers focus, after the body.
        let footerBuffer: FrameBuffer?
        if let footerView = footer {
            var footerContext = footerInner
            // The inner width whole, as the re-measure above has it.
            footerContext.availableWidth = innerWidth
            footerContext.availableHeight = innerAvailableHeight
            let rendered = TUIView.renderToBuffer(footerView.padding(footerPadding), context: footerContext)
                .clamped(toWidth: innerWidth, height: innerAvailableHeight)
            // Place the (narrower-than-the-box) footer per the configured
            // alignment. A no-op for `.leading`; `.center`/`.trailing` shift the
            // content and its hit regions so a centred button stays clickable.
            footerBuffer = aligned(rendered, toWidth: innerWidth, alignment: style.footerAlignment)
        } else {
            footerBuffer = nil
        }

        // A box resized under an animation is drawn at a size gliding to its
        // new one (`ContainerViewCore+Glide.swift`).
        let glide =
            hasBorder && relay == nil
            ? glidingDrawing(body: bodyBuffer, footer: footerBuffer, innerWidth: innerWidth, context: context) : nil
        var assembled =
            hasBorder
            ? renderStandardStyle(
                bodyBuffer: glide?.body ?? bodyBuffer,
                footerBuffer: footerBuffer,
                innerWidth: glide?.innerWidth ?? innerWidth,
                borderStyle: effectiveBorderStyle,
                borderColor: borderAnimation,
                context: context,
                focusIndicator: indicator
            )
            : renderBorderless(
                bodyBuffer: bodyBuffer,
                footerBuffer: footerBuffer,
                innerWidth: innerWidth,
                borderColor: borderColor,
                context: context
            )
        fileCutTitle(in: &assembled, innerWidth: glide?.innerWidth ?? innerWidth, hasBorder: hasBorder, context: context)
        var container = finished(assembled, gliding: glide, hasBorder: hasBorder, context: context)
        if let relay { container = relay.banded(container, content: bodyBuffer) }
        return container
    }

    // Until 2026-10-24 each box registered a hover observer and filed the
    // scope by journal, which a memoized row replayed every frame: Stress
    // `modifiers` +28.7% warm.
    /// Files the box's interior, inside its border, as a selection scope
    /// (``TextSelectionScope/container``): a drag that starts inside selects
    /// only what is inside, not the border, the title in it, or the page
    /// around. Behind every region of the box's own, so a scope inside the
    /// box is met first, as the innermost one wins.
    ///
    /// One region a bordered box, under the reserved
    /// ``HitTestRegion/HandlerID/selectionInterior`` id: no handler, no
    /// dictionary entry and no journal entry, so a box served from the memo
    /// replays nothing for it. Nothing where the app said
    /// ``TextSelectionScope/pane`` or while measuring.
    func fileInterior(of buffer: inout FrameBuffer, context: RenderContext) {
        guard !context.isMeasuring, buffer.width > 2, buffer.height > 2,
            context.environment.textSelectionScope == .container,
            context.environment.mouseEventDispatcher != nil
        else { return }
        let interior = HitTestRegion(
            offsetX: 1, offsetY: 1, width: buffer.width - 2, height: buffer.height - 2,
            handlerID: .selectionInterior)
        // A box whose content carries no region — most of them — gets a
        // one-element array outright; `insert(_:at:)` into an empty one goes
        // the long way round, through `replaceSubrange`.
        if buffer.hitTestRegions.isEmpty {
            buffer.hitTestRegions = [interior]
        } else {
            buffer.hitTestRegions.insert(interior, at: 0)
        }
    }

    /// The body wrapped in a `ScrollView` so an over-tall one scrolls instead of
    /// being clipped, leaving the title (in the top border) and the footer
    /// pinned — they are assembled separately, so they are outside the scrolling
    /// region by construction.
    ///
    /// The wrapper is applied UNCONDITIONALLY, not only when the body
    /// overflows, so the body's identity path does not change as the terminal is
    /// resized across the overflow threshold. Wrapping conditionally would
    /// re-key every `@State` inside the dialog on the frame it starts scrolling
    /// — the colour picker would silently lose its selected tab on a resize.
    ///
    /// The explicit `.frame(height:)` is what makes the always-on wrapper safe.
    /// A `ScrollView` takes any DEFINITE proposed height wholesale, so simply
    /// nesting one would inflate every short dialog to the full content area
    /// (measured: `Dialog { 3 rows }` is 9 rows, but wrapping its body naively
    /// makes it 40 in a 40-row area). Pinning the frame to the body's own
    /// natural height while it fits keeps a short dialog exactly the size it is
    /// today — and with nothing to scroll, the ScrollView draws no chrome and
    /// takes no focus stop, so it is invisible until it is needed.
    /// The size a scrolling body will lay out at, and the width chosen for it.
    ///
    /// Shared by `sizeThatFits` and `scrollableBody` so the two passes cannot
    /// disagree — the whole class of bug this container has already produced
    /// twice.
    ///
    /// Measures the tree that will actually be RENDERED, wrapper and all.
    /// `@State` binds by identity and the ScrollView adds identity components,
    /// so measuring the BARE body resolved every `@State` inside it to a
    /// different box than the render — and reported the body at its INITIAL
    /// state forever. A dialog whose body had since grown (a colour picker
    /// switched to its 256-swatch tab, a disclosure opened) was built to the
    /// size it started at and scrolled with most of the screen still free.
    ///
    /// Neither axis is ever proposed, so the report comes from the content
    /// itself: a ScrollView passes an unproposed axis straight through to its
    /// child (its ideal size is its content's), which keeps a dialog hugging
    /// its content rather than filling the terminal, and yields the height AT
    /// the width being tried — the only width whose answer means anything for
    /// wrapped text.
    ///
    /// ## Choosing the width
    ///
    /// A dialog prefers ``EnvironmentValues/dialogPreferredWidth`` (100 cells
    /// by default) because long prose is unpleasant to read as very long lines.
    /// It spends more only when that genuinely buys vertical room: a paragraph
    /// re-wraps shorter as it widens, a fixed-width form does not. So the wider
    /// layout is taken only if it is actually shorter, and then at the
    /// NARROWEST width that reaches that height — a dialog that gains nothing
    /// from the space stays slim.
    private func scrollableBodySize(
        availableHeight: Int, innerWidth: Int, context: RenderContext
    ) -> (width: Int, height: Int) {
        // Measured against a generous budget: a nil height proposal is not
        // "unbounded" here, because every stack clamps its report to
        // `availableHeight` — measuring in `context` would return the capped
        // height and never reveal the overflow.
        //
        // Generous, and a ceiling all the same, so be exact about what it
        // bounds. NOT the dialog's height: that is clamped to the screen a
        // moment later, so a body of 9,000 lines and one of 4,096 size the
        // dialog identically. NOT the scrolling: the dialog renders a real
        // `ScrollView`, which measures its own content through
        // ``NaturalExtent/measure``'s ladder and has no ceiling. What it bounds
        // is the WIDTH CHOICE below — two candidate widths whose bodies both
        // overflow the budget report the same height, tie, and the narrower
        // wins. For a body past the budget that is a cosmetic difference in a
        // case nobody has, and the alternatives are worse: the ladder returns
        // this same first rung here, because a `ScrollView` reports
        // `isHeightFlexible` and that is where the ladder stops.
        var probe = context
        probe.availableHeight = NaturalExtent.startingBudget(forVisible: availableHeight)
        let probeView = ScrollView(.vertical) { content.padding(padding) }.asChrome()
        func measure(at width: Int) -> ViewSize {
            var sized = probe
            sized.availableWidth = max(1, width)
            return measureChild(
                probeView, proposal: ProposedViewSize(width: nil, height: nil), context: sized)
        }

        let preferred = min(innerWidth, max(1, context.environment.dialogPreferredWidth))
        var chosenWidth = preferred
        var chosen = measure(at: preferred)

        // A body that reports back WIDER than the width it was offered has a
        // definite natural width and cannot re-flow into anything narrower —
        // the 256-swatch grid with its numbers showing is 120 cells, full stop.
        // The preferred width is a ceiling on how wide a dialog should get for
        // COMFORT; applied to such a body it is not a ceiling but a guillotine,
        // and the grid lost every column past the 100th (visibly: the top row
        // stopped after the swatch for 14). Give it what it asked for, up to
        // the space that actually exists.
        if chosen.width > chosenWidth, innerWidth > chosenWidth {
            chosenWidth = min(innerWidth, chosen.width)
            chosen = measure(at: chosenWidth)
        }

        if chosen.height > availableHeight, innerWidth > chosenWidth, availableHeight > 0 {
            // It doesn't fit at the comfortable width. Widening is only worth it
            // if the content actually re-flows shorter.
            let widest = measure(at: innerWidth)
            if widest.height < chosen.height {
                // Aim to fit outright; failing that, for the least height going.
                let target = max(availableHeight, widest.height)
                var low = chosenWidth + 1
                var high = innerWidth
                chosenWidth = innerWidth
                chosen = widest
                // Binary search assumes height never grows as width grows, which
                // holds for wrapped text and reflowing grids. The result is
                // checked below rather than trusted, so content that violates it
                // degrades to the full width instead of laying out wrong.
                while low <= high {
                    let mid = low + (high - low) / 2
                    let size = measure(at: mid)
                    if size.height <= target {
                        chosenWidth = mid
                        chosen = size
                        high = mid - 1
                    } else {
                        low = mid + 1
                    }
                }
                if chosen.height > target {
                    chosenWidth = innerWidth
                    chosen = widest
                }
            }
        }
        return (min(max(chosen.width, 0), chosenWidth), max(chosen.height, 0))
    }

    private func scrollableBody(
        availableHeight: Int, innerWidth: Int, context: RenderContext
    ) -> FrameBuffer {
        let natural = scrollableBodySize(
            availableHeight: availableHeight, innerWidth: innerWidth, context: context)
        let naturalWidth = min(max(natural.width, 0), innerWidth)
        let height = min(max(natural.height, 0), availableHeight)
        // The ScrollView is ALWAYS in the tree, whether or not the body
        // overflows — only its frame changes. An earlier version wrapped only on
        // overflow, which is a structural difference: crossing the threshold
        // swapped `content` for `ScrollView { content }`, changing the identity
        // path of everything inside, so every `@State` in the body was recreated
        // and snapped back to its initial value.
        //
        // That was not theoretical. The colour picker's tab selection is a
        // `@State` in `_ColorPickerBody`; selecting a TALL tab (the 256 grid,
        // Named, Crayons, …) pushed the body past the threshold, which rebuilt
        // the state and reset the selection to `.rgb` — so the tab appeared not
        // to switch, and only a second click (with the wrapper now settled) took
        // effect. The short channel editors never crossed the threshold and so
        // always worked, which is what made the bug look like it was about
        // *which* tab was clicked.
        //
        // BOTH axes are pinned to what the probe measured. A ScrollView takes
        // any size it is GIVEN, so leaving either axis free would make the
        // dialog fill the terminal. Pinning the height to the natural height
        // while the body fits is also what keeps the always-present ScrollView
        // inert: nothing to scroll, so no indicators, no clipping and no focus
        // stop, and the container's own `clamped(toWidth:)` still does the
        // horizontal ellipsis.
        let overflows = natural.height > availableHeight && availableHeight > 0
        let scrolled = ScrollView(.vertical) { content.padding(padding) }.asChrome()
            .frame(
                width: naturalWidth,
                height: overflows ? height : max(natural.height, 0))
        return TUIView.renderToBuffer(scrolled, context: context)
            .clamped(toWidth: innerWidth, height: availableHeight)
    }

    // MARK: - Standard Style Rendering

    /// Renders with title in top border (line, rounded, doubleLine, heavy).
    private func renderStandardStyle(
        bodyBuffer: FrameBuffer,
        footerBuffer: FrameBuffer?,
        innerWidth: Int,
        borderStyle: BorderStyle,
        borderColor: AnimatedColor,
        context: RenderContext,
        focusIndicator: AnimatedColor? = nil
    ) -> FrameBuffer {
        let palette = context.environment.palette
        let borderNow = borderColor.current
        var lines: [String] = []

        // Top border (with title if present)
        if let titleText = title {
            lines.append(
                BorderRenderer.standardTopBorder(
                    style: borderStyle,
                    innerWidth: innerWidth,
                    color: borderNow,
                    title: titleText,
                    titleColor: titleColor?.resolve(with: palette) ?? palette.accent,
                    focusIndicatorColor: focusIndicator?.current
                )
            )
        } else {
            lines.append(
                BorderRenderer.standardTopBorder(
                    style: borderStyle,
                    innerWidth: innerWidth,
                    color: borderNow,
                    focusIndicatorColor: focusIndicator?.current
                )
            )
        }

        // Body lines (no background color applied). One batch call so the
        // coloured vertical border is built once for the whole body, not
        // per line. When the body buffer is uniform-width, hand its known width
        // through so each line skips its own `strippedLength` re-measure — the
        // dominant cost down a deeply-nested bordered spine, where each level
        // otherwise re-measures the whole growing body.
        lines.append(
            contentsOf: BorderRenderer.standardContentLines(
                contents: bodyBuffer.lines,
                innerWidth: innerWidth,
                style: borderStyle,
                color: borderNow,
                contentWidth: bodyBuffer.linesAreUniformWidth ? bodyBuffer.width : nil
            )
        )

        // Footer section (if present)
        if let footerBuf = footerBuffer, !footerBuf.isEmpty {
            if style.showFooterSeparator {
                lines.append(
                    BorderRenderer.standardDivider(
                        style: borderStyle,
                        innerWidth: innerWidth,
                        color: borderNow
                    )
                )
            }

            // Footer lines (no background - footer has its own styling)
            lines.append(
                contentsOf: BorderRenderer.standardContentLines(
                    contents: footerBuf.lines,
                    innerWidth: innerWidth,
                    style: borderStyle,
                    color: borderNow
                )
            )
        }

        // Bottom border
        lines.append(
            BorderRenderer.standardBottomBorder(
                style: borderStyle,
                innerWidth: innerWidth,
                color: borderNow
            )
        )

        // The width is known without re-measuring every line: the top/bottom
        // borders, the divider, and `standardContentLines` all sit between two
        // border cells with content padded to `innerWidth`, so each line is
        // exactly `innerWidth + 2` cells — EXCEPT a titled top border, which can
        // overflow `innerWidth + 2` when the box is squeezed narrower than its
        // title. So only a present title needs the top line (`lines.first`)
        // measured; the common border (no title) needs no measurement at all.
        // This matters because `FrameBuffer(lines:)` → `computeWidth` re-measures
        // every line's Unicode/ANSI width, and on the deeply-nested `deep` stress
        // scenario that recompute was ~51% inclusive — each enclosing border
        // re-measured the whole growing buffer.
        let knownWidth = title == nil
            ? innerWidth + 2
            : max(innerWidth + 2, lines.first?.strippedLength ?? 0)
        // Every line a border emits — top/bottom border, divider, and each
        // `standardContentLines` line — is forced to exactly `innerWidth + 2`
        // visible cells, so the assembled buffer is uniform-width UNLESS a titled
        // top border overflowed (then `knownWidth` exceeds `innerWidth + 2`).
        // Flagging it lets an enclosing padding/border skip re-measuring this
        // whole buffer — bordering is thus a uniformity *producer*, which is what
        // collapses the O(depth²) re-measure down a nested spine to O(depth).
        var result = FrameBuffer(
            lines: lines, width: knownWidth, uniformWidth: knownWidth == innerWidth + 2)
        // Carry overlay layers and hit-test regions from the body and
        // footer. The body content sits one row below the top border
        // and one column inside the left border; the footer follows
        // the body and its optional separator.
        var carriedOverlays = carriedBodyOverlays(
            bodyBuffer, footer: footerBuffer, separatorRows: style.showFooterSeparator ? 1 : 0, shiftedByX: 1, y: 1)
        // The shift moves the body's regions past the border; it does not grow
        // them, so the rule itself is outside every rect a reveal can see and a
        // focused control lands with its frame one row off-screen. Record the
        // rule against the regions it is flush with — only those, so a row in
        // the middle of a list is unaffected — and let `revealTarget` add it
        // back on the whole-control path.
        let hasFooter = !(footerBuffer?.isEmpty ?? true)
        let footerRow = 1 + bodyBuffer.lines.count + (style.showFooterSeparator ? 1 : 0)
        if let footerBuf = footerBuffer, !footerBuf.isEmpty {
            carriedOverlays += footerBuf.shiftedOverlays(byX: 1, y: footerRow)
        }
        let carriedRegions = Self.borderedRegions(
            body: bodyBuffer, footer: hasFooter ? footerBuffer : nil, footerRow: footerRow)
        result.overlays = carriedOverlays
        // The rules are drawn over what the body and the footer draw past
        // their regions, as SwiftUI's border is (decisions-GUIDE3 B-GUIDE3-5).
        let dividerRow = hasFooter && style.showFooterSeparator ? 1 + bodyBuffer.lines.count : nil
        result.coverOverflowUnderBorder(innerWidth: innerWidth, dividerRow: dividerRow)
        result.hitTestRegions = carriedRegions
        result.animatedCells = animatedCells(
            bodyBuffer: bodyBuffer, footerBuffer: footerBuffer, innerWidth: innerWidth,
            borderStyle: borderStyle, borderColor: borderColor,
            focusIndicator: focusIndicator, lineCount: lines.count, palette: palette)
        result.opacityRegions = opacityRegions(
            bodyBuffer: bodyBuffer, footerBuffer: footerBuffer, outerWidth: knownWidth,
            borderStyle: borderStyle, borderColor: borderColor,
            focusIndicator: focusIndicator, lineCount: lines.count, palette: palette)
        return result
    }

    /// The body's and the footer's regions as a bordered box carries them:
    /// moved one column in, the body's one row down and the footer's to
    /// `footerRow`, and each marked against the rule it is flush with — only
    /// those, so a row in the middle of a list is unaffected
    /// (``HitTestRegion/revealOutsetTop``). With a footer below it, the body's
    /// last row is not against the bottom rule; the footer's is.
    ///
    /// Shifted and marked in one pass, into one array sized up front for the
    /// body's regions, the footer's, and the selection interior
    /// `fileInterior(of:context:)` puts in front of them. It was a shifted copy,
    /// a marked copy of that, and a regrowth for the interior: three arrays a
    /// box where one does.
    static func borderedRegions(body: FrameBuffer, footer: FrameBuffer?, footerRow: Int) -> [HitTestRegion] {
        let footerRegions = footer?.hitTestRegions ?? []
        guard !body.hitTestRegions.isEmpty || !footerRegions.isEmpty else { return [] }
        var carried: [HitTestRegion] = []
        carried.reserveCapacity(body.hitTestRegions.count + footerRegions.count + 1)
        func carry(_ regions: [HitTestRegion], dy: Int, top: Int, bottom: Int?) {
            for region in regions {
                var region = region.shifted(byX: 1, y: dy)
                if region.offsetY == top { region.revealOutsetTop += 1 }
                if let bottom, region.offsetY + region.height == bottom {
                    region.revealOutsetBottom += 1
                }
                carried.append(region)
            }
        }
        carry(body.hitTestRegions, dy: 1, top: 1, bottom: footer == nil ? 1 + body.lines.count : nil)
        if let footer { carry(footerRegions, dy: footerRow, top: -1, bottom: footerRow + footer.lines.count) }
        return carried
    }

    /// Every translucent cell of a bordered container: the ones its content
    /// declared, moved past the border, plus the border's own.
    ///
    /// - Parameter outerWidth: The assembled buffer's width, walls included — the
    ///   figure the frame's claim is a frame OF.
    private func opacityRegions(
        bodyBuffer: FrameBuffer,
        footerBuffer: FrameBuffer?,
        outerWidth: Int,
        borderStyle: BorderStyle,
        borderColor: AnimatedColor,
        focusIndicator: AnimatedColor?,
        lineCount: Int,
        palette: any Palette
    ) -> [OpacityRegion] {
        // Content sits one cell inside the wall — the same shift its overlays and
        // hit regions take.
        var regions = bodyBuffer.shiftedOpacityRegions(byX: 1, y: 1)
        if let footerBuf = footerBuffer, !footerBuf.isEmpty {
            regions += footerBuf.shiftedOpacityRegions(
                byX: 1, y: 1 + bodyBuffer.lines.count + (style.showFooterSeparator ? 1 : 0))
        }
        // The border's OWN cells, when any of the colours it drew with was faded.
        // Every frame goes through `BorderRenderer.band` at its opaque spelling, so
        // the alpha is only ever in this claim, and a replayed frame is blended under
        // it — so it is stated only when it is true of every frame: a still colour, or
        // an animating one whose frames share one alpha (§59). Frames at several alphas
        // state NOTHING here and state it per frame on the runs instead (§69.3), because
        // no one rectangle is true of them all. The two are exclusive, and nothing at
        // resolve time checks it: the resolver MULTIPLIES a run's payload into whatever
        // claim covers its cells (§70.3), so a claim here beside a payload there would
        // fade the border at the product of the two. It cannot tell this producer from
        // an ancestor's translucent background, which covers the run legitimately, so
        // the rule is pinned in BorderAlphaTests' several-alphas test instead. This used
        // to skip every animating border and call it loud; it stopped being loud at
        // §18.3, when `band` began stating the opaque spelling.
        guard !borderColor.isAnimating || borderColor.hasOneAlpha else { return regions }
        // The ● is claimed at its current frame, so it must be one alpha too. Its one
        // producer, `activeSection`, spends both of its ends.
        assert(focusIndicator?.hasOneAlpha != false, "a focus ●'s frames disagree about alpha (§59)")
        // Resolved only when there IS a title: `resolve(with:)` walks the palette
        // up to sixteen hops, and an untitled `.border()` never reads the answer.
        // Not attributable to a measured regression — the border work bisected clean
        // — but a bordered spine reaches here once per level per frame, so a walk
        // whose result is discarded is worth not doing.
        let titleNow: Color? =
            title == nil ? nil : (titleColor?.resolve(with: palette) ?? palette.accent)
        let claims = BorderRenderer.opacityClaims(
            outerWidth: outerWidth, height: lineCount, style: borderStyle,
            color: borderColor.current, title: title, titleColor: titleNow,
            focusIndicatorColor: focusIndicator?.current,
            dividerRow: dividerRow(bodyBuffer: bodyBuffer, footerBuffer: footerBuffer))
        // `regions + claims` allocates a third array whatever is in them, and an
        // opaque box — every box in nearly every app — has nothing to add.
        guard !claims.isEmpty else { return regions }
        return regions + claims
    }

    /// Every animated cell of a bordered container: the ones its content
    /// declared, moved past the border, plus the border's own.
    ///
    /// Dropping a carried run does not merely stop an animation, it FREEZES
    /// one: the run loop keeps the clock alive from the runs on the final
    /// buffer, so a run that never arrives takes the clock down with it.
    @MainActor
    private func animatedCells(
        bodyBuffer: FrameBuffer,
        footerBuffer: FrameBuffer?,
        innerWidth: Int,
        borderStyle: BorderStyle,
        borderColor: AnimatedColor,
        focusIndicator: AnimatedColor?,
        lineCount: Int,
        palette: any Palette
    ) -> [AnimatedCellRun] {
        var runs = bodyBuffer.shiftedAnimatedCells(byX: 1, y: 1)
        if let footerBuf = footerBuffer, !footerBuf.isEmpty {
            let footerRow = 1 + bodyBuffer.lines.count + (style.showFooterSeparator ? 1 : 0)
            runs += footerBuf.shiftedAnimatedCells(byX: 1, y: footerRow)
        }
        let showsIndicator =
            focusIndicator != nil
            && BorderRenderer.showsFocusIndicator(innerWidth: innerWidth, hasTitle: title != nil)
        if borderColor.isAnimating {
            // The border itself moves, so the whole frame it draws is replayed —
            // and the ● lives IN the top border's line. A separate run for it
            // would be a second claim on the same cell, spliced in whatever
            // order the loop happened to hold them: the two are folded into one
            // set of frames instead, in phase because they share the clock.
            runs += borderRuns(
                borderColor, indicator: showsIndicator ? focusIndicator : nil,
                borderStyle: borderStyle, innerWidth: innerWidth, lineCount: lineCount,
                dividerRow: dividerRow(bodyBuffer: bodyBuffer, footerBuffer: footerBuffer),
                palette: palette)
        } else if let indicatorRun = showsIndicator
            ? focusIndicator?.focusIndicatorRun(offsetX: 1, offsetY: 0) : nil
        {
            // The section's ● breathes on its own, at the one cell the top
            // border just drew it in — `BorderRenderer.showsFocusIndicator` is
            // the SAME condition the border drew under, so a box too narrow for
            // the ● leaves no run repainting a corner.
            runs.append(indicatorRun)
        }
        return runs
    }

    /// The row the footer separator sits on, or `nil` when there is none. Its
    /// end caps are `leftT`/`rightT` rather than the plain wall, so it is drawn
    /// (and replayed) as a whole line rather than as two side cells.
    private func dividerRow(bodyBuffer: FrameBuffer, footerBuffer: FrameBuffer?) -> Int? {
        guard style.showFooterSeparator, !(footerBuffer?.isEmpty ?? true) else { return nil }
        return 1 + bodyBuffer.lines.count
    }

    /// Every cell of a border whose colour moves, as runs.
    ///
    /// The horizontal rules — top, bottom and the footer separator — are whole
    /// lines, rebuilt per frame through the same `BorderRenderer` calls that
    /// drew them, so a title and a focus ● come along at the right colours.
    /// Everything between is two single cells per row, and every one of those
    /// rows draws the identical wall, so the frames are built once and shared
    /// (an array is copy-on-write, so sharing them costs nothing).
    ///
    /// - Parameter indicator: The focus ●, when the top border is drawing one.
    ///   It is folded into the top line's frames rather than left as its own
    ///   run, because two runs over one cell have no defined order.
    @MainActor
    private func borderRuns(
        _ borderColor: AnimatedColor,
        indicator: AnimatedColor?,
        borderStyle: BorderStyle,
        innerWidth: Int,
        lineCount: Int,
        dividerRow: Int?,
        palette: any Palette
    ) -> [AnimatedCellRun] {
        guard lineCount >= 2 else { return [] }
        let titleText = title
        let titleColour = titleColor?.resolve(with: palette) ?? palette.accent
        var runs: [AnimatedCellRun] = []

        // What each frame's cells owe, for the border whose frames DISAGREE about alpha
        // — the case `opacityRegions` declines to claim, because no one rectangle is
        // true of them all (§59.2). Stated per frame on the runs instead (§69).
        //
        // `nil` for every other border: one whose frames share an alpha is claimed
        // statically, and claiming it here as well would fold it twice. That XOR is the
        // one rule this pairing asks a reader to hold, and the two branches are four
        // lines apart so it can be checked by eye.
        //
        // Built once per STEP, not once per run: the same call `opacityRegions` makes,
        // at each frame's colours, so the claim cannot drift from the bytes — both come
        // from one colour per step. Each run then slices its own cells out of that.
        let perStepClaims: [[OpacityRegion]]? =
            borderColor.isAnimating && !borderColor.hasOneAlpha
            ? BorderRenderer.perFrameOpacityClaims(
                borderColor, indicator: indicator,
                outerWidth: innerWidth + BorderRenderer.borderWidthOverhead,
                height: lineCount, style: borderStyle, title: titleText,
                titleColor: titleColour, dividerRow: dividerRow)
            : nil

        /// The payload for a run of `width` cells at `(offsetX, row)`. Run-relative, so
        /// a shifted copy carries it unchanged.
        func payload(row: Int, offsetX: Int, width: Int) -> AnimatedRunAlpha? {
            guard let perStepClaims else { return nil }
            return AnimatedRunAlpha(
                slicing: perStepClaims, row: row, offsetX: offsetX, width: width,
                drawnIndex: borderColor.drawnIndex)
        }

        if let top = borderColor.run(offsetX: 0, offsetY: 0, drawAtStep: { step, colour in
            let dot = indicator?.color(atStep: step)
            guard let titleText else {
                return BorderRenderer.standardTopBorder(
                    style: borderStyle, innerWidth: innerWidth, color: colour,
                    focusIndicatorColor: dot)
            }
            return BorderRenderer.standardTopBorder(
                style: borderStyle, innerWidth: innerWidth, color: colour, title: titleText,
                titleColor: titleColour, focusIndicatorColor: dot)
        }) {
            var top = top
            top.alpha = payload(row: 0, offsetX: 0, width: top.width)
            runs.append(top)
        }

        if let bottom = borderColor.run(offsetX: 0, offsetY: lineCount - 1, draw: {
            BorderRenderer.standardBottomBorder(
                style: borderStyle, innerWidth: innerWidth, color: $0)
        }) {
            var bottom = bottom
            bottom.alpha = payload(row: lineCount - 1, offsetX: 0, width: bottom.width)
            runs.append(bottom)
        }

        if let dividerRow, dividerRow > 0, dividerRow < lineCount - 1,
            let divider = borderColor.run(offsetX: 0, offsetY: dividerRow, draw: {
                BorderRenderer.standardDivider(
                    style: borderStyle, innerWidth: innerWidth, color: $0)
            })
        {
            var divider = divider
            divider.alpha = payload(row: dividerRow, offsetX: 0, width: divider.width)
            runs.append(divider)
        }

        // The side walls. `innerWidth + 1` rather than the buffer's width: a
        // titled top border may be WIDER than the box below it, and the wall is
        // where `standardContentLines` put it.
        guard let wall = borderColor.run(offsetX: 0, offsetY: 0, draw: {
            BorderRenderer.wall(style: borderStyle, color: $0)
        }) else { return runs }
        // The right wall in its own glyph where the style draws it apart (a
        // dotted border's); the left wall's run otherwise.
        let right =
            borderStyle.rightVertical == borderStyle.vertical
            ? wall
            : borderColor.run(offsetX: 0, offsetY: 0, draw: {
                BorderRenderer.wall(style: borderStyle, color: $0, right: true)
            }) ?? wall
        // The payload is worked out ONCE per side and carried by every shifted copy —
        // spans are run-relative, so a shift is the identity for them, exactly as it
        // already is for the frames. A box of height H emits 2 × (H − 2) wall runs (44
        // for a 24-row section), and computing a payload inside that loop would be ~950
        // array allocations per box per render for an answer that is the same every
        // time. The rule is one payload per DISTINCT claim geometry — here three shapes,
        // not 2H − 1 rows.
        let interiorRow = (1..<(lineCount - 1)).first { $0 != dividerRow } ?? 1
        var leftWall = wall
        leftWall.alpha = payload(row: interiorRow, offsetX: 0, width: wall.width)
        var rightWall = right
        rightWall.alpha = payload(row: interiorRow, offsetX: innerWidth + 1, width: right.width)
        for row in 1..<(lineCount - 1) where row != dividerRow {
            runs.append(leftWall.shifted(byX: 0, y: row))
            runs.append(rightWall.shifted(byX: innerWidth + 1, y: row))
        }
        return runs
    }
}

// MARK: - Equatable Conformance

extension _ContainerViewCore: @preconcurrency Equatable where Content: Equatable, Footer: Equatable {
    static func == (lhs: _ContainerViewCore<Content, Footer>, rhs: _ContainerViewCore<Content, Footer>) -> Bool {
        lhs.title == rhs.title && lhs.titleColor == rhs.titleColor && lhs.content == rhs.content && lhs.footer == rhs.footer
            && lhs.style == rhs.style && lhs.padding == rhs.padding
    }
}

// MARK: - A border colour that changed

extension _ContainerViewCore {
    /// The border's colour, faded when it changed inside
    /// ``withAnimation(_:_:)``.
    ///
    /// Only a *still* colour is put through the animator. One that already
    /// carries a cycle is a decoration — a focus pulse — and is on the run
    /// loop's replay path, which is both cheaper and not a change to animate
    /// between. Interpolating one cycle into another would be neither.
    @MainActor
    static func animating(_ colour: AnimatedColor?, context: RenderContext) -> AnimatedColor? {
        guard let colour, !colour.isAnimating else { return colour }
        return AnimatedColor(
            ColorAnimation.resolving(colour.current, owner: Self.self, context: context))
    }
}

extension RenderContext {
    /// Takes a sheet's size off the environment a box hands its content: the
    /// box takes it (``EnvironmentValues/sheetDetentHeight``,
    /// ``EnvironmentValues/sheetProposedWidth``), what is inside it does not.
    ///
    /// Cleared only where a sheet offered one. Every box runs this on every
    /// pass, and an unconditional `= nil` is an insert — the generic subscript
    /// stores the nil — so each box paid two, and grew the environment every
    /// view inside it copies, for a size almost no box is ever offered. A read
    /// of a key nobody wrote is a lookup that misses.
    package mutating func consumeSheetSize() {
        consumeSheetSize(along: [.horizontal, .vertical])
        // The corner radius is the box's alone, not a size a scroll view passes
        // on along one axis: only a box takes it.
        if environment.sheetCornerRadius != nil { environment.sheetCornerRadius = nil }
    }

    /// Takes a sheet's size off the environment along `axes` only: a scroll
    /// view offers its content as much as it wants along the axes it scrolls,
    /// and the rest of the sheet's size across them, so a box in a vertical
    /// scroll view still spans the sheet's width.
    package mutating func consumeSheetSize(along axes: Axis.Set) {
        if axes.contains(.vertical), environment.sheetDetentHeight != nil { environment.sheetDetentHeight = nil }
        if axes.contains(.horizontal), environment.sheetProposedWidth != nil { environment.sheetProposedWidth = nil }
    }
}
