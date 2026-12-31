//  🖥️ TUI — A Terminal UI framework for Swift
//  FileNameRules.swift
//
//  What a file system refuses in one file's name.
//
//  Created by Wade Tregaskis
//  License: MIT

/// What a file's name cannot be, where TUI makes one from what was typed or
/// given: a save panel's name, a new folder's, a settings file's suite.
///
/// Everywhere: empty, `.` or `..`, or a `/`, which names a folder. On Windows,
/// besides, what its file systems refuse or read as something else: a
/// character of `<>:"/\|?*` or a control character (a `:` names an alternate
/// data stream of the file before it, so `notes:old` wrote a hidden stream of
/// `notes` and reported success; a `\` names a folder), a name ending in a dot
/// or a space, which Windows drops, and a device's name — `CON`, `PRN`, `AUX`,
/// `NUL`, `COM1` to `COM9`, `LPT1` to `LPT9`, `CONIN$`, `CONOUT$` — with or
/// without an extension.
package enum FileNameRules {
    /// Whether `name` is one no file on this platform can have.
    package static func refuses(_ name: String) -> Bool {
        #if os(Windows)
            refuses(name, onWindows: true)
        #else
            refuses(name, onWindows: false)
        #endif
    }

    /// Whether `name` is one no file can have, under Windows's rules or every
    /// other platform's: the rule behind ``refuses(_:)``, posed on its input.
    package static func refuses(_ name: String, onWindows: Bool) -> Bool {
        // Check path separator and NUL at the UTF-8 byte level: a `/` followed
        // by a combining mark is a single Swift `Character` not equal to `"/"`,
        // yet the file system still splits the path at the 0x2F byte.
        guard !name.isEmpty, name != ".", name != "..",
            !name.utf8.contains(UInt8(ascii: "/")),
            !name.utf8.contains(0)
        else { return true }
        guard onWindows else { return false }
        if name.utf8.contains(where: isForbiddenWindowsByte)
            || name.utf8.last == UInt8(ascii: ".")
            || name.utf8.last == UInt8(ascii: " ")
        {
            return true
        }
        let stemEnd = name.utf8.firstIndex(of: UInt8(ascii: ".")) ?? name.utf8.endIndex
        let stem = String(name.unicodeScalars[..<stemEnd]).uppercased()
        return windowsDeviceNames.contains(stem)
    }

    /// Whether `character` cannot be in a file's name on Windows: one of
    /// `<>:"/\|?*`, or a control character — checked per UTF-8 byte so a
    /// combining mark attached to a forbidden ASCII scalar cannot bypass it.
    static func isForbiddenOnWindows(_ character: Character) -> Bool {
        character.utf8.contains(where: isForbiddenWindowsByte)
    }

    private static func isForbiddenWindowsByte(_ byte: UInt8) -> Bool {
        if byte < 32 { return true }
        switch byte {
        case UInt8(ascii: "<"), UInt8(ascii: ">"), UInt8(ascii: ":"), UInt8(ascii: "\""),
            UInt8(ascii: "/"), UInt8(ascii: "\\"), UInt8(ascii: "|"), UInt8(ascii: "?"),
            UInt8(ascii: "*"):
            return true
        default:
            return false
        }
    }

    /// The names Windows keeps for devices, in any letter case and with any
    /// extension: `con.txt` opens the console.
    private static let windowsDeviceNames: Set<String> = Set(
        ["CON", "PRN", "AUX", "NUL", "CONIN$", "CONOUT$"]
            + (1...9).flatMap { ["COM\($0)", "LPT\($0)"] })
}
