//  🖥️ TUI — A Terminal UI framework for Swift
//  ImageLoader+Download.swift
//
//  What a URL image's download runs on: the bridge from a task's
//  cancellation to its `URLSessionDataTask`, and a download stopped past a
//  byte limit (`loadImage(fromURL:cache:timeout:maxPixelCount:maxDownloadByteCount:)`).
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

// MARK: - A Download With a Byte Limit

#if canImport(FoundationNetworking) || canImport(Darwin)

extension PlatformImageLoader {
    /// ``download(_:)``, stopped past `byteLimit` bytes
    /// (``CappedDownload``): on a session of its own, whose delegate sees the
    /// body as it arrives, where `URLSession.shared`'s completion handler sees
    /// it only once all of it has been gathered.
    static func download(_ request: URLRequest, byteLimit: Int) async throws -> Data {
        let handle = URLTaskHandle()
        let receiver = CappedDownload(request: request, byteLimit: byteLimit)
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                receiver.deliver(to: continuation)
                // The session holds its delegate until it is invalidated,
                // which the delegate does when the task completes.
                let session = URLSession(configuration: .default, delegate: receiver, delegateQueue: nil)
                handle.adopt(session.dataTask(with: request))
            }
        } onCancel: {
            handle.cancel()
        }
    }

    /// A download's body, gathered as it arrives and refused past a byte
    /// limit: the delegate of the session ``download(_:byteLimit:)`` makes for
    /// it.
    ///
    /// It looks at the response when the first bytes arrive rather than in
    /// `urlSession(_:dataTask:didReceive:completionHandler:)`, whose handler's
    /// type differs between Foundation and FoundationNetworking (a method that
    /// does not match is silently never called): a failure status first, as
    /// ``download(_:)`` reports it, then the length the response declares.
    private final class CappedDownload: NSObject, URLSessionDataDelegate, Sendable {
        private struct State {
            var data = Data()
            var continuation: CheckedContinuation<Data, any Error>?
        }

        private let request: URLRequest
        private let byteLimit: Int
        private let state = Mutex(State())

        init(request: URLRequest, byteLimit: Int) {
            self.request = request
            self.byteLimit = byteLimit
        }

        /// Where the outcome goes, once there is one.
        func deliver(to continuation: CheckedContinuation<Data, any Error>) {
            state.withLock { $0.continuation = continuation }
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            let refusal: ImageLoadError? = state.withLock { state in
                guard state.continuation != nil else { return nil }
                if state.data.isEmpty {
                    if let failure = PlatformImageLoader.httpFailure(of: dataTask.response, for: request) { return failure }
                    if let declared = dataTask.response?.expectedContentLength, declared > Int64(byteLimit) {
                        return .downloadTooLarge(byteCount: Int(clamping: declared), limit: byteLimit)
                    }
                }
                state.data.append(data)
                guard state.data.count > byteLimit else { return nil }
                return .downloadTooLarge(byteCount: state.data.count, limit: byteLimit)
            }
            guard let refusal else { return }
            finish(.failure(refusal))
            dataTask.cancel()
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
            session.finishTasksAndInvalidate()
            if let error {
                finish(.failure(error))
            } else if let failure = PlatformImageLoader.httpFailure(of: task.response, for: request) {
                finish(.failure(failure))
            } else {
                finish(.success(state.withLock { $0.data }))
            }
        }

        /// Resumes the caller with `outcome`, the first time only: a refused
        /// download completes again, cancelled.
        private func finish(_ outcome: Result<Data, any Error>) {
            let continuation = state.withLock { state in
                defer {
                    state.continuation = nil
                    state.data = Data()
                }
                return state.continuation
            }
            continuation?.resume(with: outcome)
        }
    }
}

#endif
