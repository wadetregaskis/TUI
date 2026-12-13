//  🖥️ TUI — A Terminal UI framework for Swift
//  CustomizableToolbarContent.swift
//
//  Toolbar content the person may customize: the protocol, the behaviours and
//  options an item is customized with, and the modifiers that state them.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// MARK: - The Protocol

/// Toolbar content the person can rearrange: items they may add, remove and
/// move about — mirrors SwiftUI's `CustomizableToolbarContent`.
///
/// Write it in a `toolbar(id:content:)`: ``ToolbarItem``s made with an `id:`,
/// ``ToolbarSpacer``s, a ``ToolbarTitleMenu``, composed with `if`,
/// `if`/`else` and `Group`. The person customizes the items with an identifier — puts
/// them in the bar or takes them out, and moves them — from the bar's context
/// menu or the menu bar's View ▸ Customise Toolbar…; see
/// `toolbar(id:content:)`.
@MainActor
@preconcurrency
public protocol CustomizableToolbarContent: ToolbarContent where Body: CustomizableToolbarContent {}

/// `Never` is customizable toolbar content so the framework's own items can
/// declare `Body == Never`, as SwiftUI's do.
extension Never: CustomizableToolbarContent {}

@MainActor extension ToolbarItem: CustomizableToolbarContent where ID == String {}

@MainActor extension ToolbarSpacer: CustomizableToolbarContent {}

@MainActor extension ToolbarTitleMenu: CustomizableToolbarContent {}

extension Optional: CustomizableToolbarContent where Wrapped: CustomizableToolbarContent {}

extension _ConditionalContent: CustomizableToolbarContent
where TrueContent: CustomizableToolbarContent, FalseContent: CustomizableToolbarContent {}

/// A group of customizable toolbar content is customizable: its items are
/// handed over as they are, each with what its own modifiers said.
extension Group: CustomizableToolbarContent where Content: CustomizableToolbarContent {}

@MainActor extension _TupleToolbarContent: CustomizableToolbarContent {}

@MainActor extension _AnyToolbarContent: CustomizableToolbarContent {}

// MARK: - Behaviours and Options

/// How much of a customisable toolbar item the person may change — mirrors
/// SwiftUI's `ToolbarCustomizationBehavior`.
public struct ToolbarCustomizationBehavior: Sendable, Equatable {
    /// What the person may do with the item.
    enum Kind: Sendable, Equatable {
        case `default`, reorderable, disabled
    }

    let kind: Kind

    /// The usual freedom: the person may add the item to the toolbar, take
    /// it out, and move it along the bar.
    public static var `default`: Self { Self(kind: .default) }

    /// The item stays in the toolbar: the person may move it along the bar,
    /// but not take it out.
    public static var reorderable: Self { Self(kind: .reorderable) }

    /// The item is fixed: the person may neither move it nor take it out.
    public static var disabled: Self { Self(kind: .disabled) }
}

/// Extra choices for items with the ``ToolbarCustomizationBehavior/default``
/// behaviour — mirrors SwiftUI's `ToolbarCustomizationOptions`.
public struct ToolbarCustomizationOptions: OptionSet, Sendable {
    /// The options' bits.
    public let rawValue: Int

    /// Makes a set of options from their bits.
    ///
    /// - Parameter rawValue: The bits of the options to include.
    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    /// Keeps the item within the person's reach after they take it out of
    /// the toolbar: it stays in the toolbar's overflow menu, the
    /// `»` at the trailing end of its bar.
    public static let alwaysAvailable = Self(rawValue: 1 << 0)
}

/// What a customizable toolbar's modifiers said of one item.
struct _ToolbarItemCustomization {
    /// What the person may do with it.
    var behavior = ToolbarCustomizationBehavior.default
    /// Whether it starts out of the bar, for the person to add.
    var startsHidden = false
    /// Whether it stays in the overflow menu when the person removes it.
    var isAlwaysAvailable = false
    /// Whether the app hid it: out of the bar, and listed in the panel.
    var isHiddenByApp = false
}

