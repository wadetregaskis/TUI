//  🖥️ TUI — A Terminal UI framework for Swift
//  FormContentExtraction.swift
//
//  How a `Form` reads its content as rows and sections: the walk its layout
//  lays out. Split out of `Form.swift`, which had passed the file-length
//  guideline.
//
//  Created by LAYERED.work
//  License: MIT

import TUICore
import TUIFoundation

// MARK: - Form Content Extraction

/// Views that can contribute rows/sections to a ``Form``.
///
/// Mirrors the ``ButtonProvider`` pattern ``AlertPanel`` uses: the form walks its
/// content tree through this protocol to recover the label/control structure it
/// needs for pillar alignment (a generic `Form<Content>` can't otherwise see
/// inside its opaque content).
@MainActor
protocol FormContentExtractor {
    /// This view's elements, read where the form's walk is (`walk` — see
    /// ``_FormElement/elements(from:in:)``).
    func extractFormElements(in walk: RenderContext) -> [_FormElement]
}

/// The identity step under a form at which its content walk starts: where a
/// view of the app's own the walk reads through binds its `@State`, apart from
/// the identities the form's rows draw at.
enum _FormContentWalk {}

extension _FormElement {
    /// Extracts the form elements of `view`: its own contribution if it is a
    /// ``FormContentExtractor``; otherwise a control row (checkbox/radio), a button
    /// row, a field row (a labelled control, ``FormFieldControl``), the elements of
    /// the body of a view of the app's own whose body is several views, a section
    /// or one row the form lays out, or a plain full-width row depending on its
    /// kind.
    ///
    /// `walk` is the form's context with an identity for the place the walk has
    /// reached: a step for each tuple slot, loop element, `if`/`else` arm and
    /// section content it has passed through, below a step of its own under the
    /// form (``_FormContentWalk``). It is where a view of the app's own read
    /// through has its body evaluated, so its `@State` is bound at an address of
    /// its own, the same every frame.
    @MainActor
    static func elements<V: View>(from view: V, in walk: RenderContext) -> [_FormElement] {
        // Every view the walk reads through — a `Group`, an `if`, an `AnyView`,
        // a section, a view of the app's own — asks the walk again for what it
        // holds, so a view nested in itself through any of them is read through
        // at every level, each a descent of this walk. So it stops where the
        // stack runs short, as `compositeMembers(context:)` stops: the view is
        // then the plain row below, drawn whole, and its own descent truncates
        // under the render's guard, which counts. Unguarded, a tree of a few
        // thousand levels in a form overflowed the stack — through views of the
        // app's own, or through a chain of `AnyView`s built at run time.
        guard StackGuard.hasHeadroomUncounted() else {
            StackGuard.noteReadThroughStop()
            return [.row(_FormRow(.plain(AnyView(view))))]
        }
        if let aligned = view as? FormRowAligning {
            let alignment = aligned.formRowAlignmentValue
            return aligned.formRowInnerElements(in: walk).map { $0.stamped(alignment: alignment) }
        }
        if let extractor = view as? FormContentExtractor {
            return extractor.extractFormElements(in: walk)
        }
        if let control = view as? FormControlRow {
            return [.row(_FormRow(.control(AnyView(view), parts: control.groupedFormRowParts), staticPlace: walk.identity))]
        }
        if view is FormButtonRow {
            return [.row(_FormRow(.button(AnyView(view)), staticPlace: walk.identity))]
        }
        if let control = view as? FormFieldControl, let parts = control.formFieldParts(in: walk.environment) {
            return [
                .row(
                    _FormRow(
                        .field(label: parts.label, content: parts.control),
                        hidesLabel: walk.environment.controlLabelsAreHidden, staticPlace: walk.identity))
            ]
        }
        if let row = _FormRow.rewrappedRow(view, in: walk) {
            return [.row(row)]
        }
        if let elements = rewrappedElements(view, in: walk) { return elements }
        // A view of the app's own whose body is several views, a loop, an `if` or
        // a section — what a stack takes apart (`compositeMembers(context:)`,
        // decisions D1S, B-D1S-6) — is read through its body, as SwiftUI's form
        // reads it (measured,
        // `Tools/SwiftUIProbes/Sections and subview counting/formcomposite.swift`: such a section and such
        // rows lay out as written bare, in both styles): `struct General: View { var
        // body: some View { Section("General") { … } } }` is a section of the
        // form, its `Toggle` in the control column. It was a plain row, drawn as
        // the section's parts since a section outside a `List` became its parts
        // (B16). So is one whose body is one row the form lays out — a labelled
        // control, a checkbox, a button, a `LabeledContent`, under modifiers or
        // not (`View.formReadsThroughBody(depth:)`): SwiftUI lays `struct ModeRow` whose
        // body is a `Picker` out as the picker written bare (measured,
        // `Tools/SwiftUIProbes/Form rows/appview.swift`). The body is evaluated as
        // a render evaluates it — `@State` bound here, `@Environment` resolved,
        // observed — and read one step in.
        if V.formReadsThroughBody(), walk.stateStorage != nil {
            // As a stack's members are (`compositeMembers(context:)`): what the
            // walk hands a class property's `@Environment`s is put back after the
            // content of the composite around the form, not after these rows.
            let body = RenderWalk.evaluateCompositeBody(of: view, context: walk)
            return elements(from: body, in: walk.withChildIdentity(type: V.Body.self))
        }
        return [.row(_FormRow(.plain(AnyView(view)), staticPlace: walk.identity))]
    }
}

