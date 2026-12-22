//  🖥️ TUI — A Terminal UI framework for Swift
//  WalkDepthAgreementTests.swift
//
//  A view is measured at the environment depth it is drawn at, so an `AnyView`
//  notes one erased type at each place on every walk, and an environment
//  slot is one slot (HUNT-DEPTH, after ANYVIEW-FLIP).
//
//  Created by Wade Tregaskis
//  License: MIT

// The walks are witnessed in debug builds only.
#if DEBUG

import Foundation
import Testing

@testable import TUIAppTestSupport
@testable import TUIDragAndDrop
import TUIForms
@testable import TUIFoundation
import TUILists
import TUIPickers
import TUITesting
@testable import TUIView

/// An `AnyView` of an `AnyView`: two erased views at one identity, which
/// note under two depths there, so a measure one depth off the drawing notes
/// the outer one's type where the drawing notes the inner one's.
@MainActor
private func twiceErased(_ text: String) -> AnyView {
    AnyView(AnyView(Text(text)))
}

/// ``twiceErased(_:)`` of a row that fills its offer.
@MainActor
private func filling(_ text: String) -> AnyView {
    AnyView(AnyView(HStack { Text(text); Spacer() }))
}

/// Its subviews side by side, each at its own width: a layout of the app's
/// own, which may give a guide a value of its own.
private struct RowOfSubviews: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> ViewSize {
        ViewSize(width: subviews.reduce(0) { $0 + $1.sizeThatFits(.unspecified).width }, height: 1)
    }

    func placeSubviews(in bounds: CellRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.x
        for subview in subviews {
            subview.place(at: CellPoint(x: x, y: bounds.y), proposal: .unspecified)
            x += subview.sizeThatFits(.unspecified).width
        }
    }
}

@MainActor
@Suite("A view is measured at the depth it is drawn at")
struct WalkDepthAgreementTests {
    /// What `view`'s walks disagreed on over four frames: views measured at a
    /// depth they were not drawn at, and places that noted two erased types.
    private func disagreements(
        width: Int = 40, height: Int = 8, _ content: @escaping () -> some View
    ) -> [String] {
        let app = TestApp(width: width, height: height, content: content)
        let audit = WalkDepthAudit()
        audit.record(app.renderCache) {
            var now: Int64 = 0
            for _ in 0..<4 {
                now += 16_666_667
                app.frame(atNanos: now)
            }
        }
        #expect(audit.visitedPlaces > 0, "the audit heard no walk")
        return audit.disagreements + audit.mixedErasedTypes.map { "erased: " + $0 }
    }

    @Test("A container shape's content is measured as deep as it is drawn, inside the shape it is told")
    func containerShape() {
        let found = disagreements {
            VStack {
                Text("above")
                twiceErased("shaped").containerShape(RoundedRectangle(cornerRadius: 1))
            }
        }
        #expect(found.isEmpty, "\(found.joined(separator: "\n"))")
    }

    @Test("A draggable view's content is measured as deep as it is drawn, told whether its stop is focused")
    func draggable() {
        let found = disagreements {
            VStack {
                Text("above")
                twiceErased("drag me").draggable("payload")
            }
        }
        #expect(found.isEmpty, "\(found.joined(separator: "\n"))")
    }

    @Test("A drop destination's content is measured as deep as it is drawn, told whether its stop is focused")
    func dropDestination() {
        let found = disagreements {
            VStack {
                Text("above")
                twiceErased("drop here").dropDestination(for: String.self) { _, _ in true }
            }
        }
        #expect(found.isEmpty, "\(found.joined(separator: "\n"))")
    }

    @Test("A columns form measures each row for its columns at a place of the row's own")
    func formColumnProbes() {
        let found = disagreements(width: 50, height: 12) {
            Form {
                Toggle(isOn: .constant(true)) { Text("Text") }
                Toggle(isOn: .constant(false)) { Label("Label", systemImage: "star") }
            }
            .formStyle(.columns)
        }
        #expect(found.isEmpty, "\(found.joined(separator: "\n"))")
    }

    @Test("A grouped form's labelled row measures its label and its control each at a place of its own")
    func groupedFormRow() {
        let found = disagreements(width: 50, height: 12) {
            Form {
                Toggle(isOn: .constant(true)) { Text("Toggle") }
                Picker(selection: .constant(1)) {
                    Text("One").tag(1)
                    Text("Two").tag(2)
                } label: {
                    twiceErased("Size")
                }
            }
            .formStyle(.grouped)
        }
        #expect(found.isEmpty, "\(found.joined(separator: "\n"))")
    }

