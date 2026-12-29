//  🖥️ TUI — A Terminal UI framework for Swift
//  Terminal.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation

#if canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#elseif canImport(Darwin)
    import Darwin
#elseif canImport(WASILibc)
    import WASILibc
#endif

/// Represents the terminal and controls input and output.
///
/// `Terminal` is the central interface to the terminal. It provides:
/// - Terminal size queries
/// - Raw mode configuration
/// - Safe input and output
/// - Frame-buffered output (all writes collected, flushed in one syscall)
///
/// ## Output Buffering
///
/// During rendering, call ``beginFrame()`` before writing and ``endFrame()``
/// after. All ``write(_:)`` calls between them are collected in an internal
/// `[UInt8]` buffer and flushed as a single `write()` syscall, reducing
/// per-frame syscalls from ~40+ to exactly 1.
///
/// Outside of a frame (setup, teardown), ``write(_:)`` writes immediately
/// as before — safe by default.
///
/// ## Thread Safety
///
/// `Terminal` is `@MainActor` isolated. All terminal operations must occur
/// on the main thread, which is enforced by the Swift concurrency system.
@MainActor
final class Terminal: HostStateKeeping {
    /// Whether raw mode is active.
    /// Readable across the module so the mode-negotiation extension in
    /// `TerminalModeQuery.swift` can refuse to query a terminal that is not in
    /// raw mode; still only writable here.
    private(set) var isRawMode = false

    /// Whether this process turned DEC mode 2027 (grapheme clustering) on and
    /// therefore owes the terminal a reset on the way out.
    ///
    /// Lives here rather than beside the code that sets it because an
    /// extension cannot hold stored state; the pins in
    /// `TerminalModeQuery.swift` are its only writers, and
    /// ``disableRawMode()`` its only reader.
    var pinnedGraphemeClustering = false

    /// Whether a resume asks grapheme clustering's state again, to pin it on:
    /// where launch found it TUI's to keep and the terminal said it has it
    /// (``pinGraphemeClustering(answer:verdict:program:)``).
    var pinsGraphemeClusteringOnResume = false

    /// Whether ``enableRawMode()`` asks for bracketed paste (mode 2004): yes,
    /// unless the terminal said at startup that the mode does nothing here
    /// (``applyModeVerdicts(_:environment:)``). The startup's own request goes
    /// before that answer; a resume's does not.
    var setsBracketedPaste = true

    /// Whether ``enableRawMode()`` asks to be told of colour-scheme changes
    /// (mode 2031): yes, unless the terminal said at startup that the mode
    /// does nothing here (``applyModeVerdicts(_:environment:)``). The
    /// startup's own request goes before that answer; a resume's does not.
    var asksColorSchemeReports = true

    /// The mouse tracking mode last sent to the terminal.
    ///
    /// `applyMouseSupport` consults this to decide whether to emit a
    /// new mode-set escape code; idempotency lets it be called every
    /// frame at no cost.
    private var appliedMouseMode: MouseTrackingMode = .none

    /// Where the terminal's reports in pixels have got to: ``PixelMouseNegotiation``.
    var pixelMouse = PixelMouseNegotiation()

    /// Whether TUI asks for Shift-modified mouse events while it reports
    /// the mouse (XTSHIFTESCAPE, ``shiftEscapeOn``): not where
    /// `TUI_SHIFT_CLICKS=0` is set, the user's way back to the terminal's
    /// own Shift-click and Shift-drag, and not on Apple Terminal, which keeps
    /// no Shift bypass to turn off and whose reading of `CSI > … s` is
    /// unmeasured (one that ignored the `>` would save the cursor, SCOSC).
    /// Decided as the terminal is made, and again once it has said who it is
    /// (``adoptHost(environment:)``).
    private(set) var capturesShiftClicks: Bool

    /// The terminal TUI sets the pointer's shape on, in its names (OSC 22,
    /// ``showPointerShape(_:)``), or `nil` where it leaves the pointer alone:
    /// `TerminalClient.pointerShapeSupport`, then `TUI_POINTER_SHAPES`,
    /// then the hosts documented to take it. Decided as the terminal is made,
    /// and again once it has said who it is (``adoptHost(environment:)``).
    private(set) var pointerShapeHost: PointerShapeHost?

    /// What the app has set on the terminal outside its grid, and owes back
    /// (``TerminalHostState``): the window title and the progress bar, which
    /// the render loop's frames set through it, and the pointer's shape
    /// (``showPointerShape(_:)``). The one ledger the app keeps.
    ///
    /// The debt a signal pays (``signalDebt``) is spelled from it, and armed
    /// again whenever what it owes changes (``TerminalHostState/owed``): at
    /// once outside a frame, so the pointer's first shape is owed before it
    /// is written; and inside one, once the frame has gone out
    /// (``endFrame()``), so a title is owed from the frame that sets it.
    var hostState = TerminalHostState() {
        didSet {
            guard hostState.owed != oldValue.owed else { return }
            if isBuffering {
                hostStateOwedInFrame = true
            } else {
                armSignalRestore()
            }
        }
    }

    /// Whether what ``hostState`` owes changed while a frame was being
    /// buffered, so ``endFrame()`` arms the debt again once it is out.
    private var hostStateOwedInFrame = false

    /// Arms what ``hostState`` owes at once where a frame being buffered has
    /// changed it: for a setting written straight to the terminal
    /// (``writeImmediate(_:)``) rather than with the frame, which goes out
    /// before the frame does and so must be owed before then. The frame's own
    /// arm (``endFrame()``) still follows, for what the frame changed.
    func armHostStateBeforeImmediateWrite() {
        if hostStateOwedInFrame { armSignalRestore() }
    }

    /// All input bytes that have been drained from stdin but not yet
    /// dispatched as events. Bytes are appended at the back by
    /// ``appendDrain()`` (one `read()` syscall per call) and consumed
    /// from the front by ``readEvent()`` as it identifies events.
    ///
    /// ``InputByteBuffer`` removes from the front in O(1) and hands
    /// `read()` free storage at its back, so stdin is read straight
    /// into it with no intermediate copy. Capacity grows
    /// geometrically when needed and ``consume(_:)`` shrinks it back
    /// to ``baselineCapacity`` once a transient large paste has been
    /// fully consumed.
    ///
    /// This and the parser state below it are module-internal rather than
    /// private, and NOT because anything outside wants them: the parser that
    /// owns them lives in `Terminal+Input.swift` (and the reply walk in
    /// `Terminal+Replies.swift`), split out because this file had reached its
    /// length limit, and an extension cannot hold stored properties. Nothing
    /// outside this module can see `Terminal` at all.
    var input = InputByteBuffer(minimumCapacity: Terminal.baselineCapacity)

    /// How many bytes one ``appendDrain()`` asks `read()` for. Sized
    /// to comfortably hold a frame's worth of bursty mouse events.
    static let readChunk = 4096

    // One `readChunk` until 2026-10-10; written as one chunk and twice the reply
    // limit until 2026-10-12, when the reply limits went to four and sixteen chunks.
    /// Initial — and steady-state minimum — capacity for ``input``:
    /// three ``readChunk``s, so a drain never has to grow the buffer under
    /// a sequence of up to one chunk that the parser is waiting on: every
    /// key, and every reply TUI asks for.
    ///
    /// The arithmetic. A sequence is partial only because the buffer
    /// ends inside it, so while the parser waits, the buffer holds that
    /// sequence and nothing else. A drain needs room when the back is
    /// past `baselineCapacity − readChunk`, which is two chunks; so for a
    /// partial of at most one chunk, more bytes were removed in front of
    /// it than it holds, and ``InputByteBuffer`` slides it down rather than
    /// growing (it slides when the bytes removed in front are at least as
    /// many as the live ones). A longer partial, up to the limits
    /// (``maxControlSequenceBytes``, ``maxStringSequenceBytes``), can grow
    /// the buffer, and so can paste content, which no limit bounds;
    /// ``consume(_:)`` gives the room back.
    ///
    /// It was once one ``readChunk``. A drain asks for a
    /// whole chunk of free room, so ANY partial sequence left at the
    /// front — a read boundary through a mouse report, the lone `ESC`
    /// of an Escape key held a round — grew the buffer by half, and the
    /// next ``consume(_:)`` shrank it straight back: two reallocations
    /// each time. Two chunks fixed that for partials of up to half a
    /// chunk, but not for a longer reply: 1,000 keys and the first
    /// 3,096 bytes of a reply in one read, then a few more of its bytes,
    /// still grew it (the 1,000 bytes in front were fewer than the
    /// 3,106 to slide). It was written as one chunk and twice the reply
    /// limit until the reply limits went from one chunk to four and
    /// sixteen: the baseline stayed where it was, since no reply
    /// TUI asks for comes near a chunk, and a longer sequence's growth is
    /// given back.
    static let baselineCapacity = 3 * readChunk

    // The paste limit: 1 MiB from 2026-05-28, 16 MiB from 2026-10-11, none from
    // 2026-10-12; the stall timeout has been the way out since 2026-08-01.
    // `Documentation/Historical/Input, keys and gestures/Large pastes and
    // over-long input sequences.md`, B-PASTE-1.
    /// True while we're between the bracketed-paste start (`ESC[200~`)
    /// and end (`ESC[201~`) markers. Paste content is accumulated
    /// across as many `readEvent()` calls as it takes for the end
    /// marker to arrive — no blocking, no `usleep`. The run loop
    /// stays responsive even for very large pastes.
    ///
    /// A paste of any length is held whole and arrives whole: there is no
    /// limit on it but memory. At its peak the parser holds the buffer's room
    /// for the paste, at most one and a half times it since the buffer grows
    /// by half, and the one string made from it; the room goes back once the
    /// paste is delivered. (Measured on macOS 15 at 64 MiB, with what the
    /// allocator keeps of freed storage: 2.6 times the paste, where a copy
    /// into an array on the way made it 3.6.)
    ///
    /// There was once a limit: first 1 MiB, when it was the one way out of a
    /// paste whose end marker was lost, and then 16 MiB, past which a paste
    /// arrived as its start. The stall timeout had long been that way out, and
    /// all the limit still did was cap the memory a paste takes, which is what
    /// delivering it takes.
    var inPasteMode: Bool = false {
        didSet { pasteScanCursor = 0 }
    }

    /// How many leading bytes of ``input`` have already been checked and ruled
    /// out as the START of the bracketed-paste end marker.
    ///
    /// Meaningful only while ``inPasteMode``, which is why its `didSet` clears
    /// this: a cursor into a buffer that belongs to a finished paste is
    /// nonsense, and leaving a stale one behind would skip past the next
    /// paste's marker. Nothing is consumed from the front while a paste is
    /// open, so an index taken on one pass still means the same byte on the
    /// next.
    var pasteScanCursor: Int = 0

