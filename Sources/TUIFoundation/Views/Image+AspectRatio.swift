//  🖥️ TUI — A Terminal UI framework for Swift
//  Image+AspectRatio.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation

// MARK: - EnvironmentValues

extension EnvironmentValues {
    /// Environment key for the image content mode.
    fileprivate struct ImageContentModeKey: EnvironmentKey {
        static let defaultValue: ContentMode? = nil
    }

    /// The content mode for image scaling: the one
    /// ``View/aspectRatio(_:contentMode:)`` set, or `.fit`.
    package var imageContentMode: ContentMode {
        get { self[ImageContentModeKey.self] ?? .fit }
        set { self[ImageContentModeKey.self] = newValue }
    }

    /// The content mode a modifier set, or `nil` where none did: a resizable
    /// image stretches to its frame unless one did — see
    /// ``Image/resizable(capInsets:resizingMode:)``.
    package var imageExplicitContentMode: ContentMode? {
        self[ImageContentModeKey.self]
    }

    /// Environment key for an explicit aspect ratio override.
    fileprivate struct ImageAspectRatioKey: EnvironmentKey {
        static let defaultValue: Double? = nil
    }

    /// An explicit aspect ratio override for images (width/height).
    ///
    /// When `nil`, the source image's natural aspect ratio is used.
    package var imageAspectRatio: Double? {
        get { self[ImageAspectRatioKey.self] }
        set { self[ImageAspectRatioKey.self] = newValue }
    }

    /// Environment key for the view the aspect ratio in force is written on.
    fileprivate struct ImageAspectOwnerKey: EnvironmentKey {
        static let defaultValue: ViewIdentity? = nil
    }

    /// The view ``imageContentMode`` and ``imageAspectRatio`` are written on,
    /// noted by the modifier as it lays that view out, or `nil` where none
    /// was. They are for the image that view is, and for no other below it
    /// (``RenderContext/keepingOwnImageAspect()``).
    fileprivate(set) var imageAspectOwner: ViewIdentity? {
        get { self[ImageAspectOwnerKey.self] }
        set { self[ImageAspectOwnerKey.self] = newValue }
    }
}

extension RenderContext {
    /// This context for the content of an `aspectRatio(_:contentMode:)`
    /// written here: what it says of an image is for the one written here.
    func owningImageAspect() -> RenderContext {
        var own = self
        own.environment.imageAspectOwner = identity
        return own
    }

    /// This context for an image to lay itself out and draw in: with the
    /// aspect ratio in force only where it is written on the image, or on a
    /// view that is nothing but the image, such as an app's own whose body it
    /// is. One written on a stack, a background's or an overlay's view shapes
    /// that view, and an image inside is laid out as if there were none, as
    /// SwiftUI's is, though it be the only view the stack holds.
    package func keepingOwnImageAspect() -> RenderContext {
        guard let owner = environment.imageAspectOwner,
            !identity.isDirectDescent(from: owner, withoutEntering: { $0 is any ImageAspectEnding.Type })
        else { return self }
        var own = self
        own.endImageAspect()
        return own
    }

    /// Ends the aspect ratio in force for the images below, in the context a
    /// container gives its content. For one that is not always a step of its
    /// own on the way to them, and so cannot be an ``ImageAspectEnding``.
    ///
    /// Writes only what is set, which is seldom.
    mutating func endImageAspect() {
        guard environment.imageAspectOwner != nil else { return }
        environment[EnvironmentValues.ImageContentModeKey.self] = nil
        environment[EnvironmentValues.ImageAspectRatioKey.self] = nil
        environment[EnvironmentValues.ImageAspectOwnerKey.self] = nil
    }
}

/// The core of a container that an `aspectRatio(_:contentMode:)` shapes as a
/// whole: written on it, the ratio is no image's inside.
///
/// A container of one view takes no sibling step to it, so the identity's
/// steps alone do not tell a stack round an image from an app's view whose
/// body is one. Only for a core that is always its public view's whole body,
/// and so always a step of its own: asked of the steps, it costs the
/// containers nothing. Any other calls ``RenderContext/endImageAspect()``.
package protocol ImageAspectEnding {}

