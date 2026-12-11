//  🖥️ TUI — A Terminal UI framework for Swift
//  FormLabelsHiddenContainerTests.swift
//
//  `.labelsHidden()` on a `Section`, `ForEach`, or `Group` inside a `Form`
//  must hide the labels of extracted `LabeledContent` and `FormFieldControl`
//  rows and omit them from `pillarWidth`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIForms
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

private struct ProbeFieldControl: View, FormFieldControl {
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: 1) {
            Text(verbatim: label)
            Text(verbatim: value)
        }
    }

    func formFieldParts(in environment: EnvironmentValues) -> (label: AnyView, control: AnyView)? {
        (AnyView(Text(verbatim: label)), AnyView(Text(verbatim: value)))
    }
}

@MainActor
@Suite("Form container .labelsHidden() propagation")
struct FormLabelsHiddenContainerTests {
    private func render(_ view: some View, width: Int = 50, height: Int = 12) -> [String] {
        let context = RenderContext(availableWidth: width, availableHeight: height, tuiContext: TUIContext())
        return renderToScreen(view, context: context).lines.map(\.stripped)
    }

    @Test(".labelsHidden() on Section hides LabeledContent and FormFieldControl labels and collapses pillar")
    func labelsHiddenOnSectionHidesLabelsAndCollapsesPillar() {
        let form = Form {
            Section {
                LabeledContent("Very Long Label") { Text(verbatim: "Val1") }
                ProbeFieldControl(label: "Another Long Field", value: "Val2")
            }
            .labelsHidden()
        }
        .formStyle(.columns)

        let lines = render(form)
        let joined = lines.joined(separator: "\n")
        #expect(!joined.contains("Very Long Label"), "LabeledContent label was still drawn:\n\(joined)")
        #expect(!joined.contains("Another Long Field"), "FormFieldControl label was still drawn:\n\(joined)")
        #expect(lines.contains { $0.hasPrefix("Val1") }, "Val1 should sit at column 0 with collapsed pillar:\n\(joined)")
        #expect(lines.contains { $0.hasPrefix("Val2") }, "Val2 should sit at column 0 with collapsed pillar:\n\(joined)")
    }

    @Test(".labelsHidden() on ForEach excludes loop rows from Form pillarWidth and hides their labels")
    func labelsHiddenOnForEachHidesLabelsAndExcludesPillar() {
        let form = Form {
            ForEach([1], id: \.self) { _ in
                LabeledContent("Very Long Hidden Label") { Text(verbatim: "ValHidden") }
            }
            .labelsHidden()
            LabeledContent("Key") { Text(verbatim: "ValVisible") }
        }
        .formStyle(.columns)

        let lines = render(form)
        let joined = lines.joined(separator: "\n")
        #expect(!joined.contains("Very Long Hidden Label"), "ForEach LabeledContent label leaked:\n\(joined)")
        let visibleRow = lines.first { $0.contains("Key") }
        #expect(visibleRow?.hasPrefix("Key ") == true, "hidden ForEach widened pillar:\n\(joined)")
    }
}
