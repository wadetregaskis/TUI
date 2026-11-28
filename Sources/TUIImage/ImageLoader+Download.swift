//  🖥️ TUI — A Terminal UI framework for Swift
//  ImageLoader+Download.swift
//
//  What a URL image's download runs on: the bridge from a task's
//  cancellation to its `URLSessionDataTask`.
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import Synchronization

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

// MARK: - Cancellation Bridge

#if canImport(FoundationNetworking) || canImport(Darwin)

/// Carries a `URLSessionDataTask` from the body of a
/// `withTaskCancellationHandler` to its cancellation handler.
///
/// The handler can run at any time, including *before* the body has created
/// the task (cancellation that lands in that window would otherwise be lost,
/// leaving the continuation to wait out the request's full timeout). Ordering
/// is therefore settled under the lock: whichever arrives second acts.
final class URLTaskHandle: Sendable {
    private struct State {
        var task: URLSessionDataTask?
        var isCancelled = false
    }

    private let state = Mutex(State())

    /// Takes ownership of the task and starts it.
    func adopt(_ task: URLSessionDataTask) {
        let cancelledFirst = state.withLock { state in
            if !state.isCancelled { state.task = task }
            return state.isCancelled
        }

        // Resume unconditionally, even when already cancelled: only a task
        // that has been started is guaranteed to deliver its completion
        // handler, and that handler is what resumes the continuation.
        task.resume()
        if cancelledFirst { task.cancel() }
    }

    func cancel() {
        let started = state.withLock { state in
            let started = state.task
            state.isCancelled = true
            state.task = nil
            return started
        }

        started?.cancel()
    }
}
#endif