    // A count of reads (`staleFrames`) until 2026-11-22 (hunt H-21; `Large pastes
    // and over-long input sequences.md`).
    /// When the parser began waiting on what holds the front of the input
    /// buffer, on ``nowNanos``'s clock, or `nil` while it waits on nothing.
    ///
    /// Set by the first ``readEvent()`` that cannot make progress there, and
    /// while a paste is open by each that reads a byte of it, so a wait is
    /// timed from when what it waits on arrived: a lone `ESC`, an unfinished
    /// sequence, the rest of an over-long one being skipped, a paste that has
    /// stopped sending. Cleared by progress: an event read, bytes dropped from
    /// the front (a sequence a new `ESC` cut short, a skip's bytes), a wait
    /// that ran out. A read that adds to an unfinished sequence longer than a
    /// read starts it again (`restartWaitOfLongSequence(now:)`); one that adds
    /// to a shorter one does not, so typing cannot make its wait longer.
    ///
    /// Two roles:
    /// - Bare-Esc disambiguation: `0x1B` alone looks identical to the first
    ///   byte of a CSI / SS3 / Alt+key sequence until something definitive
    ///   arrives. After 50 ms we *defer* it via ``pendingBareEsc`` rather than
    ///   committing it, so a split sequence's late tail can still cancel it
    ///   (see `resolveStuckPartial(waited:)`).
    /// - Stuck-byte recovery: if a malformed or truncated sequence sits at the
    ///   front and the terminal really isn't sending anything more, it is
    ///   dropped, or one byte is consumed, to make progress.
    ///
    /// A time, not the count of reads that made no progress it once was
    /// (`staleFrames`). The run loop does not pace its reads: any wake of the
    /// loop is a read, so a burst of wakes ran a wait out in microseconds.
    var heldSince: UInt64?

    /// The clock the parser's waits are timed on, in nanoseconds: read once
    /// per ``readEvent()``. The run loop's (`MonotonicClock`), and
    /// injectable for a test, as `MouseEventDispatcher.nowNanos` is.
    var nowNanos: () -> UInt64 = { MonotonicClock.nowNanoseconds }

    /// The size the last in-band resize report gave, which outranks asking: on
    /// a host that sends one, it is the only thing that follows the window
    /// (``windowSizeReport(_:)``).
    var reportedWindowSize: (width: Int, height: Int)?

    /// What the terminal measured when ``reportedWindowSize`` came, where it
    /// could: a later measurement that differs outdates the report
    /// (``standingWindowSizeReport()``).
    var measuredAtWindowSizeReport: (width: Int, height: Int)?

    /// Whether a report has come in that ``consumeWindowSizeReport()`` has not
    /// yet told the run loop about.
    var windowSizeReportPending = false

    /// Set when a lone `ESC` has gone stale and we've removed it from the
    /// buffer but not yet committed it as the Escape key.
    ///
    /// A `0x1B` at the front is ambiguous: it can be the Escape key, OR the
    /// introducer of a CSI/SS3 sequence (arrow key, mouse report, focus event,
    /// …) or of a terminal reply (a graphics acknowledgement, an OSC colour
    /// answer) whose remaining bytes were split into a later `read()`.
    /// Committing it as Escape too early strands that introducer to be parsed
    /// as a literal keystroke on the next pass — which is how an arrow key
    /// could momentarily register as `[` (e.g. jumping `Example` to its `[` =
    /// Sliders page). So instead we hold the decision one round: the next
    /// ``readEvent()`` re-attaches the `ESC` if an introducer arrived (parsing
    /// the real sequence, no Escape emitted), and otherwise commits the
    /// Escape. `Terminal+Input.swift`'s `continuesEscapeSequence(_:)` is the
    /// one place that says which bytes those are.
    var pendingBareEsc: Bool = false

    /// The `ESC ESC` twin of ``pendingBareEsc``: both ESCs have left the buffer
    /// but the alt+escape chord is held one round, in case the second ESC turns
    /// out to be a split sequence's introducer rather than the Escape key.
    var pendingAltEsc: Bool = false

    // Decisions PASTE, B-PASTE-2.
    /// How far a walk of the escape sequence at the front of ``input`` read
    /// without finding where it ends, and the buffer's
    /// ``InputByteBuffer/frontGeneration`` then.
    ///
    /// The next walk of a sequence that is still arriving starts there rather
    /// than at the sequence's start, while the generation says the front has
    /// not moved, so that a sequence arriving a few bytes a read is read once,
    /// not once a pass of the run loop. See `sequenceWalkStart(_:)` in
    /// `Terminal+Replies.swift`.
    ///
    /// Not behind a meta prefix (`ESC ESC [ …`): `tryExtractMetaPrefixed()`
    /// takes the prefix off for the walk and puts it back, and both move the
    /// front, so that walk starts from the sequence's start every pass. One
    /// arriving a byte a read then costs its length squared over two, at most
    /// a limit's worth a pass (16 KiB for a CSI). Only the Escape key pressed
    /// straight before a sequence puts one there, and every sequence TUI
    /// expects is under a hundred bytes but a key report carrying a long
    /// text.
    var sequenceWalk = (frontGeneration: -1, stoppedAt: 0)

    /// The family of the over-long escape sequence whose rest the parser is
    /// skipping, or `nil` when it is skipping nothing.
    ///
    /// Set when a sequence runs past its family's limit
    /// (``maxControlSequenceBytes``, ``maxStringSequenceBytes``) with no terminator,
    /// cleared at its terminator, at a new sequence's `ESC`, or after the
    /// dead-sequence wait; see `skipAbandonedSequence()` in
    /// `Terminal+Replies.swift`.
    var abandonedSequence: AbandonedSequence?

    /// The kitty keyboard protocol's enhancements the terminal took when this
    /// process pushed them, or empty for the legacy encodings — which is also
    /// what it is between a pop (exit, suspend) and the push that follows.
    ///
    /// The parser reads it to decide how to read a key: the protocol gives the
    /// legacy forms' shared bits a meaning of their own (see
    /// `KittyKeyDecoder`). Declared here rather than beside the parser because
    /// an extension cannot hold stored properties.
    var keyboardEnhancement: KittyKeyboardFlags = []

    /// What the terminal answered to the kitty keyboard protocol's first
    /// question, asked on the startup colour exchange; `nil` until then, where
    /// it did not answer (it does not speak the protocol), and where it was not
    /// asked.
    var keyboardProtocolAnswer: KittyKeyboardFlags?

    /// Whether the terminal draws East Asian Ambiguous characters two cells
    /// wide, as the probe on the startup colour exchange measured it
    /// (``TerminalAmbiguousWidthQuery``): `nil` where it was not asked, or
    /// did not answer. The run loop's frame writer writes no spans where it
    /// is `true` (`FrameDiffWriter.writesSpans`).
    var drawsAmbiguousWide: Bool?

    /// What the terminal answered to the DECRQM questions asked on the
    /// startup colour exchange (``TerminalModeReport``), by mode; `nil` where
    /// they were not asked. Empty where they were and nothing answered.
    var modeAnswers: [Int: TerminalModeQuery.State]?

    /// What the terminal answered to DECRQM for mode 5522 (kitty's OSC 5522
    /// clipboard protocol) on the startup colour exchange; `nil` where not
    /// asked or unanswered.
    var mimeClipboardAnswer: TerminalModeQuery.State?

    /// Whether the startup colour exchange carried iTerm2's `CSI 14 t`
    /// text-area size question (`TerminalTextAreaQuery`), and the size it
    /// answered (`nil` where unanswered).
    var askedTextAreaSize = false
    var textAreaSizeAnswer: (width: Int, height: Int)?

    /// Whether the terminal sent a DECRQM question back as input: it is then
    /// never asked a mode again (``queryMode(_:timeout:)``).
    var echoesModeQueries = false

    /// How the questions the launch asks have fared, while it asks them
    /// (``askingAtLaunch(_:)``).
    var launchExchanges = LaunchExchanges.none

    /// What the negotiation pushed, and which of it the terminal said it took,
    /// or `nil` when the terminal does not speak the kitty keyboard protocol
    /// (or was never asked). Kept across a suspend, so the resume pushes the
    /// same flags without asking again.
    var negotiatedKeyboardFlags: (pushed: KittyKeyboardFlags, granted: KittyKeyboardFlags)?

    /// Whether this process's push is on the terminal's stack: a pop is owed.
    var keyboardFlagsPushed = false

    /// What the kitty key decoder remembers from one report to the next — the
    /// keys that are down, so a release is the key its press was. Forgotten
    /// with the protocol, at a pop.
    var keyboardMemory = KittyKeyMemory()

    /// Events one sequence decoded to beyond the first, waiting their turn.
    ///
    /// A kitty key report carries the text its key typed, and an input method
    /// can commit several characters through one key. Each is delivered as a
    /// key event of its own, as the legacy encoding's bytes would be, so all
    /// but the first wait here for the next ``readEvent()``.
    var queuedInputs = InputQueue<TerminalInput>()

    /// The OSC 5522 paste in progress, if any (`TerminalMIMEPaste.swift`),
    /// and one its last reply completed, for the parser to hand out ahead of
    /// whatever came after that reply.
    var mimePaste = MIMEPasteSession()
    var completedMIMEPaste: TerminalInput?

    /// Whether the app takes a paste of a MIME type — what the paste session
    /// asks of each type a paste event lists (``MIMEPasteSession/acceptsType``).
    /// Set by the app from its input handler; `nil` reads the first picture.
    var acceptsPasteType: ((String) -> Bool)? {
        get { mimePaste.acceptsType }
        set { mimePaste.acceptsType = newValue }
    }

    /// Colour answers the terminal volunteered, siphoned out of the keystrokes
    /// by the parser and waiting for the run loop to take them.
    ///
    /// Empty except between a reply landing and the end of that frame's drain,
    /// where `AppRunner` hands what is here to
    /// `RenderLoop.noteVolunteeredColorReplies`. Bounded, because a `Terminal`
    /// with no run loop behind it — a test, a one-off render — never drains it.
    ///
    /// Declared here for the reason the parser state above it is: the code that
    /// owns it lives in `Terminal+Replies.swift`, and an extension cannot hold
    /// stored properties.
    var volunteeredColorReplies: [UInt8] = []

    /// Whether the terminal has answered the fence (`CSI 0 n`) of a colour
    /// request made after the startup exchange, since the run loop last took it.
    ///
    /// Kept apart from ``volunteeredColorReplies`` rather than among them, for
    /// the reason ``takeStatusFence()`` gives: the reply walk stops at a fence.
    var sawVolunteeredStatusFence = false

    /// The raw byte source feeding the parser, as a closure. Production reads
    /// from stdin; tests set a closure to script split reads deterministically,
    /// since the parser is otherwise impossible to drive without a live TTY.
    /// Kept as ``byteSource``.
    var readSource: (UnsafeMutableBufferPointer<UInt8>) -> Int {
        get { { [byteSource] buffer in unsafe byteSource.read(into: buffer) } }
        set { byteSource = unsafe ClosureByteSource(body: newValue) }
    }

