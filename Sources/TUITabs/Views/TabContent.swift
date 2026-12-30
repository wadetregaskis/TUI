//  🖥️ TUI — A Terminal UI framework for Swift
//  TabContent.swift
//
//  The protocol a tab view's tabs are written in, the walk that flattens them
//  for the tab view, and the content types that compose tabs: optionals,
//  groups, conditionals, loops and the type-erased tab.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

// MARK: - TabContent

/// What a ``TabView`` is built from: one tab or several, each selected by a
/// value or by its place.
///
/// A type conforming to this protocol inherits `@MainActor` isolation from the
/// protocol, as a view does. The simplest tab is a ``Tab``; ``TabSection``
/// groups tabs, ``ForEach`` builds them from a collection, and
/// ``TabContentBuilder`` composes several, with an `if` and a `Group` among
/// them:
///
/// ```swift
/// TabView(selection: $selection) {
///     Tab("Received", systemImage: "tray", value: 0) { ReceivedView() }
///     TabSection("Folders") {
///         ForEach(folders) { folder in
///             Tab(folder.name, systemImage: "folder", value: folder.id) { FolderView(folder) }
///         }
///     }
/// }
/// ```
///
/// Tab content factored into a type of its own is written as SwiftUI's is:
///
/// ```swift
/// struct MailTabs: TabContent {
///     var body: some TabContent<Int> {
///         Tab("Received", systemImage: "tray", value: 0) { ReceivedView() }
///         Tab("Sent", systemImage: "paperplane", value: 1) { SentView() }
///     }
/// }
/// ```
@preconcurrency @MainActor
public protocol TabContent<TabValue> {
    /// The type of the value that selects one of these tabs in their tab view.
    associatedtype TabValue: Hashable

    /// The type of the tab content this content is made of.
    associatedtype Body: TabContent where Body.TabValue == TabValue

    /// The content and behaviour of this tab.
    @TabContentBuilder<TabValue> var body: Body { get }
}

// MARK: - Flattening

/// A tab recovered from a tab view's content: everything the tab view draws
/// and selects it by.
struct _RawTab {
    /// The tab's selection value, erased — or, for a tab declared without one,
    /// its place among the tab view's tabs, which is what the strip knows it
    /// by in a tab view built without a selection (where no tab has a value).
    var value: AnyHashable

    /// The tab's title, as the strip draws it, for a label that is text: a
    /// title, with its SF Symbol's glyph before it once the tab view has drawn
    /// it in (``drawingSymbol(_:)``), or nothing for a tab with no label.
    var title: String

    /// Where ``title`` came from when read from a key, or from a role's own
    /// title, so a subtree's `\.locale` can read it again.
    var titleSource: LocalizedTextSource?

    /// The glyph of the tab's SF Symbol, where it has one the name table knows
    /// (``DefaultTabLabel/symbolGlyph``): not yet in ``title``, because a tab
    /// is declared before any environment says whether symbols are drawn.
    var symbolGlyph: String?

    /// A label of the app's own (`Tab(content:label:)`), which the strip draws
    /// inside the tab's chip once the tab view has a context — `nil` for the
    /// default label, whose text is ``title``.
    var customLabel: AnyView?

    /// ``customLabel``'s size in cells, measured once the tab view has a
    /// context (`_TabViewCore.measuringCustomLabels(_:)`) — `nil` for a text
    /// label, and before then. A row of chips is as tall as its tallest label.
    var labelCells: CellSize?

    /// The picture an `image:` initialiser named, which a sidebar's row draws
    /// before the title; a strip's chip draws the title alone.
    var icon: Image?

    /// The tab's content, type-erased. `AnyView` is `Layoutable` and forwards
    /// `sizeThatFits` to the wrapped view, so measuring `content` (see the call
    /// sites in `_TabViewCore`) sizes a `Layoutable` child — e.g. a `ScrollView`
    /// — via its own `sizeThatFits` (its content's size), not a render-to-measure
    /// pass that would let a flexible child fill the viewport and defeat
    /// size-to-content.
    var content: AnyView

    /// The tab's badge, drawn after its title in the strip, or `nil`.
    var badge: BadgeValue?

    /// The tab's role.
    var role: TabRole?

