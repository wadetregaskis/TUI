//  🖥️ TUI — A Terminal UI framework for Swift
//  Terminal+FrameBuffers.swift
//
//  Created by Wade Tregaskis
//  License: MIT

extension Terminal {
    /// The room a frame buffer starts with, which covers typical frames.
    static let usualFrameCapacity = 16_384

    /// The room past which a frame buffer is given back once frames are small
    /// again (``empty(_:afterFrameOf:)``): more than a whole screen of coloured
    /// cells takes, so only pictures reach it.
    private static let largeFrameCapacity = 262_144

    /// Empties `buffer`, the storage of the frame before the one of `sent`
    /// bytes just sent, for the next frame to be written into.
    ///
    /// The two frame buffers take turns, so each keeps the room it has grown
    /// to. A frame that carries a picture's pixels can be megabytes, though,
    /// where the frames after it are a few kilobytes: a buffer that is large,
    /// and over four times the frame just sent, is given back rather than kept
    /// for the life of the app. An app that sends pictures frame after frame
    /// keeps its buffers.
    static func empty(_ buffer: inout [UInt8], afterFrameOf sent: Int) {
        if buffer.capacity > largeFrameCapacity, buffer.capacity / 4 > sent {
            buffer = []
            buffer.reserveCapacity(usualFrameCapacity)
        } else {
            buffer.removeAll(keepingCapacity: true)
        }
    }
}
