//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalImageStore+Recurring.swift
//
//  Bounded retention for tile strips that alternate between a small set of
//  pictures (shivering rows, pulsing hints, glowing tiles): once a strip is
//  seen to revisit a recent picture and its edit box is large enough that
//  rewriting cells beats resending pixels, its last few images are held in the
//  terminal so subsequent turns switch by placeholder cells alone.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

extension TerminalImageStore {
    /// How many recent digests are remembered per strip token to spot recurrence.
    static let recurringDigestWindow = 4

    /// Maximum unshown images retained in the terminal per recurring strip token.
    static let recurringHeldPerTokenLimit = 3

    /// Total uncompressed pixel bytes retained across all unshown recurring strip
    /// images, kept well below Ghostty's image store limit (~320 MB default).
    static let defaultRecurringRetainedByteLimit = 16 * 1024 * 1024

    /// Frames without a recurring hit before a token's unshown held images expire
    /// and the token returns to in-place edits (~1.5 s at 60 fps).
    static let defaultRecurringIdleFrameLimit = 90

    /// One unshown image retained in the terminal for a recurring strip token.
    struct HeldRecurringImage {
        let id: KittyGraphics.ImageID
        let bytes: Int
        var lastUsedFrame: Int
    }

    /// Per-token recurrence tracking: recent digests (no pixels) and any unshown
    /// images currently held in the terminal for this strip.
    struct RecurringStripState {
        var columns: Int
        var rows: Int
        /// Last ``TerminalImageStore/recurringDigestWindow`` exact full-strip
        /// digests (``TerminalImageStore/exactStripDigest(_:)``) this token
        /// moved away from (oldest first).
        var recentDigests: [UInt64] = []
        /// Exact digest of the strip's current pixels after an in-place edit,
        /// avoiding re-hashing `old` on the next frame's edit check.
        var lastExactDigest: UInt64?
        /// Whether this token is currently retaining prior images instead of
        /// overwriting them in place.
        var isRecurring = false
        /// Frame number when this token last changed or matched a recurring image.
        var lastActivityFrame: Int
        /// Frame number when this token last had a recurring match.
        var lastRecurredFrame: Int
        /// Unshown images currently held for this token, least-recently-used first.
        var held: [HeldRecurringImage] = []
    }

    /// Consolidated recurring-strip cache state stored on `TerminalImageStore`.
    struct RecurringStripCache {
        var states: [String: RecurringStripState] = [:]
        var retainedBytes = 0
        var retainedByteLimit = TerminalImageStore.defaultRecurringRetainedByteLimit
        var idleFrameLimit = TerminalImageStore.defaultRecurringIdleFrameLimit

        mutating func removeAll() {
            states.removeAll()
            retainedBytes = 0
        }
    }

    /// Synthetic holder key in `Image.holders` for images retained by `token`'s
    /// recurring cache.
    private static func recurringHolder(for token: String) -> String {
        "\(token)#recurring"
    }

    /// Whether switching the strip's placeholder cells is cheaper than sending
    /// `boxes` as an in-place pixel edit.
    ///
    /// Small changes (like a 6-cell blinking cursor on a 96×4 strip) are cheaper
    /// by in-place edit than rewriting every cell of the strip.
    static func isLargeRecurringEdit(
        boxes: [PixelBox], new: TileSignature, slot: Slot
    ) -> Bool {
        let stripPixels = new.width * new.height
        guard stripPixels > 0 else { return false }
        let editedPixels = boxes.reduce(0) { $0 + $1.width * $1.height }
        guard editedPixels * 4 >= stripPixels else { return false }
        let stripCells = slot.columns * slot.rows
        // At real terminal pixel densities (>= 64 raw bytes per cell), also
        // require the raw edit payload to exceed ~4× the cell-rewrite cost.
        if new.bytes.count >= stripCells * 64 {
            let editRawBytes = boxes.reduce(0) { $0 + $1.pixels.count }
            return editRawBytes > stripCells * 40
        }
        return true
    }

