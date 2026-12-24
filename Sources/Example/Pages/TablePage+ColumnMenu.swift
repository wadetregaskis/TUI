//  🖥️ TUI — A Terminal UI framework for Swift
//  TablePage+ColumnMenu.swift
//
//  The sortable table's items for its Time column, in the title's menu and in
//  a cell's: seconds or minutes, and the times as a picture on the clipboard.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUI

extension View {
    /// Adds the Time column's items to the menus of the table of `tracks`.
    func trackLengthMenu(tracks: [Track], showsSeconds: Binding<Bool>) -> some View {
        tableColumnMenu(forSelectionType: Track.ID.self) { rows, column in
            if column == Track.lengthColumn {
                Toggle("page.table.columnMenu.seconds", isOn: showsSeconds)
                CopyLengthsButton(tracks: rows.isEmpty ? tracks : tracks.filter { rows.contains($0.id) })
            }
        }
    }
}

/// Copies the tracks' lengths as a bar chart, where the clipboard takes a picture.
private struct CopyLengthsButton: View {
    let tracks: [Track]

    @Environment(\.copyToClipboard) private var copyToClipboard

    var body: some View {
        Button("page.table.columnMenu.copyChart") {
            copyToClipboard(
                Track.lengthsChart(of: tracks),
                text: tracks.map { "\($0.title)\t\($0.length)" }.joined(separator: "\n"))
        }
        .disabled(!copyToClipboard.copiesPictures)
    }
}

extension Track {
    /// The Time column's `customizationID`.
    static let lengthColumn = "length"

    /// The tracks' lengths as horizontal bars, one a track, the longest as wide
    /// as the picture.
    static func lengthsChart(of tracks: [Self]) -> RGBAImage {
        let width = 480
        let bar = 24
        let gap = 8
        let longest = max(1, tracks.map(\.seconds).max() ?? 1)
        let ink = RGBA(r: 64, g: 128, b: 224)
        let paper = RGBA(r: 255, g: 255, b: 255)
        var pixels: [RGBA] = []
        pixels.reserveCapacity(width * tracks.count * (bar + gap))
        for track in tracks {
            let filled = width * track.seconds / longest
            for line in 0..<(bar + gap) {
                for x in 0..<width { pixels.append(line < bar && x < filled ? ink : paper) }
            }
        }
        return RGBAImage(width: width, height: tracks.count * (bar + gap), pixels: pixels)
    }
}