extension _FormRow {
    /// The one row a modifier written on a form row wraps — a labelled row, a
    /// checkbox or a button, under any number of modifiers the form can put back
    /// around something else (``ContentRewrapping``, ``FormRowRewrapping``) — with
    /// the modifiers to put back around it as the form lays it out; `nil` for
    /// anything else, which stays a plain row drawn whole.
    ///
    /// SwiftUI's form keeps such a row in its place whatever is written on it
    /// (measured, `.foregroundStyle`, `.disabled`, `.font`, `.frame`, `.opacity`,
    /// `.offset`, `.tag`, `.padding`, `.background`, `.help`, `.id`, in both
    /// styles: the label stays in the label column and the modifier applies to the
    /// row; a leading padding widens the label column rather than moving the label
    /// out of it). Only a row the form classifies by its type is looked through: a
    /// view of the app's own is read through its body, which would be evaluated
    /// outside the modifiers' environment.
    @MainActor
    fileprivate static func rewrappedRow<V: View>(_ view: V, in walk: RenderContext) -> _FormRow? {
        if let wrapper = view as? any FormRowRewrapping {
            return row(inside: wrapper, in: walk)
        }
        if let wrapper = view as? any ContentRewrapping {
            return row(inside: wrapper, in: walk)
        }
        return nil
    }

    /// ``_FormRow/rewrappedRow(_:in:)`` for a modifier the form puts back as it is
    /// (``FormRowRewrapping``).
    @MainActor
    fileprivate static func row<W: FormRowRewrapping>(inside wrapper: W, in walk: RenderContext) -> _FormRow? {
        row(
            of: wrapper.formRowContent, in: walk.contentWalk(of: wrapper), leadingInset: wrapper.formRowLeadingInset,
            putBack: { wrapper.rewrappingFormRow($0) })
    }

    /// ``_FormRow/rewrappedRow(_:in:)`` for a modifier that is moved onto each member of a
    /// group (``ContentRewrapping``): it is put back the same way.
    @MainActor
    fileprivate static func row<W: ContentRewrapping>(inside wrapper: W, in walk: RenderContext) -> _FormRow? {
        row(of: wrapper.wrappedContent, in: walk.contentWalk(of: wrapper), leadingInset: 0, putBack: { wrapper.rewrapping($0) })
    }
}

extension RenderContext {
    /// The walk inside `wrapper`: the context it lays its content out in, where
    /// it states one (``SingleContentWrapper/wrappedContentContext(_:)``) — an
    /// environment write such as `.labelsHidden()` — so the row inside is read
    /// in the environment it is drawn in.
    @MainActor
    func contentWalk<W>(of wrapper: W) -> RenderContext {
        (wrapper as? any SingleContentWrapper)?.wrappedContentContext(self) ?? self
    }
}

