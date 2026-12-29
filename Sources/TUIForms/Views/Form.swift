//  🖥️ TUI — A Terminal UI framework for Swift
//  Form.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation

// MARK: - Form

// Probe for where a grouped form puts a bare button: Tools/SwiftUIProbes/Form rows.
/// A container that lays out labelled controls in a consistent, aligned form.
///
/// Mirrors SwiftUI's `Form`. Choose the layout with ``View/formStyle(_:)``:
///
/// - ``FormStyle/columns`` (and ``FormStyle/automatic``, the default) — the
///   classic macOS layout: field labels right-aligned to a shared pillar, controls
///   left-aligned in the column after it, push buttons in that column too, section
///   headers bold and right-aligned to the pillar, sections separated by a blank
///   line. Where the labels and the controls do not fit side by side, the
///   pillar gives way, to what the widest control leaves but never less than
///   half the width, and the labels wrap in it.
/// - ``FormStyle/grouped`` — each ``Section`` drawn as a bordered group, and
///   each field row spread across it as SwiftUI's are: the label at the leading
///   edge, a fixed value at the trailing edge, a field or a slider from 45% of
///   the row, and a toggle's checkbox at the trailing edge, its label leading.
///   A grouped form is a scroll view, as SwiftUI's is on macOS: it scrolls by
///   the wheel and by the paging keys the focused control leaves, and scrolls a
///   control the focus moves to into view. Past 256 rows together in its
///   sections' loops, it builds only the sections on screen, and of a section
///   whose loop passes 256 rows only the rows on screen, as SwiftUI's
///   list-backed grouped form builds only the rows; so does a form whose
///   content is a loop of more than 256 rows. A columns form does not scroll,
///   as SwiftUI's does not; put it in a ``ScrollView`` to scroll it.
///
///   > Note: **Differs from SwiftUI** — a grouped form sizes its width to fit
///   > its widest section or row by default rather than filling all offered
///   > width (see <doc:DifferencesFromSwiftUI>). Pass
///   > ``FormStyle/grouped(fillsWidth:)`` with `true` for SwiftUI's full-width
///   > boxes.
///
/// Row kinds follow macOS conventions:
///
/// - **Field rows** — `LabeledContent("Name") { TextField(…) }`, value rows, and
///   a `TextField`, a `SecureField`, a `Picker` of any style, a `Slider`, a
///   `Stepper`, a `DatePicker` or a `ColorPicker` written bare: a right-aligned
///   field label — the control's own, for those seven — then the control. A
///   text field's title is then its label and no longer its placeholder: only
///   a prompt is, as in SwiftUI's form. In a grouped form the label leads the
///   row and the control trails it. A row whose label draws nothing —
///   `Slider(value:)`, `TextField("", text:)`, or a label that is an
///   `EmptyView` — has its control in the value column all the same.
/// - **Checkboxes / radios** — a `Toggle("Wi-Fi", isOn:)` or `RadioButtonGroup`
///   used directly (with its own label) sits in the control column, box first,
///   and the **whole control (box, gap, and label) is clickable** — so don't wrap
///   it in `LabeledContent` unless you want a separate field label to its left.
///   In a grouped form a `Toggle`'s label leads the row and its checkbox trails
///   it, as SwiftUI's does; there the box takes the click.
/// - **Buttons** — a `Button` written bare sits in the control column, where a
///   checkbox does, and in a grouped form at the row's leading edge, matching
///   SwiftUI.
///   ``View/formRowAlignment(_:)`` puts one elsewhere, a dialog's confirmation
///   button at the trailing edge with `.formRowAlignment(.trailing)`.
///
/// See <doc:TextInputAndForms> for a full guide to forms and input controls.
///
/// ```swift
/// Form {
///     Section("Profile") {
///         LabeledContent("Name") { TextField("", text: $name) }
///     }
///     Section("Notifications") {
///         Toggle("Push", isOn: $push)          // box-first, fully clickable
///         Button("Sign Out", role: .destructive) {}   // in the control column
///     }
/// }
/// ```
///
/// What the two styles draw for a "Profile" section holding a
/// `LabeledContent` and a "Notifications" section holding a `Toggle`, without
/// their colours:
///
/// ```text
/// .columns          .grouped
/// Profile           Profile
/// Name Ada          ╭────────────╮
///                   │  Name Ada  │
/// Notifications     ╰────────────╯
///      ■ Push
///                   Notifications
///                   ╭────────────╮
///                   │  Push   ■  │
///                   ╰────────────╯
/// ```
nonisolated public struct Form<Content: View>: View {
    let content: Content

    /// Creates a form with the given content.
    ///
    /// - Parameter content: A view builder producing the form's rows/sections.
    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    @MainActor public var body: some View {
        _FormScroller(content: _FormLayout(content: content))
            .paintingScrollContentBackground()
    }
}

// MARK: - Form Row Model

/// One form row, by kind — each laid out per macOS form conventions.
enum _FormRowKind {
    /// A field: right-aligned pillar label + a control/value left-aligned after it.
    case field(label: AnyView, content: AnyView)
    /// A self-labelled control (checkbox/radio): box-first, in the control column,
    /// with its own (clickable) label — or in a grouped form, where it has a
    /// label to move (`parts`), its label leading and the control trailing.
    case control(AnyView, parts: (label: AnyView, control: AnyView)?)
    /// A push button: in the control column (columns), at the row's leading
    /// edge (grouped).
    case button(AnyView)
    /// Anything else: a full-width row.
    case plain(AnyView)
}