    /// Full-strip 64-bit digest over every byte of `bytes`, used for recurring-strip
    /// detection so sparse edits between `TileSignature`'s 256 sampled offsets cannot
    /// collide and falsely trigger whole-image recurring retention.
    static func exactStripDigest(_ bytes: [UInt8]) -> UInt64 {
        let prime1: UInt64 = 0x9E37_79B1_85EB_CA87
        let prime2: UInt64 = 0xC2B2_AE3D_27D4_EB4F
        let prime3: UInt64 = 0x1656_67B1_9E37_79F9
        var h0: UInt64 = UInt64(truncatingIfNeeded: bytes.count) &* prime1
        var h1: UInt64 = prime2
        var h2: UInt64 = prime3
        var h3: UInt64 = prime1 ^ prime2
        bytes.withUnsafeBytes { raw in
            let count = raw.count
            var offset = 0
            while offset + 32 <= count {
                let w0 = unsafe raw.loadUnaligned(fromByteOffset: offset, as: UInt64.self)
                let w1 = unsafe raw.loadUnaligned(fromByteOffset: offset + 8, as: UInt64.self)
                let w2 = unsafe raw.loadUnaligned(fromByteOffset: offset + 16, as: UInt64.self)
                let w3 = unsafe raw.loadUnaligned(fromByteOffset: offset + 24, as: UInt64.self)
                h0 = (h0 ^ (w0 &* prime2)) &* prime1
                h1 = (h1 ^ (w1 &* prime3)) &* prime2
                h2 = (h2 ^ (w2 &* prime1)) &* prime3
                h3 = (h3 ^ (w3 &* prime2)) &* prime1
                offset += 32
            }
            while offset + 8 <= count {
                let w = unsafe raw.loadUnaligned(fromByteOffset: offset, as: UInt64.self)
                h0 = (h0 ^ (w &* prime2)) &* prime1
                offset += 8
            }
            while offset < count {
                let b = UInt64(unsafe raw[offset])
                h1 = (h1 ^ (b &* prime3)) &* prime2
                offset += 1
            }
        }
        var h = h0 ^ (h1 << 7 | h1 >> 57) ^ (h2 << 19 | h2 >> 45) ^ (h3 << 31 | h3 >> 33)
        h ^= h >> 30
        h &*= 0xBF58_476D_1CE4_E5B9
        h ^= h >> 27
        h &*= 0x94D0_49BB_1331_11EB
        return h ^ (h >> 31)
    }

    /// Decides whether `token`'s transition from `old` to `new` should decline
    /// in-place editing so `old` can be retained in the terminal for recurring
    /// reuse. Uses ``exactStripDigest(_:)`` over every byte so sparse edits that
    /// miss `TileSignature`'s 256 sampled words never falsely match a prior frame.
    func shouldDeferEditToRecurring(
        token: String, old: TileSignature, new: TileSignature, slot: Slot, boxes: [PixelBox]
    ) -> Bool {
        guard !KittyGraphics.drawsPicturesBySixel, !KittyGraphics.drawsPicturesByClassicPlacement else {
            return false
        }
        if let existing = recurringCache.states[token],
            existing.columns != slot.columns || existing.rows != slot.rows
        {
            releaseRecurring(for: token)
        }
        var state = recurringCache.states[token]
            ?? RecurringStripState(
                columns: slot.columns, rows: slot.rows, lastActivityFrame: currentFrame, lastRecurredFrame: currentFrame)
        state.lastActivityFrame = currentFrame

        let oldDigest = state.lastExactDigest ?? Self.exactStripDigest(old.bytes)
        let newDigest = Self.exactStripDigest(new.bytes)
        let matchedRecent = state.recentDigests.contains(newDigest)
        let largeEnough = Self.isLargeRecurringEdit(boxes: boxes, new: new, slot: slot)

        recordRecentDigest(oldDigest, into: &state)

        if matchedRecent, largeEnough {
            state.isRecurring = true
            state.lastRecurredFrame = currentFrame
            state.lastExactDigest = nil
            recurringCache.states[token] = state
            return true
        }
        if state.isRecurring, largeEnough {
            state.lastExactDigest = nil
            recurringCache.states[token] = state
            return true
        }
        state.lastExactDigest = newDigest
        recurringCache.states[token] = state
        return false
    }

    /// Releases `token`'s previous image before a fresh transmission, retaining
    /// it in the recurring cache when `wanted` is a recurring tile strip.
    /// Returns the compression effort to use for the replacement transmission.
    func prepareFreshTransmit(
        token: String, wanted: AnyImageSignature, in slot: Slot
    ) -> SystemZlib.Effort {
        guard let previous = entries[token], images[previous] != nil else { return .thorough }
        if let tile = wanted.value as? TileSignature {
            handleFreshTileTransition(token: token, leaving: previous, to: tile, slot: slot)
        }
        letGo(of: previous, by: token)
        entries.removeValue(forKey: token)
        return .quick
    }

