// Probe: whether the room a layer's padding, frame or spacer adds paints over the
// view under it, read back as pixels (fun's launcher, TUI-FEEDBACK.md "The
// launcher's grid", item 5).
//
// Each case is a 24 × 8 red base with a blue 4 × 2 block laid over it in an
// `.overlay(alignment: .topLeading)`, moved off the corner by the modifier the
// case names. Every row of pixels is printed, top to bottom: `R` where the base
// shows, `B` where the block does, `.` where neither (nothing drawn).
//
//   export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
//   xcrun swiftc -parse-as-library -target arm64-apple-macos15.0 overlaypad.swift -o "$TMPDIR/overlaypad"
//   "$TMPDIR/overlaypad"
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
    let view = Color.red.frame(width: CGFloat(w), height: CGFloat(h)).overlay(alignment: .topLeading) { layer }
    let b = render(view, width: w, height: h)
    print(label.padding(toLength: 44, withPad: " ", startingAt: 0), (0..<h).map { y in
        (0..<w).map { name(b, w, $0, y) }.joined()
    }.joined(separator: " "))
}

@main struct Probe { @MainActor static func main() {
    let block = Color.blue.frame(width: 4, height: 2)
    print("macOS=\(ProcessInfo.processInfo.operatingSystemVersionString)")
    show("block alone", block)
    show(".padding(.top, 1).padding(.leading, 2)", block.padding(.top, 1).padding(.leading, 2))
    show(".padding(3)", block.padding(3))
    show(".offset(x: 2, y: 1)", block.offset(x: 2, y: 1))
    show(".frame(width: 12, height: 6) centred", block.frame(width: 12, height: 6))
    show("HStack { Spacer; block }", HStack(spacing: 0) { Spacer(); block })
    show("VStack { block; Color.clear 2 high }", VStack(spacing: 0) { block; Color.clear.frame(height: 2) })
} }