/// A form row: its kind plus an optional explicit horizontal alignment from
/// ``View/formRowAlignment(_:)``, which overrides the kind's default
/// (e.g. a button's place in the control column).
struct _FormRow {
    var kind: _FormRowKind
    var alignment: HorizontalAlignment?
    /// The modifiers written on the row, put back around the row the form
    /// lays out — a `LabeledContent("Name") { … }.foregroundStyle(.red)` is a
    /// labelled row, red, as SwiftUI's form keeps it (see
    /// `_FormElement.elements(from:in:)`); `nil` for a row written bare.
    var rewrap: (@MainActor (AnyView) -> AnyView)?
    /// The cells the modifiers written on the row put before it — a leading
    /// padding — which a field row's label needs ahead of it in the label
    /// column: SwiftUI's form widens the column by them, the label staying in
    /// it (measured). Zero for a row written bare.
    var leadingInset = 0
    /// Whether the row's label is hidden by a `.labelsHidden()` written on the
    /// row: a field row then draws no label and takes no part in the label
    /// column, its value staying in the value column, as SwiftUI's form lays
    /// it out (measured). A form whose labels are all hidden has no label
    /// column at all (``_FormLayout``'s pillar).
    var hidesLabel = false
    /// The element of the loop the row was made by, when the loop's data can
    /// be compared — the row's key in the form's row memo, as a `ForEach`
    /// row's element is its key anywhere else (``_FormLoopRowKey``). `nil`
    /// for a row written out, or made by a loop over data that cannot be
    /// compared: drawn afresh each time, as before.
    var loopElement: (any Equatable)?
    /// The content-walk identity of a static row (not produced by a `ForEach`),
    /// which already encodes tuple slots, `if`/`else` branches, sections, and
    /// composite body descents. Used with `_FormWalkVersion` to memoise static
    /// rows when nothing the walk read changed.
    var staticPlace: ViewIdentity?

    /// The equatable key used to memoise this row in `_MemoizedRow`, or `nil`
    /// for a row inside a loop over non-`Equatable` elements.
    var memoElement: (any Equatable)? { loopElement ?? staticPlace }

    init(
        _ kind: _FormRowKind, alignment: HorizontalAlignment? = nil, hidesLabel: Bool = false,
        staticPlace: ViewIdentity? = nil
    ) {
        self.kind = kind
        self.alignment = alignment
        self.hidesLabel = hidesLabel
        self.staticPlace = staticPlace
    }
}

/// A grouped run of rows with an optional header/footer (from a ``Section``).
///
/// Its rows are elements so that an `if` among them keeps its place
/// (``_FormElement/group(_:branch:)``); a section nested in its content has
/// been flattened into its rows, so none of them is a section.
struct _FormSection {
    var header: AnyView?
    var footer: AnyView?
    var rows: [_FormElement]
    /// Whether the section is drawn open: `false` for a collapsible section
    /// that is collapsed, which draws its header (behind its disclosure
    /// triangle) and nothing else — no rows, and in a grouped form no box.
    var isOpen = true
    /// The loop the section's content is, its rows left unread (`rows`
    /// empty) to be read where drawn: a windowed grouped form's
    /// (`FormGroupedWindowing.swift`). `nil` for a section read whole.
    var loop: _FormSectionLoop?
}

/// A form row paired with its position, for iterating display-only rows
/// without the `ForEach(0..<count)` captured-data memo trap.
///
/// `ForEach(0..<count) { view(rows[index]) }` keys its per-row value memo on
/// the Int index while reading the row content from the captured array — so a
/// changed row served the frozen buffer built at that index the first time
/// (the documented hole `_MemoizedRow` warns framework views away from). This
/// wrapper is deliberately NOT Equatable, so the memo declines to wrap the
/// row at all: a Form rebuilds its rows from `content` every render pass, and
/// display-only rows want exactly that. A row a loop over comparable data made
/// is memoised inside, by its element and what the form's walk read
/// (``_FormRow/memoizedView(for:pillar:walk:)``), never by its position.
///
/// Identified by position, stable across frames, except for a loop's rows
/// (``_FormElement/group(_:branch:rowID:)`` with a `rowID`), which are
/// identified by their elements' ids, as a `ForEach`'s rows are anywhere else.
struct _IndexedFormRow: Identifiable {
    let id: _FormRowID
    /// Whether this is the first of the elements drawn beside each other.
    let isFirst: Bool
    let value: _FormElement
}

/// What a form draws one of its elements under: its place among the elements
/// written, or — for what a loop's row made — the loop's place, the id of the
/// row's element and which of the row's elements it is.
enum _FormRowID: Hashable {
    case position(Int)
    case element(slot: Int, id: AnyHashable, part: Int)
}

/// A form row's key spelled from its parts, not described: `p3` for the fourth
/// element written, `e2.0.` and the element's own key for the first element of
/// a loop's row. One-to-one, as a key must be: the two cases differ in their
/// first letter, and the slot and part are numbers, so the element's key,
/// whatever it holds, starts after the second dot. (Described, the enum was
/// printed by reflection, every row of every form, every pass: 13% of Stress
/// `session/settings`.)
extension _FormRowID: IdentityKeySpelling {
    var identityKey: String {
        switch self {
        case .position(let slot): "p" + String(slot)
        case .element(let slot, let id, let part): "e" + String(slot) + "." + String(part) + "." + TUICore.identityKey(id)
        }
    }
}