extension _FormRow {
    /// The row `inner` is — itself under modifiers, or a labelled row, a checkbox
    /// or a button — with `putBack` around it, outside the modifiers already
    /// there; `nil` when `inner` is no such row.
    @MainActor
    fileprivate static func row<Inner: View>(
        of inner: Inner, in walk: RenderContext, leadingInset: Int,
        putBack: @escaping @MainActor (AnyView) -> any View
    ) -> _FormRow? {
        var row: _FormRow
        if let innerRow = rewrappedRow(inner, in: walk) {
            row = innerRow
        } else if inner is any FormLabeledRow || inner is FormControlRow || inner is FormButtonRow
            || inner is FormFieldControl
        {
            guard case .row(let innerRow) = _FormElement.elements(from: inner, in: walk).first else { return nil }
            row = innerRow
            // `.labelsHidden()` written on the row hides its label and takes it
            // out of the label column, as SwiftUI's form does (measured): the
            // value stays in the value column.
            row.hidesLabel = walk.environment.controlLabelsAreHidden
        } else {
            return nil
        }
        let innermost = row.rewrap
        row.rewrap = { view in AnyView(putBack(innermost?(view) ?? view)) }
        row.leadingInset += leadingInset
        return row
    }
}

/// A view the form lays out as one labelled row: a ``LabeledContent``.
protocol FormLabeledRow {}

@MainActor extension LabeledContent: FormLabeledRow {}

extension View {
    // Probe: Tools/SwiftUIProbes/Form rows/appview.swift.
    /// Whether the form reads through the body of a view of this type: a view of
    /// the app's own whose body is several views, a loop, an `if` or a section —
    /// what a stack takes apart — or whose body is one row the form lays out
    /// (``View/isFormRow(depth:)``): `struct NameRow: View { var body: some View {
    /// LabeledContent("Name") { TextField(…) } } }` is a labelled row of the form,
    /// its field in the control column, and `struct ModeRow` whose body is a
    /// `Picker("Mode", …)` a field row, as SwiftUI's form lays out the same rows
    /// written bare (measured with every control, nested two deep and under a
    /// modifier, in both styles). A body of
    /// any other one view is the view's own business, drawn as a row whole.
    fileprivate static func formReadsThroughBody(depth: Int = 0) -> Bool {
        if isCompositeHandingOverChildren { return true }
        guard Body.self != Never.self, !(self is any ChildViewProvider.Type), !(self is any Renderable.Type)
        else { return false }
        return Body.isFormRow(depth: depth)
    }

    /// Whether the form lays a view of this type out as one of its own rows, by
    /// its type alone: a view the form takes apart (``FormContentExtractor``), a
    /// labelled row, a checkbox or radio group, a button, a labelled control —
    /// or one of those under modifiers the form puts back around it
    /// (``FormRowRewrapping``, ``ContentRewrapping``), or as the body of another
    /// view of the app's own. Decided from the types, so a body is evaluated only
    /// where it is a row; a view nested in itself stops at `depth` 16, a plain row.
    fileprivate static func isFormRow(depth: Int) -> Bool {
        guard depth < 16 else { return false }
        if self is any FormContentExtractor.Type || self is any FormLabeledRow.Type || self is any FormControlRow.Type
            || self is any FormButtonRow.Type || self is any FormFieldControl.Type
        {
            return true
        }
        if self is any FormRowRewrapping.Type || self is any ContentRewrapping.Type,
            let wrapper = self as? any SingleContentWrapper.Type
        {
            return wrapper.wrappedContentIsFormRow(depth: depth + 1)
        }
        return formReadsThroughBody(depth: depth + 1)
    }
}

extension SingleContentWrapper {
    /// ``View/isFormRow(depth:)`` of what wrappers of this type wrap, the existential
    /// opened to reach it.
    fileprivate static func wrappedContentIsFormRow(depth: Int) -> Bool {
        WrappedContent.isFormRow(depth: depth)
    }
}

