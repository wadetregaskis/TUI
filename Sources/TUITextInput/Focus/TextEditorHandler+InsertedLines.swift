//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditorHandler+InsertedLines.swift
//
//  What a paste, a drop or a key puts into a TextEditor, as lines.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

extension TextEditorHandler {
    // `PastedLinesTests` holds this to a walk of the string's characters.
    /// `string` as the lines an insertion of it puts in, or none where it has
    /// nothing to insert (``isInsertable(_:)``): split at each CRLF, CR and
    /// LF, and its control characters but for the tab left out.
    ///
    /// Read a byte at a time, in one pass, not a character at a time: a paste
    /// may be megabytes. The two agree since a control character (category Cc)
    /// is always a character of its own (GB4, GB5), but for the CR and LF of a
    /// CRLF. In UTF-8 those are the bytes below 0x20, 0x7F, and 0xC2 followed
    /// by a byte below 0xA0.
    static func insertedLines(of string: String) -> [TextCharacters] {
        unsafe string.withUTF8Buffer { bytes in
            var lines: [TextCharacters] = []
            // The line's bytes before `start`, where a character among them was left out.
            var kept: [UInt8] = []
            var start = 0
            var index = 0
            func takeLine() {
                let rest = unsafe UnsafeBufferPointer(rebasing: bytes[start..<index])
                if kept.isEmpty {
                    lines.append(TextCharacters(unsafe String.utf8Decoded(rest)))
                } else {
                    unsafe kept.append(contentsOf: rest)
                    lines.append(TextCharacters(String.utf8Decoded(kept)))
                    kept.removeAll(keepingCapacity: true)
                }
            }
            while index < bytes.count {
                let byte = unsafe bytes[index]
                if (byte >= 0x20 && byte != 0x7F && byte != 0xC2) || byte == 0x09 {
                    index += 1
                    continue
                }
                let next: UInt8? = index + 1 < bytes.count ? unsafe bytes[index + 1] : nil
                let length: Int
                switch byte {
                case 0x0A, 0x0D:
                    takeLine()
                    length = byte == 0x0D && next == 0x0A ? 2 : 1
                case 0xC2:
                    if let next, next >= 0xA0 {
                        index += 2
                        continue
                    }
                    unsafe kept.append(contentsOf: bytes[start..<index])
                    length = 2
                default:
                    unsafe kept.append(contentsOf: bytes[start..<index])
                    length = 1
                }
                index = min(index + length, bytes.count)
                start = index
            }
            takeLine()
            // No break, and nothing kept: nothing to insert.
            return lines.count == 1 && lines[0].isEmpty ? [] : lines
        }
    }
}
