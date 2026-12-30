//  🖥️ TUI — A Terminal UI framework for Swift
//  GraphicsContext+Filters.swift
//
//  SwiftUI's `GraphicsContext.Filter`: the colour filters a cell's colours can
//  take, and those that need a drawing's pixels.
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import TUICore
import TUIStyling

/// A matrix to use in an RGBA colour transform — mirrors SwiftUI's
/// `ColorMatrix`. Each output channel is its row of four weights times the
/// input's channels, in 0 to 1, plus the row's fifth, a constant.
public struct ColorMatrix: Equatable, Sendable {
    /// Red output row: weights for input red (`r1`), green (`r2`), blue (`r3`), alpha (`r4`), and constant offset (`r5`).
    public var r1: Float = 1, r2: Float = 0, r3: Float = 0, r4: Float = 0, r5: Float = 0
    /// Green output row: weights for input red (`g1`), green (`g2`), blue (`g3`), alpha (`g4`), and constant offset (`g5`).
    public var g1: Float = 0, g2: Float = 1, g3: Float = 0, g4: Float = 0, g5: Float = 0
    /// Blue output row: weights for input red (`b1`), green (`b2`), blue (`b3`), alpha (`b4`), and constant offset (`b5`).
    public var b1: Float = 0, b2: Float = 0, b3: Float = 1, b4: Float = 0, b5: Float = 0
    /// Alpha output row: weights for input red (`a1`), green (`a2`), blue (`a3`), alpha (`a4`), and constant offset (`a5`).
    public var a1: Float = 0, a2: Float = 0, a3: Float = 0, a4: Float = 1, a5: Float = 0

    /// The identity matrix.
    public init() {}

    func applied(to colour: CanvasRGBA) -> CanvasRGBA {
        let (r, g, b, a) = (Float(colour.red) / 255, Float(colour.green) / 255, Float(colour.blue) / 255, Float(colour.alpha) / 255)
        func byte(_ value: Float) -> UInt8 {
            guard !value.isNaN else { return 0 }
            return UInt8.clampedByte(Double((min(1, max(0, value)) * 255).rounded()))
        }
        return CanvasRGBA(
            red: byte(r1 * r + r2 * g + r3 * b + r4 * a + r5),
            green: byte(g1 * r + g2 * g + g3 * b + g4 * a + g5),
            blue: byte(b1 * r + b2 * g + b3 * b + b4 * a + b5),
            alpha: byte(a1 * r + a2 * g + a3 * b + a4 * a + a5))
    }
}

extension GraphicsContext {
    /// A filter — mirrors SwiftUI's `GraphicsContext.Filter`.
    ///
    /// The colour filters apply to a glyph's colours as well as to pixels. The
    /// others need a drawing's pixels, so a glyph is drawn past them as it is: a
    /// cell's glyph cannot be blurred. Not offered, for want of what they act
    /// through: the shaders (`colorShader`, `distortionShader`, `layerShader`),
    /// which run on a GPU, and `projectionTransform`, as TUI has no
    /// `ProjectionTransform`.
    public struct Filter: Sendable {
        enum Kind: Sendable {
            case multiply(Color)
            case hueRotation(Double)
            case saturation(Double)
            case brightness(Double)
            case contrast(Double)
            case invert(Double)
            case grayscale(Double)
            case colorMatrix(ColorMatrix)
            case luminanceToAlpha
            case alphaThreshold(min: Double, max: Double, color: Color)
            case blur(radius: CGFloat, options: BlurOptions)
            case shadow(color: Color, radius: CGFloat, offset: CGPoint, style: (mode: BlendMode, options: ShadowOptions))
        }

        let kind: Kind

