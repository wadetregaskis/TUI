//  🖥️ TUI — A Terminal UI framework for Swift
//  ValuePreference.swift
//
//  TUI's own settings that are a choice among several values rather than a
//  check: the text cursor's shape, how fast the focus breathes, what a click
//  in a scroll bar does. Each one's values, and where it is in the frame's
//  environment.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation
import TUIStyling

/// A setting chosen from a list, in the View menu and the settings panel, for
/// the rest of the run (``ViewPreferenceOverrides``): a name
/// (``SettingValue/identifier(_:)``) or a number
/// (``SettingValue/number(_:)``), each held in the frame's environment.
package enum ValuePreference: CaseIterable, Hashable, Sendable {
    /// ``EnvironmentValues/textCursorStyle``'s shape.
    case textCursorShape
    /// ``EnvironmentValues/textCursorStyle``'s animation. Any choice of the
    /// person's here goes over the computer's own "does not blink".
    case textCursorAnimation
    /// How fast the text cursor blinks or pulses, as a multiple of TUI's own
    /// rate (``EnvironmentValues/indicatorAnimationSpeeds``).
    case textCursorSpeed
    /// How fast the focus breathes, likewise.
    case focusBreathingSpeed
    /// The longest a second click may wait and still make a double-click, in
    /// seconds (``EnvironmentValues/doubleClickInterval``).
    case doubleClickInterval
    /// ``EnvironmentValues/springLoadingDelay``, in seconds.
    case springLoadingDelay
    /// ``EnvironmentValues/scrollBarsShown``.
    case scrollBarsShown
    /// ``EnvironmentValues/scrollIndicatorStyle``.
    case scrollIndicatorStyle
    /// ``EnvironmentValues/scrollbarClickBehavior``.
    case scrollBarClick
    /// ``EnvironmentValues/scrollbarArrows``.
    case scrollBarArrows
    /// ``EnvironmentValues/mouseWheelScrollLines``.
    case wheelScrollLines
    /// ``EnvironmentValues/tooltipTrigger``; beneath the Help menu's two
    /// choices about tooltips (``TooltipState/menuTrigger``).
    case tooltipTrigger
    /// ``EnvironmentValues/tooltipDelay``, in seconds.
    case tooltipDelay
    /// ``EnvironmentValues/tooltipStyle``.
    case tooltipStyle
    /// ``EnvironmentValues/textCursorFollowsFocus``.
    case textCursorFollowsFocus
}

// MARK: - What Is Kept

extension ValuePreference {
    /// The setting's name where it is kept (``UserSetting/key``).
    package var key: String {
        switch self {
        case .textCursorShape: "textCursorShape"
        case .textCursorAnimation: "textCursorAnimation"
        case .textCursorSpeed: "textCursorSpeed"
        case .focusBreathingSpeed: "focusBreathingSpeed"
        case .doubleClickInterval: "doubleClickInterval"
        case .springLoadingDelay: "springLoadingDelay"
        case .scrollBarsShown: "scrollBarsShown"
        case .scrollIndicatorStyle: "scrollIndicatorStyle"
        case .scrollBarClick: "scrollBarClick"
        case .scrollBarArrows: "scrollBarArrows"
        case .wheelScrollLines: "wheelScrollLines"
        case .tooltipTrigger: "tooltipTrigger"
        case .tooltipDelay: "tooltipDelay"
        case .tooltipStyle: "tooltipStyle"
        case .textCursorFollowsFocus: "textCursorFollowsFocus"
        }
    }

    /// The values offered, in order. The names are a published format, as the
    /// keys are: never rename one.
    package var options: [SettingValue] {
        switch self {
        case .textCursorShape: ["block", "bar", "underscore"]
        case .textCursorAnimation: ["pulse", "blink", "none"]
        case .textCursorSpeed, .focusBreathingSpeed: [0.25, 0.5, 0.75, 1, 1.5, 2, 3]
        case .doubleClickInterval: [0.2, 0.3, 0.4, 0.5, 0.7, 1, 1.5]
        case .springLoadingDelay: [0.2, 0.5, 1, 2, 3]
        case .scrollBarsShown: ["onHoverOrFocus", "whenNeeded", "always", "never"]
        case .scrollIndicatorStyle: ["scrollbar", "text"]
        case .scrollBarClick: ["page", "jump"]
        case .scrollBarArrows: ["none", "single", "double"]
        case .wheelScrollLines: [1, 2, 3, 5, 8, 12]
        case .tooltipTrigger: ["automatic", "onFocus", "never"]
        case .tooltipDelay: [0, 0.3, 0.6, 1, 2]
        case .tooltipStyle: ["popover", "statusBar"]
        case .textCursorFollowsFocus: ["off", "shown", "hidden"]
        }
    }