extension _VStackCore: ImageAspectEnding {}
extension _HStackCore: ImageAspectEnding {}
extension _ZStackCore: ImageAspectEnding {}

// MARK: - View Modifiers

extension View {
    /// Constrains this view's dimensions to the given aspect ratio.
    ///
    /// Offers the view the largest size of the ratio that fits what this is
    /// offered (`.fit`), or the smallest that covers it (`.fill`), and takes
    /// what the view makes of it — as SwiftUI does, for any view:
    ///
    /// ```swift
    /// Color.blue.aspectRatio(16.0 / 9.0, contentMode: .fit)
    ///
    /// Image(.file("photo.png"))
    ///     .resizable()
    ///     .scaledToFit()
    /// ```
    ///
    /// The ratio is width over height in points, as SwiftUI's is; a cell is
    /// taller than it is wide (``EnvironmentValues/imageCellAspect``), so a
    /// square is about twice as many columns as rows. With `nil`, the view's own
    /// ideal size gives the ratio — an image's, its picture's. A view that does
    /// not take what it is offered, such as `Text`, keeps its size. A terminal
    /// has nothing outside a view to draw into, so a fill larger than its space
    /// is cut to it, centred, rather than drawn past it.
    ///
    /// - Parameters:
    ///   - aspectRatio: The ratio of width to height to use for the resulting
    ///     view, or `nil` to keep the view's own.
    ///   - contentMode: Whether this view fits or fills the space it is
    ///     offered.
    /// - Returns: A view that constrains this view's dimensions to the given
    ///   aspect ratio and content mode.
    nonisolated public func aspectRatio(_ aspectRatio: Double? = nil, contentMode: ContentMode) -> some View {
        // A ratio that is not a positive number is none; one finite but past
        // what a box of cells can show — 1e-300, 1e18 — is held to one cell
        // by `Int.statedLengthLimit`. Unheld, it reached the image inside as
        // a height no conversion could take.
        let limit = Double(Int.statedLengthLimit)
        let aspectRatio = aspectRatio.flatMap { $0.isFinite && $0 > 0 ? min(max($0, 1 / limit), limit) : nil }
        // The layout is SwiftUI's, for any view (`_AspectRatioView`). The
        // environment still tells an image inside how it fills the box it is
        // given: a resizable image stretches unless a content mode is set.
        return _AspectRatioView(content: self, aspectRatio: aspectRatio, contentMode: contentMode)
            .environment(\.imageContentMode, contentMode)
            .environment(\.imageAspectRatio, aspectRatio)
    }

    /// Scales this view to fit within the space it is offered, keeping its
    /// own aspect ratio.
    ///
    /// Equivalent to `.aspectRatio(contentMode: .fit)`.
    ///
    /// - Returns: A view that scales to fit.
    nonisolated public func scaledToFit() -> some View {
        // This IS the modern spelling SwiftLint's rule points callers to; it is
        // defined in terms of the general modifier, so the rule's advice does
        // not apply to its own definition. The rule autocorrects, too: without
        // the disable below, `swiftlint --fix` rewrites the body into a call to
        // `scaledToFit()` itself, which does not compile — an opaque return
        // type with nothing to infer it from.
        // swiftlint:disable:next legacy_swiftui_aspect_ratio
        aspectRatio(contentMode: .fit)
    }

    /// Scales this view to fill the space it is offered, keeping its own
    /// aspect ratio; what lies past that space is cut to it.
    ///
    /// Equivalent to `.aspectRatio(contentMode: .fill)`.
    ///
    /// - Returns: A view that scales to fill.
    nonisolated public func scaledToFill() -> some View {
        // This IS the modern spelling SwiftLint's rule points callers to; it is
        // defined in terms of the general modifier, so the rule's advice does
        // not apply to its own definition. The rule autocorrects, too: without
        // the disable below, `swiftlint --fix` rewrites the body into a call to
        // `scaledToFill()` itself, which does not compile — an opaque return
        // type with nothing to infer it from.
        // swiftlint:disable:next legacy_swiftui_aspect_ratio
        aspectRatio(contentMode: .fill)
    }
}