        /// Multiplies each colour by `color`, channel by channel.
        public static func colorMultiply(_ color: Color) -> Self { Self(kind: .multiply(color)) }
        /// Turns each colour's hue by `angle`.
        public static func hueRotation(_ angle: Angle) -> Self { Self(kind: .hueRotation(angle.degrees)) }
        /// Keeps `amount` of each colour's saturation (above 1 adds).
        public static func saturation(_ amount: Double) -> Self { Self(kind: .saturation(amount)) }
        /// Adds `amount` of the full range to each channel.
        public static func brightness(_ amount: Double) -> Self { Self(kind: .brightness(amount)) }
        /// Scales each channel's distance from the middle grey by `amount`.
        public static func contrast(_ amount: Double) -> Self { Self(kind: .contrast(amount)) }
        /// Inverts each colour, `amount` of the way.
        public static func colorInvert(_ amount: Double = 1) -> Self { Self(kind: .invert(amount)) }
        /// Takes `amount` of each colour's colour out, toward its grey.
        public static func grayscale(_ amount: Double) -> Self { Self(kind: .grayscale(amount)) }

        /// Sends each pixel through `matrix`.
        public static func colorMatrix(_ matrix: ColorMatrix) -> Self { Self(kind: .colorMatrix(matrix)) }
        /// Makes each pixel's alpha its luminance, and its colour black.
        public static var luminanceToAlpha: Self { Self(kind: .luminanceToAlpha) }
        // SwiftUI's own default colour, for its signature.
        // swiftlint:disable framework_colour_literal
        /// Draws `color` where a pixel's alpha is between `min` and `max`, and
        /// nothing elsewhere.
        public static func alphaThreshold(min: Double, max: Double = 1, color: Color = Color.black) -> Self {
            Self(kind: .alphaThreshold(min: min, max: max, color: color))
        }
        // swiftlint:enable framework_colour_literal
        /// Blurs the drawing by a Gaussian of about `radius`, in the context's units.
        public static func blur(radius: CGFloat, options: BlurOptions = BlurOptions()) -> Self {
            Self(kind: .blur(radius: radius, options: options))
        }
        /// Draws a shadow of the drawing.
        ///
        /// - Parameters:
        ///   - color: The shadow's colour.
        ///   - radius: Its blur, in the context's units.
        ///   - x: Its offset across.
        ///   - y: Its offset down.
        ///   - blendMode: How it lands on what is beneath.
        ///   - options: Where it goes, and what it is cast from.
        public static func shadow(
            color: Color = Color(.sRGB, white: 0, opacity: 0.33), radius: CGFloat, x: CGFloat = 0, y: CGFloat = 0,
            blendMode: BlendMode = .normal, options: ShadowOptions = ShadowOptions()
        ) -> Self {
            Self(kind: .shadow(color: color, radius: radius, offset: CGPoint(x: x, y: y), style: (blendMode, options)))
        }

        /// `color` through this filter; itself where it has no RGB, or where
        /// this filter is not one of colours alone.
        func applied(to color: Color) -> Color {
            switch kind {
            case .multiply(let tint): color.multiplied(by: tint)
            case .hueRotation(let degrees): color.hueRotated(byDegrees: degrees)
            case .saturation(let amount): color.saturated(keeping: amount)
            case .brightness(let amount): color.brightened(by: amount)
            case .contrast(let amount): color.contrasted(by: amount)
            case .invert(let amount): Color.lerp(color, color.inverted, phase: amount)
            case .grayscale(let amount): color.saturated(keeping: 1 - amount)
            case .colorMatrix, .luminanceToAlpha, .alphaThreshold, .blur, .shadow: color
            }
        }

        /// Whether this filter acts on a drawing's pixels, not on each colour
        /// alone.
        var needsPixels: Bool {
            switch kind {
            case .colorMatrix, .luminanceToAlpha, .alphaThreshold, .blur, .shadow: true
            case .multiply, .hueRotation, .saturation, .brightness, .contrast, .invert, .grayscale: false
            }
        }
    }

