//  🖥️ TUI — A Terminal UI framework for Swift
//  LifecycleManager+DisappearOrder.swift
//
//  The order the views that leave in one frame run their `onDisappear` in:
//  each after the views inside it — a presentation's content counting as
//  inside the view it was presented from — and views side by side in the
//  order they were drawn.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIView

extension LifecycleManager {
    /// Notes that the content presented at `presented` — a sheet's, a cover's,
    /// a popover's — is inside the view at `base`, the one the presentation
    /// was written on, for the order of their `onDisappear`s
    /// (``disappearanceOrder(of:drawnOrder:nesting:)``). Asked by a presenter
    /// on every frame it draws its content.
    ///
    /// Its presenter draws the two side by side, the view first, so by their
    /// identities the content is beside the view, not in it, and its
    /// `onDisappear` would run after the view's. SwiftUI runs it first.
    package func notePresentedContent(at presented: ViewIdentity, inside base: ViewIdentity) {
        currentNesting[presented.path] = base.path
    }

    // Probes: Tools/SwiftUIProbes/Stacked presentations (HUNT-PRESENT) step 3, and
    // Tools/SwiftUIProbes/Navigation identities (H-69) 3A and 3C.
    /// `disappeared`, in the order their callbacks run: each view after the
    /// views inside it, and the rest in the order the frame before drew them
    /// (`drawnOrder`, each token where it was first drawn).
    ///
    /// SwiftUI's order, as measured: a sheet dismissed with a sheet presented
    /// from it up runs the inner content's `onDisappear` first, then the
    /// outer's, and a navigation stack popped by two screens at once runs the
    /// lower screen's first. It was the order of a `Set`, which changes from run
    /// to run.
    ///
    /// What is inside what is read from the tokens: a lifecycle modifier's
    /// token is its kind, a dash, and its own place, one step below the view
    /// it is written on (`LifecyclePlace`); any other
    /// token keys the view at its path. A view's path begins with the path of
    /// every view it is drawn inside, followed by `/` or `#` — except
    /// presented content, whose place `nesting` gives
    /// (``notePresentedContent(at:inside:)``).
    static func disappearanceOrder(
        of disappeared: Set<String>, drawnOrder: [String], nesting: [String: String]
    ) -> [String] {
        var drawn: [String] = []
        drawn.reserveCapacity(disappeared.count)
        var seen = Set<String>()
        for token in drawnOrder where disappeared.contains(token) && seen.insert(token).inserted {
            drawn.append(token)
        }
        // A token the order lacks, which nothing should leave: last, in an
        // order that does not change from run to run.
        if drawn.count < disappeared.count {
            drawn.append(contentsOf: disappeared.subtracting(seen).sorted())
        }
        // The drawing order is the walk's: a view before the views inside it,
        // and presented content after the view it was presented from and
        // everything else inside that. Each waits on the stack until the next
        // token is not inside it.
        var ordered: [String] = []
        ordered.reserveCapacity(drawn.count)
        var open: [(token: String, path: String)] = []
        for token in drawn {
            let path = nestedPath(identityPath(of: token), nesting: nesting)
            while let top = open.last, !isInside(path, top.path) {
                ordered.append(top.token)
                open.removeLast()
            }
            open.append((token, path))
        }
        while let top = open.popLast() { ordered.append(top.token) }
        return ordered
    }

    /// The identity path of the view `token` keys: what follows its kind's
    /// dash, and for a lifecycle modifier's, less a task's generation
    /// (`-gen<n>`, `TaskModifier`) and the modifier's own step.
    private static func identityPath(of token: String) -> String {
        guard let dash = token.firstIndex(of: "-") else { return "" }
        var path = token[token.index(after: dash)...]
        guard lifecycleKinds.contains(token[..<dash]) else { return String(path) }
        if let last = path.lastIndex(of: "-") {
            let suffix = path[path.index(after: last)...]
            if suffix.hasPrefix("gen"), suffix.count > 3, suffix.dropFirst(3).allSatisfy({ ("0"..."9").contains($0) }) {
                path = path[..<last]
            }
        }
        if let step = path.lastIndex(of: "/") { path = path[..<step] }
        return String(path)
    }

    /// The kinds of the lifecycle modifiers' tokens (`LifecyclePlace.token`).
    private static let lifecycleKinds: Set<Substring> = ["appear", "disappear", "task"]

    /// `path` with each presented content it is in moved inside the view it
    /// was presented from: the innermost first, and then the one that view is
    /// in, and so on out. Bounded by the table's size.
    private static func nestedPath(_ path: String, nesting: [String: String]) -> String {
        guard !nesting.isEmpty else { return path }
        var path = path
        for _ in 0...nesting.count {
            // The innermost presentation the path is in: the longest prefix.
            var innermost: (presented: String, base: String)?
            for (presented, base) in nesting
            where presented.count > innermost?.presented.count ?? -1
                && (path == presented || isInside(path, presented))
            {
                innermost = (presented, base)
            }
            guard let innermost else { break }
            path = innermost.base + "/\u{2937}" + path.dropFirst(innermost.presented.count)
        }
        return path
    }

    /// Whether the view at `path` is drawn inside the one at `outer`: its path
    /// goes on from `outer`'s past a `/`, or a `#` (a branch of it). Two tokens
    /// of one view (its `onDisappear` and its `.task`) are not inside each
    /// other.
    private static func isInside(_ path: String, _ outer: String) -> Bool {
        guard !outer.isEmpty, path.utf8.count > outer.utf8.count, path.utf8.starts(with: outer.utf8) else {
            return false
        }
        let next = path.utf8[path.utf8.index(path.utf8.startIndex, offsetBy: outer.utf8.count)]
        return next == UInt8(ascii: "/") || next == UInt8(ascii: "#")
    }
}
