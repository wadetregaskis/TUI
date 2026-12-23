//  🖥️ TUI — A Terminal UI framework for Swift
//  ImageLoader.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import Synchronization
import TUICore

// ImageIO, not AppKit, on Apple platforms — and the difference is load-bearing.
// From the macOS 15 SDK AppKit imports SwiftUICore, and a module that imports
// AppKit at all — `internal import` included, in a package built without
// library evolution, which a SwiftPM package is — makes every app that imports
// it load SwiftUICore, whose extension members (`FormatStyle.offset(to:)` and
// the rest) then sit beside TUI's. ImageIO decodes every raster format
// `NSImage` did for this loader without that. See `SystemFormatStyle+DiscreteStatics.swift`
// and the `TUIAppKit` target, which is where AppKit lives now.
#if canImport(ImageIO)
    import CoreGraphics
    import ImageIO
#else
    import CSTBImage
#endif

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

// MARK: - ImageLoader Protocol

/// Loads images from file paths or raw data and converts them to `RGBAImage`.
///
/// See `PlatformImageLoader` for the built-in implementation and the formats
/// it supports.
public protocol ImageLoader: Sendable {
    /// Loads an image from a file path.
    ///
    /// - Parameter path: The absolute file path to the image.
    /// - Returns: The decoded image as `RGBAImage`.
    /// - Throws: `ImageLoadError` if the file cannot be read or decoded.
    func loadImage(from path: String) throws -> RGBAImage

    /// Loads an image from raw data.
    ///
    /// - Parameter data: The image file data.
    /// - Returns: The decoded image as `RGBAImage`.
    /// - Throws: `ImageLoadError` if the data cannot be decoded.
    func loadImage(from data: Data) throws -> RGBAImage
}

// MARK: - ImageLoadError

/// Errors that can occur during image loading.
public enum ImageLoadError: Error, LocalizedError, CustomStringConvertible {
    /// The file was not found at the given path.
    case fileNotFound(String)

    /// The image format is not supported.
    case unsupportedFormat(String)

    /// The image data could not be decoded.
    case decodingFailed(String)

    /// A URL download failed: the network failed, or the response's status
    /// said the request did.
    case downloadFailed(String)

    /// The image exceeds the maximum allowed pixel count.
    case imageTooLarge(pixelCount: Int, limit: Int)

    /// A URL download was longer than the most bytes it was allowed: the
    /// length its response declared, or, for one that declared none, the
    /// bytes it had sent when it was stopped.
    case downloadTooLarge(byteCount: Int, limit: Int)

    public var description: String {
        switch self {
        case .fileNotFound(let path):
            return "Image file not found: \(path)"
        case .unsupportedFormat(let format):
            return "Unsupported image format: \(format)"
        case .decodingFailed(let reason):
            return "Image decoding failed: \(reason)"
        case .downloadFailed(let reason):
            return "Image download failed: \(reason)"
        case .imageTooLarge(let pixelCount, let limit):
            return "Image too large: \(pixelCount) pixels (limit: \(limit))"
        case .downloadTooLarge(let byteCount, let limit):
            return "Image download too large: \(byteCount) bytes (limit: \(limit))"
        }
    }

    public var errorDescription: String? { description }
}

// MARK: - Platform Image Loader

/// The built-in image loader, decoding with the best facility available for
/// the current build.
///
/// Selection is by capability rather than a hard-coded platform list: when
/// `canImport(ImageIO)` holds (Apple platforms) it decodes via ImageIO,
/// gaining the system image codecs and colour management with no third-party
/// code, and turning a picture by its EXIF orientation as `NSImage` does;
/// otherwise it falls back to the bundled stb_image C library (`CSTBImage`).
/// Both paths produce straight-alpha, row-major RGBA, so the backends are
/// interchangeable.
///
/// Formats via the stb_image fallback: PNG, JPEG, GIF, BMP, TGA, HDR, PSD, PNM.
/// The ImageIO path additionally decodes every raster format the host OS
/// reads (HEIC, TIFF, WebP, …), and of a file holding several images (an
/// icon's sizes, a multi-resolution TIFF) the largest. On Apple platforms a
/// PDF is rasterised too, its first page at one pixel a point
/// (`decodePDF(_:maxPixelCount:)`); EPS is not read. On Windows the system's
/// own codecs decode first, through WIC (`decodeWithWIC(path:maxPixelCount:reducedBy:)`):
/// TIFF, WebP, HEIF and AVIF, JPEG XL and XR, ICO, DDS and camera raw files
/// besides the common ones, the largest of several images, and the EXIF
/// orientation, as ImageIO's; stb_image reads what WIC does not.
public struct PlatformImageLoader: ImageLoader {

    public init() {}

    public func loadImage(from path: String) throws -> RGBAImage {
        try loadImage(from: path, maxPixelCount: nil)
    }

    public func loadImage(from data: Data) throws -> RGBAImage {
        try loadImage(from: data, maxPixelCount: nil)
    }

    /// Loads an image from a file path with an optional pixel count limit.
    ///
    /// - Parameters:
    ///   - path: The absolute file path to the image.
    ///   - maxPixelCount: The maximum allowed total pixel count, or `nil` for no limit.
    /// - Returns: The decoded image as `RGBAImage`.
    /// - Throws: `ImageLoadError` if the file cannot be read, decoded, or exceeds the limit.
    public func loadImage(from path: String, maxPixelCount: Int?) throws -> RGBAImage {
        try Self.requireRegularFile(atPath: path)
        #if canImport(ImageIO)
            if let pdf = Self.pdfDocument(atPath: path) { return try decodePDF(pdf, maxPixelCount: maxPixelCount).image }
            return try decodeWithImageIO(
                CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
                describing: "image at \(path)", maxPixelCount: maxPixelCount
            ).image
        #elseif os(Windows)
            return try decodeOnWindows(path: path, maxPixelCount: maxPixelCount).image
        #else
            return try decodeWithSTB(data: Self.fileBytes(atPath: path), maxPixelCount: maxPixelCount).image
        #endif
    }

