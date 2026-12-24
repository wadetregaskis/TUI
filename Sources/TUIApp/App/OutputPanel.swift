//  🖥️ TUI — A Terminal UI framework for Swift
//  OutputPanel.swift
//
//  What the running app shows of the output it captured: a quiet toast when
//  something writes to standard error, and the Message Log sheet, View ▸
//  Message Log….
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Synchronization
import TUIChrome
import TUIFoundation
import TUIPresentation
import TUIStrings

// No capture on wasip1, so nothing to show.
#if !canImport(WASILibc)

/// What the drain's thread counts, read by the toast as it is drawn: lines
/// written to standard error so far, and whether a hop to the main actor is
/// already on its way.
final class CapturedOutputCounts: Sendable {
    /// Line feeds seen on standard error, counting a write with none as one.
    let errorLines = Atomic(0)
    /// Whether ``OutputPanel/noteOutput()`` has been asked for and not yet
    /// run.
    let noticePending = Atomic(false)

    /// Counts a record kept from `stream`: returns whether the main actor
    /// should be told, which it is once for each burst of records.
    func note(_ stream: CapturedStream, _ bytes: Data) -> Bool {
        if stream == .standardError {
            let lines = max(1, bytes.reduce(0) { $0 + ($1 == 0x0A ? 1 : 0) })
            errorLines.wrappingAdd(lines, ordering: .relaxed)
        }
        return !noticePending.exchange(true, ordering: .acquiringAndReleasing)
    }
}

/// The Message Log sheet's state, and the toast that leads to it: what the input
/// chain, the run loop and the scene presenter share, as
/// ``KeyboardShortcutOverlay`` is for the list of shortcuts.
///
/// One per run, made where output is captured. On the main actor: the sheet is
/// drawn there, and the drain's thread hops here (``noteOutput()``).
@MainActor
final class OutputPanel {
    /// The captured output's lines, read a window at a time.
    let lines: OutputSpoolLines

    /// What the drain counts.
    let counts: CapturedOutputCounts

    /// Whether the sheet is up.
    private(set) var isPresented = false

    /// Whether the scene presenter draws the sheet: on once it has been up, so
    /// the frame that closes it hands the page its focus back.
    private(set) var isHosted = false

    /// The toast saying standard error has been written to, while it is up:
    /// one at a time, whose count goes on rising.
    private var toast: NotificationID?

    /// The notifications the toast is posted to: the app's.
    private let notifications: NotificationService

    /// Asks for a frame.
    private let requestFrame: () -> Void

    init(
        spool: OutputSpool, counts: CapturedOutputCounts,
        notifications: NotificationService = .current, requestFrame: @escaping () -> Void
    ) {
        lines = OutputSpoolLines(spool: spool)
        self.counts = counts
        self.notifications = notifications
        self.requestFrame = requestFrame
    }

    /// Standard error lines the toast has been posted or updated for.
    private var errorLinesSeen = 0

    /// Something was kept: the sheet's lines, if it is up; and for standard
    /// error, the toast, quietly, unless it is up already, when its count is
    /// what changed.
    func noteOutput() {
        counts.noticePending.store(false, ordering: .releasing)
        if isPresented, lines.refresh() { requestFrame() }
        let errorLines = counts.errorLines.load(ordering: .relaxed)
        guard errorLines > errorLinesSeen else { return }
        errorLinesSeen = errorLines
        guard !isPresented else { return }
        if let toast, notifications.isUndismissed(toast) {
            requestFrame()
            return
        }
        let counts = counts
        let service = LocalizationService.shared
        toast = notifications.post(
            duration: 6,
            actions: [
                NotificationAction(service.string(for: LocalizationKey.Menu.outputShow)) { [weak self] in
                    self?.show()
                }
            ]
        ) {
            Text(verbatim: Self.toastMessage(lines: counts.errorLines.load(ordering: .relaxed)))
        }
    }

    /// What the toast says: how many lines standard error has had.
    static func toastMessage(lines: Int) -> String {
        LocalizedStringKey.substituting(
            [String(lines)], into: LocalizationService.shared.string(for: LocalizationKey.Menu.outputErrorLines))
    }

    /// Puts the sheet up, at the end of the output.
    func show() {
        lines.refresh()
        isPresented = true
        isHosted = true
        if let toast { notifications.dismiss(toast) }
        requestFrame()
    }

    /// Takes the sheet down.
    func dismiss() {
        isPresented = false
        requestFrame()
    }

    /// The sheet, as the scene presenter draws it over the window in front;
    /// `nil` until it has first been asked for.
    var overlay: SceneOverlay? {
        guard isHosted else { return nil }
        return SceneOverlay(
            key: "captured-output", configuration: SceneConfiguration(),
            view: AnyView(_OutputSheet(panel: self)), isPresenting: isPresented)
    }
}

// MARK: - The views

/// The sheet over the window in front, held by the presentation layer as any
/// sheet is: its focus section, its Escape and its dimming.
struct _OutputSheet: View {
    let panel: OutputPanel

    var body: some View {
        let panel = panel
        EmptyView()
            .sheet(
                isPresented: Binding(get: { panel.isPresented }, set: { if !$0, panel.isPresented { panel.dismiss() } })
            ) {
                _OutputSheetContent(lines: panel.lines, lineCount: panel.lines.lineCount) { panel.dismiss() }
            }
    }
}

/// The captured lines in a `Dialog` titled Message Log, scrolled to the end: a
/// lazy stack, so only the rows on screen are read from the file. Standard
/// error's lines are marked, in the error colour and with their stream's
/// name, so they are told apart without colour too.
private struct _OutputSheetContent: View {
    let lines: OutputSpoolLines
    let lineCount: Int
    let done: () -> Void

    var body: some View {
        let service = LocalizationService.shared
        let lines = lines
        Dialog(title: service.string(for: LocalizationKey.Menu.outputTitle), footerAlignment: .trailing) {
            if lineCount == 0 {
                Text(verbatim: service.string(for: LocalizationKey.Menu.outputEmpty)).foregroundStyle(.secondary)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(0..<lineCount, id: \.self) { index in
                            _CapturedLineRow(line: lines.line(at: index))
                        }
                    }
                }
                .defaultScrollAnchor(.bottom)
            }
        } footer: {
            Button(service.string(for: LocalizationKey.Button.done)) { done() }
                .keyboardShortcut(.cancelAction)
        }
    }
}

/// One captured line: its stream's name, dim, then the text; standard
/// error's in the error colour.
private struct _CapturedLineRow: View {
    let line: CapturedLine?

    var body: some View {
        let isError = line?.stream == .standardError
        HStack(alignment: .top, spacing: 1) {
            Text(verbatim: isError ? "err" : "out").foregroundStyle(.tertiary)
            Text(verbatim: line?.text ?? "")
                .foregroundStyle(isError ? AnyShapeStyle(Color.palette.error) : AnyShapeStyle(.primary))
        }
    }
}

#endif