    /// The numbers the setting takes, for one that is a number: more than are
    /// offered, for a file edited by hand.
    package var range: ClosedRange<Double>? {
        switch self {
        case .textCursorSpeed, .focusBreathingSpeed: 0.1...10
        case .doubleClickInterval: 0.1...5
        case .springLoadingDelay: 0.1...10
        case .wheelScrollLines: 1...50
        case .tooltipDelay: 0...60
        default: nil
        }
    }

    /// TUI's default, where nothing else says.
    package var defaultValue: SettingValue { value(in: EnvironmentValues()) }

    /// Whether `value` is one the setting can take: a name it offers, or any
    /// number in its ``range``, whole where it counts lines.
    package func accepts(_ value: SettingValue) -> Bool {
        guard case .number(let number) = value else { return options.contains(value) }
        guard let range, range.contains(number) else { return false }
        return self != .wheelScrollLines || number == number.rounded()
    }

    /// The values to list while `current` is chosen: the ones offered, and
    /// `current` in its place among them where it is another number, from a
    /// file edited by hand or the computer's own setting.
    package func options(including current: SettingValue) -> [SettingValue] {
        guard case .number(let number) = current, !options.contains(current) else { return options }
        var listed = options
        let place = listed.firstIndex { if case .number(let other) = $0 { other > number } else { false } }
        listed.insert(current, at: place ?? listed.endIndex)
        return listed
    }
}

// MARK: - In the Environment

extension ValuePreference {
    // One row for each setting: a table, however many there are.
    // swiftlint:disable cyclomatic_complexity
    /// What the setting is in `environment`: what the View menu and the
    /// panel show chosen.
    package func value(in environment: EnvironmentValues) -> SettingValue {
        switch self {
        case .textCursorShape: .identifier(environment.textCursorStyle.shape.rawValue)
        case .textCursorAnimation:
            environment.textCursorBlinks ? .identifier(environment.textCursorStyle.animation.rawValue) : "none"
        case .textCursorSpeed: .number(environment.indicatorAnimationSpeeds.speed(for: .textCursor).rate)
        case .focusBreathingSpeed: .number(environment.indicatorAnimationSpeeds.speed(for: .focusEmphasis).rate)
        case .doubleClickInterval:
            .seconds(environment.doubleClickInterval ?? MouseEventDispatcher.standardMultiClickWindow)
        case .springLoadingDelay: .seconds(environment.springLoadingDelay)
        case .scrollBarsShown: .identifier(environment.scrollBarsShown.rawValue)
        case .scrollIndicatorStyle: environment.scrollIndicatorStyle == .text ? "text" : "scrollbar"
        case .scrollBarClick: environment.scrollbarClickBehavior == .jump ? "jump" : "page"
        case .scrollBarArrows:
            switch environment.scrollbarArrows {
            case .none: "none"
            case .single: "single"
            case .double: "double"
            }
        case .wheelScrollLines: .number(Double(environment.mouseWheelScrollLines))
        case .tooltipTrigger:
            switch environment.tooltipTrigger {
            case .never: "never"
            case .onFocus: "onFocus"
            case .automatic, .always: "automatic"
            }
        case .tooltipDelay: .number(environment.tooltipDelay)
        case .tooltipStyle: environment.tooltipStyle == .statusBar ? "statusBar" : "popover"
        case .textCursorFollowsFocus:
            switch environment.textCursorFollowsFocus {
            case nil: "off"
            case .shown: "shown"
            case .hidden: "hidden"
            }
        }
    }
    // swiftlint:enable cyclomatic_complexity

    /// Writes `value` into `environment`. A value of the wrong kind writes
    /// nothing; one that came through ``accepts(_:)`` never is.
    func set(_ value: SettingValue, in environment: inout EnvironmentValues) {
        switch value {
        case .bool: break
        case .identifier(let name): set(name: name, in: &environment)
        case .number(let number): set(number: number, in: &environment)
        }
    }

