//  🖥️ TUI — A Terminal UI framework for Swift
//  DragConfiguration.swift
//
//  SwiftUI's macOS 26 drag and drop configurations: the operations a drag's
//  source allows, the one a destination chooses, and how a drag's previews
//  are composed.
//
//  Created by Wade Tregaskis
//  License: MIT

// MARK: - Drag Configuration

// Owner ruling B-BITEMS1-1.
/// What a drag's source lets a drop do with the items — SwiftUI's
/// `DragConfiguration`.
///
/// Applied with ``View/dragConfiguration(_:)``.
/// TUI's drags stay inside the app, so ``operationsWithinApp`` is the one that
/// counts. A macOS 26 API, written from its documentation: nothing about it
/// could be measured on macOS 15.8.
public struct DragConfiguration: CustomDebugStringConvertible, Sendable {
    /// What a drop inside this app may do with the items.
    ///
    /// Made with no arguments, it allows a copy and nothing else, as on macOS.
    public struct OperationsWithinApp: Sendable {
        let allowCopy: Bool
        let allowMove: Bool
        let allowDelete: Bool

        /// Whether a drop may make an alias — a link back to the items —
        /// rather than take the items themselves.
        public var allowAlias = false

        /// Lists what a drop that lands inside the app may do: copy, move or
        /// delete the items.
        public init(allowCopy: Bool = true, allowMove: Bool = false, allowDelete: Bool = false) {
            self.allowCopy = allowCopy
            self.allowMove = allowMove
            self.allowDelete = allowDelete
        }

        /// The operations, as a set.
        var operations: DropOperation.Set {
            DragConfiguration.operations(
                copy: allowCopy, move: allowMove, delete: allowDelete, alias: allowAlias)
        }
    }

    /// What a drop in another app may do with the items.
    ///
    /// Recorded: a terminal app's drags never leave it, so these are never
    /// offered to anything.
    public struct OperationsOutsideApp: Sendable {
        let allowCopy: Bool
        let allowMove: Bool
        let allowDelete: Bool

        /// Whether a drop may make an alias — a link back to the items —
        /// rather than take the items themselves.
        public var allowAlias = false

        /// Lists what a drop that lands in another app may do: copy, move or
        /// delete the items.
        public init(allowCopy: Bool = true, allowMove: Bool = false, allowDelete: Bool = false) {
            self.allowCopy = allowCopy
            self.allowMove = allowMove
            self.allowDelete = allowDelete
        }

        /// The operations, as a set.
        var operations: DropOperation.Set {
            DragConfiguration.operations(
                copy: allowCopy, move: allowMove, delete: allowDelete, alias: allowAlias)
        }
    }

    /// What the source lets a drop inside this app do.
    public var operationsWithinApp: OperationsWithinApp

    /// What the source lets a drop in another app do.
    public var operationsOutsideApp: OperationsOutsideApp

    /// Makes a configuration from the two lists. Left out, each allows a copy
    /// and nothing more.
    public init(
        operationsWithinApp: OperationsWithinApp = .init(),
        operationsOutsideApp: OperationsOutsideApp = .init()
    ) {
        self.operationsWithinApp = operationsWithinApp
        self.operationsOutsideApp = operationsOutsideApp
    }

    /// Creates a drag configuration that can support drag-to-move in addition
    /// to drag-to-copy — within the app and, as on macOS, to other apps.
    public init(allowMove: Bool) {
        self.init(
            operationsWithinApp: OperationsWithinApp(allowMove: allowMove),
            operationsOutsideApp: OperationsOutsideApp(allowMove: allowMove))
    }

    /// Makes a configuration that always allows a copy, and a move or a
    /// delete as you say, both inside the app and outside it.
    public init(allowMove: Bool, allowDelete: Bool) {
        self.init(
            operationsWithinApp: OperationsWithinApp(allowMove: allowMove, allowDelete: allowDelete),
            operationsOutsideApp: OperationsOutsideApp(allowMove: allowMove, allowDelete: allowDelete))
    }

