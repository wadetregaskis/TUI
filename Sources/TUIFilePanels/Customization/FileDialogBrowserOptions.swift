//  🖥️ TUI — A Terminal UI framework for Swift
//  FileDialogBrowserOptions.swift
//
//  SwiftUI's `FileDialogBrowserOptions`: how a file panel presents the file
//  system.
//
//  Created by Wade Tregaskis
//  License: MIT

/// Choices about what a file panel lists, and how.
///
/// Apply the options using the `fileDialogBrowserOptions(_:)` modifier. The raw
/// values are SwiftUI's (1, 2 and 4, read off macOS 15.8), so an option set
/// stored by one framework reads back the same in the other.
public struct FileDialogBrowserOptions: OptionSet, Sendable {
    /// The corresponding value of the raw type.
    public let rawValue: Int

    /// Creates a new option set from the given raw value.
    ///
    /// - Parameter rawValue: The raw value of the option set to create.
    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    /// Lets the user open a package, such as an `.app`, as the folder it is.
    /// Without this, a package is listed and chosen as a single file.
    public static let enumeratePackages = Self(rawValue: 1 << 0)

    /// Starts the panel with hidden files listed, such as those whose names
    /// begin with a full stop.
    public static let includeHiddenFiles = Self(rawValue: 1 << 1)

    /// Asks a panel to show file name extensions, which iOS hides unless
    /// told otherwise. It has no effect here, as on macOS: a TUI panel
    /// always shows a file's whole name.
    public static let displayFileExtensions = Self(rawValue: 1 << 2)
}
