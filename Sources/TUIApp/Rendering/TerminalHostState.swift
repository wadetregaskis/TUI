//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalHostState.swift
//
//  The ledger of what the app has set on the terminal emulator itself, beyond
//  its screen — the window title, the pointer's shape, the progress bar — and
//  what giving it back takes; and the spelling of a request for the person's
//  attention.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// MARK: - The Ledger

// The window's title: refusal review P15; Ghostty adoption study, C2, "build
// once, on the ledger". The progress bar: C3. The pointer's shape: C4.
// Decisions HOSTLEDGER, B-HOSTLEDGER-1.
/// What the app has set on the terminal emulator beyond the screen, and how to
/// give it back: the window's title, the progress bar and the pointer's shape
/// (``pointerShape``).
///
/// The title is the window in front's: its scene's title, or a root
/// `.navigationTitle` no top bar shows (`RenderLoop+HostState.swift`). It is
/// written as `OSC 2`, on a change only. The first time, the terminal's own
/// title is saved first, on its title stack (XTWINOPS 22); when the app has
/// no title to show, on suspend and on exit, it is restored (XTWINOPS 23), so
/// the shell gets its title back. A host without the stack ignores both, and
/// keeps the app's title until the shell's next prompt sets one — which
/// shell integration does on every measured host that has it.
///
/// The progress bar is what the views drawn state (`.terminalProgress(_:)`),
/// sent only to a terminal documented to take one: `OSC 9 ; 4`, on a change,
/// and again whenever it has gone ``progressKeepAliveNanos`` unsent, even with
/// nothing to draw (``keepAlive(atNanos:)``) — Ghostty removes a bar no
/// program has updated for about fifteen seconds — where the terminal is one
/// that may (``keepsProgressAlive``; not tmux). Suspending and quitting take
/// it down (`OSC 9 ; 4 ; 0`), and a resume's first frame puts it up again.
///
/// A value, and one instance of it: the terminal's (``HostStateKeeping``,
/// `Terminal.hostState`), because the terminal is what the bytes go to, what
/// composes the debt a signal pays, and what changes the mouse modes that
/// reset the pointer's shape on Ghostty. What each frame wants is the render
/// loop's to say — the title of the window in front, the progress the views
/// drawn state — and it says so to this ledger, through the terminal it draws
/// on (`RenderLoop+HostState.swift`); the pointer's shape is the app runner's,
/// from the views under the pointer (`Terminal.showPointerShape(_:)`). Nothing
/// here writes: each change returns the bytes it takes, for the caller to send
/// with the frame, at once, or with the hand-back.
struct TerminalHostState: Equatable {
    /// The window title (OSC 2): the sanitised title last sent, or `nil`
    /// while the terminal shows its own. Its first set is led by a save of
    /// the terminal's own title on its title stack (XTWINOPS 22), and the
    /// restore (XTWINOPS 23) both unsets it mid-run and resets it as the app
    /// leaves; once sent, the restore has popped the save, so nothing is owed
    /// (a second would pop a title that is not the app's to give).
    private(set) var windowTitle = TerminalHostSetting<String>(
        lead: Self.saveTitle, unset: Self.restoreTitle, reset: Self.restoreTitle, unsetSettles: true)

    /// The progress bar (OSC 9 ; 4): the report last sent, or `nil` while
    /// the terminal shows none of the app's. Taken down the same way mid-run
    /// and as the app leaves, and owed nothing once down.
    private(set) var progressBar = TerminalHostSetting<ProgressReport>(
        unset: Self.removeProgressReport, reset: Self.removeProgressReport, unsetSettles: true)

    // Decisions O12, B-O12-4.
    /// The pointer's shape (OSC 22): the host's name for the shape last
    /// sent, where the terminal takes one by name; `nil` where it is left
    /// alone. Unset mid-run by the host's own name for its pointer, and reset
    /// as the app leaves by the empty name (`PointerShapeHost.reset`), owed
    /// from the first shape sent until that reset goes out.
    var pointerShape: TerminalHostSetting<String>?

