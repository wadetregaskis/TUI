//  🖥️ TUI — A Terminal UI framework for Swift
//  FileBrowser+Folders.swift
//
//  The folders a file panel reads besides the one it shows: the list view's
//  outline branches, read as each is opened, and the column view's columns,
//  the folders on the way to the one shown.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

extension FileBrowser {
    /// Reads `folder` off the main actor, unless it has been read since the
    /// folder shown was last read again, and returns once it is read: as the
    /// outline opens a branch (its placeholder row asks), or the column view
    /// shows a column. A folder that cannot be read has no items, and why is
    /// kept beside them (``folderFailures``).
    ///
    /// The read is the folder's, not the asker's: one task of its own, which
    /// every ask while it lasts awaits, and which the asker's cancellation
    /// does not reach. Owned by the first asker, a read was thrown away when
    /// that asker was cancelled — a column that left — and the next ask,
    /// finding the folder "being read", went away too: a column selected,
    /// left and selected again drew "Loading…" until it was left once more.
    /// Starts reading `folder` unless it is already listed or being read in
    /// this generation, and returns the in-flight read task (`nil` when already
    /// listed or equal to ``directory``).
    @discardableResult
    func beginLoadingFolder(_ folder: URL) -> Task<Void, Never>? {
        let path = folder.panelStandardized.path
        guard cachedFolderBacking[path] == nil, path != directory.path else { return nil }
        // A read begun before the folder shown was read again is not this
        // generation's: it publishes nothing, so this ask reads afresh.
        if let reading = inFlightReads[path], reading.generation == generation, let read = reading.read {
            return read
        }
        let started = generation
        let number = folderReadsBegun
        folderReadsBegun &+= 1
        let clock = clock
        let timer = Task { @MainActor [weak self] in
            try? await clock.sleep(for: Self.loadingPlaceholderDelay)
            guard !Task.isCancelled, let self else { return }
            if self.inFlightReads[path]?.number == number {
                self.foldersShowingLoading.insert(path)
                self.attachBranches()
            }
        }
        let read = Task { [weak self] in if let self { await self.read(path, generation: started, number: number) } }
        inFlightReads[path] = InFlightRead(generation: started, number: number, read: read, timer: timer)
        return read
    }

    func loadFolder(_ folder: URL) async {
        await beginLoadingFolder(folder)?.value
    }

    /// Reads the folder at `path` for ``loadFolder(_:)``, and publishes it
    /// unless the folder shown has been read again since `generation`, or the
    /// read was cancelled.
    private func read(_ path: String, generation started: Int, number: Int) async {
        // Only this read's own bookkeeping: cancelled, and the folder asked
        // for again in the same generation, the entry is the new read's.
        defer {
            if let entry = inFlightReads[path], entry.number == number {
                inFlightReads.removeValue(forKey: path)
                entry.timer?.cancel()
                foldersShowingLoading.remove(path)
            }
        }
        let result = await DirectoryListing.load(URL(fileURLWithPath: path), rule: rule)
        // A cancelled read stops part-way and gives what it has, which kept,
        // would stand for the whole folder until it was read again.
        guard !Task.isCancelled, generation == started, path != directory.path else { return }
        // Named through the folder as it was asked for: a branch beneath a
        // link names its items through the link, as the listing names them.
        // A folder that cannot be read has no items, and the reason is kept
        // for its column, and so that opening it reads it again.
        let read = (try? result.get()) ?? []
        let failure: DirectoryListingFailure?
        if case .failure(let reason) = result { failure = reason } else { failure = nil }
        // Arranged as the panel says when it is published: a new order or
        // the hidden-files switch while it was arranged arranges it again,
        // since `arrangeFolders(as:)` may have run already without it.
        var arranged: (rows: [FileEntry], rowIndex: [URL: Int], hiddenCount: Int)
        var hidden: Bool
        var order: [KeyPathComparator<FileEntry>]
        repeat {
            (hidden, order) = (showsHiddenFiles, sortOrder)
            arranged = await Self.arrange(read, showsHiddenFiles: hidden, sortOrder: order)
            guard !Task.isCancelled, generation == started else { return }
        } while showsHiddenFiles != hidden || sortOrder != order
        cachedFolderBacking[path] = CachedFolderBacking(
            entries: read,
            rowIndex: arranged.rowIndex,
            arrangement: Arrangement(showsHiddenFiles: hidden, sortOrder: order))
        folderFailures[path] = failure
        folderRows[path] = arranged.rows
        attachBranches()
    }

    /// The folders read, arranged again as `key` says: after the folder shown
    /// is, for a new order or the hidden-files switch, and whether any was, to
    /// be attached again as branches. Only those arranged
    /// otherwise (``CachedFolderBacking/arrangement``): opening a folder changes
    /// no other folder's order, and sorted again, a kept parent of 50,000 items
    /// held the folder opened blank for a second (release).
    ///
    /// A folder read while they are arranged is arranged too, as the rest
    /// are. The rows were replaced by those of the folders there were when
    /// this began, which dropped such a folder's rows while its listing
    /// stayed — so nothing read it again, and its column drew "Loading…".
    func arrangeFolders(as key: RefreshKey) async -> Bool {
        let arrangement = key.arrangement
        var pending = cachedFolderBacking.compactMap { path, backing in
            backing.arrangement == arrangement ? nil : (path: path, entries: backing.entries)
        }
        let any = !pending.isEmpty
        while !pending.isEmpty {
            var arranged: [String: (rows: [FileEntry], rowIndex: [URL: Int], hiddenCount: Int)] = [:]
            for (path, read) in pending {
                arranged[path] =
                    await Self.arrange(read, showsHiddenFiles: key.showsHiddenFiles, sortOrder: key.sortOrder)
            }
            guard !Task.isCancelled, refreshKey == key else { return false }
            for (path, result) in arranged {
                folderRows[path] = result.rows
                // Extract before mutating so dictionary/array storage keeps refcount 1 (no CoW copy).
                if var backing = cachedFolderBacking.removeValue(forKey: path) {
                    backing.rowIndex = result.rowIndex
                    backing.arrangement = arrangement
                    cachedFolderBacking[path] = backing
                }
            }
            pending = cachedFolderBacking.compactMap { path, backing in
                backing.arrangement == arrangement ? nil : (path: path, entries: backing.entries)
            }
        }
        return any
    }