    /// Whether the tab is hidden: left out of the strip and of selection.
    var isHidden = false

    /// Whether the tab is disabled: drawn faint, and never selected.
    var isDisabled = false

    /// Where the tab may appear.
    var placement = TabPlacement.automatic

    /// The tab's own spring loading behaviour, or `nil` to follow the tab
    /// view's environment (see ``springLoads(inheriting:)``).
    var springLoading: SpringLoadingBehavior?

    /// The strip's text for the badge — a space, then the badge — or `""` for
    /// a tab with none to show.
    var badgeSuffix: String {
        guard let badge, !badge.isHidden else { return "" }
        return " " + badge.displayText
    }

    /// The section the tab is declared in, or `nil` for a tab outside any.
    var section: _RawTabSection?

    /// The identifier a ``TabViewCustomization`` knows the tab by, or `nil`.
    var customizationID: String?

    /// What the tab does besides being selected: its context menu, popovers,
    /// drag and drops (`TabContentInteractions.swift`).
    var interactions = _TabInteractionTraits()

    /// The swipe actions the tab's sidebar row reveals
    /// (`TabContentSwipeActions.swift`).
    var swipeActions = _TabSwipeActions()

    /// Whether a drag paused over the tab selects it: the tab's own behaviour
    /// if it has one, else `inherited`, the tab view's environment's — a tab
    /// spring-loads by default, as SwiftUI's tab views do — and never a
    /// disabled tab, which a click does not select either.
    func springLoads(inheriting inherited: SpringLoadingBehavior) -> Bool {
        !isDisabled && (springLoading ?? inherited).allows(byDefault: true)
    }

    /// This tab with ``title`` read again in `language` and `locale` when it
    /// came from a key or a role, and unchanged otherwise.
    @MainActor func relocalized(language: String?, locale: Locale?) -> Self {
        guard let words = titleSource?.relocalizedWords(language: language, locale: locale) else { return self }
        var tab = self
        tab.title = words
        return tab
    }

    /// This tab with its symbol's glyph and a space before its title where
    /// `draws` — the tab view's ``EnvironmentValues/drawsSFSymbols`` — and
    /// unchanged otherwise. The glyph is then the title's, so every reader of
    /// the title (the strip, a sidebar's row, a settings panel's tab) draws it
    /// and measures it alike.
    func drawingSymbol(_ draws: Bool) -> Self {
        guard draws, let symbolGlyph else { return self }
        var tab = self
        tab.title = title.isEmpty ? symbolGlyph : symbolGlyph + " " + title
        tab.symbolGlyph = nil
        return tab
    }

    /// Where a tab declared without a value is written in its tab view's
    /// content, or `nil` for a tab with a value (``_TabList/structuralKey()``).
    ///
    /// What such a tab is told apart by, where ``value`` is only its place:
    /// the place is the next tab's as soon as a tab before it goes.
    var structuralKey: String?

    /// The key the tab's identity is made from: its content's branch, its
    /// label's, its interactions' host. `identityKey(_:)`, as `ForEach` keys a
    /// row, and NOT the value's description: two values that print alike (a
    /// `Hashable` class with no description, two `Date`s in one second, an enum
    /// wrapping either) would share one `@State`, focus and retained subtree.
    /// A `String`, `Int` or `UUID` value keys as its description did.
    ///
    /// A tab declared without a value is keyed by where it is written
    /// (``structuralKey``), not by its place among the tabs. Keyed by its
    /// place, closing the first of three documents' tabs gave the third tab
    /// the second's `@State`, focus and scroll position, and the second the
    /// first's.
    @MainActor var identityKey: String { structuralKey ?? TUICore.identityKey(value) }

    /// What the tab view files what it remembers of the tab under, its
    /// measured size above all: the tab's value, or for a tab declared
    /// without one where it is written, so a size is never read for the tab
    /// that took another's place.
    var memoKey: AnyHashable { structuralKey.map { AnyHashable($0) } ?? value }
}

