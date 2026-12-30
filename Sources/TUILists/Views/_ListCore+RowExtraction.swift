//  🖥️ TUI — A Terminal UI framework for Swift
//  _ListCore+RowExtraction.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation
import TUIView

extension _ListCore {
    // MARK: - Row Extraction

    func extractRows<V: View>(from content: V, context: RenderContext) -> RowSource<SelectionValue> {
        // A `Group` or an `if`/`else` contributes exactly its content's rows, so
        // it is taken off before anything is asked (see ``ListRowsPassThrough``).
        // Left on, every question below was answered by the wrapper: a `ForEach`
        // inside it came out of the child walk, keyed by position rather than by
        // element, with its `.onDelete` / `.onMove` owning none of its rows. No
        // identity moves: the content is extracted under the step the child
        // walk took through the wrapper — none for a `Group`, the branch for an
        // `if`/`else` — so the rows land where the walk put them.
        if let passThrough = content as? any ListRowsPassThrough {
            passThrough.noteLookedThrough(in: context)
            let source = extractRows(
                from: passThrough.listRowsContent, context: passThrough.listRowsContext(context))
            // Rows whose builder said what they draw: kept against that, as a
            // loop's are against its data (``_SignedListRows``).
            if source.signature == nil, let signed = content as? any _ListRowsSigning {
                source.signature = signed.rowsSignature
            }
            return source
        }
        // A view of the app's own whose `body` is rows — `List { Rows() }` —
        // contributes its body's rows, looked through the same way: every
        // question below is asked of the body, evaluated as a render would
        // and extracted one identity step in, where drawing the view would
        // have put its rows (see `ListRowsBody.body(of:context:)`). Anything else
        // is `nil` here, decided from its type, and draws as one row below.
        if let body = ListRowsBody.body(of: content, context: context) {
            return extractRows(from: body.content, context: body.context)
        }
        let source = extractRows(ofUnwrapped: content, context: context)
        source.rowsContent = content
        source.namesRowsByOwnID = singleSelection == nil && multiSelection == nil
        return source
    }

