//  🖥️ TUI — A Terminal UI framework for Swift
//  PullConsumers.swift
//
//  Which views in scroll content are pulled (SCROLL-FIT design, P2): the
//  lazy stacks that band themselves against a request, and the columns that
//  hold one and so place their children outward from an anchor. A column
//  asks it of each child it places — does a pulled view sit below this
//  child by single-child steps? — before it draws the child, which is how
//  it knows to hand the child a request rather than draw it whole.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

/// The pulled views a render cache has seen in scroll content, by identity.
///
/// Filed by each one's own measure, which a column always asks before it
/// places the child (`_VStackCore`): so the first frame knows, and a frame
/// served from a memo keeps what an earlier one filed. A view that stops being
/// pulled — a lazy stack whose data fell under the windowing threshold, a
/// column whose last pulled child went — withdraws itself the next time it is
/// measured. One that leaves the tree may leave its entry behind, which costs
/// only a column taking the pulled path for children that are all drawn whole,
/// and which draws them as the eager path would; the set is cleared past
/// ``capacity`` so that cannot grow without bound.
package struct PullConsumers {
    /// What a pulled view does with a request.
    package enum Kind: Sendable {
        /// Bands its own rows against it: a windowed lazy stack.
        case bandsRows
        /// Places its children outward from an anchor, handing a request on
        /// to those that are pulled: a column holding one.
        case pullsChildren
    }

    private var kinds: [ViewIdentity: Kind] = [:]
    /// How many filed views have each ``ViewIdentity/singleChildRoot``: what
    /// ``holdsConsumer(below:)`` asks, in one lookup, for a child reached by a
    /// sibling step.
    private var roots: [ViewIdentity: Int] = [:]
    /// The app layouts in scroll content, by the identity each is drawn at:
    /// `true` for one that places its subviews against a request, `false` for
    /// one drawn whole (``noteLayout(_:places:)``).
    private var layouts: [ViewIdentity: Bool] = [:]
    /// The scroll views in scroll content that are scroll views of their own
    /// (``noteScrollView(_:isOwn:)``), and how many have each
    /// ``ViewIdentity/singleChildRoot``, as ``roots`` counts the filed views.
    private var ownScrollViews: Set<ViewIdentity> = []
    private var ownScrollViewRoots: [ViewIdentity: Int] = [:]

    /// More than any page holds in view; past it the set starts over, and the
    /// views in it file themselves again as they are measured.
    package static let capacity = 4_096

    package init() {}

    /// Files `identity` as pulled, of `kind`, or withdraws it (`nil`).
    package mutating func note(_ identity: ViewIdentity, as kind: Kind?) {
        guard kinds[identity] != kind else { return }
        if let kind {
            if kinds.count >= Self.capacity {
                kinds.removeAll(keepingCapacity: true)
                roots.removeAll(keepingCapacity: true)
                layouts.removeAll(keepingCapacity: true)
                ownScrollViews.removeAll(keepingCapacity: true)
                ownScrollViewRoots.removeAll(keepingCapacity: true)
            }
            if kinds.updateValue(kind, forKey: identity) == nil {
                roots[identity.singleChildRoot, default: 0] += 1
            }
        } else if kinds.removeValue(forKey: identity) != nil {
            let root = identity.singleChildRoot
            if let count = roots[root], count > 1 { roots[root] = count - 1 } else { roots[root] = nil }
        }
    }

    /// Files the app `Layout` drawn at `identity` (`_LayoutCore`, drawn at
    /// the identity of whatever holds it): `places` when its subviews stand
    /// against a request as a pulling container's do — filed by its measure,
    /// before it measures them — or not, drawn whole: its placements put one
    /// pulled view below another, so that where each stands hangs on how the
    /// other is drawn. A lazy stack below it is then not pulled where it
    /// stands (`isPulledWhereItStands`), and is drawn whole as it was before
    /// the pull. Drawn whole is kept until the set starts over
    /// (``capacity``), when the layout is asked again.
    package mutating func noteLayout(_ identity: ViewIdentity, places: Bool) {
        if places {
            guard layouts[identity] == nil else { return }
            if layouts.count >= Self.capacity { layouts.removeAll(keepingCapacity: true) }
            layouts[identity] = true
        } else {
            layouts[identity] = false
            note(identity, as: nil)
        }
    }

    /// Whether the app layout drawn at `identity` places its subviews against
    /// a request, `false` when it is drawn whole, `nil` when no layout is
    /// filed there (``noteLayout(_:places:)``).
    package func layoutPlaces(_ identity: ViewIdentity) -> Bool? {
        layouts.isEmpty ? nil : layouts[identity]
    }

    /// Files the scroll view drawn at `identity` in an outer one's content as
    /// a scroll view of its own (`isOwn`), or withdraws it: one that does not
    /// hand its content to the scroll view around it (`ScrollView+Nested.swift`)
    /// but publishes a window of its own to it — under `.fixedSize`, a
    /// horizontal one, one given a height. The views below it that are pulled
    /// are pulled by it, and a request from a column above never reaches them
    /// (``holdsConsumer(below:)``). Filed by its measure, which a column asks
    /// before it places the child, as a pulled view is filed.
    package mutating func noteScrollView(_ identity: ViewIdentity, isOwn: Bool) {
        if isOwn {
            guard ownScrollViews.insert(identity).inserted else { return }
            ownScrollViewRoots[identity.singleChildRoot, default: 0] += 1
        } else if ownScrollViews.remove(identity) != nil {
            let root = identity.singleChildRoot
            if let count = ownScrollViewRoots[root], count > 1 {
                ownScrollViewRoots[root] = count - 1
            } else {
                ownScrollViewRoots[root] = nil
            }
        }
    }

    /// Whether no view is filed: no page in this cache has pulled anything.
    package var isEmpty: Bool { kinds.isEmpty }

    /// What `identity` does with a request, or `nil` when it is not pulled.
    package func kind(of identity: ViewIdentity) -> Kind? { kinds[identity] }

    /// Whether a pulled view sits below `child` by single-child steps — at
    /// it, or under any number of bodies and modifiers that draw it — so that a
    /// request handed to `child` reaches it: with no scroll view of its own
    /// between them (``noteScrollView(_:isOwn:)``), which pulls what is below
    /// it itself.
    ///
    /// Counted through one, a column above handed the row that holds it a
    /// request the scroll view never passed on, so the row answered none and
    /// was drawn whole on the canvas a pulled row is drawn on, taller than the
    /// height it measured: a scroll view takes the height it is given. Under
    /// `.fixedSize`, `VStack { title; Form { ForEach(rows) } }` of a grouped
    /// form of 300 rows, a scroll view of its own there, drew the form 600
    /// lines tall where it measured 599, as the form drawn whole is.
    package func holdsConsumer(below child: ViewIdentity) -> Bool {
        guard !kinds.isEmpty else { return false }
        if child.isSiblingStep {
            guard roots[child] != nil else { return false }
            guard ownScrollViewRoots[child] != nil else { return true }
        }
        // A child reached by a single-child step — a column of one statically
        // typed view — shares its root with what is below it, so the root
        // cannot tell; asked of each filed view instead, which is rare. So is
        // a scroll view of its own below the child, whose filed views are
        // asked one by one too.
        let screens = ownScrollViews.filter { $0.isDirectDescent(from: child) }
        return kinds.keys.contains { consumer in
            consumer.isDirectDescent(from: child) && !screens.contains { consumer.isDirectDescent(from: $0) }
        }
    }
}