// MARK: - The Modifiers

extension CustomizableToolbarContent {
    /// Sets how much of this content the person may change — mirrors
    /// SwiftUI's `CustomizableToolbarContent.customizationBehavior(_:)`.
    ///
    /// - Parameter behavior: What the person may do with the content.
    /// - Returns: The content, customized as `behavior` says.
    nonisolated public func customizationBehavior(_ behavior: ToolbarCustomizationBehavior) -> some CustomizableToolbarContent {
        _AnnotatedToolbarContent(content: self) { $0.customization.behavior = behavior }
    }

    /// Sets where items with the default behaviour start, and what happens
    /// when the person takes them out — mirrors SwiftUI's
    /// `CustomizableToolbarContent.defaultCustomization(_:options:)`.
    ///
    /// ``Visibility/hidden`` starts the items out of the toolbar, for the
    /// person to add from the customization panel;
    /// ``ToolbarCustomizationOptions/alwaysAvailable`` keeps an item the
    /// person removes in the toolbar's overflow menu.
    ///
    /// - Parameters:
    ///   - defaultVisibility: Whether the items start in the toolbar;
    ///     ``Visibility/hidden`` starts them out of it.
    ///   - options: Extra choices for the items, such as
    ///     ``ToolbarCustomizationOptions/alwaysAvailable``.
    /// - Returns: The content, customized as stated.
    nonisolated public func defaultCustomization(
        _ defaultVisibility: Visibility = .automatic, options: ToolbarCustomizationOptions = []
    ) -> some CustomizableToolbarContent {
        _AnnotatedToolbarContent(content: self) { item in
            if defaultVisibility == .hidden { item.customization.startsHidden = true }
            if options.contains(.alwaysAvailable) { item.customization.isAlwaysAvailable = true }
        }
    }

    /// Hides a toolbar item within its toolbar — mirrors SwiftUI's
    /// `CustomizableToolbarContent.hidden(_:)`.
    ///
    /// A hidden item is out of the bar, whatever the person chose, and is
    /// still listed in the customization panel, where the person can place
    /// it for when the app shows it again.
    ///
    /// - Parameter hidden: Whether the toolbar item is hidden.
    /// - Returns: The content, hidden if `hidden` is `true`.
    nonisolated public func hidden(_ hidden: Bool = true) -> some CustomizableToolbarContent {
        _AnnotatedToolbarContent(content: self) { if hidden { $0.customization.isHiddenByApp = true } }
    }

    /// Controls the visibility of the background items share with the other
    /// items of their group — mirrors SwiftUI's
    /// `CustomizableToolbarContent.sharedBackgroundVisibility(_:)`; see
    /// ``ToolbarContent/sharedBackgroundVisibility(_:)``, which a terminal bar
    /// honours as it stands.
    ///
    /// - Parameter visibility: The visibility of the shared background.
    /// - Returns: The content, unchanged in a terminal bar.
    nonisolated public func sharedBackgroundVisibility(_ visibility: Visibility) -> some CustomizableToolbarContent {
        _AnnotatedToolbarContent(content: self) { _ in }
    }
}

/// Customizable toolbar content whose items a modifier annotates as they are
/// handed over.
nonisolated struct _AnnotatedToolbarContent<Content: CustomizableToolbarContent>: CustomizableToolbarContent,
    _ToolbarContentPrimitive
{
    let content: Content
    let annotate: (inout _ToolbarItemSpec) -> Void

    @MainActor var body: Never { fatalError("_AnnotatedToolbarContent hands its items over itself") }

    @MainActor func appendToolbarItems(to items: inout _ToolbarItemCollector) {
        let start = items.items.count
        TUIChrome.appendToolbarItems(content, to: &items)
        items.annotate(from: start, annotate)
    }
}
