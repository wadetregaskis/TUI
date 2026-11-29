//  🖥️ TUI — A Terminal UI framework for Swift
//  PNGFixture.swift
//
//  A PNG that is small in bytes and large in pixels: a black picture of any
//  size, written by hand, for the tests of what a file's size in bytes does
//  NOT say about the cost of decoding it.
//
//  `BitmapFixture`'s BMP cannot be that: it is uncompressed, so its bytes are
//  its pixels. A PNG compresses, and a picture of one colour compresses to
//  almost nothing, which is what makes a 6000 × 6000 picture fit in a few tens
//  of kilobytes. Foundation has no deflate on every platform, so the stream is
//  written here: one-bit greyscale, all zero bytes, as a literal and then
//  back-references of 258 bytes at a distance of 1, in a fixed-Huffman block.
//
//  Created by Wade Tregaskis
//  License: MIT

// Built for tests only: a plain `swift build -c release` compiles this file empty (see TUITestSupport in Package.swift).
#if TUI_TEST_SUPPORT && canImport(Testing)

import Foundation

/// A black PNG of `width` × `height`, written to a temporary file that is
/// deleted when the returned handle goes away.
final class PNGFixture {
    /// Where the file is. Hand this to `Image(.file(_:))`.
    let path: String

    let width: Int
    let height: Int

    /// The file's size in bytes.
    let byteCount: Int

    init(width: Int, height: Int) throws {
        self.width = width
        self.height = height
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("tuikit-png-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("fixture.png")
        let data = Self.pngData(width: width, height: height)
        try data.write(to: file)
        path = file.path
        byteCount = data.count
        self.directory = directory
    }

    private let directory: URL

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    // The arithmetic below states its types and takes an operator or two a
    // step. `appendBigEndian`'s array of four shifted and masked bytes, left
    // to inference, ran past the type-check guard's solver budget
    // (`-solver-scope-threshold=2000`, 2026-11-29), and the other bit
    // twiddling is split the same way, since Linux's lanes can time out where
    // macOS does not. The bytes are unchanged.

    /// The file's bytes: the signature, `IHDR` (one-bit greyscale), one
    /// `IDAT` holding the whole zlib stream, and `IEND`.
    static func pngData(width: Int, height: Int) -> Data {
        var header = Data()
        appendBigEndian(UInt32(width), to: &header)
        appendBigEndian(UInt32(height), to: &header)
        // Bit depth 1, colour type 0 (greyscale), deflate, no filter, no interlace.
        let fields: [UInt8] = [1, 0, 0, 0, 0]
        header.append(contentsOf: fields)
        // Each row is its filter byte (0, none) and its pixels, eight a byte, all 0: black.
        let pixelBytesPerRow: Int = (width + 7) / 8
        let rawByteCount: Int = height * (1 + pixelBytesPerRow)
        let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        var data = Data(signature)
        appendChunk("IHDR", header, to: &data)
        appendChunk("IDAT", zlibStreamOfZeros(count: rawByteCount), to: &data)
        appendChunk("IEND", Data(), to: &data)
        return data
    }

    /// A zlib stream of `count` zero bytes (`count` at least 1).
    private static func zlibStreamOfZeros(count: Int) -> Data {
        var bits = BitWriter()
        bits.write(1, count: 1)  // BFINAL: the last block
        bits.write(1, count: 2)  // BTYPE 01: fixed Huffman codes
        // The fixed codes (RFC 1951, 3.2.6): literal 0 is 0b0011_0000 in 8
        // bits; length 258 is symbol 285, 0b1100_0101 in 8 bits with no extra
        // bits; distance 1 is code 0 in 5 bits; end of block is 256, 7 zero bits.
        bits.writeCode(0b0011_0000, length: 8)
        let zerosAfterTheFirst: Int = count - 1
        let matches: Int = zerosAfterTheFirst / 258
        for _ in 0..<matches {
            bits.writeCode(0b1100_0101, length: 8)
            bits.writeCode(0, length: 5)
        }
        let trailingLiterals: Int = zerosAfterTheFirst % 258
        for _ in 0..<trailingLiterals { bits.writeCode(0b0011_0000, length: 8) }
        bits.writeCode(0, length: 7)
        let zlibHeader: [UInt8] = [0x78, 0x01]  // deflate, 32 KB window, no dictionary; 0x7801 is a multiple of 31
        var stream = Data(zlibHeader)
        stream.append(contentsOf: bits.bytes)
        // Adler-32 of zeros: the sum of bytes stays 1, the sum of sums is the count.
        let sumOfSums = UInt32(count % 65_521)
        let adler: UInt32 = (sumOfSums << 16) | 1
        appendBigEndian(adler, to: &stream)
        return stream
    }

    private static func appendChunk(_ kind: String, _ body: Data, to data: inout Data) {
        appendBigEndian(UInt32(body.count), to: &data)
        var typed = Data(kind.utf8)
        typed.append(body)
        data.append(typed)
        appendBigEndian(crc32(typed), to: &data)
    }

    /// `value`'s four bytes, most significant first.
    private static func appendBigEndian(_ value: UInt32, to data: inout Data) {
        let shifts: [UInt32] = [24, 16, 8, 0]
        for shift in shifts {
            let shifted: UInt32 = value >> shift
            data.append(UInt8(truncatingIfNeeded: shifted))  // the low byte: what `& 0xFF` kept
        }
    }

    /// PNG's CRC-32 (ISO 3309), bit by bit: the chunks here are a few kilobytes.
    private static func crc32(_ data: Data) -> UInt32 {
        let polynomial: UInt32 = 0xEDB8_8320
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                let lowBit: UInt32 = crc & 1
                let shifted: UInt32 = crc >> 1
                crc = lowBit == 1 ? shifted ^ polynomial : shifted
            }
        }
        return ~crc
    }

    /// Deflate's bit order: fields from their least significant bit, Huffman
    /// codes from their most significant.
    private struct BitWriter {
        var bytes: [UInt8] = []
        private var used = 0

        mutating func write(_ value: UInt32, count: Int) {
            for shift in 0..<count { append(Self.bit(of: value, at: shift)) }
        }

        mutating func writeCode(_ code: UInt32, length: Int) {
            for shift in (0..<length).reversed() { append(Self.bit(of: code, at: shift)) }
        }

        /// The bit of `value` `shift` places up: 0 or 1.
        private static func bit(of value: UInt32, at shift: Int) -> UInt32 {
            let shifted: UInt32 = value >> UInt32(shift)
            return shifted & 1
        }

        private mutating func append(_ bit: UInt32) {
            if used == 0 { bytes.append(0) }
            let placed: UInt8 = UInt8(bit) << UInt8(used)
            let last: Int = bytes.count - 1
            bytes[last] |= placed
            let next: Int = used + 1
            used = next % 8
        }
    }
}

#endif
