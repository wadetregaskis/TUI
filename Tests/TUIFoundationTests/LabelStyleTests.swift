//  🖥️ TUI — A Terminal UI framework for Swift
//  LabelStyleTests.swift
//
//  ``LabelStyle`` — which of a ``Label``'s two halves is shown, and how they
//  are arranged.
//
//  The terminal-specific part is the fallback: an icon-only style cannot be
//  taken literally when the icon is an SF Symbol the terminal has no glyph for,
//  because the label would render as nothing at all.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing
import TUICore

@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("Label styles")
struct LabelStyleTests {

    /// The rendered text, with the padding a stack adds to square its rows off
    /// removed — this is about which halves appear, not column widths.
    private func text(_ view: some View, width: Int = 30) -> String {
        renderToBuffer(view, context: makeBareRenderContext(width: width, height: 4))
            .lines
            .map {
                $0.stripped.replacingOccurrences(
                    of: " +$", with: "", options: .regularExpression)
            }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A label built from two plain views, so neither half depends on SF
    /// Symbols being resolvable on the host.
    private func label() -> Label<Text, Text> {
        Label { Text(verbatim: "Inbox") } icon: { Text(verbatim: "*") }
    }

    @Test("the default style puts the icon before the title")
    func automatic() {
        #expect(text(label()) == "* Inbox")
    }

    @Test("titleOnly drops the icon")
    func titleOnly() {
        #expect(text(label().labelStyle(.titleOnly)) == "Inbox")
    }

    @Test("iconOnly drops the title")
    func iconOnly() {
        #expect(text(label().labelStyle(.iconOnly)) == "*")
    }

    @Test("titleAndIcon shows both")
    func titleAndIcon() {
        #expect(text(label().labelStyle(.titleAndIcon)) == "* Inbox")
    }

    /// The style is an environment value, so it reaches every label beneath it
    /// — the reason to have it at all rather than a per-label parameter.
    @Test("a style set on a container reaches every label inside")
    func cascades() {
        let drawn = text(
            VStack {
                label()
                label()
            }
            .labelStyle(.titleOnly))
        #expect(drawn == "Inbox\nInbox", "\(drawn.debugDescription)")
    }

    @Test("the innermost style wins")
    func innermostWins() {
        let drawn = text(
            VStack {
                label().labelStyle(.iconOnly)
                label()
            }
            .labelStyle(.titleOnly))
        #expect(drawn == "*\nInbox", "\(drawn.debugDescription)")
    }

    /// An unresolvable SF Symbol leaves the label with no drawable icon. Taking
    /// `.iconOnly` literally would render an empty label; showing the title is
    /// the lesser evil, and is what both ``Label`` and the style agree on.
    @Test("iconOnly falls back to the title when the icon cannot be drawn")
    func iconOnlyFallsBack() {
        let unresolvable = Label<Text, Text>(
            title: Text(verbatim: "Inbox"), icon: Text(verbatim: ""), iconIsVisible: false)
        #expect(text(unresolvable.labelStyle(.iconOnly)) == "Inbox")
        // …and the default style already omitted the gap in that case.
        #expect(text(unresolvable) == "Inbox")
    }

    /// The builder spelling SwiftUI uses to tint or vary the icon falls back
    /// the same way: a symbol that will not draw counts as no icon. The name is
    /// one no table holds, so the symbol is absent on every host, font or not;
    /// the wrappers between the label and the image draw their content
    /// unchanged.
    @Test("iconOnly shows the title when a builder-spelled symbol icon cannot be drawn")
    func iconOnlyFallsBackForBuilderSymbol() {
        let absent = "tuikit.no.such.symbol"
        #expect(!SFSymbol.canRender(named: absent), "the premise: this name must not resolve anywhere")
        let tinted = Label { Text(verbatim: "Delete") } icon: {
            Image(systemName: absent).foregroundStyle(.red).symbolVariant(.fill)
        }
        #expect(text(tinted.labelStyle(.iconOnly)) == "Delete")
        // No gap is left before the title either.
        #expect(text(tinted) == "Delete")
        let bare = Label { Text(verbatim: "Delete") } icon: { Image(systemName: absent) }
        #expect(text(bare.labelStyle(.iconOnly)) == "Delete")
    }

    /// A real symbol's name: on a host whose font draws it the icon is what
    /// `.iconOnly` shows, and on one without (every Linux machine, most Macs)
    /// the title is.
    @Test("iconOnly shows a builder-spelled symbol exactly when it can be drawn")
    func iconOnlyBuilderSymbolFollowsTheFont() {
        let label = Label { Text(verbatim: "Delete") } icon: {
            Image(systemName: "trash").foregroundStyle(.red)
        }
        let drawn = text(label.labelStyle(.iconOnly))
        if SFSymbol.canRender(named: "trash") {
            #expect(drawn == SFSymbol.glyph(named: "trash"), "\(drawn.debugDescription)")
        } else {
            #expect(drawn == "Delete", "\(drawn.debugDescription)")
        }
    }

    /// An icon that is not a symbol is never second-guessed: an empty `Text`
    /// is what the app asked for.
    @Test("iconOnly takes a non-symbol icon literally")
    func iconOnlyKeepsNonSymbolIcon() {
        let label = Label { Text(verbatim: "Inbox") } icon: { Text(verbatim: "") }
        #expect(text(label.labelStyle(.iconOnly)).isEmpty)
    }

    /// A style is any type conforming to the protocol, as in SwiftUI — not a
    /// closed set, because a terminal can compose two views however it likes.
    @Test("a custom style can rearrange the halves")
    func customStyle() {
        struct Reversed: LabelStyle {
            func makeBody(configuration: Configuration) -> some View {
                HStack(spacing: 1) {
                    configuration.title
                    configuration.icon
                }
            }
        }
        #expect(text(label().labelStyle(Reversed())) == "Inbox *")
    }

    /// A label placed in a custom style's own title draws as the style OUTSIDE
    /// the custom one would, as a `Label(configuration)` in its body does: the
    /// default at the root, the next style out under two. SwiftUI does the
    /// same (`Tools/SwiftUIProbes/Style nesting and label colours (H-79)`,
    /// "Label in title": `L`; "tag over tag": `Q QL`).
    @Test("a label in a custom style's title draws in the style outside it")
    func nestedLabelSeesTheStyleOutside() {
        struct Marked: LabelStyle {
            let mark: String
            func makeBody(configuration: Configuration) -> some View {
                HStack(spacing: 0) {
                    Text(verbatim: mark)
                    configuration.title
                }
            }
        }
        let nested = Label { label() } icon: { Text(verbatim: "o") }
        #expect(text(nested.labelStyle(Marked(mark: "A:"))) == "A:* Inbox")
        #expect(
            text(nested.labelStyle(Marked(mark: "Q:")).labelStyle(Marked(mark: "A:"))) == "Q:A:Inbox",
            "the inner label draws in the style outside the outer one's")
        let restated = Label { label().labelStyle(Marked(mark: "A:")) } icon: { Text(verbatim: "o") }
        #expect(text(restated.labelStyle(Marked(mark: "A:"))) == "A:A:Inbox", "a style stated on it still reaches it")
    }

