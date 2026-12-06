// HUNT-EDITOR-WRITES probe: where a text view's scroll goes when the app edits its text above,
// below or across what is on screen, and what a SwiftUI TextEditor does when the app writes its
// binding.
//
// Part 1: NSTextView in an NSScrollView (TextKit 1 and TextKit 2), 100 lines "line 00".."line 99",
//         scrolled so line 40 is the first one visible, the caret on line 45 (on screen); then
//         a textStorage edit. Printed: the first line visible after, the clip view's origin, and
//         the selection.
// Part 1b: the same, the caret on the last line visible and 3 lines put in at the start: whether
//         the view follows the caret the edit carries below what is visible.
// Part 2: SwiftUI TextEditor(text:) over the same text, scrolled the same way through the
//         NSTextView it hosts, the caret on line 45; then the app writes the @State. The same
//         read-outs, plus the text's first line, to show the write took.
//
// Build: DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -swift-version 6 \
//          -parse-as-library editorscroll.swift -o "$TMPDIR/editorscroll" && "$TMPDIR/editorscroll"
import AppKit
import SwiftUI

let lines = (0..<100).map { String(format: "line %02d", $0) }
let original = lines.joined(separator: "\n")

@MainActor var keep: [NSWindow] = []
@MainActor func window(_ content: NSView) -> NSWindow {
    let size = CGSize(width: 300, height: 200)
    let w = NSWindow(contentRect: NSRect(origin: CGPoint(x: -5000, y: -5000), size: size),
                     styleMask: [.titled], backing: .buffered, defer: false)
    content.frame = NSRect(origin: .zero, size: size)
    w.contentView = content
    w.orderFrontRegardless()
    keep.append(w)
    content.layoutSubtreeIfNeeded()
    return w
}
@MainActor func spin(_ s: Double = 0.2) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
func r(_ n: NSRange) -> String { n.location == NSNotFound ? "{NotFound}" : "{\(n.location),\(n.length)}" }

@MainActor func find<T: NSView>(_ type: T.Type, in v: NSView) -> T? {
    if let t = v as? T { return t }
    for s in v.subviews { if let t = find(type, in: s) { return t } }
    return nil
}

/// The line (0-based) of the character at `offset` in `text`.
func line(of offset: Int, in text: String) -> Int {
    let ns = text as NSString
    var count = 0
    var index = 0
    while index < min(offset, ns.length) {
        if ns.character(at: index) == 10 { count += 1 }
        index += 1
    }
    return count
}

/// The first line whose glyphs show in the text view's visible rect, read through the layout
/// machinery the view uses.
@MainActor func firstVisibleLine(_ tv: NSTextView) -> Int {
    let visible = tv.visibleRect
    let point = CGPoint(x: 2, y: visible.minY + 1)
    let index = tv.characterIndexForInsertion(at: point)
    return line(of: index, in: tv.string)
}

/// Scrolls `tv` so line `top` is the first visible one, and puts the caret on line `caret`.
@MainActor func place(_ tv: NSTextView, top: Int, caret: Int) {
    let ns = tv.string as NSString
    let caretOffset = ns.range(of: String(format: "line %02d", caret)).location
    tv.setSelectedRange(NSRange(location: caretOffset, length: 0))
    spin(0.05)
    let topOffset = ns.range(of: String(format: "line %02d", top)).location
    let glyphRect: CGRect
    if let lm = tv.layoutManager {
        let glyphs = lm.glyphRange(forCharacterRange: NSRange(location: topOffset, length: 1), actualCharacterRange: nil)
        glyphRect = lm.boundingRect(forGlyphRange: glyphs, in: tv.textContainer!)
    } else {
        // TextKit 2: the fragment's frame.
        let tlm = tv.textLayoutManager!
        let content = tlm.textContentManager!
        let location = content.location(content.documentRange.location, offsetBy: topOffset)!
        tlm.ensureLayout(for: NSTextRange(location: location))
        glyphRect = tlm.textLayoutFragment(for: location)!.layoutFragmentFrame
    }
    let origin = CGPoint(x: 0, y: glyphRect.minY + tv.textContainerOrigin.y)
    tv.enclosingScrollView!.contentView.scroll(to: origin)
    tv.enclosingScrollView!.reflectScrolledClipView(tv.enclosingScrollView!.contentView)
    spin(0.05)
}

typealias Edit = (label: String, range: NSRange, with: String)

/// Byte-for-UTF-16 offsets: the text is ASCII.
func offset(ofLine n: Int) -> Int { lines.prefix(n).reduce(0) { $0 + $1.count + 1 } }

let edits: [Edit] = [
    ("insert 3 lines at the start", NSRange(location: 0, length: 0), "new A\nnew B\nnew C\n"),
    ("insert 3 lines just above the top line (before line 40)", NSRange(location: offset(ofLine: 40), length: 0), "new A\nnew B\nnew C\n"),
    ("delete lines 10-12 (above the top)", NSRange(location: offset(ofLine: 10), length: offset(ofLine: 13) - offset(ofLine: 10)), ""),
    ("insert 3 lines below the caret (before line 47)", NSRange(location: offset(ofLine: 47), length: 0), "new A\nnew B\nnew C\n"),
    ("append 3 lines at the end", NSRange(location: original.utf16.count, length: 0), "\nnew A\nnew B\nnew C"),
]

