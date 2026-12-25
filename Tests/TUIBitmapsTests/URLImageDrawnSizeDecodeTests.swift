//  🖥️ TUI — A Terminal UI framework for Swift
//  URLImageDrawnSizeDecodeTests.swift
//
//  A URL's picture — both `file:` and downloaded over HTTP — is decoded at a
//  power-of-two fraction covering its drawn box, keeping its encoded bytes in
//  URLImageCache so growing the box re-decodes without hitting the network
//  again.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Synchronization
import Testing

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#endif

@testable import TUIApp
@testable import TUIBitmaps
@testable import TUICore
@testable import TUIFoundation
@testable import TUIImage
import TUIStyling
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("A URL's picture is decoded at the size it is drawn")
struct URLImageDrawnSizeDecodeTests {
    @discardableResult
    private func frame(
        _ view: some View, _ tui: TUIContext, cache: URLImageCache, width: Int, height: Int,
        maxPixelCount: Int? = nil
    ) -> [String] {
        var environment = EnvironmentValues()
        environment.focusManager = FocusManager()
        environment.applyRuntimeServices(from: tui)
        environment.urlImageCache = cache
        environment.imageCellAspect = 2.0
        environment.imageMaxPixelCount = maxPixelCount
        let context = RenderContext(
            availableWidth: width, availableHeight: height, environment: environment, tuiContext: tui)
        tui.lifecycle.beginRenderPass()
        tui.stateStorage.beginRenderPass()
        tui.renderCache.beginRenderPass()
        let buffer = renderToBuffer(view, context: context)
        tui.lifecycle.endRenderPass()
        tui.stateStorage.endRenderPass()
        tui.renderCache.removeInactive()
        return buffer.lines.map(\.stripped)
    }

    @Test("A file: URL decodes at the reduction covering its box")
    func fileURLDecodesReduced() throws {
        let fixture = try BitmapFixture(width: 256, height: 256, left: (220, 30, 30), right: (30, 30, 220))
        let fileURL = URL(fileURLWithPath: fixture.path).absoluteString
        let cache = URLImageCache()
        let tui = TUIContext()

        frame(
            Image(.url(fileURL)).imageCharacterSet(.ascii).imageSupersampling(1),
            tui, cache: cache, width: 20, height: 4)

        let reducedKey = try #require(PlatformImageLoader.cacheKey(forFile: fixture.path, reducedBy: 32))
        let wholeKey = try #require(PlatformImageLoader.cacheKey(forFile: fixture.path, reducedBy: 1))
        #expect(cache.get(reducedKey)?.width == 8)
        #expect(cache.get(wholeKey) == nil, "file: URL should not decode whole when drawn at 20×4")
        #expect(cache.byteCount == 8 * 8 * 4)
    }

    @Test("URLImageCache encoded bytes share byteLimit and LRU eviction with decoded images")
    func encodedBytesShareByteLimit() {
        let cache = URLImageCache(byteLimit: 100)
        let bytes = Data(repeating: 0xAB, count: 60)
        _ = cache.keepEncoded("https://example.invalid/a.jpg", data: bytes)
        #expect(cache.byteCount == 60)
        #expect(cache.encodedData("https://example.invalid/a.jpg") == bytes)

        // Adding a 64-byte image (4x4 RGBA) evicts the older 60-byte encoded entry.
        let image = RGBAImage(width: 4, height: 4, pixels: Array(repeating: RGBA(r: 0, g: 0, b: 0, a: 255), count: 16))
        cache.set("https://example.invalid/b.jpg", image: image)
        #expect(cache.encodedData("https://example.invalid/a.jpg") == nil)
        #expect(cache.byteCount == 64)
    }

    #if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
    @Test("A remote HTTP URL decodes reduced and re-decodes on box growth without re-downloading")
    func remoteURLDecodesReducedAndReusesEncodedBytes() async throws {
        let fixture = try BitmapFixture(width: 256, height: 256, left: (220, 30, 30), right: (30, 30, 220))
        let body = try Data(contentsOf: URL(fileURLWithPath: fixture.path))
        let server = try CountingImageServer(body: body, contentType: "image/bmp")
        defer { server.close() }

        let urlString = "http://127.0.0.1:\(server.port)/photo.bmp"
        let cache = URLImageCache()
        let tui = TUIContext()
        let view = Image(.url(urlString)).imageCharacterSet(.ascii).imageSupersampling(1)

        // First render into a small 20×4 box (8×4 cells at cellAspect 2.0) triggers
        // one download and a 1/32 decode (8×8 RGBA = 256 B vs 262,144 B whole).
        frame(view, tui, cache: cache, width: 20, height: 4)
        let smallKey = PlatformImageLoader.reducedKey(urlString, by: 32)
        await settle(until: { cache.get(smallKey) != nil })

        #expect(server.requestCount == 1, "downloaded once")
        #expect(cache.get(smallKey)?.width == 8)
        #expect(cache.get(urlString) == nil, "full 256×256 RGBA must not be cached for a 20×4 box")
        #expect(cache.encodedData(urlString)?.count == body.count)

        // Once the first load lands on the main actor, growing the box to 80×40
        // (80×40 cells -> 1/2 decode = 128×128 RGBA) triggers reloadAtNewSize,
        // re-decoding from cached encoded bytes with zero extra HTTP requests.
        let largerKey = PlatformImageLoader.reducedKey(urlString, by: 2)
        await settle(until: {
            self.frame(view, tui, cache: cache, width: 80, height: 40)
            return cache.get(largerKey) != nil
        })

        #expect(cache.get(largerKey)?.width == 128)
        #expect(server.requestCount == 1, "box growth must re-decode from cached bytes, not re-download")
    }