    /// Whether a progress bar is sent again before the terminal can drop it
    /// (``keepAlive(atNanos:)``): `false` for tmux, which keeps a pane's bar
    /// with no time limit and passes a report the same as the bar on to no
    /// client (both measured, 3.7c, `progress_probe.py`), so the repeat would
    /// reach no terminal and only wake the run loop for it. The render loop's
    /// to decide, as whether the bar is sent at all is
    /// (`RenderLoop.sendsProgressReports`): it sets it on the terminal's
    /// ledger as it is made.
    var keepsProgressAlive: Bool

    /// A ledger with nothing set on the terminal yet, for a terminal that may
    /// drop a bar no program updates (`keepsProgressAlive`), or not.
    init(keepsProgressAlive: Bool = true) {
        self.keepsProgressAlive = keepsProgressAlive
    }

    /// The title the terminal was last given, or `nil` while it shows its own.
    var writtenTitle: String? { windowTitle.value }

    /// The title last asked for, as asked — unsanitised — or `.none` since
    /// the last restore: a frame asking for the same is answered with one
    /// comparison, every frame asking. When to ask, not what was sent, so not
    /// the setting's.
    private var askedTitle: String??

    /// The progress report the terminal was last given, or `nil` while it
    /// shows none of the app's.
    var writtenProgress: ProgressReport? { progressBar.value }

    /// When ``writtenProgress`` was last sent, on the monotonic clock: what
    /// the keep-alive counts from. A clock only the bar has, so not the
    /// setting's.
    private var progressSentAtNanos: Int64 = 0

    /// The bytes that make the terminal show `title`, or give it its own back
    /// for `nil` (``restore()``): nothing where it shows that already. The
    /// title is sanitised (``sanitizedText(_:)``), and one that sanitises to
    /// nothing is no title.
    mutating func show(title asked: String?) -> String {
        guard askedTitle != .some(asked) else { return "" }
        askedTitle = .some(asked)
        let title = asked.map(Self.sanitizedText(_:)).flatMap { $0.isEmpty ? nil : $0 }
        return windowTitle.update(to: title, spelling: Self.setTitle(_:)) ?? ""
    }

    /// The bytes that make the terminal show `progress` — or no bar, for
    /// `nil` — at `now` on the monotonic clock: nothing where it shows that
    /// already, to the whole percent it is told.
    mutating func show(progress: TerminalProgress?, atNanos now: Int64) -> String {
        let report = progress.map(ProgressReport.init)
        guard let bytes = progressBar.update(to: report, spelling: \.sequence) else { return "" }
        if report != nil { progressSentAtNanos = now }
        return bytes
    }

    /// The bytes that send the progress bar again, where it has gone
    /// ``progressKeepAliveNanos`` unsent by `now`, or nothing: the write the run
    /// loop makes between frames, which draws nothing, and a frame makes when
    /// it is due anyway.
    mutating func keepAlive(atNanos now: Int64) -> String {
        guard let report = writtenProgress, let due = keepAliveDeadline, now >= due else { return "" }
        progressSentAtNanos = now
        return report.sequence
    }

    /// When the progress bar is next to be sent again, or `nil` while none is
    /// shown, or where none is sent again (``keepsProgressAlive``): the
    /// instant the run loop wakes for, if nothing wakes it sooner.
    var keepAliveDeadline: Int64? {
        guard keepsProgressAlive, writtenProgress != nil else { return nil }
        return progressSentAtNanos &+ Self.progressKeepAliveNanos
    }

    /// The bytes that give the terminal back what the app set on it — its own
    /// title, restored where one was saved, and no progress bar — and forgets
    /// what the app set, so the next frame sets it again: for suspend and exit.
    mutating func restore() -> String {
        askedTitle = .none
        return windowTitle.takeReset() + progressBar.takeReset()
    }

    /// What the terminal is owed should the process die now
    /// (`Terminal.signalDebt`): the title's restore, where one was saved, and
    /// the bar taken down, where one is up — both harmless on a terminal that
    /// took neither.
    var debt: String {
        windowTitle.owedReset + progressBar.owedReset
    }

