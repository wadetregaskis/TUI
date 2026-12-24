//  🖥️ TUI — A Terminal UI framework for Swift
//  CopyToClipboardAction.swift
//
//  The clipboard as an app's own command writes it: an action in the
//  environment, as `openURL` is.
//
//  Created by Wade Tregaskis
//  License: MIT

// MARK: - Copy To Clipboard Action

/// An action that puts text or a picture on the clipboard, for a command of the
/// app's own: a menu's Copy Path, a button that copies a result.
///
/// Read it from the environment with `@Environment(\.copyToClipboard)` and
/// call it like a function:
///
/// ```swift
/// struct CopyPathCommands: Commands {
///     @Environment(\.copyToClipboard) private var copyToClipboard
///     @FocusedValue(\.selectedPath) private var path
///
///     var body: some Commands {
///         CommandMenu("Node") {
///             Button("Copy Path") { if let path { copyToClipboard(path) } }
///                 .disabled(path == nil)
///         }
///     }
/// }
/// ```
///
/// The text goes where every copy in the app goes, as `.copyable`'s ⌃C does:
/// to the terminal's clipboard by OSC 52, which is the clipboard of the
/// machine the user is at, over ssh too; to this machine's clipboard where the
/// terminal is on this machine and does not take OSC 52; and otherwise
/// nowhere. The status bar says which, as it does for a link's Copy Link. The
/// app's own paste chords and `PasteButton`s read it back wherever this
/// machine's clipboard is not the user's.
///
/// Call it with an `RGBAImage` and it copies a picture, as PNG. Fewer terminals
/// take one, so ask ``copiesPictures`` before you offer it:
///
/// ```swift
/// Chart(samples)
///     .contextMenu {
///         Button("Copy Chart as Image") { copyToClipboard(chartPicture()) }
///             .disabled(!copyToClipboard.copiesPictures)
///     }
/// ```
///
/// TUI-specific: SwiftUI has no such action. A SwiftUI app writes
/// `NSPasteboard.general` or `UIPasteboard.general`, which in a terminal app
/// is the clipboard of the machine the app runs on — the wrong one over ssh —
/// and on Linux and Windows does not exist.
///
/// A `TestApp` keeps what was copied, for a test to read as its `clipboard` and
/// its `copiedPicture`.
public struct CopyToClipboardAction: Sendable {
    /// The clipboard's write: the one the environment carried where this was
    /// read.
    private let write: @Sendable (_ text: String, _ announcingSuccess: Bool) -> ClipboardWriteResult

    /// Its write of more forms than text, `nil` where it takes text alone.
    private let writeRepresentations:
        (@Sendable (_ text: String, _ representations: [ClipboardRepresentation], _ announcingSuccess: Bool)
            -> ClipboardWriteResult)?

    /// Whether it takes a picture now.
    private let takesPictures: @Sendable () -> Bool

    init(clipboard: ClipboardAccess) {
        write = clipboard.put
        writeRepresentations = clipboard.putRepresentations
        takesPictures = clipboard.takesPictures
    }

    /// Whether a picture copied now would reach the clipboard of the person
    /// using the app.
    ///
    /// Use it to hide or disable a command that copies a picture and nothing
    /// else, so no one chooses one that can't work.
    ///
    /// It's `true` where the terminal takes kitty's clipboard protocol, OSC 5522,
    /// as kitty does. It's `false` everywhere else: in a terminal that takes text
    /// alone, inside tmux or GNU screen, which don't pass a picture on, and where
    /// copies go to this machine's clipboard, which TUI writes as text.
    ///
    /// Read it where you build a menu or as a command runs. The answer can change
    /// while the app runs, and nothing redraws a view when it does.
    @MainActor
    public var copiesPictures: Bool { takesPictures() }

    /// Puts `text` on the clipboard.
    ///
    /// On the main actor, as every environment action's call is: the copy
    /// goes through the app's clipboard writer, which lives there. The action
    /// itself is `Sendable`, so a task off the main actor can hold it, and
    /// calls it with `await`.
    ///
    /// - Parameter text: The text to copy. Empty text copies nothing.
    @MainActor
    public func callAsFunction(_ text: String) {
        // Announced, as Copy Link's is: nothing else on screen says a
        // command's copy happened.
        _ = write(text, true)
    }

    /// Puts `text` on the clipboard with `representations`, more forms of the
    /// same copy, where it takes them; announced, as text alone is. What the
    /// modules above build their own calls on: TUIBitmaps' takes a picture.
    @MainActor
    package func copy(_ text: String, representations: [ClipboardRepresentation]) {
        if let writeRepresentations {
            _ = writeRepresentations(text, representations, true)
        } else {
            callAsFunction(text)
        }
    }
}

extension EnvironmentValues {
    /// An action that puts text or a picture on the clipboard, for a command of
    /// the app's own (see ``CopyToClipboardAction``).
    ///
    /// TUI-specific: SwiftUI has no such action.
    public var copyToClipboard: CopyToClipboardAction {
        CopyToClipboardAction(clipboard: clipboardAccess)
    }
}
