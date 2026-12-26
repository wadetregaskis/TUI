//  🖥️ TUI — A Terminal UI framework for Swift
//  TextLinkTests.swift
//
//  A link inside a `Text` — an attributed string's `link` run: drawn as a link,
//  carried to the terminal as an OSC 8 hyperlink balanced on every line, and
//  written out where `.linkDisplay` asks.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUIStyling
@testable import TUITerminalHost
@testable import TUITestSupport

@MainActor
@Suite("Links in a Text")
struct TextLinkTests {

    private let url = URL(string: "https://example.com/docs")!
    private let red = Color.rgb(200, 20, 20)
    private let opening = "\u{1B}]8;;https://example.com/docs\u{1B}\\"

    /// "See " then "docs" linked to ``url``, then "." — the shape a sentence
    /// with a link in it has.
    private var sentence: AttributedString {
        var link = AttributedString("docs")
        link.link = url
        return AttributedString("See ") + link + AttributedString(" now")
    }

    private func lines(_ view: some View, width: Int = 40) -> [String] {
        renderToBuffer(view, context: makeRenderContext(width: width, height: 6)).lines
    }

    private func accentCodes() -> String {
        let palette = makeRenderContext().environment.palette
        return Color.palette.accent.resolve(with: palette).foregroundCodes().joined(separator: ";")
    }

    private func isUnderlined(_ word: String, in lines: [String]) -> Bool {
        sgrState(of: word, in: lines)?.parameters.split(separator: ";").contains("4") == true
    }

    /// Whether `line` leaves a link open at its end.
    private func leavesLinkOpen(_ line: String) -> Bool {
        var scan = HyperlinkScan()
        for segment in line.ansiSegments() {
            if case .ansi(let sequence, _) = segment { scan.note(sequence) }
        }
        return scan.opening != nil
    }

    // MARK: - How it draws

    @Test("A link draws in the accent, underlined, and the words around it do not")
    func drawsAsALink() {
        let drawn = lines(Text(sentence))
        #expect(sgrState(of: "docs", in: drawn)?.parameters.contains(accentCodes()) == true)
        #expect(isUnderlined("docs", in: drawn))
        #expect(sgrState(of: "See", in: drawn)?.parameters.contains(accentCodes()) == false)
        #expect(!isUnderlined("now", in: drawn))
    }

    @Test("A link's own colour wins; the text's colour does not reach it")
    func colourPrecedence() {
        // SwiftUI, measured on macOS 15.8: `.foregroundColor` on the text
        // leaves a link in the link colour, and the run's own colour beats it.
        let recoloured = lines(Text(sentence).foregroundStyle(red))
        #expect(sgrState(of: "docs", in: recoloured)?.parameters.contains(accentCodes()) == true)
        #expect(sgrState(of: "See", in: recoloured)?.parameters.contains(red.foregroundCodes().joined(separator: ";")) == true)

        var own = AttributedString("docs")
        own.link = url
        own.foregroundColor = red
        let stated = lines(Text(own))
        #expect(sgrState(of: "docs", in: stated)?.parameters.contains(red.foregroundCodes().joined(separator: ";")) == true)
    }

    @Test("linkUnderline(false) takes the underline away, as it does from a Link")
    func underlineFollowsTheEnvironment() {
        let drawn = lines(VStack { Text(sentence) }.linkUnderline(false))
        #expect(!isUnderlined("docs", in: drawn))
    }

    // MARK: - The hyperlink

    @Test("A host that honours OSC 8 gets the link around its words only")
    func hyperlink() throws {
        let without = TerminalHyperlink.withSupport(false) { lines(Text(sentence)) }
        let with = TerminalHyperlink.withSupport(true) { lines(Text(sentence)) }
        #expect(!without.joined().contains("\u{1B}]8;"))
        let line = with[0]
        #expect(line.contains(opening))
        #expect(!leavesLinkOpen(line))
        // The words either side are outside the pair.
        let linked = line.components(separatedBy: opening)
        try #require(linked.count == 2)
        #expect(linked[0].stripped == "See ")
        #expect(linked[1].components(separatedBy: TerminalHyperlink.closing)[0].stripped == "docs")
        // An escape costs no cells.
        #expect(with.map(\.stripped) == without.map(\.stripped))
    }

    @Test("No hyperlink where the subtree declines them or the text is disabled")
    func hyperlinkConditions() {
        let declined = TerminalHyperlink.withSupport(true) {
            lines(VStack { Text(sentence) }.terminalHyperlinks(false))
        }
        let disabled = TerminalHyperlink.withSupport(true) {
            lines(VStack { Text(sentence) }.disabled(true))
        }
        #expect(!declined.joined().contains("\u{1B}]8;"))
        #expect(!disabled.joined().contains("\u{1B}]8;"))
    }