extension _IndexedFormRow {
    /// `items` to draw side by side, a loop's rows spliced in among them in
    /// order, each under its element's id, the loop's other elements' places
    /// unmoved by how many rows it has. Spliced, not drawn in a stack of the
    /// loop's own: a stack in the form's column measured each row once more for
    /// every measure of the column (Stress `form-columns-tab@10n`, bodies +46%).
    static func rows(of items: [_FormElement]) -> [_IndexedFormRow] {
        var indexed: [_IndexedFormRow] = []
        indexed.reserveCapacity(items.count)
        func append(_ id: _FormRowID, _ element: _FormElement) {
            indexed.append(_IndexedFormRow(id: id, isFirst: indexed.isEmpty, value: element))
        }
        func appendLoopRow(_ row: _FormElement, slot: Int) {
            guard case .group(let parts, _, let rowID?) = row else { return }
            for (part, element) in parts.enumerated() { append(.element(slot: slot, id: rowID, part: part), element) }
        }
        for (slot, element) in items.enumerated() {
            switch element {
            case .group(let rows, nil, nil) where !rows.isEmpty && rows.allSatisfy(\.isLoopRow):
                for row in rows { appendLoopRow(row, slot: slot) }
            case _ where element.isLoopRow:
                appendLoopRow(element, slot: slot)
            default:
                append(.position(slot), element)
            }
        }
        return indexed
    }
}

extension _FormElement {
    /// Whether this is the elements of one row of a loop.
    fileprivate var isLoopRow: Bool {
        if case .group(_, _, .some) = self { return true }
        return false
    }
}

/// A form element: a bare row, a section of rows, or the elements an `if`, an
/// `if`/`else` or a loop holds.
enum _FormElement {
    case row(_FormRow)
    case section(_FormSection)
    // CTRLS-1: a loop's rows were flattened and drawn by position, so the focus left a button after the loop.
    /// The elements of an `if` (none while its condition is false), of one
    /// arm of an `if`/`else`, or of a `ForEach`, drawn in ONE place among the
    /// form's elements, so the ones after it keep theirs — a form's rows are
    /// identified by position — and drawn under `branch`, so the two arms of
    /// an `if`/`else` keep their state apart, as their views do anywhere else.
    ///
    /// A loop's row is one too, with the id of the element it was made from
    /// as its `rowID`, under which its elements are drawn, spliced among the
    /// elements beside the loop (`_IndexedFormRow.rows`): the
    /// drawn controls' state — a field's caret, a `DisclosureGroup`'s
    /// expansion, the focus — follows the element, as it does in a `VStack`'s
    /// `ForEach`. Flattened into the form's elements and drawn by position, as
    /// they were, a removed element left its state to the row that took its
    /// place, and every element added moved a button after the loop to a new
    /// identity, whose focus id was new, so the focus left it.
    case group([Self], branch: String?, rowID: AnyHashable? = nil)
}

/// A control a ``Form`` lays out as a push button. Conformed by ``Button``.
protocol FormButtonRow {}
@MainActor extension Button: FormButtonRow {}

// MARK: - Per-row alignment override

extension View {
    /// Overrides a row's horizontal alignment within a ``Form``'s **columns**
    /// layout, taking precedence over the kind's default (e.g. left-align a
    /// `Button` that would otherwise sit in the control column). Outside a columns form it
    /// has no effect.
    ///
    /// ```swift
    /// Form {
    ///     Button("Done") { … }.formRowAlignment(.trailing)  // at the trailing edge
    /// }
    /// ```
    ///
    /// - Parameter alignment: The horizontal alignment for the row within the
    ///   form's content width.
    /// - Returns: A view whose form row uses the given alignment.
    nonisolated public func formRowAlignment(_ alignment: HorizontalAlignment) -> some View {
        _FormRowAlignmentModifier(content: self, alignment: alignment)
    }
}

/// Carries a ``View/formRowAlignment(_:)`` override; transparent
/// outside a form (it just renders its content).
nonisolated struct _FormRowAlignmentModifier<Content: View>: View {
    let content: Content
    let alignment: HorizontalAlignment
    @MainActor var body: some View { content }
}

/// A view carrying a per-row alignment override the form applies during extraction.
@MainActor
protocol FormRowAligning {
    var formRowAlignmentValue: HorizontalAlignment { get }
    /// The elements of the view this override is on, read where the form's
    /// walk is (`walk` — see ``_FormElement/elements(from:in:)``).
    func formRowInnerElements(in walk: RenderContext) -> [_FormElement]
}

@MainActor extension _FormRowAlignmentModifier: FormRowAligning {
    var formRowAlignmentValue: HorizontalAlignment { alignment }
    func formRowInnerElements(in walk: RenderContext) -> [_FormElement] { _FormElement.elements(from: content, in: walk) }
}

// MARK: - Row view builder

extension _FormRow {
    /// Where the control column begins: one cell past the label pillar (the ~6pt
    /// label/control gap), or column 0 when there are no field labels.
    private static func controlIndent(pillar: Int) -> Int { pillar == 0 ? 0 : pillar + 1 }

    /// One row's natural per-kind layout, before any explicit alignment override:
    /// a field puts a right-aligned label in the pillar then its content; a
    /// checkbox/radio control is indented to the control column; a button and a plain
    /// row render at their natural width.
    @MainActor @ViewBuilder
    fileprivate func baseView(pillar: Int) -> some View {
        switch kind {
        case .field(let label, let content):
            _FormFieldRow(
                label: label, content: content, pillar: pillar, leadingInset: leadingInset,
                hidesLabel: hidesLabel)
        case .control(let view, let parts):
            _FormControlRowView(view: view, parts: parts, indent: Self.controlIndent(pillar: pillar))
        case .button(let view):
            view
        case .plain(let view):
            view
        }
    }
}

/// A self-labelled control's row: in the control column, box first — or in a
/// grouped form, its label at the leading edge and the control at the
/// trailing one, as a `LabeledContent`'s row is laid out there
/// (`_GroupedLabeledRow`), the way SwiftUI's grouped form lays out a toggle.
private struct _FormControlRowView: View {
    let view: AnyView
    let parts: (label: AnyView, control: AnyView)?
    let indent: Int
    @Environment(\.labeledContentPlacement) private var placement

