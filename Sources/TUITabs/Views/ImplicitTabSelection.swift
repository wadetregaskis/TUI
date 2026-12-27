//  🖥️ TUI — A Terminal UI framework for Swift
//  ImplicitTabSelection.swift
//
//  Which tab a `TabView` built without a selection shows.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

// TAB-GONE b (owner, 2026-12-24): the shown tab stays shown when a tab before
// it goes, whatever SwiftUI does (not measured). See Deliberate deviations
// from SwiftUI.md.
/// Which tab a ``TabView`` built without a selection shows.
///
/// Such a tab's value is its place among the tabs, and the place is the next
/// tab's as soon as a tab before it goes. So the tab is remembered by what it
/// is told apart by, where it is written (``_RawTab/memoKey``), and its place
/// only says which tab to show once it has gone itself.
///
/// An object, so that the tab view can note where the shown tab has moved to
/// while it draws, which changes nothing on the screen, without asking for
/// another frame.
@MainActor
final class ImplicitTabSelection {
    /// What the shown tab is told apart by, or `nil` before the first drawing.
    private var key: AnyHashable?

    /// Its place among the tabs when last seen.
    private var place = 0

    /// The value of the tab to show among `tabs`: the one shown before,
    /// wherever it is now. If it has gone, the next that can be chosen from
    /// where it was, or else the last before there. At first, that is the
    /// first tab that can be chosen.
    ///
    /// A tab that is hidden, or no longer in the strip, has gone as one taken
    /// out of the tabs has: kept, its value named no tab the strip holds, and
    /// the tab view fell back to its first. A tab disabled while shown stays
    /// shown, as it does under a binding.
    func value(among tabs: [_RawTab]) -> AnyHashable {
        let kept = key.flatMap { key in
            tabs.firstIndex { $0.memoKey == key && !$0.isHidden && $0.placement != .sidebarOnly }
        }
        guard
            let index = kept ?? tabs.indices.first(where: { $0 >= place && Self.canBeChosen(tabs[$0]) })
                ?? tabs.lastIndex(where: Self.canBeChosen)
        else { return AnyHashable(0) }
        note(tabs[index], at: index)
        return tabs[index].value
    }

    /// Shows the tab whose value is `value`.
    func choose(_ value: AnyHashable, among tabs: [_RawTab]) {
        guard let index = tabs.firstIndex(where: { $0.value == value }) else { return }
        note(tabs[index], at: index)
    }

    private func note(_ tab: _RawTab, at index: Int) {
        key = tab.memoKey
        place = index
    }

    /// Whether the tab view may move to `tab` of itself: one a strip shows
    /// that isn't disabled.
    private static func canBeChosen(_ tab: _RawTab) -> Bool {
        !tab.isHidden && tab.placement != .sidebarOnly && !tab.isDisabled
    }
}