    /// Where ``readSource`` reads: see ``TerminalByteSource``.
    #if canImport(WASILibc)
        private var byteSource: any TerminalByteSource = unsafe ClosureByteSource { buffer in
            guard let base = buffer.baseAddress else { return 0 }
            while true {
                let n = unsafe read(STDIN_FILENO, base, buffer.count)
                // Retry only on EINTR (a signal interrupted the read before any byte
                // arrived); surface everything else — n >= 0, or a real error / the
                // benign EAGAIN of a non-blocking fd with no data — unchanged, which
                // `appendDrain`'s `n > 0` check already handles.
                if n < 0 && errno == EINTR { continue }
                return n
            }
        }
    #elseif os(Windows)
        /// Reads what the console's reader holds (``consoleInput``).
        private lazy var byteSource: any TerminalByteSource = unsafe ClosureByteSource { [consoleInput] buffer in
            unsafe consoleInput.read(into: buffer)
        }

        /// The console's input, read on a thread of its own while raw mode is
        /// on: standard input on Windows, and the console's resizes.
        let consoleInput = ConsoleInput()
    #else
        /// Reads stdin as it shares it with ``quitKeyWatch``, which may have
        /// read what is next.
        private lazy var byteSource: any TerminalByteSource = unsafe ClosureByteSource { [input = quitKeyWatch.input] buffer in
            unsafe input.read(into: buffer)
        }

        /// What quits a hung app on the quit key, while the driver has given it
        /// up to ask first (``refreshStallWatch()``). Its thread is the run
        /// loop's to start.
        let quitKeyWatch = UnreadQuitKeyWatch()
    #endif

    /// Where everything this terminal writes goes, and how a startup exchange
    /// waits for its reply, or `nil` for the real terminal: stdout, and `poll`
    /// on stdin.
    ///
    /// The other half of ``readSource``, which ``fencedExchange(request:timeout:sawFence:)``
    /// reads through. A test sets both, so an exchange runs against scripted
    /// replies without a TTY, and every byte the terminal is sent — a query,
    /// a mode ``enableRawMode()`` turns on, a frame — can be read back rather
    /// than printed to the console the tests run in. While it is set the
    /// process's termios is left alone and no signal handler is armed: the
    /// scripted terminal is the test's, and the process's own is not. What
    /// would have been armed goes to the transport instead
    /// (``ExchangeTransport/armSignalRestore``).
    var exchangeTransport: ExchangeTransport?

    #if !os(Windows)
        /// The descriptor TUI draws on, and measures the terminal through:
        /// standard output, until something points standard output elsewhere
        /// and hands TUI a descriptor of its own for the terminal. Every frame,
        /// query and restore goes here, and the signal handler's debt too
        /// (``armSignalRestore()``). Windows draws through the console's
        /// standard handle instead (`StandardHandle`).
        var outputDescriptor: Int32 = STDOUT_FILENO
    #endif

    /// The original terminal settings, on a platform that has them.
    ///
    /// WebAssembly's wasip1 has no `termios`: a wasm program is handed a stream
    /// of bytes and has no line discipline to turn off, because there is none
    /// in front of it. Everything else raw mode does — bracketed paste, the
    /// modifier-key mode, mouse tracking — is escape sequences, and those are
    /// the terminal's business rather than the kernel's, so they are sent on
    /// every platform alike. Windows has its console's modes instead, which
    /// raw mode sets as it would `termios` (``ConsoleModes``).
    #if os(Windows)
        /// The console's modes as the shell had them, while this terminal has
        /// the console in its own (``takeConsole()``): from the first write
        /// that needs escape sequences interpreted to the hand-back, which
        /// writes the last (``handBack(farewell:restoringStyling:)``). Longer
        /// than raw mode, which the hand-back turns off before it writes.
        private var originalConsoleModes: ConsoleModes?

        /// The modes ``giveBackConsole()`` last gave the console back in: what
        /// a hand-off's return puts back before the console is taken again
        /// (``putBackLineSettingsHandedOver()``).
        private var consoleModesHandedOver: ConsoleModes?
    #elseif !canImport(WASILibc)
        private var originalTermios: termios?

        /// The line discipline a scripted terminal (``exchangeTransport``)
        /// sets instead of standard input's, which belongs to whatever runs
        /// the tests: none, unless a test hands one in.
        var scriptedLineDiscipline: LineDiscipline?

        /// The line discipline raw mode sets: standard input's, or for a
        /// scripted terminal ``scriptedLineDiscipline``.
        var lineDiscipline: LineDiscipline? {
            exchangeTransport == nil ? .standardInput : scriptedLineDiscipline
        }
    #endif

    /// Whether the user's quit key is masked in the driver
    /// (``maskQuitKey(for:confirming:)``): the last state set, which a resume's raw mode
    /// is made with too.
    private(set) var quitKeyMasked = false

    /// The app's bindings on the chords the quit key's byte could be, as
    /// last handed to ``maskQuitKey(for:confirming:)``: what the mask follows, and
    /// what arms the stall watchdog (``refreshStallWatch()``).
    private(set) var quitKeyBindings = QuitKeyBindings.unbound

    /// Whether the user's quit key is to ask before it quits, as last handed to
    /// ``maskQuitKey(for:confirming:)``: the mask follows it, and it decides what
    /// watches for a hung app (``refreshStallWatch()``).
    private(set) var quitKeyConfirms = false

    #if !canImport(WASILibc) && !os(Windows)
        /// The lock every write to standard output takes, shared with the
        /// stall watchdog (`StallWatchdog`), which pops the kitty keyboard
        /// protocol's flags under it while the main loop is stalled — never
        /// in the middle of a frame.
        let writeGate = TerminalWriteGate()
    #endif

    // Before 2026-10-06 a `SIGQUIT` left every image in the terminal.
    /// What a quit writes ahead of the hand-back, kept current for a
    /// `SIGQUIT`, which skips the teardown: a delete for each hairline strip
    /// (`HairlineLayer.owedDeletes`), which on iTerm2 would otherwise stay on
    /// the shell's screen, and for each image the app put in the terminal
    /// (`TerminalImageStore.farewell(fitting:)`), which the terminal
    /// otherwise keeps for as long as IT runs. The run loop has it spelled
    /// after every frame that made or deleted a strip or put an image in or
    /// took one out (``oweFarewell(for:hairlines:)``), and it is owed from
    /// then on (``armSignalRestore()``). The pictures under text need nothing
    /// of their own: they are placements of the image store's copies, and a
    /// copy's delete takes its placements with it.
    ///
    /// At most ``quitFarewellCapacity`` bytes, whole deletes only: the strips
    /// first (sixteen at most, a few hundred bytes), then about 600 images.
    /// One more is left in the terminal by a `SIGQUIT`; an orderly quit
    /// deletes them all.
    private(set) var quitFarewell = "" {
        didSet {
            if quitFarewell != oldValue { armSignalRestore() }
        }
    }

    /// The image store's generation ``quitFarewell`` was last spelled from.
    private var owedImageGeneration = 0

    /// The hairline layer's strip generation ``quitFarewell`` was last
    /// spelled from.
    private var owedHairlineGeneration = 0

    /// Whether frame buffering is active.
    ///
    /// When `true`, ``write(_:)`` appends to ``frameBuffer`` instead of
    /// writing to `STDOUT_FILENO` immediately.
    private var isBuffering = false

    /// Whether the alternate screen is up: entered and not yet left. What a
    /// `SIGQUIT` leaves (``quitDebt``).
    private(set) var isOnAlternateScreen = false

    /// Collects all output bytes during a buffered frame.
    ///
    /// Starts empty, grows via ``write(_:)`` calls, flushed by ``endFrame()``.
    /// Initial capacity of 16 KB covers typical frames without reallocation.
    private(set) var frameBuffer: [UInt8] = []

    /// A copy of the last fully-assembled frame, as it was sent, saved just
    /// before it is flushed to the terminal. Used by
    /// ``dumpLastFrame(inDirectory:)`` so that a debugging snapshot can be
    /// written without re-rendering.
    private(set) var lastFrameData: [UInt8] = []

    /// How many bytes every frame so far has sent: what `TUI_FRAME_TRACE` subtracts.
    private(set) var frameBytesSent = 0

    /// Whether a frame that writes a row holds the terminal's
    /// display while it is drawn (DEC mode 2026, synchronised output): yes,
    /// unless `TUI_SYNCHRONIZED_OUTPUT=0`, or the terminal said at startup
    /// that the mode does nothing here (``applyModeVerdicts(_:environment:)``).
    /// See ``beginSynchronizedUpdate()``.
    var synchronizesOutput: Bool

    /// Where this frame's begin marker sits in ``frameBuffer``, or `nil` when
    /// the frame has none: before ``beginSynchronizedUpdate()``, with
    /// ``synchronizesOutput`` off, and outside a frame.
    private var synchronizedUpdateStart: Int?

    /// Whether the cursor has been moved to a row since the begin marker, or a
    /// picture on screen edited: a frame that changes what is shown is held (see
    /// ``beginSynchronizedUpdate()``).
    private var synchronizedDrawsRow = false

    // The plan in `Documentation/Historical/Terminals/Ghostty VT reference adoption study.md`,
    // K3, made Apple Terminal's card the precondition.
    /// Whether autowrap stays on while the app runs: on Apple Terminal, until
    /// a card measures it there, and everywhere else it goes off
    /// (``outputModesOn``).
    ///
    /// Apple Terminal's card comes first: its phantom right-edge
    /// repaint (`FrameDiffWriter.repaintRightEdge`) and the peak its clip lets
    /// an over-advancer reach at the last cell were both written against a row
    /// that wraps. So it runs with the terminal's default, which it asserts
    /// (``outputModesOn`` turns autowrap on there) rather than inherits: a
    /// window a killed program left with autowrap off would otherwise run the
    /// clip's bet on a row that does not wrap. Decided by the environment as
    /// the terminal is made, and again once the terminal has said who it is
    /// (``adoptHost(environment:)``).
    private(set) var keepsAutowrap: Bool

