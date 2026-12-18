//  🖥️ TUI — A Terminal UI framework for Swift
//  QuirkTableView.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUI

/// The measured model for the terminal in front of you: for each class of
/// cluster, how wide TUI lays it out and how far this terminal actually
/// moves the cursor over it.
///
/// Where those two disagree, everything after the cluster on that row lands in
/// the wrong column unless something intervenes — and the last column says
/// whether something does.
struct QuirkTableView: View {
    let client: TerminalClient

    var body: some View {
        let columnWidth = max(7, Clusters.field)
        VStack(alignment: .leading, spacing: 1) {
            header
            VStack(alignment: .leading, spacing: 0) {
                columnHeadings(glyphWidth: columnWidth)
                ForEach(Clusters.all) { cluster in
                    row(for: cluster, glyphWidth: columnWidth)
                }
            }
            legend
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            let host =
                switch client.program {
                case .unidentified: "an unidentified terminal"
                case .windowsConsole: "the \(client.program.name)"
                default: client.program.name
                }
            Text("Cursor advance on \(host)").bold()
            Text(
                client.program == .unidentified
                    ? "No model: an unidentified terminal is assumed to advance the way it paints."
                    : "Measured with DSR — see Documentation/Terminals/Terminal compatibility survey.md."
            )
            .foregroundStyle(.palette.foregroundSecondary)
        }
    }

    private func columnHeadings(glyphWidth: Int) -> some View {
        HStack(spacing: 1) {
            Text("".padded(toWidth: 3)).foregroundStyle(.palette.foregroundTertiary)
            Text("Class".padded(toWidth: 24)).foregroundStyle(.palette.foregroundTertiary)
            Text("Glyph".padded(toWidth: glyphWidth)).foregroundStyle(.palette.foregroundTertiary)
            Text("Wide".padded(toWidth: 5)).foregroundStyle(.palette.foregroundTertiary)
            Text("Moves".padded(toWidth: 6)).foregroundStyle(.palette.foregroundTertiary)
            Text("Workaround").foregroundStyle(.palette.foregroundTertiary)
        }
    }

    private func row(for cluster: Cluster, glyphWidth: Int) -> some View {
        let width = cluster.character.terminalWidth
        let advance = TerminalClient.cursorAdvance(of: cluster.character, on: client.program)
        let diverges = width != advance
        return HStack(spacing: 1) {
            Text((diverges ? "!" : "ok").padded(toWidth: 3))
                .foregroundStyle(diverges ? .palette.warning : .palette.success)
            Text(cluster.name.padded(toWidth: 24))
            // The glyph column is padded to its CLAIMED width and no further,
            // so a terminal that advances differently visibly ragged-edges this
            // column — the table is itself a test.
            Text(cluster.text.padded(toWidth: glyphWidth))
            Text("\(width)".padded(toWidth: 5)).foregroundStyle(.palette.foregroundSecondary)
            Text("\(advance)".padded(toWidth: 6))
                .foregroundStyle(diverges ? .palette.warning : .palette.foregroundSecondary)
            Text(workaround(for: cluster, diverges: diverges))
                .foregroundStyle(.palette.foregroundTertiary)
        }
    }

    /// What TUI does about a divergence — named rather than described, so a
    /// reader can find it in the source.
    private func workaround(for cluster: Cluster, diverges: Bool) -> String {
        guard client.program != .unidentified else {
            return diverges ? "none — terminal not identified" : ""
        }
        guard diverges else { return "" }
        let hasSkinTone = cluster.text.unicodeScalars.contains { (0x1F3FB...0x1F3FF).contains($0.value) }
        if hasSkinTone {
            // What `TerminalClient.compensating` does with the tone on each
            // host — not a two-way switch: only tmux still strips.
            switch client.program {
            case .ghostty: return "kept — Ghostty merges them correctly"
            case .xtermJS: return "kept — its graphemes addon merges them correctly"
            case .windowsTerminal: return "kept — Windows Terminal merges them correctly"
            case .appleTerminal: return "separated — base, ZWNJ, modifier (withTerminalAppCursorCompensation)"
            case .iTerm2, .warp, .gnomeTerminal, .windowsConsole: return "kept, detached — advance measured per host"
            case .tmux: return "modifier stripped (withSkinToneFallback)"
            case .unidentified: return "none — terminal not identified"
            }
        }
        return advanceIsShort(cluster) ? "CUF after the glyph" : "cursor pulled back"
    }

    private func advanceIsShort(_ cluster: Cluster) -> Bool {
        TerminalClient.cursorAdvance(of: cluster.character, on: client.program)
            < cluster.character.terminalWidth
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Wide  = cells TUI lays the cluster out as (Character.terminalWidth).")
                .foregroundStyle(.palette.foregroundTertiary)
            Text("Moves = cells this terminal actually advances the cursor by.")
                .foregroundStyle(.palette.foregroundTertiary)
            Text("Where they differ, the row after the glyph would shift — hence the workaround.")
                .foregroundStyle(.palette.foregroundTertiary)
        }
    }
}
