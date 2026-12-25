//  🖥️ TUI — A Terminal UI framework for Swift
//  EnvironmentClassAuditTests.swift
//
//  Every class a framework environment key holds, with why comparing it by
//  identity cannot serve a row stale (Option C, C2b's audit). An environment
//  stamp compares a class by identity; a class whose drawn state changed in
//  place, with nothing written, would leave a row re-checked as unchanged.
//  A key whose value is a class and is not here fails, so a new one gets a
//  decision before Option C can serve under it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@MainActor
@Suite("Every class in the framework's environment has a decision")
struct EnvironmentClassAuditTests {

    /// The decision for each class, and its reason.
    private static let decisions: [String: String] = [
        // A new object every render of its provider: a stamp holding it never
        // equals the next render's, so nothing below it is ever re-checked as
        // unchanged. Safe; it loses the saving where it is set.
        "AssignedFocusID": "new each render (an offer the first focusable claims)",
        "FocusHandoffOffer": "new each render (an offer the first focusable claims)",
        "PreferredFocusOffer": "new each render (an offer the first focusable claims)",
        "KeyboardShortcutAssignment": "new each render of the shortcut modifier",
        "MenuSubmenu": "new each render of a submenu row",
        "GlassEffectGathering":
            "new each render of the glass container; compared by its projection (spacing, pieces, markers), which is all a render below reads of it",
        "ScrollPositionBinding": "new each render of the provider",
        "SearchFocusOffer":
            "new each body of .searchFocused; Equatable by its focus store's id and bound value, all the field reads of it",
        // Services and mailboxes: kept by the app, posted into or called at
        // event time; a row draws nothing from their state.
        "DepartedUndoSteps": "service: handed to a text field's handler for event time",
        "UndoManager": "service: handed to a text field's handler for event time",
        "TerminalBell": "service: rung at event time",
        "TerminalHandOff": "service: called at event time to hand the terminal to another program",
        "TypedClipboard": "service: read at event time",
        "KeysAfterFrame": "service: keys queued for after the frame",
        "ButtonKeyExtras": "provider-kept (@State); its key closures are used at event time, nothing is drawn from it",
        "UndoStepOwner":
            "provider-kept (@State); the target the steps a person's edits make are filed under, at event time, and nothing is drawn from it",
        "MenuOpenAction": "provider-kept (@State); called at event time to open a menu",
        "DismissalGate": "provider-kept (state storage); asked at event time whether a dismissal may proceed",
        "FocusStopHelp": "mailbox: helps drawn inside a focused .focusable() post into it, declaring a render side effect; nothing draws from it",
        "FocusStopPictures":
            "mailbox: pictures drawn inside a focused .focusable() post their menus' openers into it, declaring a render side effect; nothing draws from it",
        // A sheet's write into it as it draws presented can never be skipped by
        // a serve: the presented sheet is an overlay in its presenter's buffer,
        // which `RenderCache.isStorable` refuses, and it declares unreplayable
        // side effects every frame (`takeKeyboard`, `joinThePage`, its Resize
        // and Move stops). AlertWaitsForSheetTests.heldThroughServedFrames,
        // plant-checked by lifting both.
        "AlertHold":
            "mailbox kept by an alert: a sheet in its content writes it as it draws presented, an overlay no memo stores",
        "MenuRowSink": "mailbox kept by the menu's controller: rows publish into it",
        "ContainerReadNote": "mailbox kept by a scroll view: a containerRelativeFrame notes its read into it; the scroll view reads it, no row draws from it",
        "_TabMenuOpeners": "mailbox: each tab files its menu's opener into it every frame",
        "TabBarVisibilityStatements":
            "mailbox kept by a tab view (state storage): its tab's content states the strip's visibility into it as it draws, "
                + "declaring a render side effect; only the tab view reads it, into a slot of its own",
        "SearchSelectionBox": "provider-kept box, its binding refreshed every render; the field reads it where it draws",
        "ModifierKeyMonitor": "service: its state is read through the monitor's own invalidation",
        "ScrollToRegistry": "mailbox: scroll targets are registered into it",
        "ScrollKeyLocate": "set only in a scrollTo search's own context, which has no render cache: nothing is cached under it",
        "TerminalImageStore": "mailbox: pictures are registered into it for the writer",
        "AppScopedObjects": "service: per-app objects an optional module keeps, made once and kept",
        "LocalizationService":
            "service: the process's one (.shared), read for a string as a view draws; a language change moves \\.locale, which stamps compare",
        "SearchDismissal":
            "provider-kept (@State), refreshed each body; called at event time (dismissSearch), and the field files where it drew into it",
        "URLImageCache": "service: a load reads and fills it off the main actor; what is drawn comes from @State",
        "PresentedWindowSlot": "app level: read by the presented window's root, not by rows",
        "SceneOverlayList": "app level: read by the scene's root, not by rows",
        "ScreenSelection": "chrome level: read by the window's chrome host, not by rows",
        "NotificationService": "app level: the app's one queue, posted into; drawn by the chrome's notification host, not by rows",
        "WeakScenePresenter": "app level: one per presenter, the same every frame; read by the menu bar's Window menu, not by rows",
        // Kept by their provider across frames, and drawn from by views below:
        // every in-place change of what they draw is invalidated explicitly.
        "DragAndDropSession": "provider-kept; lifting and landing invalidate the view (Render cycle.md, cache invalidation)",
        "TooltipState": "provider-kept; the hover that makes a view the candidate invalidates it",
        "ThemeManager": "provider-kept; a theme change clears the whole cache",
        "ViewPreferenceOverrides":
            "provider-kept (the render loop); the View menu writes it at event time; views read the values it writes at the root",
        "NavigationBarItems": "provider-kept; its items are drawn by the stack's bar, not by the rows below",
        "WindowChromeState": "provider-kept; its bars are drawn by the chrome host, not by the rows below",
        "PresentationToolbarItems":
            "provider-kept (the presentation's state); toolbars below declare into it, and its rows are drawn round the content, not by the rows below",
        "NavigationCoordinator":
            "provider-kept (the stack's @State); links and destinations register into it as they render, and push through it at event time",
        // Kept by their modifier (@State) and refreshed in place each time its
        // body runs, then read where the reader draws: the dialog's toggle, the
        // search field's scope picker. Whether a memo between the two can skip
        // a reader whose box changed is not established (hunt FENV-11, 2026-11-28).
        "DialogSuppression": "provider-kept (@State), its label and binding refreshed each body; read by a dialog as it draws",
        "FileDialogCustomizationSink":
            "provider-kept (DocumentWindow); fileDialog* modifiers on the document content write into it as they render, read when opening panels",
        "FocusableStopCapture":
            "per-render box created by ContextMenuModifier so an inner .focusable() shares its Tab stop; read during child render, not retained by memos",
        "SearchScopeBar": "provider-kept (@State), its picker refreshed each body; read by the searchable's field as it draws",
        // Declared neutral at the key (EnvironmentStampTests lists them).
        "AnimationScheduler": "neutral key", "CursorTimer": "neutral key", "FocusManager": "neutral key",
        "_FormSectionLoopReading": "neutral key",
        "KeyEventDispatcher": "neutral key", "KeyboardShortcutRegistry": "neutral key", "LifecycleManager": "neutral key",
        "MouseEventDispatcher": "neutral key", "PreferenceStorage": "neutral key", "RenderCache": "neutral key",
        "RowEditRestrictions": "neutral key", "StateStorage": "neutral key", "StatusBarState": "neutral key",
        "VolatileReadTracker": "neutral key",
    ]