    /// Switches `token` to an already-resident shared image `id`, preserving
    /// recurring-strip state for tile strips.
    func switchToken(
        _ token: String, toShared id: KittyGraphics.ImageID, wanted: AnyImageSignature, in slot: Slot
    ) -> [String]? {
        if wanted.value is TileSignature {
            return switchTileToken(token, toShared: id, in: slot)
        }
        if entries[token] != id { release(token: token) }
        guard images[id] != nil else { return nil }
        images[id]?.holders.insert(token)
        entries[token] = id
        return images[id]?.cells
    }

    /// Called right before `token` leaves `previous` on the fresh-transmit path
    /// (both when edits are off and when edits were deferred to recurring mode).
    /// Retains `previous` in the terminal if `token` is recurring and `previous`
    /// fits within the per-token and total byte budgets.
    func handleFreshTileTransition(
        token: String, leaving previous: KittyGraphics.ImageID, to new: TileSignature, slot: Slot
    ) {
        guard !KittyGraphics.drawsPicturesBySixel, !KittyGraphics.drawsPicturesByClassicPlacement,
            let image = images[previous],
            let old = image.signature.value as? TileSignature
        else { return }

        if let existing = recurringCache.states[token],
            existing.columns != slot.columns || existing.rows != slot.rows
        {
            releaseRecurring(for: token)
        }
        // If edits were off, `shouldDeferEditToRecurring` didn't run: detect
        // recurrence here from the same recent digest window.
        if !KittyGraphics.editsPictures {
            var state = recurringCache.states[token]
                ?? RecurringStripState(
                    columns: slot.columns, rows: slot.rows,
                    lastActivityFrame: currentFrame, lastRecurredFrame: currentFrame)
            state.lastActivityFrame = currentFrame
            let oldDigest = state.lastExactDigest ?? Self.exactStripDigest(old.bytes)
            let newDigest = Self.exactStripDigest(new.bytes)
            if state.recentDigests.contains(newDigest) {
                state.isRecurring = true
                state.lastRecurredFrame = currentFrame
            }
            recordRecentDigest(oldDigest, into: &state)
            state.lastExactDigest = newDigest
            recurringCache.states[token] = state
        } else {
            // `candidateEdit` may have bypassed `shouldDeferEditToRecurring`
            // (e.g. shared holder), leaving `lastExactDigest` pointing at an
            // earlier image; clear it so the next edit hashes `new` afresh.
            recurringCache.states[token]?.lastExactDigest = nil
        }

        guard recurringCache.states[token]?.isRecurring == true,
            image.slot.columns == slot.columns, image.slot.rows == slot.rows
        else { return }
        holdRecurringImage(previous, bytes: old.bytes.count, for: token)
    }

    /// Switches `token` to a shared image `id` without discarding `token`'s
    /// recurring cache when `wanted` is a tile strip. If `id` was held in
    /// `token`'s recurring cache, promotes it back to active and retains
    /// `token`'s previous image if recurring.
    private func switchTileToken(
        _ token: String, toShared id: KittyGraphics.ImageID, in slot: Slot
    ) -> [String]? {
        guard images[id] != nil else { return nil }
        if let existing = recurringCache.states[token],
            existing.columns != slot.columns || existing.rows != slot.rows
        {
            releaseRecurring(for: token)
        }

        let previous = entries[token]
        // Claim `id` first so no eviction while holding `previous` can retire `id`.
        images[id]?.holders.insert(token)

        let holder = Self.recurringHolder(for: token)
        if var state = recurringCache.states[token], let heldIndex = state.held.firstIndex(where: { $0.id == id }) {
            let entry = state.held.remove(at: heldIndex)
            recurringCache.retainedBytes = max(0, recurringCache.retainedBytes - entry.bytes)
            state.isRecurring = true
            state.lastActivityFrame = currentFrame
            state.lastRecurredFrame = currentFrame
            recurringCache.states[token] = state
            letGo(of: id, by: holder)
        }

        if let previous, previous != id {
            recurringCache.states[token]?.lastExactDigest = nil
            if recurringCache.states[token]?.isRecurring == true,
                let prevImage = images[previous],
                prevImage.slot.columns == slot.columns, prevImage.slot.rows == slot.rows,
                let prevTile = prevImage.signature.value as? TileSignature
            {
                if var state = recurringCache.states[token] {
                    recordRecentDigest(Self.exactStripDigest(prevTile.bytes), into: &state)
                    state.lastActivityFrame = currentFrame
                    recurringCache.states[token] = state
                }
                holdRecurringImage(previous, bytes: prevTile.bytes.count, for: token)
            }
            letGo(of: previous, by: token)
        }

        entries[token] = id
        return images[id]?.cells
    }

