//  🖥️ TUI — A Terminal UI framework for Swift
//  DropProposal.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

/// The operation a drop delegate proposes for a drop — SwiftUI's
/// `DropProposal`.
public struct DropProposal: Sendable, CustomDebugStringConvertible {
    /// The operation the drop would perform.
    public let operation: DropOperation

    /// The operation for a drop outside the source application. Recorded; a
    /// TUI drag never leaves its application, so it never applies.
    public let operationOutsideApplication: DropOperation?

    /// A proposal of `operation`, wherever the drop is.
    public init(operation: DropOperation) {
        self.operation = operation
        self.operationOutsideApplication = nil
    }

    /// A proposal of one operation within the application and another
    /// outside it.
    public init(withinApplication: DropOperation, outsideApplication: DropOperation) {
        self.operation = withinApplication
        self.operationOutsideApplication = outsideApplication
    }

    /// `DropProposal(operation: .move)`.
    public var debugDescription: String {
        guard let operationOutsideApplication else { return "DropProposal(operation: .\(operation))" }
        return "DropProposal(withinApplication: .\(operation), outsideApplication: .\(operationOutsideApplication))"
    }
}
