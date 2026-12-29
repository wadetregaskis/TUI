//  🖥️ TUI — A Terminal UI framework for Swift
//  ChildGlide.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

/// The owner a child's glide is keyed by in the ``AnimationStore``: the
/// container's identity, this type, and the child's ``ChildIdentityStep`` as
/// the slot. Keyed under the CONTAINER rather than at the child's own identity
/// so that asking needs no identity built for the child; the container's is in
/// hand.
private enum ChildGlide {}

/// Where a container's children are drawn on a frame some of them are moving
/// on, or a child that has left is still being drawn — see
/// ``RenderContext/glidingPlacements(of:at:departing:)``.
package struct GlidingPlacements {
    /// Where each child laid out is drawn, in the order the container gave
    /// them: its target, or part of the way there from where it was.
    package var presented: [ChildPlacement]

    /// Where each departing child's parting picture is drawn and at what
    /// z-index, in the order the container gave them, or `nil` for one whose
    /// last placement this container never saw — which is then not drawn.
    package var departing: [(placement: ChildPlacement, zIndex: Double)?]

    /// How present each child laid out is — `1` for all but those fading in
    /// (`ChildFade`) — or `nil` when none is fading in.
    package var presence: [Double]?

    /// The children that have gone, as each is drawn on this frame where it
    /// was: part-way through a removal of its own (`ChildFade`).
    package var leaving: [(picture: FrameBuffer, placement: ChildPlacement, zIndex: Double)] = []
}