    /// ``extractRows(from:context:)`` once the wrappers are off: `content` is
    /// the view whose rows these are.
    func extractRows<V: View>(
        ofUnwrapped content: V, context: RenderContext
    ) -> RowSource<SelectionValue> {
        // Section first (it conforms to both Section- and List-RowExtractor, and
        // its row set is spans: header, content, footer).
        if let section = content.sectionRows {
            let info = section.extractSectionInfo(context: context)
            let items = sectionItems(of: section, info: info, context: context, firstRowIndex: 0)
            // An outline that is the section's whole content: windowed, as the
            // outline alone is (`windowedSectionSource`).
            if let windowed = items.windowed {
                return windowedSectionSource(info: info, rows: windowed, rowsContent: items.rowsContent, context: context)
            }
            let extracted = extractSectionRows(info: info, items: items, context: context, firstRowIndex: 0)
            return .spans(extracted.rows, editOwners: extracted.editOwners, outlines: extracted.outlines)
        }

        // A `ForEach` whose rows are themselves `Section`s — Apple's own
        // multidimensional-list example — is not a flat row set, so neither the
        // windowed path below nor the eager `ListRowExtractor` one can describe
        // it: both key one row per ELEMENT. Routed instead to the child walk,
        // where each Section splices in its header, items and footer. Decided
        // from the row type (``WindowedListRowExtractor/listRowsAreSections``),
        // so a large flat `ForEach` pays one `is` check and nothing else.
        // `ForEach` is the only conformer and is also a `ChildViewProvider`, so
        // `extractFromChildren` sees the per-element children it needs.
        // So is one whose rows make a number of list rows only each row knows
        // — a loop in a row, an `if` whose arms differ — which the windowed
        // path, counting rows from the data, cannot describe either. The row
        // type's shape is asked here once, and handed to every per-row
        // question below rather than asked again by each.
        let windowed = content as? WindowedListRowExtractor
        let rowsPerElement = windowed?.listRowsPerElement
        if let windowed, windowed.listRowsAreSections || rowsPerElement == nil {
            let extracted = extractFromChildren(of: content, context: context)
            // A loop of sections hands its sections' loops the editing; one
            // whose rows vary owns its rows itself, each element the run of
            // rows its key names.
            let loopOwner =
                windowed.listRowsAreSections
                ? nil : Self.varyingLoopEditOwner(of: content, rowKeys: extracted.rowKeys)
            return .spans(
                extracted.rows, editOwners: extracted.editOwners + (loopOwner.map { [$0] } ?? []),
                outlines: extracted.outlines)
        }

        // Windowed path (ForEach): the row count is known in O(1) and each row's
        // id is resolved lazily, so the handler/window touch only ~viewport ids
        // (plus the focused row) instead of all N. A row's content box is still
        // built only when the overflow check or the visible window walks to it.
        // This is the hot path for a large flat List and what makes per-frame
        // cost O(visible), not O(total). Falls through to the eager path when the
        // ids can't be expressed as SelectionValue.
        if let windowed, let rowsPerElement {
            let count = windowed.listRowCount
            // Row 0's resolvability decides the whole list (see
            // WindowedListRowExtractor): probe it once rather than resolving all
            // N ids up front. An empty list windows trivially.
            if count == 0 || (windowed.listRowID(at: 0, rowsPerElement: rowsPerElement) as SelectionValue?) != nil {
                let source = RowSource(
                    count: count,
                    allContent: true,
                    signature: windowed.listRowsSignature,
                    editOwners: Self.editOwner(of: content, rows: 0..<count, rowsPerElement: rowsPerElement)
                        .map { [$0] } ?? [],
                    typeAt: { index in
                        // A row can decline after row 0 answered: a tag or a
                        // link's value is the row's to choose, and a link's
                        // can be nil. It stays a row the cursor lands on, and
                        // selects nothing, as SwiftUI's does.
                        let id: SelectionValue? = windowed.listRowID(at: index, rowsPerElement: rowsPerElement)
                        return id.map { .content(id: $0) } ?? .unselectable
                    },
                    make: { index in
                        windowed.makeListRowContent(at: index, rowsPerElement: rowsPerElement, context: context)
                    })
                source.ownIDAt = { windowed.listRowOwnID(at: $0, rowsPerElement: rowsPerElement) }
                source.ownKeyAt = { windowed.listRowOwnKey(at: $0, rowsPerElement: rowsPerElement) }
                source.ownIDType = windowed.listRowIDType
                source.firstRowWithOwnID = { windowed.listRow(withOwnID: $0, rowsPerElement: rowsPerElement) }
                source.firstRowHoldingTag = {
                    windowed.listRow(holdingTag: $0, rowsPerElement: rowsPerElement, context: context)
                }
                return source
            }
            #if DEBUG
                warnSelectionNamesNoRow(identifiedBy: windowed.listRowIDType)
            #endif
        }

        // An outline (`List(_:children:)`): windowed as a `ForEach` is, over the
        // nodes its open branches show, which it counts and keeps itself. Each
        // row's box is made only when the overflow check or the window walks
        // to it, so a tree of thousands of open rows costs a screenful of rows
        // a frame (finding G1). Rows the selection cannot name are drawn and
        // select nothing, as a `ForEach`'s are, and a debug build says so.
        if let outline = content as? any WindowedOutlineListRows,
            let rows: WindowedListRows<SelectionValue> = outline.windowedListRows(context: context) {
            #if DEBUG
                warnIfSelectionNamesNoRow(of: outline)
            #endif
            let source = RowSource(
                count: rows.count, allContent: true,
                signature: rows.signature,
                typeAt: { index in rows.rowID(index).map { .content(id: $0) } ?? .unselectable },
                make: rows.make)
            source.ownIDAt = rows.ownIDAt
            source.ownKeyAt = rows.ownKeyAt
            source.ownIDType = rows.ownIDType
            source.firstRowWithOwnID = rows.firstRowWithOwnID
            return source
        }

        // Eager ListRowExtractor (e.g. a ForEach whose ids couldn't all resolve).
        if let extractor = content as? ListRowExtractor {
            let rows: [ListRow<SelectionValue>] = extractor.extractListRows(context: context)
            return .eager(
                rows.map {
                    SelectableListRow(
                        type: $0.id.map { .content(id: $0) } ?? .unselectable, content: $0.content)
                },
                // One row per element here too (or the same number of each
                // element's views): `extractListRows` keeps a row whose id will
                // not cast, as an unselectable one.
                editOwners: Self.editOwner(of: content, rows: 0..<rows.count, rowsPerElement: rowsPerElement ?? 1)
                    .map { [$0] } ?? [])
        }

        // ChildViewProvider (TupleView with multiple children). The *view*
        // provider, not the buffer-only ChildInfoProvider: each row's original
        // view is needed to peel off its `.badge(_:)`, and a `ForEach` spliced
        // between static rows only flattens on this path. So is a view of the
        // app's own whose body is several views, which the walk takes apart
        // into them (`compositeMembers(context:)`), each a row as SwiftUI's
        // are (decisions D1S, B-D1S-6).
        if content is ChildViewProvider || V.isTakenApartAsComposite {
            let extracted = extractFromChildren(of: content, context: context)
            return .spans(extracted.rows, editOwners: extracted.editOwners, outlines: extracted.outlines)
        }

        // Fallback: a single content row, carrying its badge
        // (`List { Text("Notifications").badge(5) }`), drawn when the list
        // reads it (`LazyListRowContent.lone(of:context:)`). An `EmptyView` is not a row.
        // This used to fall out of the id cast failing, which meant it
        // depended on the SELECTION type: a list of `EmptyView` was empty with
        // a `String?` selection and a blank row with an `Int?` one.
        let listRow = context.environment.listRowEditRestrictions?.rowIndexBase ?? 0
        guard let lone = LazyListRowContent.lone(of: content, listRow: listRow, context: context) else {
            return .eager([SelectableListRow<SelectionValue>]())
        }
        // A static row's own `.tag(_:)` names it; failing that its index, which
        // cannot be expressed when the selection is a String, a UUID or a Set
        // of either. It is still a row either way: it draws, it just cannot be
        // selected — SwiftUI's own treatment of a row carrying no `tag(_:)`.
        // This used to return NO rows, so such a list rendered as the empty
        // placeholder.
        return .eager([
            SelectableListRow(
                type: content.staticListRowID(ordinal: 0, as: SelectionValue.self)
                    .map { .content(id: $0) } ?? .unselectable,
                content: lone)
        ])
    }

