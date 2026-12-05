//  🖥️ TUI — A Terminal UI framework for Swift
//  TypeSelectValueReadingTests.swift
//
//  Type select reads a list row's text off its view where the view says it
//  (TYPESELECT-FAST): the answers must be the ones drawing the row gave. Each
//  row of a varied corpus — texts, stacks of texts and spacers, views of an
//  app's own, at several widths, with accents, marks, wide characters and
//  words too long for the row — is read both ways, and every prefix asked of
//  it gets the same answer.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUI
@testable import TUIFoundation
import TUITesting
@testable import TUITestSupport

/// A row of the app's own: a title, a spacer and a detail.
private struct TitledRow: View {
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: 1) {
            Text(verbatim: title)
            Spacer()
            Text(verbatim: detail).foregroundStyle(.secondary)
        }
    }
}

/// A row of the app's own around another.
private struct WrappingRow: View {
    let title: String

    var body: some View { TitledRow(title: title, detail: "x") }
}

@Observable
final class TypeSelectNames: @unchecked Sendable {
    var names: [String]
    var selection: Int?
    /// Row views built, by any reading of the rows.
    @ObservationIgnored var builds = 0

    init(_ names: [String]) { self.names = names }
    var binding: Binding<Int?> { Binding(get: { self.selection }, set: { self.selection = $0 }) }
}

/// A row of the app's own: a name, a spacer and a detail (`TypeSelectMemoTests` too).
struct TypeSelectNamedRow: View {
    let name: String

    var body: some View {
        HStack(spacing: 1) {
            Text(verbatim: name)
            Spacer()
            Text(verbatim: "detail").foregroundStyle(.secondary)
        }
    }
}

/// A list of `names`, its rows the app's own, built through a closure that
/// counts them; with `drawn`, each row behind a modifier type select cannot
/// read through, so every row is drawn to be read.
struct TypeSelectNamesList: View {
    let model: TypeSelectNames
    var drawn = false

    var body: some View {
        List(selection: model.binding) {
            ForEach(0..<model.names.count, id: \.self) { index in
                Self.counted(row(index), in: model)
            }
        }
        .selectionFollowsCursor()
    }

    @ViewBuilder private func row(_ index: Int) -> some View {
        if drawn {
            TypeSelectNamedRow(name: model.names[index]).foregroundStyle(Color.primary)
        } else {
            TypeSelectNamedRow(name: model.names[index])
        }
    }

    /// `row`, counted as built.
    private static func counted<Row: View>(_ row: Row, in model: TypeSelectNames) -> Row {
        model.builds += 1
        return row
    }
}

@MainActor
@Suite("Type select reads a row's text off its view")
struct TypeSelectValueReadingTests {
    /// Words of every kind the rules look at.
    static let words = [
        "alpha", "Bravo", "émile", "e\u{301}cole", "Ölberg", "#general", "▶ Folder", "日本語", "naïve café",
        "  padded  ", "", " ", "a", "ab", "x\u{FE0F}y", "🙂 smile", "[x] done", "one two three four five six seven",
        "tab\there", "two\nlines", "ﬁne", "İstanbul", "ß", "-", "42 answers", "a\u{301}",
    ]

    /// Row shapes, each built from three of ``words``.
    static let shapes: [(String, (String, String, String) -> any View)] = [
        ("Text", { a, _, _ in Text(verbatim: a) }),
        ("bold Text", { a, _, _ in Text(verbatim: a).bold() }),
        ("secondary Text", { a, _, _ in Text(verbatim: a).foregroundStyle(.secondary) }),
        ("title, spacer, detail", { a, b, _ in HStack { Text(verbatim: a); Spacer(); Text(verbatim: b) } }),
        ("app's row", { a, b, _ in TitledRow(title: a, detail: b) }),
        ("app's row in a row", { a, _, _ in WrappingRow(title: a) }),
        ("leading spacer", { a, _, _ in HStack { Spacer(); Text(verbatim: a) } }),
        ("trailing spacer", { a, _, _ in HStack { Text(verbatim: a); Spacer() } }),
        ("two texts, no gap", { a, b, _ in HStack(spacing: 0) { Text(verbatim: a); Text(verbatim: b) } }),
        ("two texts", { a, b, _ in HStack { Text(verbatim: a); Text(verbatim: b) } }),
        ("wide gaps", { a, b, c in
            HStack(spacing: 3) { Text(verbatim: a); Spacer(minLength: 0); Text(verbatim: b); Text(verbatim: c) }
        }),
        ("nested", { a, b, c in
            HStack { Text(verbatim: a); HStack { Text(verbatim: b); Spacer() }; Text(verbatim: c) }
        }),
        ("one text in a stack", { a, _, _ in HStack { Text(verbatim: a) } }),
        ("a column", { a, b, _ in VStack { Text(verbatim: a); Text(verbatim: b) } }),
    ]

