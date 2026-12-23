//  🖥️ TUI — A Terminal UI framework for Swift
//  CanvasFlatPaint.swift
//
//  One flat colour laid over runs of a canvas's pixels.
//
//  Created by Wade Tregaskis
//  License: MIT

/// One flat colour on its way onto a raster: a paint's colour, mode and
/// strengths, and what it last came to over the colours it met.
///
/// Each pixel lands as one blended alone would (`BlendMode.composite`), byte
/// for byte. What is saved is the asking. Where the colour simply replaces what
/// is there, a run is stored whole; and elsewhere the answer is worked out once
/// for each colour found beneath, not once a pixel, as a shape mostly lies over
/// ground of one colour.
struct CanvasFlatPaint {
    /// What the paint came to over one colour, at one share of a clip.
    private struct Landing {
        /// The pixel beneath, and above it the clip's share; at first neither,
        /// which no pixel's key is.
        var key = UInt64.max
        /// What the pixel becomes.
        var result: UInt32 = 0
    }

    private let colour: CanvasRGBA
    private let mode: GraphicsContext.BlendMode
    private let isLinear: Bool
    /// How strongly the paint lands, by how many of a pixel's samples it
    /// covers.
    private let strengths: [Double]
    /// The last answer worked out, by the same count: a shape's edge has its
    /// own, apart from its inside's.
    private var landings: [Landing]

    init(_ colour: CanvasRGBA, strengths: [Double], mode: GraphicsContext.BlendMode, isLinear: Bool) {
        self.colour = colour
        self.strengths = strengths
        self.mode = mode
        self.isLinear = isLinear
        landings = Array(repeating: Landing(), count: strengths.count)
    }

    /// Lays the colour over `pixels` of a raster's `bytes`, `count` of whose
    /// samples each are covered, through the clip whose shares are `kept`.
    mutating func lay(over pixels: Range<Int>, count: Int, of bytes: UnsafeMutableRawBufferPointer, kept: [UInt8]?) {
        let strength = strengths[count]
        guard strength > 0 else { return }
        var landing = landings[count]
        if let kept {
            for pixel in pixels where kept[pixel] > 0 {
                let under = unsafe bytes.loadUnaligned(fromByteOffset: pixel * 4, as: UInt32.self)
                let key = UInt64(under) | UInt64(kept[pixel]) << 32
                if key != landing.key {
                    landing = Landing(key: key, result: result(over: under, share: strength * (Double(kept[pixel]) / 255)))
                }
                unsafe bytes.storeBytes(of: landing.result, toByteOffset: pixel * 4, as: UInt32.self)
            }
        } else if replaces(at: strength) {
            unsafe bytes.fill(pixels, with: colour)
        } else {
            for pixel in pixels {
                let under = unsafe bytes.loadUnaligned(fromByteOffset: pixel * 4, as: UInt32.self)
                if UInt64(under) != landing.key {
                    landing = Landing(key: UInt64(under), result: result(over: under, share: strength))
                }
                unsafe bytes.storeBytes(of: landing.result, toByteOffset: pixel * 4, as: UInt32.self)
            }
        }
        landings[count] = landing
    }

    /// Whether the colour at `share` is what a pixel becomes, whatever it was.
    private func replaces(at share: Double) -> Bool {
        mode == .normal && share >= 1 && colour.alpha == 255
    }

    /// What the pixel `under` becomes with `share` of the colour laid over it.
    private func result(over under: UInt32, share: Double) -> UInt32 {
        guard !replaces(at: share) else { return colour.pattern }
        return mode.composite(colour, share: share, over: CanvasRGBA(pattern: under), linear: isLinear).pattern
    }
}

extension UnsafeMutableRawBufferPointer {
    /// Lays `share` of `colour` over a raster's pixel `pixel`, or leaves it be
    /// where the share is none.
    @inline(__always)
    func lay(_ colour: CanvasRGBA, at pixel: Int, share: Double, mode: GraphicsContext.BlendMode, isLinear: Bool) {
        guard share > 0 else { return }
        if mode == .normal {
            // Nearly every pixel of an opaque shape lands here.
            if share >= 1, colour.alpha == 255 {
                unsafe storeBytes(of: colour.pattern, toByteOffset: pixel * 4, as: UInt32.self)
                return
            }
            // Profiled (fun's Toadie in pixels): a sprite's clear pixels, laid normally, were blended one by one,
            // and blending was nearly a third of drawing the board. Clear over anything, in encoded sRGB, is what
            // was there.
            if colour.alpha == 0, !isLinear { return }
        }
        let under = unsafe CanvasRGBA(pattern: loadUnaligned(fromByteOffset: pixel * 4, as: UInt32.self))
        let landed = mode.composite(colour, share: share, over: under, linear: isLinear)
        unsafe storeBytes(of: landed.pattern, toByteOffset: pixel * 4, as: UInt32.self)
    }

    // Profiled (fun's Flower Defence, release): with the bytes' start found
    // anew, and checked, for each pixel, the compiler stored them one at a time.
    /// Stores `colour` in each of `pixels`, four bytes apiece.
    func fill(_ pixels: Range<Int>, with colour: CanvasRGBA) {
        guard let start = unsafe UnsafeMutableRawBufferPointer(rebasing: self[(pixels.lowerBound * 4)..<(pixels.upperBound * 4)]).baseAddress
        else { return }
        let pattern = colour.pattern
        for pixel in 0..<pixels.count { unsafe start.storeBytes(of: pattern, toByteOffset: pixel &* 4, as: UInt32.self) }
    }
}

extension CanvasRGBA {
    /// The value whose four bytes in memory are red, green, blue and alpha, as
    /// a raster holds them.
    var pattern: UInt32 {
        UInt32(littleEndian: UInt32(red) | UInt32(green) << 8 | UInt32(blue) << 16 | UInt32(alpha) << 24)
    }

    /// The colour a raster holds as `pattern`.
    init(pattern: UInt32) {
        let rgba = pattern.littleEndian
        self.init(
            red: UInt8(truncatingIfNeeded: rgba), green: UInt8(truncatingIfNeeded: rgba >> 8),
            blue: UInt8(truncatingIfNeeded: rgba >> 16), alpha: UInt8(truncatingIfNeeded: rgba >> 24))
    }
}
