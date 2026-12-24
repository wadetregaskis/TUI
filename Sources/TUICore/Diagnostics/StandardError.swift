//  🖥️ TUI — A Terminal UI framework for Swift
//  StandardError.swift
//
//  The process's standard error, descriptor 2, written and redirected under
//  one lock, because Darwin's dup2 is not atomic for another thread's write.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Synchronization

// The 73% failure rate measured on 2026-11-10.
/// Standard error (descriptor 2), for the framework's own writes to it and for
/// whatever points it elsewhere for a while.
///
/// **Why a lock.** On Darwin `dup2(_, 2)` reserves descriptor 2 while it swaps
/// what the descriptor refers to, and a `write` to descriptor 2 from another
/// thread in that window fails with `EBADF`. It is not a rare window: with one
/// thread redirecting and another writing, 73% of 2,000,000 writes failed
/// (macOS 15). `FileHandle.write(_:)` raises on a failed write, so a
/// report written while `TUIImage` had stderr pointed at `/dev/null` for a Core
/// Graphics draw ended the process: "-[_NSStdIOFileHandle writeData:]: Bad file
/// descriptor", from `DepthLimit`'s report, in a parallel test run whose image
/// tests were redirecting stderr. Linux's `dup2` is atomic, but the lock costs
/// nothing there either: a write to stderr is a diagnostic, never on a frame's
/// path.
///
/// So whatever points descriptor 2 elsewhere, or back, does it under ``lock``,
/// and every write of the framework's own goes through ``write(_:)``, which
/// takes it. The lock is held for the swap, not for as long as the redirect
/// lasts: image draws, which decode the picture too, run side by side, and a
/// write meanwhile goes where standard error really is (``Redirect``).
/// Writes from elsewhere in the process (the Swift runtime, a system library)
/// cannot be made to wait, and go to `/dev/null` while an image is drawn.
///
/// Process-wide, as descriptor 2 is: the lock guards the descriptor table, and
/// what it holds says only how that stands (CLAUDE.md, No Singletons).
package enum StandardError {
    /// How descriptor 2 stands: whether it is pointed at `/dev/null` for now,
    /// and what it is put back to.
    package struct Redirect: Sendable {
        /// How many callers want descriptor 2 at `/dev/null` now. The first
        /// points it there, and the last puts it back.
        package var discards = 0

        /// What descriptor 2 is put back to, while it is at `/dev/null`: a
        /// duplicate of what it was. `-1` at any other time.
        package var setAside: Int32 = -1

        /// The descriptor that is standard error's own now: what to write to,
        /// to duplicate, or to point elsewhere for good. Pointing 2 itself
        /// elsewhere while it is at `/dev/null` would be undone at the end.
        package var descriptor: Int32 { setAside >= 0 ? setAside : 2 }
    }

    /// Held by whatever points descriptor 2 elsewhere, while it does, and by
    /// ``write(_:)``.
    package static let lock = Mutex(Redirect())

    /// Writes `text` to standard error, wherever descriptor 2 points for now.
    ///
    /// Where it can't be written (a full disk, a pipe nobody reads any more),
    /// it's dropped. `write(contentsOf:)` throws where `write(_:)` raises an
    /// Objective-C exception, which Swift can't catch, so it ended the app,
    /// often as it was quitting and had its state still to save.
    package static func write(_ text: String) {
        lock.withLock { redirect in
            let handle = FileHandle(fileDescriptor: redirect.descriptor, closeOnDealloc: false)
            try? handle.write(contentsOf: Data(text.utf8))
        }
    }
}
