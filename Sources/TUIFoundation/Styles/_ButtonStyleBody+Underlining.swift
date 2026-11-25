//  🖥️ TUI — A Terminal UI framework for Swift
//  _ButtonStyleBody+Underlining.swift
//
//  An underlined face's string label (``ButtonBorderShape/underline``): the
//  label between its padding drawn over a line, the padding either side bare.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

extension _ButtonStyleBody {
    /// `paddedLabel` in `ink`, its label — what lies between the padding — over
    /// a line in `lines` (``ButtonBorderShape/underline``), as far as a
    /// terminal that draws `support` colours one; the padding either side
    /// bare, so the line is the label's width.
    static func underlining(
        _ paddedLabel: String, ink: Color, lines: Color, bold: Bool, support: LineStyleSupport
    ) -> String {
        let leading = paddedLabel.prefix { $0 == " " }
        let rest = paddedLabel.dropFirst(leading.count)
        let label = rest.reversed().drop { $0 == " " }.reversed()
        let trailing = rest.dropFirst(label.count)
        var style = TextStyle()
        style.foregroundColor = ink.opaqueSpelling
        style.isBold = bold
        style.underline = .some(Text.LineStyle(color: lines).fittingUnderline(to: support))
        let plain = TextStyle()
        return ANSIRenderer.render(String(leading), with: plain) + ANSIRenderer.render(String(label), with: style)
            + ANSIRenderer.render(String(trailing), with: plain)
    }
}