    /// Which values owe the terminal a reset: what ``debt`` and ``resets``
    /// are spelled from, so a change to either is a change here. The terminal
    /// compares it at every change to its ledger, and arms the debt a signal
    /// pays again only when it moved (`Terminal.hostState`).
    var owed: Owed {
        var owed: Owed = []
        if windowTitle.isOwed { owed.insert(.windowTitle) }
        if progressBar.isOwed { owed.insert(.progress) }
        if pointerShape?.isOwed == true { owed.insert(.pointerShape) }
        return owed
    }

    /// The values that may owe the terminal a reset.
    struct Owed: OptionSet {
        let rawValue: UInt8

        /// The terminal's own title, saved on its title stack.
        static let windowTitle = Self(rawValue: 1 << 0)

        /// The app's progress bar, up.
        static let progress = Self(rawValue: 1 << 1)

        /// The pointer's shape, sent since the last reset.
        static let pointerShape = Self(rawValue: 1 << 2)
    }

    // MARK: The Sequences

    /// `CSI 22 ; 2 t`: push the window title onto the title stack (XTWINOPS).
    static let saveTitle = "\u{1B}[22;2t"

    /// `CSI 23 ; 2 t`: pop the window title from the title stack (XTWINOPS).
    static let restoreTitle = "\u{1B}[23;2t"

    // As the Ghostty adoption study recommends (C2).
    /// `OSC 2 ; title ST`: the window title, in UTF-8, ended by `ESC \`.
    /// `OSC 2` rather than `OSC 0`, which sets the icon name too.
    static func setTitle(_ title: String) -> String {
        "\u{1B}]2;\(title)\u{1B}\\"
    }

    // The Ghostty adoption study, C3.
    /// How long a progress bar may go unsent before it is sent again: five
    /// seconds, well inside the fifteen after which Ghostty removes a bar no
    /// program has updated (iTerm2's limit is unknown). tmux keeps one, measured, and is sent none again
    /// (``keepsProgressAlive``).
    static let progressKeepAliveNanos: Int64 = 5_000_000_000

    /// `OSC 9 ; 4 ; 0 ST`: no progress bar.
    static let removeProgressReport = "\u{1B}]9;4;0\u{1B}\\"

    // The Ghostty adoption study, C6.
    /// `OSC 9 ; message ST`: a desktop notification carrying `message`
    /// (iTerm2's sequence, which Ghostty takes too), or `nil` where `message`
    /// is nothing but spaces once sanitised (``sanitizedText(_:)``), for which
    /// the bell rings instead. A message that starts with a digit is sent after
    /// a space: `OSC 9` carries ConEmu's commands as well — `9 ; 4 ; …` is a
    /// progress report — and a terminal that takes those would read a message
    /// like `4;1;50 files` as one.
    static func notification(_ message: String) -> String? {
        let text = sanitizedText(message)
        guard text.contains(where: { !$0.isWhitespace }) else { return nil }
        let leadsWithDigit = text.unicodeScalars.first.map { ("0"..."9").contains($0) } ?? false
        return "\u{1B}]9;" + (leadsWithDigit ? " " : "") + text + "\u{1B}\\"
    }

    /// `BEL`: the terminal's bell, which it sounds, flashes or marks as its
    /// user has set it.
    static let bell = "\u{07}"

    /// `text`, safe inside an OSC — a title, a notification's message: a line
    /// break or a tab is a space, and every other control character — C0,
    /// DEL, C1 — is dropped. A `BEL` or an `ESC` would end the OSC early, and
    /// what followed would be printed or obeyed; `sanitizedForTerminal` keeps
    /// tabs and line breaks, for text drawn on the screen, so text sent in an
    /// OSC has its own.
    static func sanitizedText(_ text: String) -> String {
        var sanitized = ""
        sanitized.reserveCapacity(text.utf8.count)
        for character in text {
            if character.isNewline || character == "\t" {
                sanitized.append(" ")
            } else if !character.unicodeScalars.contains(where: isControl(_:)) {
                sanitized.append(character)
            }
        }
        return sanitized
    }

