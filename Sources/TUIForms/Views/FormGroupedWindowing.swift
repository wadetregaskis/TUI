//  🖥️ TUI — A Terminal UI framework for Swift
//  FormGroupedWindowing.swift
//
//  A grouped `Form` in scroll content whose sections' loops pass the lazy
//  stack's threshold together builds only the sections on screen (SwiftUI's
//  grouped form, list-backed on macOS, builds only the rows), as the
//  `.columns` form of a long loop builds only its rows on screen
//  (`FormColumnsWindowing.swift`). Its content is read with each section
//  whose content is a loop left unread (``_FormSectionLoop``): the section's
//  header and footer are read, and its rows are drawn in its box as a lazy
//  stack's, each read only when built; the sections are a lazy stack's rows,
//  so a section off screen is neither read, measured nor drawn, and a section
//  on screen draws only its rows on screen, its stack pulled through its box.
//  A section whose content is a loop among other views is read so too: the
//  other views' rows are read, and drawn above and below the loop's stack.
//
//  What the form reads from every row — its label column and its rows'
//  width, the width every section box is framed to — is kept from one frame
//  to the next while the data of every loop the read passed through, the
//  width and the labels' visibility are the same, as the windowed columns
//  form keeps it: a row whose width changes with something other than the
//  data keeps the old widths until the data changes, as a `List`'s hugged
//  width does.
//
//  A form whose content is itself a long loop of rows, sections in none of
//  its first row, is drawn as a lazy stack of the loop's rows, each read
//  only when built (FORM-WINDOW-2), as the windowed columns form is.
//
//  At or below the threshold, outside scroll content, and with a loop over
//  data that cannot be compared, the sections' rows are read as before and
//  the form is drawn whole, exactly as it was.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

/// `StateStorage` property index for a windowed grouped form's kept widths
/// (file scope: a generic type cannot hold static storage). Negative: the
/// form's content is drawn at its own identity. Range -230, claimed in
/// ``StateStorage/StateKey``'s table.
private enum FormGroupedStateIndex {
    static let keptWidths = -232
}

// MARK: - A section's loop, read where drawn

/// The rows of a section whose content is a loop, left unread by the form's
/// walk (``_FormSectionLoopReading``): read one at a time where a row is
/// drawn, or all of them where the form is drawn whole after all.
struct _FormSectionLoop {
    var loop: any FormRowLoop
    /// Where the walk reached the loop: the context the section drawn whole
    /// reads its rows in.
    let walk: RenderContext
    /// The elements of the loops around the section, innermost first, that
    /// its rows are keyed by as the section read whole keys them
    /// (`_FormElement.keyed`).
    var outerKeys: [any Equatable] = []
    /// A `formRowAlignment` written around the section, stamped on its rows
    /// as the walk stamps a section read whole (`_FormElement.stamped`).
    var alignment: HorizontalAlignment?
    /// The rows of the views written before the loop in the section's
    /// content, and after it, read as the section read whole reads them
    /// (``FormSectionParts``): empty for a section whose content is the loop.
    var leading: [_FormElement] = []
    var trailing: [_FormElement] = []

    @MainActor var count: Int { loop.formRowCount }

    /// The rows the section holds, its loop's and those beside it.
    @MainActor var rowCount: Int {
        count + (leading + trailing).reduce(0) { $0 + $1.rowCountCountingLoops }
    }

    /// Row `ordinal`'s elements, as the section read whole holds them: under
    /// the id of its loop element, keyed and stamped, a section nested in it
    /// taken apart into its rows.
    @MainActor func row(at ordinal: Int) -> _FormElement {
        var row = _FormElement.group(
            loop.formRowElements(at: ordinal, in: walk), branch: nil, rowID: loop.formRowID(at: ordinal))
        for key in outerKeys { row = row.keyed(byLoopElement: key) }
        if let alignment { row = row.stamped(alignment: alignment) }
        return _FormElement.sectionRows(of: [row])[0]
    }

    /// Row `ordinal` as a row of the section's lazy stack draws it: its one
    /// element, or the several it makes stacked, as the windowed columns form
    /// draws one (`FormRowLoop.formElement(at:in:)`).
    @MainActor func drawnRow(at ordinal: Int) -> _FormElement {
        let row = row(at: ordinal)
        guard case .group(let parts, _, _) = row else { return row }
        return parts.count == 1 ? parts[0] : .group(parts, branch: nil)
    }

