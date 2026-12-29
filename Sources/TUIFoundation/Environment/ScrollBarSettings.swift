//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollBarSettings.swift
//
//  What the person may choose of scrolling in TUI's own settings, as one
//  value each where the environment keeps it in parts, or lets only a
//  modifier write it: when scroll bars show, how wide they are, which kind of
//  indicator is drawn, and how far a step of the wheel scrolls.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIStyling

/// When scroll indicators show, as TUI's settings offer it: the placement
/// (``ScrollIndicatorPlacement``) and the visibility along both axes
/// (``ScrollIndicatorVisibility``) in one choice, as macOS's "Show scroll
/// bars" is.
package enum ScrollBarsShown: String, CaseIterable, Sendable {
    /// Over the content while the pointer is over the view, and beside it
    /// while the view has the focus.
    case onHoverOrFocus
    /// Beside the content, wherever there is more of it than fits: TUI's
    /// default.
    case whenNeeded
    /// Beside the content, even where all of it fits.
    case always
    /// Not at all.
    case never
}

extension EnvironmentValues {
    /// When scroll indicators show: read from, and written to, the placement
    /// and the two visibilities.
    package var scrollBarsShown: ScrollBarsShown {
        get {
            switch verticalScrollIndicatorVisibility {
            case .hidden, .never: .never
            case .visible: .always
            case .automatic: scrollIndicatorPlacement == .overContent ? .onHoverOrFocus : .whenNeeded
            }
        }
        set {
            let visibility: ScrollIndicatorVisibility =
                switch newValue {
                case .onHoverOrFocus, .whenNeeded: .automatic
                case .always: .visible
                case .never: .never
                }
            scrollIndicatorPlacement = newValue == .onHoverOrFocus ? .overContent : .besideContent
            verticalScrollIndicatorVisibility = visibility
            horizontalScrollIndicatorVisibility = visibility
        }
    }

    /// Whether vertical scroll bars are two cells wide, rather than one.
    package var hasWideScrollBars: Bool {
        get { scrollbarWidth > 1 }
        set { scrollbarWidth = newValue ? 2 : 1 }
    }

    /// Which indicator scrolling views draw, as ``scrollIndicatorStyle`` for
    /// the module that applies TUI's settings.
    package var scrollIndicatorStyleSetting: ScrollIndicatorStyle {
        get { scrollIndicatorStyle }
        set { scrollIndicatorStyle = newValue }
    }

    private struct MouseWheelScrollLinesKey: EnvironmentKey {
        static let defaultValue = ViewConstants.mouseWheelScrollLines
    }

    /// How many lines — or columns, sideways — a step of the mouse wheel
    /// scrolls: three, unless the person's settings say otherwise.
    package var mouseWheelScrollLines: Int {
        get { self[MouseWheelScrollLinesKey.self] }
        set { self[MouseWheelScrollLinesKey.self] = newValue }
    }
}