extension RenderContext {
    // Probe: Tools/SwiftUIProbes/Insertion and removal (FB16)/samples.txt.
    // Interruption: decisions O3. Reduce motion: owner decision A-D3M-1, a
    // glide is motion. An empty child takes no stack spacing: compatibility
    // guide §3.
    /// Where to draw `children`, which this container lays out at `targets`
    /// this frame, and `departing`, which it lays out nowhere — or `nil` when
    /// every child is drawn at its target and nothing is leaving, which is the
    /// answer on every frame but the ones something moves on.
    ///
    /// SwiftUI's model, measured: a change of layout
    /// takes effect at once, and under an animation every view whose place
    /// changed glides from its old place to its new one — siblings of an
    /// inserted or removed view included, whatever its transition. A child seen
    /// for the first time is placed directly: that is an insertion, and its
    /// transition is what animates it. A child that has gone is drawn where it
    /// last was while its removal plays (`DepartureStore`), taking no room.
    /// With no transition of its own, a child the change put here fades in,
    /// and one it took out — a branch, a case, a row — goes at once; one with
    /// a transition of its own plays that removal where it was (`ChildFade`).
    ///
    /// A glide is the child's placement as an animated value in the
    /// ``AnimationStore``, asked about only while it moves, so it is interrupted
    /// (merged or added to), held still by reduce motion — a glide is
    /// motion — and waited on by a
    /// `withAnimation` completion as every other animated value is. Where each
    /// child was is the container's ``PlacementStore`` record.
    ///
    /// A child that draws nothing in the container — no rows or no columns —
    /// has no picture of its own to move: what it shows is what it carries
    /// past its frame, a view leaving it or one arriving in it. So one that
    /// comes to draw nothing is held where it was while its glide runs, and
    /// one that comes to draw something is placed directly, as a view seen
    /// for the first time is. `VStack { if show { Card() } }` in a stack with
    /// gaps is the shape: emptied, the inner stack takes no gap (a child with
    /// no extent takes no stack spacing) and its
    /// place moves by one, which a glide would have carried the card's
    /// removal along — a view leaving plays where it was. It stands at its
    /// new place from the frame its glide lands, so a removal that outlasts
    /// the change's animation (a transition with an animation of its own)
    /// finishes there.
    ///
    /// The render walk only: a measure, and a transition body being scrubbed
    /// (``AnimationStore/scrub``), draw everything at its target.
    ///
    /// - Parameters:
    ///   - children: The children laid out, in declaration order.
    ///   - buffers: What each of them drew, `nil` for a spacer.
    ///   - targets: Where the layout put each of them, in this container's
    ///     cells.
    ///   - departing: The slots of views still leaving (`ChildView/isDeparting`).
    @MainActor
    package func glidingPlacements(
        of children: [ChildView], drawing buffers: [FrameBuffer?], at targets: [ChildPlacement],
        departing: [ChildView]
    ) -> GlidingPlacements? {
        guard !isMeasuring, let storage = stateStorage, storage.animations.scrub == nil else { return nil }
        let store = storage.placements
        guard let record = store.record(at: identity) else {
            store.remember(
                Self.entries(children, buffers, targets), at: identity, walk: storage.animations.currentWalk)
            guard !departing.isEmpty else { return nil }
            return GlidingPlacements(presented: targets, departing: departing.map { _ in nil })
        }
        let unchanged = Self.record(record, matches: children, drawing: buffers, at: targets)
        let still = record.gliding == nil && record.arriving == nil && record.leaving.isEmpty
        // The settled frame: the layout it had, nothing moving, nothing
        // coming or going. Every container on every frame nothing animates in
        // it, which writes nothing: a child that goes with no transition of
        // its own goes at once, so nothing it drew is kept (`ChildFade`).
        if unchanged, still, departing.isEmpty { return nil }

        // A change nothing animates, with nothing moving and nothing leaving:
        // every child is where the layout put it, and all the record needs is
        // the layout, for the change after this one. Matching the children
        // and asking the animation store about each of them is the glide's
        // price, which a stack whose rows change on every frame — `churn` —
        // paid on every frame for nothing (4–6% of its frame, profiled
        // 2026-10-18). Under reduce motion an animated change still fades
        // in what comes, so only a frame with no animation at all is
        // this one — and one where no child that went has a transition naming
        // an animation of its own, which plays with none (`ChildFade`).
        if !unchanged, still, departing.isEmpty, !Self.frameAnimates(in: self),
            !storage.departures.hasUnstartedRemovalOfItsOwn(below: identity)
        {
            record.entries = Self.entries(children, buffers, targets)
            record.departed = [:]
            record.held = [:]
            return nil
        }

        let wasMoving = !still
        var glide = Glide(context: self, storage: storage, targets: targets, held: record.held)
        let fade = ChildFade(context: self, storage: storage)
        var arriving = record.arriving
        if unchanged {
            glide.continueMoving(record.entries, flags: record.gliding)
        } else {
            let appearing = store.appearedEarlierThisPass(record, walk: storage.animations.currentWalk)
            let old = appearing ? [] : record.entries
            let matches = glide.matches(of: children, among: old)
            glide.startMoving(children, drawing: buffers, from: old, matches: matches)
            var claimed = Set(matches.compactMap { $0 })
            record.departed = glide.departures(
                departing, kept: record.departed, from: old, claiming: &claimed)
            // A child that comes back while it leaves is a child again.
            record.leaving.removeAll { leaver in children.contains { $0.hasIdentityStep(leaver.step) } }
            for index in old.indices where !claimed.contains(index) {
                guard let leaver = fade.leaver(from: old[index], at: glide.picture(of: old[index])) else { continue }
                record.leaving.append(leaver)
            }
            // A container seen for the first time has no arrivals: what it
            // holds is an appearance.
            arriving =
                appearing
                ? nil : fade.arrivals(of: children, drawing: buffers, matches: matches, wasArriving: record.arriving)
            record.entries = Self.entries(children, buffers, targets)
        }
        let presence = fade.presence(of: children, arriving: &arriving)
        let leaving = fade.pictures(of: &record.leaving)
        record.arriving = arriving
        record.gliding = glide.anyMoving ? glide.moving : nil
        record.held = glide.anyMoving ? glide.held : [:]
        // Landed, and nothing coming or going: drawn as a settled container
        // is, so the last frame of a glide is the picture every frame after it
        // is. But not one a memo keeps: its render asked the store about what
        // has just landed, as no render after it will, and a memo declares
        // again what its render asked (`AnimationStore.declareAgain(_:)`), so
        // it would keep a record of where the child landed past any later
        // change of layout nothing animates. The next animated change then
        // finds the child already there, and it does not move. The frame after
        // this asks nothing, and is the one kept.
        guard glide.anyMoving || !departing.isEmpty || presence != nil || !leaving.isEmpty else {
            if wasMoving { environment.volatileReadTracker?.recordRenderSideEffect() }
            return nil
        }
        // The picture is a function of the clock, which no memo can reproduce
        // from a buffer it kept: stored, the glide would freeze on this frame.
        // The declaration `animatedValue` makes.
        environment.volatileReadTracker?.recordRenderSideEffect()
        return GlidingPlacements(
            presented: glide.presented,
            departing: departing.map { record.departed[$0.identityStep] },
            presence: presence, leaving: leaving)
    }

    /// Whether this frame's change runs under an animation at all — reduce
    /// motion or not, which holds glides still and lets fades play.
    @MainActor
    private static func frameAnimates(in context: RenderContext) -> Bool {
        let frame = context.environment.animationFrame
        return frame.canAnimate && context.environment.transaction.effectiveAnimation != nil
    }

