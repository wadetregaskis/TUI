//  🖥️ TUI — A Terminal UI framework for Swift
//  BridgedTextCopy.swift
//
//  A TextEditor's text that is still an `NSString`, copied once into bytes the
//  editor can read by offset.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

/// The native copy of the last bridged `String` an editor's binding held.
///
/// On Apple platforms a `String` that came from Foundation (a value of
/// `UserDefaults`, a file read as an `NSString`, a pasteboard's text) may be
/// the `NSString` still. Its UTF-8 is then in no one run of memory: a byte is
/// found by a walk from the start, and a comparison reads all of it, a
/// character at a time. An editor compares its text with the one it laid out
/// a dozen times a frame, and reads each line it draws by offset, so 64 KB of
/// such a text, not ASCII, made a frame take 20 ms and not half of one, and a
/// longer text took longer still.
///
/// So what the editor reads is this copy, the same storage each time while the
/// binding holds the same text, which every comparison then tells from its
/// address.
///
/// The key is all the copy is made from, the `NSString`: the same object, or
/// one with the same UTF-16 (`isEqual(to:)` compares it literally, so an "é"
/// is not an "e" with an acute). It can't have changed since, as a `String` is
/// only ever made over an immutable one. One copy is kept, until the binding
/// holds another text, a native one among them, as after the editor's first
/// edit; and it goes with the handler.
struct BridgedTextCopy {
    #if canImport(ObjectiveC)
        private var last: (bridged: NSString, native: EditorStorage)?
    #endif

    /// `storage`, or the copy of it where it is a bridged `String`.
    mutating func native(_ storage: EditorStorage) -> EditorStorage {
        // Nowhere else is a `String` ever anything but native.
        #if canImport(ObjectiveC)
            guard case .string(let text) = storage, !storage.isContiguous else {
                // The copy itself, asked about again, is kept.
                if let last, !last.native.hasSameBytes(as: storage) { self.last = nil }
                return storage
            }
            if let last, last.bridged.isEqual(to: text) { return last.native }
            let native = EditorStorage(text)
            last = (text as NSString, native)
            return native
        #else
            return storage
        #endif
    }
}

extension TextEditorHandler {
    /// The text the binding holds now, its bytes readable by offset
    /// (``native(_:)``).
    var boundText: EditorStorage { native(text.storage) }

    /// `storage`, a text the editor's binding holds, or the copy of it where
    /// it is a bridged `String` (``BridgedTextCopy``).
    func native(_ storage: EditorStorage) -> EditorStorage { bridgedCopy.native(storage) }
}
