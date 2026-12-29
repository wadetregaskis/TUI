//  🖥️ TUI — A Terminal UI framework for Swift
//  TimelineView.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUICore
import TUIView

// MARK: - TimelineView

/// A view that updates its content on a schedule.
///
/// The content closure receives the date it is being rendered for, and the view
/// re-renders itself at each of its schedule's later entries — asking the run
/// loop to wake exactly then, and nothing in between.
///
/// ```swift
/// TimelineView(.everyMinute) { context in
///     Text(context.date, style: .time)
/// }
/// ```
///
/// The date is the schedule's *entry*, not the instant of the render: with
/// ``TimelineSchedule/everyMinute`` it is the top of the current minute however
/// late in that minute the frame lands, so a clock never shows a time that
/// disagrees with the boundary it was drawn for. And a render between two
/// entries — one something else on the screen asked for — sees the same entry:
/// a `.animation(minimumInterval: 0.2)` timeline's content sees five dates a
/// second, whatever else draws.
///
/// An entry re-evaluates the content and nothing else that has not changed:
/// the views above a running timeline keep what their bodies built from one
/// entry to the next, and the views beside it are served from their memos, as
/// in SwiftUI (see the Render Cycle article, "Bodies Above a Running
/// Timeline").
///
/// A ``TimelineView`` costs nothing between entries. It declares one wake — the
/// next entry — and the run loop sleeps until then, so a clock ticking once a
/// minute renders once a minute rather than joining a poll. A schedule that
/// runs out of entries (an exhausted ``TimelineSchedule/explicit(_:)``, or a
/// paused ``TimelineSchedule/animation``) declares no wake at all, and the
/// screen goes fully idle.
public struct TimelineView<Schedule, Content> where Schedule: TimelineSchedule {
    /// What the content is being rendered for.
    public struct Context {
        // Verified on macOS: SwiftUI itself reports `.live` for every schedule on desktop.
        /// How often the view is being updated.
        ///
        /// SwiftUI reports a reduced cadence on a display in an always-on
        /// low-power state, so that content can drop its seconds hand. A
        /// terminal has no such state, so this is always ``live`` here. It
        /// exists so content written against SwiftUI compiles and reads the
        /// same.
        public enum Cadence: Comparable, Hashable, Sendable {
            /// Updating as often as the schedule asks.
            case live
            /// Updating about once a second.
            case seconds
            /// Updating about once a minute.
            case minutes
        }

        /// The schedule entry this render is for.
        public let date: Date

        /// The rate at which the view is being updated.
        public let cadence: Cadence
    }

    let schedule: Schedule
    let content: (TimelineViewDefaultContext) -> Content
}

/// The context type a ``TimelineView``'s content closure receives.
///
/// One concrete type rather than one per schedule, so a closure written for a
/// timeline can be handed to any of them.
public typealias TimelineViewDefaultContext = TimelineView<
    EveryMinuteTimelineSchedule, Never
>.Context

extension TimelineView where Content: View {
    /// Creates a view that updates on the given schedule.
    ///
    /// - Parameters:
    ///   - schedule: When to update — ``TimelineSchedule/everyMinute``,
    ///     ``TimelineSchedule/periodic(from:by:)``,
    ///     ``TimelineSchedule/explicit(_:)``, ``TimelineSchedule/animation``,
    ///     or your own ``TimelineSchedule``.
    ///   - content: Builds the content for the entry being rendered.
    public init(
        _ schedule: Schedule,
        @ViewBuilder content: @escaping (TimelineViewDefaultContext) -> Content
    ) {
        self.schedule = schedule
        self.content = content
    }
}

extension TimelineView: View where Content: View {
    public var body: some View {
        _TimelineViewCore(schedule: schedule, content: content)
    }

