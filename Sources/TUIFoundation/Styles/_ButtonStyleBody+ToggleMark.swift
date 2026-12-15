//  🖥️ TUI — A Terminal UI framework for Swift
//  _ButtonStyleBody+ToggleMark.swift
//
//  A button-style toggle says whether it is on by more than colour: a mark
//  before its label in both states, or, where the control style has no face
//  to carry one, a bold label that is underlined where the terminal may not
//  draw bold.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// Q1215-E (owner, 2026-12-15): the state of a `.button` toggle is never told
// by colour alone. SwiftUI's button toggle shows no mark; this is a look, not
// an API, difference (Deliberate deviations from SwiftUI.md, V17).
extension _ButtonStyleBody {
    /// `configuration`'s label as a button-style toggle that `isOn` draws it
    /// in `environment`.
    ///
    /// On a face, the checkbox's mark for its state before the label (■ or □,
    /// or `[x]` or `[ ]`, from ``EnvironmentValues/effectiveToggleCharacterSet``),
    /// in both states so the label never moves, and the label bold when on.
    /// Under the blank control style, which has no face and shows focus by the
    /// label breathing in the accent, the label alone, bold when on, and
    /// underlined too where the terminal is not one TUI knows draws bold
    /// (``TerminalClient/drawsBold``).
    static func markingToggle(
        _ configuration: ButtonStyleConfiguration, isOn: Bool, in environment: EnvironmentValues
    ) -> ButtonStyleConfiguration {
        guard let label = configuration.labelView else { return configuration }
        let marked: AnyView
        if ButtonFaceFamily(environment) == .blank {
            marked = !isOn ? label : TerminalClient.drawsBold ? AnyView(label.bold()) : AnyView(label.bold().underline())
        } else {
            let glyphs = environment.effectiveToggleCharacterSet
            let mark = glyphs.openBracket + (isOn ? glyphs.onMark : glyphs.offMark) + glyphs.closeBracket
            let shown = isOn ? AnyView(label.bold()) : label
            marked = AnyView(
                HStack(spacing: 1) {
                    Text(verbatim: mark)
                    shown
                })
        }
        return ButtonStyleConfiguration(
            title: configuration.title, labelView: marked, role: configuration.role,
            isPressed: configuration.isPressed, isFocused: configuration.isFocused,
            isHovered: configuration.isHovered, isEnabled: configuration.isEnabled,
            keyboardShortcut: configuration.keyboardShortcut)
    }
}
