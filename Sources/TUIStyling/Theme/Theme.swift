//  🖥️ TUI — A Terminal UI framework for Swift
//  Theme.swift
//
//  Palette protocol, default implementations, environment integration,
//  and palette registry.
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Palette Protocol

/// A palette defines the colour scheme for a TUI application.
///
/// Palettes provide semantic colours that views use for consistent styling.
/// TUI includes several predefined palettes inspired by classic terminals.
///
/// # Usage
///
/// ```swift
/// // Give the app a palette
/// WindowGroup { ContentView() }
///     .palette(SystemPalette(.amber))
///
/// // Use palette colors in views
/// Text("Hello").foregroundStyle(.palette.foreground)
/// ```
///
/// # Changing a palette's colours
///
/// TUI keeps what it drew under one frame's palette for later frames, so it
/// has to notice when the palette changes. A palette that is `Equatable` is
/// compared by value: one edited in place — a theme editor that keeps a
/// preset's `id` while the user adjusts its colours — redraws in the new
/// colours on the next frame. A palette that is not `Equatable` is known only
/// by its ``id``, so if its colours can change, conform it to
/// `Equatable` or give it a new `id` whenever they do.
public protocol Palette: Sendable {
    // MARK: - Identity

    /// The unique identifier for this palette.
    var id: String { get }

    /// A human-readable display name.
    var name: String { get }

    // MARK: - Background Colors

    /// The app background colour (darkest).
    var background: Color { get }

    /// Status bar background.
    ///
    /// Defaults to ``appHeaderBackground``: the header and the status bar are
    /// the same chrome, one strip at each end of the page, and a palette that
    /// tinted them differently read as an accident rather than a decision.
    /// State it only for a palette that genuinely wants the two ends to differ.
    var statusBarBackground: Color { get }

    /// App header background.
    ///
    /// The stated tone for the app's chrome — the status bar follows it, and it
    /// is also what ``liftedBackground`` reads as the palette's "a surface sits
    /// here" answer.
    var appHeaderBackground: Color { get }

    /// Dimming overlay background for alerts and dialogs.
    var overlayBackground: Color { get }

    // MARK: - Foreground Colors

    /// Primary text/foreground colour.
    var foreground: Color { get }

    /// Secondary text colour (less prominent).
    var foregroundSecondary: Color { get }

    /// Tertiary text colour (even less prominent).
    var foregroundTertiary: Color { get }

    /// Quaternary text colour (dimmest foreground, used for subtle UI elements like spinner tracks).
    var foregroundQuaternary: Color { get }

    // MARK: - Accent Colors

    /// Primary accent colour for interactive elements.
    var accent: Color { get }

    // MARK: - Semantic Colors

    /// Color for success states.
    var success: Color { get }

    /// Color for warning states.
    var warning: Color { get }

    /// Color for error states.
    var error: Color { get }

    /// Color for informational states.
    var info: Color { get }

    // MARK: - UI Element Colors

    /// Border colour for boxes, cards, etc.
    var border: Color { get }

    /// Colour for focus indicators such as the breathing focus mark on active
    /// sections and buttons.
    ///
    /// Defaults to ``accent``. Custom palettes can override this to separate
    /// keyboard focus cues from the primary accent hue.
    var focus: Color { get }

    /// Background colour for the cursor row of a focused list or table, on a row
    /// the selection does not include.
    ///
    /// A palette that states this has its cursor rows drawn in it as stated, at
    /// truecolour; on a 256-colour terminal its cube entries are kept wherever the
    /// other rows' fills stay distinguishable from them. Left to the default, the
    /// cursor row's fill is chosen with the selected rows' (`RowFills`). Not for the
    /// shipped palettes' own rows: those draw the fills chosen for them at coding
    /// time, whatever this says.
    ///
    /// Where the list has the keys the row breathes up from this colour; where
    /// it does not — its window has lost the terminal's focus — the row holds
    /// still in it.
    var focusBackground: Color { get }

    /// Text cursor colour for TextField and SecureField.
    ///
    /// Defaults to `accent` if not explicitly set. Custom palettes can override
    /// this to provide a distinct cursor colour independent of the accent.
    var cursorColor: Color { get }

    /// The field surface behind editable text (TextField, SecureField,
    /// TextEditor).
    ///
    /// Defaults to ``Palette/liftedBackground`` — the same surface the tab
    /// strip uses, so a field and a tab island read as the same material, and
    /// so fields stay readable on light and dark palettes alike (a fixed dark
    /// tint rendered dark-on-light fields unreadable). Custom palettes can
    /// override for a distinct field tone.
    var fieldBackground: Color { get }

    // MARK: - Color Scheme

    /// Whether this palette draws a light page or a dark one.
    ///
    /// What ``EnvironmentValues/colorScheme`` answers. The default reads the page
    /// this palette paints, so a palette states this only where it disagrees with
    /// its own page — a deliberately mid-tone page that should still read as one
    /// or the other.
    var colorScheme: ColorScheme { get }
}