extension _FormElement {
    /// Stamps an explicit alignment onto an element's row(s), without clobbering an
    /// inner override already present (the innermost `formRowAlignment` wins).
    func stamped(alignment: HorizontalAlignment) -> _FormElement {
        func apply(_ row: _FormRow) -> _FormRow {
            var row = row
            if row.alignment == nil { row.alignment = alignment }
            return row
        }
        switch self {
        case .row(let row):
            return .row(apply(row))
        case .section(var section):
            section.rows = section.rows.map { $0.stamped(alignment: alignment) }
            if var loop = section.loop {
                if loop.alignment == nil { loop.alignment = alignment }
                loop.leading = loop.leading.map { $0.stamped(alignment: alignment) }
                loop.trailing = loop.trailing.map { $0.stamped(alignment: alignment) }
                section.loop = loop
            }
            return .section(section)
        case .group(let elements, let branch, let rowID):
            return .group(elements.map { $0.stamped(alignment: alignment) }, branch: branch, rowID: rowID)
        }
    }
}

extension _FormRow {
    /// Flattens elements to their rows (a section contributes its rows, an `if`
    /// the ones it holds).
    static func rows(of elements: [_FormElement]) -> [_FormRow] {
        elements.flatMap { element -> [_FormRow] in
            switch element {
            case .row(let row): return [row]
            case .section(let section): return rows(of: section.rows)
            case .group(let elements, _, _): return rows(of: elements)
            }
        }
    }
}

extension _FormElement {
    /// `elements` as a section's rows: a section among them — nested in the
    /// section's content — contributes its rows, and an `if` keeps its place.
    @MainActor static func sectionRows(of elements: [_FormElement]) -> [_FormElement] {
        elements.flatMap { element -> [_FormElement] in
            switch element {
            case .row: return [element]
            case .section(let section): return section.loop?.allRows() ?? section.rows
            case .group(let elements, let branch, let rowID):
                return [.group(sectionRows(of: elements), branch: branch, rowID: rowID)]
            }
        }
    }
}

@MainActor extension LabeledContent: FormContentExtractor {
    func extractFormElements(in walk: RenderContext) -> [_FormElement] {
        [
            .row(
                _FormRow(
                    .field(label: AnyView(label), content: AnyView(content)),
                    hidesLabel: walk.environment.controlLabelsAreHidden, staticPlace: walk.identity))
        ]
    }
}

// Probe: Tools/SwiftUIProbes/Sections and subview counting/form.swift.
/// A collapsible section's header is a `List`'s — behind a disclosure
/// triangle, one control the keyboard and a click toggle — and its rows and
/// footer are drawn only while it is expanded, as SwiftUI collapses a form's
/// section in either style (measured on macOS 15.8).
@MainActor extension Section: FormContentExtractor where Parent: View, Content: View, Footer: View {
    func extractFormElements(in walk: RenderContext) -> [_FormElement] {
        let header: AnyView? =
            Parent.self == EmptyView.self
            ? nil
            : isExpanded.map { AnyView(_SectionHeader(header: self.header, isExpanded: $0)) } ?? AnyView(self.header)
        let footer: AnyView? = (footer is EmptyView || !showsContent) ? nil : AnyView(footer)
        let contentWalk = walk.withChildIdentity(type: Content.self, index: 1)
        // A grouped form in scroll content leaves a loop's rows unread, to
        // read each where it is drawn (`FormGroupedWindowing.swift`).
        // A loop whose data cannot be compared is read now, and that read
        // notes it, which draws the form whole.
        if showsContent, let reading = walk.environment.formSectionLoopReading, let loop = content.formRowLoop,
            let signature = loop.formRowsSignature
        {
            reading.note(signature)
            return [
                .section(
                    _FormSection(
                        header: header, footer: footer, rows: [], loop: _FormSectionLoop(loop: loop, walk: contentWalk)))
            ]
        }
        // Or a loop among other views: theirs read now, the loop's left.
        if showsContent, let reading = walk.environment.formSectionLoopReading,
            let parts = content as? any FormSectionParts, let split = parts.formSectionParts(in: contentWalk)
        {
            reading.note(split.signature)
            var loop = _FormSectionLoop(loop: split.loop, walk: split.walk)
            loop.leading = _FormElement.sectionRows(of: split.leading)
            loop.trailing = _FormElement.sectionRows(of: split.trailing)
            return [.section(_FormSection(header: header, footer: footer, rows: [], loop: loop))]
        }
        return [
            .section(
                _FormSection(
                    header: header, footer: footer,
                    rows: showsContent ? _FormElement.sectionRows(of: _FormElement.elements(from: content, in: contentWalk)) : [],
                    isOpen: showsContent))
        ]
    }
}