/// The ``TabSection`` a tab was declared in.
struct _RawTabSection {
    /// Which section this is among the tab view's sections, in declaration
    /// order — what tells two sections with the same header apart.
    let ordinal: Int
    /// The section's header.
    let header: AnyView
    /// What the header draws, compared, or `nil` where that cannot be told
    /// from its value (``TabSection/headerLook``): what the sidebar's list
    /// keeps its widest row against (``_SidebarSection/headerLook``).
    let headerLook: AnyEquatableBox?
    /// The actions `.sectionActions(content:)` gave the section, or `nil`.
    var actions: AnyView?
    /// The identifier a ``TabViewCustomization`` knows the section by, or
    /// `nil`.
    var customizationID: String?
}

/// The tabs a tab view's content declares, in order, for the tab view.
struct _TabList {
    /// The tabs, in order.
    private(set) var tabs: [_RawTab] = []

    /// How many sections have been declared so far.
    private(set) var sectionCount = 0

    /// Appends a tab.
    mutating func append(_ tab: _RawTab) {
        tabs.append(tab)
    }

    /// The value a tab declared without one is selected by: its place among
    /// all the tab view's tabs.
    var nextPosition: AnyHashable { AnyHashable(tabs.count) }

    /// Whether the tabs are told apart by where they are written: the tabs of
    /// a tab view built without a selection, none of which has a value. A tab
    /// view's with values pays nothing for the walk's steps.
    let keysByStructure: Bool

    /// The steps from the tab view's content down to what is being walked:
    /// one for each builder block's member, `if`/`else` branch and loop
    /// element on the way.
    private var steps: [String] = []

    /// How many tabs have taken each structural key so far, so that two tabs
    /// at one place (a loop's elements sharing an id) are still two.
    private var keysTaken: [String: Int] = [:]

    /// A list for tabs told apart by their values, or by where they are
    /// written (``keysByStructure``).
    init(keysByStructure: Bool = false) {
        self.keysByStructure = keysByStructure
    }

    /// Walks `build`'s content as member `index` of a builder block.
    ///
    /// An `if` with no `else` is a member whether or not it holds a tab, so
    /// the tabs after it are where they were when it comes or goes.
    mutating func member(_ index: Int, _ build: (inout Self) -> Void) {
        guard keysByStructure else {
            build(&self)
            return
        }
        step("#\(index)", build)
    }

    /// Walks `build`'s content as one branch of an `if`/`else`.
    mutating func branch(_ isFirst: Bool, _ build: (inout Self) -> Void) {
        guard keysByStructure else {
            build(&self)
            return
        }
        step(isFirst ? "?t" : "?f", build)
    }

    /// Walks `build`'s content as the loop element whose id is keyed `key`
    /// (`identityKey(_:)`).
    ///
    /// The key's length goes before it, so no id can spell another place:
    /// `"a/#1"` is one element, never the second member under element `"a"`.
    mutating func element(_ key: String, _ build: (inout Self) -> Void) {
        guard keysByStructure else {
            build(&self)
            return
        }
        step("e\(key.utf8.count):\(key)", build)
    }

    /// Walks `build`'s content one step further down.
    private mutating func step(_ name: String, _ build: (inout Self) -> Void) {
        steps.append(name)
        build(&self)
        steps.removeLast()
    }

    /// The key of the tab being declared, from where it is written: the steps
    /// down to it, or `"-"` for a tab that is the whole of the content. `nil`
    /// in a list whose tabs have values.
    ///
    /// The same content gives the same keys on every walk, so a tab view whose
    /// tabs do not change keeps each tab's state from frame to frame. A second
    /// tab at a place another has taken is numbered after it.
    mutating func structuralKey() -> String? {
        guard keysByStructure else { return nil }
        let key = steps.isEmpty ? "-" : steps.joined(separator: "/")
        let earlier = keysTaken[key, default: 0]
        keysTaken[key] = earlier + 1
        return earlier == 0 ? key : "\(key)~\(earlier)"
    }

    /// Appends `build`'s tabs as one section with `header`. Into this list, so
    /// a tab's place counts every tab before it, in any section.
    mutating func appendSection(header: AnyView, headerLook: AnyEquatableBox?, _ build: (inout Self) -> Void) {
        let section = _RawTabSection(ordinal: sectionCount, header: header, headerLook: headerLook)
        sectionCount += 1
        let start = tabs.count
        build(&self)
        for index in start..<tabs.count where tabs[index].section == nil {
            tabs[index].section = section
        }
    }