    /// The rules `Link` follows, in a text's runs too: a file link names this
    /// machine, and a link too long for a terminal to keep is drawn as a link
    /// with no sequence.
    @Test("A run's file link names the host, and an over-long one carries none")
    func fileLinkAndCapInARun() throws {
        var file = AttributedString("notes")
        file.link = URL(fileURLWithPath: "/tmp/notes.txt")
        // The machine's name is pinned, so the expectation holds whatever
        // the machine running this is called.
        let filed = TerminalClient.$localHostNamePin.withValue("box") {
            TerminalHyperlink.withSupport(true) { lines(Text(file)) }.joined()
        }
        #expect(filed.contains("\u{1B}]8;;file://box/tmp/notes.txt\u{1B}\\"), "\(filed.debugDescription)")

        let longURL = try #require(URL(string: "https://example.com/" + String(repeating: "a", count: 2100)))
        var long = AttributedString("long")
        long.link = longURL
        let drawn = TerminalHyperlink.withSupport(true) { lines(Text(long)) }
        let plain = TerminalHyperlink.withSupport(false) { lines(Text(long)) }
        #expect(!drawn.joined().contains("\u{1B}]8;"))
        #expect(drawn == plain, "still drawn as a link, in the accent and underlined")
    }

    /// A run's link is `URL.absoluteString` too, already encoded, so its
    /// escapes reach the host as Foundation wrote them: `Read%20me.txt`, not
    /// `Read%2520me.txt`, which names a file that is not there.
    @Test("A run's link to a file with a space in its name is encoded once")
    func runFileLinkIsEncodedOnce() {
        var file = AttributedString("notes")
        file.link = URL(fileURLWithPath: "/Users/x/Read me.txt")
        let drawn = TerminalHyperlink.withSupport(true) { lines(Text(file)) }.joined()
        #expect(drawn.contains("/Users/x/Read%20me.txt\u{1B}\\"), "\(drawn.debugDescription)")
        #expect(!drawn.contains("%25"))
    }

    @Test("A link that wraps is balanced on every line and keeps one identity")
    func wrappedLink() {
        var link = AttributedString("alpha beta gamma delta")
        link.link = url
        let drawn = TerminalHyperlink.withSupport(true) { lines(Text(link), width: 8) }
        #expect(drawn.count > 1)
        for line in drawn where !line.stripped.isEmpty {
            #expect(!leavesLinkOpen(line), "\(line.debugDescription)")
            #expect(line.contains("\u{1B}]8;id="), "a wrapped link must carry its id")
        }
    }

    @Test("A concatenation's line is spelled as each fragment rendered, hyperlinked and joined")
    func styledLineIsThePerFragmentSpelling() {
        // `styledLine` writes a line into one reserved string. It must be the
        // per-fragment spelling it replaced, byte for byte: with and without a
        // style (an empty one draws bare), with and without links, a run
        // split over fragments, and no links at all (`openings == nil`).
        var bold = TextStyle()
        bold.isBold = true
        bold.foregroundColor = red
        var tinted = TextStyle()
        tinted.foregroundColor = Color.rgb(1, 2, 3)
        tinted.backgroundColor = Color.rgb(250, 240, 230)
        let styles = [bold, TextStyle(), tinted]
        let sequences = styles.map { ANSIRenderer.styleSequence(for: $0) }
        #expect(sequences[1] == nil)
        let lines: [[(text: String, run: Int)]] = [
            [("See ", 0), ("docs", 1), (" now", 2)],
            [("one", 0)],
            [("bare", 1)],
            [("a", 2), ("日本", 0), ("e\u{301}", 1), ("z", 2)],
            [],
        ]
        let openingSets: [[String?]?] = [
            nil, [nil, opening, nil], [opening, opening, "\u{1B}]8;id=x;https://x\u{1B}\\"],
        ]
        for openings in openingSets {
            for line in lines {
                let perFragment = line.map { fragment in
                    Text.hyperlinked(
                        ANSIRenderer.render(fragment.text, with: styles[fragment.run]),
                        opening: openings.flatMap { $0[fragment.run] })
                }.joined()
                let written = Text.styledLine(line, sequences: sequences, openings: openings)
                #expect(Array(written.utf8) == Array(perFragment.utf8), "\(line) \(String(describing: openings))")
            }
        }
    }

    // MARK: - Where it goes, written out

    @Test("linkDisplay writes a link's destination after its label, or in its place, as a Link does")
    func linkDisplayWritesTheDestination() {
        #expect(lines(Text(sentence))[0].stripped == "See docs now", "the default, .popover, writes nothing")
        let after = lines(Text(sentence).linkDisplay(.urlInParentheses))
        #expect(after[0].stripped == "See docs (https://example.com/docs) now")
        // The destination is the link's, drawn as its label is.
        #expect(isUnderlined("(https://example.com/docs)", in: after))
        #expect(!isUnderlined("now", in: after))
        let only = lines(Text(sentence).linkDisplay(.urlOnly))
        #expect(only[0].stripped == "See https://example.com/docs now")
        #expect(sgrState(of: "https://example.com/docs", in: only)?.parameters.contains(accentCodes()) == true)
    }