    /// Options for a filter — mirrors SwiftUI's `GraphicsContext.FilterOptions`.
    /// None changes how a colour is filtered.
    public struct FilterOptions: OptionSet, Sendable {
        public let rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }
    }

    /// Options for a blur — mirrors SwiftUI's `GraphicsContext.BlurOptions`.
    public struct BlurOptions: OptionSet, Sendable {
        public let rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }

        /// Keeps the drawing's alpha, so an edge stays hard.
        public static var opaque: Self { Self(rawValue: 1) }
        /// Asks for the blurred result to be dithered. A hint: a cell or a
        /// picture's pixel holds eight bits a channel either way, and the blur
        /// here has no banding to hide at the sizes a terminal draws.
        public static var dithersResult: Self { Self(rawValue: 2) }
    }

    /// Options for a shadow — mirrors SwiftUI's `GraphicsContext.ShadowOptions`.
    public struct ShadowOptions: OptionSet, Sendable {
        public let rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }

        /// Draws the shadow over the drawing rather than beneath it.
        public static var shadowAbove: Self { Self(rawValue: 1) }
        /// Draws only the shadow.
        public static var shadowOnly: Self { Self(rawValue: 2) }
        /// Casts the shadow from what the drawing leaves empty.
        public static var invertsAlpha: Self { Self(rawValue: 4) }
        /// Casts it per shape rather than from the group. Each draw here is its
        /// own group, so this already holds.
        public static var disablesGroup: Self { Self(rawValue: 8) }
    }

    /// Adds `filter` to what the next draws are drawn through — mirrors
    /// SwiftUI's `addFilter(_:options:)`.
    ///
    /// A multiply's tint is resolved against the palette here, as every colour
    /// drawn is: a palette role has no RGB until then, and multiplied nothing.
    public mutating func addFilter(_ filter: Filter, options: FilterOptions = FilterOptions()) {
        if case .multiply(let tint) = filter.kind, tint.needsPaletteResolution {
            filters.append(.colorMultiply(tint.resolve(with: environment.palette)))
        } else {
            filters.append(filter)
        }
    }

    // MARK: Filters over pixels

    /// `drawing` through every filter in turn.
    func applyingFilters(to drawing: CanvasRaster) -> CanvasRaster {
        var current = drawing
        for filter in filters { current = applying(filter, to: current) }
        return current
    }

    private func applying(_ filter: Filter, to drawing: CanvasRaster) -> CanvasRaster {
        switch filter.kind {
        case .multiply, .hueRotation, .saturation, .brightness, .contrast, .invert, .grayscale:
            drawing.transformPixels(preservingClear: true) { _, _, colour in
                guard colour.alpha > 0 else { return colour }
                // The drawing's own colour: content, not a framework ink.
                // swiftlint:disable:next framework_colour_literal
                let color = filter.applied(to: Color.rgb(colour.red, colour.green, colour.blue))
                guard let rgb = color.rgbComponents else { return colour }
                return CanvasRGBA(red: rgb.red, green: rgb.green, blue: rgb.blue, alpha: colour.alpha)
            }
        case .colorMatrix(let matrix):
            drawing.transformPixels(preservingClear: matrix.applied(to: .clear) == .clear) { _, _, colour in
                matrix.applied(to: colour)
            }
        case .luminanceToAlpha:
            drawing.transformPixels(preservingClear: true) { _, _, colour in colour.luminanceAsAlpha }
        case .alphaThreshold(let low, let high, let color):
            let inked = surface.pixel(of: color)
            let preservesClear = !(0 >= low && 0 <= high) || inked == .clear
            drawing.transformPixels(preservingClear: preservesClear) { _, _, colour in
                let alpha = Double(colour.alpha) / 255
                return alpha >= low && alpha <= high ? inked : .clear
            }
        case .blur(let radius, let options):
            return drawing.blurred(
                radius: pixelRadius(radius), keepingAlpha: options.contains(.opaque))
        case .shadow(let color, let radius, let offset, let style):
            return shadow(of: drawing, color: color, radius: radius, offset: offset, mode: style.mode, options: style.options)
        }
        return drawing
    }

    /// A length in the context's units, in pixels across and down.
    private func pixelRadius(_ radius: CGFloat) -> (across: Double, down: Double) {
        (
            Double(radius) * Double(surface.grid.across),
            Double(radius) * Double(surface.grid.down) / Double(surface.unitsPerRow)
        )
    }

    private func shadow(
        of drawing: CanvasRaster, color: Color, radius: CGFloat, offset: CGPoint, mode: BlendMode, options: ShadowOptions
    ) -> CanvasRaster {
        let ink = surface.pixel(of: color)
        let invert = options.contains(.invertsAlpha)
        // `Int(cells:)`: `.shadow(radius:x:y:)` keeps the app's offset as given,
        // and `w / 0` trapped `Int(_:)` on the first draw (hunt 11-20, LEAF-11).
        // Held to ±2^30, so `x - shift.x` below cannot overflow either.
        let shift = (
            x: Int(cells: Double((offset.x * CGFloat(surface.grid.across)).rounded())),
            y: Int(cells: Double((offset.y * CGFloat(surface.grid.down) / surface.unitsPerRow).rounded()))
        )
        let cast = CanvasRaster(width: drawing.width, height: drawing.height, isLinear: drawing.isLinear)
        if !invert && !drawing.touched.everywhere {
            if let bounds = drawing.touched.pixelBounds {
                let minX = max(0, bounds.x.lowerBound + shift.x)
                let maxX = min(drawing.width, bounds.x.upperBound + shift.x)
                let minY = max(0, bounds.y.lowerBound + shift.y)
                let maxY = min(drawing.height, bounds.y.upperBound + shift.y)
                if minX < maxX && minY < maxY {
                    cast.transformPixels(inX: minX..<maxX, y: minY..<maxY) { x, y, _ in
                        let share = Double(drawing[x - shift.x, y - shift.y].alpha) / 255
                        return ink.fading(share)
                    }
                }
            }
        } else {
            cast.transformPixels { x, y, _ in
                let share = Double(drawing[x - shift.x, y - shift.y].alpha) / 255
                return ink.fading(invert ? 1 - share : share)
            }
        }
        let blurred = radius > 0 ? cast.blurred(radius: pixelRadius(radius), keepingAlpha: false) : cast
        guard !options.contains(.shadowOnly) else { return blurred }
        if options.contains(.shadowAbove) {
            let result = CanvasRaster(width: drawing.width, height: drawing.height, isLinear: drawing.isLinear)
            result.paint(layer: drawing, opacity: 1, mode: .normal, clip: nil)
            result.paint(layer: blurred, opacity: 1, mode: mode, clip: nil)
            return result
        }
        // A shadow beneath what cast it is mode-blended only with what it
        // lands on, and the drawing lies over the pair.
        blurred.paint(layer: drawing, opacity: 1, mode: .normal, clip: nil)
        return blurred
    }
}