    /// Releases all unshown recurring images held for `token` and clears its
    /// recurrence history.
    func releaseRecurring(for token: String) {
        guard let state = recurringCache.states.removeValue(forKey: token) else { return }
        let holder = Self.recurringHolder(for: token)
        for entry in state.held {
            recurringCache.retainedBytes = max(0, recurringCache.retainedBytes - entry.bytes)
            letGo(of: entry.id, by: holder)
        }
    }

    /// Expires unshown recurring images for tokens that have stopped recurring
    /// for more than ``recurringCache``'s `idleFrameLimit` frames, and prunes
    /// stale digest-only records so idle tokens return to in-place edits and
    /// free terminal memory.
    func expireRecurringStrips() {
        guard !recurringCache.states.isEmpty else { return }
        let idleLimit = recurringCache.idleFrameLimit
        let tokens = Array(recurringCache.states.keys)
        for token in tokens {
            guard var state = recurringCache.states[token] else { continue }
            if state.isRecurring, currentFrame - state.lastRecurredFrame > idleLimit {
                let holder = Self.recurringHolder(for: token)
                for entry in state.held {
                    recurringCache.retainedBytes = max(0, recurringCache.retainedBytes - entry.bytes)
                    letGo(of: entry.id, by: holder)
                }
                state.held.removeAll()
                state.isRecurring = false
                if currentFrame - state.lastActivityFrame > idleLimit {
                    recurringCache.states.removeValue(forKey: token)
                } else {
                    recurringCache.states[token] = state
                }
            } else if !state.isRecurring, state.held.isEmpty, currentFrame - state.lastActivityFrame > idleLimit {
                recurringCache.states.removeValue(forKey: token)
            }
        }
    }

    private func recordRecentDigest(_ digest: UInt64, into state: inout RecurringStripState) {
        if let idx = state.recentDigests.firstIndex(of: digest) {
            state.recentDigests.remove(at: idx)
        }
        state.recentDigests.append(digest)
        if state.recentDigests.count > Self.recurringDigestWindow {
            state.recentDigests.removeFirst(state.recentDigests.count - Self.recurringDigestWindow)
        }
    }

    private func holdRecurringImage(_ id: KittyGraphics.ImageID, bytes: Int, for token: String) {
        guard bytes > 0, bytes <= recurringCache.retainedByteLimit,
            images[id] != nil,
            var state = recurringCache.states[token]
        else { return }
        let holder = Self.recurringHolder(for: token)
        if let idx = state.held.firstIndex(where: { $0.id == id }) {
            state.held[idx].lastUsedFrame = currentFrame
            let entry = state.held.remove(at: idx)
            state.held.append(entry)
            recurringCache.states[token] = state
            return
        }
        while state.held.count >= Self.recurringHeldPerTokenLimit {
            let evicted = state.held.removeFirst()
            recurringCache.retainedBytes = max(0, recurringCache.retainedBytes - evicted.bytes)
            letGo(of: evicted.id, by: holder)
        }
        recurringCache.states[token] = state
        evictRecurringToFit(additionalBytes: bytes)
        guard var updated = recurringCache.states[token] else { return }
        images[id]?.holders.insert(holder)
        updated.held.append(HeldRecurringImage(id: id, bytes: bytes, lastUsedFrame: currentFrame))
        recurringCache.retainedBytes += bytes
        recurringCache.states[token] = updated
    }

    private func evictRecurringToFit(additionalBytes: Int) {
        while recurringCache.retainedBytes + additionalBytes > recurringCache.retainedByteLimit {
            var oldestToken: String?
            var oldestFrame = Int.max
            for (token, state) in recurringCache.states {
                guard let first = state.held.first else { continue }
                if first.lastUsedFrame < oldestFrame {
                    oldestFrame = first.lastUsedFrame
                    oldestToken = token
                }
            }
            guard let victimToken = oldestToken, var victimState = recurringCache.states[victimToken],
                !victimState.held.isEmpty
            else { break }
            let evicted = victimState.held.removeFirst()
            recurringCache.retainedBytes = max(0, recurringCache.retainedBytes - evicted.bytes)
            recurringCache.states[victimToken] = victimState
            letGo(of: evicted.id, by: Self.recurringHolder(for: victimToken))
        }
    }
}