    private func set(name: String, in environment: inout EnvironmentValues) {
        let style = environment.textCursorStyle
        switch self {
        case .textCursorShape:
            environment.textCursorStyle = TextCursorStyle(
                shape: TextCursorStyle.Shape(rawValue: name) ?? style.shape, animation: style.animation)
        case .textCursorAnimation:
            environment.textCursorStyle = TextCursorStyle(
                shape: style.shape, animation: TextCursorStyle.Animation(rawValue: name) ?? style.animation)
            environment.textCursorBlinks = true
        case .scrollBarsShown: environment.scrollBarsShown = ScrollBarsShown(rawValue: name) ?? .whenNeeded
        case .scrollIndicatorStyle: environment.scrollIndicatorStyleSetting = name == "text" ? .text : .scrollbar
        case .scrollBarClick: environment.scrollbarClickBehavior = name == "jump" ? .jump : .page
        case .scrollBarArrows:
            environment.scrollbarArrows = name == "none" ? .none : (name == "double" ? .double : .single)
        case .tooltipTrigger:
            // The Help menu's Show Tooltips and Show All Tooltips, which are
            // for now, go over the setting.
            guard environment.tooltipState?.menuTrigger == nil else { return }
            environment.tooltipTrigger = name == "never" ? .never : (name == "onFocus" ? .onFocus : .automatic)
        case .tooltipStyle: environment.tooltipStyle = name == "statusBar" ? .statusBar : .popover
        case .textCursorFollowsFocus:
            environment.textCursorFollowsFocus = name == "shown" ? .shown : (name == "hidden" ? .hidden : nil)
        case .textCursorSpeed, .focusBreathingSpeed, .doubleClickInterval, .springLoadingDelay, .wheelScrollLines,
            .tooltipDelay:
            break
        }
    }

    private func set(number: Double, in environment: inout EnvironmentValues) {
        switch self {
        case .textCursorSpeed: environment.indicatorAnimationSpeeds.set(.setting(number), for: .textCursor)
        case .focusBreathingSpeed: environment.indicatorAnimationSpeeds.set(.setting(number), for: .focusEmphasis)
        case .doubleClickInterval: environment.doubleClickInterval = .seconds(number)
        case .springLoadingDelay: environment.springLoadingDelay = .seconds(number)
        case .wheelScrollLines: environment.mouseWheelScrollLines = Int(number)
        case .tooltipDelay: environment.tooltipDelay = number
        case .textCursorShape, .textCursorAnimation, .scrollBarsShown, .scrollIndicatorStyle, .scrollBarClick,
            .scrollBarArrows, .tooltipTrigger, .tooltipStyle, .textCursorFollowsFocus:
            break
        }
    }
}

extension IndicatorAnimationSpeed {
    /// A rate that is a person's setting, theirs or their computer's, moved by
    /// up to a twentieth to one the frame clock shows evenly.
    static func setting(_ rate: Double) -> Self { Self(rate, tolerance: rate * 0.05) }
}

// MARK: - What Only the Run Loop Reads

// Written at the root of a frame by TUI's settings, and read from it there by
// the run loop (`RenderLoop.applyRunLoopSettings(from:)`): in the environment
// so that they are resolved, shown and overridden as every other setting is.
extension EnvironmentValues {
    private struct DoubleClickIntervalKey: EnvironmentKey {
        static let defaultValue: Duration? = nil
    }

    /// The longest a second click may wait and still make a double-click;
    /// `nil` leaves TUI's own.
    var doubleClickInterval: Duration? {
        get { self[DoubleClickIntervalKey.self] }
        set { self[DoubleClickIntervalKey.self] = newValue }
    }

    private struct TextCursorFollowsFocusKey: EnvironmentKey {
        static let defaultValue: TextCursorFollowsFocus? = nil
    }

    /// Whether the terminal's own cursor follows the focus.
    var textCursorFollowsFocus: TextCursorFollowsFocus? {
        get { self[TextCursorFollowsFocusKey.self] }
        set { self[TextCursorFollowsFocusKey.self] = newValue }
    }

    private struct PlaysAlertSoundKey: EnvironmentKey {
        static let defaultValue = true
    }

    /// Whether the terminal's bell rings at all.
    var playsAlertSound: Bool {
        get { self[PlaysAlertSoundKey.self] }
        set { self[PlaysAlertSoundKey.self] = newValue }
    }

    private struct PostsDesktopNotificationsKey: EnvironmentKey {
        static let defaultValue = true
    }

    /// Whether a notification is posted to the desktop at all.
    var postsDesktopNotifications: Bool {
        get { self[PostsDesktopNotificationsKey.self] }
        set { self[PostsDesktopNotificationsKey.self] = newValue }
    }
}
