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

    /// The file's bytes: the signature, `IHDR` (one-bit greyscale), one
    /// `IDAT` holding the whole zlib stream, and `IEND`.
    static func pngData(width: Int, height: Int) -> Data {
        var header = Data()
        appendBigEndian(UInt32(width), to: &header)
        appendBigEndian(UInt32(height), to: &header)
        // Bit depth 1, colour type 0 (greyscale), deflate, no filter, no interlace.
        header.append(contentsOf: [1, 0, 0, 0, 0])
        // Each row is its filter byte (0, none) and its pixels, eight a byte, all 0: black.
        let rawByteCount = height * (1 + (width + 7) / 8)
        var data = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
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
        let matches = (count - 1) / 258
        for _ in 0..<matches {
            bits.writeCode(0b1100_0101, length: 8)
            bits.writeCode(0, length: 5)
        }
        for _ in 0..<((count - 1) % 258) { bits.writeCode(0b0011_0000, length: 8) }
        bits.writeCode(0, length: 7)
        var stream = Data([0x78, 0x01])  // deflate, 32 KB window, no dictionary; 0x7801 is a multiple of 31
        stream.append(contentsOf: bits.bytes)
        // Adler-32 of zeros: the sum of bytes stays 1, the sum of sums is the count.
        appendBigEndian(UInt32(count % 65_521) << 16 | 1, to: &stream)
        return stream
    }

    private static func appendChunk(_ kind: String, _ body: Data, to data: inout Data) {
        appendBigEndian(UInt32(body.count), to: &data)
        let typed = Data(kind.utf8) + body
        data.append(typed)
        appendBigEndian(crc32(typed), to: &data)
    }

    private static func appendBigEndian(_ value: UInt32, to data: inout Data) {
        data.append(contentsOf: [UInt8(value >> 24), UInt8(value >> 16 & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)])
    }

    /// PNG's CRC-32 (ISO 3309), bit by bit: the chunks here are a few kilobytes.
    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = crc & 1 == 1 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1 }
        }
        return ~crc
    }

    /// Deflate's bit order: fields from their least significant bit, Huffman
    /// codes from their most significant.
    private struct BitWriter {
        var bytes: [UInt8] = []
        private var used = 0

        mutating func write(_ value: UInt32, count: Int) {
            for bit in 0..<count { append(value >> bit & 1) }
        }

        mutating func writeCode(_ code: UInt32, length: Int) {
            for bit in (0..<length).reversed() { append(code >> bit & 1) }
        }

        private mutating func append(_ bit: UInt32) {
            if used == 0 { bytes.append(0) }
            bytes[bytes.count - 1] |= UInt8(bit) << used
            used = (used + 1) % 8
        }
    }
}

#endif
