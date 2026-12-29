//  🖥️ TUI — A Terminal UI framework for Swift
//  ChildKindMembership.swift
//
//  Whether a kind of child a container treats specially — a `Section`, a
//  loop's keyed row — can be among the children a view hands it, answered
//  from the view's TYPE, so a container whose content can hold none skips the
//  walk that would look.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// MARK: - The Kinds Asked About

/// A kind of child a container treats specially, asked about a view's type
/// before any of its children is resolved (``mayHandOver(_:_:)``).
package enum ChildKind: Hashable {
    /// A `Section`: a lazy grid draws them section by section, a lazy stack
    /// keeps them whole, a menu styles them.
    case section
    /// A view a menu sets off by separators as it does a `Section`, though it
    /// is none (``MenuSectionDrawing``) — an `.inline` `Picker` — or one under
    /// wrappers round it: what a menu looks for beside its sections.
    case menuSection
    /// A view that draws a mark before its label in a menu
    /// (``MenuMarkDrawing``) — a `Toggle`, an `.inline` `Picker` — or one under
    /// wrappers round it: what a menu looks for to line its labels up.
    case menuMark
    /// A row a loop or an outline makes, keyed by its element: a container
    /// that places its looped rows to give them their selection values
    /// (`FlattenedRowIDs`) must know which of its views can make one.
    ///
    /// `sectionsWhole` says whether the walk that made the container's
    /// children kept each `Section` whole (`RenderContext.keepsSectionsWhole`,
    /// a `List`'s walk): a section kept whole is one positional child, and
    /// none of its loop's rows is the container's.
    case keyedRow(sectionsWhole: Bool)
}

/// A provider that knows from its TYPE whether a kind of child can be among
/// the children it hands its container — see ``mayHandOver(_:_:)``.
@MainActor
protocol ChildKindsKnowing {
    /// Whether an instance of this type can hand its container a child of
    /// `kind`, asking each type it holds once (`visited`).
    static func mayHandOver(_ kind: ChildKind, visited: inout Set<ObjectIdentifier>) -> Bool
}

// MARK: - The Walk

/// Whether a child of `kind` can be among the children a view of type `type`
/// hands the container resolving it: `false` only where the type proves there
/// is none, so a container that treats such a child specially can skip the
/// walk that would look for one, which is every child of its content.
///
/// A view that is no provider is one child, and none of these — unless it is
/// a view of the app's own whose body is taken apart (`compositeMembers`),
/// bare or under modifiers that hand it on, which hands over what its body
/// does. A `Section` (or a section under
/// modifiers that reach its parts) is a section, and a `ForEach` makes keyed
/// rows. The providers whose content is spelled in their type — a tuple, a
/// `Group`, an `if`, a `ForEach`'s row, a modifier on several views, a
/// section's parts — answer for their content. Any other provider — an
/// `AnyView`, an outline, the subview and section APIs, one added later — may
/// hand over anything, and is answered `true`: the walk finds out.
///
/// A view type met again on the way down — a tree view whose body loops over
/// rows of its own type — answers `false` the second time: what it can hand
/// over is already being asked of it.
///
/// Answered once per type and kind, and kept: it is a fact about the type. A
/// menu asks it of each of its rows on every render it is not served
/// (`menuSectionDrawing(of:in:)`), and the walk is a set and a run of
/// conformance casts each time.
@MainActor
func mayHandOver<V: View>(_ kind: ChildKind, _ type: V.Type) -> Bool {
    let key = HandOverAnswers.Key(kind: kind, type: ObjectIdentifier(type))
    if let known = HandOverAnswers.known[key] { return known }
    var visited: Set<ObjectIdentifier> = []
    let answer = mayHandOver(kind, type, visited: &visited)
    HandOverAnswers.known[key] = answer
    return answer
}

/// ``mayHandOver(_:_:)``'s answers, per type and kind: types are few and
/// permanent, so the table grows only to the app's view types, as the
/// property plans' tables do (`PropertyPlans`).
@MainActor
private enum HandOverAnswers {
    struct Key: Hashable {
        let kind: ChildKind
        let type: ObjectIdentifier
    }

    static var known: [Key: Bool] = [:]
}

/// ``mayHandOver(_:_:)``, carrying the types already asked.
@MainActor
func mayHandOver<V: View>(_ kind: ChildKind, _ type: V.Type, visited: inout Set<ObjectIdentifier>) -> Bool {
    switch kind {
    case .section: if isSectionType(type) { return true }
    case .keyedRow: if type is any KeyedLoop.Type { return true }
    case .menuSection, .menuMark:
        if kind == .menuMark ? type is any MenuMarkDrawing.Type : type is any MenuSectionDrawing.Type { return true }
        // Through a wrapper round one view, which the menu looks through to
        // find it (`.pickerStyle(.inline)` written on the picker): it is one
        // child, not a provider, so the walk below would stop at it.
        if !(type is any ChildViewProvider.Type), let wrapper = type as? any SingleContentWrapper.Type {
            return singleWrappedMayHandOver(kind, wrapper, visited: &visited)
        }
        // And through the body of a view of the app's own that is one view,
        // which the menu evaluates to find it (`ChildView.menuItem(in:answer:)`).
        if V.Body.self != Never.self, !(type is any ChildViewProvider.Type), !(type is any Renderable.Type) {
            guard visited.insert(ObjectIdentifier(type)).inserted else { return false }
            return mayHandOver(kind, V.Body.self, visited: &visited)
        }
    }
    guard type is any ChildViewProvider.Type else {
        // Such a view under modifiers that hand it on is what it is.
        if isWrapperOverComposite(type), let wrapper = type as? any SingleContentWrapper.Type {
            return singleWrappedMayHandOver(kind, wrapper, visited: &visited)
        }
        guard V._handsOverChildren, isCompositeHandingOverChildren(type),
            visited.insert(ObjectIdentifier(type)).inserted
        else { return false }
        return mayHandOver(kind, V.Body.self, visited: &visited)
    }
    if let known = type as? any ChildKindsKnowing.Type {
        guard visited.insert(ObjectIdentifier(type)).inserted else { return false }
        return known.mayHandOver(kind, visited: &visited)
    }
    if let wrapper = type as? any ContentRewrapping.Type {
        return wrappedMayHandOver(kind, wrapper, visited: &visited)
    }
    return true
}

