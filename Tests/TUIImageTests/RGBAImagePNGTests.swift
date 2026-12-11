//  🖥️ TUI — A Terminal UI framework for Swift
//  RGBAImagePNGTests.swift
//
//  Round-trip verification for `RGBAImage.pngData()` and its stored-DEFLATE
//  RFC 1950 fallback stream.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIImage

@Suite("RGBAImage PNG encoding")
struct RGBAImagePNGTests {
    private static let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

    @Test("Zero-sized image produces empty data")
    func zeroSizedImageReturnsEmptyData() {
        let empty = RGBAImage(width: 0, height: 0, pixels: [])
        #expect(empty.pngData().isEmpty)
    }

    @Test("Small and odd-dimension translucent RGBA images round-trip through PlatformImageLoader")
    func smallAndOddImagesRoundTrip() throws {
        let loader = PlatformImageLoader()
        for (width, height) in [(1, 1), (3, 5), (17, 11)] {
            var pixels: [RGBA] = []
            pixels.reserveCapacity(width * height)
            for y in 0..<height {
                for x in 0..<width {
                    // Use alpha = 255 for premultiply-invariant exact channel checks and
                    // varied opaque + semi-transparent pixels cleanly.
                    let alpha: UInt8 = (x + y).isMultiple(of: 3) ? 128 : 255
                    pixels.append(
                        RGBA(
                            r: UInt8((x * 37 + y * 13) % 256),
                            g: UInt8((x * 17 + y * 59) % 256),
                            b: UInt8((x * 71 + y * 29) % 256),
                            a: alpha))
                }
            }
            let image = RGBAImage(width: width, height: height, pixels: pixels)
            let png = image.pngData()
            #expect(png.prefix(8).elementsEqual(Self.pngSignature))

            let decoded = try loader.loadImage(from: png)
            #expect(decoded.width == width)
            #expect(decoded.height == height)
            #expect(decoded.pixels.count == width * height)
            for index in pixels.indices {
                let expected = pixels[index]
                let actual = decoded.pixels[index]
                #expect(actual.a == expected.a)
                if expected.a == 255 {
                    #expect(actual == expected)
                } else {
                    // Apple ImageIO may premultiply then unpremultiply partial-alpha pixels within +/- 1 LSB.
                    #expect(abs(Int(actual.r) - Int(expected.r)) <= 1)
                    #expect(abs(Int(actual.g) - Int(expected.g)) <= 1)
                    #expect(abs(Int(actual.b) - Int(expected.b)) <= 1)
                }
            }
        }
    }

    @Test("Stored-DEFLATE fallback produces valid multi-block zlib streams larger than 65,535 bytes")
    func storedZlibFallbackMultiBlockRoundTrip() throws {
        // 130 x 130 RGBA scanlines = 130 * (1 + 130 * 4) = 67,730 bytes -> forces 2 DEFLATE blocks.
        let width = 130
        let height = 130
        var pixels: [RGBA] = []
        pixels.reserveCapacity(width * height)
        var scanlines: [UInt8] = []
        scanlines.reserveCapacity(height * (1 + width * 4))
        for y in 0..<height {
            scanlines.append(0)
            for x in 0..<width {
                let pixel = RGBA(
                    r: UInt8((x &+ y) & 0xFF),
                    g: UInt8((x &* 3) & 0xFF),
                    b: UInt8((y &* 5) & 0xFF),
                    a: 255)
                pixels.append(pixel)
                scanlines.append(contentsOf: [pixel.r, pixel.g, pixel.b, pixel.a])
            }
        }
        #expect(scanlines.count > 65_535)

        let storedZlib = RGBAImage.storedZlibStream(scanlines)
        // Verify header check bits: (CMF * 256 + FLG) % 31 == 0.
        #expect((Int(storedZlib[0]) * 256 + Int(storedZlib[1])).isMultiple(of: 31))

        // Build a PNG using the stored-DEFLATE IDAT payload and decode it.
        func appendBE(_ value: UInt32, to data: inout Data) {
            data.append(contentsOf: [
                UInt8((value >> 24) & 0xFF), UInt8((value >> 16) & 0xFF),
                UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF),
            ])
        }
        let crcTable: [UInt32] = (0..<256).map { i in
            var c = UInt32(i)
            for _ in 0..<8 { c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1) }
            return c
        }
        func chunk(_ type: [UInt8], _ payload: [UInt8], into png: inout Data) {
            appendBE(UInt32(payload.count), to: &png)
            png.append(contentsOf: type)
            png.append(contentsOf: payload)
            var crc: UInt32 = 0xFFFF_FFFF
            for b in type + payload { crc = crcTable[Int((crc ^ UInt32(b)) & 0xFF)] ^ (crc >> 8) }
            appendBE(crc ^ 0xFFFF_FFFF, to: &png)
        }

        var png = Data(Self.pngSignature)
        var ihdr: [UInt8] = []
        var tmp = Data()
        appendBE(UInt32(width), to: &tmp)
        appendBE(UInt32(height), to: &tmp)
        ihdr.append(contentsOf: tmp)
        ihdr.append(contentsOf: [8, 6, 0, 0, 0])
        chunk([0x49, 0x48, 0x44, 0x52], ihdr, into: &png)
        chunk([0x49, 0x44, 0x41, 0x54], storedZlib, into: &png)
        chunk([0x49, 0x45, 0x4E, 0x44], [], into: &png)

        let decoded = try PlatformImageLoader().loadImage(from: png)
        #expect(decoded.width == width)
        #expect(decoded.height == height)
        #expect(decoded.pixels == pixels)
    }
}