    /// Creates a new terminal instance.
    ///
    /// - Parameter environment: Where `TUI_SYNCHRONIZED_OUTPUT` is read
    ///   from, and the host that decides ``keepsAutowrap``: the process's
    ///   own, unless a test poses another.
    init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        frameBuffer.reserveCapacity(Self.usualFrameCapacity)
        synchronizesOutput = Self.synchronizedOutputAllowed(environment: environment)
        let choices = HostChoices(environment: environment)
        keepsAutowrap = choices.keepsAutowrap
        capturesShiftClicks = choices.capturesShiftClicks
        pointerShapeHost = choices.pointerShapeHost
        hostState.pointerShape = choices.pointerShape
    }

    /// What this class decides by which terminal it writes to.
    private struct HostChoices {
        let keepsAutowrap: Bool
        let capturesShiftClicks: Bool
        let pointerShapeHost: PointerShapeHost?

        @MainActor
        init(environment: [String: String]) {
            let isAppleTerminal = TerminalHost.detectAppleTerminal(environment: environment)
            keepsAutowrap = isAppleTerminal
            capturesShiftClicks = !isAppleTerminal && Terminal.shiftClicksAllowed(environment: environment)
            pointerShapeHost = TerminalClient.pointerShapeHost(
                override: TerminalClient.pointerShapeSupport, environment: environment)
        }

        /// The pointer's setting on ``pointerShapeHost``, with nothing sent yet.
        var pointerShape: TerminalHostSetting<String>? {
            pointerShapeHost.map { host in
                TerminalHostSetting(
                    unset: PointerShapeHost.sequence(naming: host.unsetName), reset: PointerShapeHost.reset,
                    unsetSettles: false)
            }
        }
    }

    /// Decides again what ``init(environment:)`` decided by which terminal
    /// this is, now that it has said so: raw mode, and so autowrap, came
    /// before the question. Autowrap is written only where it changes, on or
    /// off. Before the first frame, so nothing else has been sent yet.
    ///
    /// - Parameter environment: The process's, as the terminal's answer
    ///   corrects it (`TerminalHost.environment`).
    func adoptHost(environment: [String: String]) {
        let choices = HostChoices(environment: environment)
        capturesShiftClicks = choices.capturesShiftClicks
        if pointerShapeHost != choices.pointerShapeHost {
            pointerShapeHost = choices.pointerShapeHost
            hostState.pointerShape = choices.pointerShape
        }
        if keepsAutowrap != choices.keepsAutowrap {
            keepsAutowrap = choices.keepsAutowrap
            if isRawMode { writeImmediate(outputModesOn) }
        }
        armSignalRestore()
    }

    /// Destructor ensures raw mode is disabled.
    ///
    /// Note: `deinit` cannot be actor-isolated, so we use `MainActor.assumeIsolated`,
    /// which is safe because `Terminal` instances are created and released under
    /// main-actor isolation (in `AppRunner`) — the last reference goes away there,
    /// so this runs in the main actor's context.
    ///
    /// The isolation is the guarantee, not a thread: which OS thread drains the
    /// main actor is not fixed, and on Linux it is a cooperative pool thread
    /// rather than the process main thread (measured; see the "Thread
    /// correctness" note in TUICore's `StackGuard`).
    deinit {
        if isRawMode {
            MainActor.assumeIsolated {
                disableRawMode()
            }
        }
    }
}

// MARK: - Internal API

extension Terminal {
    /// Enables raw mode for direct character handling.
    ///
    /// In raw mode:
    /// - Each keystroke is reported immediately (without Enter)
    /// - Echo is disabled
    /// - Ctrl+C and Ctrl+Z arrive as keys, not as signals, while the user's
    ///   quit key (`⌃\`) still quits, by `SIGQUIT`
    ///   (``rawModeAttributes(from:)``)
    func enableRawMode() {
        guard !isRawMode else { return }

        // A scripted terminal (``exchangeTransport``) has no line discipline
        // of its own, and the one on stdin then belongs to whatever runs the
        // tests (``lineDiscipline``).
        #if os(Windows)
            takeConsole()
            if let original = originalConsoleModes {
                ConsoleModes.raw(from: original).apply()
                consoleInput.resume()
            }
        #elseif !canImport(WASILibc)
            // Set at once (`TCSANOW`), not `TCSAFLUSH`: a flush threw away
            // whatever the user typed before raw mode was on, so a key pressed
            // as the app started (or as it came back from a suspend) vanished.
            // A half-typed line is handed on as it stands when canonical input
            // goes off. Handing the terminal back still flushes (see
            // `disableRawMode`): keys typed at the app must not reach the shell.
            if let lineDiscipline, let original = lineDiscipline.get() {
                originalTermios = original
                lineDiscipline.set(
                    Self.rawModeAttributes(from: original, maskingQuitKey: quitKeyMasked), TCSANOW)
            }
        #endif
        isRawMode = true

        // The defaults every frame relies on, asserted rather than assumed:
        // a program killed before it put them back leaves them for the next
        // one (``inheritedDefaults``). Then the output modes TUI runs in,
        // which ``disableRawMode()`` puts back (``outputModesOn``).
        writeImmediate(Self.inheritedDefaults + outputModesOn)

        // Enable bracketed paste mode so that terminal paste operations
        // are wrapped in ESC[200~ ... ESC[201~ markers. This allows the
        // application to detect pasted text and insert it as a single
        // bulk operation instead of processing each character individually.
        // Not where the terminal said the mode does nothing here.
        if setsBracketedPaste { writeImmediate("\u{1B}[?2004h") }

        // Ask for focus reports (mode 1004): `ESC [ I` when the window, tab or
        // pane gains focus and `ESC [ O` when it loses it, which the run loop
        // turns into `ScenePhase.inactive` and back. Always on. A terminal
        // without the mode ignores the request and never reports, and neither
        // does tmux without `focus-events on`, so the phase then simply stays
        // `.active`. A report sent the moment this is enabled can be swallowed
        // by the startup queries that read stdin next. See
        // Documentation/Terminals/Terminal compatibility survey.md, "Focus reporting (mode 1004)".
        writeImmediate("\u{1B}[?1004h")

        // Ask to be told when the terminal's own palette changes (DEC mode
        // 2031): it then sends `CSI ? 997 ; Ps n`, which `TerminalColorRefresher`
        // turns into asking what it paints now. Without it, a theme flipped
        // under a running app goes unnoticed until something else asks — a
        // resize, or the window taking the focus back.
        //
        // Sent to every host, measured or not, as the focus request above is.
        // On the five hosts measured (2026-09-14) it printed nothing and moved
        // no cursor, and tmux sets it on its own clients at attach; Ghostty is
        // unmeasured. Not sent again, on a resume, to a terminal that said at
        // startup the mode does nothing here (DECRQM, asked only where
        // identification shows it safe: `TerminalModeReport`). See
        // Documentation/Terminals/Terminal compatibility survey.md, "Colour-palette update
        // notifications (mode 2031)".
        if asksColorSchemeReports { writeImmediate("\u{1B}[?2031h") }

        // Ask xterm-compatible terminals (iTerm2, Ghostty, kitty, wezterm,
        // gnome-terminal, …) to report modified cursor keys in canonical
        // `ESC[1;<mod><letter>` form so that combinations like
        // Shift+Option+Left arrive with both modifier bits set. Without
        // this, many terminals fall back to a stripped form that drops
        // the Option modifier and reports only Shift.
        //
        //   `CSI > 1 ; 2 m`  — modifyCursorKeys = 2 (canonical reporting)
        //
        // macOS Terminal.app ignores this hint; users on Terminal.app who
        // want word-level Shift+Option selection need to remap the key in
        // its preferences (or use a terminal with full modifier support).
        writeImmediate("\u{1B}[>1;2m")

        // The kitty keyboard protocol, on the way back from a suspend: the
        // flags negotiated at startup, pushed again without asking. At
        // startup nothing is negotiated yet, so this does nothing; the
        // negotiation pushes once it has its answer.
        repushKeyboardFlags()

        // Should the process die of a signal from here on, the modes just
        // turned on and the shell's termios are owed back.
        armSignalRestore()
        refreshStallWatch()

        // Mouse tracking is now managed dynamically by
        // ``applyMouseSupport(_:)`` — see ``MouseSupport`` for the
        // selection of tracking modes. We always end up enabling SGR
        // extended position reporting (?1006h) when any mouse feature
        // is requested.
    }

    // The owner's rule (2026-10-06): the driver's quit is the backup that ends a
    // hung app.
    /// Masks the user's quit key in the driver, or gives it back, for the
    /// app's declared `bindings` on the chords its byte could be
    /// (`InputHandler.quitKeyBindings(byte:hostAliases:)`), asked after
    /// every frame: masked for a binding on the quit key's own chord, and for
    /// one on ⌃4, ⌃| or ⌃⇧\ only in the legacy encoding, where they may be
    /// its byte (``QuitKeyBindings/masksQuitKey(inLegacyEncoding:)``); and masked
    /// whenever it is `confirming`, to ask before it quits. The driver can't ask,
    /// and its signal reaches every process in the group, the app's children among
    /// them, as soon as the key is pressed. A hung app can't ask either, so what
    /// quits it then is ``quitKeyWatch``, which needs no driver.
    ///
    /// The driver's quit is the backup that
    /// ends a hung app, and stays live unless the app binds the key — ⌃\\
    /// itself, or ⌃4, ⌃| or ⌃⇧\ where the terminal may send ⌃\\'s byte for
    /// them — and then the byte arrives as a key, which the app's bindings
    /// hear first and which quits where none takes it (`InputHandler`). What
    /// that costs: while masked, a HUNG app does not quit by the key. Nor,
    /// under the kitty keyboard protocol, while a binding on ⌃4, ⌃| or ⌃⇧\\
    /// is on screen, though the driver's quit is live there: the stall
    /// watchdog is not armed for it (``refreshStallWatch()``).
    ///
    /// Sets the line discipline only when the mask changes, and at once
    /// (`TCSANOW`: unlike raw mode's own `TCSAFLUSH`, no typed-ahead input is
    /// thrown away). Kept across a suspend: the resume's raw mode is made
    /// with it. The teardown puts the user's termios back whole, as ever.
    func maskQuitKey(for bindings: QuitKeyBindings, confirming: Bool = false) {
        let confirming = confirming && quitKeyByte != nil
        let masked = confirming || bindings.masksQuitKey(inLegacyEncoding: keyboardEnhancement.isEmpty)
        guard bindings != quitKeyBindings || confirming != quitKeyConfirms || masked != quitKeyMasked else { return }
        quitKeyBindings = bindings
        quitKeyConfirms = confirming
        let maskChanged = masked != quitKeyMasked
        quitKeyMasked = masked
        refreshStallWatch()
        // Windows has no driver to mask the key in: the chain reads it always.
        #if !canImport(WASILibc) && !os(Windows)
            guard maskChanged, isRawMode, let lineDiscipline, let original = originalTermios else { return }
            lineDiscipline.set(Self.rawModeAttributes(from: original, maskingQuitKey: masked), TCSANOW)
        #endif
    }

    /// Arms the stall watchdog while it can do some good, and disarms it
    /// otherwise: armed while raw mode is on, the kitty keyboard protocol's
    /// flags are pushed, and the user's quit key is live in the driver — not
    /// turned off by the user — and would stay live after the watchdog's
    /// pop: the app declares no binding on a chord its byte could be in the
    /// legacy encoding the pop puts the terminal in (``quitKeyBindings``).
    /// Called at each of those changes.
    ///
    /// The legacy encoding's answer, not the protocol's: under the protocol
    /// a ⌘4 shortcut (⌃4) leaves the driver's quit live, since ⌃4 arrives
    /// as itself — but after a pop the terminal may send ⌃\\'s 0x1C for ⌃4
    /// (kitty, Ghostty, WezTerm and foot do, by the protocol's table of the
    /// legacy encoding), and the driver, never told to mask it, would quit
    /// the app on the user's ⌃4 during a slow frame. So with one on screen a
    /// hung app does not quit by ⌃\ under the protocol either, as it does
    /// not where the quit is masked.
    ///
    /// While the quit key asks first (``quitKeyConfirms``) the watchdog has
    /// nothing to do, a pop handing the key to a driver that has given it up, and
    /// the quit key's watch does the job instead: armed with raw mode on, for
    /// an app whose bindings leave the key's byte its own.
    func refreshStallWatch() {
        #if !canImport(WASILibc) && !os(Windows)
            let unbound = isRawMode && quitKeyByte != nil && quitKeyBindings == .unbound
            writeGate.setArmed(unbound && keyboardFlagsPushed && !quitKeyConfirms)
            quitKeyWatch.setArmed(byte: unbound && quitKeyConfirms ? quitKeyByte : nil)
        #endif
    }

