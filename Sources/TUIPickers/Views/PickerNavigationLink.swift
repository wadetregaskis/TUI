//  🖥️ TUI — A Terminal UI framework for Swift
//  PickerNavigationLink.swift
//
//  A `.navigationLink` picker: a row showing the label and the current value
//  that pushes its options, as a list, onto the enclosing NavigationStack.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// MARK: - The row

/// A `.navigationLink` picker's row: its label, the current value after it in
/// the secondary colour, and the link's `›`.
///
/// Inside a ``NavigationStack`` the row is a navigation link, made by the
/// stack (``NavigationViewLinking``): Return, Space or a click pushes the
/// options, and the stack's Escape and its bar's crumbs pop them, the focus
/// coming back to the row. Outside a stack it is the link SwiftUI draws there,
/// one with nowhere to go: disabled.
struct _PickerNavigationLinkRow<Label: View, SelectionValue: Hashable>: View, Renderable, Layoutable {
    let label: Label
    let entries: [_PickerEntry<SelectionValue>]
    let selection: Binding<SelectionValue>
    let isMixed: Bool
    let isDisabled: Bool

    var body: Never { fatalError("_PickerNavigationLinkRow renders via Renderable") }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let row = drawn(context)
        return TUIView.renderToBuffer(row, context: context.withChildIdentity(type: AnyView.self))
    }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(drawn(context), proposal: proposal, context: context.withChildIdentity(type: AnyView.self))
    }

    /// The link the enclosing stack makes, or the disabled one outside a stack.
    private func drawn(_ context: RenderContext) -> AnyView {
        guard let linking = context.environment.navigationViewLinking else {
            return AnyView(
                Button(
                    action: {},
                    label: {
                        HStack(spacing: 1) {
                            rowLabel
                            // Verbatim: a glyph, not display text.
                            Text(verbatim: "›")
                        }
                    }
                )
                .disabled(true))
        }
        let options = _PickerOptionsScreen(
            title: label as? Text, entries: entries, selection: selection, isMixed: isMixed)
        return AnyView(linking.link(to: AnyView(options), label: AnyView(rowLabel)).disabled(isDisabled))
    }

    /// The label, then the current value, kept to the row's trailing end.
    private var rowLabel: some View {
        HStack(spacing: 0) {
            _CollapsingLabel(label: label, controlDisabled: isDisabled)
            Spacer(minLength: 0)
            currentValue.foregroundStyle(.palette.foregroundSecondary)
        }
    }

    /// The selected option's label, or nothing where none is selected or the
    /// sources disagree.
    @ViewBuilder private var currentValue: some View {
        if !isMixed, let selected = entries.first(where: { $0.tag == selection.wrappedValue })?.label {
            selected
        }
    }
}

// MARK: - The options

/// The screen a `.navigationLink` picker pushes: its options, one to a row,
/// the selected one checked at the row's end. Choosing one selects it and
/// pops the screen, as iOS's does; Escape pops it with the selection as it
/// was. The focus starts on the selected option.
struct _PickerOptionsScreen<SelectionValue: Hashable>: View {
    /// The picker's label, as the screen's title, where it is text.
    let title: Text?
    let entries: [_PickerEntry<SelectionValue>]
    let selection: Binding<SelectionValue>
    let isMixed: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.undoManager) private var undoManager
    @FocusState private var focused: SelectionValue?
    @State private var undo = ControlValueUndo()

    @ViewBuilder var body: some View {
        if let title {
            options.navigationTitle(title)
        } else {
            options
        }
    }

    /// The options, one to a row, the focus starting on the selected one.
    private var options: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(entries.indices, id: \.self) { index in
                    row(entries[index])
                }
            }
        }
        .defaultFocus($focused, isMixed ? nil : selection.wrappedValue)
        .environment(\.isPickerOption, true)
    }

    @ViewBuilder
    private func row(_ entry: _PickerEntry<SelectionValue>) -> some View {
        switch entry {
        case .option(let tag, let label, let isDisabled, _):
            let selection = undo.binding(self.selection, coalescing: false, manager: undoManager)
            let isSelected = !isMixed && self.selection.wrappedValue == tag
            let dismiss = dismiss
            Button {
                selection.wrappedValue = tag
                dismiss()
            } label: {
                HStack(spacing: 1) {
                    label
                    Spacer(minLength: 0)
                    // Verbatim: a glyph, not display text.
                    Text(verbatim: isSelected ? "✓" : " ")
                }
            }
            .buttonStyle(.plain)
            .focused($focused, equals: tag)
            .disabled(isDisabled)
        case .divider:
            Divider()
        case .title(let title):
            title.foregroundStyle(.palette.foregroundSecondary)
        }
    }
}
