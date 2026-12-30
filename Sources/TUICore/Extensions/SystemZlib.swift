//  🖥️ TUI — A Terminal UI framework for Swift
//  SystemZlib.swift
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#endif

// MARK: - The system's zlib, if it has one

/// Deflate, borrowed from whatever `libz` the host already has — and nothing
/// at all where it has none.
///
/// ## Why borrowed and not carried
///
/// The Kitty graphics protocol takes a payload zlib-compressed (`o=z`), and a
/// gradient rendered as pixels is exactly the kind of payload that shrinks by
/// an order of magnitude under deflate: a 320×17 ramp is 16 KB raw and 1.1 KB
/// compressed, because its seventeen rows are the same row. A photograph gains
/// far less, but still gains. What the package will NOT do is carry a deflate
/// encoder — vendored, hand-rolled, or as a dependency — for a feature that
/// only ever saves bytes: the uncompressed path is correct everywhere, and an
/// encoder is a permanent maintenance charge against a saving that is real
/// only on the hosts that answer the compression probe.
///
/// So the encoder is the system's. Every macOS and every mainstream Linux has
/// a `libz`, it is one `dlopen` away, and the only two symbols this needs have
/// had the same signatures since 1995. Where the library is absent — or the
/// platform has no `dlopen` — ``isAvailable`` is `false` and every transmission
/// goes uncompressed, exactly as before. Nothing is assumed about the library
/// at build time, and nothing links against it.
///
/// ## What is deliberately not here
///
/// Only `compress2` and `compressBound` — a whole buffer in, a whole buffer
/// out. The streaming interface (`deflateInit_`/`deflate`/`deflateEnd`) needs
/// the library's `z_stream` layout, which differs by build, and a mismatch
/// there corrupts memory rather than failing. The one-shot call takes plain
/// pointers and lengths and is safe to call through a function pointer with
/// no header at all.
package enum SystemZlib {

    // zlib's own numbers. Measured 2026-12-23 on strips of fun's games at 193 x 66, up to 310 KB raw each: level 6 took
    // 0.20 to 0.68 ms a strip and level 3 0.06 to 0.30, for 0.9 to 2.1 KB and 1.1 to 3.6 KB. Level 1 is no quicker.
    /// How hard to try to make a payload small.
    package enum Effort: Int32 {
        /// Several times quicker, for a payload somewhat larger: for a picture
        /// that takes the place of the last frame's, and that the next frame's
        /// may take the place of.
        case quick = 3
        /// zlib's default, which on a smooth ramp compresses three times
        /// better than its quickest: for a picture sent once.
        case thorough = 6
    }

    /// Whether the host's zlib was found and both entry points resolved.
    package static var isAvailable: Bool { unsafe library != nil }

    /// `bytes`, deflated in the RFC 1950 (zlib) container the graphics
    /// protocol's `o=z` expects — or `nil` where there is no zlib, or the
    /// library refused.
    ///
    /// - Parameters:
    ///   - bytes: The raw payload.
    ///   - effort: How hard to try to make it small.
    package static func compress(_ bytes: [UInt8], effort: Effort = .thorough) -> [UInt8]? {
        bytes.withUnsafeBufferPointer { unsafe compress($0, effort: effort) }
    }

    /// Deflates a contiguous byte slice without copying it first.
    package static func compress(_ bytes: UnsafeBufferPointer<UInt8>, effort: Effort = .thorough) -> [UInt8]? {
        guard let library = unsafe library, !bytes.isEmpty, let base = bytes.baseAddress else { return nil }
        let bound = unsafe Int(library.bound(CUnsignedLong(bytes.count)))
        guard bound > 0 else { return nil }
        var written = CUnsignedLong(bound)
        let out = unsafe [UInt8](unsafeUninitializedCapacity: bound) { buffer, initialized in
            let status = unsafe library.compress(
                buffer.baseAddress, &written, base, CUnsignedLong(bytes.count), effort.rawValue)
            initialized = status == 0 ? Int(written) : 0
        }
        return out.isEmpty ? nil : out
    }

    // MARK: - Binding

    /// `int compress2(Bytef *dest, uLongf *destLen, const Bytef *source, uLong sourceLen, int level)`.
    private typealias Compress2 = @convention(c) (
        UnsafeMutablePointer<UInt8>?, UnsafeMutablePointer<CUnsignedLong>?,
        UnsafePointer<UInt8>?, CUnsignedLong, Int32
    ) -> Int32

    /// `uLong compressBound(uLong sourceLen)`.
    private typealias CompressBound = @convention(c) (CUnsignedLong) -> CUnsignedLong

    @unsafe private struct Library {
        let compress: Compress2
        let bound: CompressBound
    }

    /// Resolved once for the process. A missing library is a permanent fact
    /// about the host, and the handle is never closed: it is the system's own
    /// shared library, already mapped for everything else that uses it.
    private static let library: Library? = {
        #if canImport(Darwin) || canImport(Glibc) || canImport(Musl)
            // The soname first, then the bare name: Linux distributions ship
            // `libz.so.1` and only the development package adds `libz.so`;
            // macOS has both spellings of its dylib.
            let names = ["libz.so.1", "libz.1.dylib", "libz.dylib", "libz.so"]
            for name in names {
                guard let handle = unsafe dlopen(name, RTLD_NOW | RTLD_LOCAL) else { continue }
                guard let compress = unsafe dlsym(handle, "compress2"), let bound = unsafe dlsym(handle, "compressBound")
                else {
                    unsafe dlclose(handle)
                    continue
                }
                return unsafe Library(
                    compress: unsafeBitCast(compress, to: Compress2.self),
                    bound: unsafeBitCast(bound, to: CompressBound.self))
            }
            return nil
        #else
            // WebAssembly has no `dlopen`, and Windows ships no zlib: there is
            // nothing to borrow, and a transmission goes uncompressed.
            return nil
        #endif
    }()
}