    /// Throws unless `path` names a regular file, its links followed.
    ///
    /// Only a regular file: opening a named pipe or a device to read waits for
    /// a writer that may never come, and a decode on the frame that draws it
    /// (a pipe reports 0 bytes, so it passes as a small file) froze the app,
    /// signals and all.
    static func requireRegularFile(atPath path: String) throws {
        guard FileManager.default.fileExists(atPath: path) else {
            throw ImageLoadError.fileNotFound(path)
        }
        guard file(atPath: path)?.attributes[.type] as? FileAttributeType == .typeRegular else {
            throw ImageLoadError.decodingFailed("\(path) is not a regular file")
        }
    }

    /// Loads an image from raw data with an optional pixel count limit.
    ///
    /// - Parameters:
    ///   - data: The image file data.
    ///   - maxPixelCount: The maximum allowed total pixel count, or `nil` for no limit.
    /// - Returns: The decoded image as `RGBAImage`.
    /// - Throws: `ImageLoadError` if the data cannot be decoded or exceeds the limit.
    public func loadImage(from data: Data, maxPixelCount: Int?) throws -> RGBAImage {
        #if canImport(ImageIO)
            if let pdf = Self.pdfDocument(data: data) { return try decodePDF(pdf, maxPixelCount: maxPixelCount).image }
            return try decodeWithImageIO(
                CGImageSourceCreateWithData(data as CFData, nil), describing: "image data",
                maxPixelCount: maxPixelCount
            ).image
        #elseif os(Windows)
            return try decodeOnWindows(data: data, maxPixelCount: maxPixelCount)
        #else
            return try decodeWithSTB(data: data, maxPixelCount: maxPixelCount).image
        #endif
    }
}

// MARK: - stb_image Inputs (platform-independent)

extension PlatformImageLoader {
    /// `byteCount` as the C `int` length `stbi_load_from_memory` takes,
    /// rejecting anything that does not fit.
    ///
    /// Deliberately NOT inside the `#if !canImport(ImageIO)` arm below, even
    /// though only that arm calls it: the ceiling comes from stb_image's own
    /// signature, not from the host, and a helper compiled only on non-Apple
    /// platforms could only be tested there. The conversion used to be
    /// `Int32(data.count)` — the trapping initialiser — so a payload over
    /// 2 GiB aborted the process, wrecking a terminal left in raw mode, where
    /// the ImageIO arm throws for the same input.
    static func stbLength(forByteCount byteCount: Int) throws -> Int32 {
        guard let length = Int32(exactly: byteCount) else {
            throw ImageLoadError.decodingFailed(
                "stb_image: \(byteCount) bytes exceeds the \(Int32.max) byte maximum")
        }
        return length
    }

    /// The bytes of the file at `path`, as an `ImageLoadError` rather than a
    /// Foundation error.
    ///
    /// Outside the `#if !canImport(ImageIO)` arm below for the same reason as
    /// ``stbLength(forByteCount:)``: a helper compiled only on non-Apple
    /// platforms could only be tested there.
    ///
    /// This is NOT about avoiding C, or about streaming: it is so that
    /// stb_image never opens a file itself. `stbi_load(path:)` opens it with
    /// the NARROW `fopen`, which on Windows decodes the bytes Swift hands it
    /// under the process ANSI codepage instead of UTF-8 — CP1252 by default,
    /// where the two UTF-8 bytes of `é` spell `Ã©`, so `café.png` is looked up
    /// as `cafÃ©.png` and a path `FileManager.fileExists(atPath:)` confirmed
    /// two statements earlier cannot be opened (`stbi_failure_reason()` says
    /// "can't fopen"). Codepage coverage is irrelevant; the encoding mismatch
    /// alone is enough. Reading the bytes here leaves Foundation, which goes
    /// through the wide Win32 API, as the single path resolver on every host.
    static func fileBytes(atPath path: String) throws -> Data {
        do {
            return try Data(contentsOf: URL(fileURLWithPath: path))
        } catch {
            throw ImageLoadError.decodingFailed("Could not read \(path): \(error)")
        }
    }
}

// MARK: - stb_image Backend (non-Apple platforms)

#if !canImport(ImageIO)
    extension PlatformImageLoader {

        /// The size of the picture in `data`, read from its header by
        /// stb_image with nothing decoded.
        ///
        /// - Throws: `ImageLoadError` for data stb_image cannot read, or of a
        ///   picture past `maxPixelCount`.
        static func stbDeclaredSize(of data: Data, maxPixelCount: Int?) throws -> (width: Int, height: Int) {
            let length = try stbLength(forByteCount: data.count)
            var width: Int32 = 0
            var height: Int32 = 0
            var channels: Int32 = 0
            let read: Int32 = unsafe data.withUnsafeBytes { buffer in
                guard let base = buffer.baseAddress else { return 0 }
                return unsafe stbi_info_from_memory(
                    base.assumingMemoryBound(to: UInt8.self), length, &width, &height, &channels)
            }
            guard read != 0, width > 0, height > 0 else {
                throw ImageLoadError.decodingFailed("stb_image: \(unsafe String(cString: stbi_failure_reason()))")
            }
            let (pixelCount, overflowed) = Int(width).multipliedReportingOverflow(by: Int(height))
            if let limit = maxPixelCount, overflowed || pixelCount > limit {
                throw ImageLoadError.imageTooLarge(pixelCount: overflowed ? Int.max : pixelCount, limit: limit)
            }
            return (Int(width), Int(height))
        }

        /// Decodes in-memory data with stb_image into straight-alpha, row-major
        /// RGBA, and the picture's size: at `reduction` (a power of two) of it
        /// each way, averaged down (``RGBAImage/reduced(by:)``) once it is
        /// decoded, stb_image having no way to decode a picture smaller.
        ///
        /// A picture past `maxPixelCount` is refused from its header
        /// (``stbDeclaredSize(of:maxPixelCount:)``) without decoding it, as
        /// ImageIO's arm refuses one: the limit is there to refuse the
        /// allocation, and checked after the decode it refused the picture
        /// only once stb_image had decoded all of it.
        func decodeWithSTB(
            data: Data, maxPixelCount: Int?, reducedBy reduction: Int = 1
        ) throws -> (image: RGBAImage, width: Int, height: Int) {
            if maxPixelCount != nil { _ = try Self.stbDeclaredSize(of: data, maxPixelCount: maxPixelCount) }

            var width: Int32 = 0
            var height: Int32 = 0
            var channels: Int32 = 0

            // Before the buffer is touched, because the conversion can fail and
            // the closure below cannot throw. See ``stbLength(forByteCount:)``.
            let length = try Self.stbLength(forByteCount: data.count)

            let rawPixels: UnsafeMutablePointer<UInt8>? = unsafe data.withUnsafeBytes { buffer in
                guard let baseAddress = buffer.baseAddress else { return nil }
                return unsafe stbi_load_from_memory(
                    baseAddress.assumingMemoryBound(to: UInt8.self),
                    length,
                    &width,
                    &height,
                    &channels,
                    4
                )
            }

            guard let pixels = unsafe rawPixels else {
                let reason = unsafe String(cString: stbi_failure_reason())
                throw ImageLoadError.decodingFailed("stb_image: \(reason)")
            }
            defer { unsafe stbi_image_free(pixels) }

            // Again, in case the decode and the header disagree.
            let pixelCount = Int(width) * Int(height)
            if let limit = maxPixelCount, pixelCount > limit {
                throw ImageLoadError.imageTooLarge(pixelCount: pixelCount, limit: limit)
            }

            let image = unsafe RGBAImage(rgbaBytes: pixels, width: Int(width), height: Int(height))
            return (image.reduced(by: reduction), Int(width), Int(height))
        }
    }
