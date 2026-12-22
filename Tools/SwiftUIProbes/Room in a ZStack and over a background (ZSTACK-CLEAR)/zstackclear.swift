// Probe: whether the room a view's padding, frame, spacer or word gap adds paints
// over what is beneath it, in a `ZStack` and over a `.background { }`, read back
// as pixels. `Padding in an overlay (LAUNCHER-5)` asks the same of `.overlay`.
//
// Each case is a 24 x 8 red ground with a blue 4 x 2 block over it, moved off the
// corner by what the case names: once as the last child of a `ZStack`, once as
// the base of a `.background { }` whose content is the ground. Every row of
// pixels is printed, top to bottom: `R` where the ground shows, `B` where the
// block does, `.` where neither.
//
//   export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
//   xcrun swiftc -parse-as-library -target arm64-apple-macos15.0 zstackclear.swift -o "$TMPDIR/zstackclear"
//   "$TMPDIR/zstackclear"
import AppKit
import SwiftUI

@MainActor
func render<V: View>(_ view: V, width: Int, height: Int) -> [UInt8] {
    let renderer = ImageRenderer(content: view.frame(width: CGFloat(width), height: CGFloat(height)))
    renderer.scale = 1
    renderer.isOpaque = false
    guard let image = renderer.cgImage else { fatalError("no image") }
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    let ctx = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    return bytes
}

func name(_ b: [UInt8], _ w: Int, _ x: Int, _ y: Int) -> String {
    let i = (y * w + x) * 4
    switch (b[i], b[i + 1], b[i + 2], b[i + 3]) {
    case (let r, let g, let bl, 255) where r > 200 && g < 60 && bl < 60: return "R"
    case (let r, let g, let bl, 255) where bl > 150 && bl > r && bl > g: return "B"
    case (_, _, _, 0): return "."
    default: return "?"
    }
}

@MainActor
func show(_ label: String, _ layer: some View) {
    let (w, h) = (24, 8)
    let ground = Color.red.frame(width: CGFloat(w), height: CGFloat(h))
    let views: [(String, AnyView)] = [
        ("ZStack", AnyView(ZStack(alignment: .topLeading) { ground; layer })),
        ("background", AnyView(
            layer.frame(width: CGFloat(w), height: CGFloat(h), alignment: .topLeading).background { ground })),
    ]
    for (kind, view) in views {
        let b = render(view, width: w, height: h)
        print("\(kind): \(label)".padding(toLength: 44, withPad: " ", startingAt: 0), (0..<h).map { y in
            (0..<w).map { name(b, w, $0, y) }.joined()
        }.joined(separator: " "))
    }
}

@main struct Probe { @MainActor static func main() {
    let block = Color.blue.frame(width: 4, height: 2)
    print("macOS=\(ProcessInfo.processInfo.operatingSystemVersionString)")
    show("block alone", block)
    show(".padding(3)", block.padding(3))
    show(".frame(width: 12, height: 6)", block.frame(width: 12, height: 6))
    show("HStack { Spacer; block }", HStack(spacing: 0) { Spacer(); block })
    show("HStack { block; 4 clear; block }", HStack(spacing: 4) { block; block })
    show("a clear colour over the block's row", ZStack(alignment: .topLeading) { block; Color.clear })
} }
