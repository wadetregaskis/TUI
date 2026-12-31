//  🖥️ TUI — A Terminal UI framework for Swift
//  GroupRenderTests.swift
//
//  Buffer-level render audit for Group. Group imposes no layout of its
//  own: it must be transparent, flattening its children into the
//  surrounding container.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIEffects
@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("Group rendering")
struct GroupRenderTests {

    private func ctx(width: Int = 30, height: Int = 8) -> RenderContext {
        makeBareRenderContext(width: width, height: height)
    }

    // MARK: - Transparency

    @Test("A bare Group stacks its children vertically like an implicit VStack")
    func bareGroupStacksChildren() throws {
        let buffer = renderToBuffer(
            Group {
                Text("First")
                Text("Second")
            },
            context: ctx()
        )
        try #require(buffer.lines.count == 2)
        #expect(buffer.lines[0].stripped == "First")
        #expect(buffer.lines[1].stripped == "Second")
    }

    @Test("A single-view Group renders exactly that view")
    func singleViewGroup() throws {
        let buffer = renderToBuffer(Group { Text("only") }, context: ctx())
        try #require(buffer.lines.count == 1)
        #expect(buffer.lines[0].stripped == "only")
    }

    // MARK: - Flattening into a VStack

    @Test("Group flattens into a VStack so spacing applies between grouped views")
    func flattensIntoVStack() throws {
        // If Group nested instead of flattening, the VStack spacing would
        // not appear between A and B.
        let buffer = renderToBuffer(
            VStack(spacing: 1) {
                Group {
                    Text("A")
                    Text("B")
                }
            },
            context: ctx()
        )
        try #require(buffer.lines.count == 3, "Expected A, blank, B")
        #expect(buffer.lines[0].stripped == "A")
        #expect(buffer.lines[1].stripped.trimmingCharacters(in: .whitespaces).isEmpty)
        #expect(buffer.lines[2].stripped == "B")
    }

