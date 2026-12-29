//  🖥️ TUI — A Terminal UI framework for Swift
//  FormRewrappedContent.swift
//
//  A loop or a section in a `Form` under modifiers a stack moves onto each
//  of a loop's rows: read through them, the modifiers put back around each
//  row, so the rows stay the form's and a long loop stays windowed
//  (WINDOWED-FIX). Split out of `FormContentExtraction.swift`.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

extension _FormElement {
    // WINDOWED-FIX: a modified loop in a form was one plain row, drawn whole.
    /// The elements of a loop or a section under modifiers a stack moves onto
    /// each of a loop's members (``ContentRewrapping``: `.environment`,
    /// `.foregroundStyle`, `.disabled`, `.tint`, `.opacity`, …), each row with the
    /// modifiers put back around it, a section's header and footer too, and a
    /// section's loop left unread with them to put back around each of its rows
    /// where it is drawn (``_RewrappedFormRowLoop``); `nil` for anything else.
    ///
    /// SwiftUI's form applies a modifier written on a `ForEach` or a `Section` to
    /// each of its rows, which stay the form's rows. Here the loop under them was
    /// one plain row, drawn whole: a grouped form past 256 rows built every row
    /// of it each frame, every `onAppear` at once, and its labelled rows were not
    /// laid out as the form's. A modifier a stack does not move
    /// onto its members — `.padding`, `.background`, `.onAppear`, `.id` — is drawn
    /// around the loop as one view, as a stack draws it, and the loop so is still
    /// one plain row, drawn whole.
    @MainActor
    static func rewrappedElements<V: View>(_ view: V, in walk: RenderContext) -> [_FormElement]? {
        guard let wrapper = view as? any ContentRewrapping else { return nil }
        return elements(inside: wrapper, in: walk)
    }

    /// ``_FormElement/rewrappedElements(_:in:)`` with the wrapper's type opened.
    @MainActor
    private static func elements<W: ContentRewrapping>(inside wrapper: W, in walk: RenderContext) -> [_FormElement]? {
        guard W.WrappedContent.formReadsThroughModifiers else { return nil }
        let putBack: @MainActor (AnyView) -> any View = { wrapper.rewrapping($0) }
        return elements(from: wrapper.wrappedContent, in: walk.contentWalk(of: wrapper)).map { $0.rewrapped(putBack) }
    }
}

extension View {
    /// Whether the form reads a view of this type through the modifiers a stack
    /// moves onto members (``_FormElement/rewrappedElements(_:in:)``): a loop, a section, a
    /// group, a tuple, an `if` / `if`/`else`, or any of those under more such
    /// modifiers.
    fileprivate static var formReadsThroughModifiers: Bool {
        if self is any FormRowLoop.Type || self is any FormContainerExtracting.Type { return true }
        guard let wrapper = self as? any ContentRewrapping.Type else { return false }
        return wrapper.formReadsThroughWrappedModifiers
    }
}

extension ContentRewrapping {
    /// ``View/formReadsThroughModifiers`` of what wrappers of this type wrap.
    fileprivate static var formReadsThroughWrappedModifiers: Bool {
        WrappedContent.formReadsThroughModifiers
    }
}

