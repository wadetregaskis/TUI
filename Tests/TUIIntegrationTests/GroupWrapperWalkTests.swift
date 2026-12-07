//  🖥️ TUI — A Terminal UI framework for Swift
//  GroupWrapperWalkTests.swift
//
//  Every view a modifier builds round the view it is written on either hands
//  a group's members on — each inside a copy of it, as SwiftUI puts a
//  modifier written on a group round each member (`Tools/SwiftUIProbes/Modified
//  groups (GROUP-WRAPPERS)/`) — or has a decision here saying why it draws the
//  group as one view. Some seventy-five did without one until GROUP-WRAPPERS
//  (2026-12-06); a new modifier's wrapper that does neither fails this walk.
//
//  The walk reads the sources: every type constructed inside an
//  `extension View` with the view itself (`self`) or a `content:` or `base:`
//  among its arguments, and whether it conforms to `ChildViewProvider`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@Suite("Every modifier's wrapper hands a group's members on, or says why not")
struct GroupWrapperWalkTests {
    private static let sources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources")

    /// The wrappers that draw a group whole, each with its reason.
    private static let decisions: [String: String] = [
        // SwiftUI makes the group one view, its members stacked (measured, groups.out).
        "FocusSectionModifier": "SwiftUI: one view (.focusSection())",
        "OnGeometryChangeModifier": "SwiftUI: one view, its action called once with the stack's size",
        "ScrollVisibilityModifier": "SwiftUI: one view (.onScrollVisibilityChange)",
        "SearchableModifier": "SwiftUI: one view (.searchable)",
        "_InspectorModifier": "SwiftUI: one view (.inspector)",
        "ToolbarRemovalView": "SwiftUI: one view (.toolbar(removing:))",
        "OnInteractiveResizeChangeModifier": "TUI's own; a geometry report, as .onGeometryChange: one view",
        // SwiftUI hands the members on and presents ONCE (sheet, alert: measured); here they are drawn whole,
        // which presents once and lays the group out as one view. Handing them on needs the presentation keyed
        // to one place for every copy (OnceAcrossMembers), not yet done.
        "AlertPresentationModifier": "presents once; members not yet handed on (needs OnceAcrossMembers)",
        "ModalPresentationModifier": "presents once; members not yet handed on (needs OnceAcrossMembers)",
        "_AdaptiveModal": "presents once; members not yet handed on (needs OnceAcrossMembers)",
        "NavigationPresentationModifier": "presents once; members not yet handed on (needs OnceAcrossMembers)",
        "FilePanelPresenter": "presents once; members not yet handed on (needs OnceAcrossMembers)",
        "_DismissalConfirmationModifier": "a sheet's dismissal confirmation, presented once",
        "_DismissalConfirmationRegistrar": "registers a sheet's dismissal confirmation once",
        "OnRenderPassModifier": "an effect, once for the group as .onAppear is; not yet OnceAcrossMembers",
        // A copy round each member would duplicate what the app wrote once and the person sees once (SwiftUI
        // does: a popover shows twice, a toolbar item is made twice, groups.out). Deliberate deviation W18,
        // ruling GROUP-PRESENT (a), owner, 2026-12-06: the members are to be handed on and the thing shown or
        // registered once (OnceAcrossMembers); one view until that is built. The presentations above too.
        "_AdaptivePopover": "one popover written once; SwiftUI shows one per member",
        "_ToolbarModifier": "toolbar items written once; SwiftUI makes them once per member",
        "StatusBarItemsModifier": "status bar items written once would be made once per member",
        "StatusBarSystemItemsModifier": "status bar items written once would be made once per member",
        "_TabViewSidebarAccessoryModifier": "one sidebar header, footer or bottom bar per member",
        "_SensoryFeedback": "one feedback (the bell) would ring once per member",
        "_DialogSuppressionModifier": "one suppression toggle would be drawn per member",
        "_SearchScopesModifier": "one scope bar would be registered per member",
        // Not a modifier on a group's members.
        "ModifiedContent": "a custom ViewModifier's body is handed the content whole",
        "EquatableView": "a memo of the whole content",
        "_MemoizedView": "a memo of the whole content",
        "_ListSectionSeparatorView": "a section's own modifier (SectionWrapping)",
        "_AlignmentGuideView": "an alignment guide is evaluated against the view's own dimensions",
        "_MatchedGeometryEffectView": "one geometry source per id; SwiftUI flags several",
        "_MatchedTransitionSourceView": "one transition source per id",
        "_HiddenStateKeeper": "keeps the content's state as one",
        "PlaceholderSource": "a keyframe animator's content, drawn once",
        "_ButtonKeyExtrasModifier": "a button's own key extras, on its label",
        "_ContentToolbarModifier": "a scene-level toolbar the root reads once",
        "_EmojiHidingCore": "the notification host's own",
        "NotificationHostModifier": "the scene root's notification host",
        "_PresentationPersistedSizeView": "a sheet's persisted size, read once by the sheet",
        "_WindowingImplicitColumn": "a lazy container's own column",
        "KeyframeAnimator": "a view of its own, built round its content",
        "PhaseAnimator": "a view of its own, built round its content",
        "ToolbarItemGroup": "toolbar content, not a view",
        "ToolbarTitleMenu": "toolbar content, not a view",
        "_ContentToolbarRows": "toolbar content, not a view",
        "_PressingLongPressGesture": "a gesture, not a view",
    ]

