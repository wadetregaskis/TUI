//  🖥️ TUI — A Terminal UI framework for Swift
//  DragAndDrop+Form.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation
import TUIView

// MARK: - In a Form

// Measured: `Tools/SwiftUIProbes/Form rows`.
/// A drag source written on a form row is the row the form lays out, which
/// keeps its place, as SwiftUI's form keeps a row under every modifier
/// measured: the whole row drags, its label
/// too, as what it was written on is the whole row.
@MainActor extension DraggableModifier: FormRowRewrapping {
    package func rewrappingFormRow<V: View>(_ row: V) -> any View {
        DraggableModifier<V, Payload>(content: row, payload: payload, preview: preview)
    }
}

// Measured: `Tools/SwiftUIProbes/Form rows`.
/// A drop destination written on a form row is the row the form lays out,
/// which keeps its place, as SwiftUI's form keeps a row under every modifier
/// measured.
@MainActor extension DropDestinationModifier: FormRowRewrapping {
    package func rewrappingFormRow<V: View>(_ row: V) -> any View {
        DropDestinationModifier<V, Payload>(
            content: row, isEnabled: isEnabled, action: action, isTargeted: isTargeted)
    }
}

#if canImport(UniformTypeIdentifiers)
    /// And so is an `onDrop(of:…)`'s.
    @MainActor extension ItemProviderDropModifier: FormRowRewrapping {
        func rewrappingFormRow<V: View>(_ row: V) -> any View {
            ItemProviderDropModifier<V>(content: row, supportedContentTypes: supportedContentTypes, handler: handler)
        }
    }
#endif