    /// `children` at `targets`, drawing `buffers`, as a record keeps them.
    @MainActor
    private static func entries(
        _ children: [ChildView], _ buffers: [FrameBuffer?], _ targets: [ChildPlacement]
    ) -> [ChildPlacementEntry] {
        children.indices.map {
            ChildPlacementEntry(
                step: children[$0].identityStep, placement: targets[$0], zIndex: children[$0].zIndex,
                drawsNothing: ChildPlacementEntry.drawsNothing(buffers[$0]), isDeparting: children[$0].isDeparting,
                viewType: children[$0].viewType)
        }
    }

    /// Whether `record` holds exactly `children` at `targets`: the same
    /// children in the same order, each where it was, stacked as it was and
    /// drawing something or nothing as it did. Asked of every container on
    /// every frame, so it builds nothing.
    @MainActor
    private static func record(
        _ record: PlacementStore.Record, matches children: [ChildView], drawing buffers: [FrameBuffer?],
        at targets: [ChildPlacement]
    ) -> Bool {
        let entries = record.entries
        guard entries.count == children.count else { return false }
        for index in entries.indices {
            let entry = entries[index]
            guard entry.placement == targets[index], entry.zIndex == children[index].zIndex,
                entry.drawsNothing == ChildPlacementEntry.drawsNothing(buffers[index]), children[index].hasIdentityStep(entry.step)
            else { return false }
        }
        return true
    }
}

extension ChildPlacementEntry {
    /// Whether a child drew nothing in its container: no rows or no columns. A
    /// spacer (`nil`) is not asked about; it draws nothing anywhere.
    fileprivate static func drawsNothing(_ buffer: FrameBuffer?) -> Bool {
        guard let buffer else { return false }
        return buffer.width == 0 || buffer.height == 0
    }
}

// MARK: - Moving the children

/// One frame's worth of glides for one container: the store calls it makes,
/// and what they answered.
@MainActor
private struct Glide {
    let context: RenderContext
    let animations: AnimationStore
    let targets: [ChildPlacement]
    let nowNanos: Int64
    /// The animation a change on this frame moves things with: the frame's,
    /// unless reduce motion holds still what moves in X and Y.
    let animation: Animation?
    var presented: [ChildPlacement]
    var moving: [Bool]
    var anyMoving = false
    /// Where each child that has come to draw nothing was held until this
    /// frame (``PlacementStore/Record/held``).
    let wasHeld: [ChildIdentityStep: ChildPlacement]
    /// The same, as this frame leaves it.
    var held: [ChildIdentityStep: ChildPlacement]

    init(
        context: RenderContext, storage: StateStorage, targets: [ChildPlacement],
        held: [ChildIdentityStep: ChildPlacement]
    ) {
        self.context = context
        self.animations = storage.animations
        self.targets = targets
        wasHeld = held
        self.held = held
        let frame = context.environment.animationFrame
        nowNanos = frame.nowNanos
        let animation = frame.canAnimate ? context.environment.transaction.effectiveAnimation : nil
        self.animation = animation != nil && context.environment.accessibilityReduceMotion ? nil : animation
        presented = targets
        moving = [Bool](repeating: false, count: targets.count)
    }

    /// The key a glide of the child written as `step` is kept at.
    func key(_ step: ChildIdentityStep) -> AnimationStore.Key {
        AnimationStore.Key(identity: context.identity, owner: ObjectIdentifier(ChildGlide.self), slot: step.hashValue)
    }

    /// Where the picture of the child kept at `key` is, if it is in flight.
    func inFlight(_ key: AnimationStore.Key) -> ChildPlacement? {
        animations.presentedValue(at: key, as: AnimatablePair<Double, Double>.self, nowNanos: nowNanos)
            .map(ChildPlacement.init)
    }

    /// Asks the store where child `index`'s glide at `key` has got to, and
    /// notes whether it is still moving.
    mutating func ask(_ key: AnimationStore.Key, for index: Int) {
        let value = animations.value(
            for: key, target: targets[index].animatable, animation: animation, nowNanos: nowNanos,
            isMeasuring: false)
        presented[index] = ChildPlacement(value)
        if animations.isAnimating(at: key, nowNanos: nowNanos) {
            moving[index] = true
            anyMoving = true
        }
    }

    /// A frame of a layout that has not changed: the children that were
    /// moving move on.
    mutating func continueMoving(_ entries: [ChildPlacementEntry], flags: [Bool]?) {
        guard let flags else { return }
        for index in flags.indices where flags[index] {
            let step = entries[index].step
            ask(key(step), for: index)
            guard let place = held[step] else { continue }
            if moving[index] { presented[index] = place } else { held[step] = nil }
        }
    }