    private static func block(_ text: [Character], from start: Int, open: Character, close: Character) -> Int {
        var depth = 1
        var index = start
        while depth > 0, index < text.count {
            if text[index] == open { depth += 1 } else if text[index] == close { depth -= 1 }
            index += 1
        }
        return index
    }

    /// The types built round the view in every `extension View`, and the types
    /// that hand a group's members on.
    private static func walk() throws -> (built: Set<String>, forwarding: Set<String>) {
        let enumerator = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)
        var built: Set<String> = []
        var forwarding: Set<String> = []
        let conformance = /extension\s+(\w+)\s*:[^{]*\bChildViewProvider\b/
        let viewExtension = /(?m)^(?:@\w+\s+)*(?:public |package )?extension View\b[^{]*\{/
        let construction = /\b([A-Z_][A-Za-z0-9_]*)(?:<[^>()]*>)?\(/
        let wrapsView = /(?:^|,)\s*(?:(?:\w+:\s*)?self\s*(?:,|$)|(?:content|base):)/
        while let url = enumerator?.nextObject() as? URL {
            guard url.pathExtension == "swift" else { continue }
            let text = try String(contentsOf: url, encoding: .utf8)
            for match in text.matches(of: conformance) { forwarding.insert(String(match.output.1)) }
            let characters = Array(text)
            for match in text.matches(of: viewExtension) {
                let start = text.distance(from: text.startIndex, to: match.range.upperBound)
                let end = block(characters, from: start, open: "{", close: "}")
                let body = String(characters[start..<end])
                let bodyCharacters = Array(body)
                for call in body.matches(of: construction) {
                    let argumentsStart = body.distance(from: body.startIndex, to: call.range.upperBound)
                    let argumentsEnd = block(bodyCharacters, from: argumentsStart, open: "(", close: ")")
                    let arguments = String(bodyCharacters[argumentsStart..<max(argumentsStart, argumentsEnd - 1)])
                    if arguments.contains(wrapsView) { built.insert(String(call.output.1)) }
                }
            }
        }
        return (built, forwarding)
    }

    @Test("Every modifier's wrapper hands a group's members on, or has a decision here")
    func everyWrapperDecided() throws {
        let (built, forwarding) = try Self.walk()
        #expect(built.count > 100, "the walk finds the modifiers' wrappers: \(built.count)")
        #expect(forwarding.contains("OverlayModifier") && forwarding.contains("TintModifier"))
        let undecided = built.subtracting(forwarding).subtracting(Self.decisions.keys).sorted()
        #expect(
            undecided.isEmpty,
            "these draw a group as one view, where SwiftUI puts the modifier round each member: \(undecided)")
        let stale = Set(Self.decisions.keys).subtracting(built.subtracting(forwarding)).sorted()
        #expect(stale.isEmpty, "decisions for wrappers that now hand members on, or are gone: \(stale)")
    }
}