    /// Extracts one row per flattened child (TupleView content), each carrying
    /// the badge of its `.badge(_:)` wrapper, if any — except a `Section`
    /// child, which splices in the rows of its own header, items and footer.
    ///
    /// Takes the content rather than the provider cast out of it, so the
    /// children come from `resolveChildViews`, which gives an `if`/`else` among
    /// them its branch step. Asking the provider directly skipped it, and
    /// `List { if a { Row("1") } else { Row("2") } }` drew both branches' rows
    /// at the list's own identity, one `@State` between them. (That lone
    /// `if`/`else` no longer comes here: `extractRows` takes it off first,
    /// under the same step — see ``ListRowsPassThrough``.)
    private func extractFromChildren<V: View>(
        of content: V,
        context: RenderContext
    ) -> ExtractedRows {
        var result = ListRowSpans<SelectionValue>()
        var editOwners: [ListRowEditOwner] = []
        var outlines: [any OutlineRowActivating] = []
        var outlineRows: [ListedOutlineRow<SelectionValue>] = []
        var rowKeys: [String?]? = []
        // A ramp spanning the list places these rows here, where the walk has
        // every child in hand: unlike the windowed path it can measure them all
        // and place every row exactly — no pitch, no estimate — before any is
        // drawn. Measured only when a ramp is in force.
        // A `Section` among them whole, as one child: it is spliced below as
        // rows of this list — header, items and footer — where the walk would
        // otherwise hand over its parts as anonymous rows
        // (`RenderContext.keepsSectionsWhole`). Only the walk: the rows draw in
        // the list's own context, so a stack inside one takes its sections apart.
        let resolved = resolveChildViews(from: content, context: context.keepingSectionsWhole())
        // Asked by each child's place among ALL the children, spacers
        // included: the place is what matches a looped row to its `ForEach`.
        let rowIDs = FlattenedRowIDs<SelectionValue>(content: content, children: resolved, sectionsWhole: true)
        let childIndices = resolved.indices.filter { !resolved[$0].isSpacer }
        let children = childIndices.map { resolved[$0] }
        var gradientFrame: GradientFrame?
        var gradientTops: [Int] = []
        if context.gradientFrame != nil {
            var top = 0
            for child in children {
                gradientTops.append(top)
                top += child.measure(
                    proposal: ProposedViewSize(width: context.availableWidth, height: nil),
                    context: context
                ).height
            }
            gradientFrame = context.gradientContentFrame(
                width: context.availableWidth, height: max(1, top))
        }

        // The ramp index is the CHILD's, not `result.count`: a `Section` child
        // contributes several rows, so the two stopped being the same number
        // the moment sections could be spliced.
        for (childIndex, child) in children.enumerated() {
            let childContext = context.placingChild(
                gradient: gradientFrame, x: 0,
                y: childIndex < gradientTops.count ? gradientTops[childIndex] : 0)

            // A `Section` beside other children is not one row: its header, its
            // items and its footer are rows of THIS list, each item keyed by
            // its own id — exactly the array `extractSectionRows` already
            // produces for a list whose entire content is one Section. Two
            // Sections make a `TupleView`, whose walk above keeps each section
            // whole, so without this splice each whole Section collapsed into
            // a single ordinal-keyed row: the
            // header was selectable, Down jumped a section at a time, and a
            // selection binding got an ordinal rather than an item's id.
            // Asked under the CHILD's context — the identity step is the whole
            // reason this method resolves children instead of asking the
            // provider — so two Sections keep their `@State` and focus apart.
            if let section = sectionRow(of: child) {
                let extracted = extractSectionRows(
                    from: section, context: child.renderContext(under: childContext),
                    firstRowIndex: result.count)
                result.append(contentsOf: extracted.rows)
                editOwners.append(contentsOf: extracted.editOwners)
                outlines += extracted.outlines
                if extracted.rows.count > 0 { rowKeys = nil }  // swiftlint:disable:this empty_count
                continue
            }

            // Drawn when the list reads it, as a looped row of a lone `ForEach`
            // is: a row out of the window is not drawn at all, so it does not
            // appear, present or take a place in the focus ring, and the row
            // under the cursor is drawn after the list knows it is there, so
            // its raised background reaches it (decisions B73, B-LISTS-2).
            // Placed exactly by `childContext` where a ramp spans the list:
            // these rows were all measured above. Its badge, through the
            // row-level reader, which sees past `ForEach`'s value memo — the
            // opacity `sectionRow(of:)` above goes through `_ValueMemoWrapping`
            // for — and its refusals and separator guides, stamped as THIS
            // row's, all as it draws.
            let rowContent = LazyListRowContent.deferred(
                of: child, listRow: result.count, context: childContext, placedByRamp: false)
            // A looped row — a `ForEach`'s, spliced in among other rows — by
            // its own loop's rule, the row's tag or its element's id (see
            // `FlattenedRowIDs`). Any other row as in `extractRows`: its own
            // `.tag(_:)` first, then its index — and an index-identified row
            // is unselectable rather than absent when the selection type
            // cannot hold an index, or when a looped row here already answers
            // to it. The count advances over every row, tagged, looped or
            // neither, so the ordinals stay 0, 1, 2 … for the Int case they
            // exist for. ASKED when the list wants the row's type, not here:
            // a looped row's answer can cost a build of the row, and the hug
            // measure walks every row for its width alone.
            let askedID = rowIDs.askedID(ofChildAt: childIndices[childIndex], ordinal: result.count)
            // An outline's row, taken apart among the others: the list opens
            // and closes it as it does an outline that is its whole content
            // (``ListedOutlines``, OUTLINE-MIXED).
            if let outlineRow = child.listedOutlineRow {
                outlineRows.append(ListedOutlineRow(place: result.count, row: outlineRow, id: askedID))
            }
            result.append(EagerListRow(asked: askedID, content: rowContent))
            rowKeys?.append(child.identityChildKey)
        }
        if let listed = ListedOutlines.make(outlineRows) { outlines.append(listed) }

        return ExtractedRows(rows: result, editOwners: editOwners, rowKeys: rowKeys, outlines: outlines)
    }