    @Test("A form field's label in the label column is measured as deep as it is drawn, inside its dimming AnyView")
    func detachedLabel() {
        let found = disagreements(width: 50, height: 10) {
            Form {
                Picker(selection: .constant(1)) {
                    Text("One").tag(1)
                    Text("Two").tag(2)
                } label: {
                    twiceErased("Size")
                }
            }
            .formStyle(.columns)
        }
        #expect(found.isEmpty, "\(found.joined(separator: "\n"))")
    }

    @Test("A plain button's label is measured as deep as it is drawn, under the ink it is drawn in")
    func plainButtonLabel() {
        let found = disagreements {
            // Labels that fill their offer, which a plain face asks of them.
            VStack {
                Text("above")
                Button {} label: { filling("plain") }.buttonStyle(.plain)
                Link(destination: URL(string: "https://example.com")!) { filling("link") }
            }
        }
        #expect(found.isEmpty, "\(found.joined(separator: "\n"))")
    }

    @Test("A separator default outside a list is measured as deep as it is drawn, under the default it writes")
    func separatorDefault() {
        let found = disagreements {
            VStack {
                Text("above")
                twiceErased("rows").listRowSeparator(.hidden)
                twiceErased("tinted").listRowSeparatorTint(.red)
                twiceErased("sections").listSectionSeparator(.hidden)
            }
        }
        #expect(found.isEmpty, "\(found.joined(separator: "\n"))")
    }

    @Test("A toggle's label is measured as deep as it is drawn, in its dimmed colour and its subtitle's")
    func toggleLabel() {
        let found = disagreements(height: 10) {
            VStack {
                Text("above")
                Toggle(isOn: .constant(true)) { twiceErased("dimmed") }.disabled(true)
                Toggle(isOn: .constant(false)) {
                    Text("title")
                    twiceErased("subtitle")
                }
            }
        }
        #expect(found.isEmpty, "\(found.joined(separator: "\n"))")
    }

    @Test("A bordered layout's subviews are laid out for a guide as deep as they are drawn, inside each ring")
    func borderedLayoutGuide() {
        // A layout of the app's own may give a guide a value of its own, so
        // the root's query lays its subviews out, through both rings.
        let found = disagreements {
            AnyLayout(RowOfSubviews()) {
                Text("x")
                Text("y")
            }
            .border()
            .border()
        }
        #expect(found.isEmpty, "\(found.joined(separator: "\n"))")
    }

    @Test("A toolbar item is measured as deep as it is drawn, whichever way the bar reaches it")
    func toolbarItem() {
        let found = disagreements(width: 60, height: 10) {
            // Customizable: the row is drawn inside the bar's context menu.
            Text("page")
                .toolbar(id: "bar") {
                    ToolbarItem(id: "erased", placement: .primaryAction) { twiceErased("item") }
                }
        }
        #expect(found.isEmpty, "\(found.joined(separator: "\n"))")
    }

    @Test("The audit holds a walk served a memoised picture to the depths other walks drew at")
    func servedDrawing() {
        // Two AnyViews at one identity, outer at depth 2 and inner at 3. The
        // first walk draws both; the second measures both afresh and is
        // served its picture below the outer one, so it draws that one only.
        let cache = RenderCache()
        let audit = WalkDepthAudit()
        audit.listen(to: cache)
        defer { audit.stopListening(to: cache) }
        let row = ViewIdentity(path: "Root/Row")
        func visit(_ depth: Int, walk: UInt64, measuring: Bool) {
            cache.walkWitness?(
                WalkVisit(type: AnyView.self, identity: row, depth: depth, walk: walk, isMeasuring: measuring))
        }
        for depth in [2, 3] {
            visit(depth, walk: 1, measuring: true)
            visit(depth, walk: 1, measuring: false)
            visit(depth, walk: 2, measuring: true)
        }
        visit(2, walk: 2, measuring: false)
        #expect(audit.disagreements.isEmpty, "\(audit.disagreements.joined(separator: "\n"))")
        // A measure one deeper than any walk draws is still one.
        visit(4, walk: 2, measuring: true)
        #expect(audit.disagreements == ["AnyView at Root/Row: measured at 2,3,4, drawn at 2,3"] as [String])
    }
}

#endif