extension _FormElement {
    /// This element with `putBack` around each of its rows, outside the modifiers
    /// already on it, and around a section's header and footer; a section's loop
    /// left unread puts it back around each row it reads (``_RewrappedFormRowLoop``).
    @MainActor
    func rewrapped(_ putBack: @escaping @MainActor (AnyView) -> any View) -> _FormElement {
        switch self {
        case .row(var row):
            let innermost = row.rewrap
            row.rewrap = { view in AnyView(putBack(innermost?(view) ?? view)) }
            // Not memoised by its loop's element (`FormRowMemo.swift`): the
            // modifiers were written outside the loop's closure, so what they
            // hold — an `.environment` value, a `.disabled` flag — is no part of
            // the element, nor read by the walk, and a row served by its element
            // would keep the value it was drawn with.
            //
            // A row written straight into the form keeps its `staticPlace`, so it
            // IS still memoised, by its place (`_FormRow.memoElement`), and is
            // kept right by the walk's version, not by being drawn afresh: the
            // modifier's value is part of the form's content, and a change in it
            // renews the version (`_FormLayout.walkVersion(context:)`).
            // `FormStaticRowMemoTests` holds that for a `.disabled` flag.
            row.loopElement = nil
            return .row(row)
        case .section(var section):
            section.header = section.header.map { AnyView(putBack($0)) }
            section.footer = section.footer.map { AnyView(putBack($0)) }
            section.rows = section.rows.map { $0.rewrapped(putBack) }
            if var loop = section.loop {
                loop.loop = _RewrappedFormRowLoop(loop: loop.loop, walk: nil, putBack: putBack)
                loop.leading = loop.leading.map { $0.rewrapped(putBack) }
                loop.trailing = loop.trailing.map { $0.rewrapped(putBack) }
                section.loop = loop
            }
            return .section(section)
        case .group(let elements, let branch, let rowID):
            return .group(elements.map { $0.rewrapped(putBack) }, branch: branch, rowID: rowID)
        }
    }
}

extension View {
    /// The loop this view is, read row by row (``FormRowLoop``): a `ForEach`, or one
    /// under modifiers a stack moves onto each of its rows, which are put back
    /// around each row read (``_RewrappedFormRowLoop``); `nil` for anything else.
    var formRowLoop: (any FormRowLoop)? {
        if let loop = self as? any FormRowLoop { return loop }
        guard let wrapper = self as? any ContentRewrapping else { return nil }
        return wrapper.rewrappedFormRowLoop
    }
}

extension ContentRewrapping {
    /// ``View/formRowLoop`` with the wrapper's type opened.
    fileprivate var rewrappedFormRowLoop: (any FormRowLoop)? {
        guard let loop = wrappedContent.formRowLoop else { return nil }
        return _RewrappedFormRowLoop(
            loop: loop, walk: { $0.contentWalk(of: self) }, putBack: { rewrapping($0) })
    }
}

/// A loop under modifiers a stack moves onto each of its rows: its rows read
/// in the context the modifiers lay their content out in (`walk`), each with
/// the modifiers put back around it (``_FormElement/rewrapped(_:)``).
@MainActor
struct _RewrappedFormRowLoop: FormRowLoop {
    let loop: any FormRowLoop
    /// The walk inside the modifiers, from the walk outside them; `nil` where
    /// the walk given is already inside them.
    let walk: (@MainActor (RenderContext) -> RenderContext)?
    let putBack: @MainActor (AnyView) -> any View

    var formRowCount: Int { loop.formRowCount }

    var formRowsSignature: AnyEquatableBox? { loop.formRowsSignature }

    func formRowElements(at ordinal: Int, in walk: RenderContext) -> [_FormElement] {
        loop.formRowElements(at: ordinal, in: self.walk?(walk) ?? walk).map { $0.rewrapped(putBack) }
    }

    func formElement(at ordinal: Int, in walk: RenderContext) -> _FormElement {
        loop.formElement(at: ordinal, in: self.walk?(walk) ?? walk).rewrapped(putBack)
    }

    func formRowID(at ordinal: Int) -> AnyHashable { loop.formRowID(at: ordinal) }
}

/// A structural container (`Section`, `Group`, `TupleView`, `Optional`,
/// `ConditionalView`, `EmptyView`) that a form reads through the modifiers a
/// stack moves onto members (``_FormElement/rewrappedElements(_:in:)``).
protocol FormContainerExtracting {}

@MainActor extension Section: FormContainerExtracting where Parent: View, Content: View, Footer: View {}
extension Group: FormContainerExtracting where Content: View {}
@MainActor extension TupleView: FormContainerExtracting {}
extension Optional: FormContainerExtracting where Wrapped: View {}
@MainActor extension ConditionalView: FormContainerExtracting {}
@MainActor extension EmptyView: FormContainerExtracting {}
