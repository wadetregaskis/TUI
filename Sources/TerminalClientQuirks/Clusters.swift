//  🖥️ TUI — A Terminal UI framework for Swift
//  Clusters.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUI
import TUICore
import TUIWidthCorpus

// The probes: `Tools/TerminalProbes/`.
/// One grapheme cluster worth showing, and why it is worth showing.
///
/// The list IS ``TerminalWidthCorpus`` — the same clusters the terminal
/// probes measure on real terminals, pinned identical to
/// their JSON by `WidthCorpusParityTests`. No count is quoted: the corpus
/// grows whenever something new is worth doubting (69 rows, then 78, then 116
/// when the complex scripts arrived), and a number here would only ever be
/// the count on the day somebody wrote it down. The app deliberately
/// shows every entry rather than a summary battery: a hand-picked battery only
/// contains what somebody already thought to doubt, and the whole point of
/// this app is meeting the terminal nobody measured yet.
struct Cluster: Identifiable {
    /// One row of an alignment strip: bars around the cluster, padded to the
    /// shared field by the SAME measurement the layout engine uses, then the
    /// class name. One `Text`, not an `HStack` of three: a stack would place
    /// each piece by its own measurement and hide exactly the disagreement
    /// the strip exists to expose. One rule, for both screens that draw one.
    /// Formats this cluster's alignment card against a precomputed `field` width.
    func card(field: Int) -> String {
        let padding = String.spaces(max(0, field - character.terminalWidth))
        return "│\(text)\(padding)│  \(name)"
    }

    @MainActor
    var card: String {
        card(field: Clusters.field)
    }

    var id: String { name }

    /// What to call this cluster — the corpus id, which is also the key a
    /// probe records its measurement under, so a bug report and a measurement
    /// name the same thing.
    let name: String

    /// The defect class it exemplifies.
    let category: String

    /// The cluster itself.
    let text: String

    /// What goes wrong with its class, in one line.
    let note: String

    /// The cluster as codepoints, for a bug report.
    var codepoints: String {
        text.unicodeScalars
            .map { "U+" + $0.value.digits(width: 4, radix: 16, uppercase: true) }
            .joined(separator: " ")
    }

    /// The single `Character` — every entry is one grapheme cluster, which is
    /// the unit both the width tables and the advance models are defined over.
    var character: Character { text.first ?? " " }

    /// Whether some measured terminal gets this cluster's class wrong — the
    /// rows worth showing beside a switch, and worth listing in a report. A
    /// cluster every host agrees on is not evidence of anything.
    ///
    /// A host can disagree two ways: by advancing the cluster other than the
    /// claim in force (its model), or by CLAIMING it otherwise (its traits).
    /// A Devanagari conjunct is only the second kind — every host's model
    /// reports its own claim for it, and the claims differ: 2 where graphemes
    /// are clustered, 3 or 4 where code points advance one by one.
    var isContentious: Bool {
        let claim = character.terminalWidth
        return TerminalClient.Program.allCases.contains { program in
            let hostsClaim = TerminalWidthTraits.withTraits(TerminalClient.widthTraits(of: program)) {
                character.terminalWidth
            }
            return hostsClaim != claim
                || TerminalClient.cursorAdvance(of: character, on: program) != claim
        }
    }
}

enum Clusters {
    @MainActor
    private struct Snapshot {
        let traits: TerminalWidthTraits
        let field: Int
        let ruler: String
        let contentious: [Cluster]
    }

    @MainActor
    private static var cachedSnapshot: Snapshot?

    @MainActor
    private static var snapshot: Snapshot {
        let traits = TerminalWidthTraits.current
        if let cachedSnapshot, cachedSnapshot.traits == traits {
            return cachedSnapshot
        }
        let field = all.map { $0.character.terminalWidth }.max() ?? 2
        let rule = String(repeating: "─", count: field)
        let ruler = "│\(rule)│  (target)"
        let contentious = all.filter(\.isContentious)
        let entry = Snapshot(traits: traits, field: field, ruler: ruler, contentious: contentious)
        cachedSnapshot = entry
        return entry
    }

    /// The column every closing bar should sit in: the WIDEST claim in the
    /// corpus under the traits in force — cached per `TerminalWidthTraits`,
    /// because the "Render as" and "Custom" screens change the traits mid-run.
    @MainActor
    static var field: Int { snapshot.field }

    /// The ruler above a strip: bars at the field's two edges, which every
    /// row's bars should meet. One line, for both screens that draw a strip.
    @MainActor
    static var ruler: String { snapshot.ruler }

    /// Corpus clusters where at least one known host disagrees with the current claim.
    @MainActor
    static var contentious: [Cluster] { snapshot.contentious }

    /// Every corpus cluster, in corpus order.
    static let all: [Cluster] = TerminalWidthCorpus.all.map { entry in
        Cluster(
            name: entry.id,
            category: entry.category,
            text: entry.text,
            note: TerminalWidthCorpus.categoryNotes[entry.category] ?? "")
    }
}

extension String {
    /// Pads `self` with spaces on the right up to `width` terminal display columns.
    func padded(toWidth width: Int) -> String {
        self + Self.spaces(max(0, width - strippedLength))
    }
}