    /// The user's quit key, as the byte a legacy encoding sends for it: what
    /// the driver turns into `SIGQUIT` while raw mode is on
    /// (``rawModeAttributes(from:)``) — ⌃\\'s 0x1C unless the user moved it —
    /// or `nil` where there is none: turned off, signals off, or no line
    /// discipline (a scripted terminal, wasip1). Read from the termios raw
    /// mode was made from, so `nil` until raw mode is first on. Where the
    /// terminal speaks the kitty keyboard protocol the key arrives as a
    /// report instead, which the input chain offers the app's bindings and
    /// turns into the signal where none takes it (`InputHandler.quitKey`).
    /// The user's key whether or not the driver's quit is masked
    /// (``maskQuitKey(for:confirming:)``).
    var quitKeyByte: UInt8? {
        #if canImport(WASILibc)
            return nil
        #elseif os(Windows)
            // No driver, and so no user's setting of it: ⌃\, which the console
            // sends as 0x1C, read by the chain (`QuitKeyReport`). Ctrl-Break is
            // the console's own quit, raised whatever the app is doing.
            return originalConsoleModes == nil ? nil : 0x1C
        #else
            return originalTermios.flatMap(Self.quitKeyByte(of:))
        #endif
    }

    /// Disables raw mode and restores normal terminal operation.
    func disableRawMode() {
        guard isRawMode else { return }

        // The output modes back first (``outputModesOff``): a frame's hold on
        // the display let go, should a failed write have left one open, so
        // what the shell is handed is shown at once; and autowrap on.
        writeImmediate(outputModesOff)

        // The kitty keyboard protocol's flags off first, while the alternate
        // screen whose stack they were pushed on is still up, so the keys the
        // shell reads next are the legacy bytes it expects.
        popKeyboardFlags()

        writeImmediate(inputModesOwed)
        hostState.noteResets()
        appliedMouseMode = .none
        pixelMouse.noteModesReset()
        mimePaste.reset()
        completedMIMEPaste = nil

        // Put grapheme clustering back only if we turned it on: the mode
        // outlives the process, so leaving it changed would hand the next
        // program a terminal we reconfigured.
        if pinnedGraphemeClustering {
            writeImmediate(Self.graphemeClusteringOff)
            pinnedGraphemeClustering = false
        }

        // Absent only where ``enableRawMode()`` left the termios alone: a
        // scripted terminal's.
        #if os(Windows)
            // The input back as the shell had it; the output's escape
            // sequences stay interpreted until the hand-back's last write
            // (``giveBackConsole()``).
            if let original = originalConsoleModes {
                consoleInput.pause()
                var modes = ConsoleModes.raw(from: original)
                modes.input = original.input
                modes.inputCodePage = original.inputCodePage
                modes.apply()
            }
        #elseif !canImport(WASILibc)
            if let original = originalTermios {
                lineDiscipline?.set(original, TCSAFLUSH)
            }
        #endif
        isRawMode = false
        refreshStallWatch()
        // Torn down in order: a signal from here on owes the terminal nothing.
        if exchangeTransport == nil { FatalSignalTerminalRestore.disarm() }
    }

    #if os(Windows)
        /// Sets the console's modes and code pages as ``giveBackConsole()``
        /// last gave them back, again: after a hand-off to another program,
        /// whatever it left. As the POSIX arm does with the line settings,
        /// and as there, the input the other program left unread is dropped
        /// (``discardUnreadConsoleInput()``). Does nothing while this
        /// terminal has the console, or before it ever had.
        func putBackLineSettingsHandedOver() {
            guard originalConsoleModes == nil, let handedOver = consoleModesHandedOver else { return }
            handedOver.apply()
            discardUnreadConsoleInput()
        }

        /// Drops the records the console holds that nothing has read: at
        /// each end of a hand-off. On the way out they were typed at the
        /// app, which has stopped reading, and the other program would read
        /// them as its own; a POSIX terminal drops them as raw mode goes off
        /// (`TCSAFLUSH`). On the way back they are what the other program
        /// left. What the reader had already read stays the app's
        /// (``ConsoleInput``). Leaves a scripted terminal's console alone.
        func discardUnreadConsoleInput() {
            guard exchangeTransport == nil else { return }
            ConsoleModes.discardUnreadInput()
        }
    #elseif !canImport(WASILibc)
        // The flush: TUI-HANDOFF-FLUSH (a) (owner, 2026-12-27).
        /// Sets the line settings ``disableRawMode()`` last gave back, again:
        /// after a hand-off to another program, whatever it left and however
        /// it ended.
        ///
        /// ``enableRawMode()`` takes what the terminal has as the user's own,
        /// and ``disableRawMode()`` gives that to the shell at the quit. Right
        /// after a suspend, where the shell had the terminal; after an editor
        /// killed in raw mode it left the shell with no echo and no line
        /// editing until `stty sane`. A closure cannot say how its program
        /// ended, so the settings handed over are put back after every
        /// hand-off, and a change the other program made on purpose goes with
        /// them. Does nothing in raw mode, or before raw mode was ever on.
        ///
        /// Set with `TCSAFLUSH`, which drops the input the other program
        /// left unread: a second Return after an editor's `:wq` was otherwise
        /// the app's first key, and pressed the focused button, which may be
        /// the one that opened the editor. Only here: ``enableRawMode()``
        /// still sets at once, so a key pressed as the app starts or comes
        /// back from a suspend is kept.
        func putBackLineSettingsHandedOver() {
            guard !isRawMode, let original = originalTermios else { return }
            lineDiscipline?.set(original, TCSAFLUSH)
        }
    #endif

    // Apple Terminal's shapes: `Documentation/Terminals/Terminal compatibility
    // survey.md`, "Asking the terminal — Device Attributes". Found by reading
    // Ghostty's VT reference (`Documentation/Terminals/Ghostty VT reference
    // adoption study.md`, K2; DECLRMM, which K6 names, joined in review).
    /// The terminal state a frame takes for granted, put back to the power-on
    /// defaults by ``enableRawMode()``, at startup and on every resume.
    ///
    /// Each of these outlives the program that set it, so a killed `vim`,
    /// `less` or `htop`, or a shell that sends terminfo's `smkx` without its
    /// `rmkx`, hands the next program a terminal that is not in its defaults:
    ///
    /// - `CSI r` (DECSTBM, no parameters): the scrolling region back to the
    ///   whole screen. With origin mode off an absolute cursor move ignores a
    ///   region; what one left by a crashed program confines is scrolling — a
    ///   line feed at its bottom margin scrolls only the region — which no
    ///   frame does but with a region of its own, set and let go in the same
    ///   breath (``ScrollOutput``: on the hosts measured to do it right,
    ///   unless `TUI_SCROLL_OUTPUT=off`).
    /// - `CSI ? 69 l`: left-right margin mode (DECLRMM) off. While it is on,
    ///   left and right margins a program set (DECSLRM; tmux sets them where
    ///   the terminal has them) stop or wrap every row at the right margin,
    ///   and `CSI s` sets margins instead of saving the cursor. Off, margins
    ///   do not apply, and resetting it puts them back to the full width
    ///   (xterm's control-sequence notes and the VT510 manual say so).
    /// - `CSI ? 6 l`: origin mode (DECOM) off. On, every row (and column) number
    ///   is taken relative to the region and the margins and clamped into
    ///   them: this, not the region alone, is what offsets or clamps a frame.
    /// - `CSI ? 1 l`: cursor keys back to normal mode (DECCKM), so arrows,
    ///   Home and End arrive as `CSI A`… rather than their SS3 spellings —
    ///   which the parser reads as well, for a terminal that sends them
    ///   anyway (`KeyEvent.parse`).
    /// - `ESC >`: the keypad back to numeric mode (DECKPNM), so its keys
    ///   arrive as the characters on them.
    ///
    /// None is restored on the way out: these are the defaults a shell
    /// expects. All five are shapes Apple Terminal consumes: `CSI r` has no
    /// `?` and no intermediate byte, `?69l`, `?6l` and `?1l` a `?` and no
    /// intermediate, and `ESC >` is a two-byte VT100 escape.
    static let inheritedDefaults = "\u{1B}[r" + "\u{1B}[?69l" + "\u{1B}[?6l" + "\u{1B}[?1l" + "\u{1B}>"

    // modifyCursorKeys: `Documentation/Terminals/Terminal compatibility survey.md`,
    // "modifyCursorKeys (XTMODKEYS)".
    /// Turns off every input mode ``enableRawMode()`` turned on, in one write
    /// — the orderly teardown's, and the debt a signal pays
    /// (``armSignalRestore()``):
    ///
    /// - modifyCursorKeys back to the terminal's initial value: `CSI > 1 m`,
    ///   the resource named with no value, which xterm's control-sequence
    ///   notes (XTMODKEYS) say resets it to its initial value — xterm's own
    ///   default is 2, what ``enableRawMode()`` sets, or whatever the user
    ///   configured. Not `CSI > 1 ; 0 m`: that SETS it, to 0, and every quit
    ///   changed how the user's xterm sent a modified arrow key. Read from
    ///   ctlseqs, not measured;
    /// - every mouse tracking mode this process might have enabled, and SGR
    ///   coordinates (a terminal ignores a disable for a mode that is not on);
    /// - focus reports, so the shell (or whatever runs after a suspend or
    ///   quit) is not sent `ESC [ I` / `ESC [ O` it never asked for;
    /// - palette-change reports (mode 2031), for the same reason: the mode
    ///   outlives this process, and the shell never asked to be told about
    ///   themes;
    /// - OSC 5522 paste events, where they were set (a terminal ignores a
    ///   reset of a mode it does not have, as Apple Terminal does 2031's);
    /// - bracketed paste.
    ///
    /// Shift is handed back after it (``shiftEscapeOff``) where it was asked
    /// for: see ``inputModesOwed``.
    static let inputModesOff =
        "\u{1B}[>1m"
        + "\u{1B}[?1016l\u{1B}[?1006l\u{1B}[?1003l\u{1B}[?1002l\u{1B}[?1000l"
        + "\u{1B}[?1004l"
        + "\u{1B}[?2031l"
        + "\u{1B}[?5522l"
        + "\u{1B}[?2004l"

