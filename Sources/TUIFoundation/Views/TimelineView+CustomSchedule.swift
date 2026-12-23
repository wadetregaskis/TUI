//  🖥️ TUI — A Terminal UI framework for Swift
//  TimelineView+CustomSchedule.swift
//
//  A timeline on a schedule of the app's own: its entries are asked for once
//  and walked, as SwiftUI does.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

/// The entries of an app's own schedule that a timeline is walking: the one it
/// shows and the next, and the rest to be read.
///
/// A class, tracked once and changed in place, as `HeldAnimationEntry` is.
final class HeldCustomEntries<Schedule: TimelineSchedule> {
    private let schedule: Schedule
    private var rest: Schedule.Entries.Iterator
    private(set) var entry: Date?
    private(set) var next: Date?

    // Measured on macOS 15.8, 2026-12-23, a view in a window: entries asked for
    // once, from the date the timeline appeared; a draw between two gets the
    // one it had; a schedule with another value is asked from that moment.
    /// Asks `schedule` for its entries from `now`, the only time it is asked.
    init(_ schedule: Schedule, from now: Date) {
        self.schedule = schedule
        rest = schedule.entries(from: now, mode: .normal).makeIterator()
        next = rest.next()
        // Shown however far ahead it is.
        entry = next
        advance(to: now)
    }

    /// Shows the last entry `now` has reached.
    func advance(to now: Date) {
        while let reached = next, reached <= now {
            entry = reached
            next = rest.next()
        }
    }

    /// Whether these are the entries of `other`, as far as its value tells.
    func areEntries(of other: Schedule) -> Bool { Self.isSame(schedule, other) }

    /// Whether two values of a type that need not be `Equatable` are the same:
    /// by `==` where they are, and else by what they hold. A closure is taken
    /// for the same, since nothing tells: a schedule with one in it that was
    /// taken for another at each draw would never reach its second entry.
    private static func isSame(_ left: Any, _ right: Any) -> Bool {
        if let left = left as? any Equatable { return left.isEqual(to: right) }
        guard type(of: left) == type(of: right) else { return false }
        if type(of: left) is AnyClass { return (left as AnyObject) === (right as AnyObject) }
        let (lefts, rights) = (Mirror(reflecting: left).children, Mirror(reflecting: right).children)
        return lefts.count == rights.count
            && zip(lefts, rights).allSatisfy { $0.label == $1.label && isSame($0.value, $1.value) }
    }
}
