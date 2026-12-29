//  🖥️ TUI — A Terminal UI framework for Swift
//  SelectionDisabling.swift
//
//  How a picker learns that one of its options is `.selectionDisabled()`
//  (`SelectionDisabledModifier`), without drawing it.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIView

/// A view that says whether what it holds can be selected in the container
/// round it: `.selectionDisabled(_:)`.
@MainActor
package protocol SelectionDisabling {
    /// Whether it cannot.
    var disablesSelection: Bool { get }
}

extension Subview {
    // Measured: `Tools/SwiftUIProbes/Disabled picker options/options.out`.
    /// Whether this member is `.selectionDisabled()`, said on it before or after
    /// its other modifiers. The one nearest the view wins, as in SwiftUI.
    ///
    /// NOT a container value (``ContainerValues``), though it is read the same
    /// way: a type that writes one has its `List` build every row in the window
    /// to look for a tag, and most rows that say this have none.
    @MainActor package var isSelectionDisabled: Bool {
        var current = memberView
        // As container values are read: an `AnyView` is what it erases, and a
        // `ForEach` row's memo is asked for its type before the row is built.
        while type(of: current) == AnyView.self, let erased = current as? AnyView { current = erased.erasedView }
        if !Self.mayDisableSelection(type(of: current)) {
            guard let memo = current as? any _ValueMemoWrapping, Self.mayDisableSelection(memo.memoizedContentType)
            else { return false }
            current = memo.memoizedContent
        }
        var isDisabled = false
        while true {
            if let stated = current as? any SelectionDisabling { isDisabled = stated.disablesSelection }
            guard let wrapper = current as? any SingleContentWrapper else { return isDisabled }
            current = wrapper.wrappedContent
        }
    }
}

extension Subview {
    /// Whether a view of `type` can hold a ``SelectionDisabling`` one, through the
    /// wrappers a container looks through: told from the types alone.
    @MainActor
    private static func mayDisableSelection(_ type: any View.Type) -> Bool {
        var current = type
        while true {
            if current is any SelectionDisabling.Type { return true }
            guard let wrapper = current as? any SingleContentWrapper.Type else { return false }
            current = wrappedContentType(of: wrapper)
        }
    }

    /// The type `wrapper` wraps.
    @MainActor
    private static func wrappedContentType<Wrapper: SingleContentWrapper>(of wrapper: Wrapper.Type) -> any View.Type {
        Wrapper.WrappedContent.self
    }
}

// MARK: - Who Answers for It

extension EnvironmentValues {
    private struct IsPickerOptionKey: EnvironmentKey {
        static let defaultValue = false
    }

    /// Whether this is drawn as an option of a picker, which reads
    /// `.selectionDisabled(_:)` itself and draws the option disabled. The
    /// modifier then neither dims it a second time nor tells a `List` round the
    /// picker that the picker's row cannot be selected.
    package var isPickerOption: Bool {
        get { self[IsPickerOptionKey.self] }
        set { self[IsPickerOptionKey.self] = newValue }
    }
}