// MARK: - Blurring

extension CanvasRaster {
    /// These pixels blurred by three box passes, the usual stand-in for a
    /// Gaussian of the radius (its standard deviation), across and then down.
    /// Premultiplied, so a clear pixel's colour does not bleed in.
    func blurred(radius: (across: Double, down: Double), keepingAlpha: Bool) -> CanvasRaster {
        let blurred = CanvasRaster(width: width, height: height, isLinear: isLinear)
        guard width > 0, height > 0 else { return blurred }
        let across = Self.boxRadius(for: radius.across)
        let down = Self.boxRadius(for: radius.down)
        let roiX: Range<Int>
        let roiY: Range<Int>
        if touched.everywhere {
            roiX = 0..<width
            roiY = 0..<height
        } else {
            guard let bounds = touched.pixelBounds else { return blurred }
            roiX = max(0, bounds.x.lowerBound - 3 * across)..<min(width, bounds.x.upperBound + 3 * across)
            roiY = max(0, bounds.y.lowerBound - 3 * down)..<min(height, bounds.y.upperBound + 3 * down)
        }
        let roiWidth = roiX.count
        let roiHeight = roiY.count
        guard roiWidth > 0, roiHeight > 0 else { return blurred }
        var channels = [Float](repeating: 0, count: roiWidth * roiHeight * 4)
        for ly in 0..<roiHeight {
            let y = roiY.lowerBound + ly
            for lx in 0..<roiWidth {
                let colour = self[roiX.lowerBound + lx, y]
                let alpha = Float(colour.alpha)
                let index = (ly * roiWidth + lx) * 4
                channels[index] = Float(colour.red) * alpha / 255
                channels[index + 1] = Float(colour.green) * alpha / 255
                channels[index + 2] = Float(colour.blue) * alpha / 255
                channels[index + 3] = alpha
            }
        }
        for _ in 0..<3 {
            if across > 0 {
                Self.boxPass(
                    &channels, count: roiHeight, length: roiWidth, stride: 4, line: roiWidth * 4, radius: across)
            }
            if down > 0 {
                Self.boxPass(
                    &channels, count: roiWidth, length: roiHeight, stride: roiWidth * 4, line: 4, radius: down)
            }
        }
        blurred.transformPixels(inX: roiX, y: roiY) { x, y, _ in
            let index = ((y - roiY.lowerBound) * roiWidth + (x - roiX.lowerBound)) * 4
            let alpha = channels[index + 3]
            guard alpha > 0 else { return keepingAlpha ? self[x, y] : .clear }
            let outAlpha = keepingAlpha ? self[x, y].alpha : UInt8.clampedByte(Double(alpha))
            guard outAlpha > 0 else { return .clear }
            func byte(_ value: Float) -> UInt8 { UInt8.clampedByte(Double(value) * 255 / Double(alpha)) }
            return CanvasRGBA(
                red: byte(channels[index]), green: byte(channels[index + 1]), blue: byte(channels[index + 2]),
                alpha: outAlpha)
        }
        return blurred
    }