    /// Every row, as the section read whole holds them: those of the views
    /// before the loop, the loop's as one element, and those after it.
    @MainActor func allRows() -> [_FormElement] {
        var rows: [_FormElement] = []
        rows.reserveCapacity(count)
        for ordinal in 0..<count { rows.append(row(at: ordinal)) }
        return leading + [.group(rows, branch: nil)] + trailing
    }
}

/// What a form's walk that leaves its sections' loops unread notes as it
/// goes: the data of every loop it passes through, which the widths it keeps
/// are read again for when any changes. Set in the walk's environment
/// (``EnvironmentValues/formSectionLoopReading``); its presence is what
/// leaves a section's loop unread.
@MainActor
final class _FormSectionLoopReading {
    /// The data of each loop the walk passed through, in order.
    private(set) var signatures: [AnyEquatableBox] = []
    /// Whether a loop's data could not be compared: then nothing read from
    /// its rows can be kept, and the form is drawn whole.
    private(set) var hasUncomparableLoop = false
    /// Whether the walk is still going: a row read later, where it is
    /// drawn, notes nothing.
    var isReading = true

    func note(_ signature: AnyEquatableBox?) {
        guard isReading else { return }
        if let signature { signatures.append(signature) } else { hasUncomparableLoop = true }
    }
}

extension EnvironmentValues {
    /// EnvironmentKey for ``EnvironmentValues/formSectionLoopReading``. A
    /// per-walk channel, not drawn from: render-neutral.
    private struct FormSectionLoopReadingKey: EnvironmentKey, _RenderNeutralEnvironmentKey {
        static var defaultValue: _FormSectionLoopReading? { nil }
    }

    /// The note a grouped form's walk keeps while it leaves its sections'
    /// loops unread (``_FormSectionLoopReading``); `nil` for every other walk.
    var formSectionLoopReading: _FormSectionLoopReading? {
        get { self[FormSectionLoopReadingKey.self] }
        set { self[FormSectionLoopReadingKey.self] = newValue }
    }
}

// MARK: - The elements, unread loops read

extension _FormElement {
    /// This element with every section loop left unread read, as the walk
    /// that reads them reads it.
    @MainActor
    var withSectionLoopsRead: _FormElement {
        switch self {
        case .row:
            return self
        case .section(var section):
            if let loop = section.loop {
                section.rows = loop.allRows()
                section.loop = nil
            }
            return .section(section)
        case .group(let elements, let branch, let rowID):
            return .group(elements.map(\.withSectionLoopsRead), branch: branch, rowID: rowID)
        }
    }

    /// The rows this element holds, a section's unread loop counted by its
    /// data.
    @MainActor
    var rowCountCountingLoops: Int {
        switch self {
        case .row: return 1
        case .section(let section):
            return section.loop?.rowCount ?? section.rows.reduce(0) { $0 + $1.rowCountCountingLoops }
        case .group(let elements, _, _): return elements.reduce(0) { $0 + $1.rowCountCountingLoops }
        }
    }

    /// Whether this element is a section or holds one.
    var holdsSection: Bool {
        switch self {
        case .row: return false
        case .section: return true
        case .group(let elements, _, _): return elements.contains { $0.holdsSection }
        }
    }

    /// Whether a section's loop left unread in this element has more rows
    /// than a lazy stack draws whole.
    @MainActor
    var holdsLongSectionLoop: Bool {
        switch self {
        case .row: return false
        case .section(let section):
            return (section.loop?.count ?? 0) > _VStackCore<EmptyView>.anchoredWindowThreshold
        case .group(let elements, _, _): return elements.contains { $0.holdsLongSectionLoop }
        }
    }

    /// Whether a section's loop was left unread in this element.
    var holdsSectionLoop: Bool {
        switch self {
        case .row: return false
        case .section(let section): return section.loop != nil
        case .group(let elements, _, _): return elements.contains { $0.holdsSectionLoop }
        }
    }
}

// MARK: - The windowed grouped form