    /// The classes a framework environment key holds, found in `sources`, the
    /// text of every framework source file, three ways:
    ///
    /// - a key whose default writes its type out, `defaultValue: FocusManager?`;
    /// - a key whose default's type is inferred, `defaultValue =
    ///   LocalizationService.shared` or `= ThemeManager()`;
    /// - a feature object slot, typed `AnyObject?` in the substrate, which only
    ///   its typed accessor names: `self[featureObject: .navigationCoordinator]
    ///   as? NavigationCoordinator`.
    ///
    /// Until 2026-11-28 only the first was read, and the second and third held
    /// nine classes no decision covered (hunt FENV-11).
    static func heldClasses(in sources: String) -> Set<String> {
        var classes: Set<String> = []
        for match in sources.matches(of: /(?:final )?class (\w+)\b/) { classes.insert(String(match.1)) }
        var held: Set<String> = []
        for match in sources.matches(of: /struct \w+: EnvironmentKey[^{]*\{[^}]*?defaultValue: (\w+)/) {
            held.insert(String(match.1))
        }
        for match in sources.matches(of: /struct \w+: EnvironmentKey[^{]*\{[^}]*?defaultValue = (\w+)(?:\.shared|\()/) {
            held.insert(String(match.1))
        }
        for match in sources.matches(of: /self\[featureObject: \.\w+\] as\? (\w+)/) { held.insert(String(match.1)) }
        return held.intersection(classes)
    }

    @Test("Each class a framework environment key holds is in the table, and the table names no other")
    func everyClassDecided() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources")
        var texts: [String] = []
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        for case let file as URL in files where file.pathExtension == "swift" && file.path.contains("/TUI") {
            texts.append(try String(contentsOf: file, encoding: .utf8))
        }
        let held = Self.heldClasses(in: texts.joined(separator: "\n"))
        let undecided = held.subtracting(Self.decisions.keys)
        #expect(undecided.isEmpty, "classes in the environment with no decision: \(undecided.sorted())")
        // The reverse: a decision for a class that is gone, or that no key holds
        // any longer, is a stale row of the table.
        let stale = Set(Self.decisions.keys).subtracting(held)
        #expect(stale.isEmpty, "decisions for classes no environment key holds: \(stale.sorted())")
    }

    @Test("The search finds a class held in each way a key holds one, and nothing else")
    func searchFindsEachShape() {
        let sources = """
            final class Written {}
            class Inferred {}
            final class Made {}
            final class Slotted {}
            struct Plain {}
            private struct WrittenKey: EnvironmentKey { static var defaultValue: Written? { nil } }
            private struct InferredKey: EnvironmentKey {
                static let defaultValue = Inferred.shared
            }
            private struct MadeKey: EnvironmentKey { static let defaultValue = Made() }
            private struct PlainKey: EnvironmentKey { static let defaultValue = Plain() }
            extension EnvironmentValues {
                var slotted: Slotted? { self[featureObject: .slotted] as? Slotted }
                var searching: (any Searching)? { self[featureObject: .searching] as? any Searching }
            }
            """
        #expect(Self.heldClasses(in: sources) == ["Written", "Inferred", "Made", "Slotted"])
        #expect(Self.heldClasses(in: sources.replacingOccurrences(of: "final class Slotted {}", with: ""))
            == ["Written", "Inferred", "Made"])
    }
}
