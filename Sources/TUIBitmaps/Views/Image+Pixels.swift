//  🖥️ TUI — A Terminal UI framework for Swift
//  Image+Pixels.swift
//
//  An `Image` of pixels the app made in memory — a TUI addition beside
//  SwiftUI's initialisers, for a sprite or a picture a program computes. It
//  is drawn as any picture is, so a terminal that shows pictures is sent it
//  once and places it wherever it is drawn.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation
import TUIImage

extension Image {
    // No SwiftUI initialiser takes `pixels:`, so this shadows none and makes
    // none ambiguous (SwiftUI's draw from a `CGImage`, a name, a resource or
    // a renderer closure).
    /// Creates an image of pixels your program made — a TUI addition, for a
    /// sprite or a picture computed in memory, on every platform.
    ///
    /// It is drawn as a picture from a file is: in the terminal's own pixels
    /// where the terminal shows pictures, and in coloured half blocks
    /// elsewhere (see <doc:WorkingWithImages>). A terminal that shows pictures
    /// is sent its pixels once and places them again wherever the image is
    /// drawn, so a game can move a sprite, or draw it in many places, without
    /// sending it again.
    ///
    /// ```swift
    /// let white = RGBA(r: 255, g: 255, b: 255)
    /// let clear = RGBA(r: 0, g: 0, b: 0, a: 0)
    /// let ship = RGBAImage(width: 3, height: 2, pixels: [
    ///     clear, white, clear,
    ///     white, white, white,
    /// ])
    ///
    /// Image(pixels: ship)
    ///     .resizable()
    ///     .interpolation(.none)
    ///     .frame(width: 6, height: 2)
    /// ```
    ///
    /// Pixels that are not opaque let what is behind the image show through.
    /// Under ``Image/interpolation(_:)`` `.none` each pixel stays a sharp
    /// block however large the image is drawn, as pixel art wants.
    ///
    /// Its natural size, where it is not resizable, is its pixels over
    /// `scale`, in points, as an image made from a `CGImage` has.
    ///
    /// The image is known by its pixels: two images of the same pixels are the
    /// same image, and a new one of other pixels is a new picture. Making one
    /// reads every pixel once, so for a large picture that changes every
    /// frame ``GraphicsContext/drawPixels(_:width:height:in:)`` in a
    /// ``Canvas`` is the better fit.
    ///
    /// - Parameters:
    ///   - pixels: The picture's pixels.
    ///   - scale: How many pixels make a point: its natural size is its
    ///     pixels over this.
    nonisolated public init(pixels: RGBAImage, scale: CGFloat = 1) {
        let scale = _DecodedImage.sanitized(Double(scale))
        let name = "tui-pixels:\(pixels.width)x\(pixels.height)/\(Self.contentName(of: pixels))"
        self.init(.url(scale == 1 ? name : "\(name)@\(scale)x"), decoded: _DecodedImage(pixels, scale: scale))
    }

    /// A name for `pixels` made from every byte of them: two 64-bit FNV-1a
    /// hashes from different offsets, so that two pictures share a name only
    /// where both collide.
    nonisolated private static func contentName(of pixels: RGBAImage) -> String {
        var first: UInt64 = 0xCBF2_9CE4_8422_2325
        var second: UInt64 = 0x6C62_272E_07BB_0142
        for pixel in pixels.pixels {
            let word = UInt64(pixel.r) | UInt64(pixel.g) << 8 | UInt64(pixel.b) << 16 | UInt64(pixel.a) << 24
            first = (first ^ word) &* 0x0000_0100_0000_01B3
            second = (second ^ (word &+ 0x9E37_79B9)) &* 0x0000_0100_0000_01B3
        }
        return String(first, radix: 16) + String(second, radix: 16)
    }
}