@MainActor extension _FormLayout {
    /// Reads this grouped form's content where `context` is, leaving each
    /// section whose content is a loop unread when the form is in scroll
    /// content: the composition of the form drawn whole when its rows are no
    /// more than a lazy stack draws whole, or a loop's data cannot be
    /// compared; and otherwise the composition of the windowed form, its
    /// sections' loops drawn as lazy stacks and its widths those kept for
    /// the data (``keptGroupedWidths(signature:context:read:)``).
    func readGroupedComposition(context: RenderContext) -> _FormComposition {
        let walk = walkVersion(context: context)
        var walkContext = context.withChildIdentity(type: _FormContentWalk.self)
        guard context.scrollContentOriginDepth != 0, !context.environment.drawsContainerRowsWhole else {
            return composition(of: _FormElement.elements(from: content, in: walkContext), walk: walk, context: context)
        }
        let reading = _FormSectionLoopReading()
        walkContext.environment.formSectionLoopReading = reading
        let elements = _FormElement.elements(from: content, in: walkContext)
        reading.isReading = false
        let rowCount = elements.reduce(0) { $0 + $1.rowCountCountingLoops }
        guard !reading.hasUncomparableLoop, elements.contains(where: \.holdsSectionLoop),
            rowCount > _VStackCore<EmptyView>.anchoredWindowThreshold
        else {
            return composition(of: elements.map(\.withSectionLoopsRead), walk: walk, context: context)
        }
        let widths = keptGroupedWidths(signature: AnyEquatableBox(reading.signatures), context: context) {
            columnWidths(of: elements.map(\.withSectionLoopsRead), walk: nil, context: context)
        }
        return _FormComposition(elements: elements, pillar: widths.pillar, contentWidth: widths.contentWidth, walk: nil)
    }

    /// This grouped form's column when its content is a long loop of rows
    /// over comparable data, in scroll content: a lazy stack of the loop's
    /// rows, a line apart as the form drawn whole stacks them, each read only
    /// when built, under its element's id; `nil` otherwise, and the form is
    /// read as before (``readGroupedComposition(context:)``). A loop whose
    /// first row is a section, or holds one, is left to that read, which
    /// leaves each section's own loop unread: `ForEach(groups) { Section {
    /// ForEach(…) } }` draws each section's rows as a lazy stack of their own.
    /// A later row that is a section is drawn whole, as the form drawn whole
    /// draws it.
    ///
    /// The label column and box width are kept as the columns form keeps its
    /// own (``keptGroupedWidths(signature:context:read:)``): read once from
    /// every row per width, again when the loop's data changes. Each row is
    /// at least the widest row's width, so the stack is as wide as the form
    /// drawn whole, whichever rows it samples. `fillsWidth`
    /// is `composedColumn(context:fillsWidth:)`'s: the box width is at least the width the form
    /// fills, less its boxes' chrome (`_FormSection.groupedChromeWidth`).
    func windowedGroupedLoop(context: RenderContext, fillsWidth: Bool) -> AnyView? {
        guard context.scrollContentOriginDepth != 0, !context.environment.drawsContainerRowsWhole,
            let loop = content.formRowLoop, loop.formRowCount > _VStackCore<EmptyView>.anchoredWindowThreshold,
            let signature = loop.formRowsSignature
        else { return nil }
        let walk = context.withChildIdentity(type: _FormContentWalk.self)
        // The first row read as the sections' path reads it, a section's loop
        // left unread: read whole, a loop of sections had its first section's
        // every row read on each ask for the column, four a frame.
        let holdsSection = keptFirstRowHoldsSection(
            signature: signature, propertyIndex: FormGroupedStateIndex.keptWidths, context: context
        ) {
            var peek = walk
            peek.environment.formSectionLoopReading = _FormSectionLoopReading()
            return loop.formRowElements(at: 0, in: peek).contains(where: \.holdsSection)
        }
        guard !holdsSection else { return nil }
        let widths = keptGroupedWidths(signature: signature, context: context) {
            columnWidths(of: _FormElement.elements(from: content, in: walk), walk: nil, context: context)
        }
        let pillar = widths.pillar
        let rowsWidth = widths.contentWidth
        let maxBare = max(0, context.availableWidth)
        let maxSection = max(0, context.availableWidth - _FormSection.groupedChromeWidth)
        let contentWidth = fillsWidth ? max(rowsWidth, maxSection) : min(rowsWidth, maxBare)
        let bareWidth: Int? = fillsWidth ? nil : (rowsWidth > 0 ? min(rowsWidth, maxBare) : nil)
        let rows = ForEach(
            storing: 0..<loop.formRowCount, directID: { loop.formRowID(at: $0) },
            content: { ordinal in
                loop.formElement(at: ordinal, in: walk).groupedView(
                    pillar: pillar, contentWidth: contentWidth, walk: nil,
                    bareWidth: bareWidth)
                    .frame(minWidth: fillsWidth ? rowsWidth : nil, alignment: .leading)
            })
        return AnyView(
            _VStackCore(alignment: .leading, spacing: 1, overflow: .window, content: rows)
                .environment(\.labeledContentPlacement, .groupedFormRow))
    }