#endif

// MARK: - ImageIO Backend (Apple platforms)

#if canImport(ImageIO)
    extension PlatformImageLoader {

        /// A PDF's header, which a file of one begins with.
        private static let pdfHeader = Array("%PDF-".utf8)

        /// The PDF at `path`, or `nil` where the file is not one: its first bytes
        /// read, so another image's file costs one short read.
        static func pdfDocument(atPath path: String) -> CGPDFDocument? {
            guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
            defer { try? handle.close() }
            guard let head = try? handle.read(upToCount: pdfHeader.count), Array(head) == pdfHeader else {
                return nil
            }
            return CGPDFDocument(URL(fileURLWithPath: path) as CFURL)
        }

        /// The PDF `data` holds, or `nil` where it is not one.
        static func pdfDocument(data: Data) -> CGPDFDocument? {
            guard data.starts(with: pdfHeader), let provider = CGDataProvider(data: data as CFData) else {
                return nil
            }
            return CGPDFDocument(provider)
        }

        // The loader stopped importing AppKit under decisions B50 and B-D3M-4.
        /// A PDF's first page, rasterised at one pixel a point, turned as the page
        /// says, on a clear ground: what `NSImage` drew of one before this loader
        /// stopped importing AppKit, now through Core
        /// Graphics alone. At a pixel a point the image's natural size is its
        /// page's, in points, as SwiftUI's is.
        ///
        /// Rasterised at `reduction` (a power of two) of that each way, where
        /// it is wanted smaller; the size it comes back with is the page's.
        func decodePDF(
            _ document: CGPDFDocument, maxPixelCount: Int?, reducedBy reduction: Int = 1
        ) throws -> (image: RGBAImage, width: Int, height: Int) {
            let (page, width, height) = try Self.firstPage(of: document, maxPixelCount: maxPixelCount)
            let drawnWidth = max(1, (width + reduction - 1) / reduction)
            let drawnHeight = max(1, (height + reduction - 1) / reduction)
            guard let context = unsafe CGContext(
                data: nil, width: drawnWidth, height: drawnHeight, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { throw ImageLoadError.decodingFailed("PDF: no bitmap context") }
            let target = CGRect(x: 0, y: 0, width: drawnWidth, height: drawnHeight)
            context.concatenate(page.getDrawingTransform(.cropBox, rect: target, rotate: 0, preserveAspectRatio: true))
            context.drawPDFPage(page)
            guard let image = context.makeImage() else { throw ImageLoadError.decodingFailed("PDF: nothing drawn") }
            return (try decode(image, maxPixelCount: maxPixelCount), width, height)
        }

        /// A PDF's first page and its size at a pixel a point, turned as the
        /// page says — refused past `maxPixelCount`.
        static func firstPage(
            of document: CGPDFDocument, maxPixelCount: Int?
        ) throws -> (page: CGPDFPage, width: Int, height: Int) {
            guard let page = document.page(at: 1) else {
                throw ImageLoadError.decodingFailed("PDF has no pages")
            }
            let box = page.getBoxRect(.cropBox)
            let quarterTurns = (page.rotationAngle / 90 % 4 + 4) % 4
            let turned = quarterTurns % 2 == 1
            // `Int(clamping:)`, and the product checked: the box is the file's,
            // and a page of 1e20 points trapped `Int(_:)` (hunt 11-20 sweep).
            let width = Int(clamping: Double((turned ? box.height : box.width).rounded(.up)))
            let height = Int(clamping: Double((turned ? box.width : box.height).rounded(.up)))
            guard width > 0, height > 0 else { throw ImageLoadError.decodingFailed("PDF page is empty") }
            let (pixels, overflow) = width.multipliedReportingOverflow(by: height)
            if overflow { throw ImageLoadError.decodingFailed("PDF page is too large") }
            if let limit = maxPixelCount, pixels > limit {
                throw ImageLoadError.imageTooLarge(pixelCount: pixels, limit: limit)
            }
            return (page, width, height)
        }

        /// Decodes the largest image of an ImageIO source (see
        /// ``largestImage(in:)``) into straight-alpha, row-major RGBA (row 0 =
        /// top) via a CoreGraphics bitmap context, matching the stb_image
        /// fallback's pixel contract so the two backends are interchangeable.
        ///
        /// Turned by its EXIF orientation, as `NSImage` — this loader's backend
        /// until it had to stop importing AppKit — turns it: a plain
        /// `CGImageSourceCreateImageAtIndex` hands back the pixels as stored,
        /// so a portrait photograph from a phone came out on its side. Only an
        /// image that needs turning takes the thumbnail path, at its full size,
        /// which is the one ImageIO call that applies the transform.
        ///
        /// …or one wanted smaller: at `reduction` (a power of two) of its size
        /// each way, which ImageIO's thumbnail decodes straight to — a JPEG at
        /// a half, a quarter or an eighth from its own coefficients, never
        /// whole — so neither the picture kept nor the decode's peak is the
        /// full size. The size it comes back with is the picture's own, turned.
        func decodeWithImageIO(
            _ source: CGImageSource?, describing what: String, maxPixelCount: Int?, reducedBy reduction: Int = 1
        ) throws -> (image: RGBAImage, width: Int, height: Int) {
            guard let source, case let (index, properties)? = Self.largestImage(in: source, fitting: maxPixelCount) else {
                throw ImageLoadError.decodingFailed("ImageIO could not decode \(what)")
            }
            let (width, height, orientation) = try Self.declaredSize(properties, maxPixelCount: maxPixelCount)
            let image: CGImage?
            if orientation != 1 || reduction > 1, max(width, height) > 0 {
                let longest = (max(width, height) + reduction - 1) / reduction
                image = CGImageSourceCreateThumbnailAtIndex(
                    source, index,
                    [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: max(1, longest),
                    ] as CFDictionary)
            } else {
                image = CGImageSourceCreateImageAtIndex(source, index, nil)
            }
            guard let image else {
                throw ImageLoadError.decodingFailed("ImageIO could not decode \(what)")
            }
            // Orientations 5 to 8 turn the picture a quarter: its stored
            // width is its height as drawn.
            let turned = (5...8).contains(orientation)
            return (try decode(image, maxPixelCount: maxPixelCount), turned ? height : width, turned ? width : height)
        }

        /// The size an image's `properties` declare, as stored, and its EXIF
        /// orientation (1 where it states none) — refused past
        /// `maxPixelCount` before anything is drawn: a size declared too large
        /// is refused without decoding it.
        static func declaredSize(
            _ properties: [CFString: Any]?, maxPixelCount: Int?
        ) throws -> (width: Int, height: Int, orientation: UInt32) {
            let width = properties?[kCGImagePropertyPixelWidth] as? Int ?? 0
            let height = properties?[kCGImagePropertyPixelHeight] as? Int ?? 0
            let (declared, overflowed) = width.multipliedReportingOverflow(by: height)
            if let limit = maxPixelCount, overflowed || declared > limit {
                throw ImageLoadError.imageTooLarge(pixelCount: overflowed ? Int.max : declared, limit: limit)
            }
            return (width, height, properties?[kCGImagePropertyOrientation] as? UInt32 ?? 1)
        }

        /// The image of `source` with the most pixels, by its declared size,
        /// that `limit` allows, and its properties — `nil` if it holds none.
        ///
        /// A file can hold several images: an icon's sizes, a multi-resolution
        /// TIFF's, an animation's frames. ImageIO's first is whatever comes
        /// first in the file — often an icon's smallest — where `NSImage`, this
        /// loader's backend until it stopped importing AppKit, drew the
        /// representation that best matched the first's size at the display's
        /// scale: measured on a Mac whose display is at 2×, a TIFF of a
        /// 16 × 16 and a 64 × 32 image drew the 64 × 32 one. The largest is that choice made without
        /// a display to ask, and the most detail to scale down from. A tie
        /// keeps the primary image, else the earliest, so an animation shows
        /// its first frame and a HEIF its primary image.
        ///
        /// Under a pixel limit, an image within it beats any that is not, so an
        /// icon whose largest size is over the limit still draws its largest
        /// that fits, as decoding the first image did. Only when none fits is
        /// the largest chosen, for the caller to refuse.
        static func largestImage(
            in source: CGImageSource, fitting limit: Int?
        ) -> (Int, [CFString: Any]?)? {
            let count = CGImageSourceGetCount(source)
            guard count > 0 else { return nil }
            let primary = min(CGImageSourceGetPrimaryImageIndex(source), count - 1)
            func properties(_ index: Int) -> [CFString: Any]? {
                CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            }
            func area(_ properties: [CFString: Any]?) -> Int {
                let width = properties?[kCGImagePropertyPixelWidth] as? Int ?? 0
                let height = properties?[kCGImagePropertyPixelHeight] as? Int ?? 0
                let (area, overflowed) = width.multipliedReportingOverflow(by: height)
                return overflowed ? Int.max : area
            }
            var best = (primary, properties(primary))
            guard count > 1 else { return best }
            var bestArea = area(best.1)
            func fits(_ area: Int) -> Bool { limit.map { area <= $0 } ?? true }
            for index in 0..<count where index != primary {
                let candidate = properties(index)
                let candidateArea = area(candidate)
                let isBetter = fits(candidateArea) == fits(bestArea)
                    ? candidateArea > bestArea : fits(candidateArea)
                if isBetter {
                    best = (index, candidate)
                    bestArea = candidateArea
                }
            }
            return best
        }

        /// Decodes a `CGImage` into straight-alpha, row-major RGBA (row 0 =
        /// top), the pixel contract every backend meets.
        ///
        /// - Parameters:
        ///   - cgImage: The image to draw out.
        ///   - maxPixelCount: The most pixels to accept, or `nil` for any.
        /// - Returns: The image's pixels.
        package func decode(_ cgImage: CGImage, maxPixelCount: Int?) throws -> RGBAImage {
            let width = cgImage.width
            let height = cgImage.height
            let pixelCount = width * height
            if let limit = maxPixelCount, pixelCount > limit {
                throw ImageLoadError.imageTooLarge(pixelCount: pixelCount, limit: limit)
            }
            guard width > 0, height > 0 else {
                return RGBAImage(width: width, height: height, pixels: [])
            }

            return try rasterized(width: width, height: height) { context in
                context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
        }

        /// What `draw` draws on a clear ground of `width` × `height` pixels, as
        /// straight-alpha, row-major RGBA (row 0 = top). The context is Core
        /// Graphics' own way up: its origin is the bottom left.
        ///
        /// `draw` runs under ``StandardError/lock`` with stderr swallowed, so it
        /// must not write to stderr, nor rasterize anything itself.
        package func rasterized(width: Int, height: Int, _ draw: (CGContext) -> Void) throws -> RGBAImage {
            // Render into a known RGBA8, premultiplied-last, top-left-origin buffer.
            let bytesPerRow = width * 4
            var premultiplied = [UInt8](repeating: 0, count: height * bytesPerRow)
            let drew: Bool = premultiplied.withUnsafeMutableBytes { raw in
                guard let context = unsafe CGContext(
                    data: raw.baseAddress,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: bytesPerRow,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) else { return false }
                // CoreGraphics emits a benign one-time IOKit probe line to stderr
                // the first time it rasterizes an image in a VM (e.g.
                // "IOServiceMatching failed for: AppleM2ScalerParavirtDriver").
                // Harmless in a normal app, but a TUI owns the alternate screen,
                // so swallow stderr just around the draw — the only thing that
                // triggers it — and restore it immediately.
                Self.suppressingStandardError { draw(context) }
                return true
            }
            guard drew else {
                throw ImageLoadError.decodingFailed("Could not create RGBA bitmap context")
            }

            return RGBAImage(
                width: width,
                height: height,
                pixels: Self.straightAlphaPixels(from: premultiplied, count: width * height)
            )
        }

        /// Converts a premultiplied-last RGBA byte buffer to straight-alpha pixels.
        private static func straightAlphaPixels(from buffer: [UInt8], count: Int) -> [RGBA] {
            var pixels = [RGBA](repeating: RGBA(r: 0, g: 0, b: 0), count: count)
            for index in 0..<count {
                let offset = index * 4
                let alpha = buffer[offset + 3]
                switch alpha {
                case 0:
                    pixels[index] = RGBA(r: 0, g: 0, b: 0, a: 0)
                case 255:
                    pixels[index] = RGBA(
                        r: buffer[offset],
                        g: buffer[offset + 1],
                        b: buffer[offset + 2],
                        a: 255
                    )
                default:
                    let a = Int(alpha)
                    pixels[index] = RGBA(
                        r: UInt8(min(255, (Int(buffer[offset]) * 255 + a / 2) / a)),
                        g: UInt8(min(255, (Int(buffer[offset + 1]) * 255 + a / 2) / a)),
                        b: UInt8(min(255, (Int(buffer[offset + 2]) * 255 + a / 2) / a)),
                        a: alpha
                    )
                }
            }
            return pixels
        }

        /// Runs `body` with stderr (fd 2) temporarily redirected to `/dev/null`.
        ///
        /// Used to swallow the benign one-time IOKit probe line CoreGraphics
        /// writes to stderr during the first image rasterization in a VM, which
        /// would otherwise corrupt the alternate-screen TUI. The window is the
        /// single synchronous draw call; a concurrent stderr write (none is
        /// expected mid-render — the renderer writes stdout) would be lost.
        ///
        /// Internal (not private) as the test seam: the save/redirect/restore
        /// dance is what the race lives in, and the tests hammer it directly.
        ///
        /// Under ``StandardError/lock``, which serializes it in two ways. With
        /// another suppression: the file-descriptor table is process-global,
        /// and image decodes run concurrently (each load is `@concurrent`), so
        /// a second load's `dup` could capture fd 2 while a first had it pointed
        /// at `/dev/null`, and its "restore" then pinned stderr to the null
        /// device for the rest of the process. And with the framework's own
        /// writes to stderr: Darwin's `dup2` reserves fd 2 while it swaps it,
        /// and a write in that window fails with `EBADF`, which
        /// `FileHandle.write(_:)` raises (``StandardError``).
        ///
        /// `body` runs under the lock, because the redirect has to hold for as
        /// long as it runs, so it must not suppress again itself, nor write to
        /// stderr through ``StandardError``: the one in the product is a single
        /// Core Graphics draw into a bitmap.
        /// Runs `body` while no suppression can be under way: under the same lock,
        /// so what it reads of fd 2 is stderr's own. For tests, which must not
        /// reach into `TUICore` for the lock (a test target imports only the
        /// modules its own depends on directly).
        static func withStandardErrorSettled<T>(_ body: () -> T) -> T {
            StandardError.lock.withLock { _ in body() }
        }

        static func suppressingStandardError(_ body: () -> Void) {
            StandardError.lock.withLock { _ in
                unsafe fflush(stderr)
                let saved = dup(STDERR_FILENO)
                let devNull = unsafe open("/dev/null", O_WRONLY)
                if devNull >= 0 {
                    dup2(devNull, STDERR_FILENO)
                    close(devNull)
                }
                defer {
                    unsafe fflush(stderr)
                    if saved >= 0 {
                        dup2(saved, STDERR_FILENO)
                        close(saved)
                    }
                }
                body()
            }
        }
    }
#endif

// MARK: - URL Image Cache

/// A cache of the images downloaded from URLs and read from files, decoded,
/// bounded in bytes. A file's picture is kept under its path, size and
/// modification time, so an edited file is read again.
///
/// Not process-wide: each app has its own, which `Image` and `AsyncImage`
/// find through the environment, and `.urlImageCache(_:)` gives a subtree a
/// different one — a test's own, say, which nothing else can see. Outside an
/// app nothing is cached. (CLAUDE.md, No Singletons: a cache holding what an
/// app sees travels through the environment.)
///
/// Bounded by the bytes its images take, four a pixel: past ``byteLimit`` the
/// least recently used go first. A single image larger than the limit is not
/// kept at all. Thread-safe through an internal lock: a load decodes off the
/// main actor.
///
/// It is also where a loaded picture's pixels live. A view keeps the key and
/// which decode it drew (a few words), holds the pixels only while it is
/// drawn, and reads them back from here when it is drawn again — so a list
/// that keeps every row's state for as long as it lives, as SwiftUI's do,
/// holds at most this cache's bytes of pictures rather than every row's ever
/// drawn. A picture this cache let go of loads again when its view is next
/// drawn: a small file on that frame, a larger one or a URL in a task, the
/// view showing what it last drew meanwhile where it drew glyphs. A picture
/// with no cache to go to — made from pixels in memory, larger than the
/// limit, or drawn outside an app — stays with its view.
public final class URLImageCache: Sendable {
    // Each entry is filed with the decode it is (`ImageDecodeID`): a new one
    // for every image set, so a key whose picture was evicted and decoded
    // again is a different decode, though its name is the same.
    /// The bytes the cache keeps at most, by default: 64 MiB, about eleven
    /// full-HD pictures. The app's own cache keeps this many unless the
    /// environment variable `TUI_IMAGE_CACHE_SIZE` names another size.
    public static let defaultByteLimit = 64 << 20

    /// The bytes the app's own cache keeps at most: what the environment
    /// variable `TUI_IMAGE_CACHE_SIZE` says, if it names a size, otherwise
    /// ``defaultByteLimit``. A size is a whole number of bytes, or of KiB,
    /// MiB or GiB with a suffix: `K`, `M` or `G`, alone or followed by `B` or
    /// `iB`, in either case (`256M`, `1 GiB`). `0` keeps nothing. Anything
    /// else is ignored, as the other `TUI_` variables ignore what they do not
    /// understand.
    ///
    /// Only the app's own cache reads it: a cache an app makes for itself
    /// keeps the limit it was made with.
    package static let appByteLimit: Int =
        byteLimit(named: ProcessInfo.processInfo.environment["TUI_IMAGE_CACHE_SIZE"]) ?? defaultByteLimit

    /// The bytes `text` names, as `TUI_IMAGE_CACHE_SIZE` spells them, or `nil`
    /// if it names none. A size too large for an `Int` is `Int.max`: no bound.
    package static func byteLimit(named text: String?) -> Int? {
        guard let text = text?.lowercased() else { return nil }
        var number = Substring(text.trimmingCharacters(in: .whitespaces))
        var shift = 0
        for (place, letter) in ["k", "m", "g"].enumerated() {
            guard let unit = [letter + "ib", letter + "b", letter].first(where: number.hasSuffix) else { continue }
            number = number.dropLast(unit.count)
            shift = 10 * (place + 1)
            break
        }
        number = Substring(number.trimmingCharacters(in: .whitespaces))
        guard !number.isEmpty, number.allSatisfy({ $0.isASCII && $0.isWholeNumber }) else { return nil }
        // Digits too many for an `Int` name more than any bound could.
        guard let count = Int(number), count <= Int.max >> shift else { return Int.max }
        return count << shift
    }

    /// The bytes the cache keeps at most.
    public let byteLimit: Int

    private struct State {
        var entries: [String: (image: RGBAImage, lastUse: UInt64, decode: ImageDecodeID)] = [:]
        var bytes = 0
        var clock: UInt64 = 0
    }

    private let state = Mutex(State())

    /// Creates an empty cache that keeps at most `byteLimit` bytes of images.
    public init(byteLimit: Int = URLImageCache.defaultByteLimit) {
        self.byteLimit = max(0, byteLimit)
    }

    /// The bytes the cached images take now.
    public var byteCount: Int {
        state.withLock { $0.bytes }
    }

    /// Returns a cached image for the given URL string, or nil.
    public func get(_ urlString: String) -> RGBAImage? {
        entry(urlString)?.image
    }

    /// The image cached for `key` and which decode it is
    /// (``ImageDecodeID``), or `nil`: what a view that keeps only the key and
    /// the decode — not the pixels — reads its pixels back from while it
    /// draws. Counts as a use, as ``get(_:)`` does.
    package func entry(_ key: String) -> (image: RGBAImage, decode: ImageDecodeID)? {
        state.withLock { state in
            guard let entry = state.entries[key] else { return nil }
            state.clock &+= 1
            state.entries[key] = (entry.image, state.clock, entry.decode)
            return (entry.image, entry.decode)
        }
    }

    /// Stores an image in the cache for the given URL string, letting the
    /// least recently used go until it fits.
    public func set(_ urlString: String, image: RGBAImage) {
        _ = file(urlString, image: image, adopting: false)
    }

    /// Files `image` under `key`, letting the least recently used go until it
    /// fits, and returns the picture filed there: `image`, or with `adopting`
    /// the one already there, if there is one, which counts as a use.
    private func file(_ key: String, image: RGBAImage, adopting: Bool) -> RGBAImage {
        let cost = Self.cost(of: image)
        return state.withLock { state in
            if adopting, let held = state.entries[key] {
                state.clock &+= 1
                state.entries[key] = (held.image, state.clock, held.decode)
                return held.image
            }
            if let old = state.entries.removeValue(forKey: key) { state.bytes -= Self.cost(of: old.image) }
            guard cost <= byteLimit else { return image }
            while state.bytes + cost > byteLimit,
                let oldest = state.entries.min(by: { $0.value.lastUse < $1.value.lastUse })
            {
                state.entries.removeValue(forKey: oldest.key)
                state.bytes -= Self.cost(of: oldest.value.image)
            }
            state.clock &+= 1
            state.entries[key] = (image, state.clock, ImageDecodeID())
            state.bytes += cost
            return image
        }
    }

    /// What an image costs the cache: four bytes a pixel.
    private static func cost(of image: RGBAImage) -> Int {
        image.width * image.height * 4
    }

    // MARK: Joined Loads

    /// A load of one key under one pixel limit: loads of a key under
    /// different limits are not joined, as a load past one limit is refused
    /// where it is within another.
    struct LoadKey: Hashable, Sendable {
        let key: String
        let maxPixelCount: Int?
    }

    /// The loads under way, which a caller asking for the same key joins.
    private let loads = JoinedLoads<LoadKey, RGBAImage>()

    /// The frames of the animated files views play through this cache, shared
    /// by every view playing one file.
    package let animations = SharedAnimations()

    /// The picture for `key`: the one this cache holds, or the one `load`
    /// comes back with, filed here — `load` run once for every caller that
    /// asks for `key` under `maxPixelCount` while it runs (``JoinedLoads``).
    ///
    /// A caller cancelled while it waits throws `CancellationError` at once,
    /// and the load goes on for the others; it is cancelled itself only when
    /// every caller waiting on it has gone.
    ///
    /// What it hands back is not checked against `maxPixelCount`: a held
    /// picture another caller loaded under another limit is the caller's to
    /// check.
    package func joinedLoad(
        _ key: String, maxPixelCount: Int?, load: @escaping @Sendable () async throws -> RGBAImage
    ) async throws -> RGBAImage {
        try await loads.value(
            for: LoadKey(key: key, maxPixelCount: maxPixelCount), held: { get(key) },
            land: { [self] image in keep(key, image: image) }, load: load)
    }

    /// How many callers wait on a load of `key` under way, under any limit.
    package func loadersWaiting(on key: String) -> Int {
        loads.waiting { $0.key == key }
    }

    /// Files `image` under `key`, unless the cache holds a picture there
    /// already, and returns the picture it holds: `image`, the one already
    /// there, or — where it is too large to keep — `image` again.
    ///
    /// A load that lands where another's has landed first takes that one's
    /// decode, so every view of the picture draws one buffer, and the terminal
    /// is sent one picture. Filed over it, as ``set(_:image:)`` files, each
    /// view held a decode of its own, which the cache accounted for one of.
    package func keep(_ key: String, image: RGBAImage) -> RGBAImage {
        file(key, image: image, adopting: true)
    }
}

// MARK: - Cached Loading

extension PlatformImageLoader {
    /// The picture `cache` holds for `urlString`, or `nil` if it holds none:
    /// a lookup, with no download, that a view can make while it draws.
    ///
    /// - Throws: `ImageLoadError.imageTooLarge` for a held picture past
    ///   `maxPixelCount`.
    public func cachedImage(fromURL urlString: String, cache: URLImageCache?, maxPixelCount: Int?) throws -> RGBAImage? {
        if let path = Self.filePath(ofURL: urlString) {
            return try cachedImage(fromFile: path, cache: cache, maxPixelCount: maxPixelCount)
        }
        return try Self.clearingLimit(cache?.get(urlString), maxPixelCount: maxPixelCount)
    }

    /// The path a `file:` URL names, or `nil` for any other URL.
    ///
    /// Such a URL is loaded as the file it names, never fetched: `URLSession`
    /// on Linux has no `file:` protocol (the picture failed to load there),
    /// WebAssembly has no `URLSession` at all, and either way the file's own
    /// cache key (``cacheKey(forFile:)``) notices an edit, where a URL's key
    /// would hand back the picture as it was first read for good.
    static func filePath(ofURL urlString: String) -> String? {
        guard let url = URL(string: urlString), url.isFileURL else { return nil }
        return url.path
    }

    /// The picture `cache` holds for the file at `path` as the file is now —
    /// the same size, modified at the same moment — or `nil`: a lookup, with
    /// no decode, that a view can make while it draws, so a picture another
    /// view has shown draws on a new view's first frame instead of after a
    /// decode.
    ///
    /// - Throws: `ImageLoadError.imageTooLarge` for a held picture past
    ///   `maxPixelCount`.
    public func cachedImage(fromFile path: String, cache: URLImageCache?, maxPixelCount: Int?) throws -> RGBAImage? {
        guard let cache, let key = Self.cacheKey(forFile: path) else { return nil }
        return try Self.clearingLimit(cache.get(key), maxPixelCount: maxPixelCount)
    }

    /// Loads an image from a file, through `cache` when there is one: a file
    /// decoded once is kept, and handed back while the file is unchanged.
    ///
    /// - Parameters:
    ///   - path: The absolute file path to the image.
    ///   - cache: The image cache to use, or `nil` to cache nothing.
    ///   - maxPixelCount: The maximum allowed total pixel count, or `nil` for no limit.
    /// - Returns: The decoded image.
    /// - Throws: `ImageLoadError` if the file cannot be read, decoded, or exceeds the limit.
    public func loadImage(from path: String, cache: URLImageCache?, maxPixelCount: Int?) throws -> RGBAImage {
        // The key of the file as it is before it is read. One written while it
        // is decoded has another key after, and these pixels aren't its.
        guard let cache, let key = Self.cacheKey(forFile: path) else {
            return try loadImage(from: path, maxPixelCount: maxPixelCount)
        }
        if let cached = try Self.clearingLimit(cache.get(key), maxPixelCount: maxPixelCount) { return cached }
        // What another load of the file filed while this one decoded, if one
        // did, so the two views draw one picture (``URLImageCache/keep(_:image:)``).
        return cache.keep(key, image: try loadImage(from: path, maxPixelCount: maxPixelCount))
    }

    /// The key a file's picture is cached under: its path, size and
    /// modification time, so an edited file is decoded again rather than
    /// served as it was. `nil` for a file whose attributes cannot be read.
    ///
    /// A symbolic link's are those of the file it leads to, with its path: the
    /// link can be pointed at another of the same size and moment.
    package static func cacheKey(forFile path: String) -> String? {
        guard let file = file(atPath: path),
            let size = file.attributes[.size] as? NSNumber,
            let modified = file.attributes[.modificationDate] as? Date
        else { return nil }
        let link = file.linkedPath.map { ">" + $0 } ?? ""
        // A file URL, which no download's key can be.
        return "file://\(path)\(link)#\(size.int64Value)@\(modified.timeIntervalSinceReferenceDate)"
    }

    /// `image`, if it clears the caller's limit.
    ///
    /// A cache hit still has to clear it. The cache is keyed by the picture
    /// alone and shared by an app's views, but `maxPixelCount` comes from the
    /// environment and so differs from one view to the next — so without
    /// this, the FIRST load decides for everyone. A view with no limit warms
    /// the cache; a later view that asked for a strict one is handed the
    /// oversized image anyway, its limit not applying precisely because
    /// something else got there first. Whether an image is too big cannot
    /// depend on who arrived before you.
    private static func clearingLimit(_ image: RGBAImage?, maxPixelCount: Int?) throws -> RGBAImage? {
        guard let image else { return nil }
        let pixelCount = image.width * image.height
        if let limit = maxPixelCount, pixelCount > limit {
            throw ImageLoadError.imageTooLarge(pixelCount: pixelCount, limit: limit)
        }
        return image
    }
}

// MARK: - URL Image Loading

extension PlatformImageLoader {

    /// Loads an image from a URL, through `cache` when there is one.
    ///
    /// On first access the image is downloaded and kept in `cache`; later
    /// calls for the same URL with the same cache return the kept copy. With
    /// no cache, every call downloads.
    ///
    /// Calls for one URL through one cache while its download runs wait for
    /// that download rather than starting their own, so a page of
    /// rows showing one picture downloads and decodes it once. The download
    /// runs with the first caller's `timeout` and `maxDownloadByteCount`.
    ///
    /// A download given `maxDownloadByteCount` stops past it: one whose
    /// response declares a longer body is refused once its first bytes arrive,
    /// and one that declares none once it has sent more. It runs on a session
    /// of its own, whose delegate sees the body as it arrives, so it shares no
    /// connection with other downloads; one with no limit runs on
    /// `URLSession.shared`, which gathers the whole body, however long, before
    /// it hands any of it over.
    ///
    /// The download *suspends* — it never blocks the calling thread — and it
    /// honours cancellation: cancelling the enclosing task throws
    /// `CancellationError` promptly, rather than leaving the caller waiting out
    /// `timeout`, and cancels the transfer unless another caller is waiting
    /// on it.
    ///
    /// The label is `fromURL:` rather than `from:` because the two arguments
    /// this takes in practice — `(String, maxPixelCount:)` — are otherwise
    /// indistinguishable from the file-path overload's, `cache` and `timeout`
    /// both having defaults. Overload resolution silently preferred whichever
    /// was the better match in context, which for a *path* in an `async`
    /// function meant downloading it.
    ///
    /// - Parameters:
    ///   - urlString: The URL to download.
    ///   - cache: The image cache to use, or `nil` to cache nothing.
    ///   - timeout: The download timeout in seconds (default: 30).
    ///   - maxPixelCount: The maximum allowed total pixel count, or `nil` for no limit.
    ///   - maxDownloadByteCount: The most bytes the download may be, or `nil`
    ///     for no limit (the default). A file URL is read whatever it says.
    /// - Returns: The decoded image.
    /// - Throws: `CancellationError` if the task was cancelled; `ImageLoadError`
    ///   on network or decoding failure, or if the image or its download
    ///   exceeds its limit.
    public func loadImage(
        fromURL urlString: String,
        cache: URLImageCache? = nil,
        timeout: TimeInterval = 30,
        maxPixelCount: Int? = nil,
        maxDownloadByteCount: Int? = nil
    ) async throws -> RGBAImage {
        if let path = Self.filePath(ofURL: urlString) {
            try Task.checkCancellation()
            return try loadImage(from: path, cache: cache, maxPixelCount: maxPixelCount)
        }
        if let cached = try cachedImage(fromURL: urlString, cache: cache, maxPixelCount: maxPixelCount) {
            return cached
        }
        guard let cache else {
            return try await Self.downloadImage(
                fromURL: urlString, timeout: timeout, maxPixelCount: maxPixelCount, byteLimit: maxDownloadByteCount)
        }
        let image = try await cache.joinedLoad(urlString, maxPixelCount: maxPixelCount) {
            try await Self.downloadImage(
                fromURL: urlString, timeout: timeout, maxPixelCount: maxPixelCount, byteLimit: maxDownloadByteCount)
        }
        // Held already when this asked, where another caller loaded it under
        // another limit.
        return try Self.clearingLimit(image, maxPixelCount: maxPixelCount) ?? image
    }

    /// The picture at `urlString`, downloaded and decoded, with no cache.
    private static func downloadImage(
        fromURL urlString: String, timeout: TimeInterval, maxPixelCount: Int?, byteLimit: Int?
    ) async throws -> RGBAImage {
        #if !canImport(FoundationNetworking) && !canImport(Darwin)
            // No URL loading on this platform, and this is where that has to be
            // said. `URLSession` is in Foundation on Apple platforms and in
            // FoundationNetworking everywhere else that has it; WebAssembly's
            // wasip1 has neither, and could not use one anyway — it has no
            // sockets. Everything else about images works there: a file loads,
            // an `RGBAImage` handed over directly renders, and the cache above
            // still answers. Only the fetch is missing, so only the fetch says
            // so, at the moment it is asked for rather than by being absent
            // from the API and taking every caller's source with it.
            throw ImageLoadError.downloadFailed(
                "This platform has no URL loading, so images cannot be fetched over the network: \(urlString)")
        #else
        guard let url = URL(string: urlString) else {
            throw ImageLoadError.downloadFailed("Invalid URL: \(urlString)")
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = timeout

        let data: Data
        do {
            if let byteLimit {
                data = try await Self.download(request, byteLimit: byteLimit)
            } else {
                data = try await Self.download(request)
            }
        } catch let error as ImageLoadError {
            throw error
        } catch {
            // A cancelled transfer surfaces as `URLError.cancelled`; report it
            // as what it is so callers can tell "gave up on purpose" from
            // "the network failed" and skip publishing a stale failure.
            if Task.isCancelled { throw CancellationError() }
            throw ImageLoadError.downloadFailed(error.localizedDescription)
        }

        return try PlatformImageLoader().loadImage(from: data, maxPixelCount: maxPixelCount)
        #endif
    }

    #if canImport(FoundationNetworking) || canImport(Darwin)
    /// The failure `response` reports, or `nil` for a success or a response
    /// that is not HTTP's. Its body is no picture, whatever it holds: a server's
    /// 404 page went on to the decoder, which reported a picture that would not
    /// decode rather than one that was not there.
    static func httpFailure(of response: URLResponse?, for request: URLRequest) -> ImageLoadError? {
        guard let status = (response as? HTTPURLResponse)?.statusCode, !(200..<300).contains(status) else { return nil }
        let reason = HTTPURLResponse.localizedString(forStatusCode: status)
        return .downloadFailed("HTTP \(status) (\(reason)): \(request.url?.absoluteString ?? "")")
    }

    /// Runs one request to completion, bridging `URLSession`'s callback API to
    /// `async` — and structured cancellation to `URLSessionTask.cancel()`.
    ///
    /// The obvious spelling of this is a `DispatchSemaphore` around the
    /// callback, which is what this used to be. That parks a whole thread for
    /// the duration of the transfer, and the caller is on the cooperative
    /// pool, which has one thread per core: two slow images on a two-core
    /// machine and *nothing else* async makes progress until they finish or
    /// time out. Cancellation could not help, because a blocked thread cannot
    /// notice it.
    private static func download(_ request: URLRequest) async throws -> Data {
        let handle = URLTaskHandle()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                let task = URLSession.shared.dataTask(with: request) { data, response, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else if let failure = httpFailure(of: response, for: request) {
                        continuation.resume(throwing: failure)
                    } else if let data {
                        continuation.resume(returning: data)
                    } else {
                        continuation.resume(
                            throwing: ImageLoadError.downloadFailed("No data received"))
                    }
                }
                handle.adopt(task)
            }
        } onCancel: {
            handle.cancel()
        }
    }
    #endif
}

// MARK: - Decode Identity

/// Which decode a cached picture is: one object for each image a
/// ``URLImageCache`` files, compared by being that object.
///
/// A view that keeps a picture's cache key rather than its pixels keeps this
/// too, so that what it converted the pixels into — glyphs, a picture sent to
/// the terminal — is known to be of THESE pixels, without holding them: a
/// picture evicted and decoded again is another decode, though it is filed
/// under the same key, and an address cannot be reused while it is held.
package final class ImageDecodeID: Sendable {
    package init() {}
}