    /// A list's eagerly-extracted rows together with the editable `ForEach`es
    /// behind them.
    ///
    /// The two are produced by one walk and are meaningless apart: a span is
    /// only a span of THESE rows, so returning the rows alone and deriving the
    /// spans afterwards would mean walking the content twice and agreeing about
    /// it twice.
    private struct ExtractedRows {
        var rows: ListRowSpans<SelectionValue>
        var editOwners: [ListRowEditOwner] = []
        /// Each row's identity key — `nil` for a row with none — which is how
        /// a loop whose rows vary attributes its rows to its elements
        /// (``ListRowElements/listed(rowKeys:of:)``); no keys at all where a
        /// `Section` among the children spliced in rows, which carry none.
        var rowKeys: [String?]? = []
        /// The outlines among the sections these rows came from, which open
        /// their own rows (``RowSource/sectionOutlines``).
        var outlines: [any OutlineRowActivating] = []
    }

    // Decisions B15: a row of several views per element.
    /// The owner record for a `ForEach` that IS a list's whole content, or
    /// `nil` when it carries neither action.
    ///
    /// `nil` rather than an owner with two `nil` actions so the common list —
    /// which is not editable at all — carries an empty array and every lookup
    /// against it answers immediately.
    ///
    /// - Parameter rowsPerElement: The list rows each element draws — one, or
    ///   a row's several views — as the caller already asked
    ///   the loop.
    static func editOwner<V: View>(
        of content: V, rows: Range<Int>, rowsPerElement: Int
    ) -> ListRowEditOwner? {
        // A loop that only takes drops needs its record where an element
        // draws several rows, to turn the row a drop lands before into an
        // element (``dropOwner(of:)``); with one row each the two are one
        // number, and the common droppable list carries no record.
        guard let actions = content as? any DynamicViewContentActions,
            actions.deleteAction != nil || actions.moveAction != nil
                || (rowsPerElement != 1 && actions.dropInsertionAction != nil)
        else { return nil }
        return ListRowEditOwner(
            actions: actions, rows: rows,
            elements: rowsPerElement == 1 ? .onePerRow : .perElement(rowsPerElement))
    }

