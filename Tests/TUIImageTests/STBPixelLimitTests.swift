//  🖥️ TUI — A Terminal UI framework for Swift
//  STBPixelLimitTests.swift
//
//  stb_image refuses a picture past the pixel limit from its header, before
//  it decodes anything. The limit was compared after `stbi_load_from_memory`
//  had decoded the whole picture, so it refused the picture but not the
//  allocation: a 1.6 MB PNG declaring 20000 × 20000 cost 1.6 GB first, on the
//  very app that set a limit to refuse it. ImageIO refuses from the declared
//  size, without decoding (`declaredSize`).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIImage

// The stb_image arm: Linux, Windows and WebAssembly, or macOS built with
// ImageIO's arm switched off.
#if !canImport(ImageIO)

    @Suite("stb_image pixel limit")
    struct STBPixelLimitTests {
        /// A PNG's signature, an `IHDR` declaring an 8-bit greyscale picture of
        /// 20000 × 20000, and an empty `IDAT`: no image data at all, so a
        /// decode of it fails, and only a refusal from the header can say it
        /// is too large.
        ///
        /// One literal of a stated type: joined with `+`, its pieces took the
        /// type checker past its limit.
        private static let bytes: [UInt8] = [
            0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,  // signature
            0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,  // a 13-byte chunk, "IHDR"
            0x00, 0x00, 0x4E, 0x20, 0x00, 0x00, 0x4E, 0x20,  // 20000 × 20000
            0x08, 0x00, 0x00, 0x00, 0x00,  // 8 bits, greyscale, deflate, no filter, no interlace
            0xC6, 0x1B, 0x19, 0xE5,  // the chunk's CRC-32
            // An empty IDAT, where stb_image's header scan stops: without
            // one it reads on for a tRNS, and fails at the end of the data.
            0x00, 0x00, 0x00, 0x00, 0x49, 0x44, 0x41, 0x54, 0x35, 0xAF, 0x06, 0x1E,
        ]
        private static let header = Data(bytes)

        @Test("A picture declared past the limit is refused from its header, without decoding it")
        func refusedFromTheHeader() {
            #expect {
                _ = try PlatformImageLoader().decodeWithSTB(data: Self.header, maxPixelCount: 1_000)
            } throws: { error in
                guard case .imageTooLarge(let pixelCount, let limit)? = error as? ImageLoadError else { return false }
                return pixelCount == 400_000_000 && limit == 1_000
            }
        }

        @Test("With no limit, the same header goes on to the decode, which fails")
        func noLimitDecodes() {
            #expect {
                _ = try PlatformImageLoader().decodeWithSTB(data: Self.header, maxPixelCount: nil)
            } throws: { error in
                guard case .decodingFailed? = error as? ImageLoadError else { return false }
                return true
            }
        }
    }

#endif