    var body: some View {
        if placement == .groupedFormRow, let parts {
            _GroupedLabeledRow(label: parts.label, content: parts.control)
        } else {
            view.padding(.leading, indent)
        }
    }
}

extension _FormRow {
    /// A row's natural layout (``_FormRow/baseView(pillar:)``) inside the modifiers
    /// that were written on it (``_FormRow/rewrap``) — and, for a row a loop over
    /// comparable data made, inside the form's row memo (``_FormRow/memoizedView(for:pillar:walk:)``),
    /// so a row whose element, label column and walk are as they were is served
    /// rather than run and measured again.
    ///
    /// A row of each kind keeps the arm it had: a memoised row is erased as a
    /// rewrapped one is, so the plain arm, and every row written out, draws at
    /// the identity and through the views it always did.
    @MainActor @ViewBuilder
    func rewrappedView(pillar: Int, walk: _FormWalkVersion?) -> some View {
        if rewrap != nil || (walk != nil && memoElement != nil) {
            erasedView(pillar: pillar, walk: walk)
        } else {
            baseView(pillar: pillar)
        }
    }

    /// ``_FormRow/rewrappedView(pillar:walk:)``'s erased arm: the row in its memo,
    /// or, for a row no loop or static place keys, inside its modifiers.
    @MainActor
    private func erasedView(pillar: Int, walk: _FormWalkVersion?) -> AnyView {
        if let walk, let element = memoElement {
            return memoizedView(for: element, pillar: pillar, walk: walk)
        }
        return unmemoizedView(pillar: pillar)
    }

    /// A row's natural layout inside the modifiers written on it, drawn afresh.
    @MainActor
    func unmemoizedView(pillar: Int) -> AnyView {
        let base = AnyView(baseView(pillar: pillar))
        return rewrap?(base) ?? base
    }

    /// Builds one row's view. An explicit ``View/formRowAlignment(_:)``
    /// frames the row to `contentWidth` at that alignment; otherwise every kind keeps
    /// its natural width, a button in the control column where `inControlColumn`
    /// (columns), as SwiftUI's columns form puts one (measured: a bare button starts
    /// where a checkbox does), and at the row's leading edge where not (grouped).
    /// `contentWidth` is 0 while the form measures its rows.
    @MainActor @ViewBuilder
    fileprivate func columnsView(
        pillar: Int, contentWidth: Int, walk: _FormWalkVersion?, inControlColumn: Bool = true
    ) -> some View {
        let base = rewrappedView(pillar: pillar, walk: walk)
        if contentWidth > 0, let alignment = self.alignment {
            base.frame(width: contentWidth, alignment: Alignment(horizontal: alignment, vertical: .center))
        } else if inControlColumn, case .button = kind {
            base.padding(.leading, Self.controlIndent(pillar: pillar))
        } else {
            base
        }
    }
}

extension _FormSection {
    /// A bold section header right-aligned to the pillar (left-aligned when there are
    /// no field labels). There is no direct AppKit analogue for a header in a columns
    /// form, so it is aligned with the field labels.
    ///
    /// At LEAST the pillar, not exactly it: the pillar is the field labels' width, and
    /// a header is not a field label. Framed to exactly the pillar, a header wider than
    /// every label was cut — "Measurements" over a column sized by "Page height" drew
    /// as "Measuremen…". Wider, it simply runs on past the column's edge, on a line of
    /// its own.
    @MainActor @ViewBuilder
    fileprivate static func headerView(_ header: AnyView, pillar: Int) -> some View {
        if pillar > 0 {
            header.bold().frame(minWidth: pillar, alignment: .trailing)
        } else {
            header.bold()
        }
    }
}

extension _FormElement {
    /// Columns layout for one element: rows pillar-aligned; a section renders a
    /// leading blank line (except the first), its bold right-aligned header, its
    /// rows, then its footer — all to one pillar.
    @MainActor @ViewBuilder
    func columnsView(pillar: Int, contentWidth: Int, walk: _FormWalkVersion?, isFirst: Bool) -> some View {
        switch self {
        case .row(let row):
            row.columnsView(pillar: pillar, contentWidth: contentWidth, walk: walk)
        case .section(let section):
            VStack(alignment: .leading, spacing: 0) {
                if !isFirst { Text("") }  // blank line between sections
                if let header = section.header { _FormSection.headerView(header, pillar: pillar) }
                ForEach(_IndexedFormRow.rows(of: section.rows)) { row in
                    row.value.columnsSectionRowView(pillar: pillar, contentWidth: contentWidth, walk: walk)
                }
                if let footer = section.footer { footer }
            }
        case .group(let elements, let branch, _):
            Self.groupView(branch: branch, spacing: 0) {
                ForEach(_IndexedFormRow.rows(of: elements)) { entry in
                    entry.value.columnsView(
                        pillar: pillar, contentWidth: contentWidth, walk: walk,
                        isFirst: isFirst && entry.isFirst)
                }
            }
        }
    }

    /// One element of a columns section: a row, or an `if`'s rows (a section's
    /// rows hold no section).
    @MainActor @ViewBuilder
    private func columnsSectionRowView(pillar: Int, contentWidth: Int, walk: _FormWalkVersion?) -> some View {
        switch self {
        case .row(let row):
            row.columnsView(pillar: pillar, contentWidth: contentWidth, walk: walk)
        case .group(let elements, let branch, _):
            Self.groupView(branch: branch, spacing: 0) {
                ForEach(_IndexedFormRow.rows(of: elements)) { entry in
                    entry.value.columnsSectionRowView(pillar: pillar, contentWidth: contentWidth, walk: walk)
                }
            }
        case .section:
            EmptyView()
        }
    }