    /// ``inputModesOff``, and Shift handed back to the terminal
    /// (``shiftEscapeOff``) where this terminal asks for Shift-clicks
    /// (``capturesShiftClicks``): what a teardown writes and a signal is
    /// owed. Owed whether or not reporting is on now: `CSI > 0 s` is the
    /// terminal's default, so handing back what was not taken changes
    /// nothing.
    ///
    /// Headed by what the app set outside the grid put back
    /// (``TerminalHostState/resets``): the pointer's shape, once one has been
    /// sent, by the empty name every host reads as a reset. Before the mouse
    /// modes go off, because on Ghostty their going off is itself the reset,
    /// to the I-beam a shell has, and nothing may follow it that sets a shape.
    var inputModesOwed: String {
        hostState.resets
            + (capturesShiftClicks ? Self.inputModesOff + Self.shiftEscapeOff : Self.inputModesOff)
    }

    /// Puts back the grapheme-clustering mode this process pinned on
    /// (``pinnedGraphemeClustering``).
    static let graphemeClusteringOff = "\u{1B}[?\(TerminalModeQuery.graphemeClustering)l"

    // Found by reading Ghostty's VT reference
    // (`Documentation/Historical/Terminals/Ghostty VT reference adoption study.md`, K3).
    /// The output modes TUI runs in, set by ``enableRawMode()`` at startup
    /// and on every resume, and put back by ``outputModesOff``:
    ///
    /// - Autowrap off (DECAWM, `CSI ? 7 l`), except where it is kept on
    ///   (``keepsAutowrap``: Apple Terminal, until its card), where it is
    ///   turned on (`CSI ? 7 h`), as the inherited defaults are asserted, not
    ///   assumed. Every row TUI
    ///   writes is as wide as the screen by its own count, and nothing it draws
    ///   relies on wrapping. Where a host advances a cluster further than
    ///   TUI counted — a host it has not measured, or iTerm2 with
    ///   "ambiguous characters are wide" — the row wrapped into the next one,
    ///   and on the bottom row scrolled the whole screen up a line, leaving the
    ///   diff writer's picture of the screen wrong until something invalidated
    ///   it. With autowrap off the row loses its own last cells instead. Costs
    ///   nothing per frame. `?`, no intermediate byte: the shape Apple Terminal
    ///   consumes, which matters because over ssh it is sent before the host
    ///   is known.
    var outputModesOn: String {
        keepsAutowrap ? Self.autowrapOn : Self.autowrapOff
    }

    /// `CSI ? 7 l`: autowrap (DECAWM) off.
    static let autowrapOff = "\u{1B}[?7l"

    /// `CSI ? 7 h`: autowrap (DECAWM) on, every terminal's default.
    static let autowrapOn = "\u{1B}[?7h"

    /// Puts back every output mode the frames may have changed, in one write —
    /// the orderly teardown's, and the head of the debt a signal pays:
    ///
    /// - the end of a synchronised update (``synchronizedUpdateEnd``), where
    ///   frames are held at all. A frame sends its own end marker in the
    ///   write that sends its begin marker, so this matters only where that
    ///   write failed partway, or a signal landed in the middle of it. Then
    ///   the terminal goes on holding its display: Ghostty for a second (its
    ///   `sync_reset_ms`), other hosts for as long as they do, unmeasured.
    ///   Harmless where nothing is held.
    /// - autowrap back on (`CSI ? 7 h`), the default a shell expects:
    ///   ``outputModesOn`` turned it off. Not per screen, so leaving the
    ///   alternate screen does not put it back. Sent where it was kept on too:
    ///   harmless there, and one debt for every host.
    /// - the pen back to its defaults (``penReset``): no hyperlink open and
    ///   no styling in force. A frame closes every link it opens and the
    ///   teardown resets the styling a frame left, but a signal can land in
    ///   the middle of a row, and a crash's debt was paid with both still on:
    ///   the shell's prompt, and everything after it, drawn in the frame's
    ///   colours and as one link to the app's last URL.
    var outputModesOff: String {
        (synchronizesOutput ? Self.synchronizedUpdateEnd : "") + Self.autowrapOn + Self.penReset
            + (ScrollOutput.configured != .off ? Self.scrollRegionReset : "")
    }

    /// `ESC ] 8 ; ; ST` and `CSI 0 m`: whatever hyperlink is open closed
    /// (OSC 8 with no destination, `TerminalHyperlink.closing`), and the
    /// styling reset. Shapes every host consumes: an OSC, which even Apple
    /// Terminal parses, and a plain SGR.
    static let penReset = TerminalHyperlink.closing + ANSIRenderer.reset

    /// A band's region and margins back to the whole screen, should a signal or
    /// a failed write cut a frame between setting them and letting them go.
    /// `CSI r` homes the cursor, so it is saved around them: a crash's report
    /// starts where the frame left it, not over the top row. Sent unless
    /// `TUI_SCROLL_OUTPUT=off`: whether frames can set either is the host's to
    /// say (``ScrollOutput/level(_:on:holds:)``), and where none can, the
    /// reset is a no-op every terminal parses.
    static let scrollRegionReset = "\u{1B}7\u{1B}[r\u{1B}[?69l\u{1B}8"

    /// What the terminal is owed, should the process die of a signal now:
    /// everything it has been changed by — the output modes and the pen
    /// (``outputModesOff``), the kitty flags
    /// if pushed, the input modes, a pinned grapheme-clustering mode, what the
    /// app set beyond the screen (`TerminalHostState.debt`: its own window
    /// title, saved on its title stack, and the app's progress bar taken
    /// down), the hidden cursor. ``armSignalRestore()`` hands it to
    /// ``FatalSignalTerminalRestore`` with the shell's termios.
    var signalDebt: String {
        var owed = outputModesOff
        if keyboardFlagsPushed { owed += KeyboardProtocolQuery.pop }
        owed += inputModesOwed
        if pinnedGraphemeClustering { owed += Self.graphemeClusteringOff }
        owed += hostState.debt
        owed += ANSIRenderer.showCursor
        return owed
    }

    /// What the terminal is owed should the process die of `SIGQUIT`, the
    /// user's quit key: what a quit writes (``handBack(farewell:restoringStyling:)``),
    /// in a quit's order — the farewell (``quitFarewell``), the styling reset
    /// (`RenderLoop.restoreTerminalStyling()`), ``signalDebt``, which is raw
    /// mode's teardown and the cursor shown, and the alternate screen left
    /// (``isOnAlternateScreen``). Unlike a crash, a quit has no report to keep
    /// on the screen.
    var quitDebt: String {
        quitFarewell + ANSIRenderer.reset + signalDebt
            + (isOnAlternateScreen ? ANSIRenderer.exitAlternateScreen : "")
    }

    /// Keeps ``quitFarewell`` in step with `images` and `hairlines`, after a
    /// frame: two integer compares, and the deletes spelled again only when
    /// the frame made or deleted a strip, or put an image in or took one out.
    func oweFarewell(for images: TerminalImageStore, hairlines: HairlineLayer? = nil) {
        let hairlineGeneration = hairlines?.stripGeneration ?? owedHairlineGeneration
        guard images.generation != owedImageGeneration || hairlineGeneration != owedHairlineGeneration else { return }
        owedImageGeneration = images.generation
        owedHairlineGeneration = hairlineGeneration
        let strips = hairlines?.owedDeletes ?? ""
        quitFarewell = strips + images.farewell(fitting: max(0, Self.quitFarewellCapacity - strips.utf8.count))
    }

    // 16 KB, about 600 deletes: a picture sent as tiles is an image a tile, and a game board of 160 x 52 cells is
    // 260 of them; 4 KB left over 100 in the terminal after a SIGQUIT. A range delete (`d=r`) would take any number
    // in a few bytes, once measured across terminals.
    /// The most bytes ``quitFarewell`` may be: what the signal handler's
    /// buffer holds beyond the rest of ``quitDebt``.
    nonisolated static let quitFarewellCapacity = 16384

    /// Owes the terminal ``signalDebt``, or ``quitDebt`` for a `SIGQUIT`, and
    /// the shell's termios, should the process die of a signal now; see
    /// ``FatalSignalTerminalRestore``. Called whenever the debt changes while
    /// raw mode is on: raw mode itself, a push or pop of the kitty flags, a
    /// pin, the alternate screen entered or left, what ``hostState`` owes.
    ///
    /// A scripted terminal is a test's, and the process's signal handlers are
    /// not its to install: the debt goes to its transport instead
    /// (``ExchangeTransport/armSignalRestore``), where the test can read it.
    func armSignalRestore() {
        #if !canImport(WASILibc)
            guard isRawMode else { return }
            if let exchangeTransport {
                // Optional chaining skips the arguments too: a transport that
                // does not look is not spelled the debt.
                exchangeTransport.armSignalRestore?(signalDebt, quitDebt)
                return
            }
            #if os(Windows)
                FatalSignalTerminalRestore.arm(owing: signalDebt, onQuit: quitDebt, restoring: originalConsoleModes)
            #else
                FatalSignalTerminalRestore.arm(
                    owing: signalDebt, onQuit: quitDebt, restoring: originalTermios, writingTo: outputDescriptor)
            #endif
        #endif
    }

    /// Updates the terminal's mouse-tracking mode to match the
    /// effective mouse-support configuration.
    ///
    /// Picks the lowest-impact tracking mode that satisfies the
    /// configuration (1000 → clicks only, 1002 → adds drag, 1003 →
    /// adds motion). SGR extended coordinate reporting is enabled
    /// whenever any tracking mode is active.
    ///
    /// Idempotent: only writes escape codes when the effective mode
    /// differs from the last applied mode, so it's cheap to call
    /// every frame.
    func applyMouseSupport(_ support: MouseSupport) {
        let target = trackingMode(for: support)
        defer { updatePixelMouse(wanted: support.subCellLocations && target != .none, tracking: target != .none) }
        guard target != appliedMouseMode else { return }

        // Turn off the previous mode (if any) before turning on the
        // new one. Disabling a mode that isn't active is a no-op on
        // every terminal we care about, so this also handles the
        // "stale state from a crashed prior process" case.
        if appliedMouseMode != .none {
            writeImmediate("\u{1B}[?\(appliedMouseMode.escapeNumber)l")
        }
        if target != .none {
            writeImmediate("\u{1B}[?\(target.escapeNumber)h")
            // SGR coords are paired with whichever tracking mode is on.
            writeImmediate("\u{1B}[?1006h")
            // One setting with `?1006`, and the last one set wins.
            if pixelMouse.holdsPixels { writeImmediate("\u{1B}[?1016h") }
            // Shift-clicks to the app while it reports the mouse, asked once
            // as reporting comes on (``shiftEscapeOn``).
            if appliedMouseMode == .none, capturesShiftClicks { writeImmediate(Self.shiftEscapeOn) }
        } else {
            writeImmediate("\u{1B}[?1006l")
            if capturesShiftClicks { writeImmediate(Self.shiftEscapeOff) }
        }
        appliedMouseMode = target
        // Ghostty gives the pointer a shape of its own on every mouse mode
        // set or reset (the arrow on, the I-beam off; its source), so a shape
        // the app set is not on screen any more: sent again by the next
        // ``showPointerShape(_:)``.
        hostState.pointerShape?.forgetSent()
    }