    /// The owner record for a `ForEach` that is a list's whole content and
    /// whose rows make a number of list rows only each row knows: each element
    /// owns the run of rows carrying its key. `nil` when it carries neither
    /// action, or when a row cannot be attributed (one a `Section` in a row
    /// spliced in), which refuses the gestures rather than guess.
    private static func varyingLoopEditOwner<V: View>(of content: V, rowKeys: [String?]?) -> ListRowEditOwner? {
        guard let rowKeys, let actions = content as? any DynamicViewContentActions,
            actions.deleteAction != nil || actions.moveAction != nil || actions.dropInsertionAction != nil,
            let loop = content as? any KeyedLoop,
            let elements = ListRowElements.listed(rowKeys: rowKeys, of: loop)
        else { return nil }
        return ListRowEditOwner(actions: actions, rows: 0..<rowKeys.count, elements: elements)
    }

    /// The `Section` this child is, or `nil` — seeing past `ForEach`'s value
    /// memo, which wraps each row in a `Renderable` (and therefore opaque)
    /// `_MemoizedRow` and so hides from a plain cast what the row IS.
    ///
    /// The memo is asked for its row TYPE before it is asked for the row, so
    /// an ordinary row is never built here and keeps the memo's saving; only a
    /// `Section` is built, and only because its own rows are about to be read
    /// out of it.
    private func sectionRow(of child: ChildView) -> SectionRowExtractor? {
        child.sectionRows
    }

    /// Extracts typed rows from a Section (header + content + footer).
    ///
    /// - Parameter firstRowIndex: Where this section's first row sits in the
    ///   enclosing list's own row numbering — 0 when the Section IS the whole
    ///   content, and the rows already emitted when it is one child among
    ///   several. It is what the returned ``ListRowEditOwner`` span is measured
    ///   from, and what a row inside the section stamps its `.deleteDisabled()`
    ///   / `.moveDisabled()` refusals against: both of those questions are
    ///   asked by list row, while the section's own `ForEach` counts from 0.
    private func extractSectionRows(
        from section: SectionRowExtractor,
        context: RenderContext,
        firstRowIndex: Int
    ) -> ExtractedRows {
        let info = section.extractSectionInfo(context: context)
        let items = sectionItems(of: section, info: info, context: context, firstRowIndex: firstRowIndex)
        return extractSectionRows(info: info, items: items, context: context, firstRowIndex: firstRowIndex)
    }

