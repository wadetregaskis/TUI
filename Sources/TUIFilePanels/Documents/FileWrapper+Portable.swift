//  🖥️ TUI — A Terminal UI framework for Swift
//  FileWrapper+Portable.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

// Foundation's `FileWrapper` is `NSFileWrapper`, an Objective-C class, and
// swift-corelibs-foundation does not provide one at all (Swift 6.3.3's static
// Linux SDK: "cannot find 'FileWrapper' in scope"). Where Objective-C is there,
// so is Foundation's, and this file declares nothing except the portable
// replace helper tested across platforms. If corelibs ever ships one, the name
// turns ambiguous in an app's code, and this file goes.
#if !canImport(ObjectiveC)

    // Behaviour measured on macOS 15.8; `FileWrapperTests` pass against both.
    /// A representation of a node (a file, directory, or symbolic link) in the
    /// file system — Foundation's `FileWrapper`, for the platforms whose
    /// Foundation has none.
    ///
    /// Its Swift surface matches Foundation's, so a ``FileDocument`` compiles
    /// unchanged on both, and it behaves as Foundation's does, with four
    /// exceptions:
    ///
    /// - `regularFileContents`, `fileWrappers` and `symbolicLinkDestinationURL`
    ///   answer `nil` for a wrapper of another kind, where Foundation's raises
    ///   an exception, and a child with no name is added as Untitled, where
    ///   Foundation's raises one too: a framework that draws in a terminal does
    ///   not take the process down for it.
    /// - ``read(from:options:)`` always reads, where Foundation's skips a file it
    ///   thinks has not changed.
    /// - A directory written over one that exists, not atomically, fails and
    ///   leaves it, where Foundation's fails having removed it.
    /// - Changing a child's ``preferredFilename`` leaves its key in its parent as
    ///   it was (the sequence raises an exception in Foundation's).
    ///
    /// It has no `serializedRepresentation`: that is an RTFD pasteboard format,
    /// meaningless without AppKit, so code that uses it does not compile.
    open class FileWrapper {
        /// Reading options for a file wrapper.
        public struct ReadingOptions: OptionSet, Sendable {
            public let rawValue: UInt

            public init(rawValue: UInt) {
                self.rawValue = rawValue
            }

            /// Reads a file's contents at once, rather than when they are asked for.
            public static let immediate = Self(rawValue: 1 << 0)

            /// Reads a file's contents without mapping it, which this type never
            /// does, so it changes nothing: it is here for the code that says so.
            public static let withoutMapping = Self(rawValue: 1 << 1)
        }

        /// Writing options for a file wrapper.
        public struct WritingOptions: OptionSet, Sendable {
            public let rawValue: UInt

            public init(rawValue: UInt) {
                self.rawValue = rawValue
            }

            /// Writes beside the destination and moves into place, replacing what
            /// is there: the destination names the old node or the new one,
            /// whole, throughout, and a write that fails leaves the old one.
            /// Without it, a directory or a symbolic link written over something
            /// that exists fails.
            public static let atomic = Self(rawValue: 1 << 0)

            /// Sets each descendant's ``FileWrapper/filename`` to the name it was
            /// written under, if the write succeeds.
            public static let withNameUpdating = Self(rawValue: 1 << 1)
        }

        /// What a wrapper is, and what it holds.
        private enum Node {
            /// A file: its contents, or where to read them when they are asked for.
            case regular(Data?, source: URL?)
            case directory([String: FileWrapper])
            case symbolicLink(URL)
        }

        private var node: Node

        /// The name this wrapper prefers, in a directory wrapper or when written.
        open var preferredFilename: String?

        /// The name this wrapper was last read from or written to, if any.
        open var filename: String?

        /// The attributes of the file: the keys of `FileAttributeKey`, as strings.
        /// Those read with the file; of these, a write applies the POSIX
        /// permissions and the modification date.
        open var fileAttributes: [String: Any] = [:]

        // MARK: Creating

        /// Creates a file wrapper from the node at `url`: a regular file, a
        /// directory with a wrapper for everything in it, or a symbolic link,
        /// which is not followed.
        ///
        /// - Parameters:
        ///   - url: The node to read.
        ///   - options: `.immediate` reads the contents of regular files now.
        public init(url: URL, options: ReadingOptions = []) throws {
            self.node = try Self.readNode(at: url, options: options)
            self.filename = url.lastPathComponent
            self.preferredFilename = url.lastPathComponent
            self.fileAttributes = Self.attributes(at: url)
        }

        /// Creates a directory wrapper holding `childrenByPreferredName`, each
        /// child taking its key as its preferred name.
        public init(directoryWithFileWrappers childrenByPreferredName: [String: FileWrapper]) {
            self.node = .directory(childrenByPreferredName)
            for (key, child) in childrenByPreferredName {
                child.preferredFilename = key
            }
        }

        /// Creates a regular-file wrapper with `contents`.
        public init(regularFileWithContents contents: Data) {
            self.node = .regular(contents, source: nil)
        }

        /// Creates a symbolic-link wrapper pointing at `url`.
        public init(symbolicLinkWithDestinationURL url: URL) {
            self.node = .symbolicLink(url)
        }

        // MARK: Querying

        /// Whether this is a directory wrapper.
        open var isDirectory: Bool {
            if case .directory = node { return true }
            return false
        }

        /// Whether this is a regular-file wrapper.
        open var isRegularFile: Bool {
            if case .regular = node { return true }
            return false
        }

        /// Whether this is a symbolic-link wrapper.
        open var isSymbolicLink: Bool {
            if case .symbolicLink = node { return true }
            return false
        }

        /// The contents of a regular-file wrapper; `nil` for another kind, or for a
        /// file that could not be read when they were asked for.
        open var regularFileContents: Data? {
            guard case .regular(let contents, let source) = node else { return nil }
            if let contents { return contents }
            guard let source, let read = try? Data(contentsOf: source) else { return nil }
            node = .regular(read, source: source)
            return read
        }

        /// The children of a directory wrapper, by key; `nil` for another kind.
        open var fileWrappers: [String: FileWrapper]? {
            guard case .directory(let children) = node else { return nil }
            return children
        }

        /// Where a symbolic-link wrapper points; `nil` for another kind.
        open var symbolicLinkDestinationURL: URL? {
            guard case .symbolicLink(let destination) = node else { return nil }
            return destination
        }

        /// The key `child` is held under in this directory wrapper, if it is.
        open func keyForChildFileWrapper(_ child: FileWrapper) -> String? {
            fileWrappers?.first { $0.value === child }?.key
        }

        // MARK: Children

        /// Adds `child` to this directory wrapper, under its preferred name, or
        /// under a key made from it if that is taken, and returns the key.
        /// Nothing happens to a wrapper of another kind, which answers the name.
        @discardableResult
        open func addFileWrapper(_ child: FileWrapper) -> String {
            let name = child.preferredFilename ?? "Untitled"
            guard case .directory(var children) = node else { return name }
            let key = Self.unusedKey(for: name, in: children)
            children[key] = child
            node = .directory(children)
            return key
        }

        /// Adds a regular file with `data` to this directory wrapper, and returns
        /// its key.
        @discardableResult
        open func addRegularFile(withContents data: Data, preferredFilename fileName: String) -> String {
            let child = FileWrapper(regularFileWithContents: data)
            child.preferredFilename = fileName
            return addFileWrapper(child)
        }

        /// Removes `child` from this directory wrapper.
        open func removeFileWrapper(_ child: FileWrapper) {
            guard case .directory(var children) = node, let key = keyForChildFileWrapper(child) else { return }
            children[key] = nil
            node = .directory(children)
        }

        // MARK: Reading and writing

        /// Whether this wrapper holds what the node at `url` holds.
        open func matchesContents(of url: URL) -> Bool {
            guard let other = try? FileWrapper(url: url) else { return false }
            return matches(other)
        }

        /// Reads this wrapper's contents again, from the node at `url`, which may
        /// be of another kind now.
        open func read(from url: URL, options: ReadingOptions = []) throws {
            node = try Self.readNode(at: url, options: options)
            filename = url.lastPathComponent
            fileAttributes = Self.attributes(at: url)
        }

        /// Writes this wrapper to `url`.
        ///
        /// - Parameters:
        ///   - url: Where to write it, in a folder that exists.
        ///   - options: See ``WritingOptions``.
        ///   - originalContentsURL: Where the contents were read from, which
        ///     lets Foundation's copy rather than write. Not used here: every
        ///     wrapper holds its contents or knows where they are.
        open func write(to url: URL, options: WritingOptions = [], originalContentsURL: URL?) throws {
            if options.contains(.atomic), Self.replacesAtomically {
                let temporary = url.deletingLastPathComponent()
                    .appendingPathComponent(Self.hiddenName(beside: url))
                do {
                    try writeNode(to: temporary)
                    try Self.replace(url, with: temporary)
                } catch {
                    try? FileManager.default.removeItem(at: temporary)
                    throw error
                }
            } else {
                try writeNode(to: url)
            }
            if options.contains(.withNameUpdating) { updateChildrenNames() }
        }

        // MARK: Private

        // WasmKit's `rename` measured 2026-11-10.
        /// Whether `.atomic` writes through a temporary and a replace, or in
        /// place. In place on WASI: `rename` over what is there answers "Not
        /// supported" under WasmKit, so the temporary could never take the old
        /// node's place, and a save wrote nothing (measured;
        /// `Data.writeAtomicallyWherePossible(to:)` says more).
        private static var replacesAtomically: Bool {
            #if canImport(WASILibc)
                false
            #else
                true
            #endif
        }

        /// A name of its own for a hidden file beside `url`, that begins with
        /// `url`'s so that a stray one can be told: with as much of it as leaves
        /// room in the 255 bytes a name may be on Linux.
        private static func hiddenName(beside url: URL) -> String {
            var kept = ""
            for character in url.lastPathComponent {
                guard kept.utf8.count + character.utf8.count <= 200 else { break }
                kept.append(character)
            }
            return ".\(kept).\(UUID().uuidString)"
        }

        /// Moves `replacement` to `url`, replacing whatever is there, so that
        /// `url` names the old node or the new one whole at every moment, and a
        /// failure leaves the old one where it was — unless putting it back
        /// fails too, in which case the thrown error names the hidden file it
        /// is under.
        ///
        /// `rename(2)` does that in one step for a file over a file (a save's
        /// usual case). Where it can't — a folder over a folder that holds
        /// anything, a node over one of another kind, or Windows, whose
        /// `rename` replaces nothing — the old node is moved aside first, and
        /// back again if the new one can't take its place. Never deleted first:
        /// a crash between a delete and the move left the document only in a
        /// hidden temporary, and a delete that failed partway through a package
        /// went unnoticed until the move then failed too.
        private static func replace(_ url: URL, with replacement: URL) throws {
            let aside = url.deletingLastPathComponent()
                .appendingPathComponent(Self.hiddenName(beside: url) + ".old")
            try PortableFileReplace.replace(url, with: replacement, aside: aside)
        }

        /// `name`, or if it is taken, the key Foundation's makes of it.
        private static func unusedKey(for name: String, in children: [String: FileWrapper]) -> String {
            PortableFileWrapperKeys.unusedKey(for: name, in: children)
        }

        /// The node at `url`, as this type holds one.
        private static func readNode(at url: URL, options: ReadingOptions) throws -> Node {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            switch attributes[.type] as? FileAttributeType {
            case .typeDirectory:
                let names = try FileManager.default.contentsOfDirectory(atPath: url.path)
                let children = try PortableFileWrapperKeys.dictionary(names: names) { name in
                    try FileWrapper(url: url.appendingPathComponent(name), options: options)
                }
                return .directory(children)
            case .typeSymbolicLink:
                let destination = try FileManager.default.destinationOfSymbolicLink(atPath: url.path)
                let resolved =
                    destination.hasPrefix("/")
                    ? URL(fileURLWithPath: destination)
                    : URL(fileURLWithPath: destination, relativeTo: url.deletingLastPathComponent()).standardizedFileURL
                return .symbolicLink(resolved)
            case .typeRegular:
                let contents = options.contains(.immediate) ? try Data(contentsOf: url) : nil
                return .regular(contents, source: url)
            default:
                // A pipe or a device: reading one may never end.
                throw CocoaError(.fileReadUnknown, userInfo: [NSFilePathErrorKey: url.path])
            }
        }

        /// The node's attributes at `url`, spelled as Foundation's are.
        private static func attributes(at url: URL) -> [String: Any] {
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return [:] }
            return Dictionary(uniqueKeysWithValues: attributes.map { ($0.key.rawValue, $0.value) })
        }

        /// Writes the node to `url`, with nothing atomic about it.
        private func writeNode(to url: URL) throws {
            switch node {
            case .regular(let contents, let source):
                let bytes: Data
                if let contents {
                    bytes = contents
                } else if let source {
                    bytes = try Data(contentsOf: source)
                    node = .regular(bytes, source: source)
                } else {
                    throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: url.path])
                }
                narrowNewFile(at: url)
                try bytes.write(to: url)
            case .directory(let children):
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
                for (key, child) in children {
                    try child.writeNode(to: url.appendingPathComponent(key))
                }
            case .symbolicLink(let destination):
                // `relativePath`, so that a relative destination stays relative.
                try FileManager.default.createSymbolicLink(
                    atPath: url.path, withDestinationPath: destination.relativePath)
                return  // A link's attributes would be its target's.
            }
            applyAttributes(to: url)
        }

        /// Makes the file at `url`, where there is none and this wrapper states
        /// its permissions, empty and with them, for its contents to be
        /// written into: made by the write of its contents, a private file's
        /// replacement was readable by everyone until its permissions were
        /// set. One its owner may not write is its owner's alone until then.
        private func narrowNewFile(at url: URL) {
            guard let mode = (fileAttributes[FileAttributeKey.posixPermissions.rawValue] as? NSNumber)?.intValue,
                !FileManager.default.fileExists(atPath: url.path),
                FileManager.default.createFile(atPath: url.path, contents: nil)
            else { return }
            let writable = mode & 0o200 != 0 ? mode : 0o600
            try? FileManager.default.setAttributes([.posixPermissions: writable], ofItemAtPath: url.path)
        }

        /// Applies what a write applies of ``fileAttributes``.
        private func applyAttributes(to url: URL) {
            var applied: [FileAttributeKey: Any] = [:]
            for key in [FileAttributeKey.posixPermissions, .modificationDate] {
                if let value = fileAttributes[key.rawValue] { applied[key] = value }
            }
            guard !applied.isEmpty else { return }
            try? FileManager.default.setAttributes(applied, ofItemAtPath: url.path)
        }

        /// Sets each descendant's ``filename`` to its key.
        private func updateChildrenNames() {
            guard case .directory(let children) = node else { return }
            for (key, child) in children {
                child.filename = key
                child.updateChildrenNames()
            }
        }

        /// Whether this wrapper and `other` hold the same.
        private func matches(_ other: FileWrapper) -> Bool {
            switch node {
            case .regular:
                return other.isRegularFile && regularFileContents == other.regularFileContents
            case .directory(let children):
                guard let others = other.fileWrappers, others.count == children.count else { return false }
                return children.allSatisfy { key, child in others[key].map(child.matches) ?? false }
            case .symbolicLink(let destination):
                return other.symbolicLinkDestinationURL?.relativePath == destination.relativePath
            }
        }
    }