    /// Gives `build`'s content the customisation identifier `id`: the section
    /// it declares, when it declares one — whose tabs carry it by now, an
    /// enclosing section being written onto its tabs only after its content is
    /// built — else each of its tabs. An inner identifier keeps its own.
    mutating func identifying(_ id: String, _ build: (inout Self) -> Void) {
        let start = tabs.count
        let firstSection = sectionCount
        build(&self)
        for index in start..<tabs.count {
            if let section = tabs[index].section, section.ordinal >= firstSection {
                if section.customizationID == nil { tabs[index].section?.customizationID = id }
            } else if tabs[index].customizationID == nil {
                tabs[index].customizationID = id
            }
        }
    }

    /// Applies a tab modifier to the tabs `build` appends.
    mutating func modifying(_ apply: (inout _RawTab) -> Void, _ build: (inout Self) -> Void) {
        let start = tabs.count
        build(&self)
        for index in start..<tabs.count { apply(&tabs[index]) }
    }
}

/// Tab content that hands the tab view its tabs itself, rather than through
/// ``TabContent/body``. Every tab type this framework defines is one; tab
/// content an app writes is not, and is walked through its body. A cast to it
/// is a plain conformance check: nothing parameterizes it. The table's row and
/// column content, whose casts named the row type, have hidden requirements
/// instead (``TableRowContent/_appendRows(_:to:)``).
@MainActor
protocol _TabContentPrimitive {
    /// Appends this content's tabs, in order.
    func appendTabs(to tabs: inout _TabList)
}

@MainActor
extension _TabList {
    /// The tabs `content` declares, in order.
    init<Content: TabContent>(of content: Content) {
        // No tab has a value where the content's selection type is `Never`: the
        // tabs of a tab view built without a selection.
        self.init(keysByStructure: Content.TabValue.self == Never.self)
        append(content)
    }

    /// Appends `content`'s tabs: a primitive's own, anything else's through its
    /// body.
    mutating func append<Content: TabContent>(_ content: Content) {
        if let primitive = content as? any _TabContentPrimitive {
            primitive.appendTabs(to: &self)
            return
        }
        append(content.body)
    }

    /// Appends `content`'s tabs as member `index` of a builder block, so a tab
    /// declared without a value is told apart by which member it is written in
    /// (``member(_:_:)``).
    mutating func append<Content: TabContent>(_ content: Content, member index: Int) {
        member(index) { $0.append(content) }
    }
}

// MARK: - Optional

extension Optional: TabContent where Wrapped: TabContent {
    /// The wrapped content's selection type.
    public typealias TabValue = Wrapped.TabValue

    /// An optional is primitive tab content: it hands its tabs over itself.
    public var body: Wrapped? {
        // `return`, so the builder the requirement names does not apply.
        return self  // swiftlint:disable:this implicit_return
    }
}

extension Optional: _TabContentPrimitive where Wrapped: TabContent {
    func appendTabs(to tabs: inout _TabList) {
        guard let self else { return }
        tabs.append(self)
    }
}

// MARK: - Group

extension Group: TabContent where Content: TabContent {
    /// The grouped content's selection type.
    public typealias TabValue = Content.TabValue

    /// A group is primitive tab content: it hands its tabs over itself.
    public var body: Group<Content> {
        return self  // swiftlint:disable:this implicit_return
    }

    /// Creates a group of tabs.
    ///
    /// - Parameter content: The tabs to group.
    public init<V>(@TabContentBuilder<V> content: () -> Content) where V == Content.TabValue {
        self = .grouping(content())
    }
}

extension Group: _TabContentPrimitive where Content: TabContent {
    func appendTabs(to tabs: inout _TabList) {
        tabs.append(content)
    }
}

// MARK: - Conditional

extension _ConditionalContent: TabContent
where TrueContent: TabContent, FalseContent: TabContent, TrueContent.TabValue == FalseContent.TabValue {
    /// The selection type both branches share.
    public typealias TabValue = TrueContent.TabValue

    /// A branch is primitive tab content: it hands its tabs over itself.
    public var body: _ConditionalContent<TrueContent, FalseContent> {
        return self  // swiftlint:disable:this implicit_return
    }
}