    /// The rows a section's content contributes, with the actions of the
    /// `ForEach` that produced them — one walk, so the loop the actions belong
    /// to is the loop that produced the rows. The list row this section's
    /// first ITEM draws at (after its header) is set before the rows are
    /// extracted because their content boxes are built during that call and
    /// each captures the base as it is built; cleared after, so the next child
    /// (or the windowed path, which never sets it) counts from zero again. A
    /// loop's or an outline's windowed rows make their boxes later, and keep
    /// the base they were read under.
    private func sectionItems(
        of section: SectionRowExtractor, info: SectionInfo, context: RenderContext, firstRowIndex: Int
    ) -> SectionContentRows<SelectionValue> {
        let restrictions = context.environment.listRowEditRestrictions
        restrictions?.rowIndexBase = firstRowIndex + (info.headerBuffer == nil ? 0 : 1)
        defer { restrictions?.rowIndexBase = 0 }
        let items: SectionContentRows<SelectionValue> = section.extractSectionContentRows(context: context)
        #if DEBUG
            // A section's rows never reach the flat `ForEach`'s windowed path,
            // which asks its ids, so a section's `ForEach` or outline is asked
            // here: a `ForEach` of `Section`s, or sections written out.
            if let rowsContent = items.rowsContent { warnIfSelectionNamesNoRow(of: rowsContent) }
        #endif
        return items
    }

    /// ``extractSectionRows(from:context:firstRowIndex:)`` once the section's
    /// parts are in hand: its header, its content's rows, windowed where they
    /// are a loop's (``SectionContentRows/loop``), and its footer.
    private func extractSectionRows(
        info: SectionInfo, items: SectionContentRows<SelectionValue>, context: RenderContext, firstRowIndex: Int
    ) -> ExtractedRows {
        // Read once: an outline's windowed rows make a box each time they are
        // read whole.
        let itemRows = items.loop == nil ? items.rows : []
        let itemCount = items.loop?.count ?? itemRows.count
        let headerRows = info.headerBuffer == nil ? 0 : 1
        let count = headerRows + itemCount + (info.footerBuffer == nil ? 0 : 1)
        var rows = ListRowSpans<SelectionValue>()

        // Header (non-selectable). Drawn with its actions on it, where it has
        // them, now the section's extent is known and with it whether the
        // section is in use (``sectionHeader(actions:span:context:)``).
        let header = info.headerBuffer.map { plain in
            let drawn = info.headerActions.flatMap {
                Self.sectionHeader(actions: $0, span: firstRowIndex..<(firstRowIndex + count), context: context)
            }
            let header = SelectableListRow<SelectionValue>(type: .header, buffer: drawn ?? plain)
            header.content.sectionSeparator = (.top, info.separator.top, info.separator.topTint)
            return header
        }
        if let header { rows.append(EagerListRow(header)) }

        // Content rows (selectable), extracted by `sectionItems`. The line
        // under the last is the section's, not the row's; and where no footer
        // follows it the gap after the section is under it.
        let endsSection = info.footerBuffer == nil
        func closeSection(under content: LazyListRowContent) {
            content.sectionSeparator = (.bottom, info.separator.bottom, info.separator.bottomTint)
            if endsSection { content.sectionSpacingBelow = info.spacingBelow }
        }
        if let loop = items.loop {
            rows.append(
                windowed: WindowedListRows(
                    count: loop.count, rowID: loop.rowID,
                    make: { index in
                        let content = loop.make(index)
                        if index == loop.count - 1 { closeSection(under: content) }
                        return content
                    }))
        } else {
            // Thread the lazy box through — don't force `.buffer` / `.badge` —
            // and the id too, where the section's walk left it to be asked.
            for row in itemRows { rows.append(EagerListRow(row)) }
            if let last = itemRows.last { closeSection(under: last.content) }
        }

        // The section's own `ForEach` owns exactly the rows it just
        // produced, and its `.onDelete` / `.onMove` offsets are indices
        // into ITS collection — element 0 is the row at `firstItemRow`.
        var editOwners: [ListRowEditOwner] = []
        if let actions = items.actions,
            actions.deleteAction != nil || actions.moveAction != nil
        {
            let firstItemRow = firstRowIndex + headerRows
            editOwners.append(
                ListRowEditOwner(
                    actions: actions, rows: firstItemRow..<(firstItemRow + itemCount), elements: items.elements))
        }

        // Footer (non-selectable). The gap after the section is under its last
        // line, whichever that is: and its being set is what tells the list
        // the section ends there.
        if let footerBuffer = info.footerBuffer {
            let footer = SelectableListRow<SelectionValue>(type: .footer, buffer: footerBuffer)
            footer.content.sectionSpacingBelow = info.spacingBelow
            rows.append(EagerListRow(footer))
        } else if itemCount == 0 {
            header?.content.sectionSpacingBelow = info.spacingBelow
        }

        // The section's outline opens its own rows: the list asks the section,
        // which opens nothing (``RowSource/sectionOutlines``). So do the rows
        // of an outline among its other rows (``ListedOutlines``).
        var outlines = (items.rowsContent as? any OutlineRowActivating).map { [$0] } ?? []
        if let listed = ListedOutlines.make(items.outlineRows) { outlines.append(listed) }
        return ExtractedRows(rows: rows, editOwners: editOwners, outlines: outlines)
    }