#endif

/// The portable fallback for atomic file replacement when `rename(2)` cannot
/// replace `url` in one step (e.g. a package over a package, or Windows).
/// Compiled on all platforms so its put-back error path is tested on macOS too.
enum PortableFileReplace {
    /// Moves `replacement` to `url`, moving any existing node to `aside` first
    /// when `rename(2)` cannot replace in one step.
    ///
    /// If moving `replacement` into place fails, the existing node is moved
    /// back from `aside` and the original error is rethrown. If putting it back
    /// fails too, throws a `CocoaError(.fileWriteUnknown)` whose `userInfo`
    /// carries the original error (`NSUnderlyingErrorKey`), `aside.path`
    /// (`NSFilePathErrorKey`), and a `NSLocalizedDescriptionKey` naming
    /// `aside.lastPathComponent` so a document app can tell the user where
    /// their document now sits.
    static func replace(
        _ url: URL,
        with replacement: URL,
        aside: URL,
        tryRename: (String, String) -> Int32 = { from, to in unsafe rename(from, to) },
        exists: (String) -> Bool = { path in (try? FileManager.default.attributesOfItem(atPath: path)) != nil },
        move: (URL, URL) throws -> Void = { from, to in try FileManager.default.moveItem(at: from, to: to) },
        remove: (URL) throws -> Void = { item in try FileManager.default.removeItem(at: item) }
    ) throws {
        if tryRename(replacement.path, url.path) == 0 { return }
        // lstat's view: a dangling link is still something to move aside.
        guard exists(url.path) else {
            try move(replacement, url)
            return
        }
        try move(url, aside)
        do {
            try move(replacement, url)
        } catch {
            let replaceError = error
            do {
                try move(aside, url)
            } catch {
                throw CocoaError(
                    .fileWriteUnknown,
                    userInfo: [
                        NSFilePathErrorKey: aside.path,
                        NSUnderlyingErrorKey: replaceError,
                        NSLocalizedDescriptionKey:
                            "Could not replace \(url.lastPathComponent), and could not restore the original; "
                            + "your document is at \(aside.lastPathComponent) "
                            + "(\(replaceError.localizedDescription)).",
                    ])
            }
            throw replaceError
        }
        // Left behind, it is a stray hidden copy, not lost data.
        try? remove(aside)
    }
}

/// Key-uniquing for portable `FileWrapper` directory dictionaries, matching
/// Foundation's collision prefix. Compiled on all platforms so canonically
/// equivalent sibling names are tested on macOS too.
enum PortableFileWrapperKeys {
    /// `name`, or if it is taken in `children`, the key Foundation makes of it.
    static func unusedKey<Value>(for name: String, in children: [String: Value]) -> String {
        guard children[name] != nil else { return name }
        var count = 1
        while children["\(count)__#$!@%!#__\(name)"] != nil { count += 1 }
        return "\(count)__#$!@%!#__\(name)"
    }

    /// Inserts each `(name, load(name))` into a dictionary without overwriting
    /// canonically equivalent sibling keys.
    static func dictionary<Value>(
        names: [String], load: (String) throws -> Value
    ) rethrows -> [String: Value] {
        var children: [String: Value] = [:]
        for name in names {
            let key = unusedKey(for: name, in: children)
            children[key] = try load(name)
        }
        return children
    }
}
