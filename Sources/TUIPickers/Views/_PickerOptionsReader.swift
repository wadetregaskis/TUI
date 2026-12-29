//  🖥️ TUI — A Terminal UI framework for Swift
//  _PickerOptionsReader.swift
//
//  A picker's options, found where SwiftUI finds them: read from its content's
//  members in the context it is drawn in, not from the content's type.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// Deviation V7, fixed by the owner's ruling of 2026-10-13: options found only
// in seven of TUI's own view types.
/// Resolves a picker's options from its content in the context it is drawn in,
/// and measures and draws what `build` makes of them.
///
/// The options are the content's members, as ``Group/init(subviews:transform:)``
/// resolves them (`SubviewGroup.groups(of:in:)`): so an option is found inside a
/// view of the app's own, a `Group`, an `AnyView` or an `if`, and its tag
/// behind any modifier written after `.tag(_:)` — the reading SwiftUI's
/// pickers have, where TUI's used to ask the content's type and found
/// options only in seven of its own. A `ForEach` row with no tag of its own is tagged with its
/// element's `id`, as SwiftUI's is. Each top-level `Section` is a group of
/// options, set apart from the rest by a rule, and a `Divider` among the
/// options is one.
///
/// Two scopes, one per side, as `Group(subviews:)` keeps them: the options
/// resolve one identity step in (`Content`, 0) and are pinned there, and what
/// `build` makes of them draws under (`Built`, 1), so an option's label and
/// the control's own views never share an identity or a `@State` box.
///
/// `build` is told, beside the options, whether the picker is drawn in a
/// pop-up menu's column (``EnvironmentValues/isInPopUpMenu``), where it is a
/// submenu or its options inline rather than a control: a body cannot see
/// that, the context can.
struct _PickerOptionsReader<SelectionValue: Hashable, Content: View, Built: View>: View, Renderable, Layoutable {
    let content: Content
    let build: (_ entries: [_PickerEntry<SelectionValue>], _ inPopUpMenu: Bool) -> Built

    var body: Never { fatalError("_PickerOptionsReader renders via Renderable") }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        if context.environment.rendersForRegistrationsOnly { return .fixed(0, 0) }
        return measureChild(
            build(resolvedEntries(in: context), context.environment.isInPopUpMenu), proposal: proposal,
            context: builtScope(context))
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // In a render for the keyboard shortcuts it registers alone — a menu
        // bar's closed menu, every walk, or a closed submenu's items — skip
        // resolving options when `Content`'s type cannot carry a keyboard
        // shortcut (e.g. display-commands pickers over plain Text tags, which
        // were 13% of a frame of an app with a menu bar). When `Content` may
        // carry shortcuts on its options, resolve and render the menu rows so
        // their Buttons register their shortcuts and F1 hints.
        if context.environment.rendersForRegistrationsOnly {
            guard Self.mayCarryKeyboardShortcut(Content.self) else { return FrameBuffer() }
            let resolved = resolvedEntries(in: context)
            guard resolved.contains(where: {
                if case .option(_, _, _, let shortcut) = $0 { return shortcut != nil }
                return false
            }) else { return FrameBuffer() }
            return TUIView.renderToBuffer(build(resolved, true), context: builtScope(context))
        }
        return TUIView.renderToBuffer(
            build(resolvedEntries(in: context), context.environment.isInPopUpMenu), context: builtScope(context))
    }

    // H-92, CTRLS-2: every measure resolved the options again.
    /// The options, resolved once a pass at this place and width and handed to
    /// every measure and the draw after it (`composedOncePerPass`), as a
    /// `Form` reads its rows: each of them asks, and each resolved them again.
    /// Keyed by the content, not by this reader: the reader
    /// holds `build`, a closure the picker's body makes anew for the draw,
    /// while the content is the app's and the same value from one ask to the
    /// next. The same entries also let what `build` makes of them hash alike
    /// from one ask to the next, so the menu core's own per-pass labels are
    /// shared too.
    private func resolvedEntries(in context: RenderContext) -> [_PickerEntry<SelectionValue>] {
        let resolve = { _PickerResolvedEntries(entries(in: context)) }
        return (context.renderCache?.composedOncePerPass(for: content, context: context, resolve) ?? resolve()).entries
    }

    private func builtScope(_ context: RenderContext) -> RenderContext {
        context.withChildIdentity(type: Built.self, index: 1).settingNotedEnvironment(\.isPickerOption, to: true)
    }

    // Measured: `Tools/SwiftUIProbes/Picker sections/pickersection.out`, `emptied`.
    /// The options of `content`, each whose tag answers for `SelectionValue`,
    /// with a rule between groups and a section's header as the title of its
    /// group, under the rule; edge and doubled rules collapsed, so a group a
    /// condition empties leaves no rule of its own behind. A section's header
    /// stays when a condition empties the section: a macOS menu picker keeps
    /// it, between its separators over no options, and sizes the collapsed
    /// control to it, as the title counts here.
    func entries(in context: RenderContext) -> [_PickerEntry<SelectionValue>] {
        let groups = SubviewGroup.groups(of: content, in: context.withChildIdentity(type: Content.self, index: 0))
        var entries: [_PickerEntry<SelectionValue>] = []
        for group in groups {
            // A section is set apart by rules with a header or without one,
            // as a macOS menu picker sets it apart (`Tools/SwiftUIProbes/Picker
            // sections/pickersection.out`); its header is its title, under the
            // first rule.
            if group.isSection {
                entries.append(.divider)
                if let title = Self.title(of: group.header) { entries.append(.title(title)) }
            }
            for member in group.members {
                if member.isDivider {
                    entries.append(.divider)
                } else if let tag = member.containerValues.tag(for: SelectionValue.self) {
                    entries.append(
                        .option(
                            tag: tag, label: AnyView(member), isDisabled: member.isSelectionDisabled,
                            shortcut: member.optionKeyboardShortcut))
                } else {
                    // SwiftUI shows every member as an item, tagged or not
                    // (measured); a picker that can only select by tag leaves
                    // it out, and says so (owner ruling RC5).
                    DroppedMember.report(
                        member.memberView, leftOutBy: "Picker",
                        because:
                            "it has no tag of the selection's type, \(SelectionValue.self). Tag it with .tag(_:), as a value of that type.")
                }
            }
            if group.isSection { entries.append(.divider) }
        }
        return DropdownMenu.normalizedEntries(entries) { entry in
            if case .divider = entry { return true }
            return false
        }
    }

    /// Type-only check for whether `Content` can contain a `.keyboardShortcut`
    /// or `.keyboardShortcutHint` modifier on an option, so display-commands
    /// pickers without shortcuts skip `rendersForRegistrationsOnly` at O(1).
    private static func mayCarryKeyboardShortcut(_ type: any View.Type) -> Bool {
        if let known = type as? any _ShortcutCapabilityType.Type {
            return known.mayCarryOptionShortcut
        }
        if let wrapper = type as? any SingleContentWrapper.Type {
            return mayCarryWrapperContentShortcut(wrapper)
        }
        // Unknown user composite view: allow checking.
        return true
    }

    private static func mayCarryWrapperContentShortcut<W: SingleContentWrapper>(_ _: W.Type) -> Bool {
        if W.self is any KeyboardShortcutBinding.Type { return true }
        return mayCarryKeyboardShortcut(W.WrappedContent.self)
    }

    /// A section header's members as one title view: the member itself where
    /// there is one, side by side where there are several, `nil` where the
    /// section has no header.
    private static func title(of header: [Subview]) -> AnyView? {
        switch header.count {
        case 0: nil
        case 1: AnyView(header[0])
        default: AnyView(HStack(spacing: 1) { ForEach(header) { $0 } })
        }
    }
}