    /// The elements of an `if` or of an arm of an `if`/`else`
    /// (``_FormElement/group(_:branch:)``), stacked `spacing` apart as the form
    /// stacks its elements, under the arm's branch. Erased, as the element views
    /// that call it are what it draws. TUIFoundation identifies and erases the
    /// stack (`erasedID(_:)`): `id(_:)`'s result names a type only it can see, which
    /// this module would look up at run time on every call (CONTRIBUTING.md,
    /// "Crossing a module boundary").
    @MainActor
    static func groupView(branch: String?, spacing: Int, @ViewBuilder _ elements: () -> some View) -> AnyView {
        let stack = VStack(alignment: .leading, spacing: spacing, content: elements)
        guard let branch else { return AnyView(stack) }
        return stack.erasedID(branch)
    }
}

extension _FormSection {
    // WINDOWED-FOCUS: the clamp from the old width of 4 kept Tab from bringing an off-screen row into view.
    /// The cells a grouped form's section box adds to its rows' width: each side,
    /// a cell of padding (`.padding(.horizontal, 1)`), the chrome's blank cell
    /// inside the line (`erasedBorder`, `bordered(…, insetsContent: true)`) and
    /// the line. A form that fills its width frames its rows to the width less
    /// these, so each box is as wide as the form.
    ///
    /// It was 4, which left out the chrome's blank cells: every box's rows were
    /// framed two cells wider than the box offered them, and cut back to it. The
    /// cut showed nothing, but it is a clamp, and a clamp drops the regions a
    /// windowed section's lazy stack carries outside its lines for the focused
    /// row off screen (`FrameBuffer.clamped(toWidth:height:)`): so Tab, after the
    /// wheel had taken the focus off screen, moved the focus down a long section
    /// without bringing the row into view.
    static let groupedChromeWidth = 6
}

extension _FormRow {
    /// Whether this row stretches across a grouped form's width when standing bare
    /// (outside a `Section`): fields and self-labelled controls with separated
    /// label/control parts fill whatever width they are offered, whereas buttons and
    /// plain rows (including stateful disclosures) size to their own content.
    fileprivate var spreadsAcrossGroupedForm: Bool {
        switch kind {
        case .field:
            return true
        case .control(_, let parts):
            return parts != nil
        case .button, .plain:
            return false
        }
    }
}

extension _FormElement {
    /// Grouped layout for one element: a section is a bordered box (its title bold
    /// above it); a bare row renders as-is. Every section box is framed to the same
    /// `contentWidth` (the form's widest row, or the width it fills) so the boxes'
    /// right borders line up vertically, and a button sits at its row's leading edge, as SwiftUI's
    /// grouped form puts one (measured).
    @MainActor @ViewBuilder
    func groupedView(pillar: Int, contentWidth: Int, walk: _FormWalkVersion?, bareWidth: Int? = nil) -> some View {
        switch self {
        case .row(let row):
            let built = row.columnsView(pillar: pillar, contentWidth: contentWidth, walk: walk, inControlColumn: false)
            if let bareWidth {
                if row.spreadsAcrossGroupedForm {
                    built.frame(width: bareWidth, alignment: .leading)
                } else {
                    built.frame(minWidth: bareWidth, alignment: .leading)
                }
            } else {
                built
            }
        case .section(let section):
            VStack(alignment: .leading, spacing: 0) {
                if let header = section.header { header.bold() }
                if section.isOpen {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(_IndexedFormRow.rows(of: section.rows)) { row in
                            row.value.groupedSectionRowView(pillar: pillar, walk: walk)
                        }
                    }
                    .frame(width: contentWidth, alignment: .leading)
                    .padding(.horizontal, 1)
                    // Bordered, and erased, by TUIFoundation: `border()`'s
                    // result names a type only it can see (`_FormElement.groupView`). The
                    // windowed form draws its sections' boxes alike
                    // (`_FormSection.windowedGroupedView`). Erasing
                    // costs this box's static member count nothing: the footer
                    // beside it is an `AnyView` already.
                    .erasedBorder()
                    .frame(width: contentWidth > 0 ? contentWidth + _FormSection.groupedChromeWidth : nil, alignment: .leading)
                    if let footer = section.footer { footer }
                }
            }
        case .group(let elements, let branch, _):
            Self.groupView(branch: branch, spacing: 1) {
                ForEach(_IndexedFormRow.rows(of: elements)) { entry in
                    entry.value.groupedView(
                        pillar: pillar, contentWidth: contentWidth, walk: walk, bareWidth: bareWidth)
                }
            }
        }
    }

    /// One element inside a grouped section's box: a row, or an `if`'s rows
    /// (a section's rows hold no section).
    @MainActor @ViewBuilder
    func groupedSectionRowView(pillar: Int, walk: _FormWalkVersion?) -> some View {
        switch self {
        case .row(let row):
            row.groupedView(pillar: pillar, walk: walk)
        case .group(let elements, let branch, _):
            Self.groupView(branch: branch, spacing: 0) {
                ForEach(_IndexedFormRow.rows(of: elements)) { entry in
                    entry.value.groupedSectionRowView(pillar: pillar, walk: walk)
                }
            }
        case .section:
            EmptyView()
        }
    }
}

extension _FormRow {
    /// One row inside a grouped section's box, at its natural per-kind layout: a
    /// button at the row's leading edge, as SwiftUI's grouped form puts one
    /// (measured).
    @MainActor @ViewBuilder
    fileprivate func groupedView(pillar: Int, walk: _FormWalkVersion?) -> some View {
        rewrappedView(pillar: pillar, walk: walk)
    }
}

// MARK: - Internal Core View

