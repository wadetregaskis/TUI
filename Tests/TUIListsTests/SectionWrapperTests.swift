//  🖥️ TUI — A Terminal UI framework for Swift
//  SectionWrapperTests.swift
//
//  A `Section` with a modifier on it is still a section — to the section APIs
//  and to a `List` — whatever the modifier, under a stack of them, and in a
//  `ForEach` of sections: SwiftUI keeps it one in every container that reads
//  one, the modifier on each of its parts
//  (`Tools/SwiftUIProbes/Modified sections (SECTION-WRAPPERS)/`). Before,
//  only a few wrappers conformed to the protocols the containers asked, so
//  `.foregroundStyle`, `.tint` and `.disabled`, among some thirty, made the
//  section one plain view (SECTION-WRAPPERS, 2026-12-06).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUILists
@testable import TUITestSupport

/// The shape of each section a transform was handed.
private struct Shape: Equatable, CustomStringConvertible {
    let headers: Int
    let contents: Int
    let footers: Int
    let hasActions: Bool

    var description: String { "h\(headers)c\(contents)f\(footers)\(hasActions ? "+actions" : "")" }
}

@MainActor
private final class Captured {
    var shapes: [Shape] = []
}

@MainActor
@Suite("A section with a modifier on it")
struct SectionWrapperTests {

    /// A section with a header, two rows and a footer.
    private func section(_ name: String = "S") -> some View {
        Section {
            Text(verbatim: "\(name) one")
            Text(verbatim: "\(name) two")
        } header: {
            Text(verbatim: "\(name) head")
        } footer: {
            Text(verbatim: "\(name) foot")
        }
    }

    /// The sections `Group(sections:)` hands its transform.
    private func shapes(_ content: some View) -> [Shape] {
        let captured = Captured()
        _ = renderToBuffer(
            Group(sections: content) { sections -> EmptyView in
                captured.shapes = sections.map {
                    Shape(
                        headers: $0.header.count, contents: $0.content.count, footers: $0.footer.count,
                        hasActions: $0.actions.content != nil)
                }
                return EmptyView()
            },
            context: makeRenderContext(width: 40, height: 10))
        return captured.shapes
    }

    private func shapes(around wrapped: any View) -> [Shape] {
        func opened<V: View>(_ view: V) -> [Shape] {
            shapes(
                Group {
                    Text(verbatim: "loose")
                    view
                })
        }
        return opened(wrapped)
    }

    private let loose = Shape(headers: 0, contents: 1, footers: 0, hasActions: false)
    private let whole = Shape(headers: 1, contents: 2, footers: 1, hasActions: false)

    // MARK: - The section APIs

    @Test("The section APIs read it as a section, its header, rows and footer apart", arguments: SectionWrapperCase.all)
    func sectionAPIs(_ wrapper: SectionWrapperCase) {
        #expect(shapes(around: wrapper.apply(section())) == [loose, whole])
    }

    @Test("Its type says it is a section", arguments: SectionWrapperCase.all)
    func typeSaysSection(_ wrapper: SectionWrapperCase) {
        func opened<V: View>(_ view: V) {
            #expect(isSectionType(V.self), "\(V.self)")
            #expect(typeMayBeSection(view), "\(V.self)")
        }
        opened(wrapper.apply(section()))
        func notASection<V: View>(_ view: V) {
            #expect(!isSectionType(V.self), "\(V.self)")
        }
        notASection(wrapper.apply(Text(verbatim: "x")))
    }

    @Test("A ForEach of modified sections is a run of sections, through the row memo")
    func loopOfModifiedSections() {
        let read = shapes(
            Group {
                Text(verbatim: "loose")
                ForEach(["a", "b", "c"], id: \.self) { name in
                    section(name).foregroundStyle(Color.red).disabled(name == "b")
                }
            })
        #expect(read == [loose, whole, whole, whole], "\(read)")
    }

