//  🖥️ TUI — A Terminal UI framework for Swift
//  LocalizationKey+Initializers.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Convenient Localization Extensions

extension LocalizedString {
    /// Creates a localised string view from a typed localisation key.
    ///
    /// # Example
    ///
    /// ```swift
    /// LocalizedString(LocalizationKey.Button.ok)
    /// LocalizedString(LocalizationKey.Button.cancel)
    /// ```
    package init(_ key: LocalizationKey.Button) {
        self.init(frameworkKey: key.rawValue)
    }

    /// Creates a localised string view from a label key.
    package init(_ key: LocalizationKey.Label) {
        self.init(frameworkKey: key.rawValue)
    }

    /// Creates a localised string view from a menu key.
    package init(_ key: LocalizationKey.Menu) {
        self.init(frameworkKey: key.rawValue)
    }

    /// Creates a localised string view from a dialog key.
    package init(_ key: LocalizationKey.Dialog) {
        self.init(frameworkKey: key.rawValue)
    }

    /// Creates a localised string view from a status bar key.
    package init(_ key: LocalizationKey.StatusBar) {
        self.init(frameworkKey: key.rawValue)
    }
}

extension Text {
    /// Creates a text view with a localised string using a typed localisation key.
    ///
    /// # Example
    ///
    /// ```swift
    /// Text(localized: LocalizationKey.Button.ok)
    /// Text(localized: LocalizationKey.Button.cancel)
    /// ```
    public init(localized key: LocalizationKey.Button) {
        self.init(frameworkKey: key.rawValue, language: nil)
    }

    /// Creates a text view with a localised string from a label key.
    package init(localized key: LocalizationKey.Label) {
        self.init(frameworkKey: key.rawValue, language: nil)
    }

    /// Creates a text view with a localised string from a menu key.
    package init(localized key: LocalizationKey.Menu) {
        self.init(frameworkKey: key.rawValue, language: nil)
    }

    /// Creates a text view with a localised string from a dialog key.
    package init(localized key: LocalizationKey.Dialog) {
        self.init(frameworkKey: key.rawValue, language: nil)
    }

    /// Creates a text view with a localised string from a status bar key.
    package init(localized key: LocalizationKey.StatusBar) {
        self.init(frameworkKey: key.rawValue, language: nil)
    }
}