extension _ConditionalContent: _TabContentPrimitive
where TrueContent: TabContent, FalseContent: TabContent, TrueContent.TabValue == FalseContent.TabValue {
    func appendTabs(to tabs: inout _TabList) {
        // Each branch is a place of its own: the tab an `else` declares does
        // not take the state of the one the `if` declared.
        switch self {
        case .trueContent(let content): tabs.branch(true) { $0.append(content) }
        case .falseContent(let content): tabs.branch(false) { $0.append(content) }
        }
    }
}

// MARK: - ForEach

@MainActor extension ForEach: TabContent where Content: TabContent {
    /// The selection type of the tabs each element makes.
    public typealias TabValue = Content.TabValue

    /// A loop is primitive tab content: it hands its tabs over itself.
    public var body: ForEach<Data, ID, Content> {
        return self  // swiftlint:disable:this implicit_return
    }

    /// Makes tabs for each element of a collection, telling the elements
    /// apart by their `id`s.
    ///
    /// - Parameters:
    ///   - data: The elements to make tabs for.
    ///   - content: Makes the tabs for one element.
    public init<V>(
        _ data: Data, @TabContentBuilder<V> content: @escaping (Data.Element) -> Content
    ) where ID == Data.Element.ID, V == Content.TabValue, Data.Element: Identifiable {
        self.init(storing: data, directID: { $0.id }, content: content)
    }

    /// Makes tabs for each element of a collection, telling the elements
    /// apart by the property `id` names.
    ///
    /// - Parameters:
    ///   - data: The elements to make tabs for.
    ///   - id: Where each element keeps the value that identifies it.
    ///   - content: Makes the tabs for one element.
    public init<V>(
        _ data: Data, id: KeyPath<Data.Element, ID>,
        @TabContentBuilder<V> content: @escaping (Data.Element) -> Content
    ) where V == Content.TabValue {
        self.init(storing: data, id: id, content: content)
    }

    /// Makes tabs for each number in a range that never changes.
    ///
    /// - Parameters:
    ///   - data: The range, the same on every update.
    ///   - content: Makes the tabs for one number.
    public init<V>(
        _ data: Range<Int>, @TabContentBuilder<V> content: @escaping (Int) -> Content
    ) where Data == Range<Int>, ID == Int, V == Content.TabValue {
        self.init(storing: data, directID: { $0 }, content: content)
    }
}

@MainActor extension ForEach: _TabContentPrimitive where Content: TabContent {
    func appendTabs(to tabs: inout _TabList) {
        guard tabs.keysByStructure else {
            for element in data {
                tabs.append(content(element))
            }
            return
        }
        // Tabs without values are told apart by their elements' ids, as a
        // loop's rows are: an element that goes takes its tab's state with it
        // and leaves the others theirs.
        for element in data {
            tabs.element(TUICore.identityKey(elementID(of: element))) {
                $0.append(content(element))
            }
        }
    }
}

// MARK: - AnyTabContent

/// Type-erased tab content.
///
/// ```swift
/// var tabs: AnyTabContent<Int> {
///     isCompact ? AnyTabContent(compactTabs) : AnyTabContent(regularTabs)
/// }
/// ```
public struct AnyTabContent<SelectionValue: Hashable>: TabContent {
    /// The selection type of the wrapped tabs.
    public typealias TabValue = SelectionValue

    /// Appends the erased content's tabs, captured where its type was known.
    private let appendErased: @MainActor (inout _TabList) -> Void

    /// Wraps `tabContent`, hiding its concrete type.
    ///
    /// - Parameter tabContent: The tabs to wrap.
    public init<T: TabContent>(_ tabContent: T) where SelectionValue == T.TabValue {
        appendErased = { $0.append(tabContent) }
    }

    /// Erased content is primitive: it hands its tabs over itself.
    public var body: AnyTabContent<SelectionValue> {
        return self  // swiftlint:disable:this implicit_return
    }
}

extension AnyTabContent: _TabContentPrimitive {
    func appendTabs(to tabs: inout _TabList) {
        appendErased(&tabs)
    }
}
