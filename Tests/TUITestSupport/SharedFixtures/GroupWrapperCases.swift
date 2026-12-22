//  🖥️ TUI — A Terminal UI framework for Swift
//  GroupWrapperCases.swift
//
//  Modifiers of `TUIFoundation`'s to write on a `Group`, a `ForEach` or a
//  `Section`, one for each kind of wrapper that hands their members on since
//  GROUP-WRAPPERS: SwiftUI puts a modifier written on a group round each of
//  its members, so the container round it still has each member as a child
//  of its own (`Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/`).
//
//  Created by Wade Tregaskis
//  License: MIT

// Built for tests only: a plain `swift build -c release` compiles this file empty (see TUITestSupport in Package.swift).
#if TUI_TEST_SUPPORT && canImport(Testing)

import Testing

import TUIDragAndDrop
import TUIFoundation

/// A modifier written on a group, by the name a failing test prints.
package struct GroupWrapperCase: CustomTestStringConvertible, Sendable {
    package let name: String

    /// The modifier, written on the group.
    package let apply: @MainActor @Sendable (any View) -> any View

    package var testDescription: String { name }

    package init(_ name: String, _ apply: @escaping @MainActor @Sendable (any View) -> any View) {
        self.name = name
        self.apply = apply
    }

    /// One modifier for each kind: layers and clips, layout, interaction,
    /// focus, preferences, environment-like settings.
    package static let all: [Self] = [
        Self("overlay") { $0.overlay { Text(verbatim: "") } },
        Self("background") { $0.background { Text(verbatim: "") } },
        Self("background(_:in:)") { $0.background(Color.red, in: Rectangle()) },
        Self("clipped") { $0.clipped() },
        Self("clipShape") { $0.clipShape(Rectangle()) },
        Self("mask") { $0.mask { Color.red } },
        Self("safeAreaPadding") { $0.safeAreaPadding(0) },
        Self("containerShape") { $0.containerShape(Rectangle()) },
        Self("coordinateSpace") { $0.coordinateSpace(.named("g")) },
        Self("onHover") { $0.onHover { _ in } },
        Self("onContinuousHover") { $0.onContinuousHover { _ in } },
        Self("pointerStyle") { $0.pointerStyle(.link) },
        Self("focusable") { $0.focusable() },
        Self("onKeyPress") { $0.onKeyPress { _ in .ignored } },
        Self("draggable") { $0.draggable("x") },
        Self("dropDestination") { $0.dropDestination(for: String.self) { _, _ in false } },
        Self("onModifierKeysChanged") { $0.onModifierKeysChanged { _, _ in } },
        Self("typeSelectEquivalent") { $0.typeSelectEquivalent("x") },
        Self("onSubmit") { $0.onSubmit {} },
        Self("submitScope") { $0.submitScope() },
        Self("refreshable") { $0.refreshable {} },
        Self("focusedValue") { $0.focusedValue(\.groupWrapperProbe, 1) },
        Self("preference") { $0.preference(key: GroupWrapperSum.self, value: 1) },
        Self("transformPreference") { $0.transformPreference(GroupWrapperSum.self) { $0 += 1 } },
        Self("onPreferenceChange") { $0.onPreferenceChange(GroupWrapperSum.self) { _ in } },
        Self("overlayPreferenceValue") { $0.overlayPreferenceValue(GroupWrapperSum.self) { _ in EmptyView() } },
        Self("stack") { $0.focusable().onHover { _ in }.overlay { EmptyView() } },
    ]
}

/// A preference that sums what each member reports.
package struct GroupWrapperSum: PreferenceKey {
    package static let defaultValue = 0
    package static func reduce(value: inout Int, nextValue: () -> Int) { value += nextValue() }
}

/// A focused value for `.focusedValue` on a group.
package struct GroupWrapperProbeKey: FocusedValueKey {
    package typealias Value = Int
}

extension FocusedValues {
    package var groupWrapperProbe: Int? {
        get { self[GroupWrapperProbeKey.self] }
        set { self[GroupWrapperProbeKey.self] = newValue }
    }
}

#endif
