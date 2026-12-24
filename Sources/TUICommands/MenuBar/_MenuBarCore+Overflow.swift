//  🖥️ TUI — A Terminal UI framework for Swift
//  _MenuBarCore+Overflow.swift
//
//  A menu bar wider than the terminal: the menus that don't fit go in one
//  last menu, "More »", as its submenus.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// The owner's T6 (2026-12-23): "putting the ones that don't fit into a menu
// that shows them as submenus … only it's not all or nothing". Until then the
// row scrolled to the title the keyboard was on, with a « and a » at its ends:
// the owner took the hidden menus for missing, so a sign alone is not enough,
// and the menu is titled in words wherever they fit.
/// How many of the bar's menus have their titles in the row, and what the menu
/// holding the rest is titled, if there is one.
///
/// The titles stay in their order from the start of the row, each whole, and
/// the overflow menu comes after the last of them. Where not even the first
/// fits beside it, every menu is in it, and it is the bar.
struct MenuBarFit: Equatable {
    /// How many menus, from the first, have a title of their own in the row.
    let shown: Int

    /// Which of the overflow menu's titles is drawn after them, or `nil` where
    /// every menu fits and there is none.
    let overflow: OverflowTitle?

    /// What the overflow menu is titled.
    enum OverflowTitle: Int, CaseIterable {
        /// "More »", beside other titles.
        case more
        /// "Menu »", on its own.
        case menu
        /// "»" with a cell on each side, on its own where the words don't fit.
        case sign
        /// "»" and nothing else, in a row narrower than that.
        case bareSign
    }

    /// The fit of titles `widths` wide, their cell on each side included, in a
    /// row `width` columns wide, the overflow menu's titles being
    /// `overflowWidths` wide.
    init(widths: [Int], overflowWidths: (OverflowTitle) -> Int, width: Int) {
        var used = widths.reduce(0, +)
        guard used > width else {
            self.init(shown: widths.count, overflow: nil)
            return
        }
        let room = width - overflowWidths(.more)
        var shown = widths.count
        while shown > 0, used > room {
            shown -= 1
            used -= widths[shown]
        }
        guard shown == 0 else {
            self.init(shown: shown, overflow: .more)
            return
        }
        let alone = [OverflowTitle.menu, .sign].first { overflowWidths($0) <= width }
        self.init(shown: 0, overflow: alone ?? .bareSign)
    }

    init(shown: Int, overflow: OverflowTitle?) {
        self.shown = shown
        self.overflow = overflow
    }
}

extension _MenuBarCore {
    /// The key among the bar's of the overflow menu after `shown` titles,
    /// which no other menu's is (``ResolvedCommandMenu/key``). It holds other
    /// menus where the terminal narrowed or widened, and is then another menu:
    /// open, it closes, rather than show a different submenu open in it.
    static func overflowKey(after shown: Int) -> String { "overflow.\(shown)" }

    /// Where the overflow menu's title is drawn: one identity a title, as each
    /// of the others has (``TitleLabel``).
    private enum OverflowLabel {}

    /// The overflow menu's `title`, drawn, in reverse if the menu is `lit`.
    func overflowLine(_ title: MenuBarFit.OverflowTitle, lit: Bool, context: RenderContext) -> String {
        // Drawn plain to be measured and then lit, in one pass: two identities.
        let index = title.rawValue * 2 + (lit ? 1 : 0)
        let place = context.withChildIdentity(type: OverflowLabel.self, index: index)
        let service = LocalizationService.shared
        let words: String
        switch title {
        case .more: words = service.string(for: LocalizationKey.Menu.overflow) + " »"
        case .menu: words = service.string(for: LocalizationKey.Menu.overflowAll) + " »"
        case .sign, .bareSign: words = "»"
        }
        return line(chunk(Text(verbatim: words), open: lit, padded: title != .bareSign, context), at: place)
    }

    /// The overflow menu holding `hidden`, titled `names`, after the `shown`
    /// menus with titles of their own: a submenu for each,
    /// in the bar's order.
    ///
    /// A menu of the bar's like any other, so the keys and the pointer reach
    /// it as they reach the rest, and its rows are the menu engine's submenu
    /// rows, so →, ← and the pointer go in and out of them as they do in every
    /// menu. Each submenu's items are the menu's own (``_CommandMenuItems``),
    /// with its dividers, checks and keys.
    func overflowMenu(
        of hidden: [ResolvedCommandMenu], names: [String], after shown: Int, appName: String
    ) -> ResolvedCommandMenu {
        let rows = zip(hidden, names).map { menu, name in
            let row = _MenuSubmenuRow(
                label: title(of: menu, appName: appName), items: _CommandMenuItems(groups: menu.groups),
                commandMenu: name)
            return CommandItems(
                view: AnyView(row), children: { resolveChildViews(from: row, context: $0) }, key: menu.key, areOwn: true)
        }
        return ResolvedCommandMenu(title: .overflow, groups: [rows], key: Self.overflowKey(after: shown))
    }
}

extension _MenuBarCore.TitleRow {
    /// Opens menu `index` of all the scene's menus from the keyboard, its first
    /// item highlighted: under its own title, or, where it has none, as the
    /// overflow menu's submenu, with that menu open round it.
    @MainActor
    func open(menu index: Int, in state: MenuBarState) {
        if let overflowTitle, index >= overflowTitle {
            state.open(overflowTitle, submenu: index - overflowTitle)
        } else {
            state.open(index, withSelection: true)
        }
    }
}