/// Renders a ``Form`` per the active ``FormStyle``. Built-in styles
/// (columns/grouped/automatic) are laid out here directly — they need the form's
/// concrete content type to extract its rows, which the type-erased
/// ``FormStyleConfiguration`` can't carry — while a custom style is dispatched
/// through its ``FormStyle/makeBody(configuration:)``.
struct _FormLayout<Content: View>: View, Renderable, Layoutable {
    let content: Content

    var body: Never {
        fatalError("_FormLayout renders via Renderable")
    }

    // Profile: Instruments, release, 2026-09-22 (app-shapes/settings-form).
    /// Measures the column it is about to build, rather than BUILDING it.
    ///
    /// This was `MeasureWalk.measureFixedByRendering(self, …)`, which renders the whole form
    /// to report its size — so a form was assembled twice per frame, and each
    /// assembly is two measure walks over every row (the pillar and the content
    /// width) plus a render of the composed column. On the
    /// `app-shapes/settings-form` scenario — sixty bound controls, the shape of
    /// an ordinary preferences window — `MeasureWalk.measureFixedByRendering` was 81% of
    /// the frame and `_FormLayout.sizeThatFits` alone was 73.6% (Instruments,
    /// release).
    ///
    /// Still `.fixed`, exactly as before: a form hugs its content on both axes,
    /// and the column it composes is the content. What changed is that the
    /// column is measured instead of drawn.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        var measureContext = context
        measureContext.isMeasuring = true
        measureContext.hasExplicitWidth = false
        if let width = proposal.width { measureContext.availableWidth = width }
        if let height = proposal.height { measureContext.availableHeight = height }
        let groupedFills = (context.environment.formStyle as? GroupedFormStyle)?.fillsWidth == true
        guard let composed = composedColumn(
            context: measureContext, fillsWidth: groupedFills && proposal.width != nil)
        else {
            // A custom style renders itself through `makeBuffer`, and there is
            // nothing structural here to measure.
            return MeasureWalk.measureFixedByRendering(self, proposal: proposal, context: context)
        }
        let size = measureChild(composed, proposal: proposal, context: measureContext)
        return ViewSize.fixed(size.width, size.height)
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let groupedFills = (context.environment.formStyle as? GroupedFormStyle)?.fillsWidth == true
        guard let composed = composedColumn(context: context, fillsWidth: groupedFills) else {
            // Custom style: hand it the (type-erased) content to render itself.
            // The body sees the style outside this one, so a `Form(configuration)`
            // in it lays the form out as that style would.
            var bodyContext = context
            bodyContext.environment.formStyleChain = context.environment.formStyleChain.inside
            return context.environment.formStyle.makeBuffer(
                configuration: FormStyleConfiguration(content: AnyView(content)), context: bodyContext)
        }
        return TUIView.renderToBuffer(composed, context: context)
    }

    /// The column this form is, for whichever built-in style is in force, or
    /// `nil` for a custom style (which builds its own buffer and has no column).
    ///
    /// One function so the measure and the render cannot compose different
    /// trees — the pillar and the content width are derived here, and both
    /// callers get the same answer for the same context.
    private func composedColumn(context: RenderContext, fillsWidth: Bool) -> AnyView? {
        let style = context.environment.formStyle
        let grouped: Bool
        if style is GroupedFormStyle {
            grouped = true
        } else if style is ColumnsFormStyle || style is AutomaticFormStyle {
            grouped = false
        } else {
            return nil
        }
        // A long loop's columns, in scroll content, build only the rows on
        // screen (`FormColumnsWindowing.swift`).
        if !grouped, let windowed = windowedColumns(context: context) { return windowed }
        // And a grouped form's long loop of rows (`FormGroupedWindowing.swift`).
        if grouped, let windowed = windowedGroupedLoop(context: context, fillsWidth: fillsWidth) { return windowed }

        // Read and measured once a pass at this place and width, and the same
        // column handed to every measure and the draw: each asks for it.
        let read = { grouped ? readGroupedComposition(context: context) : readComposition(context: context) }
        let composition = context.renderCache?.composedOncePerPass(for: self, context: context, read) ?? read()
        // A grouped form fills the width it is laid out at, being a scroll
        // view, and its sections span it, as SwiftUI's do: each box is its
        // rows' width and its chrome (`_FormSection.groupedChromeWidth`). Asked for its
        // ideal width it hugs its widest row, so a parent that sizes to fit
        // lays it out at that.
        let fills = grouped && fillsWidth
        // A windowed grouped form's column is drawn at this form's identity,
        // so it is filed as placing its rows before any is measured
        // (`RenderContext.fileWindowedGroupedColumn`).
        let windowed = grouped && composition.holdsSectionLoop
        if windowed, composition.holdsLongSectionLoop { context.fileWindowedGroupedColumn() }
        if let column = composition.columns[fills] { return column }
        let elements = composition.elements
        let pillar = composition.pillar
        let walk = composition.walk
        var contentWidth = composition.contentWidth
        let bareWidth: Int?
        if grouped {
            if fills {
                contentWidth = max(contentWidth, context.availableWidth - _FormSection.groupedChromeWidth)
                bareWidth = nil
            } else {
                let maxBare = max(0, context.availableWidth)
                let maxSection = max(0, context.availableWidth - _FormSection.groupedChromeWidth)
                bareWidth = contentWidth > 0 ? min(contentWidth, maxBare) : nil
                contentWidth =
                    elements.contains(where: \.holdsSection)
                    ? min(contentWidth, maxSection) : min(contentWidth, maxBare)
            }
        } else {
            bareWidth = nil
        }

        // A windowed grouped form's sections are a lazy stack's rows too, so
        // the sections off screen are not drawn (`FormGroupedWindowing.swift`).
        if windowed {
            let column = _FormElement.windowedGroupedColumn(
                elements, pillar: pillar, contentWidth: contentWidth, bareWidth: bareWidth)
            composition.columns[fills] = column
            return column
        }
        let column = VStack(alignment: .leading, spacing: grouped ? 1 : 0) {
            ForEach(_IndexedFormRow.rows(of: elements)) { entry in
                if grouped {
                    entry.value.groupedView(
                        pillar: pillar, contentWidth: contentWidth, walk: walk,
                        bareWidth: bareWidth)
                } else {
                    entry.value.columnsView(
                        pillar: pillar, contentWidth: contentWidth, walk: walk,
                        isFirst: entry.isFirst)
                }
            }
        }
        // A grouped form's labelled rows spread across it, its own and any
        // `LabeledContent` drawn in one (`_GroupedLabeledRow`). Its scroll
        // view, and the `contentMargins` that scroll view takes, are
        // `_FormScroller`'s, around this layout.
        let composed: AnyView
        if grouped {
            composed = AnyView(column.environment(\.labeledContentPlacement, .groupedFormRow))
        } else {
            composed = AnyView(column)
        }
        composition.columns[fills] = composed
        return composed
    }

    /// This form's rows read from its content where `context` is, and the
    /// label column and content width measured from them
    /// (``columnWidths(of:walk:context:)``), with the version of what the
    /// read read (``walkVersion(context:)``) that its rows are memoised under.
    private func readComposition(context: RenderContext) -> _FormComposition {
        let walk = walkVersion(context: context)
        let elements = _FormElement.elements(from: content, in: context.withChildIdentity(type: _FormContentWalk.self))
        let widths = columnWidths(of: elements, walk: walk, context: context)
        return _FormComposition(
            elements: elements, pillar: widths.pillar, contentWidth: widths.contentWidth, walk: walk)
    }

    /// The label column (``pillarWidth(of:context:)``) and the widest
    /// non-button row (``contentWidth(of:pillar:walk:context:)``) of `elements`:
    /// in columns the width a row with a `formRowAlignment` is framed to, in
    /// grouped the shared box width.
    func columnWidths(
        of elements: [_FormElement], walk: _FormWalkVersion?, context: RenderContext
    ) -> (pillar: Int, contentWidth: Int) {
        var pillar = pillarWidth(of: elements, context: context)
        var contentWidth = contentWidth(of: elements, pillar: pillar, walk: walk, context: context)
        // A row measures no wider than the width it is offered, so a form that
        // fills it may be one that does not fit. Only labels wider than half
        // the width are narrowed, so a form whose labels are not asks nothing
        // more of its rows (a field fills the width, so the second test alone
        // would be every such form, every frame).
        if pillar > (context.availableWidth - 1) / 2, contentWidth >= context.availableWidth {
            let narrowed = narrowedPillar(pillar, of: elements, within: context.availableWidth, context: context)
            if narrowed < pillar {
                pillar = narrowed
                contentWidth = self.contentWidth(of: elements, pillar: pillar, walk: walk, context: context)
            }
        }
        return (pillar, contentWidth)
    }

    /// The shared pillar: the widest field label across every row (sections
    /// included), so all field labels right-align to one column — each behind
    /// the leading padding written on its row, which widens the column as it
    /// does SwiftUI's (``_FormRow/leadingInset``).
    private func pillarWidth(of elements: [_FormElement], context: RenderContext) -> Int {
        // `.labelsHidden()` on a form takes the label COLUMN away, not just
        // the words in it: a pillar sized to labels nobody draws would indent
        // every control by the width of the longest invisible caption.
        guard !context.environment.controlLabelsAreHidden else { return 0 }
        return _FormRow.rows(of: elements).enumerated()
            .compactMap { ordinal, row -> Int? in
                guard case .field(let label, _) = row.kind, !row.hidesLabel else { return nil }
                return row.leadingInset
                    + measureChild(
                        label, proposal: ProposedViewSize(width: nil, height: nil),
                        context: Self.columnProbe(ordinal, .label, context: context)
                    ).width
            }
            .max() ?? 0
    }

    // HUNT-DEPTH (2026-12-05): probes at the form's own place flipped the erased type there.
    /// Where the form measures one row's label or control, or one element
    /// whole, for its columns, apart from where it draws it: a place of its
    /// own below the form's, by position. Measured at the form's own place,
    /// as they were, every row's erased label and control noted its type
    /// where the form's erased body notes its own, so each pass's probes and
    /// drawing flipped the type there and cleared what was kept below it.
    static func columnProbe(_ position: Int, _ part: _FormColumnProbe, context: RenderContext) -> RenderContext {
        context.withChildIdentity(type: _FormColumnProbe.self, index: position * 3 + part.rawValue)
    }

    /// The label column of a form too narrow for its labels and its controls
    /// side by side: what the widest control leaves, but never less than half
    /// the width, so the labels wrap in the column rather than the controls
    /// in theirs. Every row is laid out to it. Left to each row, a field's row
    /// squeezed its label and its value between them, and a checkbox was
    /// indented the whole label column, its title wrapped a letter or two to
    /// a line at the trailing edge.
    private func narrowedPillar(
        _ pillar: Int, of elements: [_FormElement], within width: Int, context: RenderContext
    ) -> Int {
        let controls = _FormRow.rows(of: elements).enumerated()
            .compactMap { ordinal, row -> Int? in
                let control: AnyView
                switch row.kind {
                case .field(_, let content): control = content
                case .control: control = AnyView(row.baseView(pillar: 0))
                case .button, .plain: return nil
                }
                return measureChild(
                    control, proposal: ProposedViewSize(width: nil, height: nil),
                    context: Self.columnProbe(ordinal, .control, context: context)
                ).width
            }
            .max() ?? 0
        let half: Int = (width - 1) / 2
        let left: Int = width - 1 - controls
        return max(0, min(pillar, max(half, left)))
    }

    /// The form's content width: the widest non-button row, which a row with a
    /// ``View/formRowAlignment(_:)`` is framed to.
    ///
    /// A row the form memoises is measured at a place of its own below the
    /// form's (``rowWidthContext(_:ordinal:place:walk:context:)``), so that its
    /// size is kept from one frame to the next as its picture is; any other
    /// row at the place of the first row of its shape (``_FormRowShape``).
    private func contentWidth(
        of elements: [_FormElement], pillar: Int, walk: _FormWalkVersion?, context: RenderContext
    ) -> Int {
        let grouped = context.environment.formStyle is GroupedFormStyle
        var probeBase = context
        if grouped { probeBase.environment.labeledContentPlacement = .groupedFormRow }
        var widest = 0
        var places: [_FormRowShape: Int] = [:]
        for (ordinal, row) in _FormRow.rows(of: elements).enumerated() {
            if !grouped, case .button = row.kind { continue }
            let place: Int
            if walk?.memoisesRows == true, row.loopElement != nil {
                place = ordinal
            } else {
                let shape = _FormRowShape(row)
                place = places[shape] ?? ordinal
                if place == ordinal { places[shape] = ordinal }
            }
            let size = measureChild(
                row.columnsView(pillar: pillar, contentWidth: 0, walk: walk, inControlColumn: !grouped),
                proposal: ProposedViewSize(width: nil, height: nil),
                context: rowWidthContext(row, ordinal: ordinal, place: place, walk: walk, context: probeBase))
            widest = max(widest, size.width)
        }
        return widest
    }
}

