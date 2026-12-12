//  🖥️ TUI — A Terminal UI framework for Swift
//  MenuItemTitles.swift
//
//  The titles of a run of controls, as a menu names them: what macOS titles
//  the submenu of an unlabelled control group with. Measured on macOS 15.8,
//  `Tools/SwiftUIProbes/Control groups in menus/groups.out`: the controls'
//  titles joined by " / " (`U1 / U2`), each control's the first text of its
//  label; a control whose label is an image alone, or a `Label` drawn
//  `.iconOnly`, adds nothing; and a group none of whose controls has a title is
//  a submenu with an empty one.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// MARK: - A control's title

/// A control a menu can name by its title.
@MainActor
package protocol MenuItemTitled {
    /// The control's title as a menu names it, read under `context`, or `nil`
    /// where its label has no words: an image alone, say.
    func menuItemTitle(in context: RenderContext) -> String?
}

@MainActor extension Button: MenuItemTitled {
    package func menuItemTitle(in context: RenderContext) -> String? {
        guard let labelView else {
            let words = context.spelled(localizedTitle?.relocalizedWords(in: context) ?? label)
            return words.isEmpty ? nil : words
        }
        return menuItemWords(ofLabel: labelView, in: context)
    }
}

@MainActor extension Toggle: MenuItemTitled {
    package func menuItemTitle(in context: RenderContext) -> String? {
        menuItemWords(ofLabel: label, in: context)
    }
}

/// The words a menu names a control by, from its `label`: the first text in
/// it, read under `context` and any modifiers on the way in. `nil` for a label
/// with none to read — an image alone, or a ``Label`` drawn ``IconOnlyLabelStyle``.
/// A view of the app's own, which this does not look into, is drawn as a
/// measure and its first line read.
@MainActor
package func menuItemWords(ofLabel label: any View, in context: RenderContext) -> String? {
    var current = label
    var reached = context
    while true {
        if let text = current as? Text {
            let words = reached.spelled(text.reading(in: reached).content)
            return words.isEmpty ? nil : words
        }
        if current is Image { return nil }
        if let titled = current as? any LabelTitled {
            if reached.environment.labelStyle is IconOnlyLabelStyle { return nil }
            current = titled.labelTitle
        } else if let wrapper = current as? any SingleContentWrapper {
            reached = wrapper.wrappedContentContext(reached) ?? reached
            current = wrapper.wrappedContent
        } else if let row = current as? any _ValueMemoWrapping {
            current = row.memoizedContent
        } else if let erased = current as? AnyView {
            current = erased.erasedView
        } else if current is any ChildViewProvider {
            // Several views, `Text("a"); Text("b")`: the first that has words.
            return resolveChildViews(from: current, context: reached).lazy
                .compactMap { menuItemWords(ofLabel: $0.wrappedView, in: reached) }.first
        } else {
            var measure = reached
            measure.isMeasuring = true
            let line = LazyListRowContent.typeSelectText(drawnIn: TUIView.renderToBuffer(current, context: measure))
            return line?.isEmpty == false ? line : nil
        }
    }
}

// MARK: - A run of controls' titles

/// The titles of the controls among `content`'s members, in order, each the
/// control's own (``MenuItemTitled``) seen through any modifiers on it.
/// Members that are no such control, and controls with no words, add nothing.
@MainActor
package func menuItemTitles(of content: some View, in context: RenderContext) -> [String] {
    // A throwaway walk, with no render cache, as a dialog reads its buttons
    // (`alertActions(from:in:)`): nothing it passes is memoised.
    var scope = context.withChildIdentity(type: MenuItemTitlesID.self)
    scope.renderCache = nil
    scope.environment.renderCache = nil
    var titles: [String] = []
    for group in subviewGroups(of: content, in: scope) {
        for member in group.members {
            var current = member.memberView
            var walk = scope
            while true {
                if let titled = current as? any MenuItemTitled {
                    if let title = titled.menuItemTitle(in: walk) { titles.append(title) }
                    break
                }
                if let wrapper = current as? any SingleContentWrapper {
                    walk = wrapper.wrappedContentContext(walk) ?? walk
                    current = wrapper.wrappedContent
                } else if let row = current as? any _ValueMemoWrapping {
                    current = row.memoizedContent
                } else {
                    break
                }
            }
        }
    }
    return titles
}

/// The identity step ``menuItemTitles(of:in:)`` reads a run of controls under.
private enum MenuItemTitlesID {}

// MARK: - The label

/// A menu row's label that names it by the titles of the controls in `content`,
/// joined by " / ", as macOS titles the submenu of an unlabelled control group.
nonisolated package struct _MenuItemTitlesLabel<Content: View>: View, Renderable, Layoutable {
    let content: Content

    /// The memberwise initializer, spelled out because the synthesized one is
    /// internal and TUIMenus makes these, for a `ControlGroup`.
    package init(content: Content) {
        self.content = content
    }

    @MainActor package var body: Never {
        fatalError("_MenuItemTitlesLabel renders via Renderable")
    }

    @MainActor package func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(title(in: context), proposal: proposal, context: context)
    }

    @MainActor package func renderToBuffer(context: RenderContext) -> FrameBuffer {
        TUIView.renderToBuffer(title(in: context), context: context)
    }

    /// The joined titles, as written: they were read in the language and
    /// spelling the row is drawn in.
    @MainActor private func title(in context: RenderContext) -> Text {
        Text(verbatim: menuItemTitles(of: content, in: context).joined(separator: " / "))
    }
}
