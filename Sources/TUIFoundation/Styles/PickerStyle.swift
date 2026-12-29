//  🖥️ TUI — A Terminal UI framework for Swift
//  PickerStyle.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - PickerStyle Protocol

/// The appearance and interaction style of a ``Picker``.
///
/// To configure the style for a single `Picker` or for every picker in a
/// view hierarchy, use the ``View/pickerStyle(_:)`` modifier.
///
/// ## Built-in Styles
///
/// | Style | Description |
/// |-------|-------------|
/// | ``automatic`` | Platform default — a drop-down menu in TUI. |
/// | ``menu`` | A collapsed control that opens a drop-down list. |
/// | ``inline`` | The options shown inline as a selectable list. |
/// | ``radioGroup`` | The options shown as a radio-button group. |
///
/// > Note: In TUI ``inline`` and ``radioGroup`` render identically — an
/// > inline list of radio options — because a terminal has no distinct
/// > inline-vs-grouped presentation. The separate styles exist so source
/// > written against SwiftUI keeps compiling. ``menu`` is genuinely
/// > different: it collapses to a single line and expands on demand.
///
/// ## Performance
///
/// Every built-in picker style conforms to `Equatable` so TUI can skip redundant
/// redraws for subtrees under ``TUI/View/pickerStyle(_:)``. Custom styles are
/// encouraged to conform as well; see <doc:KeepingYourAppFast>.
public protocol PickerStyle {}

// MARK: - Built-in Picker Styles

/// The default picker style, based on the picker's context: what
/// `PickerStyle.automatic` names, as in SwiftUI.
///
/// In TUI the default resolves to ``MenuPickerStyle`` — a collapsed
/// control that opens a drop-down list.
///
/// `Equatable` for the reason given under ``PickerStyle``: a memo below a value
/// the render cache cannot compare declines to cache.
public struct DefaultPickerStyle: PickerStyle, Equatable, Sendable {
    /// Creates a default picker style.
    public init() {}
}

// MARK: - Environment Key

extension EnvironmentValues {
    /// Environment key for the picker style.
    private struct PickerStyleKey: EnvironmentKey {
        static var defaultValue: any PickerStyle { DefaultPickerStyle() }
    }

    /// The picker style for this environment.
    ///
    /// Controls how ``Picker`` views render. Set via the
    /// ``View/pickerStyle(_:)`` modifier. Default: ``DefaultPickerStyle``.
    ///
    /// The render cache compares this value between frames to decide whether
    /// what it memoised below is still good, so a style that is not `Equatable`
    /// turns memoisation off in its subtree — see ``PickerStyle``.
    public var pickerStyle: any PickerStyle {
        get { self[PickerStyleKey.self] }
        set { self[PickerStyleKey.self] = newValue }
    }
}
