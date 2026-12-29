//  🖥️ TUI — A Terminal UI framework for Swift
//  LazyListRowContent.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation

// MARK: - Lazy Row Content

/// Where a list's rows sit inside a ``View/gradientExtent(_:)`` ramp spanning
/// the whole list.
///
/// A list renders its rows on demand, so it does not know how tall a row is
/// until it has rendered one — and it has to know before it can decide what
/// colour to render it. So the ramp holds a single row PITCH, seeded from the
/// first row (measured, not rendered) and applied to every row by ordinal. That
/// is exact wherever the rows are the same height, which is a list's ordinary
/// shape, and an estimate otherwise — the same convention the anchored lazy
/// stack window already lives with, for the same reason.
///
/// A class so the list can settle the pitch after the row boxes have been
/// handed out, and a row can read the settled answer at the moment it renders.
@MainActor
package final class ListRowRamp {
    /// The rectangle the ramp runs across. `nil` until the list settles it — a
    /// row rendering before then takes no placement, which is only ever the
    /// row the pitch was seeded from, and its place is the origin regardless.
    package var frame: GradientFrame? { get { _frame } set { _frame = newValue } }

    /// One row's height, in lines.
    package var pitch: Int { get { _pitch } set { _pitch = newValue } }

    // The storage under the `package` accessors: private (CONTRIBUTING.md,
    // "Crossing a module boundary").
    private var _frame: GradientFrame?
    private var _pitch = 1

    /// No arguments, spelled out because the implicit initialiser is internal
    /// and TUILists makes these, for its lists.
    package init() {}

    /// Where the row at `index` sits in the ramp.
    func placement(row index: Int) -> GradientFrame? {
        frame?.offset(byX: 0, y: index * pitch)
    }
}

// Decisions A47: a row's separator decided after it renders.
/// What decides a list row's separator once the row has rendered: the list's
/// row source, which knows the defaults written above the list
/// and what the row reported (``LazyListRowContent/separatorDecider``).
@MainActor
package protocol ListRowSeparatorDeciding: AnyObject {
    /// The separator the row at `index`, drawn as `box`, draws below itself,
    /// or `nil`.
    func separatorLine(at index: Int, of box: LazyListRowContent) -> ListRowSeparatorLine?

    /// The blank lines the list puts below the row at `index`, drawn as `box`,
    /// after its separator: its section's spacing where it is a section's
    /// last line, else the list's row spacing between two rows. None below the
    /// list's last row. Known before the row renders.
    func gapBelow(at index: Int, of box: LazyListRowContent) -> Int
}

