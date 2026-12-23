// Closed menu's item shortcut (2026-12-22), for the report
// question of whether a closed menu's item shortcut should fire. Run on
// macOS 15.8.4; its output is beside it.
//
// What SwiftUI does with `.keyboardShortcut` on a Button inside a `Menu` that
// stands in a window's content, or in its toolbar, while the menu is CLOSED
// and has never been opened: does the key equivalent run the item's action?
//
// A. A plain Button with Command-K beside the menus: the control. It must
//    fire, or the keys are not reaching the window and nothing below counts.
// B. Menu("Actions") { Button("Save") {…}.keyboardShortcut("s") } in the
//    window's content, never opened: Command-S.
// C. The same menu in `.toolbar { ToolbarItem { … } }`, on Command-D.
//
// A @main program, built alone:
//   swiftc -parse-as-library closed-menu-shortcut.swift -o /tmp/closed-menu-shortcut
// macOS 15. A process started from a shell is not let take the key window, so
// the keys take AppKit's route for a key window by hand, as
// `Tools/SwiftUIProbes/Table keys, type select and expansion (APPFB)/appfb.swift`
// sends them. It ends by itself.
import AppKit
import SwiftUI

@MainActor enum Log {
    static var lines: [String] = []
    static func add(_ line: String) { lines.append(line) }
}

struct Page: View {
    var body: some View {
        VStack(spacing: 12) {
            Button("Plain") { Log.add("plain button K FIRED") }
                .keyboardShortcut("k")
            Menu("Actions") {
                Button("Save") { Log.add("content menu's Save S FIRED") }
                    .keyboardShortcut("s")
                Button("Other") {}
            }
        }
        .padding()
        .toolbar {
            ToolbarItem {
                Menu("More") {
                    Button("Duplicate") { Log.add("toolbar menu's Duplicate D FIRED") }
                        .keyboardShortcut("d")
                }
            }
        }
    }
}

final class KeyWindow: NSWindow { override var canBecomeKey: Bool { true } }
@MainActor func spin(_ s: Double = 0.3) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

@MainActor func post(_ characters: String, keyCode: UInt16, window: NSWindow) {
    let event = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [.command], timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber, context: nil, characters: characters,
        charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode)!
    let route: String
    if window.isKeyWindow {
        NSApp.postEvent(event, atStart: false)
        route = "posted to the key window"
    } else if window.performKeyEquivalent(with: event) {
        route = "window.performKeyEquivalent took it"
    } else if NSApp.mainMenu?.performKeyEquivalent(with: event) == true {
        route = "the main menu took it"
    } else {
        window.sendEvent(event)
        route = "no key equivalent; sent to the first responder"
    }
    spin(0.6)
    let fired = Log.lines.isEmpty ? "NOTHING FIRED" : Log.lines.joined(separator: ", ")
    Log.lines = []
    print(" Command-\(characters.uppercased()): \(fired)  (\(route))")
}

@main struct Main {
    static func main() {
        MainActor.assumeIsolated {
            setbuf(stdout, nil)
            _ = NSApplication.shared
            NSApp.setActivationPolicy(.regular)
            NSApp.finishLaunching()
            NSApp.activate(ignoringOtherApps: true)
            print("macOS", ProcessInfo.processInfo.operatingSystemVersionString)
            let window = KeyWindow(
                contentRect: NSRect(x: -3000, y: 300, width: 360, height: 200),
                styleMask: [.titled, .unifiedTitleAndToolbar], backing: .buffered, defer: false)
            window.contentView = NSHostingView(rootView: Page())
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
            window.makeKey()
            spin(0.8)
            print("key window: \(window.isKeyWindow). Both menus closed, never opened:")
            post("k", keyCode: 40, window: window)
            post("s", keyCode: 1, window: window)
            post("d", keyCode: 2, window: window)
            window.orderOut(nil)
        }
    }
}
