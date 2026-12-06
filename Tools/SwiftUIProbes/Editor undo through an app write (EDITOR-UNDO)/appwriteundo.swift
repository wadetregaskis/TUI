// EDITOR-UNDO probe: what a SwiftUI TextEditor's and TextField's undo does after the app writes
// the text they are bound to.
//
// A window (an NSHostingView in an NSWindow) holds `TextEditor(text:)` or `TextField(text:)` over
// an @Observable model, and a second TextField to take the focus. The text starts "ONE TWO THREE".
// Text is typed through the hosted NSTextView (the field's field editor for a TextField) as the
// keyboard's insertText does: "abc" at the end, then the caret is put at the start and "xyz"
// typed, so there are two typing steps ("xyzONE TWO THREEabc"). Then, per case:
//
//   none      no app write
//   a-mid     the app replaces "TWO" with "2": after the newest step, before the older one
//   a-start   the app puts ">> " in at the start: before both steps
//   b         no write after the typing, but an onChange normaliser uppercases the text, so each
//             typed letter is rewritten by the app as it lands ("xyz" becomes "XYZ")
//   b-end     the normaliser, the typing only at the end: "abc" becomes "ABC"
//   c         the app replaces the whole text with "replaced"
//   d         the focus goes to the other field, the app replaces "TWO" with "2", the focus comes
//             back to the control
//   e         one undo first (the "xyz" goes), then the app replaces "TWO" with "2": the redo
//
// After the write: undo, undo again, then redo, each sent as ⌘Z / ⇧⌘Z are (`undo:` / `redo:` up
// the responder chain from the first responder, to the undo manager the text view uses), three
// undos for b-end. Printed after each: the model's text, the control's text, its selection, and
// canUndo / canRedo of the text view's undo manager. For a TextField, last, the focus moves to the
// other field and the model is read again: whether what the field's undo did reaches the binding.
// Each case runs in a child process of its own, so an undo that raises (a stale range) shows as a
// crash, not the end.
//
// Build: DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -swift-version 6 \
//          -parse-as-library -target arm64-apple-macos15.0 appwriteundo.swift -o "$TMPDIR/appwriteundo" \
//          && "$TMPDIR/appwriteundo"
import AppKit
import SwiftUI

@MainActor @Observable final class Model {
    var text = "ONE TWO THREE"
    var other = ""
}

struct Root: View {
    @Bindable var model: Model
    let field: Bool
    let uppercase: Bool
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        VStack {
            if field {
                TextField("field", text: $model.text).frame(width: 300)
            } else {
                TextEditor(text: $model.text).frame(width: 300, height: 100)
            }
            TextField("other", text: $model.other).frame(width: 300)
        }
        .frame(width: 400, height: 200)
        .onChange(of: model.text) { _, new in
            if uppercase, new != new.uppercased() { model.text = new.uppercased() }
        }
        .onAppear { Seen.undoManager = undoManager }
    }
}

@MainActor enum Seen {
    static var undoManager: UndoManager?
}

@MainActor func turn(_ seconds: Double = 0.05) {
    RunLoop.main.run(until: Date().addingTimeInterval(seconds))
}

@MainActor func all<T: NSView>(_ type: T.Type, in view: NSView) -> [T] {
    ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { all(type, in: $0) }
}

func r(_ n: NSRange) -> String { n.location == NSNotFound ? "{NotFound}" : "{\(n.location),\(n.length)}" }

@MainActor final class Harness {
    let model = Model()
    let window: NSWindow
    let field: Bool
    var control: NSView!

    init(field: Bool, uppercase: Bool) {
        self.field = field
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.contentView = NSHostingView(rootView: Root(model: model, field: field, uppercase: uppercase))
        window.makeKeyAndOrderFront(nil)
        turn(0.3)
        if field {
            control = all(NSTextField.self, in: window.contentView!).filter(\.isEditable).first
        } else {
            control = all(NSTextView.self, in: window.contentView!).first
        }
    }

    var otherField: NSTextField {
        all(NSTextField.self, in: window.contentView!).filter(\.isEditable).last!
    }

    /// The text view typing goes to: the editor's own, or the field's field editor.
    var textView: NSTextView? {
        if field {
            let responder = window.firstResponder as? NSTextView
            return responder?.delegate === control ? responder : nil
        }
        return control as? NSTextView
    }

    func focus() {
        window.makeFirstResponder(control)
        turn()
    }