@MainActor func part1() {
    print("## Part 1: NSTextView in an NSScrollView, line 40 first visible, caret on line 45\n")
    print("| edit | TextKit | first visible before | after | clip origin y before | after | selection after (line) |")
    print("|---|---|---|---|---|---|---|")
    for edit in edits {
        for tk2 in [false, true] {
            let scroll = NSTextView.scrollableTextView()
            let tv: NSTextView
            if tk2 {
                tv = scroll.documentView as! NSTextView
            } else {
                // A TextKit 1 view in the same scroll view.
                let tk1 = NSTextView(usingTextLayoutManager: false)
                tk1.isVerticallyResizable = true
                tk1.autoresizingMask = [.width]
                tk1.textContainer?.widthTracksTextView = true
                scroll.documentView = tk1
                tv = tk1
            }
            tv.string = original
            let w = window(scroll)
            w.makeFirstResponder(tv)
            spin(0.05)
            place(tv, top: 40, caret: 45)
            let before = (firstVisibleLine(tv), scroll.contentView.bounds.origin.y)
            tv.textStorage!.replaceCharacters(in: edit.range, with: edit.with)
            spin(0.1)
            let after = (firstVisibleLine(tv), scroll.contentView.bounds.origin.y)
            let selection = tv.selectedRange()
            print("| \(edit.label) | \(tk2 ? 2 : 1) | \(before.0) | \(after.0) | \(before.1) | \(after.1) | \(r(selection)) (line \(line(of: selection.location, in: tv.string))) |")
        }
    }
    print()
}

/// Part 1b: the caret on the last line visible, the edit inserting lines above it, so the caret
/// it carries is below the visible rect: whether the view scrolls to it.
@MainActor func part1b() {
    print("## Part 1b: NSTextView, line 40 first visible, caret on the last line visible, 3 lines inserted at the start\n")
    print("| TextKit | last visible line before | caret line after | first visible after | last visible after | clip origin y before | after |")
    print("|---|---|---|---|---|---|---|")
    for tk2 in [false, true] {
        let scroll = NSTextView.scrollableTextView()
        let tv: NSTextView
        if tk2 {
            tv = scroll.documentView as! NSTextView
        } else {
            let tk1 = NSTextView(usingTextLayoutManager: false)
            tk1.isVerticallyResizable = true
            tk1.autoresizingMask = [.width]
            tk1.textContainer?.widthTracksTextView = true
            scroll.documentView = tk1
            tv = tk1
        }
        tv.string = original
        let w = window(scroll)
        w.makeFirstResponder(tv)
        spin(0.05)
        place(tv, top: 40, caret: 40)
        let last = lastVisibleLine(tv)
        place(tv, top: 40, caret: last)
        let originBefore = scroll.contentView.bounds.origin.y
        tv.textStorage!.replaceCharacters(in: NSRange(location: 0, length: 0), with: "new A\nnew B\nnew C\n")
        spin(0.1)
        let caretLine = line(of: tv.selectedRange().location, in: tv.string)
        print("| \(tk2 ? 2 : 1) | \(last) | \(caretLine) | \(firstVisibleLine(tv)) | \(lastVisibleLine(tv)) | \(originBefore) | \(scroll.contentView.bounds.origin.y) |")
    }
    print()
}

/// The last line whose glyphs show whole in the text view's visible rect.
@MainActor func lastVisibleLine(_ tv: NSTextView) -> Int {
    let visible = tv.visibleRect
    let index = tv.characterIndexForInsertion(at: CGPoint(x: 2, y: visible.maxY - 8))
    return line(of: index, in: tv.string)
}

@MainActor final class Model: ObservableObject {
    @Published var text = original
}

struct EditorView: View {
    @ObservedObject var model: Model
    var body: some View { TextEditor(text: $model.text) }
}

@MainActor func part2() {
    print("## Part 2: SwiftUI TextEditor(text:), line 40 first visible, caret on line 45, the app writes the text\n")
    print("| edit | first visible before | after | clip origin y before | after | selection after (line) | text's first line |")
    print("|---|---|---|---|---|---|---|")
    for edit in edits {
        let model = Model()
        let host = NSHostingView(rootView: EditorView(model: model))
        let w = window(host)
        spin(0.3)
        guard let tv = find(NSTextView.self, in: host) else { print("| \(edit.label) | no NSTextView |"); continue }
        w.makeFirstResponder(tv)
        spin(0.1)
        place(tv, top: 40, caret: 45)
        spin(0.1)
        let scroll = tv.enclosingScrollView!
        let before = (firstVisibleLine(tv), scroll.contentView.bounds.origin.y)
        model.text = (model.text as NSString).replacingCharacters(in: edit.range, with: edit.with)
        spin(0.3)
        let after = (firstVisibleLine(tv), scroll.contentView.bounds.origin.y)
        let selection = tv.selectedRange()
        let first = tv.string.split(separator: "\n", omittingEmptySubsequences: false).first.map(String.init) ?? ""
        print("| \(edit.label) | \(before.0) | \(after.0) | \(before.1) | \(after.1) | \(r(selection)) (line \(line(of: selection.location, in: tv.string))) | \(first) |")
    }
    print()
}

@main struct Probe {
    @MainActor static func main() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        print("macOS \(ProcessInfo.processInfo.operatingSystemVersionString)\n")
        part1()
        part1b()
        part2()
        exit(0)
    }
}
