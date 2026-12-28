// Do fileDialog… modifiers in a document's content reach a DocumentGroup's own Save and Open panels?
// A DocumentGroup of a plain-text FileDocument whose content carries fileDialogMessage, fileDialogConfirmationLabel
// and fileDialogDefaultDirectory, and (inside those) a fileExporter as the control. The program makes a document,
// asks it to save, reads the NSSavePanel AppKit put up, cancels it; then the Open panel; then the exporter's.
// With `-D SCENE_ONLY` the modifiers are left off, to show each panel's own values.
import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct TextDoc: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }
    var text = "probe"
    init() {}
    init(configuration: ReadConfiguration) throws {
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

final class Flags: ObservableObject {
    static let shared = Flags()
    @Published var exporting = false
}

struct ContentView: View {
    @Binding var document: TextDoc
    @ObservedObject var flags = Flags.shared
    var body: some View {
        Text(document.text)
            .frame(width: 300, height: 200)
            .fileExporter(isPresented: $flags.exporting, document: document, contentType: .plainText) { _ in }
            #if !SCENE_ONLY
            .fileDialogMessage("PROBE-MESSAGE")
            .fileDialogConfirmationLabel("PROBE-LABEL")
            .fileDialogDefaultDirectory(URL(fileURLWithPath: "/private/var/tmp"))
            #endif
    }
}

@MainActor func panels() -> [NSSavePanel] {
    var found: [NSSavePanel] = []
    for window in NSApp.windows {
        if let panel = window as? NSSavePanel { found.append(panel) }
        if let panel = window.attachedSheet as? NSSavePanel, !found.contains(panel) { found.append(panel) }
    }
    return found
}

@MainActor func report(_ step: String) {
    let all = panels().filter(\.isVisible)
    if all.isEmpty { print("\(step): no panel") }
    for panel in all {
        let kind = panel is NSOpenPanel ? "NSOpenPanel" : "NSSavePanel"
        print("\(step): \(kind) message=\"\(panel.message ?? "nil")\" prompt=\"\(panel.prompt ?? "nil")\""
            + " directory=\(panel.directoryURL?.path ?? "nil")")
        panel.cancel(nil)
    }
}

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        let steps: [(Double, @MainActor () -> Void)] = [
            (1.5, { report("at launch") }),
            (2.5, {
                if NSDocumentController.shared.documents.isEmpty { NSDocumentController.shared.newDocument(nil) }
            }),
            (4.0, {
                print("documents: \(NSDocumentController.shared.documents.count)")
                NSDocumentController.shared.documents.first?.save(nil)
            }),
            (6.0, { report("document Save") }),
            (7.0, { NSDocumentController.shared.documents.first?.saveAs(nil) }),
            (9.0, { report("document Save As") }),
            (10.0, { NSDocumentController.shared.openDocument(nil) }),
            (12.0, { report("document Open") }),
            (13.0, { Flags.shared.exporting = true }),
            (15.0, { report("content fileExporter") }),
            (16.0, { exit(0) }),
        ]
        for (delay, step) in steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { MainActor.assumeIsolated { step() } }
        }
    }
}

@main
struct ProbeApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    var body: some Scene {
        DocumentGroup(newDocument: TextDoc()) { file in ContentView(document: file.$document) }
    }
}
