//  🖥️ TUI — A Terminal UI framework for Swift
//  Image+Interpolation.swift
//
//  SwiftUI's image interpolation quality and antialiasing, which a raster
//  image's cells honour through how many samples each one takes; and its
//  template rendering mode.
//
//  Created by Wade Tregaskis
//  License: MIT

@MainActor extension Image {
    /// The level of quality for rendering an image that requires
    /// interpolation, such as a scaled image — mirrors SwiftUI's
    /// `Image.Interpolation`.
    ///
    /// A raster image here is resampled into cells. `.none` reads each of a
    /// cell's sub-pixels from the one pixel it falls on, as SwiftUI's does;
    /// the others average, a shrink every pixel each sub-pixel covers, and
    /// are ``View/imageSupersampling(_:)``'s factors two, three and four,
    /// which tell apart only where the picture is enlarged.
    public enum Interpolation: Sendable, Hashable {
        /// No interpolation: each sample is the nearest pixel.
        case none

        /// A low level of interpolation quality.
        case low

        /// A medium level of interpolation quality.
        case medium

        /// A high level of interpolation quality.
        case high

        /// The supersampling factor this quality draws with; for `.none`, the
        /// one that stands for a nearest-pixel read
        /// (`ASCIIConverter.nearestSamplingFactor`, which this module cannot
        /// name), below the factors an app can give.
        var samplingFactor: Int {
            switch self {
            case .none: Self.nearestSamplingFactor
            case .low: 2
            case .medium: 3
            case .high: 4
            }
        }

        /// `ASCIIConverter.nearestSamplingFactor`, which `TUIBitmaps` checks
        /// it against.
        package static let nearestSamplingFactor = 0
    }

    /// Specifies the current level of quality for rendering an image that
    /// requires interpolation — mirrors SwiftUI's `interpolation(_:)`.
    ///
    /// It applies to this image, and wins over an
    /// ``View/imageSupersampling(_:)`` around it. A symbol image is one glyph
    /// and has nothing to interpolate.
    ///
    /// - Parameter interpolation: The quality.
    /// - Returns: The image, drawn at that quality.
    nonisolated public func interpolation(_ interpolation: Interpolation) -> Image {
        var copy = self
        copy.interpolationQuality = interpolation
        return copy
    }

    /// Specifies whether to apply antialiasing when rendering the image —
    /// mirrors SwiftUI's `antialiased(_:)`.
    ///
    /// `false` takes one sample per cell's sub-pixels, the nearest pixel, as
    /// `.interpolation(.none)` does; `true` keeps the smoothing the image would
    /// otherwise have. An interpolation quality set on the image decides
    /// instead.
    ///
    /// - Parameter isAntialiased: Whether to smooth the image.
    /// - Returns: The image, smoothed or not.
    nonisolated public func antialiased(_ isAntialiased: Bool) -> Image {
        var copy = self
        copy.isAntialiased = isAntialiased
        return copy
    }

    /// Whether an image keeps its own colours or is drawn as a shape in the
    /// foreground colour, as SwiftUI's `Image.TemplateRenderingMode` chooses.
    public enum TemplateRenderingMode: Sendable, Hashable {
        /// Draw the image as a silhouette: every pixel that isn't fully
        /// transparent takes the foreground colour.
        case template

        /// Draw a raster image's pixels in their own colours.
        case original
    }

    /// Chooses whether this image keeps its own colours or takes the
    /// foreground colour, as SwiftUI's `renderingMode(_:)` does.
    ///
    /// `.template` draws a raster image's pixels in the foreground style (or
    /// the palette's foreground), each at its own alpha, so an icon takes the
    /// colour of the text around it; it is drawn as cells, never as a
    /// terminal picture. `.original`, and `nil`, draw the pixels as they are.
    /// A symbol image is a single-colour glyph in the foreground already —
    /// a template by nature — and stays one.
    ///
    /// - Parameter renderingMode: The mode, or `nil` for the default.
    /// - Returns: The image, drawn in that mode.
    nonisolated public func renderingMode(_ renderingMode: TemplateRenderingMode?) -> Image {
        var copy = self
        copy.templateRenderingMode = renderingMode
        return copy
    }
}