    /// `DragConfiguration(operationsWithinApp: [.copy, .move],
    /// operationsOutsideApp: [.copy])`.
    public var debugDescription: String {
        "DragConfiguration(operationsWithinApp: \(operationsWithinApp.operations), "
            + "operationsOutsideApp: \(operationsOutsideApp.operations))"
    }

    /// The operations a source allowing these offers.
    fileprivate static func operations(copy: Bool, move: Bool, delete: Bool, alias: Bool) -> DropOperation.Set {
        var set: DropOperation.Set = []
        if copy { set.insert(.copy) }
        if move { set.insert(.move) }
        if delete { set.insert(.delete) }
        if alias { set.insert(.alias) }
        return set
    }
}

// MARK: - Drop Configuration

// Decisions A53: `dropConfiguration(_:)` is an open question.
/// What a drop destination decides to do with a drag — SwiftUI's
/// `DropConfiguration`.
///
/// The value exists; the `dropConfiguration(_:)` modifier that asks a
/// destination for one is an open question. A macOS 26
/// API, written from its documentation.
public struct DropConfiguration {
    /// What the destination will do with the items: copy, move, and so on.
    public let operation: DropOperation

    /// How many of the dragged items the destination will take, or `nil` to
    /// take every one. SwiftUI on macOS badges the pointer with it; nothing
    /// in TUI reads it.
    public var acceptedItemCount: Int?

    /// Records the destination's choice of operation.
    ///
    /// - Parameter operation: What the destination will do with the items.
    public init(operation: DropOperation) {
        self.operation = operation
    }
}

// MARK: - Previews Formation

// Decisions A53: the formation modifiers are an open question.
/// How the previews of several dragged items are arranged on screen —
/// SwiftUI's `DragDropPreviewsFormation`. A source and a destination may each
/// ask for one.
///
/// The value exists; the `dragPreviewsFormation(_:)` and
/// `dropPreviewsFormation(_:)` modifiers that apply one are an open question,
/// so their spellings do not compile here.
public struct DragDropPreviewsFormation: Hashable, Sendable, CustomStringConvertible {
    /// Which formation this is.
    private let name: String

    /// Whatever arrangement the system picks.
    public static let `default` = Self(name: "default")

    /// One preview under another, with their leading edges lined up and none
    /// overlapping.
    public static let list = Self(name: "list")

    /// Each preview keeps where it was relative to the others when the drag
    /// began.
    public static let none = Self(name: "none")

    /// The previews heaped up, each turned to a random angle.
    public static let pile = Self(name: "pile")

    /// The previews overlapping, each a step down and across from the last.
    public static let stack = Self(name: "stack")

    /// `.stack`.
    public var description: String { "." + name }
}

// MARK: - Applying a configuration

extension View {
    // Owner ruling B-BITEMS1-1: a copy by default, a move for a row reorder.
    /// Configures the drags that begin inside this view: the operations their
    /// source allows — SwiftUI's `dragConfiguration(_:)`.
    ///
    /// A drop's operation is the destination's proposal — a move into the
    /// container the drag came from, a copy anywhere else, the one pointer
    /// modifier the terminal delivers flipping the two — narrowed to these:
    /// the other of the two where only that is allowed, and refused where
    /// neither is. The preview's badge names it. Without a configuration a
    /// drag allows a copy; a row reorder allows a move.
    ///
    /// - Parameter configuration: The operations the drags allow.
    /// - Returns: A view whose drags carry the configuration.
    nonisolated public func dragConfiguration(_ configuration: DragConfiguration) -> some View {
        environment(\.dragConfiguration, configuration)
    }
}

private struct DragConfigurationKey: EnvironmentKey {
    static let defaultValue: DragConfiguration? = nil
}

extension EnvironmentValues {
    /// The configuration ``View/dragConfiguration(_:)`` set for the drags
    /// beginning below it, or `nil`: a copy.
    package var dragConfiguration: DragConfiguration? {
        get { self[DragConfigurationKey.self] }
        set { self[DragConfigurationKey.self] = newValue }
    }

    /// The operations a drag beginning here allows within the app.
    package var allowedDragOperations: DropOperation.Set {
        dragConfiguration?.operationsWithinApp.operations ?? [.copy]
    }
}