    /// The composition of `elements`, read whole, measured at `context`.
    private func composition(
        of elements: [_FormElement], walk: _FormWalkVersion?, context: RenderContext
    ) -> _FormComposition {
        let widths = columnWidths(of: elements, walk: walk, context: context)
        return _FormComposition(
            elements: elements, pillar: widths.pillar, contentWidth: widths.contentWidth, walk: walk)
    }

    /// The label column and rows' width kept at this form's identity for the
    /// width it is laid out at, read again (`read`) when the loops' data or
    /// the labels' visibility changed, or at a width not kept.
    private func keptGroupedWidths(
        signature: AnyEquatableBox, context: RenderContext, read: () -> (pillar: Int, contentWidth: Int)
    ) -> (pillar: Int, contentWidth: Int) {
        let widths = keptWidths(
            signature: signature, propertyIndex: FormGroupedStateIndex.keptWidths, context: context,
            reusesUnwrappedWidths: true
        ) {
            let widths = read()
            return FormColumnWidths.Widths(pillar: widths.pillar, contentWidth: widths.contentWidth, columnWidth: 0)
        }
        return (widths.pillar, widths.contentWidth)
    }
}

extension RenderContext {
    // FORM-WINDOW-2 fixed the unpulled sections; GROUPED-FORM had left it a known issue.
    /// Files the windowed grouped form at this context as a container that places
    /// its sections against a scroll view's request, before any is measured
    /// (``LayoutPull/noteFiling(context:)``).
    ///
    /// The form draws its column, a lazy stack, at its own identity (the form is
    /// `Renderable`, and so are the erasure and the environment modifier around
    /// the stack), and that identity's type is the form's, or the modifier's it is
    /// drawn under (`_FormScroller`'s `transformEnvironment`): no pulling
    /// container's. So the sections, siblings at that identity, were not pulled
    /// where they stand (`isPulledWhereItStands`), nor was any lazy stack below
    /// them: a section's own stack of rows was handed no request through its box,
    /// and drew every row of it down to the space it had, the whole section
    /// Filed, the column
    /// pulls its sections as a lazy stack written out pulls its rows, and a
    /// section on screen draws only its rows on screen, as an implicit column
    /// filed at its own identity does (`_VStackCore.fileImplicitColumn`).
    @MainActor
    func fileWindowedGroupedColumn() {
        LayoutPull.noteFiling(context: self)
    }
}

extension _FormSectionLoop {
    /// A section's unread loop's rows in its box: a lazy stack of them, however
    /// few, each read only when built, under its element's id. The stack is
    /// measured by its estimate, not by every row; pulled through the box
    /// (``RenderContext/fileWindowedGroupedColumn()``), it draws only the rows on screen.
    ///
    /// Each row is framed to the box's width, as the column of a section drawn
    /// whole is: so no row fills the width it is offered, and the stack answers
    /// its width from the rows it has drawn rather than measuring a sample of
    /// them each time it is measured.
    @MainActor
    func groupedRowsView(pillar: Int, contentWidth: Int) -> some View {
        _VStackCore(
            alignment: .leading, spacing: 0, overflow: .window, estimatesWhateverItsCount: true,
            content: ForEach(
                storing: 0..<count, directID: { loop.formRowID(at: $0) },
                content: { ordinal in
                    drawnRow(at: ordinal).groupedSectionRowView(pillar: pillar, walk: nil)
                        .frame(width: contentWidth, alignment: .leading)
                }))
    }
}