    @Test("Group siblings interleave with non-grouped siblings in a VStack")
    func interleavesInVStack() {
        let buffer = renderToBuffer(
            VStack(alignment: .leading) {
                Group {
                    Text("one")
                    Text("two")
                }
                Text("three")
            },
            context: ctx()
        )
        #expect(buffer.lines.count == 3)
        // The VStack pads shorter lines to the widest line's width ("three").
        #expect(
            buffer.lines.map { $0.stripped.trimmingCharacters(in: .whitespaces) }
                == ["one", "two", "three"]
        )
    }

    // MARK: - Flattening into an HStack

    @Test("Group flattens into an HStack so children lay out horizontally")
    func flattensIntoHStack() throws {
        let buffer = renderToBuffer(
            HStack(spacing: 1) {
                Group {
                    Text("A")
                    Text("B")
                }
            },
            context: ctx()
        )
        try #require(buffer.lines.count == 1)
        #expect(buffer.lines[0].stripped == "A B", "Grouped children spaced like direct HStack children")
    }

    // MARK: - Modifier propagation

    @Test("A modifier on a Group applies to all grouped children")
    func modifierAppliesToChildren() {
        // foregroundColor should not change the stripped text, but must
        // not collapse or drop children either.
        let buffer = renderToBuffer(
            VStack(alignment: .leading) {
                Group {
                    Text("x")
                    Text("y")
                }
                .foregroundStyle(.red)
            },
            context: ctx()
        )
        #expect(buffer.lines.count == 2)
        #expect(buffer.lines.map { $0.stripped } == ["x", "y"])
    }

    // MARK: - Modifier Distribution (Metamorphic Oracle)

    /// SwiftUI's rule: a modifier on `Group { A; B }` renders identically to
    /// writing that modifier on each member individually. Comparing the two
    /// spellings directly catches both vertical-rotation regressions and any
    /// modifier that fails to distribute across grouped members.
    nonisolated enum DistributionKind: Sendable {
        case padding
        case foregroundStyle
        case opacity
        case frame
        case disabled
        case environment
        case tint
        case redacted
        case offset
        case hidden
        case grayscale
        case badge
        case tag
        case zIndexRow
        case layoutPriority
        case zIndexStack
        case position
    }

    nonisolated struct DistributionCase: Sendable, CustomTestStringConvertible {
        let name: String
        let kind: DistributionKind
        var width: Int = 30
        var height: Int = 8
        var expectedLines: Int? = 1
        var checksRawLines = false
        var testDescription: String { name }

        @MainActor
        func renderPair(context: RenderContext) -> (grouped: FrameBuffer, written: FrameBuffer) {
            switch kind {
            case .padding:
                let grouped = renderToBuffer(
                    HStack(spacing: 1) { Group { Text("A"); Text("B") }.padding(.horizontal, 1) }, context: context)
                let written = renderToBuffer(
                    HStack(spacing: 1) { Text("A").padding(.horizontal, 1); Text("B").padding(.horizontal, 1) },
                    context: context)
                return (grouped, written)
            case .foregroundStyle:
                let grouped = renderToBuffer(
                    HStack(spacing: 1) { Group { Text("A"); Text("B") }.foregroundStyle(.red) }, context: context)
                let written = renderToBuffer(
                    HStack(spacing: 1) { Text("A").foregroundStyle(.red); Text("B").foregroundStyle(.red) },
                    context: context)
                return (grouped, written)
            case .opacity:
                let grouped = renderToBuffer(
                    HStack(spacing: 1) { Group { Text("A"); Text("B") }.opacity(0.5) }, context: context)
                let written = renderToBuffer(
                    HStack(spacing: 1) { Text("A").opacity(0.5); Text("B").opacity(0.5) }, context: context)
                return (grouped, written)
            case .frame:
                let grouped = renderToBuffer(
                    HStack(spacing: 0) { Group { Text("A"); Text("B") }.frame(width: 5) }, context: context)
                let written = renderToBuffer(
                    HStack(spacing: 0) { Text("A").frame(width: 5); Text("B").frame(width: 5) }, context: context)
                return (grouped, written)
            case .disabled:
                let grouped = renderToBuffer(
                    HStack(spacing: 1) { Group { Text("A"); Text("B") }.disabled(true) }, context: context)
                let written = renderToBuffer(
                    HStack(spacing: 1) { Text("A").disabled(true); Text("B").disabled(true) }, context: context)
                return (grouped, written)
            case .environment:
                let grouped = renderToBuffer(
                    HStack(spacing: 1) { Group { Text("A"); Text("B") }.environment(\.lineLimit, 3) }, context: context)
                let written = renderToBuffer(
                    HStack(spacing: 1) { Text("A").environment(\.lineLimit, 3); Text("B").environment(\.lineLimit, 3) },
                    context: context)
                return (grouped, written)
            case .tint:
                let grouped = renderToBuffer(
                    HStack(spacing: 1) { Group { Text("A"); Text("B") }.tint(.blue) }, context: context)
                let written = renderToBuffer(
                    HStack(spacing: 1) { Text("A").tint(.blue); Text("B").tint(.blue) }, context: context)
                return (grouped, written)
            case .redacted:
                let grouped = renderToBuffer(
                    HStack(spacing: 1) { Group { Text("A"); Text("B") }.redacted(reason: .placeholder) },
                    context: context)
                let written = renderToBuffer(
                    HStack(spacing: 1) {
                        Text("A").redacted(reason: .placeholder)
                        Text("B").redacted(reason: .placeholder)
                    }, context: context)
                return (grouped, written)
            case .offset:
                let grouped = renderToBuffer(
                    HStack(spacing: 1) { Group { Text("A"); Text("B") }.offset(x: 1, y: 0) }, context: context)
                let written = renderToBuffer(
                    HStack(spacing: 1) { Text("A").offset(x: 1, y: 0); Text("B").offset(x: 1, y: 0) },
                    context: context)
                return (grouped, written)
            default:
                return renderVisualOrLayoutPair(context: context)
            }
        }

        @MainActor
        private func renderVisualOrLayoutPair(context: RenderContext) -> (grouped: FrameBuffer, written: FrameBuffer) {
            switch kind {
            case .hidden:
                let grouped = renderToBuffer(
                    HStack(spacing: 1) { Group { Text("A"); Text("B") }.hidden() }, context: context)
                let written = renderToBuffer(
                    HStack(spacing: 1) { Text("A").hidden(); Text("B").hidden() }, context: context)
                return (grouped, written)
            case .grayscale:
                let grouped = renderToBuffer(
                    HStack(spacing: 1) { Group { Text("A"); Text("B") }.grayscale(1) }, context: context)
                let written = renderToBuffer(
                    HStack(spacing: 1) { Text("A").grayscale(1); Text("B").grayscale(1) }, context: context)
                return (grouped, written)
            case .badge:
                let grouped = renderToBuffer(
                    HStack(spacing: 1) { Group { Text("A"); Text("B") }.badge(2) }, context: context)
                let written = renderToBuffer(
                    HStack(spacing: 1) { Text("A").badge(2); Text("B").badge(2) }, context: context)
                return (grouped, written)
            case .tag:
                let grouped = renderToBuffer(
                    HStack(spacing: 1) { Group { Text("A"); Text("B") }.tag(1) }, context: context)
                let written = renderToBuffer(
                    HStack(spacing: 1) { Text("A").tag(1); Text("B").tag(1) }, context: context)
                return (grouped, written)
            case .zIndexRow:
                let grouped = renderToBuffer(
                    HStack(spacing: 1) { Group { Text("A"); Text("B") }.zIndex(1) }, context: context)
                let written = renderToBuffer(
                    HStack(spacing: 1) { Text("A").zIndex(1); Text("B").zIndex(1) }, context: context)
                return (grouped, written)
            case .layoutPriority:
                let grouped = renderToBuffer(
                    HStack(spacing: 1) { Group { Text("A"); Text("B") }.layoutPriority(1) }, context: context)
                let written = renderToBuffer(
                    HStack(spacing: 1) { Text("A").layoutPriority(1); Text("B").layoutPriority(1) }, context: context)
                return (grouped, written)
            case .zIndexStack:
                let grouped = renderToBuffer(
                    ZStack(alignment: .leading) { Group { Text("AAA"); Text("B") }.zIndex(1); Text("ccccc") },
                    context: context)
                let written = renderToBuffer(
                    ZStack(alignment: .leading) { Text("AAA").zIndex(1); Text("B").zIndex(1); Text("ccccc") },
                    context: context)
                return (grouped, written)
            case .position:
                let grouped = renderToBuffer(
                    HStack(spacing: 0) { Group { Text("A"); Text("B") }.position(x: 1, y: 0) }, context: context)
                let written = renderToBuffer(
                    HStack(spacing: 0) { Text("A").position(x: 1, y: 0); Text("B").position(x: 1, y: 0) },
                    context: context)
                return (grouped, written)
            default:
                preconditionFailure("handled in renderPair: \(kind)")
            }
        }
    }

    nonisolated private static let distributionCases: [DistributionCase] = [
        DistributionCase(name: "padding", kind: .padding),
        DistributionCase(name: "foregroundStyle", kind: .foregroundStyle, checksRawLines: true),
        DistributionCase(name: "opacity", kind: .opacity, checksRawLines: true),
        DistributionCase(name: "frame", kind: .frame),
        DistributionCase(name: "disabled", kind: .disabled),
        DistributionCase(name: "environment", kind: .environment),
        DistributionCase(name: "tint", kind: .tint, checksRawLines: true),
        DistributionCase(name: "redacted", kind: .redacted),
        DistributionCase(name: "offset", kind: .offset),
        DistributionCase(name: "hidden", kind: .hidden),
        DistributionCase(name: "grayscale", kind: .grayscale, checksRawLines: true),
        DistributionCase(name: "badge", kind: .badge),
        DistributionCase(name: "tag", kind: .tag),
        DistributionCase(name: "zIndex in HStack", kind: .zIndexRow),
        DistributionCase(name: "layoutPriority", kind: .layoutPriority),
        DistributionCase(name: "zIndex in ZStack", kind: .zIndexStack, expectedLines: nil),
        DistributionCase(name: "position", kind: .position, width: 10, height: 2, expectedLines: nil),
    ]

    @Test(
        "A modifier on a Group renders identically to applying it to each member",
        arguments: distributionCases)
    func modifierDistributesToEachMember(_ testCase: DistributionCase) {
        let context = ctx(width: testCase.width, height: testCase.height)
        let (grouped, written) = testCase.renderPair(context: context)
        if let expectedLines = testCase.expectedLines {
            #expect(grouped.lines.count == expectedLines, "\(testCase.name) rotated or changed row count")
        }
        #expect(grouped.lines.map(\.stripped) == written.lines.map(\.stripped))
        if testCase.checksRawLines {
            #expect(grouped.lines == written.lines, "ANSI styling differed for \(testCase.name)")
        }
        #expect(grouped.overlays.count == written.overlays.count)
    }

    /// The metadata half of the distribution rule: a member's spacer flag has
    /// to survive the wrapper the distribution puts around it.
    @Test("A Spacer inside a modified Group is still a spacer to the stack")
    func modifiedGroupKeepsSpacerMetadata() throws {
        let buffer = renderToBuffer(
            HStack(spacing: 0) {
                Group {
                    Text("A")
                    Spacer()
                    Text("B")
                }
                .padding(.vertical, 0)
            },
            context: ctx(width: 10)
        )
        try #require(buffer.lines.count == 1)
        #expect(buffer.lines[0].stripped == "A        B", "the spacer pushed B to the far edge")
    }

    @Test("A modifier on a Group leaves the enclosing stack's spacing intact")
    func modifiedGroupKeepsStackSpacing() {
        let buffer = renderToBuffer(
            VStack(spacing: 1) {
                Group {
                    Text("A")
                    Text("B")
                }
                .foregroundStyle(.red)
            },
            context: ctx()
        )
        #expect(
            buffer.lines.map { $0.stripped.trimmingCharacters(in: .whitespaces) } == ["A", "", "B"],
            "Expected A, blank, B — the members are the VStack's own children")
    }

    // MARK: - Transparent Child Resolution (the metadata channel)
    //
    // Everything above travels the two-pass `childViews` path, which is what
    // the stacks use. `childInfos` is the OTHER channel — the single-pass one
    // `TupleView` splices through for row extraction — and it was unexecuted
    // for `Group` while `Section`'s twin was covered. It is also the channel
    // per-child metadata rides on, so a `Group` that returned one opaque info
    // for the whole group would compile, render plausibly, and quietly eat
    // every child's spacer flag and z-index.

    @Test("Group.childInfos splices its children rather than wrapping them in one")
    func childInfosSplicesChildren() throws {
        let infos = Group {
            Text("A")
            Text("B")
        }
        .childInfos(context: ctx())

        try #require(infos.count == 2, "one info per grouped child, not one for the Group")
        #expect(infos[0].buffer?.lines.first?.stripped == "A")
        #expect(infos[1].buffer?.lines.first?.stripped == "B")
    }

    @Test("A Spacer inside a Group keeps its spacer flag through childInfos")
    func childInfosPreservesSpacerMetadata() throws {
        let infos = Group {
            Spacer()
            Text("tail")
        }
        .childInfos(context: ctx())

        try #require(infos.count == 2)
        #expect(infos[0].isSpacer, "an opaque wrapper would render the spacer to a buffer instead")
        #expect(infos[0].buffer == nil)
        #expect(!infos[1].isSpacer)
    }

    @Test("A z-index inside a Group survives childInfos")
    func childInfosPreservesZIndex() throws {
        let infos = Group {
            Text("under")
            Text("over").zIndex(3)
        }
        .childInfos(context: ctx())

        try #require(infos.count == 2)
        #expect(infos[0].zIndex == 0)
        #expect(infos[1].zIndex == 3, "an opaque wrapper would report the group's own z-index, 0")
    }

    /// The path a real tree takes to `Group.childInfos`: `TupleView` splices
    /// any child that is a `ChildInfoProvider`, so a nested `Group` is asked
    /// for its own children rather than rendered whole.
    @Test("A Group nested in a Group is spliced by the enclosing TupleView")
    func nestedGroupIsSpliced() {
        let infos = Group {
            Group {
                Text("A")
                Text("B")
            }
            Text("C")
        }
        .childInfos(context: ctx())

        #expect(infos.count == 3, "the inner Group contributes two siblings, not one")
        #expect(infos.compactMap { $0.buffer?.lines.first?.stripped } == ["A", "B", "C"])
    }

    // MARK: - Equatable

    @Test("Group equality is its content's equality")
    func equality() {
        // Bound to `let`s rather than written inline: two literally identical
        // expressions trip SwiftLint's identical_operands, which exists for
        // exactly the case this test is deliberately making.
        let group = Group { Text("same") }
        let twin = Group { Text("same") }
        let other = Group { Text("different") }

        #expect(group == twin)
        #expect(group != other)
    }

    // MARK: - Exceeding the ViewBuilder limit

    @Test("Group renders all children when used to exceed the 10-view limit")
    func manyChildren() {
        let buffer = renderToBuffer(
            VStack(alignment: .leading) {
                Group {
                    Text("0"); Text("1"); Text("2"); Text("3"); Text("4")
                    Text("5"); Text("6"); Text("7"); Text("8"); Text("9")
                }
            },
            context: ctx(width: 10, height: 12)
        )
        #expect(buffer.lines.count == 10)
        #expect(buffer.lines.first?.stripped == "0")
        #expect(buffer.lines.last?.stripped == "9")
    }
}
