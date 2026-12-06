// The menu half of `modified.swift`: a `CommandMenu` of sections with
// modifiers on them, read back from the `NSMenu` SwiftUI made. A section is a
// section header between separators; `.disabled` shows on each of its items.
//
// Build: xcrun swiftc -parse-as-library -target arm64-apple-macos15.0 menus.swift -o "$TMPDIR/menus"
import SwiftUI
import AppKit

@MainActor func dump(_ menu: NSMenu) {
    for item in menu.items {
        var flags: [String] = []
        if item.isSeparatorItem { flags.append("separator") }
        if item.isSectionHeader { flags.append("sectionHeader") }
        if !item.isEnabled && !item.isSeparatorItem { flags.append("disabled") }
        print("- '\(item.title)' \(flags.joined(separator: ","))")
    }
}

@main struct ProbeApp: App {
    var body: some Scene {
        WindowGroup {
            Text("probe")
                .onAppear {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                        if let main = NSApp.mainMenu {
                            for top in main.items where top.title.hasPrefix("Probe") {
                                print("== menu \(top.title)")
                                if let sub = top.submenu { dump(sub) }
                            }
                        }
                        exit(0)
                    }
                }
        }
        .commands {
            CommandMenu("Probe plain") {
                Button("Loose") {}
                Section("S") { Button("A") {}; Button("B") {} }
            }
            CommandMenu("Probe foregroundStyle") {
                Button("Loose") {}
                Section("S") { Button("A") {}; Button("B") {} }.foregroundStyle(.red)
            }
            CommandMenu("Probe disabled") {
                Button("Loose") {}
                Section("S") { Button("A") {}; Button("B") {} }.disabled(true)
            }
            CommandMenu("Probe tint") {
                Button("Loose") {}
                Section("S") { Button("A") {}; Button("B") {} }.tint(.blue)
            }
            CommandMenu("Probe stack") {
                Button("Loose") {}
                Section("S") { Button("A") {}; Button("B") {} }.foregroundStyle(.red).disabled(true).tint(.blue)
            }
            CommandMenu("Probe ForEach") {
                Button("Loose") {}
                ForEach(0..<2, id: \.self) { i in Section("S\(i)") { Button("x\(i)") {} }.disabled(i == 1) }
            }
        }
    }
}

