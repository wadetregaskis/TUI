//  🖥️ TUI — A Terminal UI framework for Swift
//  DocumentTrash.swift
//
//  Moving a file a document no longer needs to the Trash: never deleting it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

/// The Trash, for the file a converted document left behind
/// (``DocumentSession/answerTrashOldFile()``).
///
/// A file is moved there and never deleted: the person can take it back. On
/// Apple platforms it is the system's own (`FileManager.trashItem`). On Linux
/// and the BSDs it is the home trash of the FreeDesktop.org Trash
/// specification, which the desktops' file managers show. Windows and
/// WebAssembly have none here, so there the question is not asked and the file
/// stays where it is.
enum DocumentTrash {
    /// Whether this platform has a Trash ``move(_:)`` can reach.
    static var isAvailable: Bool {
        #if os(Windows) || canImport(WASILibc)
            false
        #else
            true
        #endif
    }

    /// Moves the file at `url` to the Trash, or throws where it cannot.
    static func move(_ url: URL) throws {
        #if canImport(Darwin)
            // `resultingItemURL` is an unsafe pointer type, so Swift 6.4's strict memory safety wants the
            // call marked even when it is given nil.
            try unsafe FileManager.default.trashItem(at: url, resultingItemURL: nil)
        #elseif os(Windows) || canImport(WASILibc)
            throw CocoaError(.featureUnsupported)
        #else
            try move(url, toTrashAt: homeTrash)
        #endif
    }
}

// The FreeDesktop.org trash: not where there is none to reach. Compiled on
// Apple platforms too, where the tests check its layout.
#if !os(Windows) && !canImport(WASILibc)
    extension DocumentTrash {
        /// The home trash: `$XDG_DATA_HOME/Trash`, or `~/.local/share/Trash`
        /// where the variable is unset or not an absolute path, as the
        /// specification has it.
        static var homeTrash: URL {
            let stated = ProcessInfo.processInfo.environment["XDG_DATA_HOME"] ?? ""
            let data =
                stated.hasPrefix("/")
                ? URL(fileURLWithPath: stated, isDirectory: true)
                : FileManager.default.homeDirectoryForCurrentUser
                    .appendingPathComponent(".local", isDirectory: true)
                    .appendingPathComponent("share", isDirectory: true)
            return data.appendingPathComponent("Trash", isDirectory: true)
        }

        /// Moves the file at `url` into the trash directory `trash`, as the
        /// FreeDesktop.org Trash specification lays one out: the file under
        /// `files`, and beside it, under `info`, a record of where it was and
        /// when it went, which is what puts it back.
        ///
        /// A name already in the trash is not replaced: the file goes in under
        /// its name with a number. The record is written first and never over
        /// another, as the specification asks, and taken away again if the move
        /// fails, so no record is left for a file that is not there.
        static func move(_ url: URL, toTrashAt trash: URL, at date: Date = Date()) throws {
            let manager = FileManager.default
            let files = trash.appendingPathComponent("files", isDirectory: true)
            let info = trash.appendingPathComponent("info", isDirectory: true)
            try manager.createDirectory(at: files, withIntermediateDirectories: true)
            try manager.createDirectory(at: info, withIntermediateDirectories: true)

            let name = url.lastPathComponent
            let stem = (name as NSString).deletingPathExtension
            let ext = (name as NSString).pathExtension
            var kept = name
            var number = 1
            while manager.fileExists(atPath: files.appendingPathComponent(kept).path)
                || manager.fileExists(atPath: info.appendingPathComponent(kept + ".trashinfo").path)
            {
                number += 1
                kept = ext.isEmpty ? "\(stem) \(number)" : "\(stem) \(number).\(ext)"
            }

            let path = url.standardizedFileURL.path
            let record = "[Trash Info]\nPath=\(path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path)\n"
                + "DeletionDate=\(stamp(date))\n"
            let recordURL = info.appendingPathComponent(kept + ".trashinfo")
            try Data(record.utf8).write(to: recordURL, options: .withoutOverwriting)
            do {
                try manager.moveItem(at: url, to: files.appendingPathComponent(kept))
            } catch {
                try? manager.removeItem(at: recordURL)
                throw error
            }
        }

        /// `date` as the specification writes it: `YYYY-MM-DDThh:mm:ss`, in the
        /// person's own time zone.
        static func stamp(_ date: Date, in zone: TimeZone = .current) -> String {
            // The Gregorian calendar whatever the person's own is: the
            // specification's date is not a localised one.
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
            func two(_ value: Int?) -> String {
                let value = value ?? 0
                return value < 10 ? "0\(value)" : "\(value)"
            }
            let year = parts.year ?? 0
            let padding = String(repeating: "0", count: max(0, 4 - "\(year)".count))
            return "\(padding)\(year)-\(two(parts.month))-\(two(parts.day))T\(two(parts.hour)):\(two(parts.minute)):\(two(parts.second))"
        }
    }
#endif