    /// Whether `scalar` is a C0 control, DEL or a C1 control.
    private static func isControl(_ scalar: Unicode.Scalar) -> Bool {
        scalar.value < 0x20 || (0x7F...0x9F).contains(scalar.value)
    }
}

// MARK: - Who keeps it

/// A terminal that keeps the ledger of what the app has set on it beyond its
/// screen: every terminal the render loop draws on, since every frame may set
/// the window title and the progress bar there.
///
/// A requirement of the render loop's terminal, where ``SynchronizedUpdating``
/// and ``CellGeometryReporting`` are capabilities it looks for: the ledger is
/// not something a terminal may lack, only something a test's terminal keeps
/// without a signal to owe it to. Not on the public ``TerminalProtocol``,
/// which the ledger, internal to this module, cannot reach.
@MainActor
protocol HostStateKeeping: TerminalProtocol {
    /// What the app has set on this terminal outside its grid, and owes it.
    var hostState: TerminalHostState { get set }
}

// MARK: - One value outside the grid

// Decisions HOSTLEDGER, B-HOSTLEDGER-3. The Ghostty study's "one mechanism for
// state outside the grid" (§1.2).
/// One thing the app sets on the terminal outside its grid of cells — the
/// window title, the progress bar, the pointer's shape — kept by the ledger
/// (``TerminalHostState``): the value last sent, how to put the terminal's
/// own back mid-run, and what is owed as the app leaves.
///
/// One mechanism for all the state outside the grid: each value needs the
/// value the frame wants, the value last sent, a write
/// when they differ, and a reset on suspend, exit and fatal signal, sent again
/// on resume — so each is one of these, rather than a copy of that logic of
/// its own. What a value means, and how a host spells it, is the caller's,
/// given with each change (``update(to:spelling:)``); the setting holds the
/// value, so a ledger can say what the terminal shows (``value``).
///
/// Two things differ between the values, and are said as each is made: what
/// goes before a value set where the terminal shows its own (``lead``: the
/// title's save), and whether putting the terminal's own back mid-run settles
/// what is owed (``unsetSettles``: the title's and the bar's do; the
/// pointer's does not). When a value is asked for (the title's cache of what
/// was asked) and when the same is sent again (the bar's keep-alive) are the
/// ledger's, beside it.
struct TerminalHostSetting<Value: Equatable>: Equatable {
    /// The bytes written ahead of a value set where the terminal shows its
    /// own: the title's save on the terminal's title stack, which its
    /// restore pops. Empty for the bar and the pointer.
    let lead: String

    /// The bytes that put back the terminal's own value while the app runs.
    let unset: String

    /// The bytes that put back the terminal's own value as the app leaves —
    /// a quit, a suspend, the debt a signal pays — once they are owed
    /// (``isOwed``).
    let reset: String

    // Decisions O12, B-O12-4.
    /// Whether ``unset`` gives the terminal back what it had before the app
    /// set anything, so nothing is owed after it: the title's restore, which
    /// pops the save (sent again, it would pop a title that is not the app's
    /// to give), and the bar taken down. Not the pointer's, which is the
    /// host's name for its own pointer, and which Ghostty reads as its arrow
    /// rather than the shell's I-beam: the reset stays owed from the first
    /// shape until it goes out, on every host alike.
    let unsetSettles: Bool

    /// What the terminal was last sent: `.some(nil)` its own value, `nil`
    /// unknown, which the next ``update(to:spelling:)`` settles by sending.
    private var sent: Value?? = .some(nil)

    /// Whether ``reset`` is owed: since anything was sent, until the reset
    /// goes out, or an unset that settles (``unsetSettles``) does.
    ///
    /// Not from the start: the Ghostty study's rule is that a reset joins
    /// the debt a signal pays only once it is measured harmless where nothing
    /// was set, and no host's is yet (`pointer_shape_card.py`). An app that
    /// never sets the value sends the terminal nothing, as it leaves either;
    /// one that set it owes the reset, which beats leaving its value behind.
    private(set) var isOwed = false

    init(lead: String = "", unset: String, reset: String, unsetSettles: Bool) {
        self.lead = lead
        self.unset = unset
        self.reset = reset
        self.unsetSettles = unsetSettles
    }

