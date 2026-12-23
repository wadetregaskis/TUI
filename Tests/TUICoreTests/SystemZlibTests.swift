//  🖥️ TUI — A Terminal UI framework for Swift
//  SystemZlibTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#endif

/// The borrowed deflate against the same library's inflate.
///
/// Round-tripped rather than compared to a byte vector: deflate is
/// deterministic for one zlib, and the hosts CI runs on do not share one —
/// Fedora ships zlib-ng, macOS ships Apple's — so the bytes differ while every
/// one of them inflates to the input. The test borrows `uncompress` the same
/// way the framework borrows `compress2`, so it needs nothing the framework
/// does not.
@Suite("System zlib")
struct SystemZlibTests {

    /// `int uncompress(Bytef *dest, uLongf *destLen, const Bytef *source, uLong sourceLen)`.
    private typealias Uncompress = @convention(c) (
        UnsafeMutablePointer<UInt8>?, UnsafeMutablePointer<CUnsignedLong>?, UnsafePointer<UInt8>?, CUnsignedLong
    ) -> Int32

    private static func inflate(_ bytes: [UInt8], expecting count: Int) -> [UInt8]? {
        #if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
            for name in ["libz.so.1", "libz.1.dylib", "libz.dylib", "libz.so"] {
                guard let handle = unsafe dlopen(name, RTLD_NOW | RTLD_LOCAL), let symbol = unsafe dlsym(handle, "uncompress")
                else { continue }
                let uncompress = unsafe unsafeBitCast(symbol, to: Uncompress.self)
                var written = CUnsignedLong(count)
                var out = [UInt8](repeating: 0, count: count)
                let status = out.withUnsafeMutableBufferPointer { dest in
                    bytes.withUnsafeBufferPointer { source in
                        unsafe uncompress(dest.baseAddress, &written, source.baseAddress, CUnsignedLong(bytes.count))
                    }
                }
                return status == 0 && Int(written) == count ? out : nil
            }
        #endif
        return nil
    }

    #if canImport(WASILibc) || os(Windows)
        /// WASI has no `dlopen`, and Windows ships no zlib to borrow, so none is
        /// borrowed there, and the two tests that need one are left out below.
        @Test("On WebAssembly and Windows no zlib is borrowed, so nothing is compressed")
        func noZlibOnWASI() {
            #expect(!SystemZlib.isAvailable)
            #expect(SystemZlib.compress(Array(repeating: 7, count: 4096)) == nil)
        }
    #else
    @Test("Where a zlib was found, a deflated payload inflates back to the input")
    func roundTrip() throws {
        try #require(SystemZlib.isAvailable, "no libz on this host — nothing to test, and nothing is compressed")
        // A ramp, as a gradient transmits one: seventeen identical rows of
        // 320 pixels.
        var row: [UInt8] = []
        for x in 0..<320 {
            let red = UInt8(x * 255 / 319), green = UInt8(128 - x * 128 / 319), blue = UInt8(x % 7 * 36)
            row += [red, green, blue]
        }
        let input = Array(repeating: row, count: 17).flatMap { $0 }
        let deflated = try #require(SystemZlib.compress(input))
        #expect(deflated.count < input.count / 8, "17 identical rows: \(deflated.count) of \(input.count)")
        #expect(deflated.prefix(1) == [0x78], "RFC 1950: the CMF byte says deflate with a 32 K window")
        #expect(Self.inflate(deflated, expecting: input.count) == input)
    }

    #endif

    @Test("Nothing in is nothing out, not a stream of nothing")
    func emptyInputIsDeclined() {
        #expect(SystemZlib.compress([]) == nil)
    }

    #if !canImport(WASILibc) && !os(Windows)  // no zlib there: see `noZlibOnWASI`
    @Test("The effort is honoured: a thorough payload is no larger than a quick one, and both inflate back")
    func effortsAreDistinguishable() throws {
        try #require(SystemZlib.isAvailable)
        let input: [UInt8] = (0..<(1280 * 68)).map { (index: Int) -> UInt8 in UInt8((index / 68) % 251) }
        let quick = try #require(SystemZlib.compress(input, effort: .quick))
        let thorough = try #require(SystemZlib.compress(input))
        #expect(thorough.count <= quick.count)
        #expect(quick != thorough, "RFC 1950 has the second byte say which")
        #expect(Self.inflate(quick, expecting: input.count) == input)
        #expect(Self.inflate(thorough, expecting: input.count) == input)
    }
    #endif
}
