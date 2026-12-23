//  🖥️ TUI — A Terminal UI framework for Swift
//  KittyGraphics+Editing.swift
//
//  Changing part of a picture the terminal already holds: the protocol's `a=f` with
//  `r=1`, which draws new pixels over the picture's first frame, the one a still
//  picture shows. Its cells name the same picture, so they are not written again.
//
//  Created by Wade Tregaskis
//  License: MIT

import Synchronization

extension KittyGraphics {
    /// Whether this terminal changes part of a picture it holds when told to
    /// (``edit(pixels:format:x:y:width:height:id:compressed:)``). Asked in the startup
    /// handshake, and only ever where pictures go by placeholders.
    ///
    /// **Defaults to `false`**, so a host nobody asked is sent a changed picture as a new one.
    package static var editsPictures: Bool {
        get { taskEditsPictures ?? processEditsPictures.load(ordering: .relaxed) }
        set { processEditsPictures.store(newValue, ordering: .relaxed) }
    }

    /// Atomic for the reason ``isSupported`` gives: written during startup and
    /// read by whoever draws after.
    private static let processEditsPictures = Atomic(false)

    /// A task-scoped pin, bound by ``withEditsPictures(_:operation:)``.
    @TaskLocal private static var taskEditsPictures: Bool?

    /// Runs `operation` with ``editsPictures`` pinned on this task only: tests run in
    /// parallel.
    @discardableResult
    package static func withEditsPictures<T>(_ edits: Bool, operation: () throws -> T) rethrows -> T {
        try $taskEditsPictures.withValue(edits, operation: operation)
    }

    /// The escapes that draw `pixels`, `width` × `height` of them, over picture `id` at
    /// (`x`, `y`), counted in its pixels from its top left corner; `""` for what
    /// ``transmit(pixels:format:width:height:id:compressed:)`` refuses.
    ///
    /// `r=1` is the picture as it was sent, its only frame. `X=1` puts the pixels there as
    /// they are: the protocol blends them over what is there by default, where a clear
    /// pixel would leave the old one showing. The change shows as the terminal reads it,
    /// so the escapes belong with a frame's cells and not ahead of them. Compressed quickly:
    /// what changes at one frame may well change at the next.
    package static func edit(
        pixels: [UInt8], format: PixelFormat, x: Int, y: Int, width: Int, height: Int, id: ImageID, compressed: Bool
    ) -> String {
        guard x >= 0, y >= 0 else { return "" }
        return transmission(
            action: "a=f,r=1,X=1,x=\(x),y=\(y)", continuation: "a=f,", pixels: pixels, format: format, width: width,
            height: height, id: id, compressed: compressed, effort: .quick)
    }
}