extension _FormElement {
    /// A windowed grouped form's column: its elements a lazy stack's rows, a
    /// line apart as the form drawn whole stacks them, so a section off screen is
    /// neither measured nor drawn; in the environment the form drawn whole lays
    /// its rows out in.
    @MainActor
    static func windowedGroupedColumn(
        _ elements: [_FormElement], pillar: Int, contentWidth: Int, bareWidth: Int? = nil
    ) -> AnyView {
        AnyView(
            _VStackCore(
                alignment: .leading, spacing: 1, overflow: .window, estimatesWhateverItsCount: true,
                rowsAreUnalike: true, content: ForEach(_IndexedFormRow.rows(of: elements)) { entry in
                    entry.value.windowedGroupedView(
                        pillar: pillar, contentWidth: contentWidth, bareWidth: bareWidth)
                }
            )
            .environment(\.labeledContentPlacement, .groupedFormRow))
    }

    /// One element of a windowed grouped form: a section whose loop was left
    /// unread drawn with its rows as a lazy stack (``_FormSection/windowedGroupedView``),
    /// the elements of an `if` or a loop each so, and anything else as the form
    /// drawn whole draws it (`_FormElement.groupedView`), which a section read whole
    /// keeps exactly.
    @MainActor @ViewBuilder
    fileprivate func windowedGroupedView(pillar: Int, contentWidth: Int, bareWidth: Int? = nil) -> some View {
        switch self {
        case .section(let section):
            if let loop = section.loop {
                section.windowedGroupedView(loop: loop, pillar: pillar, contentWidth: contentWidth)
            } else {
                groupedView(
                    pillar: pillar, contentWidth: contentWidth, walk: nil, bareWidth: bareWidth)
            }
        case .group(let elements, let branch, _) where elements.contains(where: \.holdsSectionLoop):
            Self.groupView(branch: branch, spacing: 1) {
                ForEach(_IndexedFormRow.rows(of: elements)) { entry in
                    entry.value.windowedGroupedView(
                        pillar: pillar, contentWidth: contentWidth, bareWidth: bareWidth)
                }
            }
        default:
            groupedView(
                pillar: pillar, contentWidth: contentWidth, walk: nil, bareWidth: bareWidth)
        }
    }
}

extension _FormSection {
    /// A section whose loop was left unread, laid out as `_FormElement.groupedView`
    /// lays out a section read whole — its title bold above its box, the box its
    /// rows' width and its chrome (`_FormSection.groupedChromeWidth`), its footer below —
    /// with the rows a lazy stack (``_FormSectionLoop/groupedRowsView``). A section's loop is
    /// left unread only while the section is open.
    @MainActor
    fileprivate func windowedGroupedView(loop: _FormSectionLoop, pillar: Int, contentWidth: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let header = self.header { header.bold() }
            loop.groupedBoxContent(pillar: pillar, contentWidth: contentWidth)
                .frame(width: contentWidth, alignment: .leading)
                .padding(.horizontal, 1)
                .erasedBorder()
                .frame(width: contentWidth > 0 ? contentWidth + Self.groupedChromeWidth : nil, alignment: .leading)
            if let footer = self.footer { footer }
        }
    }
}

extension _FormSectionLoop {
    /// What a section's box holds when its loop was left unread: the loop's lazy
    /// stack (``_FormSectionLoop/groupedRowsView``), and when views stand beside the loop in
    /// the section's content, those views' rows above and below it, each framed
    /// to the box's width as the loop's rows are, in a column that pulls the
    /// stack.
    @MainActor @ViewBuilder
    fileprivate func groupedBoxContent(pillar: Int, contentWidth: Int) -> some View {
        if leading.isEmpty, trailing.isEmpty {
            groupedRowsView(pillar: pillar, contentWidth: contentWidth)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(_IndexedFormRow.rows(of: leading)) { row in
                    row.value.groupedSectionRowView(pillar: pillar, walk: nil)
                        .frame(width: contentWidth, alignment: .leading)
                }
                groupedRowsView(pillar: pillar, contentWidth: contentWidth)
                ForEach(_IndexedFormRow.rows(of: trailing)) { row in
                    row.value.groupedSectionRowView(pillar: pillar, walk: nil)
                        .frame(width: contentWidth, alignment: .leading)
                }
            }
        }
    }
}
