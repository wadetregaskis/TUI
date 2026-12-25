//  🖥️ TUI — A Terminal UI framework for Swift
//  CanvasBlending.swift
//
//  How one of a canvas's pixels lands on another: `GraphicsContext`'s blend
//  modes, worked out for a pair of colours.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore

extension GraphicsContext.BlendMode {
    /// `source` laid over `backdrop` by this mode, `share` of the way: the
    /// antialiased edge of a shape, a clip's, a layer's opacity.
    ///
    /// The separable and HSL modes mix as ``TUICore/BlendMode`` does for a view
    /// (W3C compositing: the mixed colour, by the backdrop's alpha, then source
    /// over). The Porter-Duff operators weigh source and backdrop by the pair
    /// `(Fa, Fb)` of their table.
    func composite(_ source: CanvasRGBA, share: Double, over backdrop: CanvasRGBA, linear: Bool) -> CanvasRGBA {
        if self == .normal && !linear {
            let a = (Double(source.alpha) / 255) * share
            guard a > 0 else { return backdrop }
            if backdrop.alpha == 0 {
                return CanvasRGBA(
                    red: source.red, green: source.green, blue: source.blue,
                    alpha: UInt8(clamping: Int(clamping: (min(1, a) * 255).rounded())))
            }
            let ba = Double(backdrop.alpha) / 255
            let inv = ba * (1 - a)
            let alpha = a + inv
            guard alpha > 0 else { return .clear }
            func encode(_ s: UInt8, _ b: UInt8) -> UInt8 {
                let value = min(1, max(0, (a * (Double(s) / 255) + inv * (Double(b) / 255)) / alpha))
                return UInt8(clamping: Int(clamping: (value * 255).rounded()))
            }
            return CanvasRGBA(
                red: encode(source.red, backdrop.red),
                green: encode(source.green, backdrop.green),
                blue: encode(source.blue, backdrop.blue),
                alpha: UInt8(clamping: Int(clamping: (min(1, alpha) * 255).rounded())))
        }
        let sa = Double(source.alpha) / 255
        let ba = Double(backdrop.alpha) / 255
        let cs = Self.channels(of: source, linear: linear)
        let cb = Self.channels(of: backdrop, linear: linear)
        if let weights = porterDuffWeights(sa: sa, ba: ba) {
            // A whole colour by its table's weights, then `share` of the way
            // from the backdrop: outside a shape, nothing changes.
            let outA = sa * weights.0 + ba * weights.1
            func channel(_ s: Double, _ b: Double) -> Double {
                let drawn = s * sa * weights.0 + b * ba * weights.1
                return drawn * share + b * ba * (1 - share)
            }
            let alpha = outA * share + ba * (1 - share)
            return Self.pixel(channel(cs.red, cb.red), channel(cs.green, cb.green), channel(cs.blue, cb.blue), alpha, linear)
        }
        let a = sa * share
        if self == .plusLighter || self == .plusDarker {
            let alpha = min(1, a + ba)
            func channel(_ s: Double, _ b: Double) -> Double {
                let sum = s * a + b * ba
                return self == .plusLighter ? min(alpha, sum) : max(0, sum - (a + ba - alpha))
            }
            return Self.pixel(channel(cs.red, cb.red), channel(cs.green, cb.green), channel(cs.blue, cb.blue), alpha, linear)
        }
        let mixed = ba > 0 ? (viewMode?.blended(cs, over: cb) ?? cs) : cs
        func channel(_ s: Double, _ m: Double, _ b: Double) -> Double {
            let drawn = (1 - ba) * s + ba * min(1, max(0, m))
            return a * drawn + ba * (1 - a) * b
        }
        let alpha = a + ba * (1 - a)
        return Self.pixel(
            channel(cs.red, mixed.red, cb.red), channel(cs.green, mixed.green, cb.green),
            channel(cs.blue, mixed.blue, cb.blue), alpha, linear)
    }

    /// The Porter-Duff weights `(Fa, Fb)`, for the modes that are those.
    private func porterDuffWeights(sa: Double, ba: Double) -> (Double, Double)? {
        switch self {
        case .clear: (0, 0)
        case .copy: (1, 0)
        case .sourceIn: (ba, 0)
        case .sourceOut: (1 - ba, 0)
        case .sourceAtop: (ba, 1 - sa)
        case .destinationOver: (1 - ba, 1)
        case .destinationIn: (0, sa)
        case .destinationOut: (0, 1 - sa)
        case .destinationAtop: (1 - ba, sa)
        case .xor: (1 - ba, 1 - sa)
        default: nil
        }
    }

    /// Whether a clear pixel of a layer laid by this mode clears what is there:
    /// the operators that weigh the backdrop by the source, or not at all.
    var clearsUnderClearPixels: Bool {
        porterDuffWeights(sa: 0, ba: 1).map { $0.1 == 0 } ?? false
    }

    /// The mode a view blends by that mixes as this one does: the one blend
    /// table (`BlendMode.blended(_:over:)`), measured against macOS.
    private var viewMode: TUICore.BlendMode? {
        switch self {
        case .multiply: .multiply
        case .screen: .screen
        case .overlay: .overlay
        case .darken: .darken
        case .lighten: .lighten
        case .colorDodge: .colorDodge
        case .colorBurn: .colorBurn
        case .softLight: .softLight
        case .hardLight: .hardLight
        case .difference: .difference
        case .exclusion: .exclusion
        case .hue: .hue
        case .saturation: .saturation
        case .color: .color
        case .luminosity: .luminosity
        default: nil
        }
    }

    private static func channels(of colour: CanvasRGBA, linear: Bool) -> TUICore.BlendMode.Channels {
        (decode(colour.red, linear), decode(colour.green, linear), decode(colour.blue, linear))
    }

    private static func decode(_ channel: UInt8, _ linear: Bool) -> Double {
        let encoded = Double(channel) / 255
        guard linear else { return encoded }
        return encoded <= 0.04045 ? encoded / 12.92 : pow((encoded + 0.055) / 1.055, 2.4)
    }

    /// Premultiplied channels and their alpha, as a pixel.
    private static func pixel(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double, _ linear: Bool) -> CanvasRGBA {
        guard alpha > 0 else { return .clear }
        func encode(_ premultiplied: Double) -> UInt8 {
            var value = min(1, max(0, premultiplied / alpha))
            if linear { value = value <= 0.0031308 ? value * 12.92 : 1.055 * pow(value, 1 / 2.4) - 0.055 }
            return UInt8(clamping: Int(clamping: (value * 255).rounded()))
        }
        return CanvasRGBA(
            red: encode(red), green: encode(green), blue: encode(blue),
            alpha: UInt8(clamping: Int(clamping: (min(1, alpha) * 255).rounded())))
    }
}