/// What a form measures a row's label or its control, or an element whole,
/// under while it finds its columns (`_FormLayout.columnProbe`).
enum _FormColumnProbe: Int {
    case label
    case control
    case element
}

// MARK: - A Field Row

/// A labelled row of a form: the label right-aligned in the form's label column,
/// then its content — or, under a custom ``LabeledContentStyle``, whatever that
/// style draws, which takes the row over as it does outside a form.
private struct _FormFieldRow: View {
    let label: AnyView
    let content: AnyView
    let pillar: Int
    /// The cells the modifiers written on the row put before it, which the
    /// label column already counts: the label's share of the pillar is what is
    /// left (``_FormRow/leadingInset``).
    let leadingInset: Int
    /// Whether `.labelsHidden()` written on the row hides its label
    /// (``_FormRow/hidesLabel``); a grouped row's label hides itself.
    let hidesLabel: Bool
    @Environment(\.labeledContentStyleChain) private var styles
    @Environment(\.labeledContentPlacement) private var placement

    /// The label and the control as one place the pointer finds the control
    /// (`_LabelledControlRow`), across the label column.
    var body: some View {
        _LabelledControlRow { row }
    }

    @ViewBuilder private var row: some View {
        if !styles.isRoot {
            _StyledLabeledContent(
                configuration: LabeledContentStyleConfiguration(label: label, content: content))
        } else if placement == .groupedFormRow {
            // A grouped form has no label column: each row spreads across.
            _GroupedLabeledRow(label: label, content: content)
        } else if pillar == 0 {
            // A pillar of zero means there is no label column: every label
            // measured empty, or `.labelsHidden()` withheld them all. The gap in
            // front of the content goes with the column — a form of hidden labels
            // should read as a column of controls, not a column of controls
            // indented by one for a label that is not there.
            content
        } else {
            // The label's share of the column is held by a clear cell beneath
            // it, not by the label's frame: a label that draws nothing — an
            // `EmptyView`, `Slider(value:)`'s, a false `if` — takes a frame
            // written on it away with it, as a modifier on nothing is nothing,
            // and the content closed up to the row's leading edge. SwiftUI's form puts
            // such a row's content in the value column, as it puts a row whose
            // label is hidden (measured, `Tools/SwiftUIProbes/Form
            // rows/unlabelled.out`).
            //
            // The gap is the cell's trailing padding, not the stack's spacing:
            // a column with no width left for the label — a row whose leading
            // padding fills it — would take the stack's spacing with it, and
            // its content would start a cell short of the others'.
            let width = max(0, pillar - leadingInset)
            HStack(spacing: 0) {
                ZStack(alignment: .trailing) {
                    Color.clear.frame(width: width, height: 1)
                    if !hidesLabel { label.frame(width: width, alignment: .trailing) }
                }
                .padding(.trailing, 1)
                content
            }
        }
    }
}