    /// Attaches the read folders to `rows` all the way down, as the
    /// outline's branches.
    func branches(for rows: [FileEntry]) -> [FileEntry] {
        guard !folderRows.isEmpty || !foldersShowingLoading.isEmpty else { return rows }
        let read = Set((Array(folderRows.keys) + foldersShowingLoading).map { path in
            String(path[(path.lastIndex(of: "/").map(path.index(after:)) ?? path.startIndex)...])
        })
        var updated = rows
        for index in updated.indices where updated[index].expandsInPlace {
            updated[index].children = branch(of: updated[index], read: read)
        }
        return updated
    }

    /// Puts each folder read under its row, all the way down, as the
    /// outline's branches: a folder not read yet keeps its placeholder once delay elapses.
    func attachBranches() {
        rows = branches(for: rows)
    }

    /// The rows beneath `folder` in the outline: its items, each folder among
    /// them with its own, or a placeholder where it is not read yet once the
    /// loading delay has elapsed. Recursion goes only as deep as folders have
    /// been read, so a link that leads back up ends where the reading did.
    ///
    /// `read` is the names of the folders read or being read, and a folder of
    /// another name is not looked for. Its path would have to be standardised
    /// to be, as theirs are, and every folder listed was, twice, each time
    /// one was opened. Standardizing never changes a listed folder's name: it
    /// takes `.` and `..` out, and `/private` off the front.
    private func branch(of folder: FileEntry, read: Set<String>) -> [FileEntry] {
        guard read.contains(folder.name) else { return [] }
        var path = folder.url.path
        if folderRows[path] == nil, !foldersShowingLoading.contains(path) { path = folder.url.panelStandardized.path }
        guard let items = folderRows[path] else {
            if foldersShowingLoading.contains(path) {
                // Indexed, so the selection finds it dimmed and refuses it.
                let placeholder = FileEntry.placeholder(in: folder.url)
                placeholderIndex[placeholder.url] = placeholder
                return [placeholder]
            }
            return []
        }
        return items.map { item in
            guard item.expandsInPlace else { return item }
            var folder = item
            folder.children = branch(of: item, read: read)
            return folder
        }
    }

    /// The row of `url` among the folders read besides the one shown: found
    /// in its own folder's index, by the folder its URL names.
    func folderEntry(for url: URL) -> FileEntry? {
        if let placeholder = placeholderIndex[url] { return placeholder }
        // A row's URL is its folder's, as read, and its name
        // (`DirectoryListing`), so the folder it names is the one whose path
        // keys it; the standardized spelling, the one the paths are kept
        // under, where that differs.
        let folder = url.deletingLastPathComponent()
        if let entry = keptEntry(for: url, in: folder.path) { return entry }
        let standardized = folder.panelStandardized.path
        return standardized == folder.path ? nil : keptEntry(for: url, in: standardized)
    }

    /// The row of `url` in the folder read at `path`.
    private func keptEntry(for url: URL, in path: String) -> FileEntry? {
        guard let place = cachedFolderBacking[path]?.rowIndex[url], let rows = folderRows[path],
            rows.indices.contains(place)
        else {
            return nil
        }
        return rows[place]
    }

    /// Before the folder shown becomes `folder`: the folder shown joins the
    /// folders read, and only those on the way to `folder` are kept — the
    /// folders above it, and those inside it, which the column view shows as
    /// the way back down after going up. Dropped, the folder come from was
    /// read again for its column, which drew "Loading…" until then.
    ///
    /// The folder shown joins them only as read in this generation: read
    /// before a ``reload()`` — New Folder reloads, then opens the folder it
    /// made — its listing is out of date, and kept, it was what going back
    /// showed, without the new folder.
    func keepFolders(onTheWayTo folder: URL) {
        if state == .loaded, let listed, listed.directory.path == directory.path, listed.generation == generation {
            cachedFolderBacking[directory.path] = CachedFolderBacking(
                entries: listed.entries, rowIndex: rowIndex, arrangement: rowsArrangement)
            folderRows[directory.path] = rows
        }
        let target = folder.panelStandardized.path
        evictFolders { path in
            FolderPath.equals(path, target) || path == "/"
                || FolderPath.isInside(target, folder: path) || FolderPath.isInside(path, folder: target)
        }
    }

    /// Drops cached folders and cancels in-flight reads for every path where
    /// `shouldKeep` returns `false`.
    func evictFolders(where shouldKeep: (String) -> Bool) {
        cachedFolderBacking = cachedFolderBacking.filter { shouldKeep($0.key) }
        folderFailures = folderFailures.filter { shouldKeep($0.key) }
        folderRows = folderRows.filter { shouldKeep($0.key) }
        placeholderIndex = placeholderIndex.filter { shouldKeep($0.value.placeholderFolder.panelStandardized.path) }
        for (path, entry) in inFlightReads where !shouldKeep(path) {
            entry.timer?.cancel()
            entry.read?.cancel()
            inFlightReads.removeValue(forKey: path)
            foldersShowingLoading.remove(path)
        }
    }

    /// Forgets every folder read but the one shown: they are read again as
    /// they are asked for.
    func forgetFolders() {
        evictFolders { _ in false }
    }
}