    /// What the core answers, as the default would: the core is a primitive.
    /// Stated here so that a view of another module whose body is a timeline
    /// view (`ProgressView`'s timer label, TUINumericControls') asks this
    /// conformance. Through the default, which that module inlines, it asked
    /// for the body's type, whose underlying core only this module can see,
    /// and looked it up at run time on every call (CONTRIBUTING.md, "Crossing
    /// a module boundary"). Naming the private core keeps this witness out of
    /// every other module.
    public static var _handsOverChildren: Bool { _TimelineViewCore<Schedule, Content>._handsOverChildren }
}

// MARK: - Core

/// The core's slot at its identity, in the reserved range
/// (`StateStorage.StateKey`): its content is drawn at the same identity, and
/// a composite content's `@State` counts from 0.
private enum StateIndex {
    /// The animation entry being shown (``HeldAnimationEntry``), a tracked value.
    static let heldEntry = -250
    /// The entry of a schedule of listed dates being shown
    /// (``HeldListedEntry``), a tracked value.
    static let heldListedEntry = -251
    /// The entries of the app's own schedule being walked
    /// (``HeldCustomEntries``), a tracked value.
    static let heldCustomEntries = -252
}

/// An animation schedule's entry, and the end of the lattice period it is the
/// entry of: the instant, on the frame clock, the timeline's next wake is.
///
/// A class, tracked once and changed in place: a tracked value set again tells
/// the state storage's prune that something changed, and a timeline sets its
/// entry at every frame it moves.
private final class HeldAnimationEntry {
    var periodEnd: Int64
    var frameTicks: Int
    var entry: Date
    var next: Date?

    init(periodEnd: Int64, frameTicks: Int, entry: Date, next: Date?) {
        self.periodEnd = periodEnd
        self.frameTicks = frameTicks
        self.entry = entry
        self.next = next
    }
}

/// The entry of a schedule of listed dates (``ListedTimelineSchedule``) that
/// a timeline is showing, and when the timeline first resolved it: the dates
/// that have arrived since are the ones that move it on.
///
/// A class, changed in place, as ``HeldAnimationEntry`` is.
private final class HeldListedEntry {
    var entry: Date
    var appeared: Date

    init(entry: Date, appeared: Date) {
        self.entry = entry
        self.appeared = appeared
    }
}