// MARK: - From a Configuration

extension Form where Content == FormStyleConfiguration.Content {
    /// Makes the form a form style configuration describes.
    ///
    /// Use it inside a ``FormStyle``'s ``FormStyle/makeBody(configuration:)``
    /// to lay the form out as the style outside the custom one would, and add
    /// to it.
    ///
    /// - Parameter configuration: What the style was given to draw.
    public init(_ configuration: FormStyleConfiguration) {
        self.init { configuration.content }
    }
}

// MARK: - Environment without reflection

extension _FormFieldRow: ResolvesOwnEnvironment {
    package func resolveOwnEnvironment(_ environment: EnvironmentValues) {
        _styles.resolveEnvironment(environment)
        _placement.resolveEnvironment(environment)
    }
}

// MARK: - Each Member of a Group

// Probe: Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/.
/// SwiftUI puts a modifier written on a group round each of its members, so
/// the container round the group still lays out, lists or lays out as form
/// rows each member, this modifier on each.
@MainActor extension _FormRowAlignmentModifier: ContentRewrapping {
    var wrappedContent: Content { content }

    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View {
        _FormRowAlignmentModifier<V>(content: view, alignment: alignment)
    }
}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension _FormRowAlignmentModifier: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _FormRowAlignmentModifier: GridRowProviding where Content: GridRowProviding {}