    func type(_ string: String) {
        for character in string {
            textView!.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0))
            turn()
        }
    }

    func caret(at location: Int) {
        textView!.setSelectedRange(NSRange(location: location, length: 0))
        turn()
    }

    /// Sends `selector` as the menu's ⌘Z / ⇧⌘Z do: up the responder chain from the first responder.
    func send(_ selector: String) -> Bool {
        let sent = (window.firstResponder ?? window).tryToPerform(Selector((selector)), with: nil)
        turn(0.3)
        return sent
    }

    func state(_ label: String) {
        let manager = textView?.undoManager ?? window.undoManager
        let shown = textView?.string ?? (control as? NSTextField)?.stringValue ?? "?"
        let selection = textView.map { r($0.selectedRange()) } ?? "(not editing)"
        print(
            "| \(label) | \(model.text.debugDescription) | \(shown.debugDescription) | \(selection) | "
                + "\(manager?.canUndo ?? false) | \(manager?.canRedo ?? false) |")
    }
}

@MainActor func run(field: Bool, scenario: String) {
    let h = Harness(field: field, uppercase: scenario.hasPrefix("b"))
    h.focus()
    let tv = h.textView
    print("text view: \(tv.map { String(describing: type(of: $0)) } ?? "none"); "
        + "its undo manager is the window's: \(tv?.undoManager === h.window.undoManager); "
        + "the window's is \\.undoManager: \(h.window.undoManager === Seen.undoManager); "
        + "allowsUndo \(tv?.allowsUndo ?? false)\n")
    print("| step | model text | control text | selection | canUndo | canRedo |")
    print("|---|---|---|---|---|---|")
    h.caret(at: (h.textView!.string as NSString).length)
    h.type("abc")
    if scenario != "b-end" {
        h.caret(at: 0)
        h.type("xyz")
    }
    h.state("typed")
    switch scenario {
    case "a-mid": h.model.text = h.model.text.replacingOccurrences(of: "TWO", with: "2")
    case "a-start": h.model.text = ">> " + h.model.text
    case "c": h.model.text = "replaced"
    case "d":
        h.window.makeFirstResponder(h.otherField)
        turn()
        h.state("focus moved away")
        h.model.text = h.model.text.replacingOccurrences(of: "TWO", with: "2")
        turn(0.3)
        h.state("app wrote")
        h.focus()
    case "e":
        h.state("undo (sent \(h.send("undo:")))")
        h.model.text = h.model.text.replacingOccurrences(of: "TWO", with: "2")
    default: break
    }
    turn(0.3)
    if !["none", "b", "b-end"].contains(scenario) { h.state(scenario == "d" ? "focus back" : "app wrote") }
    if scenario != "e" {
        for _ in 0..<(scenario == "b-end" ? 3 : 2) { h.state("undo (sent \(h.send("undo:")))") }
    }
    h.state("redo (sent \(h.send("redo:")))")
    if scenario == "e" { h.state("redo (sent \(h.send("redo:")))") }
    if field {
        h.window.makeFirstResponder(h.otherField)
        turn(0.3)
        h.state("focus moved away")
    }
}

@main struct Probe {
    static func main() {
        MainActor.assumeIsolated {
            let arguments = CommandLine.arguments
            if arguments.count == 3 {
                let app = NSApplication.shared
                app.setActivationPolicy(.accessory)
                run(field: arguments[1] == "field", scenario: arguments[2])
                exit(0)
            }
            print("macOS \(ProcessInfo.processInfo.operatingSystemVersionString)\n")
            let titles = [
                "none": "no app write",
                "a-mid": "the app replaces \"TWO\" with \"2\" (after the newest step, before the older)",
                "a-start": "the app puts \">> \" in at the start (before both steps)",
                "b": "an onChange normaliser uppercases what is typed",
                "b-end": "the normaliser, \"abc\" typed at the end only",
                "c": "the app replaces the whole text with \"replaced\"",
                "d": "the focus elsewhere, the app replaces \"TWO\" with \"2\", the focus back",
                "e": "one undo, then the app replaces \"TWO\" with \"2\", then redo twice",
            ]
            for control in ["editor", "field"] {
                for scenario in ["none", "a-mid", "a-start", "b", "b-end", "c", "d", "e"] {
                    print("## \(control == "editor" ? "TextEditor" : "TextField"), \(scenario): \(titles[scenario]!)\n")
                    let child = Process()
                    child.executableURL = URL(fileURLWithPath: arguments[0])
                    child.arguments = [control, scenario]
                    let pipe = Pipe()
                    let errors = Pipe()
                    child.standardOutput = pipe
                    child.standardError = errors
                    try! child.run()
                    let output = pipe.fileHandleForReading.readDataToEndOfFile()
                    let errorText = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                    child.waitUntilExit()
                    print(String(decoding: output, as: UTF8.self), terminator: "")
                    if child.terminationReason == .uncaughtSignal {
                        // The exception's reason, its name and message, as AppKit logs it.
                        let reason = errorText.split(separator: "\n").first { $0.contains("reason:") }
                            .map { $0.split(separator: "reason:", maxSplits: 1).last.map(String.init) ?? "" } ?? ""
                        print("| (the next step crashed: signal \(child.terminationStatus);\(reason)) |")
                    }
                    print()
                }
            }
        }
    }
}