    @Test("imageMaxPixelCount still judges a remote URL by its full picture size")
    func remoteURLPixelLimitUsesFullSize() async throws {
        let fixture = try BitmapFixture(width: 256, height: 256, left: (220, 30, 30), right: (30, 30, 220))
        let body = try Data(contentsOf: URL(fileURLWithPath: fixture.path))
        let server = try CountingImageServer(body: body, contentType: "image/bmp")
        defer { server.close() }

        let url = try #require(URL(string: "http://127.0.0.1:\(server.port)/too-big.bmp"))
        let cache = URLImageCache()
        let tui = TUIContext()
        let view = AsyncImage(url: url) { phase in
            switch phase {
            case .failure: Text("REJECTED")
            case .success(let image): image.resizable().imageCharacterSet(.ascii).imageSupersampling(1)
            case .empty: Text("LOADING")
            }
        }

        // Full size is 65,536 px > 10,000 limit, even though reduced 8×8 would be 64 px.
        frame(view, tui, cache: cache, width: 20, height: 4, maxPixelCount: 10_000)
        var rendered: [String] = []
        await settle(until: {
            rendered = self.frame(view, tui, cache: cache, width: 20, height: 4, maxPixelCount: 10_000)
            return rendered.joined().contains("REJECTED")
        })
        let smallKey = PlatformImageLoader.reducedKey(url.absoluteString, by: 32)
        #expect(rendered.joined().contains("REJECTED"))
        #expect(cache.get(smallKey) == nil, "over-limit image must not be decoded or cached")
    }

    @Test("AsyncImage decodes a remote URL at the reduction covering its bounded box")
    func asyncImageDecodesRemoteURLReduced() async throws {
        let fixture = try BitmapFixture(width: 256, height: 256, left: (220, 30, 30), right: (30, 30, 220))
        let body = try Data(contentsOf: URL(fileURLWithPath: fixture.path))
        let server = try CountingImageServer(body: body, contentType: "image/bmp")
        defer { server.close() }

        let url = try #require(URL(string: "http://127.0.0.1:\(server.port)/async.bmp"))
        let cache = URLImageCache()
        let tui = TUIContext()
        let view = AsyncImage(url: url) { image in
            image.resizable()
        } placeholder: {
            Text("loading")
        }
        .imageCharacterSet(.ascii)
        .imageSupersampling(1)

        frame(view, tui, cache: cache, width: 20, height: 4)
        let smallKey = PlatformImageLoader.reducedKey(url.absoluteString, by: 32)
        await settle(until: { cache.get(smallKey) != nil })

        #expect(cache.get(smallKey)?.width == 8)
        #expect(cache.get(url.absoluteString) == nil)
        #expect(server.requestCount == 1)
    }
    #endif
}

#if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
/// Minimal loopback HTTP server that serves `body` and counts completed requests.
private final class CountingImageServer: Sendable {
    let port: UInt16
    private let listener: Int32
    private let count = Mutex(0)
    private let closed = Mutex(false)

    var requestCount: Int { count.withLock { $0 } }

    private static let ignoreSIGPIPE: Void = {
        signal(SIGPIPE, SIG_IGN)
    }()

    init(body: Data, contentType: String) throws {
        _ = Self.ignoreSIGPIPE
        #if canImport(Darwin)
            let streamType = SOCK_STREAM
        #else
            let streamType = Int32(SOCK_STREAM.rawValue)
        #endif
        let fd = socket(AF_INET, streamType, 0)
        guard fd >= 0 else { throw POSIXError(.EIO) }
        var yes: Int32 = 1
        unsafe setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr.s_addr = UInt32(0x7F00_0001).bigEndian
        #if canImport(Darwin)
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        #endif
        let bound = withUnsafePointer(to: &address) { ptr in
            unsafe ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                unsafe bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0, listen(fd, 8) == 0 else {
            Self.closeFD(fd)
            throw POSIXError(.EIO)
        }
        var assigned = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &assigned) { ptr in
            unsafe ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                unsafe getsockname(fd, $0, &length)
            }
        }
        self.listener = fd
        self.port = UInt16(bigEndian: assigned.sin_port)

        let header =
            "HTTP/1.1 200 OK\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        let response = Data(header.utf8) + body

        Task.detached { [self] in
            while !self.closed.withLock({ $0 }) {
                let client = accept(fd, nil, nil)
                if client < 0 { break }
                self.count.withLock { $0 += 1 }
                var scratch = [UInt8](repeating: 0, count: 1024)
                _ = unsafe read(client, &scratch, scratch.count)
                unsafe response.withUnsafeBytes { raw in
                    guard let base = raw.baseAddress else { return }
                    var sent = 0
                    while sent < raw.count {
                        let written = unsafe write(client, base.advanced(by: sent), raw.count - sent)
                        if written <= 0 { break }
                        sent += written
                    }
                }
                Self.closeFD(client)
            }
        }
    }

    private static func closeFD(_ fd: Int32) {
        #if canImport(Darwin)
            Darwin.close(fd)
        #elseif canImport(Glibc)
            Glibc.close(fd)
        #elseif canImport(Musl)
            Musl.close(fd)
        #endif
    }

    func close() {
        let already = closed.withLock { flag -> Bool in
            if flag { return true }
            flag = true
            return false
        }
        if !already {
            Self.closeFD(listener)
        }
    }
}
#endif
