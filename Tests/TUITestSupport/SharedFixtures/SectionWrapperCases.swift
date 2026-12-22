//  🖥️ TUI — A Terminal UI framework for Swift
//  SectionWrapperCases.swift
//
//  One modifier for each kind of wrapper `TUIFoundation` puts round a view,
//  to write on a `Section`: SwiftUI keeps a modified section a section in
//  every container that reads one, the modifier on each of its parts
//  (`Tools/SwiftUIProbes/Modified sections (SECTION-WRAPPERS)/`).
//
//  Created by Wade Tregaskis
//  License: MIT

// Built for tests only: a plain `swift build -c release` compiles this file empty (see TUITestSupport in Package.swift).
#if TUI_TEST_SUPPORT && canImport(Testing)

import Testing

import TUIFoundation
import TUIGestures

/// A modifier written on a section, by the name a failing test prints.
///
/// One for each wrapper type a modifier of `TUIFoundation`'s makes (listed by
/// walking every public `View` modifier for the wrapper type its body builds,
/// SECTION-WRAPPERS, 2026-12-06): the environment writes and the style ones,
/// the effects, the layout wrappers, the lifecycle effects, a
/// `BufferModifier` (`.padding`). A modifier `TUILists` adds for sections
/// (`.sectionActions`, `.listSectionSeparator`) is tested where it is.
package struct SectionWrapperCase: CustomTestStringConvertible, Sendable {
    package let name: String

    /// Whether the section's text is drawn as written under it — not hidden,
    /// redacted or given a badge — for a test that reads what is drawn.
    package let drawsTextAsWritten: Bool

    /// The modifier, written on `section`.
    package let apply: @MainActor @Sendable (any View) -> any View

    package var testDescription: String { name }

    package init(_ name: String, drawsTextAsWritten: Bool = true, _ apply: @escaping @MainActor @Sendable (any View) -> any View) {
        self.name = name
        self.drawsTextAsWritten = drawsTextAsWritten
        self.apply = apply
    }

    /// Every case.
    package static let all: [Self] = [
        Self("foregroundStyle") { $0.foregroundStyle(Color.red) },
        Self("tint") { $0.tint(.blue) },
        Self("disabled") { $0.disabled(true) },
        Self("opacity") { $0.opacity(0.5) },
        Self("environment") { $0.environment(\.isEnabled, true) },
        Self("transformEnvironment") { $0.transformEnvironment(\.isEnabled) { $0 = true } },
        Self("bold") { $0.bold() },
        Self("dimmed") { $0.dimmed() },
        Self("badge", drawsTextAsWritten: false) { $0.badge(2) },
        Self("frame") { $0.frame(maxWidth: .infinity, alignment: .leading) },
        Self("fixedSize") { $0.fixedSize() },
        Self("offset") { $0.offset(x: 0, y: 0) },
        Self("hidden", drawsTextAsWritten: false) { $0.hidden() },
        Self("allowsHitTesting") { $0.allowsHitTesting(false) },
        Self("zIndex") { $0.zIndex(1) },
        Self("layoutPriority") { $0.layoutPriority(1) },
        Self("contentShape") { $0.contentShape(Rectangle()) },
        Self("blendMode") { $0.blendMode(.multiply) },
        Self("animation") { $0.animation(.default, value: 1) },
        Self("keyboardShortcut") { $0.keyboardShortcut("k") },
        Self("onTapGesture") { $0.onTapGesture {} },
        Self("redacted", drawsTextAsWritten: false) { $0.redacted(reason: .placeholder) },
        Self("animatedCells") { $0.animatedCells([]) },
        Self("textSelection") { $0.textSelection(.enabled) },
        Self("onAppear") { $0.onAppear {} },
        Self("onDisappear") { $0.onDisappear {} },
        Self("task") { $0.task {} },
        Self("onChange") { $0.onChange(of: 1) {} },
        Self("padding") { $0.padding(.leading, 1) },
        Self("stack") { $0.foregroundStyle(Color.red).disabled(true).tint(.blue) },
    ]
}

#endif