    /// The frame a layout changed on: each child that was here before moves
    /// from where its picture is — its old place, where a glide in flight has
    /// got to, or where it is held — and one seen for the first time is
    /// placed directly. So is one that drew nothing and now draws something;
    /// one that drew something and now draws nothing is held where it was
    /// while its glide runs (see ``RenderContext/glidingPlacements(of:drawing:at:departing:)``).
    mutating func startMoving(
        _ children: [ChildView], drawing buffers: [FrameBuffer?], from old: [ChildPlacementEntry], matches: [Int?]
    ) {
        held = [:]
        for index in children.indices {
            guard let previous = matches[index] else { continue }
            let blank = ChildPlacementEntry.drawsNothing(buffers[index])
            let wasBlank = old[previous].drawsNothing
            if wasBlank, !blank { continue }
            let step = children[index].identityStep
            let key = key(step)
            // Written differently from last frame (a `ForEach` that began
            // resolving its rows ahead): its glide is under the old step.
            let oldStep = old[previous].step
            let hasRecord = animations.hasRecord(at: key)
            let holding = wasHeld[oldStep]
            let picture = holding ?? inFlight(hasRecord ? key : self.key(oldStep)) ?? old[previous].placement
            if !hasRecord {
                // Not moving, or a change nothing animates: drawn at its target.
                guard picture != targets[index], animation != nil else { continue }
                animations.settle(key, at: picture.animatable, nowNanos: nowNanos)
            }
            ask(key, for: index)
            guard blank, moving[index], !wasBlank || holding != nil else { continue }
            held[step] = picture
            presented[index] = picture
        }
    }

    /// For each of `children`, which of `old` it is: by step, in order where
    /// the children are the same ones in the same order (a layout that only
    /// moved), and otherwise by step and then by identity.
    func matches(of children: [ChildView], among old: [ChildPlacementEntry]) -> [Int?] {
        guard !old.isEmpty else { return [Int?](repeating: nil, count: children.count) }
        if old.count == children.count, old.indices.allSatisfy({ children[$0].hasIdentityStep(old[$0].step) }) {
            return Array(old.indices)
        }
        var byStep: [ChildIdentityStep: Int] = [:]
        var ambiguous: Set<ChildIdentityStep> = []
        for (index, entry) in old.enumerated() where byStep.updateValue(index, forKey: entry.step) != nil {
            ambiguous.insert(entry.step)
        }
        var matches = children.map { child -> Int? in
            let step = child.identityStep
            return ambiguous.contains(step) ? nil : byStep[step]
        }
        let unmatchedOld = Set(old.indices).subtracting(matches.compactMap { $0 })
        guard !unmatchedOld.isEmpty, matches.contains(nil) else { return matches }
        // The same child written another way: matched by where it renders.
        var byIdentity: [ViewIdentity: Int] = [:]
        for index in unmatchedOld {
            byIdentity[old[index].step.identity(under: context.identity)] = index
        }
        for index in children.indices where matches[index] == nil {
            let identity = children[index].identityStep.identity(under: context.identity)
            if let found = byIdentity.removeValue(forKey: identity) { matches[index] = found }
        }
        return matches
    }

    /// Where the picture of `entry`, a child as this container last laid it
    /// out, is now: where it is held, where a glide in flight has got to, or
    /// its old place.
    func picture(of entry: ChildPlacementEntry) -> ChildPlacement {
        wasHeld[entry.step] ?? inFlight(key(entry.step)) ?? entry.placement
    }

    /// Where each of `departing` is drawn while it leaves: where it was when
    /// it went — its old place, or where a glide in flight had got to — kept
    /// from then on, and stacked as it was. Each of `old` a slot stands for
    /// joins `stillHere`, which holds those of `old` the children are already.
    func departures(
        _ departing: [ChildView], kept: [ChildIdentityStep: (placement: ChildPlacement, zIndex: Double)],
        from old: [ChildPlacementEntry], claiming stillHere: inout Set<Int>
    ) -> [ChildIdentityStep: (placement: ChildPlacement, zIndex: Double)] {
        guard !departing.isEmpty else { return [:] }
        var departed: [ChildIdentityStep: (placement: ChildPlacement, zIndex: Double)] = [:]
        for child in departing {
            let step = child.identityStep
            if let placed = kept[step] {
                departed[step] = placed
                continue
            }
            // The slot is addressed as the view it stands for was — written
            // the same way where a splice resolved both, and otherwise found
            // by where it renders: a stack's only content is resolved ahead
            // when present and not when it is a slot.
            let unclaimed = old.indices.filter { !stillHere.contains($0) }
            var previous = unclaimed.first { old[$0].step == step }
            if previous == nil {
                let identity = step.identity(under: context.identity)
                previous = unclaimed.first { old[$0].step.identity(under: context.identity) == identity }
            }
            guard let previous else { continue }
            stillHere.insert(previous)
            departed[step] = (picture(of: old[previous]), old[previous].zIndex)
        }
        return departed
    }
}
