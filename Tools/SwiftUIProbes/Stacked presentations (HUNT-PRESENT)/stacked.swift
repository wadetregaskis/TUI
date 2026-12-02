import AppKit
import SwiftUI

// Stacked presentations on macOS (bug hunt HUNT-PRESENT, 2026-12-01): a sheet
// presented from a sheet, and an alert from a sheet. What happens to the inner
// one when the OUTER is dismissed by its binding while the inner is up; which
// onAppear/onDisappear/onDismiss run, in what order; whether the inner comes
// back when the outer is presented again with the inner's flag still set; and
// whether each level's `@State` (a serial taken when the state is made) is kept
// or made again.
//
//   export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
//   xcrun swiftc -parse-as-library -target arm64-apple-macos15.0 stacked.swift -o "$TMPDIR/stacked"
//   "$TMPDIR/stacked"

@MainActor enum Log {
    static var lines: [String] = []
    static var serial = 0
    static func add(_ line: String) { lines.append(line) }
    static func next() -> Int {
        serial += 1
        return serial
    }
}

@MainActor final class Model: ObservableObject {
    @Published var outer = false
    @Published var inner = false
    @Published var alert = false
    @Published var confirm = false
    @Published var popover = false
    @Published var cover = false
    @Published var reversed = false
}

/// The outer sheet with its alert written BEFORE its inner sheet (the other
/// order from `OuterContent`'s).
struct ReversedOuterContent: View {
    @ObservedObject var m: Model
    var body: some View {
        Text("reversed outer")
            .frame(width: 300, height: 200)
            .alert("Alert", isPresented: $m.alert) {
                Button("OK") { Log.add("alert OK") }
            }
            .sheet(isPresented: $m.inner, onDismiss: { Log.add("inner onDismiss") }) { InnerContent() }
    }
}

struct InnerContent: View {
    @State private var serial: Int = MainActor.assumeIsolated { Log.next() }
    var body: some View {
        Text("inner state#\(serial)")
            .frame(width: 200, height: 80)
            .onAppear { Log.add("inner appear state#\(serial)") }
            .onDisappear { Log.add("inner disappear state#\(serial)") }
    }
}

struct OuterContent: View {
    @ObservedObject var m: Model
    @State private var serial: Int = MainActor.assumeIsolated { Log.next() }
    var body: some View {
        Text("outer state#\(serial)")
            .frame(width: 300, height: 200)
            .onAppear { Log.add("outer appear state#\(serial)") }
            .onDisappear { Log.add("outer disappear state#\(serial)") }
            .sheet(isPresented: $m.inner, onDismiss: { Log.add("inner onDismiss") }) { InnerContent() }
            .alert("Alert", isPresented: $m.alert) {
                Button("OK") { Log.add("alert OK") }
            }
            .confirmationDialog("Confirm", isPresented: $m.confirm) {
                Button("Choice") { Log.add("confirm choice") }
            }
            .popover(isPresented: $m.popover) {
                Text("popover").padding()
                    .onAppear { Log.add("popover appear") }
                    .onDisappear { Log.add("popover disappear") }
            }
    }
}

struct Probe: View {
    @ObservedObject var m: Model
    var body: some View {
        Color.clear
            .frame(width: 400, height: 300)
            .sheet(isPresented: $m.outer, onDismiss: { Log.add("outer onDismiss") }) {
                if m.reversed { ReversedOuterContent(m: m) } else { OuterContent(m: m) }
            }
    }
}

@MainActor func spin(_ s: Double = 1.0) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

@main struct Main {
    static func main() {
        MainActor.assumeIsolated {
            setbuf(stdout, nil)
            _ = NSApplication.shared
            NSApp.setActivationPolicy(.regular)
            NSApp.finishLaunching()
            print("macOS", ProcessInfo.processInfo.operatingSystemVersionString)
            let m = Model()
            let window = NSWindow(
                contentRect: NSRect(x: 200, y: 300, width: 400, height: 300), styleMask: [.titled],
                backing: .buffered, defer: false)
            window.contentView = NSHostingView(rootView: Probe(m: m))
            window.makeKeyAndOrderFront(nil)
            spin()
            @MainActor func step(_ label: String, _ change: () -> Void) {
                Log.lines = []
                change()
                spin(1.5)
                let outer = window.attachedSheet
                let inner = outer?.attachedSheet
                print("\(label): \(Log.lines); outer=\(m.outer) inner=\(m.inner) alert=\(m.alert) "
                    + "confirm=\(m.confirm) popover=\(m.popover); "
                    + "sheets: outer \(outer == nil ? "none" : "up"), inner \(inner.map { "up (\(type(of: $0)))" } ?? "none")"
                    + "\(inner?.attachedSheet.map { ", over it \(type(of: $0))" } ?? "")")
            }
            step("1 present outer") { m.outer = true }
            step("2 present inner") { m.inner = true }
            step("3 outer = false while inner up") { m.outer = false }
            step("4 outer = true again (inner flag as left)") { m.outer = true }
            step("5 inner = false") { m.inner = false }
            step("6 inner = true") { m.inner = true }
            step("7 inner = false, outer = false in one change") {
                m.inner = false
                m.outer = false
            }
            step("8 outer = true, alert = true") {
                m.outer = true
            }
            step("9 alert = true") { m.alert = true }
            step("10 outer = false while alert up") { m.outer = false }
            step("11 outer = true again (alert flag as left)") { m.outer = true }
            step("12 confirm = true") { m.confirm = true }
            step("13 outer = false while confirm up") { m.outer = false }
            step("14 outer = true again (confirm flag as left)") { m.outer = true }
            step("15 confirm = false; popover = true") {
                m.confirm = false
                m.popover = true
            }
            step("16 outer = false while popover up") { m.outer = false }
            step("17 outer = true again (popover flag as left)") { m.outer = true }
            step("18 popover = false") { m.popover = false }
            step("19 inner = true and alert = true in one change") {
                m.inner = true
                m.alert = true
            }
            step("20 inner = false") { m.inner = false }
            step("21 alert = false") { m.alert = false }
            step("22 outer = false") { m.outer = false }
            step("23 reversed: outer = true") {
                m.reversed = true
                m.outer = true
            }
            step("24 reversed: inner = true and alert = true in one change") {
                m.inner = true
                m.alert = true
            }
            step("25 reversed: inner = false") { m.inner = false }
            step("26 reversed: alert = false") { m.alert = false }
        }
    }
}