/// A picker's options as ``_PickerOptionsReader`` resolved them, kept for the
/// pass (`RenderCache.composedOncePerPass(for:context:readsLayout:_:)` keeps an
/// object).
final class _PickerResolvedEntries<SelectionValue: Hashable> {
    let entries: [_PickerEntry<SelectionValue>]

    init(_ entries: [_PickerEntry<SelectionValue>]) { self.entries = entries }
}

@MainActor
private protocol _ShortcutCapabilityType {
    static var mayCarryOptionShortcut: Bool { get }
}

@MainActor extension Text: _ShortcutCapabilityType {
    static var mayCarryOptionShortcut: Bool { false }
}

@MainActor extension EmptyView: _ShortcutCapabilityType {
    static var mayCarryOptionShortcut: Bool { false }
}

@MainActor extension Divider: _ShortcutCapabilityType {
    static var mayCarryOptionShortcut: Bool { false }
}

@MainActor extension Spacer: _ShortcutCapabilityType {
    static var mayCarryOptionShortcut: Bool { false }
}

@MainActor extension ForEach: _ShortcutCapabilityType where Content: View {
    static var mayCarryOptionShortcut: Bool {
        _PickerOptionsReader<Int, EmptyView, EmptyView>.mayCarryShortcutType(Content.self)
    }
}

@MainActor extension Group: _ShortcutCapabilityType where Content: View {
    static var mayCarryOptionShortcut: Bool {
        _PickerOptionsReader<Int, EmptyView, EmptyView>.mayCarryShortcutType(Content.self)
    }
}

@MainActor extension Section: _ShortcutCapabilityType where Parent: View, Content: View, Footer: View {
    static var mayCarryOptionShortcut: Bool {
        _PickerOptionsReader<Int, EmptyView, EmptyView>.mayCarryShortcutType(Content.self)
    }
}

@MainActor extension Optional: _ShortcutCapabilityType where Wrapped: View {
    static var mayCarryOptionShortcut: Bool {
        _PickerOptionsReader<Int, EmptyView, EmptyView>.mayCarryShortcutType(Wrapped.self)
    }
}

@MainActor extension ConditionalView: _ShortcutCapabilityType {
    static var mayCarryOptionShortcut: Bool {
        _PickerOptionsReader<Int, EmptyView, EmptyView>.mayCarryShortcutType(TrueContent.self)
            || _PickerOptionsReader<Int, EmptyView, EmptyView>.mayCarryShortcutType(FalseContent.self)
    }
}

@MainActor extension TupleView: _ShortcutCapabilityType {
    static var mayCarryOptionShortcut: Bool {
        var found = false
        func check<T: View>(_: T.Type) {
            if !found, _PickerOptionsReader<Int, EmptyView, EmptyView>.mayCarryShortcutType(T.self) {
                found = true
            }
        }
        repeat check((each V).self)
        return found
    }
}

extension _PickerOptionsReader {
    static func mayCarryShortcutType(_ type: any View.Type) -> Bool {
        mayCarryKeyboardShortcut(type)
    }
}