    // Owner's ruling B78-VISIBILITY: when a section's actions show.
    /// A section's header line, with its actions drawn on it while the section
    /// is in use: the focused list's cursor is on
    /// one of its rows (`span`, header to footer), the pointer is over it, or
    /// the focus is on one of the actions themselves — which is how Tab from
    /// the list reaches them and keeps them while it is there. A keyboard user
    /// reaches a section's actions by moving into the section; the mouse finds
    /// them where macOS shows them, under the pointer. Not in use, the header
    /// keeps their cells blank (``SectionInfo/headerActions``), and this is
    /// `nil`.
    static func sectionHeader(
        actions: SectionHeaderActions, span: Range<Int>, context: RenderContext
    ) -> FrameBuffer? {
        guard !context.isMeasuring, let restrictions = context.environment.listRowEditRestrictions
        else { return nil }
        restrictions.reportSectionActions(rows: span)
        let inUse = restrictions.sectionsInUse
        let holdsCursor = inUse.cursorRow.map(span.contains) ?? false
        let holdsFocus =
            context.environment.focusManager?.focusedIdentity.map(actions.identity.isAncestor(of:)) ?? false
        guard holdsCursor || holdsFocus || inUse.hoveredSectionRow == span.lowerBound else { return nil }
        return actions.draw()
    }

    // MARK: - Visible Row Calculation

    /// Determines which rows are visible, reserving a line for each
    /// scroll indicator that is actually present at the current
    /// offset.
    ///
    /// The reservation is dynamic: at the top or bottom only one
    /// indicator shows, so one more row fits than in the middle
    /// (where both show). This is what keeps the rows-plus-indicators
    /// height equal to ``contentHeight`` everywhere — eliminating the
    /// wasted blank line at the ends that used to bump the "N more
    /// below" indicator one row too high.
    /// The width the rows are laid out at. The List is greedy on width (SwiftUI
    /// parity): fill the available interior, growing past it only when a row is
    /// itself wider than the space offered. Sizing to the widest *visible* row
    /// (the old non-explicit path) made the List's box jump width as you
    /// scrolled past wider/narrower rows; filling keeps it stable.
    ///
    /// `.fixedSize(horizontal:)` instead hugs content: the widest of ALL rows
    /// (not just the visible ones — that's what keeps it stable), so the box is
    /// content-sized and constant.
    func rowWidth(
        source: RowSource<SelectionValue>,
        visibleRows: [(index: Int, row: SelectableListRow<SelectionValue>)],
        style: any ListStyle,
        hugsBar: Bool,
        context: RenderContext
    ) -> Int {
        if context.environment.fixedSizeWidth {
            // The same question `allRowsContentWidth` answers on the measure
            // side, from the same memo; a badge's cells are outside the row
            // buffer, which is what this width sizes. With the row gutters, as
            // the hug measured it and as the fill path's interior has them: a
            // badged line fits its content to this width less the gutters and
            // the badge, so without them a badged row narrower than the widest
            // lost two cells of its title to an ellipsis it had room for.
            // And with the cells a bar beside the rows takes, as the hug
            // measured them (`hugsBar`): the composer takes the bar out of
            // this width, which left the widest row a cell short.
            let barCells = Self.cellsForBar(hugsBar, in: context.environment)
            return widestRowWidth(source: source, context: context) + Self.rowGutter + barCells
        }
        // Fill the interior: full available width when borderless (`.plain`),
        // minus the two border columns when bordered, and minus the style's row
        // padding, which the container puts either side of these rows.
        let maxRowWidth = visibleRows.map { $0.row.buffer.width }.max() ?? 0
        return max(maxRowWidth, context.availableWidth - style.horizontalChrome)
    }
}