/// A section's content of several views, a loop over comparable data among
/// them, that a windowed grouped form reads with the loop left unread
/// (`FormGroupedWindowing.swift`): the rows of the views before it and after
/// it, read as the content read whole reads them, and the loop, with where
/// the walk reached it.
@MainActor
protocol FormSectionParts {
    /// The views' rows and the first loop among them over comparable data,
    /// or `nil` when there is none.
    func formSectionParts(in walk: RenderContext) -> (
        leading: [_FormElement], loop: any FormRowLoop, walk: RenderContext, signature: AnyEquatableBox,
        trailing: [_FormElement]
    )?
}

@MainActor extension TupleView: FormSectionParts {
    func formSectionParts(in walk: RenderContext) -> (
        leading: [_FormElement], loop: any FormRowLoop, walk: RenderContext, signature: AnyEquatableBox,
        trailing: [_FormElement]
    )? {
        var leading: [_FormElement] = []
        var trailing: [_FormElement] = []
        var found: (loop: any FormRowLoop, walk: RenderContext, signature: AnyEquatableBox)?
        var slot = 0
        func collect<T: View>(_ view: T) {
            let viewWalk = walk.withChildIdentity(erasedType: T.self, index: slot)
            slot += 1
            if found == nil, let loop = view.formRowLoop, let signature = loop.formRowsSignature {
                found = (loop, viewWalk, signature)
                return
            }
            let elements = _FormElement.elements(from: view, in: viewWalk)
            if found == nil { leading += elements } else { trailing += elements }
        }
        repeat collect(each children)
        guard let found else { return nil }
        return (leading, found.loop, found.walk, found.signature, trailing)
    }
}

@MainActor extension TupleView: FormContentExtractor {
    func extractFormElements(in walk: RenderContext) -> [_FormElement] {
        var elements: [_FormElement] = []
        var slot = 0
        func collect<T: View>(_ view: T) {
            elements.append(contentsOf: _FormElement.elements(from: view, in: walk.withChildIdentity(erasedType: T.self, index: slot)))
            slot += 1
        }
        repeat collect(each children)
        return elements
    }
}

@MainActor extension ForEach: FormContentExtractor where Content: View {
    /// One element, the loop's rows in it each under its element's id
    /// (``_FormElement/group(_:branch:rowID:)``), so a row's drawn state
    /// follows its element and what comes after the loop keeps its place.
    func extractFormElements(in walk: RenderContext) -> [_FormElement] {
        // A loop over subviews has no rows to give a walk that doesn't draw
        // them (its members resolve where it is drawn), so it gives none, not
        // an empty element: `ForEach(subviews:)`'s documented "a form sees
        // this loop as empty". Any other loop is one element even when empty,
        // so what follows it keeps its place as its data comes and goes.
        guard !(Data.self is any ContextResolvedCollection.Type) else { return [] }
        walk.environment.formSectionLoopReading?.note(listRowsSignature)
        return [.group(data.map { .group(rowElements(of: $0, in: walk), branch: nil, rowID: formRowID(of: $0)) }, branch: nil)]
    }

    /// The id the form draws `element`'s row under.
    func formRowID(of element: Data.Element) -> AnyHashable {
        AnyHashable(elementID(of: element))
    }

    /// The elements `element`'s row is, read where the walk is.
    func rowElements(of element: Data.Element, in walk: RenderContext) -> [_FormElement] {
        let rowScope = walk.withChildIdentity(erasedType: Content.self, key: identityKey(elementID(of: element)))
        // Observed, measuring too, as `ForEach`'s own rows are: the form
        // extracts its rows to measure, and the closure is the row's body.
        let row = RenderObservation.observingBodyClosure(of: Self.self, context: rowScope, observesWhenMeasuring: true) {
            content(element)
        }
        let elements = _FormElement.elements(from: row, in: rowScope)
        // Each row keyed by the element it was made from, as `ForEach` keys
        // its rows anywhere else (`makeChild(for:context:)`), so the form can
        // serve one whose element is unchanged (`_FormRow.memoizedView`). Non-Equatable
        // loop elements clear `staticPlace` so they stay unmemoised.
        guard let equatable = element as? any Equatable else {
            return elements.map { $0.clearingStaticPlace() }
        }
        return elements.map { $0.keyed(byLoopElement: equatable) }
    }
}