    /// The section modifiers of `TUILists` and any other modifier, either
    /// way round: each is read through the other.
    @Test("Section actions are kept through a modifier written either side of them")
    func actionsThroughModifiers() {
        let withActions = Shape(headers: 1, contents: 2, footers: 1, hasActions: true)
        #expect(shapes(around: section().tint(.blue).sectionActions { Text(verbatim: "Act") }) == [loose, withActions])
        #expect(shapes(around: section().sectionActions { Text(verbatim: "Act") }.tint(.blue)) == [loose, withActions])
        #expect(
            shapes(around: section().listSectionSeparator(.hidden).foregroundStyle(Color.red)) == [loose, whole])
        #expect(
            shapes(around: section().foregroundStyle(Color.red).listSectionSeparator(.hidden)) == [loose, whole])
    }

    /// A section under `.padding()` with no header has none: asked of the
    /// header with the padding round it, a modified section's said it had one.
    @Test("A headerless section under a modifier keeps no header")
    func headerlessStaysHeaderless() {
        let read = shapes(around: Section { Text(verbatim: "row") }.padding(.leading, 1).foregroundStyle(Color.red))
        #expect(read == [loose, Shape(headers: 0, contents: 1, footers: 0, hasActions: false)], "\(read)")
    }

    // MARK: - An effect written once

    @MainActor
    private final class Counter {
        var value = 0
    }

    /// Renders `view` once a frame for `frames` frames, bracketed as the run
    /// loop brackets a frame.
    private func renderFrames(_ view: some View, frames: Int) {
        let context = makeRenderContext(width: 30, height: 10)
        for _ in 0..<frames {
            context.environment.lifecycle?.beginRenderPass()
            _ = renderToBuffer(view.frame(width: 30, height: 10), context: context)
            context.environment.lifecycle?.endRenderPass()
        }
    }

    /// Put back round each part, the action is keyed to the section's one
    /// place, as it is round each member of a `Group` (`OnceAcrossMembers`).
    @Test("An .onAppear on a section runs once, taken apart and in a list")
    func onAppearRunsOnce() {
        let apart = Counter()
        renderFrames(
            Group(sections: section().onAppear { apart.value += 1 }) { sections in
                ForEach(sections) { section in
                    VStack {
                        section.header
                        section.content
                        section.footer
                    }
                }
            }, frames: 3)
        #expect(apart.value == 1)
        let listed = Counter()
        renderFrames(List { section().onAppear { listed.value += 1 } }, frames: 3)
        #expect(listed.value == 1)
    }

    // MARK: - A List

    private func lines(_ view: some View) -> [String] {
        renderToBuffer(view.frame(width: 30, height: 8), context: makeRenderContext(width: 30, height: 8))
            .lines.map(\.stripped)
    }

    @Test(
        "A list draws its header and each of its rows as rows of the list, keeping their badges",
        arguments: SectionWrapperCase.all.filter(\.drawsTextAsWritten))
    func listRows(_ wrapper: SectionWrapperCase) {
        func opened<V: View>(_ view: V) -> [String] { lines(List { view }) }
        let drawn = opened(wrapper.apply(Section("Inbox") { Text("Unread").badge(3); Text("Read") }))
        #expect(drawn.contains { $0.contains("Unread") && $0.contains("3") }, "\(wrapper): \(drawn)")
        #expect(drawn.contains { $0.contains("Inbox") && !$0.contains("Unread") }, "the header is its own row: \(drawn)")
    }

    @Test(
        "A list keeps its rows' tags, so the selection is drawn on the row it names",
        arguments: SectionWrapperCase.all.filter(\.drawsTextAsWritten))
    func listSelection(_ wrapper: SectionWrapperCase) throws {
        func opened<V: View>(_ view: V) -> FrameBuffer {
            renderToBuffer(
                List(selection: .constant(Optional("b"))) { view }.frame(width: 30, height: 6),
                context: makeRenderContext(width: 30, height: 6))
        }
        let buffer = opened(wrapper.apply(Section("S") { Text("a").tag("a"); Text("b").tag("b") }))
        let row = try #require(buffer.lines.first { $0.stripped.contains("b") && !$0.stripped.contains("S") })
        #expect(row.stripped.contains("●"), "\(wrapper): the selected row carries its mark: \(row.stripped)")
    }

    @Test("A list draws a ForEach of modified sections as sections, each row its own")
    func listLoopOfModifiedSections() {
        let drawn = lines(
            List {
                ForEach(["A", "B"], id: \.self) { name in
                    Section(name) { Text("\(name) row").badge(2) }.foregroundStyle(Color.red).tint(.blue)
                }
            })
        for name in ["A", "B"] {
            #expect(drawn.contains { $0.contains("\(name) row") && $0.contains("2") }, "\(drawn)")
            #expect(drawn.contains { $0.contains(name) && !$0.contains("row") }, "the header is its own row: \(drawn)")
        }
    }

    /// The modifier reaches each part: `.foregroundStyle` colours the
    /// header's and each row's text, as it colours each member of a `Group`.
    @Test("A list draws the modifier on each part")
    func listModifierReachesParts() throws {
        let context = makeRenderContext(width: 30, height: 6)
        let plain = renderToBuffer(
            List { Section("Head") { Text("one") } }.frame(width: 30, height: 6), context: context)
        let red = renderToBuffer(
            List { Section("Head") { Text("one") }.foregroundStyle(Color.red) }.frame(width: 30, height: 6),
            context: context)
        for word in ["Head", "one"] {
            let before = try #require(plain.lines.first { $0.stripped.contains(word) })
            let after = try #require(red.lines.first { $0.stripped.contains(word) })
            #expect(before.stripped == after.stripped, "\(word): \(after.stripped)")
            #expect(before != after, "\(word) is drawn in the style: \(after.debugDescription)")
        }
    }
}
