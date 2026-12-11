//  🖥️ TUI — A Terminal UI framework for Swift
//  RGBAImage+PNG.swift
//
//  Cross-platform PNG encoding for RGBAImage, used when copying raster images
//  over OSC 5522 rich clipboard (`image/png`). Uses the host's zlib when
//  present (`SystemZlib.compress`) and falls back to uncompressed RFC 1950
//  stored-DEFLATE blocks everywhere else (Windows, WebAssembly).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore

extension RGBAImage {
    /// Encodes the image as an 8-bit RGBA PNG (`image/png`).
    ///
    /// Uses `SystemZlib.compress` when the host provides `libz`, falling back
    /// to an uncompressed RFC 1950 stored-DEFLATE stream so PNG export works
    /// on every platform with no build-time library dependency. Returns empty
    /// data when the image has no pixels.
    package func pngData() -> Data {
        guard width > 0, height > 0, pixels.count == width * height else { return Data() }

        let rowBytes = 1 + width * 4
        let scanlines = unsafe [UInt8](unsafeUninitializedCapacity: height * rowBytes) { buffer, count in
            pixels.withUnsafeBufferPointer { source in
                for y in 0..<height {
                    let dstRow = y * rowBytes
                    unsafe buffer[dstRow] = 0  // Filter type 0 (None)
                    let srcRow = y * width
                    for x in 0..<width {
                        let pixel = unsafe source[srcRow + x]
                        let offset = dstRow + 1 + x * 4
                        unsafe buffer[offset] = pixel.r
                        unsafe buffer[offset + 1] = pixel.g
                        unsafe buffer[offset + 2] = pixel.b
                        unsafe buffer[offset + 3] = pixel.a
                    }
                }
            }
            count = height * rowBytes
        }

        let zlibPayload = SystemZlib.compress(scanlines) ?? Self.storedZlibStream(scanlines)

        // IHDR: 4-byte width, 4-byte height, 8 bpp, colour type 6 (RGBA),
        // compression 0, filter 0, interlace 0.
        var ihdr: [UInt8] = []
        ihdr.reserveCapacity(13)
        Self.appendBigEndian(UInt32(width), to: &ihdr)
        Self.appendBigEndian(UInt32(height), to: &ihdr)
        ihdr.append(contentsOf: [8, 6, 0, 0, 0])

        var png = Data()
        png.reserveCapacity(8 + 25 + 12 + zlibPayload.count + 12)
        png.append(contentsOf: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        Self.appendPNGChunk(type: (0x49, 0x48, 0x44, 0x52), data: ihdr, to: &png)       // IHDR
        Self.appendPNGChunk(type: (0x49, 0x44, 0x41, 0x54), data: zlibPayload, to: &png) // IDAT
        Self.appendPNGChunk(type: (0x49, 0x45, 0x4E, 0x44), data: [], to: &png)          // IEND
        return png
    }

    /// Wraps `bytes` in a valid RFC 1950 zlib stream using uncompressed
    /// stored-DEFLATE (`BTYPE = 00`) blocks and a trailing big-endian Adler-32
    /// checksum.
    ///
    /// Used automatically when ``SystemZlib`` has no host `libz` (e.g. Windows
    /// and WebAssembly) and exposed at `package` visibility so unit tests can
    /// verify the fallback on every platform.
    package static func storedZlibStream(_ bytes: [UInt8]) -> [UInt8] {
        let maxBlock = 65_535
        let blockCount = bytes.isEmpty ? 1 : (bytes.count + maxBlock - 1) / maxBlock
        var out: [UInt8] = []
        out.reserveCapacity(2 + blockCount * 5 + bytes.count + 4)

        // Zlib header: CMF = 0x78 (DEFLATE, 32K window), FLG = 0x01 (FCHECK makes
        // (0x78 * 256 + 0x01) % 31 == 0, no preset dictionary, fastest level).
        out.append(0x78)
        out.append(0x01)

        if bytes.isEmpty {
            out.append(contentsOf: [0x01, 0x00, 0x00, 0xFF, 0xFF])
        } else {
            var offset = 0
            while offset < bytes.count {
                let remaining = bytes.count - offset
                let length = min(remaining, maxBlock)
                let isFinal: UInt8 = (offset + length >= bytes.count) ? 0x01 : 0x00
                let len16 = UInt16(length)
                let nlen16 = ~len16
                out.append(isFinal)
                out.append(UInt8(len16 & 0xFF))
                out.append(UInt8(len16 >> 8))
                out.append(UInt8(nlen16 & 0xFF))
                out.append(UInt8(nlen16 >> 8))
                out.append(contentsOf: bytes[offset..<(offset + length)])
                offset += length
            }
        }

        appendBigEndian(adler32(bytes), to: &out)
        return out
    }

    /// Computes RFC 1950 Adler-32 over `bytes`.
    private static func adler32(_ bytes: [UInt8]) -> UInt32 {
        let mod: UInt32 = 65_521
        // Process up to NMAX (5552) bytes per reduction so UInt32 never overflows.
        let nmax = 5_552
        var s1: UInt32 = 1
        var s2: UInt32 = 0
        var offset = 0
        while offset < bytes.count {
            let chunkEnd = min(bytes.count, offset + nmax)
            for index in offset..<chunkEnd {
                s1 += UInt32(bytes[index])
                s2 += s1
            }
            s1 %= mod
            s2 %= mod
            offset = chunkEnd
        }
        return (s2 << 16) | s1
    }

    /// Cyclic redundancy check lookup table for PNG chunk framing.
    private static let crcTable: [UInt32] = (0..<256).map { index in
        var crc = UInt32(index)
        for _ in 0..<8 {
            crc = (crc & 1) != 0 ? (0xEDB88320 ^ (crc >> 1)) : (crc >> 1)
        }
        return crc
    }

    /// Appends one PNG chunk (`length`, `type`, `data`, `crc32(type + data)`).
    private static func appendPNGChunk(
        type: (UInt8, UInt8, UInt8, UInt8),
        data: [UInt8],
        to out: inout Data
    ) {
        let typeBytes = [type.0, type.1, type.2, type.3]
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in typeBytes {
            crc = crcTable[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
        }
        for byte in data {
            crc = crcTable[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
        }
        crc ^= 0xFFFF_FFFF

        var header: [UInt8] = []
        header.reserveCapacity(8)
        appendBigEndian(UInt32(data.count), to: &header)
        header.append(contentsOf: typeBytes)
        out.append(contentsOf: header)
        if !data.isEmpty { out.append(contentsOf: data) }
        var crcBytes: [UInt8] = []
        crcBytes.reserveCapacity(4)
        appendBigEndian(crc, to: &crcBytes)
        out.append(contentsOf: crcBytes)
    }

    /// Appends a big-endian 32-bit integer to `buffer`.
    private static func appendBigEndian(_ value: UInt32, to buffer: inout [UInt8]) {
        buffer.append(UInt8((value >> 24) & 0xFF))
        buffer.append(UInt8((value >> 16) & 0xFF))
        buffer.append(UInt8((value >> 8) & 0xFF))
        buffer.append(UInt8(value & 0xFF))
    }
}