    /// The icon keeps its own looks under a decorated label: the title is
    /// underlined and struck through, the icon neither.
    @Test("a decorated label's icon is neither underlined nor struck through")
    func iconUndecorated() {
        let line =
            renderToBuffer(
                label().underline().strikethrough(), context: makeBareRenderContext(width: 30, height: 2)
            ).lines.first ?? ""
        let icon = line.ansiSGRStateAt(visibleColumn: 0)
        let title = line.ansiSGRStateAt(visibleColumn: 2)
        #expect(icon.underline == nil && !icon.isStruckThrough, "\(line.debugDescription)")
        #expect(title.underline != nil && title.isStruckThrough, "\(line.debugDescription)")
    }

    /// Undoing decorations nobody stated costs every label two layers and its
    /// icon's `Text` the empty-cascade fast path, so an undecorated label hands
    /// its icon the cascade it was given (bug hunt FSTY-5).
    @Test("an undecorated label's icon draws under the empty cascade it was given")
    func iconCascadeUntouched() {
        final class Seen { var cascades: [StyleCascade] = [] }
        struct Probe: View {
            let seen: Seen
            @Environment(\.styleCascade) private var cascade
            var body: some View {
                seen.cascades.append(cascade)
                return Text(verbatim: "*")
            }
        }
        let seen = Seen()
        _ = text(Label { Text(verbatim: "Inbox") } icon: { Probe(seen: seen) })
        #expect(!seen.cascades.isEmpty && seen.cascades.allSatisfy(\.isEmpty), "\(seen.cascades)")
        seen.cascades = []
        _ = text(Label { Text(verbatim: "Inbox") } icon: { Probe(seen: seen) }.bold())
        #expect(
            !seen.cascades.isEmpty && seen.cascades.allSatisfy { !$0.statesLineDecoration },
            "a weight is no decoration to undo: \(seen.cascades)")
    }

    /// Labels are ordinary views: what wraps them still reaches inside,
    /// whichever style is in force.
    @Test("modifiers still reach a styled label")
    func modifiersPropagate() {
        let plain = renderToBuffer(
            label().labelStyle(.titleOnly),
            context: makeBareRenderContext(width: 30, height: 4)
        ).lines.joined()
        let styled = renderToBuffer(
            label().labelStyle(.titleOnly).foregroundStyle(.red),
            context: makeBareRenderContext(width: 30, height: 4)
        ).lines.joined()
        #expect(styled != plain)
    }
}