extension _FormElement {
    /// Clears `staticPlace` on rows produced by a `ForEach` over non-`Equatable`
    /// data so they are not memoised as static rows.
    fileprivate func clearingStaticPlace() -> _FormElement {
        switch self {
        case .row(var row):
            row.staticPlace = nil
            return .row(row)
        case .section(var section):
            section.rows = section.rows.map { $0.clearingStaticPlace() }
            if var loop = section.loop {
                loop.leading = loop.leading.map { $0.clearingStaticPlace() }
                loop.trailing = loop.trailing.map { $0.clearingStaticPlace() }
                section.loop = loop
            }
            return .section(section)
        case .group(let elements, let branch, let rowID):
            return .group(elements.map { $0.clearingStaticPlace() }, branch: branch, rowID: rowID)
        }
    }

    /// This element's rows, each keyed by `loopElement` — together with the key a
    /// loop nested in this one gave it, so that a row an inner loop made misses
    /// when the outer loop's element changes, which it may have been built from.
    func keyed(byLoopElement loopElement: any Equatable) -> _FormElement {
        switch self {
        case .row(var row):
            row.loopElement = row.loopElement.map { _FormNestedLoopElement(outer: loopElement, inner: $0) } ?? loopElement
            return .row(row)
        case .section(var section):
            section.rows = section.rows.map { $0.keyed(byLoopElement: loopElement) }
            if var loop = section.loop {
                loop.outerKeys.append(loopElement)
                loop.leading = loop.leading.map { $0.keyed(byLoopElement: loopElement) }
                loop.trailing = loop.trailing.map { $0.keyed(byLoopElement: loopElement) }
                section.loop = loop
            }
            return .section(section)
        case .group(let elements, let branch, let rowID):
            return .group(elements.map { $0.keyed(byLoopElement: loopElement) }, branch: branch, rowID: rowID)
        }
    }
}

/// A form reads its rows through an erasure, as through a `Group` — which is
/// what lets ``Form/init(_:)`` lay out a configuration's type-erased content.
@MainActor extension AnyView: FormContentExtractor {
    func extractFormElements(in walk: RenderContext) -> [_FormElement] {
        _FormElement.elements(from: erasedView, in: walk)
    }
}

@MainActor extension EmptyView: FormContentExtractor {
    func extractFormElements(in walk: RenderContext) -> [_FormElement] { [] }
}

// Probe: Tools/SwiftUIProbes/Sections and subview counting/form.swift.
/// A form reads its rows through a `Group`, as SwiftUI's does: a section in
/// one is a section of the form, a control a control row (measured on macOS
/// 15.8).
/// It was a plain row before, drawn as written — a
/// `Section` in one had no form styling, a `Toggle` no place in the control
/// column.
extension Group: FormContentExtractor where Content: View {
    func extractFormElements(in walk: RenderContext) -> [_FormElement] {
        _FormElement.elements(from: content, in: walk)
    }
}

/// An `if`'s elements, kept in one place among the form's
/// (``_FormElement/group(_:branch:)``), as SwiftUI lays a section out in one
/// as it does written bare (measured). Nothing while the condition is false.
extension Optional: FormContentExtractor where Wrapped: View {
    func extractFormElements(in walk: RenderContext) -> [_FormElement] {
        [.group(map { _FormElement.elements(from: $0, in: walk) } ?? [], branch: nil)]
    }
}

/// An `if`/`else`'s live arm's elements, kept in one place among the form's
/// and drawn under the arm's branch, so the arms keep their state apart.
@MainActor extension ConditionalView: FormContentExtractor {
    func extractFormElements(in walk: RenderContext) -> [_FormElement] {
        switch self {
        case .trueContent(let content):
            [.group(_FormElement.elements(from: content, in: walk.withBranchIdentity("true")), branch: "true")]
        case .falseContent(let content):
            [.group(_FormElement.elements(from: content, in: walk.withBranchIdentity("false")), branch: "false")]
        }
    }
}
