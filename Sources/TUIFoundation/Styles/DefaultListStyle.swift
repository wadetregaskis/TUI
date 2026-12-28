//  🖥️ TUI — A Terminal UI framework for Swift
//  DefaultListStyle.swift
//
//  Created by Wade Tregaskis
//  License: MIT

// MARK: - Default

// Decisions A46.
/// The list style that describes a platform's default behaviour and appearance
/// for a list: in TUI, a bordered box — the look a list has always had
/// here, where SwiftUI's macOS default draws no border.
///
/// `Equatable` for the reason given under ``ListStyle``.
public struct DefaultListStyle: ListStyle, Equatable, Sendable {
    /// Creates a default list style.
    public init() {}

    // swiftlint:disable:next identifier_name
    public var _look: _ListLook { _ListLook(showsBorder: true) }
}