    /// The half-width of the box whose three passes approximate a Gaussian of
    /// standard deviation `sigma`.
    private static func boxRadius(for sigma: Double) -> Int {
        guard sigma.isFinite, sigma > 0 else { return 0 }
        return Int(clamping: min(1024, (sigma * 3 * (2 * Double.pi).squareRoot() / 4 + 0.5) / 2))
    }

    /// One sliding-window pass over `count` lines of `length` pixels: pixels of
    /// a line lie `stride` apart, and lines `line` apart. What lies past an end
    /// is clear, so a drawing's edge fades.
    private static func boxPass(
        _ channels: inout [Float], count: Int, length: Int, stride: Int, line: Int, radius: Int
    ) {
        let weight = 1 / Float(radius * 2 + 1)
        var scratch = [Float](repeating: 0, count: length)
        channels.withUnsafeMutableBufferPointer { data in
            scratch.withUnsafeMutableBufferPointer { buf in
                for lineIndex in 0..<count {
                    for channel in 0..<4 {
                        let base = lineIndex * line + channel
                        var sum: Float = 0
                        for offset in 0...min(radius, length - 1) { sum += unsafe data[base + offset * stride] }
                        for position in 0..<length {
                            unsafe buf[position] = sum * weight
                            let leaving = position - radius
                            let entering = position + radius + 1
                            if leaving >= 0 { sum -= unsafe data[base + leaving * stride] }
                            if entering < length { sum += unsafe data[base + entering * stride] }
                        }
                        for position in 0..<length { unsafe data[base + position * stride] = unsafe buf[position] }
                    }
                }
            }
        }
    }
}

extension CanvasRGBA {
    /// This colour's luminance, Rec. 709, as the alpha of a black pixel. Apart from its
    /// one caller because, inside the filter switch's closure, the sum runs past the
    /// type-check budget.
    fileprivate var luminanceAsAlpha: CanvasRGBA {
        let red: Double = 0.2126 * Double(self.red)
        let green: Double = 0.7152 * Double(self.green)
        let blue: Double = 0.0722 * Double(self.blue)
        let luminance: Double = red + green + blue
        let alpha: Double = luminance * Double(self.alpha) / 255
        return CanvasRGBA(red: 0, green: 0, blue: 0, alpha: UInt8.clampedByte(alpha))
    }
}