    @Test("The measure counts the written destination, and a text without links is untouched")
    func linkDisplayIsMeasured() {
        var context = makeRenderContext(width: 40, height: 6)
        let proposal = ProposedViewSize(width: 40, height: nil)
        #expect(Text(sentence).sizeThatFits(proposal: proposal, context: context).width == 12)
        context.environment.linkDisplay = .urlInParentheses
        #expect(Text(sentence).sizeThatFits(proposal: proposal, context: context).width == 39)
        // Too wide for 20 cells: it wraps, and the measure says so.
        #expect(Text(sentence).sizeThatFits(proposal: ProposedViewSize(width: 20, height: nil), context: context).height > 1)
        context.environment.linkDisplay = .urlOnly
        #expect(Text(sentence).sizeThatFits(proposal: proposal, context: context).width == 32)
        #expect(Text("See docs now").sizeThatFits(proposal: proposal, context: context).width == 12)
    }

    // MARK: - It survives what a run goes through

    @Test("A link survives interpolation and a live read")
    func survives() throws {
        let joined = Text("\(Text(sentence))\(Text(Date(timeIntervalSinceNow: 3600), style: .relative))")
        #expect(joined.runs?.contains { $0.link == url } == true)
        let read = try #require(joined.readingLive(at: Date(), in: .current))
        #expect(read.text.runs?.contains { $0.link == url } == true)
    }

    @Test("A string that is one link is not a plain text")
    func wholeStringLink() {
        var link = AttributedString("docs")
        link.link = url
        #expect(Text(link).runs?.first?.link == url)
    }

    @Test("Focused link row-scoped breathing matches full re-render byte for byte")
    func focusedLinkRowScopedBreathingMatchesFullRender() throws {
        var md = AttributedString(
            "The quick brown fox jumps over the lazy dog near the river bank. ")
        var boldPart = AttributedString("bold")
        boldPart.link = url
        boldPart.inlinePresentationIntent = .stronglyEmphasized
        var spacePart = AttributedString(" ")
        spacePart.link = url
        var italicPart = AttributedString("italic link")
        italicPart.link = url
        italicPart.inlinePresentationIntent = .emphasized
        md.append(boldPart)
        md.append(spacePart)
        md.append(italicPart)
        md.append(AttributedString(
            " Another sentence fills out this paragraph across several wrapped lines."))
        let textView = Text(md)

        for (spacing, alignment) in [(0, TextAlignment.leading), (1, TextAlignment.center)] {
            let fm = FocusManager()
            let stateStorage = StateStorage()
            var env = EnvironmentValues()
            env.focusManager = fm
            env.stateStorage = stateStorage
            env.lineSpacing = spacing
            env.multilineTextAlignment = alignment
            let ctx = RenderContext(availableWidth: 32, availableHeight: 20, environment: env)
            fm.beginSceneRender()
            _ = renderToBuffer(textView, context: ctx)
            fm.focusNext()
            let actual = renderToBuffer(textView, context: ctx)
            try #require(!actual.animatedCells.isEmpty)

            // Reference: render the same text via BreathingLabel.draw recolouring each breath colour.
            let spans = TextLinkSpans()
            let drawn = textView.rendered(context: ctx, linkSpans: spans, routesLinks: false)
            spans.space(by: spacing)
            let runs = try #require(textView.runs)
            let linkRun = try #require(runs.firstIndex { $0.link != nil })
            let linkSpans = try #require(spans.byLink[linkRun])
            let resting = (runs[linkRun].styleStatingLink(in: env).foregroundColor ?? .palette.accent)
                .resolve(with: env.palette)
            let ends = BorderRenderer.breathEnds(from: resting, on: env.enclosingSurface)
            let cycle = env.selectionEmphasis.cycle(true)
            let rows = Set(linkSpans.map(\.row))
            var ref = BreathingLabel.draw(ends: ends, cycle: cycle, indicating: true, isMeasuring: false) { colour in
                var recolouredRuns = runs
                let dest = recolouredRuns[linkRun].link
                for idx in linkRun..<recolouredRuns.count where recolouredRuns[idx].link == dest {
                    var s = recolouredRuns[idx].style
                    s.foregroundColor = colour
                    recolouredRuns[idx] = Text.Run(
                        text: recolouredRuns[idx].text, style: s, live: recolouredRuns[idx].live,
                        link: recolouredRuns[idx].link, attributes: recolouredRuns[idx].attributes,
                        alignment: recolouredRuns[idx].alignment, lineRows: recolouredRuns[idx].lineRows)
                }
                var copy = textView
                copy.runs = recolouredRuns
                return copy.rendered(context: ctx, linkSpans: nil, routesLinks: false)
            }
            ref.animatedCells = ref.animatedCells.filter { rows.contains($0.offsetY) }

            #expect(actual.lines == ref.lines)
            #expect(actual.animatedCells.count == ref.animatedCells.count)
            for (lhs, rhs) in zip(actual.animatedCells, ref.animatedCells) {
                #expect(lhs.offsetX == rhs.offsetX)
                #expect(lhs.offsetY == rhs.offsetY)
                #expect(lhs.width == rhs.width)
                #expect(lhs.frames == rhs.frames)
                #expect(lhs.frameTicks == rhs.frameTicks)
            }
            #expect(drawn.lines.count == actual.lines.count)
        }
    }
}
