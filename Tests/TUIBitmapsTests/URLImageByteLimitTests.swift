//  🖥️ TUI — A Terminal UI framework for Swift
//  URLImageByteLimitTests.swift
//
//  A download given a byte limit stops past it. `URLSession`'s completion
//  handler gathers the whole body before it sees any of it, and a request's
//  timeout is an idle timeout, so an address that streams without end (a
//  camera's MJPEG) or a file of gigabytes grew the process's memory until it
//  died.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIImage
@testable import TUITestSupport

// The server is a BSD socket (see `LocalHTTPServer`).
#if canImport(Darwin) || canImport(Glibc) || canImport(Musl)

    @Suite("URL image: byte limit")
    struct URLImageByteLimitTests {
        /// A hang-breaker, as `URLImageHTTPFailureTests.timeout` is.
        private static let timeout = LocalHTTPServer.requestTimeout

        /// How a load from `server` under `limit` fails, or `nil` if it succeeds.
        private func failure(from server: LocalHTTPServer, limit: Int?) async -> ImageLoadError? {
            defer { server.stop() }
            do {
                _ = try await PlatformImageLoader().loadImage(
                    fromURL: server.url(), timeout: Self.timeout, maxDownloadByteCount: limit)
                return nil
            } catch let error as ImageLoadError {
                return error
            } catch {
                Issue.record("not an ImageLoadError: \(error)")
                return nil
            }
        }

        @Test("A response declaring more than the limit is refused")
        func declaredLengthPastTheLimit() async throws {
            let server = try LocalHTTPServer(body: Data(count: 10_000))
            let error = await failure(from: server, limit: 1_000)
            guard case .downloadTooLarge(let byteCount, let limit)? = error else {
                Issue.record("expected a download too large, got \(String(describing: error))")
                return
            }
            #expect(byteCount == 10_000 && limit == 1_000)
        }

        /// Without the limit this load never ends: the server sends zeros until
        /// the client hangs up.
        @Test("A body without end is stopped past the limit")
        func endlessBodyStops() async throws {
            let server = try LocalHTTPServer(body: Data(), endless: true)
            let error = await failure(from: server, limit: 256 * 1_024)
            guard case .downloadTooLarge(let byteCount, let limit)? = error else {
                Issue.record("expected a download too large, got \(String(describing: error))")
                return
            }
            #expect(limit == 256 * 1_024)
            #expect(byteCount > limit, "the bytes received when it stopped: \(byteCount)")
        }

        @Test("A picture within the limit loads")
        func withinTheLimit() async throws {
            let fixture = try BitmapFixture(width: 2, height: 2)
            let bytes = try Data(contentsOf: URL(fileURLWithPath: fixture.path))
            let server = try LocalHTTPServer(body: bytes)
            let error = await failure(from: server, limit: bytes.count)
            #expect(error == nil, "\(String(describing: error))")
        }

        @Test("A failure status is still reported as one under a limit")
        func failureStatusUnderALimit() async throws {
            let server = try LocalHTTPServer(status: "404 Not Found", body: Data(count: 10_000))
            let error = await failure(from: server, limit: 1_000)
            guard case .downloadFailed(let reason)? = error else {
                Issue.record("expected a download failure, got \(String(describing: error))")
                return
            }
            #expect(reason.contains("HTTP 404"), "\(reason)")
        }
    }

#endif
