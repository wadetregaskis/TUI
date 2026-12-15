//  🖥️ TUI — A Terminal UI framework for Swift
//  DialogButtonAxisTests.swift
//
//  `dialogButtonAxis(_:)`: a dialog's buttons side by side or stacked, and a
//  confirmation dialog in a row placed as a Mac's save question places them.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing
@testable import TUIFoundation
import TUIPresentation
@testable import TUITestSupport

@MainActor
@Suite("Dialog button axis")
struct DialogButtonAxisTests {
    private func render(_ view: some View) -> [String] {
        let context = RenderContext(
            availableWidth: 80, availableHeight: 24, tuiContext: TUIContext()
        ).isolatingRenderCache()
        return renderToBuffer(view, context: context)
            .compositingOverlays(maxWidth: 80, maxHeight: 24, palette: context.environment.palette)
            .lines.map(\.stripped)
    }

    /// The lines naming each of `titles`, in the order given.
    private func rows(_ lines: [String], _ titles: String...) -> [Int?] {
        titles.map { title in lines.firstIndex { $0.contains(title) } }
    }

    private func confirmation(_ axis: Axis?) -> some View {
        Text("base")
            .confirmationDialog("Close the document?", isPresented: .constant(true)) {
                Button("Save") {}
                Button("Don't Save", role: .destructive) {}
                Button("Cancel", role: .cancel) {}
            }
            .modifier(AxisIfAny(axis: axis))
    }

    private struct AxisIfAny: ViewModifier {
        let axis: Axis?
        func body(content: Content) -> some View {
            if let axis { content.dialogButtonAxis(axis) } else { content }
        }
    }

    @Test("A confirmation dialog stacks its buttons by default")
    func confirmationStacks() {
        let lines = render(confirmation(nil))
        let found = rows(lines, "Save ", "Don't Save", "Cancel")
        #expect(Set(found.compactMap(\.self)).count == 3, "\(lines.joined(separator: "\n"))")
    }

    @Test("Side by side, a confirmation dialog puts its first button at the trailing end, Cancel before it")
    func confirmationInARow() throws {
        let lines = render(confirmation(.horizontal))
        let row = try #require(lines.first { $0.contains("Cancel") }, "\(lines.joined(separator: "\n"))")
        let dontSave = try #require(row.range(of: "Don't Save"))
        let cancel = try #require(row.range(of: "Cancel"))
        let save = try #require(row.range(of: "Save", range: cancel.upperBound..<row.endIndex), "\(row)")
        #expect(dontSave.lowerBound < cancel.lowerBound && cancel.lowerBound < save.lowerBound, "\(row)")
    }

    @Test("Stacked, an alert puts its buttons one above another, Cancel at the bottom")
    func alertInAColumn() {
        let lines = render(
            Text("base")
                .alert("Remove it?", isPresented: .constant(true)) {
                    Button("Cancel", role: .cancel) {}
                    Button("Delete", role: .destructive) {}
                }
                .dialogButtonAxis(.vertical))
        let found = rows(lines, "Delete ", "Cancel")
        let delete = found[0], cancel = found[1]
        #expect(delete != nil && cancel != nil && delete! < cancel!, "\(lines.joined(separator: "\n"))")
    }

    @Test("The axis nearest the dialog wins")
    func nearestWins() {
        let lines = render(
            confirmation(.horizontal)
                .dialogButtonAxis(.vertical))
        let found = rows(lines, "Don't Save", "Cancel")
        #expect(found[0] != nil && found[0] == found[1], "\(lines.joined(separator: "\n"))")
    }
}