    // The Ghostty study's C5, the owner's Q1 answer, made app-wide once the
    // screen selection, A13, shipped. See `Terminal compatibility survey.md`,
    // "Shift-clicks reaching the app (XTSHIFTESCAPE)".
    /// XTSHIFTESCAPE asking for Shift-modified mouse events to be reported
    /// to the app (`CSI > 1 s`), rather than kept by the terminal for its own
    /// selection.
    ///
    /// Sent whenever TUI turns mouse reporting on, app-wide: Shift-click
    /// extends a list's or a text control's selection, and TUI draws its
    /// own screen selection by dragging, so the terminal's Shift-drag
    /// selection is not what the app needs it for. Ghostty honours it under its default
    /// `mouse-shift-capture = false` (its documentation; its `never` and
    /// `always` override the app); the other measured hosts document
    /// nothing, and are expected to ignore it. `TUI_SHIFT_CLICKS=0`
    /// keeps it from being sent.
    static let shiftEscapeOn = "\u{1B}[>1s"

    /// XTSHIFTESCAPE handing Shift back to the terminal (`CSI > 0 s`): sent
    /// as mouse reporting goes off, and owed at every teardown
    /// (``inputModesOff``).
    static let shiftEscapeOff = "\u{1B}[>0s"

    /// Whether the environment lets TUI ask for Shift-clicks: yes, unless
    /// `TUI_SHIFT_CLICKS` is `0`.
    nonisolated static func shiftClicksAllowed(environment: [String: String]) -> Bool {
        environment["TUI_SHIFT_CLICKS"] != "0"
    }

    /// The tracking modes we know about. Higher values are strict
    /// supersets of lower ones.
    enum MouseTrackingMode: Equatable {
        case none
        case clicks       // ?1000h — press/release/scroll
        case drag         // ?1002h — adds drag motion
        case motion       // ?1003h — adds any-event motion

        var escapeNumber: Int {
            switch self {
            case .none: return 0
            case .clicks: return 1000
            case .drag: return 1002
            case .motion: return 1003
            }
        }
    }

    /// Picks the smallest tracking mode that satisfies the
    /// requested feature set.
    private func trackingMode(for support: MouseSupport) -> MouseTrackingMode {
        if support.motion { return .motion }
        if support.drag { return .drag }
        if support.clicks || support.scrolling { return .clicks }
        return .none
    }

    /// Begins a buffered frame.
    ///
    /// After this call, all ``write(_:)`` calls append to an internal
    /// `[UInt8]` buffer instead of issuing syscalls. Call ``endFrame()``
    /// to flush the collected output in a single `write()` syscall.
    func beginFrame() {
        guard !isBuffering else { return }
        isBuffering = true
        frameBuffer.removeAll(keepingCapacity: true)
        synchronizedUpdateStart = nil
    }

    /// Ends a buffered frame and flushes all collected output: held, if it
    /// began a synchronised update and went on to write a row, and without
    /// its begin marker if it began one and did not (see
    /// ``beginSynchronizedUpdate()``). Then, where the frame changed what
    /// ``hostState`` owes — a title saved or restored, a bar put up or taken
    /// down — the debt a signal pays is armed again, now that it is out.
    func endFrame() {
        guard isBuffering else { return }
        isBuffering = false
        defer {
            frameBytesSent &+= lastFrameData.count
            if hostStateOwedInFrame {
                hostStateOwedInFrame = false
                armSignalRestore()
            }
        }
        guard let start = synchronizedUpdateStart else {
            flushBuffer()
            swap(&lastFrameData, &frameBuffer)
            Self.empty(&frameBuffer, afterFrameOf: lastFrameData.count)
            return
        }
        synchronizedUpdateStart = nil
        if synchronizedDrawsRow {
            frameBuffer.append(contentsOf: Self.synchronizedUpdateEnd.utf8)
            flushBuffer(holdingDisplay: true)
            swap(&lastFrameData, &frameBuffer)
            Self.empty(&frameBuffer, afterFrameOf: lastFrameData.count)
        } else {
            let marker = start..<(start + Self.synchronizedUpdateBegin.utf8.count)
            flushBuffer(omitting: marker)
            swap(&lastFrameData, &frameBuffer)
            lastFrameData.removeSubrange(marker)
            Self.empty(&frameBuffer, afterFrameOf: lastFrameData.count)
        }
    }

    /// `CSI ? 2026 h`: the terminal holds its display until the end marker.
    static let synchronizedUpdateBegin = "\u{1B}[?2026h"

    /// `CSI ? 2026 l`: the terminal shows what the hold kept back.
    static let synchronizedUpdateEnd = "\u{1B}[?2026l"

    // The flicker was measured 2026-10-29. tmux: `Tools/TerminalProbes/tmux_scroll_probe.py`.
    // The hosts measured clean: `Documentation/Terminals/Terminal compatibility
    // survey.md`, "Asking the terminal — Device Attributes"; see also
    // "Synchronized output (mode 2026)" there.
    /// Begins this frame's synchronised update (DEC mode 2026, synchronised
    /// output) here: after the image transmissions, before the first cell.
    ///
    /// The terminal holds its display between `CSI ? 2026 h` and
    /// `CSI ? 2026 l`, so a frame that reaches it in several reads is shown
    /// whole rather than torn. Ghostty's help names the defect: an app that
    /// redraws a large area tears or flickers, worst where it erases a row and
    /// then redraws it — which is what a whole-line row is, `ESC[2K` and its
    /// content. The begin marker goes into the frame buffer here, and
    /// ``endFrame()`` decides whether to keep it:
    ///
    /// - A frame that moved the cursor to a row keeps it, and gets the end
    ///   marker after its last byte: one write, 16 bytes more. One row is
    ///   enough: a changed row is rewritten whole, `ESC[2K` and then its
    ///   content, and a long one reaches the terminal in several reads, so
    ///   Ghostty can paint the erased row before the rest arrives. A focused
    ///   toggle's breath beside a picture drawn in glyphs is about 2 KB, two
    ///   reads of a macOS pty, and flickered so (measured: an
    ///   unheld row every ~50 ms on the Example's Images page).
    /// - A frame that writes nothing goes out without it, as the parts either
    ///   side of the marker. Nothing is copied: with nothing before the
    ///   marker, which is every frame with no image to transmit, that is one
    ///   write starting 8 bytes in.
    ///
    /// Image transmissions stay outside the hold: they draw nothing, and they
    /// can be megabytes, which inside it could outlast Ghostty's one-second
    /// limit on a hold (`sync_reset_ms`) and show the frame half drawn anyway.
    ///
    /// Not sent under tmux: tmux 3.7c accepts a pane's hold and answers its end by
    /// repainting the whole pane at its client, so one changed cell cost 6,198
    /// bytes against 38. The frame is
    /// one write, so what's lost is only tmux's guard against showing a pane
    /// between two reads of it.
    ///
    /// Otherwise sent to every host, as the startup's mode requests are. A terminal
    /// without the mode ignores it: `CSI ? Pm h` has a `?` and no intermediate
    /// byte, the shape measured clean on Apple Terminal, iTerm2, Ghostty and
    /// Warp. Not sent to a terminal that said at startup the
    /// mode does nothing here (DECRQM `0` or `4`, taken at its word:
    /// ``applyModeVerdicts(_:environment:)``); one that was not asked, Apple
    /// Terminal among them, is sent it. `TUI_SYNCHRONIZED_OUTPUT=0` turns it
    /// off, should a terminal take it badly, and `1` turns it on under tmux
    /// and whatever the terminal said.
    ///
    /// An edit of a picture the terminal holds is not one of them: it shows as it
    /// is read, so it goes inside, and keeps the hold of a frame that writes no row
    /// (``holdForPictureEdits()``).
    ///
    /// Does nothing outside a frame, a second time in one, or when turned off.
    func beginSynchronizedUpdate() {
        guard synchronizesOutput, isBuffering, synchronizedUpdateStart == nil else { return }
        synchronizedUpdateStart = frameBuffer.count
        synchronizedDrawsRow = false
        frameBuffer.append(contentsOf: Self.synchronizedUpdateBegin.utf8)
    }

    /// Keeps this frame's hold, though it may write no row: the picture edits
    /// written next change the screen as a row does
    /// (`TerminalImageStore.takeEdits()`), one tile at a time.
    func holdForPictureEdits() {
        if synchronizedUpdateStart != nil { synchronizedDrawsRow = true }
    }

    /// Whether frames are held at all: what `TUI_SYNCHRONIZED_OUTPUT` says, `0`
    /// or `1`, in the shape of `TUI_KEYBOARD_PROTOCOL=0`; otherwise yes, unless
    /// the app is under tmux.
    nonisolated static func synchronizedOutputAllowed(environment: [String: String]) -> Bool {
        switch environment["TUI_SYNCHRONIZED_OUTPUT"] {
        case "0": false
        case "1": true
        default: !TerminalHost.detectTmux(environment: environment)
        }
    }

    /// Writes a string to the terminal.
    ///
    /// When frame buffering is active (between ``beginFrame()`` and
    /// ``endFrame()``), the string's UTF-8 bytes are appended to the
    /// internal buffer. Otherwise, the bytes are written directly to
    /// ``outputDescriptor`` via the POSIX `write` syscall.
    ///
    /// - Parameter string: The string to write.
    func write(_ string: String) {
        if isBuffering {
            appendToBuffer(string)
        } else {
            writeImmediate(string)
        }
    }

    /// Moves the cursor to the specified position.
    ///
    /// - Parameters:
    ///   - row: The row (1-based).
    ///   - column: The column (1-based).
    func moveCursor(toRow row: Int, column: Int) {
        // A frame that draws a row is held; see ``beginSynchronizedUpdate()``.
        // Every row a frame draws starts with a move to it.
        if synchronizedUpdateStart != nil { synchronizedDrawsRow = true }
        write(ANSIRenderer.moveCursor(toRow: row, column: column))
    }

    /// Hides the cursor.
    func hideCursor() {
        write(ANSIRenderer.hideCursor)
    }

    /// Shows the cursor.
    func showCursor() {
        write(ANSIRenderer.showCursor)
    }

    /// Switches to the alternate screen buffer.
    func enterAlternateScreen() {
        #if os(Windows)
            takeConsole()
        #endif
        write(ANSIRenderer.enterAlternateScreen)
        isOnAlternateScreen = true
        armSignalRestore()
    }

    /// Exits the alternate screen buffer.
    func exitAlternateScreen() {
        write(ANSIRenderer.exitAlternateScreen)
        isOnAlternateScreen = false
        armSignalRestore()
    }

    /// Hands the terminal back to the shell: what a quit and a suspend write
    /// on the way out, in their order — `farewell` (a quit's, or nothing),
    /// the styling the last frame left in force reset (`restoreStyling`),
    /// raw mode off (``disableRawMode()``), the cursor shown and the
    /// alternate screen left. ``quitDebt`` is these bytes for a `SIGQUIT`,
    /// which skips the teardown, and a test holds the two to each other.
    ///
    /// - Parameters:
    ///   - farewell: What the app owes the terminal before it lets go: a
    ///     quit's image deletes (`TerminalImageStore.releaseAll()`) and the
    ///     clipboard copies no frame has written yet
    ///     (`ClipboardWriter.takePendingSequences()`).
    ///   - restoreStyling: Resets the styling a frame left in force, which
    ///     leaving the alternate screen does not:
    ///     `RenderLoop.restoreTerminalStyling()`.
    func handBack(farewell: String = "", restoringStyling restoreStyling: () -> Void) {
        if !farewell.isEmpty { write(farewell) }
        restoreStyling()
        disableRawMode()
        showCursor()
        exitAlternateScreen()
        #if os(Windows)
            giveBackConsole()
        #endif
    }

