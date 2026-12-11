//  🖥️ TUI — A Terminal UI framework for Swift
//  FormScroller.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// MARK: - A grouped form's scroll view

// Probe: Tools/SwiftUIProbes/Tab into rows off screen (1110F). Fitting scroll content: SCROLL-FIT, design P4.
/// A form's laid-out rows, in a scroll view when the form is grouped.
///
/// A grouped form is a scroll view on macOS, as SwiftUI's is: content taller
/// than its space scrolls by the wheel and by the paging keys the focused
/// control leaves, and Tab onto a row below the visible area scrolls it in
/// (measured). So it
/// fills the space it is offered, as SwiftUI's does, and answers the scroll
/// modifiers written on it, `contentMargins` among them: around its sections,
/// and not passed on to them (measured). The scroll view is no Tab stop of its
/// own, as SwiftUI's is not: the form's controls are the stops, and the reveal
/// scrolls to whichever holds the focus.
///
/// A columns form is not one: Apple's `FormStyle.columns` is "a non-scrolling
/// form style", and the probe found no scroll view in it. Nor is a form of a
/// style of the app's own, which draws what its `makeBody` draws.
///
/// In a vertical scroll view's content, a grouped
/// form is no scroll view of its own: it is its sections' height, and the
/// scroll view around it scrolls it, reveals the control Tab reaches and
/// draws only its lines on screen. The scroll modifiers written on the form
/// then have no scroll view of its own to answer them.
struct _FormScroller<Content: View>: View {
    let content: Content
    @Environment(\.formStyle) private var style
    @Environment(\.fitsVerticalScrollContent) private var fitsScrollContent

    var body: some View {
        if let grouped = style as? GroupedFormStyle, fitsScrollContent {
            // When filling width, frame the pulled form at the leading edge
            // like its standalone scroll view. By default it hugs its content.
            if grouped.fillsWidth {
                content.transformEnvironment(\.contentMargins) { $0 = ContentMargins() }
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                content.transformEnvironment(\.contentMargins) { $0 = ContentMargins() }
            }
        } else if let grouped = style as? GroupedFormStyle {
            let scroller = ScrollView {
                content.transformEnvironment(\.contentMargins) { $0 = ContentMargins() }
            }
            .withoutFocusStop()
            if grouped.fillsWidth {
                scroller
            } else {
                scroller.huggingContentWidth()
            }
        } else {
            content
        }
    }
}