    /// The prefixes asked of a row whose drawn text is `drawn`: every
    /// beginning of it and of its words, one character past each, and a few
    /// of no row's.
    private static func prefixes(of drawn: String) -> [String] {
        var asked = ["a", "ab", "zz", "é", "#", "日", "▶", "-", "4"]
        var cut = ""
        for character in drawn.prefix(12) {
            cut.append(character)
            asked.append(cut)
            asked.append(cut + "q")
        }
        if let words = drawn.firstIndex(where: { $0.isLetter || $0.isNumber }) {
            var cut = ""
            for character in drawn[words...].prefix(12) {
                cut.append(character)
                asked.append(cut)
                asked.append(cut + "q")
            }
        }
        return asked.filter { !$0.contains(" ") }
    }

    /// The row's text as type select read it before (and still reads a view
    /// it cannot read): drawn as a measure, its first line, without its
    /// styling or the spaces around it.
    private static func drawn(_ row: any View, in context: RenderContext) -> String? {
        LazyListRowContent.typeSelectText(drawnIn: TUIView.renderToBuffer(row, context: context))
    }

    @Test("Every row of the corpus answers every prefix as its drawing does", arguments: [80, 24, 12, 6])
    func corpusAgreesWithTheDrawing(width: Int) {
        var context = makeRenderContext(width: width, height: 4)
        context.isMeasuring = true
        var read = (whole: 0, beginnings: 0, drawn: 0)
        for (name, shape) in Self.shapes {
            for (index, a) in Self.words.enumerated() {
                let b = Self.words[(index * 7 + 3) % Self.words.count]
                let c = Self.words[(index * 5 + 1) % Self.words.count]
                let row = shape(a, b, c)
                let drawn = Self.drawn(row, in: context)
                let label = "\(name) of \(a.debugDescription), \(b.debugDescription) at \(width)"
                switch typeSelectReading(ofRowValue: row, context: context) {
                case nil:
                    read.drawn += 1
                case .whole(let text):
                    read.whole += 1
                    #expect(text.map { Array($0.unicodeScalars) } == drawn.map { Array($0.unicodeScalars) }, "\(label)")
                case .beginning(let beginning):
                    read.beginnings += 1
                    guard let drawn else {
                        Issue.record("\(label): read as beginning \(beginning.debugDescription), drawn as nothing")
                        continue
                    }
                    #expect(drawn.unicodeScalars.starts(with: beginning.unicodeScalars), "\(label): \(drawn.debugDescription)")
                    for prefix in Self.prefixes(of: drawn) {
                        let query = TypeSelectQuery(prefix)
                        guard let decided = query.answers(beginning: beginning) else { continue }
                        #expect(decided == query.answers(drawn), "\(label), prefix \(prefix.debugDescription)")
                    }
                }
            }
        }
        // Not vacuous: the stacks and the app's rows are read, not drawn.
        #expect(read.beginnings > 0 && read.whole > 0, "\(read)")
    }

    @Test("A beginning decides a prefix exactly as the whole text would, or leaves it to the whole text")
    func beginningsDecideAsTheWholeText() {
        let texts = Self.words + ["▶ émile", "#a", "-x-", "日本語 text", "a b c", "  lead", "e\u{301}\u{301}x"]
        for text in texts where !text.isEmpty {
            var beginning = ""
            for character in text {
                beginning.append(character)
                for prefix in Self.prefixes(of: text) + Self.prefixes(of: beginning) {
                    let query = TypeSelectQuery(prefix)
                    guard let decided = query.answers(beginning: beginning) else { continue }
                    #expect(
                        decided == query.answers(text),
                        "\(text.debugDescription) begun \(beginning.debugDescription), prefix \(prefix.debugDescription)")
                }
            }
        }
    }

    @Test("The title of a row of words, spacer and words is its beginning; a row too wide for its width is drawn")
    func titleIsTheBeginning() {
        var context = makeRenderContext(width: 40, height: 4)
        context.isMeasuring = true
        #expect(
            typeSelectReading(ofRowValue: TitledRow(title: "Alpha", detail: "ok"), context: context)
                == .beginning("Alpha"))
        #expect(typeSelectReading(ofRowValue: HStack { Text(verbatim: "Alpha"); Spacer() }, context: context) == .whole("Alpha"))
        let long = String(repeating: "word ", count: 12)
        #expect(typeSelectReading(ofRowValue: TitledRow(title: long, detail: "ok"), context: context) == nil)
    }

    @Test(
        "Rows read off their views find what the same rows drawn find",
        arguments: ["n", "na", "name 2", "name 29", "name 299", "q", "nq", "name 1", "e", "d", "name 15x"])
    func readRowsFindWhatDrawnRowsFind(keys: String) {
        func selected(drawn: Bool) -> Int? {
            let model = TypeSelectNames((0..<300).map { "Name \($0)" })
            let app = TestApp(width: 40, height: 12) { TypeSelectNamesList(model: model, drawn: drawn) }
            app.press(.tab)
            app.type(keys)
            return model.selection
        }
        #expect(selected(drawn: false) == selected(drawn: true))
    }
}