    #if os(Windows)
        /// Puts the console in the modes this terminal runs in, keeping the
        /// shell's to give back, unless it already has; and leaves it alone
        /// for a scripted terminal (``exchangeTransport``), as raw mode leaves a
        /// POSIX terminal's termios. A console whose output does not interpret
        /// escape sequences — conhost's, unless something turned them on — would
        /// print the first one, so this comes before it: the alternate screen,
        /// before raw mode.
        func takeConsole() {
            guard exchangeTransport == nil, originalConsoleModes == nil, let original = ConsoleModes.current()
            else { return }
            originalConsoleModes = original
            ConsoleModes.raw(from: original).apply()
        }

        /// Gives the console back in the modes the shell had it in, once the
        /// last escape sequence is written. Writes after this are the shell's
        /// text, as after a POSIX hand-back.
        func giveBackConsole() {
            guard let original = originalConsoleModes else { return }
            original.apply()
            originalConsoleModes = nil
            consoleModesHandedOver = original
        }
    #endif

    /// Removes `n` bytes from the front of the buffer and, if the
    /// resulting size fits back inside ``baselineCapacity``, shrinks
    /// the backing allocation down too. The shrink is the reason
    /// for the explicit `reallocate(capacity:)` call: ``InputByteBuffer``
    /// grows geometrically (1.5×) when needed but doesn't shrink on
    /// its own, so we have to ask.
    func consume(_ n: Int) {
        input.removeFirst(n)
        if input.count <= Self.baselineCapacity
            && input.capacity > Self.baselineCapacity
        {
            input.reallocate(capacity: Self.baselineCapacity)
        }
    }

    /// Drains whatever stdin has waiting straight into the buffer's
    /// free tail storage, with zero intermediate copies: one `read()`
    /// (through ``readSource``) into the contiguous room
    /// ``InputByteBuffer/append(upTo:from:)`` makes at the back, which
    /// keeps exactly the bytes `read()` says it wrote.
    ///
    /// - Returns: the number of new bytes drained from stdin.
    @discardableResult
    func appendDrain() -> Int {
        // Up to one chunk at a time. The buffer makes that much room
        // first, sliding or growing as it must; subsequent drains can
        // reuse the expanded capacity.
        unsafe input.append(upTo: Self.readChunk) { unsafe byteSource.read(into: $0) }
    }

    /// Waits until `descriptor` has bytes to read, or `deadline` passes.
    ///
    /// NOT a bare `poll`, and the difference is the whole point: `poll` returns
    /// `-1`/`EINTR` whenever a signal handler runs during the wait, and it is
    /// one of the calls POSIX explicitly says `SA_RESTART` does *not* restart.
    /// A caller that reads that as "the terminal said nothing" abandons its
    /// probe with time still on the clock — so an `EINTR` resumes the wait
    /// against the SAME deadline, never a fresh timeout, which is what stops a
    /// storm of signals from extending the probe past its budget.
    ///
    /// The asymmetry is why this went unnoticed. On Darwin ``SignalManager``
    /// installs `SIG_IGN` and lets kqueue deliver the signal, so no handler
    /// runs and `poll` is never interrupted; on Linux libdispatch installs and
    /// owns the handler, so dragging the terminal window (or a multiplexer
    /// resizing the pane) during the ~500 ms startup handshake is enough to cut
    /// a probe short. The one that costs most is `queryGraphicsSupport`:
    /// abandoned, it disables image placement for the whole session, silently.
    ///
    /// The sibling ``readSource`` already retries `EINTR` by name; this is that
    /// rule for the wait rather than the read, in one place so the three probes
    /// that need it cannot drift apart.
    ///
    /// `nonisolated` because it touches no terminal state — it is a `poll` and
    /// a clock. Every caller happens to be on the main actor; nothing here
    /// requires it, and a blocking wait has no business claiming isolation it
    /// does not need.
    ///
    /// - Parameters:
    ///   - descriptor: The file descriptor to wait on. Defaults to standard
    ///     input, which is what every probe uses; the parameter exists so the
    ///     retry can be driven over a pipe in a test, the same kind of seam
    ///     ``readSource`` opens for the parser.
    ///   - deadline: When to give up.
    /// - Returns: `true` when the descriptor is readable, `false` on the
    ///   deadline or on any error that is not `EINTR`.
    ///
    /// Not on Windows, which has no `poll`: there the console's reader is
    /// asked (``ConsoleInput/waitForInput(until:)``).
    #if !os(Windows)
    nonisolated static func waitForInput(
        on descriptor: Int32 = STDIN_FILENO, until deadline: Date
    ) -> Bool {
        while true {
            let remaining = deadline.timeIntervalSinceNow
            guard remaining > 0 else { return false }
            var target = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            let ready = unsafe poll(&target, 1, Int32(remaining * 1000))
            if ready > 0 { return true }
            // `errno` is thread-local and transient, so it is read here, before
            // anything else can overwrite it.
            guard ready < 0, errno == EINTR else { return false }
        }
    }
    #endif

    /// Asks the terminal to identify itself, and returns what it answered, or
    /// `nil` where there is no terminal to ask.
    ///
    /// The startup half of ``TerminalIdentityQuery`` — see there for what is
    /// asked and why it is safe to ask it. This half is the I/O: one write, then
    /// read until the DSR fence comes back or `timeout` elapses.
    ///
    /// Bytes that are not replies to the exchange — a keystroke typed during
    /// startup — are put into the input buffer rather than dropped. The window
    /// is one round trip, but "we ate your first keypress" is not a bug worth
    /// having.
    ///
    /// - Parameter timeout: how long to wait for the fence. Only reached by a
    ///   terminal that answers no DSR at all, since the read returns as soon as
    ///   the fence lands; a generous value therefore costs nothing in practice
    ///   and buys tolerance of a slow link.
    func queryIdentity(timeout: Double = 0.5) -> TerminalIdentity? {
        // A pipe has no opinion about who it is, and raw mode is what stops the
        // replies being line-buffered and echoed back at the user. A scripted
        // terminal is one, whatever stdin is.
        guard isRawMode, exchangeTransport != nil || isatty(STDIN_FILENO) == 1 else { return nil }
        return askIdentity(timeout: timeout)
    }

    /// The exchange behind ``queryIdentity(timeout:)``, without its guard.
    private func askIdentity(timeout: Double) -> TerminalIdentity {
        // The fence as this exchange's own parser records it, so the read ends
        // on exactly the reply the parse below credits.
        let collected = fencedExchange(
            request: TerminalIdentityQuery.request, timeout: timeout,
            sawFence: { TerminalIdentityQuery.parse($0).sawFence })
        let identity = TerminalIdentityQuery.parse(collected)

        // Whatever was typed during the round trip belongs to the input parser.
        if !identity.unconsumed.isEmpty { enqueue(input: identity.unconsumed) }
        return identity
    }
}

// MARK: - Private Helpers

extension Terminal {
    /// Appends a string's UTF-8 bytes to the frame buffer.
    fileprivate func appendToBuffer(_ string: String) {
        frameBuffer.append(contentsOf: string.utf8)
    }

    /// Writes all buffered bytes to ``outputDescriptor``, or to the scripted
    /// terminal a test installed: through ``writeFrame(_:omitting:holdsDisplay:through:waitingForRoom:)``,
    /// whose two parameters these are.
    fileprivate func flushBuffer(omitting omitted: Range<Int>? = nil, holdingDisplay: Bool = false) {
        guard !frameBuffer.isEmpty else { return }
        if let exchangeTransport {
            // One send per part, as one write per part. Never `nil`: a frame
            // is assembled from strings, and a marker is ASCII, so each part
            // is UTF-8.
            let parts = omitted.map { [0..<$0.lowerBound, $0.upperBound..<frameBuffer.count] }
                ?? [0..<frameBuffer.count]
            for part in parts where !part.isEmpty {
                exchangeTransport.send(String(bytes: frameBuffer[part], encoding: .utf8) ?? "")
            }
        } else {
            withWriteGate {
                frameBuffer.withUnsafeBufferPointer { buffer in
                    #if os(Windows)
                        unsafe Self.writeFrame(buffer, omitting: omitted, holdsDisplay: holdingDisplay)
                    #else
                        let descriptor = outputDescriptor
                        unsafe Self.writeFrame(
                            buffer, omitting: omitted, holdsDisplay: holdingDisplay,
                            through: { unsafe Foundation.write(descriptor, $0, $1) },
                            waitingForRoom: { Self.waitForRoom(on: descriptor) })
                    #endif
                }
            }
        }
    }

    /// Writes a string directly to ``outputDescriptor`` without buffering, or to
    /// the scripted terminal a test installed (``exchangeTransport``).
    /// Internal rather than fileprivate so the extensions in other files —
    /// the startup exchanges, the kitty keyboard protocol's push and pop,
    /// ``pinGraphemeClusteringIfNeeded()`` — can reach it. Still nobody's
    /// business outside this type: it bypasses the output buffer.
    func writeImmediate(_ string: String) {
        if let exchangeTransport {
            if !string.isEmpty { exchangeTransport.send(string) }
            return
        }
        // Safe: UTF8 string is valid UInt8 sequence; rebinding preserves memory layout.
        string.utf8CString.withUnsafeBufferPointer { buffer in
            let count = buffer.count - 1
            guard count >= 1, let baseAddress = buffer.baseAddress else { return }
            unsafe baseAddress.withMemoryRebound(to: UInt8.self, capacity: count) { pointer in
                #if os(Windows)
                    withWriteGate { _ = unsafe Self.writeAll(pointer, count) }
                #else
                    let descriptor = outputDescriptor
                    withWriteGate {
                        _ = unsafe Self.writeAll(
                            pointer, count, through: { unsafe Foundation.write(descriptor, $0, $1) },
                            waitingForRoom: { Self.waitForRoom(on: descriptor) })
                    }
                #endif
            }
        }
    }

    /// Runs `body`, a write to standard output, holding ``writeGate``, so the
    /// stall watchdog's pop never lands inside it. wasip1 has no watchdog.
    /// Windows has none either, and its gate is a quit's: Ctrl-Break pays its
    /// debt on another thread, which waits for the write
    /// (`FatalSignalTerminalRestore.duringWrite(_:)`).
    fileprivate func withWriteGate(_ body: () -> Void) {
        #if canImport(WASILibc)
            body()
        #elseif os(Windows)
            FatalSignalTerminalRestore.duringWrite(body)
        #else
            writeGate.withWriteLock {
                _ = FatalSignalTerminalRestore.duringWrite(body)
            }
        #endif
    }
}
