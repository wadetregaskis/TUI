//  🖥️ TUI — A Terminal UI framework for Swift
//  FocusManager+Arrangement.swift
//
//  The focus across a resize that rearranges the controls
//  (`Documentation/Layout and scrolling/Scroll anchoring.md` §6): a
//  `ViewThatFits` draws the same controls in another of its candidates at
//  another size, and each candidate's controls are controls of their own, at
//  identities of their own. The focused one goes with the candidate it was in;
//  the focus goes to the same control in the candidate drawn now, rather than
//  to a neighbour, and the control it left gets it back when its candidate is
//  drawn again (`FocusManager+ResizedAway.swift`).
//
//  Created by Wade Tregaskis
//  License: MIT

extension FocusManager {
    /// Notes that a view drawing one of several arrangements of its content
    /// (`ViewThatFits`) drew another this pass than the last, on a pass a
    /// resize set off (``passIsResized``): the identity paths of the
    /// arrangement left and the one drawn.
    func noteArrangementChange(from left: String, to drawn: String) {
        resizeFocus.arrangementChanges.append((left, drawn))
    }

    /// The control that stands, in an arrangement drawn this pass, where
    /// `droppedID` stood in the arrangement it left
    /// (``noteArrangementChange(from:to:)``): of the same kind, in the place
    /// whose path below the arrangement ends most like the dropped one's — the
    /// same views around it, the same places among their siblings. `nil` where
    /// no arrangement changed around the dropped control, or nothing in the
    /// new one is like it.
    func arrangedTarget(of droppedID: String) -> RecoveryTarget? {
        guard passIsResized, !resizeFocus.arrangementChanges.isEmpty else { return nil }
        for change in resizeFocus.arrangementChanges {
            guard let left = droppedID.firstRange(of: change.left + "/") else { continue }
            let kind = droppedID[..<left.lowerBound]
            let below = droppedID[left.upperBound...].split(separator: "/")
            var best: (score: Int, element: Focusable, sectionID: String)?
            let ordered = activeSection.map { active in [active] + sections.filter { $0.id != active.id } } ?? sections
            for section in ordered {
                for element in section.focusables where element.canBeFocused {
                    let id = element.focusID
                    guard let drawn = id.firstRange(of: change.drawn + "/"), id[..<drawn.lowerBound] == kind else {
                        continue
                    }
                    let score = Self.sharedTail(below, id[drawn.upperBound...].split(separator: "/"))
                    if score > (best?.score ?? 0) { best = (score, element, section.id) }
                }
            }
            if let best { return RecoveryTarget(element: best.element, sectionID: best.sectionID) }
        }
        return nil
    }

    /// How many of the last steps of two identity paths are the same.
    ///
    /// A plain loop: `zip(lhs.reversed(), rhs.reversed()).prefix { $0 == $1 }.count`
    /// says the same but took the 6.2 type checker past the guard's limit.
    private static func sharedTail(_ lhs: [Substring], _ rhs: [Substring]) -> Int {
        var count = 0
        var left = lhs.endIndex
        var right = rhs.endIndex
        while left > lhs.startIndex, right > rhs.startIndex {
            left -= 1
            right -= 1
            guard lhs[left] == rhs[right] else { break }
            count += 1
        }
        return count
    }
}