/// A row's rendered buffer and badge, produced on demand and then memoised.
///
/// `List` extraction builds one of these per row but renders *none* up front:
/// the closure runs only when a row enters the visible window (or, for a list
/// short enough that it might fit, when the overflow check has to sum a few
/// heights). A 2,000-row list therefore renders ~viewport rows per frame
/// instead of all 2,000 — the per-frame cost becomes O(visible), not O(total).
/// The result is cached so the windowing, width, and compose passes that each
/// read the buffer don't trigger a re-render.
///
/// Rendering runs the view pipeline, which is `@MainActor`, so this box is
/// `@MainActor` too. That also makes it `Sendable`, which is what lets
/// ``SelectableListRow`` remain `Sendable` while carrying deferred content.
///
/// `@usableFromInline` for the `@inlinable` ``buffer`` and ``badge``: a
/// member is no more visible than its class, and the compiler serialises no
/// body for one that is not (module split).
@MainActor
@usableFromInline
package final class LazyListRowContent {
    private var thunk:
        ((GradientFrame?, BackgroundProminence, RowHeightAlone?) -> (buffer: FrameBuffer, badge: ListRowBadge?))?

    /// The row's height where the list asked for that alone (``heightAlone``)
    /// and the row is taller than the list: its own, with the lines below it
    /// that are the list's (``groundLines``). The row was not drawn at that
    /// height, so ``cached`` holds nothing, and a read of ``buffer`` draws it.
    private var heightFoundAlone: Int?

    // Measured at c181ec0f9, the last commit before the module split.
    /// The row's render, once it has one: what ``buffer`` and ``badge`` lend.
    ///
    /// `@usableFromInline`, so internal rather than `private`, for those two
    /// `@inlinable` accessors, which TUILists' row code calls from 27
    /// places in a release `Stress` (25 to ``buffer``, 2 to ``badge``),
    /// several of them per drawn row. Without their bodies each ``buffer``
    /// read was a call into its read coroutine, which heap-allocates its
    /// frame, copies the buffer into it and calls back to end the access,
    /// and each ``badge`` read was a getter call: about 3% of a `megalist`
    /// frame in the profile that found it, where the single module read the
    /// property in place.
    ///
    /// This is the one exception to CONTRIBUTING.md's rule "never make a
    /// class's stored property `@usableFromInline`" (in "Crossing a module
    /// boundary"), which allows it only where the binary shows every access
    /// to the property is already dynamic. The rule exists because another
    /// module's view of a class stored property stops the optimiser from
    /// proving its accesses free of conflict, so each keeps a run-time
    /// exclusivity check (`swift_beginAccess`). That decision is all or
    /// nothing per property, so one `swift_beginAccess` on a property shows
    /// that every access to it is checked, and this one has them inside one
    /// module: in a release `Stress`, this class's functions check it at 14
    /// sites in 13 functions before the change (9 in 8 before the module
    /// split), each at its field offset, and before the split the list's row
    /// code kept a check on each read it inlined. So the widening adds no
    /// check. Do not copy it for a property with no such check, whose
    /// accesses are statically enforced, such as the storage under
    /// ``separatorDecider``.
    @usableFromInline var cached: (buffer: FrameBuffer, badge: ListRowBadge?)?

    /// The prominence of the background the list paints under this row — raised
    /// for the focused, selected row, whose content then renders with
    /// `\.backgroundProminence` set to it (``BackgroundProminence``).
    ///
    /// Read when the row renders, like ``gradientRamp``, because the list knows
    /// which row that is only once its handler has settled, and the overflow
    /// check may have rendered the row before then. Changing it after a render
    /// drops that render, so the next read of ``buffer`` renders again with the
    /// new value — which is why the render closure is kept after the first.
    /// A row whose buffer was handed over already rendered (a section's
    /// header and footer) has no render to repeat and keeps the buffer it was
    /// given.
    package var backgroundProminence: BackgroundProminence {
        get { _backgroundProminence }
        set { _backgroundProminence = newValue }
    }

    /// The least height the list gives this row, in lines — its
    /// `\.defaultMinListRowHeight`, or `\.defaultMinListHeaderHeight` for a
    /// section header. A shorter render is padded to it with the content
    /// centred, as a macOS list centres a row in a taller one; a row already
    /// in hand when this is set is padded then.
    package var minimumHeight: Int { get { _minimumHeight } set { _minimumHeight = newValue } }

    // The storage under this class's `package` accessors: private
    // (CONTRIBUTING.md, "Crossing a module boundary"). The observers are the
    // accessors' behaviour, on the storage so that this module's own writes
    // run them too.
    private var _backgroundProminence = BackgroundProminence.standard {
        didSet {
            guard _backgroundProminence != oldValue, thunk != nil else { return }
            cached = nil
        }
    }
    private var _minimumHeight = 1 {
        didSet {
            guard _minimumHeight != oldValue else { return }
            heightFoundAlone = nil
            guard let cached else { return }
            self.cached = (paddedToMinimum(cached.buffer), cached.badge)
        }
    }
    private var _sectionSeparator: (edge: VerticalEdge, visibility: Visibility, tint: Color?)?
    private weak var _separatorDecider: (any ListRowSeparatorDeciding)? {
        didSet {
            separatorDecided = false
            heightFoundAlone = nil
        }
    }
    private var _separatorLine: ListRowSeparatorLine?
    private var _sectionSpacingBelow: Int?
    private var _gapBelow = 0
    private var _gradientRamp: ListRowRamp?
    private var _rowIndex = 0
    private var _typeSelectProbe: ((_ readsValue: Bool) -> TypeSelectReading)?
    private var _measureProbe: ((_ purpose: RowMeasurePurpose) -> FrameBuffer?)?
    private var _tagProbe: ((String) -> Bool)?

    /// `buffer` with blank lines above and below to make ``minimumHeight``,
    /// the content in the middle; `buffer` itself when it is tall enough.
    private func paddedToMinimum(_ buffer: FrameBuffer) -> FrameBuffer {
        let extra = minimumHeight - buffer.height
        guard extra > 0 else { return buffer }
        let above = extra / 2
        var padded = FrameBuffer(lines: Array(repeating: "", count: above))
        padded.appendVertically(buffer)
        padded.appendVertically(FrameBuffer(lines: Array(repeating: "", count: extra - above)))
        return padded
    }

    // Decisions A47: a section's own separator preference.
    /// The section edge whose separator is the line under this row, where it is
    /// one — a section's header (its `.top` edge) or its last row (its `.bottom`)
    /// — with that section's own preference for it. Set by the
    /// list's extraction; `nil` for every other row, whose line is its own.
    package var sectionSeparator: (edge: VerticalEdge, visibility: Visibility, tint: Color?)? {
        get { _sectionSeparator }
        set { _sectionSeparator = newValue }
    }

    /// Decides, once the row has rendered, whether it draws a separator below
    /// it — the row's own preference is only known then — and how, asked of
    /// this row's ``rowIndex``. Installed by the list; `nil` where nothing can
    /// ask for one.
    ///
    /// A reference, not a closure: every row box the list materialises takes
    /// one every frame, and a closure capturing the index was an allocation per
    /// box per frame. Weak, as the source holds the box: a box read after its
    /// frame has no list to ask.
    package var separatorDecider: (any ListRowSeparatorDeciding)? {
        get { _separatorDecider }
        set { _separatorDecider = newValue }
    }

    /// Whether ``separatorDecider`` has been asked about the render in hand.
    private var separatorDecided = false

    /// The separator below this row's content, when it has one. A rule's place
    /// is the buffer's last line, so every height the list reads counts it, and
    /// the list draws the rule there (`_ListCore.renderRow`); a hairline has no
    /// line of its own, and the list draws it along the top of the row below.
    package var separatorLine: ListRowSeparatorLine? { _separatorLine }

    /// The spacing after the section this row ends, where it is a section's
    /// last line — its footer, else its last row, else its header — and `nil`
    /// for every other row. Set by the list's extraction from the section's
    /// ``SectionInfo/spacingBelow``.
    package var sectionSpacingBelow: Int? {
        get { _sectionSpacingBelow }
        set { _sectionSpacingBelow = newValue }
    }

    /// The blank lines below this row, after its separator's line where it
    /// has one: the list's spacing between this row and the next
    /// (``ListRowSeparatorDeciding/gapBelow(at:of:)``). Like a rule, they are
    /// the buffer's last lines, so every height the list reads counts them,
    /// and the list draws them on its own ground (`_ListCore.renderRow`).
    package var gapBelow: Int { _gapBelow }

    /// The lines at the bottom of the buffer that are the list's, not the
    /// row's: the rule a separator takes, and the gap after it. The list
    /// draws them on its own ground, whatever the row's fill.
    package var groundLines: Int {
        (separatorLine?.takesRow == true ? 1 : 0) + gapBelow
    }

    /// This row's size without rendering it, when the content can answer —
    /// measured at the width the row would be rendered at, which comes back
    /// beside the size so a flexible row can be read as the render would have
    /// filled it. `nil` where nothing can answer but the render itself.
    ///
    /// Two callers. A list spanning a ramp across its rows has to know how
    /// tall a row is before it can choose the colour to render that row in.
    /// And a list asked to hug its content — `.fixedSize(horizontal:)`, or a
    /// `NavigationSplitView` sizing a sidebar — has to know how wide EVERY row
    /// is, on every frame; rendering two thousand rows to learn that was 93%
    /// of a split-view frame, and a measure through the size memo is a lookup.
    private var measureSize: (() -> (size: ViewSize, availableWidth: Int))?

    /// This row's badge without rendering it, read off the row's view: what a
    /// list asked to hug its rows asks of every row that can carry one
    /// (``badgeWithoutRendering``). `nil` where only the render can say, or
    /// where the row cannot carry a badge, so a box for a row of any other
    /// type holds no closure.
    private var probeBadge: (() -> ListRowBadge?)?

    /// Whether the row's static type can carry a `.badge(_:)` at all — the
    /// answer ``badge`` would give without building and rendering the row to
    /// give it. `false` means `badge` is `nil` and need not be asked.
    package let carriesBadge: Bool

    /// The ramp this row is placed in, or `nil` when no
    /// `.gradientExtent(.subtree)` is in force — which is almost always.
    ///
    /// Read at the moment the row renders rather than when the box is built,
    /// because the list settles the ramp's extent from the first row's height
    /// and that is not known until the boxes exist. A row whose buffer is
    /// already in hand (section chrome) ignores it: it has nothing left to
    /// render, and was placed where it was rendered.
    package var gradientRamp: ListRowRamp? { get { _gradientRamp } set { _gradientRamp = newValue } }

    /// This row's ordinal, for ``gradientRamp``.
    package var rowIndex: Int { get { _rowIndex } set { _rowIndex = newValue } }

    /// The identity the row's content is rendered under, when the row came from
    /// a `ForEach` (`nil` for chrome and the eager fallbacks, which have no
    /// per-element identity to speak of).
    ///
    /// Carried here rather than on ``SelectableListRow`` because this is a
    /// class: a new stored property on the struct would change its layout, and
    /// a dependent module built against the old one fails in ways that look
    /// nothing like the cause. It is what lets a `List` recognise a row of its
    /// own as the source of a `.draggable` drag — the drag names the identity of
    /// the view that started it, which is this row's identity or a descendant.
    ///
    /// `nonisolated` because it is an immutable `Sendable` fixed at
    /// construction: reading it must not force the main actor the way reading
    /// the (rendered) buffer does.
    package nonisolated let rowIdentity: ViewIdentity?

    /// The id the row's view says it is — a `ForEach` row's element `id`, an
    /// outline row's node `id` — whatever type it is, or `nil` for a row that
    /// says none (a hand-written row, a section's header or footer).
    ///
    /// What a `List` with no selection knows its rows by (`RowSource`'s
    /// `namesRowsByOwnID`): it is keyed by `Int`, so the id its
    /// selection names a `ForEach` row by is, for any element `id` but an
    /// `Int`, the row's place, which a row inserted above it changes. Its
    /// cursor and its top row follow their rows by this, and
    /// `ScrollViewProxy.scrollTo(_:)`, `.scrollPosition(id:)` and
    /// `.anchorPosition(.row(_:))` find a row by it.
    package var ownID: AnyHashable? { _ownID }

    /// ``ownID``'s storage: main-actor, as `AnyHashable` is not `Sendable`,
    /// and so left `nil` by the `nonisolated` initialiser of a drawn box, which
    /// says no id.
    private var _ownID: AnyHashable?

    // TYPESELECT-FAST: the probe may answer with how the words begin.
    /// The row's type-select text when the row's view is at hand to ask —
    /// its stated equivalent, or its first line drawn as a measure — or `nil`
    /// for a row handed over already drawn, whose drawn first line is its text
    /// (``TypeSelectReading/text``).
    ///
    /// Asked with `readsValue`, it reads the row's view first where the view
    /// says its words without being drawn
    /// (`TypeSelectReading.reading(ofRowValue:context:)`), and may answer with how
    /// they begin: what type select asks first
    /// (``TypeSelectReading/reading``). Asked without, it answers with the whole text.
    /// One closure for both: a second would be one more allocation for every
    /// row of every frame, asked of none but the rows type select reads.
    package var typeSelectProbe: ((_ readsValue: Bool) -> TypeSelectReading)? {
        get { _typeSelectProbe }
        set { _typeSelectProbe = newValue }
    }

    // Owner's ruling O-04 (2026-11-21): a key learns an undrawn row's refusals
    // by a probe. LIST-COPY: Copy reads a row by the same probe.
    /// Draws the row's view as a measure, which registers nothing, for
    /// `purpose`, and answers with what it drew: what a key acting on a row no
    /// frame has drawn asks it by. For ``RowMeasurePurpose/refusals`` the draw
    /// reports what the row refuses — `.deleteDisabled()`, `.moveDisabled()`,
    /// `.selectionDisabled()` — to the list, through
    /// ``RowEditRestrictions/probingRefusals(ofRow:_:)``, and answers `nil`
    /// where there is no list to report to. `nil` for a row handed over
    /// already drawn, which reported as it drew and whose buffer is its text.
    ///
    /// One closure for both purposes: a second would be one more allocation
    /// for every row of every frame, as ``TypeSelectReading/probe`` says of its own.
    package var measureProbe: ((_ purpose: RowMeasurePurpose) -> FrameBuffer?)? {
        get { _measureProbe }
        set { _measureProbe = newValue }
    }

    /// The row's text as a list's Copy puts it on the clipboard
    /// (`listCopyCommands(_:)`): the lines it draws, without their styling,
    /// the blank lines above and below them, the spaces after each, or the
    /// indent they all share. Drawn as a measure where the row's view is at
    /// hand (``measureProbe``), so a row far out of sight registers nothing,
    /// and an outline's row is its label alone; read off the drawn buffer
    /// otherwise.
    package var copiedText: String {
        Self.copiedText(drawnIn: measureProbe?(.copy) ?? buffer)
    }

    /// The text `buffer` draws, as ``copiedText`` reads it.
    package static func copiedText(drawnIn buffer: FrameBuffer) -> String {
        var lines = buffer.lines.map { line in
            var text = Substring(line.stripped)
            while let last = text.last, last.isWhitespace { text.removeLast() }
            return text
        }
        while lines.last?.isEmpty == true { lines.removeLast() }
        while lines.first?.isEmpty == true { lines.removeFirst() }
        // Spelled out: one chained expression was past the type checker's
        // budget on Swift 6.2.
        var indent = Int.max
        for line in lines where !line.isEmpty {
            indent = min(indent, line.prefix(while: { $0 == " " }).count)
        }
        if indent == .max { indent = 0 }
        return lines.map { String($0.dropFirst(indent)) }.joined(separator: "\n")
    }

    /// Whether the row's view carries a key as a `.id(_:)` tag, on its own view
    /// or anywhere inside it: the row's view built and measured for a
    /// `scrollTo` search (`ScrollKeyLocate`), which draws nothing and registers
    /// nothing. What a `scrollTo` whose key no row's id matches asks each row.
    /// `nil` for a row handed over already drawn.
    ///
    /// Beside ``measureProbe`` rather than one of its purposes: it draws
    /// nothing, and answers whether the key is there, not what the row draws.
    package var tagProbe: ((String) -> Bool)? { get { _tagProbe } set { _tagProbe = newValue } }

    /// Whether the row has rendered in this box — so, a box living for one
    /// frame's rows, whether it drew this frame and reported what it refuses.
    package var hasRendered: Bool { cached != nil }

    /// What type select reads of this row first: what its view says without
    /// being drawn, else its whole text (``TypeSelectReading/text``), drawn as a
    /// measure where it must be (``TypeSelectReading/probe``).
    package var typeSelectReading: TypeSelectReading {
        if let typeSelectProbe { return typeSelectProbe(true) }
        return .whole(Self.typeSelectText(drawnIn: buffer))
    }

    /// The text a typed prefix matches this row by: its stated equivalent
    /// (``View/typeSelectEquivalent(_:)-(Text?)``), else its first line of
    /// text — asked of the row's view where there is one, so a row out of
    /// sight is drawn only as a measure, and read off the drawn buffer
    /// otherwise.
    package var typeSelectText: String? {
        // Asked for the whole text, a probe answers with it.
        if let typeSelectProbe, case .whole(let text) = typeSelectProbe(false) { return text }
        return Self.typeSelectText(drawnIn: buffer)
    }

    /// The text a typed prefix matches a row by, read off its drawn `buffer`:
    /// its first line, without its styling or the spaces around it.
    package static func typeSelectText(drawnIn buffer: FrameBuffer) -> String? {
        buffer.lines.first.map { $0.stripped.trimmingCharacters(in: .whitespaces) }
    }

    /// The text a typed prefix matches `row` by when the row is a plain `Text` —
    /// no style, styled runs or localisation of its own, and nothing redacted —
    /// read off the text rather than drawn as a measure, as a table's plain
    /// `Text` cell is read: its first line, spelled as `context` spells, without
    /// the spaces around it. `nil` for any other row, which is drawn to be read.
    ///
    /// Type select asks every row it scans, from the cursor to its match, and on
    /// a 10,000-row list a prefix no row starts with scans them all: drawing each
    /// `Text` row as a measure was about two thirds of the cost of the key press.
    @MainActor
    package static func typeSelectText(ofPlainText row: any View, context: RenderContext) -> String? {
        guard let text = row as? Text, text.isUnstyled, text.localization == nil,
            context.environment.effectiveRedactionReasons.isEmpty
        else { return nil }
        let spelled = TextTransliteration.spelled(
            text.content, as: context.textSpelling, keepingEscapes: context.environment.textKeepsEscapeSequences)
        let line = spelled.firstIndex(where: \.isNewline).map { spelled[..<$0] } ?? spelled[...]
        return line.trimmingCharacters(in: .whitespaces)
    }

    /// Defers rendering until the buffer (or badge) is first read.
    ///
    /// `render` is handed where the row sits in a ramp, the prominence of the
    /// background under it, and, where the list wants the row's height and
    /// nothing else of it (``heightAlone``), somewhere to say that height
    /// without drawing the row whole (``RowHeightAlone``): `nil` asks for the
    /// row as it is drawn on the screen.
    package init(
        identity: ViewIdentity? = nil,
        ownID: AnyHashable? = nil,
        carriesBadge: Bool = true,
        measure: (() -> (size: ViewSize, availableWidth: Int))? = nil,
        badge: (() -> ListRowBadge?)? = nil,
        render: @escaping (GradientFrame?, BackgroundProminence, RowHeightAlone?) -> (
            buffer: FrameBuffer, badge: ListRowBadge?
        )
    ) {
        self.rowIdentity = identity
        self._ownID = ownID
        self.carriesBadge = carriesBadge
        self.measureSize = measure
        self.probeBadge = badge
        self.thunk = render
    }

    /// Wraps an already-rendered buffer. Used for section headers and footers,
    /// which their sections hand over drawn, and for a reorder's landing slot.
    ///
    /// `nonisolated` so the (nonisolated) `SelectableListRow` / `ListRow`
    /// buffer initialisers can wrap an already-rendered buffer without hopping
    /// to the main actor — it only stores a `Sendable` tuple, runs no pipeline.
    package nonisolated init(buffer: FrameBuffer, rowBadge: ListRowBadge?) {
        self.rowIdentity = nil
        self.carriesBadge = rowBadge != nil
        self.cached = (buffer, rowBadge)
    }

    /// Wraps an already-rendered buffer and a badge with no prominence of its
    /// own — see ``init(buffer:rowBadge:)``.
    package nonisolated convenience init(buffer: FrameBuffer, badge: BadgeValue?) {
        self.init(buffer: buffer, rowBadge: badge.map { ListRowBadge(value: $0) })
    }

    /// A box drawing this row with `transform` applied to the buffer its render
    /// makes: its identity, badge and type-select text this one's. For a
    /// modifier written on a `Section`, which reaches each of the section's
    /// rows. It has no measure of its own — what `transform` does to a size is
    /// the render's to say — so a question about its size renders it.
    package func mapped(_ transform: @escaping (FrameBuffer) -> FrameBuffer) -> LazyListRowContent {
        let mapped: LazyListRowContent
        if let thunk {
            mapped = LazyListRowContent(
                identity: rowIdentity, ownID: ownID, carriesBadge: carriesBadge, badge: probeBadge
            ) { placement, prominence, _ in
                // Drawn whole even for its height alone: what `transform`
                // makes of a height is its own to say.
                let rendered = thunk(placement, prominence, nil)
                return (transform(rendered.buffer), rendered.badge)
            }
        } else {
            let rendered = cached!
            mapped = LazyListRowContent(buffer: transform(rendered.buffer), rowBadge: rendered.badge)
        }
        mapped.typeSelectProbe = typeSelectProbe
        // A copy reads what the row draws, so through the transform too.
        mapped.measureProbe = measureProbe.map { probe in { purpose in probe(purpose).map(transform) } }
        mapped.tagProbe = tagProbe
        return mapped
    }

    /// Forgets the render, so the next read of ``buffer`` renders the row again
    /// — for a row whose cached render the list cleared after this box was
    /// served it. Nothing for a box handed its buffer already rendered.
    package func discardRender() {
        guard thunk != nil else { return }
        cached = nil
        heightFoundAlone = nil
    }

    /// Renders the row if it has not been rendered, leaving the answer in
    /// ``cached``. Separate from the two accessors below so that neither has to
    /// hand back a COPY of the pair to read one half of it.
    ///
    /// `@usableFromInline`, so internal rather than `private`, for those two
    /// `@inlinable` accessors; not `@inlinable` itself, so a read in another
    /// module is one call to it, as it was inside one module.
    @usableFromInline
    func resolveIfNeeded() {
        guard cached == nil || !separatorDecided && separatorDecider != nil else { return }
        // Kept after the render, for a row whose ``backgroundProminence`` the
        // list raises after something has already rendered it. A box lives for
        // one frame's row source, so what the closure holds goes with it.
        if cached == nil {
            let rendered = thunk!(gradientRamp?.placement(row: rowIndex), backgroundProminence, nil)
            cached = (paddedToMinimum(rendered.buffer), rendered.badge)
            separatorDecided = false
        }
        guard !separatorDecided, let decider = separatorDecider else { return }
        separatorDecided = true
        _separatorLine = decider.separatorLine(at: rowIndex, of: self)
        // A rule's line; a hairline is drawn along the top of the row below
        // and takes none.
        if separatorLine?.takesRow == true { cached!.buffer.appendVertically(FrameBuffer(lines: [""])) }
        // Then the gap before the next row, blank lines of the list's own.
        _gapBelow = decider.gapBelow(at: rowIndex, of: self)
        if _gapBelow > 0 {
            cached!.buffer.appendVertically(FrameBuffer(lines: Array(repeating: "", count: _gapBelow)))
        }
    }

    /// The row's rendered buffer, BORROWED rather than returned.
    ///
    /// The same trade ``FrameBuffer/lines`` makes and for a bigger reason: this
    /// used to read `resolved.buffer`, and `resolved` returned the whole
    /// `(buffer, badge)` pair by value — so every read of one row's buffer
    /// copied a `FrameBuffer` (six arrays retained and released) and then threw
    /// the badge away. A `List` frame reads it several times per drawn row, and
    /// `outlined init with copy of (buffer:badge:)` was 1.7% of a `megalist`
    /// frame with nothing else to show for it.
    ///
    /// `@inlinable` because TUILists reads it (module split): a reader
    /// that cannot see the body calls the read coroutine, which allocates its
    /// frame on the heap and copies the buffer into it, where an inlined read
    /// borrows ``cached`` in place (see there for why that property may be
    /// `@usableFromInline`).
    @inlinable
    package var buffer: FrameBuffer {
        _read {
            resolveIfNeeded()
            yield cached!.buffer
        }
    }

    /// Has the row drawn as `transform` makes its render: a row an animated
    /// change put in, fading in (`WindowedRowFade`). Until the render is
    /// dropped, which a change of ``backgroundProminence`` does, so the list
    /// asks it after the prominences are settled.
    package func transformRender(_ transform: (FrameBuffer) -> FrameBuffer) {
        resolveIfNeeded()
        cached!.buffer = transform(cached!.buffer)
    }

    /// The row's badge, rendering the row first if need be. `@inlinable`
    /// for TUILists, as ``buffer`` is.
    @inlinable
    package var badge: BadgeValue? {
        resolveIfNeeded()
        return cached!.badge?.value
    }

    // Decisions B72: a row's badge prominence.
    /// The prominence written around the row's badge, inside the row — `nil`
    /// where none is, so the list's own applies. Renders the
    /// row first if need be, as ``badge`` does.
    package var badgeProminence: BadgeProminence? {
        resolveIfNeeded()
        return cached!.badge?.prominence
    }

    // Stress `app-shapes/mail-client`, 2026-11-29: 2.8% of the frame.
    /// The row's badge and the prominence written around it, rendering the row
    /// only if there is no other way to ask — as ``widthWithoutRendering``
    /// answers the width. The render's own badge is read off the same view
    /// (`ListRowBadge.extract(from:)`, `ListRowBadge.extract(fromRow:)`), so the answer is the one
    /// ``badge`` and ``badgeProminence`` would give.
    ///
    /// For a list hugging its rows, which asks every row it holds on every
    /// frame its width is not kept: through ``badge`` a row that could carry
    /// one was drawn whole to be asked, where every other row is measured.
    /// That was 2.8% of a mail client's frame in a stress test, its sidebar's
    /// five badged mailboxes drawn to be asked.
    package var badgeWithoutRendering: ListRowBadge? {
        if let cached { return cached.badge }
        if let probeBadge { return probeBadge() }
        resolveIfNeeded()
        return cached!.badge
    }

    /// The row's buffer without the lines its separator and the gap after it
    /// are drawn on (``groundLines``): the row lifted out of the list — a
    /// drag's floating copy — where there is no row below it to separate it
    /// from, and a blank line under each row of a carried block read as a gap
    /// in it.
    package var bufferWithoutSeparator: FrameBuffer {
        var drawn = buffer
        let ground = min(groundLines, drawn.lines.count)
        if ground > 0 { drawn.lines.removeLast(ground) }
        return drawn
    }

    /// The row's height, for a list that wants nothing else of the row: the
    /// height of ``buffer``, without the row drawn at a height of its own.
    ///
    /// What a list asks the rows it draws for its scroll bar's extent, most of
    /// them out of sight. A row is drawn in the height the list offers, and
    /// one that drawing cut is measured and drawn again at its own height
    /// (`ListRowOwnHeight.drawing`): the second drawing is the row as the
    /// screen shows it, and tells a height the measure gave already. Asked
    /// here, the row is drawn once, as every row was before rows took their
    /// own height, and a cut one answers with what it measured.
    ///
    /// That cut drawing is not kept: a later read of ``buffer`` draws the row
    /// whole. Any other row's drawing is the row as it is, and is kept as
    /// ``buffer`` keeps it.
    package var heightAlone: Int {
        if cached != nil { return buffer.height }
        if let heightFoundAlone { return heightFoundAlone }
        guard let thunk else { return buffer.height }
        let answer = RowHeightAlone()
        let rendered = thunk(gradientRamp?.placement(row: rowIndex), backgroundProminence, answer)
        guard let own = answer.lines else {
            cached = (paddedToMinimum(rendered.buffer), rendered.badge)
            separatorDecided = false
            return buffer.height
        }
        // As ``resolveIfNeeded()`` makes the buffer: the least height, a
        // rule's line, then the gap. The cut drawing reported the row's
        // separator, as the whole one would.
        var height = max(minimumHeight, own)
        if let decider = separatorDecider {
            if decider.separatorLine(at: rowIndex, of: self)?.takesRow == true { height += 1 }
            height += decider.gapBelow(at: rowIndex, of: self)
        }
        heightFoundAlone = height
        return height
    }

    /// The row's height, rendering it only if there is no other way to ask.
    package var heightWithoutRendering: Int {
        // Through ``buffer``, not `cached`, so a separator not yet decided is.
        if cached != nil { return buffer.height }
        // The gap is known before the row renders; the separator is not.
        if let measureSize {
            return max(minimumHeight, measureSize().size.height)
                + (separatorDecider?.gapBelow(at: rowIndex, of: self) ?? 0)
        }
        return buffer.height
    }

    /// The width the row's buffer would have, without rendering it — or `nil`
    /// when only the render can say (chrome, which has already rendered and
    /// answers through ``buffer`` for nothing).
    ///
    /// Read as the render would have filled it: a row flexible in width
    /// renders filled to the width it was offered, and a row wider than that
    /// is clamped to it, so this is `buffer.width` by construction rather than
    /// by coincidence — `ListTests` pins the hug to the widest of every row.
    package var widthWithoutRendering: Int? {
        if let cached { return cached.buffer.width }
        guard let measureSize else { return nil }
        let measured = measureSize()
        return measured.size.isWidthFlexible
            ? measured.availableWidth
            : min(measured.size.width, measured.availableWidth)
    }
}

/// Where a list row's render says how tall the row is, for a list that drew
/// it only to learn that (``LazyListRowContent/heightAlone``).
///
/// A class, so that the render can answer through the closures it draws by,
/// and made only for a row asked so. Another module's render hands it on and
/// reads nothing of it, so what it holds is this module's alone.
@MainActor
package final class RowHeightAlone {
    /// The row's own height, in lines, where the drawing handed back is not
    /// the row as the screen would show it: it was cut to the list's height
    /// and not drawn again. `nil` where the drawing is the row whole, and its
    /// height the row's.
    var lines: Int?
}

/// What a list row's view is drawn as a measure for
/// (``LazyListRowContent/measureProbe``).
package enum RowMeasurePurpose {
    /// To report what the row refuses to its list.
    case refusals

    /// To read the text a list's Copy puts on the clipboard
    /// (``LazyListRowContent/copiedText``). An outline's row draws its label
    /// alone, as a table's copy leaves out its tree's triangle and indent.
    case copy
}