    /// The value the terminal shows of the app's: the one last sent, or `nil`
    /// while it shows its own, or while what it shows is unknown.
    var value: Value? {
        if case .some(.some(let value)) = sent { value } else { nil }
    }

    /// The bytes that set `wanted` — spelled by `spelling`, after ``lead``
    /// where the terminal shows its own — or put back the terminal's own for
    /// `nil` (``unset``); `nil` when the terminal already shows it. The write
    /// is the caller's.
    mutating func update(to wanted: Value?, spelling: (Value) -> String) -> String? {
        if case .some(let last) = sent, last == wanted { return nil }
        let showsOwn = sent == .some(nil)
        sent = .some(wanted)
        guard let wanted else {
            isOwed = !unsetSettles
            return unset
        }
        isOwed = true
        return (showsOwn ? lead : "") + spelling(wanted)
    }

    /// Forgets what was sent: the terminal may have changed it itself.
    mutating func forgetSent() {
        if case .some(.some) = sent { sent = nil }
    }

    /// ``reset`` where it is owed, or nothing: what the debt a signal pays
    /// holds for this value.
    var owedReset: String {
        isOwed ? reset : ""
    }

    /// ``owedReset``, taken: the bytes the caller writes as the app leaves,
    /// after which the terminal shows its own (``noteReset()``).
    mutating func takeReset() -> String {
        defer { noteReset() }
        return owedReset
    }

    /// Takes note that ``reset`` went out: the terminal shows its own again,
    /// so a resume sends the wanted value afresh, and nothing is owed until
    /// it does.
    mutating func noteReset() {
        sent = .some(nil)
        isOwed = false
    }
}

// MARK: - The values raw mode puts back

/// The ledger's values whose resets raw mode's teardown writes, ahead of the
/// mouse modes (`Terminal.inputModesOwed`), rather than the hand-back
/// (``restore()``) — the pointer's shape: on Ghostty the mouse modes going
/// off is itself a reset of the pointer's shape, and nothing may follow it
/// that sets one.
extension TerminalHostState {
    /// What those values owe as the app leaves, in one string: written before
    /// the input modes go off (`Terminal.inputModesOwed`). Empty until a
    /// value has been sent (``TerminalHostSetting/isOwed``).
    var resets: String {
        pointerShape?.owedReset ?? ""
    }

    /// Takes note that ``resets`` went out.
    mutating func noteResets() {
        pointerShape?.noteReset()
    }
}

// MARK: - The Progress Report

extension TerminalHostState {
    /// A progress report as the terminal is told it: ConEmu's state and a
    /// whole percent, which is what a change is judged by, so a fraction that
    /// moves less than a percent sends nothing.
    struct ProgressReport: Equatable {
        /// ConEmu's state: `1` a value, `2` an error, `3` indeterminate, `4`
        /// paused. (`0`, no bar, is ``TerminalHostState/removeProgressReport``.)
        let state: Int

        /// `0...100`, or `nil` for none: the terminal keeps the value its bar
        /// already had (measured on tmux 3.7c, as ConEmu documents it).
        let percent: Int?

        init(_ progress: TerminalProgress) {
            switch progress {
            case .value(let fraction): (state, percent) = (1, Self.percent(fraction))
            case .error(let fraction): (state, percent) = (2, fraction.map(Self.percent(_:)))
            case .indeterminate: (state, percent) = (3, nil)
            case .paused(let fraction): (state, percent) = (4, fraction.map(Self.percent(_:)))
            }
        }

        /// `fraction` as a whole percent: clamped to `0...1`, `NaN` as none
        /// done, and rounded.
        static func percent(_ fraction: Double) -> Int {
            guard !fraction.isNaN else { return 0 }
            return Int(clamping: (min(max(fraction, 0), 1) * 100).rounded())
        }

        /// `OSC 9 ; 4 ; state [; percent] ST`, ended by `ESC \` as every OSC
        /// TUI sends is.
        var sequence: String {
            "\u{1B}]9;4;\(state)" + (percent.map { ";\($0)" } ?? "") + "\u{1B}\\"
        }
    }
}
