//  🖥️ TUI — A Terminal UI framework for Swift
//  CopyToClipboardAction+Picture.swift
//
//  A picture on the clipboard, as PNG: from an app's own command, and from an
//  `Image`'s Copy Image.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation
import TUIImage

extension CopyToClipboardAction {
    /// Puts a picture on the clipboard, as PNG.
    ///
    /// The picture goes to the terminal by kitty's clipboard protocol, OSC 5522,
    /// so it reaches the clipboard of the machine the person is at, over ssh too.
    /// Most terminals take text alone. There, `text` is copied instead, if you
    /// give any; without it nothing is copied, and the status bar says so.
    ///
    /// ```swift
    /// copyToClipboard(chart, text: "CPU: 42%")
    /// ```
    ///
    /// Where the picture is the whole point, ask ``copiesPictures`` first, and
    /// hide or disable the command where it's `false`.
    ///
    /// TUI-specific, as the action is.
    ///
    /// - Parameters:
    ///   - image: The picture to copy. One with no pixels copies `text` alone.
    ///   - text: Text that stands in for the picture where only text can be
    ///     copied or pasted. Empty by default.
    @MainActor
    public func callAsFunction(_ image: RGBAImage, text: String = "") {
        copy(text, representations: [ClipboardRepresentation(type: "image/png", data: image.pngData())])
    }
}