/// ``mayHandOver(_:_:)`` of `view`: its type's answer, except that an
/// `AnyView`, whose type says nothing of what it erases, is answered by the
/// type it erases — so a lazy stack whose content is an `AnyView` around one
/// view keeps no section scope, and a menu of one resolves as it always did.
/// A metatype compare for any other view.
@MainActor
package func mayHandOver<V: View>(_ kind: ChildKind, in view: V) -> Bool {
    guard V.self == AnyView.self, let erased = view as? AnyView else { return mayHandOver(kind, V.self) }
    return erasedMayHandOver(kind, erased.erasedView)
}

/// ``mayHandOver(_:_:)`` of the type `view` is — the existential opened.
@MainActor
private func erasedMayHandOver<E: View>(_ kind: ChildKind, _: E) -> Bool {
    mayHandOver(kind, E.self)
}

/// ``mayHandOver(_:_:visited:)`` of a wrapper's content, the existential
/// opened.
@MainActor
private func wrappedMayHandOver<W: ContentRewrapping>(
    _ kind: ChildKind, _: W.Type, visited: inout Set<ObjectIdentifier>
) -> Bool {
    mayHandOver(kind, W.WrappedContent.self, visited: &visited)
}

/// ``mayHandOver(_:_:visited:)`` of the content of a wrapper round one view,
/// the existential opened.
@MainActor
private func singleWrappedMayHandOver<W: SingleContentWrapper>(
    _ kind: ChildKind, _: W.Type, visited: inout Set<ObjectIdentifier>
) -> Bool {
    mayHandOver(kind, W.WrappedContent.self, visited: &visited)
}

// MARK: - The Framework's Own Providers

@MainActor extension TupleView: ChildKindsKnowing {
    static func mayHandOver(_ kind: ChildKind, visited: inout Set<ObjectIdentifier>) -> Bool {
        var found = false
        func check<T: View>(_: T.Type) {
            if !found, TUIFoundation.mayHandOver(kind, T.self, visited: &visited) { found = true }
        }
        repeat check((each V).self)
        return found
    }
}

@MainActor extension ConditionalView: ChildKindsKnowing {
    static func mayHandOver(_ kind: ChildKind, visited: inout Set<ObjectIdentifier>) -> Bool {
        TUIFoundation.mayHandOver(kind, TrueContent.self, visited: &visited)
            || TUIFoundation.mayHandOver(kind, FalseContent.self, visited: &visited)
    }
}

extension Optional: ChildKindsKnowing where Wrapped: View {
    static func mayHandOver(_ kind: ChildKind, visited: inout Set<ObjectIdentifier>) -> Bool {
        TUIFoundation.mayHandOver(kind, Wrapped.self, visited: &visited)
    }
}

@MainActor extension ModifiedView: ChildKindsKnowing where Content: ChildViewProvider {
    static func mayHandOver(_ kind: ChildKind, visited: inout Set<ObjectIdentifier>) -> Bool {
        TUIFoundation.mayHandOver(kind, Content.self, visited: &visited)
    }
}

extension Group: ChildKindsKnowing where Content: View {
    static func mayHandOver(_ kind: ChildKind, visited: inout Set<ObjectIdentifier>) -> Bool {
        TUIFoundation.mayHandOver(kind, Content.self, visited: &visited)
    }
}

/// A section's parts are its children where it is taken apart, so they answer
/// for the keyed rows it can hand over; kept whole, it hands over none — the
/// walk that finds the rows skips it too (`appendKeyedRowRuns`). (It is a
/// section itself: the walk answers that before asking.)
@MainActor extension Section: ChildKindsKnowing where Parent: View, Content: View, Footer: View {
    static func mayHandOver(_ kind: ChildKind, visited: inout Set<ObjectIdentifier>) -> Bool {
        if kind == .keyedRow(sectionsWhole: true) { return false }
        return TUIFoundation.mayHandOver(kind, Parent.self, visited: &visited)
            || TUIFoundation.mayHandOver(kind, Content.self, visited: &visited)
            || TUIFoundation.mayHandOver(kind, Footer.self, visited: &visited)
    }
}

/// A loop's rows are its children, so its row type answers. (It makes keyed
/// rows itself: the walk answers that before asking.) A row that is a provider
/// the loop hands over as ONE child however it is walked — counted one
/// (`staticRowMemberCount`): an `AnyView`, which a loop never takes apart, a
/// `Group` of one view — hands over no section, nor a view a menu sets off as
/// one: no view of it is a child of the container's, and it is no section type
/// (one counts none), nor a wrapper the menu looks through. So a lazy stack of
/// erased rows keeps no section scope, as before an `AnyView` was a provider.
/// A mark such a row draws in a menu is found all the same: the row is one
/// child, and the menu looks into it.
@MainActor extension ForEach: ChildKindsKnowing where Content: View {
    static func mayHandOver(_ kind: ChildKind, visited: inout Set<ObjectIdentifier>) -> Bool {
        if kind == .section || kind == .menuSection, Content.self is any ChildViewProvider.Type,
            staticRowMemberCount(Content.self) == 1
        {
            return false
        }
        return TUIFoundation.mayHandOver(kind, Content.self, visited: &visited)
    }
}
