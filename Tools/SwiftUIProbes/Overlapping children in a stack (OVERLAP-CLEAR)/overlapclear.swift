// Probe: whether a later child of a stack whose negative spacing (or a grid's, or a
// `safeAreaInset`'s) pulls it over an earlier one paints the room it leaves clear
// over what is beneath, read back as pixels. `Room in a ZStack and over a background
// (ZSTACK-CLEAR)` asks the same of a `ZStack`.
//
// Each case is a red child and, pulled over it, a child of the same size that is
// clear but for a blue 4 x 2 block in its middle. `R` where the red shows, `B`
// where the block does, `.` where neither.
//
//   export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
//   xcrun swiftc -parse-as-library -target arm64-apple-macos15.0 overlapclear.swift -o "$TMPDIR/overlapclear"
//   "$TMPDIR/overlapclear"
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
func show(_ label: String, _ view: some View, width: Int, height: Int) {
    let b = render(view, width: width, height: height)
    print(label.padding(toLength: 40, withPad: " ", startingAt: 0), (0..<height).map { y in
        (0..<width).map { name(b, width, $0, y) }.joined()
    }.joined(separator: " "))
}

@main struct Probe { @MainActor static func main() {
    let red = Color.red.frame(width: 12, height: 4)
    let block = Color.blue.frame(width: 4, height: 2).frame(width: 12, height: 4)
    print("macOS=\(ProcessInfo.processInfo.operatingSystemVersionString)")
    show("VStack(spacing: -3)", VStack(spacing: -3) { red; block }, width: 12, height: 5)
    show("LazyVStack(spacing: -3)", LazyVStack(spacing: -3) { red; block }, width: 12, height: 5)
    show("HStack(spacing: -9)", HStack(spacing: -9) { red; block }, width: 15, height: 4)
    show("LazyHStack(spacing: -9)", LazyHStack(spacing: -9) { red; block }, width: 15, height: 4)
    show("Grid(verticalSpacing: -3)", Grid(horizontalSpacing: 0, verticalSpacing: -3) { GridRow { red }; GridRow { block } },
        width: 12, height: 5)
    show("Grid(horizontalSpacing: -9)", Grid(horizontalSpacing: -9, verticalSpacing: 0) { GridRow { red; block } },
        width: 15, height: 4)
    show("VStack, .padding(.top, -3)", VStack(spacing: 0) { red; block.padding(.top, -3) }, width: 12, height: 5)
    show("VStack, .offset(y: -3)", VStack(spacing: 0) { red; block.offset(y: -3) }, width: 12, height: 5)
    show("safeAreaInset(.bottom, spacing: -3)", red.safeAreaInset(edge: .bottom, spacing: -3) { block }, width: 12, height: 4)
} }
