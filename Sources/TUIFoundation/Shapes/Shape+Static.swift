//  🖥️ TUI — A Terminal UI framework for Swift
//  Shape+Static.swift
//
//  The built-in shapes by their leading-dot names: `.rect`, `.circle`,
//  `.capsule`, `.ellipse`, `.containerRelative` and the rounded rectangles.
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

extension Shape where Self == Rectangle {
    /// A rectangle that fills the frame it is given.
    public static var rect: Rectangle { Rectangle() }
}

extension Shape where Self == RoundedRectangle {
    /// A rectangle that fills its frame, its corners rounded by
    /// `cornerSize` across and down.
    ///
    /// - Parameters:
    ///   - cornerSize: The size of the corners.
    ///   - style: The corner style.
    public static func rect(cornerSize: CGSize, style: RoundedCornerStyle = .continuous) -> Self {
        RoundedRectangle(cornerSize: cornerSize, style: style)
    }

    /// A rectangle that fills its frame, every corner rounded by
    /// `cornerRadius`.
    ///
    /// - Parameters:
    ///   - cornerRadius: The radius of the corners.
    ///   - style: The corner style.
    public static func rect(cornerRadius: CGFloat, style: RoundedCornerStyle = .continuous) -> Self {
        RoundedRectangle(cornerRadius: cornerRadius, style: style)
    }
}

extension Shape where Self == UnevenRoundedRectangle {
    /// A rectangle that fills its frame, each corner rounded by its own
    /// radius from `cornerRadii`.
    ///
    /// - Parameters:
    ///   - cornerRadii: The radius of each corner.
    ///   - style: The corner style.
    public static func rect(cornerRadii: RectangleCornerRadii, style: RoundedCornerStyle = .continuous) -> Self {
        UnevenRoundedRectangle(cornerRadii: cornerRadii, style: style)
    }

    /// A rectangle that fills its frame, each corner rounded by its own
    /// radius. A corner left out stays square.
    ///
    /// - Parameters:
    ///   - topLeadingRadius: The radius of the top-leading corner.
    ///   - bottomLeadingRadius: The radius of the bottom-leading corner.
    ///   - bottomTrailingRadius: The radius of the bottom-trailing corner.
    ///   - topTrailingRadius: The radius of the top-trailing corner.
    ///   - style: The corner style.
    public static func rect(
        topLeadingRadius: CGFloat = 0, bottomLeadingRadius: CGFloat = 0, bottomTrailingRadius: CGFloat = 0,
        topTrailingRadius: CGFloat = 0, style: RoundedCornerStyle = .continuous
    ) -> Self {
        UnevenRoundedRectangle(
            topLeadingRadius: topLeadingRadius, bottomLeadingRadius: bottomLeadingRadius,
            bottomTrailingRadius: bottomTrailingRadius, topTrailingRadius: topTrailingRadius, style: style)
    }
}

extension Shape where Self == Capsule {
    /// A rectangle with fully rounded ends, filling the frame it is given.
    public static var capsule: Capsule { Capsule() }

    /// A rectangle with fully rounded ends, filling its frame, whose curves
    /// follow `style`.
    ///
    /// - Parameter style: The corner style.
    public static func capsule(style: RoundedCornerStyle) -> Self {
        Capsule(style: style)
    }
}

extension Shape where Self == Circle {
    /// The largest circle that fits its frame, in the middle of it.
    public static var circle: Circle { Circle() }
}

extension Shape where Self == Ellipse {
    /// An ellipse that touches all four sides of its frame.
    public static var ellipse: Ellipse { Ellipse() }
}

extension Shape where Self == ContainerRelativeShape {
    /// The shape of the container this sits in, inset to this view's frame.
    /// Where no container has set a shape, it is a plain rectangle.
    public static var containerRelative: ContainerRelativeShape { ContainerRelativeShape() }
}
