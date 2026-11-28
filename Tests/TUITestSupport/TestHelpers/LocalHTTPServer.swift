//  🖥️ TUI — A Terminal UI framework for Swift
//  LocalHTTPServer.swift
//
//  A small HTTP server on the loopback address, for the tests of a real URL
//  load: what the status line does to it, and two loads of one URL at once.
//
//  Created by Wade Tregaskis
//  License: MIT

// Built for tests only: a plain `swift build -c release` compiles this file empty (see TUITestSupport in Package.swift).
#if TUI_TEST_SUPPORT && canImport(Testing)

// A BSD socket, so it needs a POSIX libc, as the tarpit in URLImageDownloadTests
// does. WebAssembly has none, and Windows spells it differently.
#if canImport(Darwin) || canImport(Glibc) || canImport(Musl)

import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#endif

/// Serves one response to any request on `127.0.0.1`, each on a connection of
/// its own, closed after it.
///
/// `holdUntil` keeps every response back until that many requests have
/// arrived, so that two loads of one URL are both in flight, and both land
/// about together: what a page loading one picture twice does on a fast
/// network, without waiting on one. `Int.max` keeps them back until
/// ``answerHeld()``, for a test that says itself when every load has asked.
final class LocalHTTPServer: @unchecked Sendable {
    let port: UInt16

    private let listener: Int32
    private let status: String
    private let body: Data
    private let endless: Bool
    private var holdUntil: Int
    private let lock = NSCondition()
    private var requests = 0

    /// The request timeout a load from this server runs with: a day, which is
    /// no bound at all on a test's run, so that what a test waits on is the
    /// load's progress and never the wall clock.
    ///
    /// A request timeout is wall-clock time, and it runs on while the test that
    /// asked is not being served. In a full parallel run thousands of
    /// `@MainActor` tests share one main actor, and a single `Task.yield()` of
    /// one has come back after **381 s** (gate 85, 2026-11-24, in a group 465 s
    /// long): past the 300 s these tests used before, so a request the server
    /// held for the rest of a test's loads to join timed out while the test was
    /// queued, and every view drew its placeholder. Nothing here needs the
    /// timeout to end a wait: a held request is let go by ``answerHeld()``, at
    /// the latest by ``stop()``, and the test's own waits are hang-breakers
    /// (`settle(until:)`).
    static let requestTimeout: TimeInterval = 86_400

    /// The requests that have arrived so far.
    var requestCount: Int { lock.withLock { requests } }

    /// One server's URL: any path answers the same.
    func url(_ path: String = "/picture") -> String { "http://127.0.0.1:\(port)\(path)" }

    /// SIGPIPE's default action kills the process, and a client that hung up
    /// makes the server's next write raise it. An app gets this from
    /// `SignalManager.install`; a test bundle installs nothing.
    private static let ignoreSIGPIPE: Void = { signal(SIGPIPE, SIG_IGN) }()

    /// - Parameters:
    ///   - status: The status line after the protocol, such as `200 OK`.
    ///   - body: What every request is answered with.
    ///   - holdUntil: How many requests must arrive before any is answered.
    ///   - endless: Whether the body goes on after `body`, in zeros, until the
    ///     client hangs up, with no `Content-Length`: a camera's stream, or a
    ///     file larger than anything a test would send.
    init(status: String = "200 OK", body: Data, holdUntil: Int = 0, endless: Bool = false) throws {
        _ = Self.ignoreSIGPIPE
        self.status = status
        self.body = body
        self.endless = endless
        self.holdUntil = holdUntil

        #if canImport(Darwin)
            let streamType = SOCK_STREAM
        #else
            let streamType = Int32(SOCK_STREAM.rawValue)
        #endif
        let fd = socket(AF_INET, streamType, 0)
        guard fd >= 0 else { throw SetupError.failed("socket") }

        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0  // any free port
        address.sin_addr.s_addr = UInt32(0x7F00_0001).bigEndian  // 127.0.0.1
        #if canImport(Darwin)
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        #endif
        let bound = withUnsafePointer(to: &address) { pointer in
            unsafe pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                unsafe bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0, listen(fd, 16) == 0 else {
            close(fd)
            throw SetupError.failed("bind/listen")
        }

        var assigned = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let named = withUnsafeMutablePointer(to: &assigned) { pointer in
            unsafe pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                unsafe getsockname(fd, $0, &length)
            }
        }
        guard named == 0 else {
            close(fd)
            throw SetupError.failed("getsockname")
        }

        listener = fd
        port = UInt16(bigEndian: assigned.sin_port)
        let thread = Thread { [self] in acceptConnections() }
        thread.start()
    }

    enum SetupError: Error { case failed(String) }

    /// Answers every request held back, and every one from now on, at once.
    func answerHeld() {
        lock.withLock {
            holdUntil = 0
            lock.broadcast()
        }
    }

    /// Stops listening, and answers every request still held, so that no load
    /// of a test that gave up waits out ``requestTimeout``. The accept loop ends
    /// when its `accept` fails.
    func stop() {
        answerHeld()
        // `shutdown` wakes an `accept` blocked on another thread, which a
        // `close` alone does not on Linux.
        #if canImport(Darwin)
            shutdown(listener, SHUT_RDWR)
        #else
            shutdown(listener, Int32(SHUT_RDWR))
        #endif
        close(listener)
    }

    private func acceptConnections() {
        while true {
            let connection = accept(listener, nil, nil)
            guard connection >= 0 else { return }
            Thread { [self] in serve(connection) }.start()
        }
    }

    private func serve(_ connection: Int32) {
        defer { close(connection) }
        // The request itself does not matter, only that all of it has arrived,
        // so that closing does not reset the connection under it.
        var received = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while !received.contains(Data("\r\n\r\n".utf8)) {
            let count = unsafe read(connection, &buffer, buffer.count)
            guard count > 0 else { return }
            received.append(contentsOf: buffer[0..<count])
        }
        lock.withLock {
            requests += 1
            lock.broadcast()
            while requests < holdUntil { lock.wait() }
        }
        let length = endless ? "" : "Content-Length: \(body.count)\r\n"
        var response = Data("HTTP/1.1 \(status)\r\n\(length)Connection: close\r\n\r\n".utf8)
        response.append(body)
        guard send(response, on: connection), endless else { return }
        let zeros = Data(count: 64 * 1_024)
        while send(zeros, on: connection) {}
    }

    /// Writes all of `data`: `false` once the client has hung up.
    private func send(_ data: Data, on connection: Int32) -> Bool {
        unsafe data.withUnsafeBytes { bytes in
            var sent = 0
            while sent < bytes.count {
                let count = unsafe write(connection, bytes.baseAddress! + sent, bytes.count - sent)
                guard count > 0 else { return false }
                sent += count
            }
            return true
        }
    }
}

#endif

#endif
