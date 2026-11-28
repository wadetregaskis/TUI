// Probe: which SF Symbol SwiftUI draws for `Image(systemName: base).symbolVariant(v)` when `base` already
// carries a variant component (H-75, RICH-12). macOS 15.8, SDK 26.2.
//
// SwiftUI exposes no resolved name, so each case is rendered and its pixels compared with every name the
// case could plausibly mean, each drawn plainly: the stem with every subset of { slash, an enclosure, fill }
// in SF Symbols' order. A match prints its name; `(nothing)` is a transparent picture. Beside each candidate,
// `exists` is whether `NSImage(systemSymbolName:)` knows the name on this Mac.
//
// Build: xcrun swiftc -parse-as-library -target arm64-apple-macos15.0 variants.swift -o "$TMPDIR/variants"
//        "$TMPDIR/variants" | diff variants.out -
import AppKit
import SwiftUI

@MainActor
func pixels(_ view: some View) -> [UInt8] {
    let side = 48
    let renderer = ImageRenderer(
        content: view.font(.system(size: 32)).foregroundStyle(.black).frame(width: CGFloat(side), height: CGFloat(side)))
    renderer.scale = 1
    renderer.isOpaque = false
    guard let image = renderer.cgImage else { fatalError("no image") }
    var bytes = [UInt8](repeating: 0, count: side * side * 4)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(
        data: &bytes, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
    return bytes
}

/// The stem: `base` without its trailing variant components.
func stem(of base: String) -> String {
    var parts = base.split(separator: ".").map(String.init)
    while let last = parts.last, ["fill", "circle", "square", "rectangle", "slash"].contains(last), parts.count > 1 {
        parts.removeLast()
    }
    return parts.joined(separator: ".")
}

/// Every name the stem could carry, in SF Symbols' component order, plus the out-of-order spellings a plain
/// append would produce for this base.
func candidates(for base: String, suffix: String) -> [String] {
    let root = stem(of: base)
    var names: [String] = []
    for slash in ["", ".slash"] {
        for enclosure in ["", ".circle", ".square", ".rectangle"] {
            for fill in ["", ".fill"] {
                names.append(root + slash + enclosure + fill)
            }
        }
    }
    let appended = base + suffix
    if !names.contains(appended) { names.append(appended) }
    return names
}

struct Case {
    let base: String
    let variant: SymbolVariants
    let spelled: String
    let suffix: String
}

@main struct Probe {
    @MainActor static func main() {
        let cases: [Case] = [
            Case(base: "bell.fill", variant: .slash, spelled: ".slash", suffix: ".slash"),
            Case(base: "heart.circle", variant: .slash, spelled: ".slash", suffix: ".slash"),
            Case(base: "person", variant: .square.fill, spelled: ".square.fill", suffix: ".square.fill"),
            Case(base: "heart.circle.fill", variant: .slash, spelled: ".slash", suffix: ".slash"),
            Case(base: "star.fill", variant: .circle, spelled: ".circle", suffix: ".circle"),
            Case(base: "heart.fill", variant: .circle, spelled: ".circle", suffix: ".circle"),
            Case(base: "bell.slash", variant: .fill, spelled: ".fill", suffix: ".fill"),
            Case(base: "star.circle", variant: .fill, spelled: ".fill", suffix: ".fill"),
            Case(base: "bell.fill", variant: .fill, spelled: ".fill", suffix: ".fill"),
            Case(base: "person.circle", variant: .square, spelled: ".square", suffix: ".square"),
            Case(base: "star.circle", variant: .square, spelled: ".square", suffix: ".square"),
            Case(base: "person", variant: .square, spelled: ".square", suffix: ".square"),
            Case(base: "person", variant: .circle.fill, spelled: ".circle.fill", suffix: ".circle.fill"),
            Case(base: "heart", variant: .slash.circle, spelled: ".slash.circle", suffix: ".slash.circle"),
            Case(base: "trash", variant: .slash.fill, spelled: ".slash.fill", suffix: ".slash.fill"),
            Case(base: "speaker.wave.2", variant: .slash, spelled: ".slash", suffix: ".slash"),
            Case(base: "bell.fill", variant: .none, spelled: ".none", suffix: ""),
            // The order a miss drops components in: each of these names is absent, while the stem with
            // each part alone is present.
            Case(base: "person", variant: .slash.circle, spelled: ".slash.circle", suffix: ".slash.circle"),
            Case(base: "star", variant: .slash.square, spelled: ".slash.square", suffix: ".slash.square"),
            Case(base: "lock", variant: .slash.rectangle, spelled: ".slash.rectangle", suffix: ".slash.rectangle"),
            Case(base: "person", variant: .slash.circle.fill, spelled: ".slash.circle.fill",
                 suffix: ".slash.circle.fill"),
            Case(base: "star", variant: .slash.square.fill, spelled: ".slash.square.fill",
                 suffix: ".slash.square.fill"),
            Case(base: "speaker", variant: .slash.square.fill, spelled: ".slash.square.fill",
                 suffix: ".slash.square.fill"),
        ]
        let nothing = pixels(Color.clear)
        for item in cases {
            let drawn = pixels(Image(systemName: item.base).symbolVariant(item.variant))
            var matches: [String] = []
            if drawn == nothing { matches.append("(nothing)") }
            var known: [String] = []
            for name in candidates(for: item.base, suffix: item.suffix) {
                let exists = NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
                if exists { known.append(name) }
                if pixels(Image(systemName: name)) == drawn, exists { matches.append(name) }
            }
            print("\(item.base) + \(item.spelled) -> \(matches.isEmpty ? "(no candidate)" : matches.joined(separator: " = "))")
            print("    exists: \(known.joined(separator: " "))")
        }
    }
}