/// Resolves the schedule against the clock, declares the next wake, and renders
/// the content the schedule's current entry produces.
private struct _TimelineViewCore<Schedule: TimelineSchedule, Content: View>: View, Renderable,
    Layoutable
{
    let schedule: Schedule
    let content: (TimelineViewDefaultContext) -> Content

    var body: Never { fatalError("_TimelineViewCore renders via Renderable") }

    /// The entry to render for, and the instant to wake at next.
    ///
    /// The entry is the schedule's *first* — a schedule is responsible for
    /// starting its sequence at the entry a view should be showing, which is
    /// how `everyMinute` puts a clock in the right minute on its first frame.
    /// (Measured against SwiftUI, which shows the first entry even when the
    /// whole schedule is in the past or the future.) The wake is the first
    /// entry strictly after `now`; there may be none, and then the view is
    /// finished changing.
    ///
    /// `entry` is `nil` when the schedule produced nothing at all — a paused
    /// ``AnimationTimelineSchedule`` — and the content is then rendered for
    /// `now`, which is not an entry: nothing about the view moved with it.
    private func resolve(now: Date) -> (entry: Date?, next: Date?) {
        var entry: Date?
        for date in schedule.entries(from: now, mode: .normal) {
            if entry == nil { entry = date }
            if date > now { return (entry ?? date, date) }
        }
        return (entry, nil)
    }

    /// The context the content is built with, the next wake, and the context
    /// it is measured and rendered in.
    ///
    /// The content is a function of the entry, and the entry is moved by the
    /// clock, which no memo keys on and no write reports. So the entry is
    /// NOTED at this identity, as an environment modifier notes the value it
    /// injects, and a moved entry drops what the cache holds below it: a
    /// `ForEach` row reading `timeline.date` — a list of "5 min ago" stamps
    /// under `.everyMinute` — is memoised by its element, which the clock does
    /// not move, and was served as the first entry drew it for as long as the
    /// list was on screen. Whichever walk sees the move first clears, once —
    /// and the note answers the later walks without comparing, which is sound
    /// only because every walk of the frame resolves the same entry, against
    /// the frame's one date (``frameDate(_:)``).
    ///
    /// Sizes go too: a row's text is the date's. That moves the cache's
    /// size-clear generation, so every windowed stack on the page re-checks the
    /// width it keeps against its widest row — under an `.animation` schedule,
    /// on every frame. A known cost; scoping the challenge to this timeline's
    /// subtree is a planned follow-up. And the depth goes up for the
    /// content, as an `AnyView`'s does, so a timeline whose content is another
    /// timeline — both drawn at this identity — notes under a slot of its own.
    private func timelineContext(
        now: Date, noting context: RenderContext
    ) -> (TimelineViewDefaultContext, next: Date?, content: RenderContext) {
        let (entry, next) = heldResolution(now: now, context: context)
        var contentContext = context
        contentContext.environmentApplicationDepth += 1
        if let entry, let cache = context.renderCache,
            case .changed = cache.noteAppliedEnvironment(
                entry, identity: context.identity, keyPath: \TimelineViewDefaultContext.date,
                depth: context.environmentApplicationDepth)
        {
            // The content and what is below it, not what contains it: an
            // ancestor drawn with this timeline asked for its wake, which no
            // memo stores, so none holds a picture of the entry that moved. A
            // view sharing an ancestor's identity — the base of the
            // `.background` this timeline is drawn in — did not draw the
            // entry at all, and was dropped and drawn again at every entry.
            cache.clearAffected(by: context.identity, includingAncestors: false)
        }
        return (TimelineViewDefaultContext(date: entry ?? now, cadence: .live), next, contentContext)
    }

    // Reported in fun's TUI-FEEDBACK.md, M2 item 4.
    /// ``resolve(now:)``, held between an animation schedule's entries.
    ///
    /// An animation schedule's entries count from the date they are asked
    /// from, so resolved afresh at every render its first entry is that
    /// render's own date: a `.animation(minimumInterval: 0.2)` timeline beside
    /// a 60 Hz one, or below anything else drawn sixty times a second, saw a
    /// new date at every frame, and its content stepped at the faster rate.
    /// SwiftUI hands the content the
    /// schedule's current entry, and a re-evaluation between two entries sees
    /// the same date. So the entry a render resolves is kept at this identity
    /// with the end of the lattice period it fell in — the instant the
    /// timeline's wake is asked for — and every render before that instant is
    /// handed it again. A schedule that counts from an anchor of its own
    /// (`periodic`, `everyMinute`) resolves to the same entry anywhere between
    /// two of them, and is resolved as it stands. One that names its dates
    /// (`explicit`) keeps its place among them
    /// (``listedResolution(now:context:)``), and an app's own keeps its place
    /// in what it answered first (``customResolution(now:context:)``).
    private func heldResolution(now: Date, context: RenderContext) -> (entry: Date?, next: Date?) {
        guard let frameTicks = (schedule as? AnimationTimelineSchedule)?.frameTicks,
            context.renderCache?.frameDate != nil, let storage = context.stateStorage
        else {
            // Asked second: an animation schedule is the one resolved at
            // every frame, and it is told by its type alone.
            if schedule is any ListedTimelineSchedule { return listedResolution(now: now, context: context) }
            if schedule is any AnchoredTimelineSchedule || schedule is AnimationTimelineSchedule { return resolve(now: now) }
            return customResolution(now: now, context: context)
        }
        let periodEnd = AnimationClock.nanoseconds(
            ofNextTickMultiple: frameTicks, after: context.environment.frameNowNanos)
        let key = StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.heldEntry)
        let held: HeldAnimationEntry? = storage.trackedValue(for: key)
        // Held while the frame clock is inside the period AND the wall clock
        // has not reached the entry after it: a harness that stamps dates on
        // a frame clock that stands still (`Stress --bench`) froze the date,
        // and a size kept until the next entry lapsed at every frame.
        if let held, held.periodEnd == periodEnd, held.frameTicks == frameTicks,
            held.next.map({ now < $0 }) ?? true
        {
            return (held.entry, held.next)
        }
        let fresh = resolve(now: now)
        guard let entry = fresh.entry else { return fresh }
        if let held {
            held.periodEnd = periodEnd
            held.frameTicks = frameTicks
            held.entry = entry
            held.next = fresh.next
        } else {
            storage.setTrackedValue(
                HeldAnimationEntry(periodEnd: periodEnd, frameTicks: frameTicks, entry: entry, next: fresh.next),
                for: key)
        }
        return fresh
    }

    // Measured on macOS 15.8 in an `NSHostingView` in no window, so for the
    // first evaluation only: `Tools/SwiftUIProbes/Explicit timeline entries/explicit.swift`.
    /// The entry of a schedule of listed dates, which answers every date it
    /// has wherever it is asked from: its first is the first of them all, and
    /// resolved as the other schedules are, the timeline was woken at each
    /// date and showed the first for ever.
    ///
    /// So the entry shown is kept at this identity with the instant it was
    /// first resolved, and the latest date to have arrived since then replaces
    /// it. The first resolution answers what SwiftUI's first evaluation does:
    /// the latest date that has passed where one is still ahead, the first
    /// date where none has passed, and where all have, the last but one (or
    /// the only one). A date already behind a timeline when it appears never
    /// moves it. Dates that no longer hold the entry kept are another
    /// schedule, resolved afresh.
    private func listedResolution(now: Date, context: RenderContext) -> (entry: Date?, next: Date?) {
        let key = StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.heldListedEntry)
        // Kept by hand: nothing else need mark this identity, and a place
        // forgotten at the end of each pass is resolved afresh at the next,
        // which is the first date for ever again, or the last but one.
        context.stateStorage?.markActive(context.identity)
        let held: HeldListedEntry? = context.stateStorage?.trackedValue(for: key)
        var first: Date?
        var last: Date?
        var lastButOne: Date?
        var arrived: Date?
        var next: Date?
        var holdsHeld = false
        for date in schedule.entries(from: now, mode: .normal) {
            if first == nil { first = date }
            if date == held?.entry { holdsHeld = true }
            guard date <= now else {
                next = date
                break
            }
            (lastButOne, last) = (last, date)
            if let held, date > held.appeared { arrived = date }
        }
        guard let first else { return (nil, nil) }
        if let held, holdsHeld {
            if let arrived { held.entry = arrived }
            return (held.entry, next)
        }
        let entry = next == nil ? lastButOne ?? last ?? first : last ?? first
        if let held {
            (held.entry, held.appeared) = (entry, now)
        } else {
            context.stateStorage?.setTrackedValue(HeldListedEntry(entry: entry, appeared: now), for: key)
        }
        return (entry, next)
    }

    /// The entry of a schedule of the app's own, whose entries are asked for
    /// once and walked: one that counts from the date it is asked from, asked
    /// at every draw, started again at each and never reached its third.
    private func customResolution(now: Date, context: RenderContext) -> (entry: Date?, next: Date?) {
        guard let storage = context.stateStorage else { return resolve(now: now) }
        let key = StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.heldCustomEntries)
        // Kept by hand, as ``listedResolution(now:context:)`` does.
        storage.markActive(context.identity)
        if let held: HeldCustomEntries<Schedule> = storage.trackedValue(for: key), held.areEntries(of: schedule) {
            held.advance(to: now)
            return (held.entry, held.next)
        }
        let fresh = HeldCustomEntries(schedule, from: now)
        storage.setTrackedValue(fresh, for: key)
        return (fresh.entry, fresh.next)
    }

    /// The instant the schedule is resolved against: the FRAME's wall clock,
    /// stamped once beside its monotonic `frameNowNanos` (`RenderCache.frameDate`),
    /// and the clock itself only where nothing stamps frames.
    ///
    /// Not the clock at each read. The measure and the render each read it for
    /// themselves, and a frame that began just before an entry boundary measured
    /// the entry before it and drew the one after it: a timer laid out for "9s"
    /// drew "10s" into its two cells, "1…". And the wake was counted from the
    /// render's read but added to the frame's instant, so it fired early by
    /// however far into the frame the render had got, and the next frame began
    /// just short of the boundary it was woken for — ready to straddle it again.
    private func frameDate(_ context: RenderContext) -> Date {
        context.renderCache?.frameDate ?? Date()
    }

    /// Declares a MEASURE of a timeline with an entry still ahead, and the
    /// instant that entry moves
    /// (``VolatileReadTracker/recordClockedRead(movingAt:)``): its size is its
    /// current entry's, and the clock moves the entry without anything a memo
    /// keys on moving. The render declares itself through the wake it
    /// requests, but a measure requests nothing (`requestWake` is a no-op while
    /// measuring), so the cross-frame size memo above a `.equatable()` view or
    /// a `ForEach` row stored the first entry's size and served it at every
    /// later one — a timer counting from "9s" to "100s" was laid out two cells
    /// wide and drew "1…". A finished timeline declares nothing: its entry can
    /// no longer move, and its size is safe to keep.
    ///
    /// Both ways a timeline is measured declare: through ``sizeThatFits(proposal:context:)``,
    /// and by being rendered under `isMeasuring` — a plain `Button` measures
    /// its label that way, so a timer in one went undeclared.
    ///
    /// Not a volatile read, which would keep the pulse clock running for a
    /// timeline that wakes once a minute; and it costs the per-pass measure
    /// memo too, above a live timeline, since the two gates count the same
    /// reads — the price the viewport read already pays. The two memos that
    /// keep one width for a whole collection (a windowed stack's widest row, a
    /// hugging `List`'s) keep it until `next` instead, because refusing it
    /// walks every row on every frame.
    private func declareMeasure(next: Date?, context: RenderContext) {
        guard let next else { return }
        context.environment.volatileReadTracker?.recordClockedRead(movingAt: next)
    }

    /// The timeline is exactly its content, flexibility included — forwarded
    /// rather than measured by rendering, so a flexible child stays flexible.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        let (timeline, next, contentContext) = timelineContext(now: frameDate(context), noting: context)
        declareMeasure(next: next, context: context)
        let built = RenderObservation.observingBodyClosure(of: Self.self, context: context) { content(timeline) }
        return measureChild(built, proposal: proposal, context: contentContext)
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let now = frameDate(context)
        let (timeline, next, contentContext) = timelineContext(now: now, noting: context)
        if context.isMeasuring { declareMeasure(next: next, context: context) }
        if let next {
            // Said apart from the wake's side effect, so the composites above
            // keep their bodies to this entry from the last (`FrameBodyKeep`).
            if !context.isMeasuring {
                context.environment.volatileReadTracker?.recordTimelineWake()
                context.renderCache?.plainMemo.frameBodies.noteLiveTimeline()
            }
            // One wake, for the next entry only. The frame it produces declares
            // the one after it, so an irregular schedule stays exact and a
            // finished one stops asking.
            let token = "timeline-\(context.identity.path)"
            if let frameTicks = (schedule as? AnimationTimelineSchedule)?.frameTicks {
                // An animation schedule's pace is the framework's frame rate, not
                // dates the app chose, so it wakes where the next frame of its
                // lattice begins, as every other animation of whole ticks does,
                // rather than a sixtieth after whenever this render landed. The
                // content still saw the frame's own date.
                context.requestWake(
                    token: token,
                    atNanos: AnimationClock.nanoseconds(
                        ofNextTickMultiple: frameTicks, after: context.environment.frameNowNanos))
            } else {
                context.requestWake(token: token, afterSeconds: next.timeIntervalSince(now))
            }
        }
        let built = RenderObservation.observingBodyClosure(of: Self.self, context: context) { content(timeline) }
        return TUIView.renderToBuffer(built, context: contentContext)
    }
}
