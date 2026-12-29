//  🖥️ TUI — A Terminal UI framework for Swift
//  ItemListHandler+TypeSelect.swift
//
//  Type select: typing a row's first characters moves a focused list's or
//  table's cursor to it.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

extension ItemListHandler: TypeSelectingFocusHandler {
    /// Always, while it holds the focus, as a focused macOS table does —
    /// unless `.typeSelectDisabled()` turned type select off.
    package var takesTypedCharacters: Bool { typeSelected.isEnabled }

    package var isTypingPrefix: Bool { !typeSelected.burstHasEnded }
}

extension ItemListHandler {
    /// Takes a typed character for type select: adds it to the prefix (or
    /// starts a new one after a pause) and leaves the prefix for the next
    /// render, which knows the rows' text, to find a row for.
    ///
    /// Every printable character but Space, with no Control, Option or ⌘
    /// held, is taken while the control has the focus — as a focused macOS
    /// table takes them, whether or not a row matches. No bare-key binding
    /// hears one meanwhile, TUI's own `q`, `t` and `a` included; the help key
    /// comes first where there is something to show
    /// (``TypeSelectingFocusHandler``). The row shortcuts are never bare keys,
    /// so none of them is lost to it. Where `.typeSelectDisabled()` turned it
    /// off, nothing is taken, and the key goes on to the next handler.
    ///
    /// - Returns: Whether the key was taken.
    func typeSelect(_ event: KeyEvent) -> Bool {
        guard typeSelected.take(event) else { return false }
        pendingTypeSelect = typeSelected.prefix
        return true
    }

    /// The row `prefix` names: the first, starting at the cursor for a prefix
    /// of more than one character (still typing the same name) and after it
    /// for a first character (the next match), wrapping round, whose text
    /// answers to the prefix (`TypeSelectBuffer.answers(_:to:)`); from the
    /// first row when the cursor is on none (``cursorIsUnplaced``), so the
    /// first row's own letter finds it, as on macOS. `nil` when none does.
    ///
    /// Rows of `columns` texts each, a table's cells: a row answers where any
    /// of its cells does, the cells of a row read in column order before the
    /// next row's (`TypeSelectBuffer.match(_:count:current:columns:answers:)`).
    ///
    /// - Parameters:
    ///   - reading: What a cell's text is known to be without drawing it
    ///     (`TypeSelectReading`).
    ///   - whole: A cell's whole text, drawn where it must be, for a prefix its
    ///     reading's beginning does not decide.
    func typeSelectMatch(
        _ prefix: String, columns: Int, reading: (_ row: Int, _ column: Int) -> TypeSelectReading,
        whole: (_ row: Int, _ column: Int) -> String?
    ) -> Int? {
        // Moved out for the scan, so the readings it adds are written in
        // place, not into a copy.
        var memo = typeSelectMemo
        typeSelectMemo = nil
        defer { typeSelectMemo = memo }
        let count = itemCount
        // Asked once a row, not once a cell: a row's cells are asked in turn.
        var landing = (row: -1, isLandable: false)
        return TypeSelectBuffer.match(prefix, count: count, current: cursorBeforeKey, columns: columns) { row, column, query in
            if landing.row != row { landing = (row, isLandable(row)) }
            guard landing.isLandable else { return false }
            let slot = row * columns + column
            let known: TypeSelectReading
            if let kept = memo?.readings[slot] {
                known = kept
            } else {
                known = reading(row, column)
                memo?.readings[slot] = known
            }
            return query.answers(known, whole: { whole(row, column) }, upgrade: { memo?.readings[slot] = .whole($0) })
        }
    }

    /// Resolves a typed prefix, if one is waiting: moves the cursor to the row
    /// it names and brings that row into view. Called by the render, with the
    /// rows' texts, `columns` of them a row (a table's cells, any of which a
    /// row answers by); a measure pass leaves the prefix for the render.
    ///
    /// What the scan reads is kept for the burst's next key
    /// (``TypeSelectMemo``): typing on after a prefix no row starts with
    /// reads no row again.
    ///
    /// - Parameters:
    ///   - columns: The columns' places, in their order (a list's one column
    ///     has none to name: `[""]`).
    ///   - rows: The rows' data boxed for comparison, `nil` where it cannot
    ///     be compared, and nothing is kept.
    ///   - context: The context the rows are read in.
    ///   - reading: What a cell's text is known to be without drawing it.
    ///   - whole: A cell's whole text, drawn where it must be.
    @MainActor package func resolvePendingTypeSelect(
        measuring: Bool, columns: @autoclosure () -> [String], rows: @autoclosure () -> AnyEquatableBox?,
        context: RenderContext,
        reading: (_ row: Int, _ column: Int) -> TypeSelectReading, whole: (_ row: Int, _ column: Int) -> String?
    ) {
        guard !measuring else { return }
        guard let prefix = pendingTypeSelect else {
            // The burst over, what it read goes with it.
            if typeSelectMemo != nil, typeSelected.burstHasEnded { typeSelectMemo = nil }
            return
        }
        pendingTypeSelect = nil
        // Asked for only here, with a prefix to find, not on every frame.
        let columns = columns()
        let stamp = TypeSelectMemo.Stamp(count: itemCount, columns: columns, rows: rows(), context: context)
        // A burst's first key reads every row afresh, and so does a key after
        // anything the readings depend on has moved.
        if prefix.count == 1 || typeSelectMemo?.stamp != stamp {
            typeSelectMemo = stamp.map { TypeSelectMemo(stamp: $0, slots: itemCount * columns.count) }
        }
        // What the scan reads — a row of the app's own read through its
        // `body`, a row drawn as a measure — arms observation scopes, and the
        // memo learns of a write to one only from the size clear its scope
        // makes. So the memo holds the scan's lease (``TypeSelectMemo/leases``),
        // as the content-width ladder's record holds its walks'
        // (`ContentWidthRecord.walkLeases`): a row off the window is watched
        // by nothing else once the frame that read it has gone.
        let leaseMark = context.renderCache?.leases.beginComputation()
        let match = typeSelectMatch(prefix, columns: columns.count, reading: reading, whole: whole)
        if let lease = context.renderCache?.leases.endComputation(leaseMark) { typeSelectMemo?.leases.append(lease) }
        guard let match else { return }
        let cursor = cursorBeforeKey
        focusedIndex = match
        ensureFocusedItemVisible()
        followCursor(from: cursor)
    }
}

// TYPESELECT-FAST: the memo; TSFAST-LEASE: it holds the scans' leases.
/// What type select read of a list's or table's rows during one typing burst,
/// kept for the burst's next key.
///
/// A key read every row from the cursor to its match, and typing on after a
/// prefix no row starts with read every row again, each key: on 10,000 rows
/// that is 10,000 rows drawn as measures, or 50,000 cells built, a key. Kept,
/// the next key reads only what no key before it in the burst read.
///
/// Kept while nothing a reading depends on moves (``Stamp``): the rows, the
/// width they are read at, and the render cache's generations, which every
/// write the cache sees moves — so a write anywhere above or in the rows, an
/// `@Observable` change, a locale or a host switched, takes it. An
/// `@Observable` change to a row the scan read off the window reaches it only
/// while the scope that read it lives, so the memo holds the scans' leases
/// (``leases``). That leaves
/// what every row the render cache keeps leaves: a row closure whose answer
/// changes with nothing written that the cache sees. And it lasts one burst,
/// not the life of the rows: a pause that starts a new prefix starts a new
/// memo, and the memo goes when the burst ends. Rows whose data cannot be
/// compared keep nothing.
struct TypeSelectMemo {
    /// Everything the readings are a function of.
    struct Stamp: Equatable {
        let count: Int
        /// The columns' places, in order: a column moved, hidden or shown
        /// changes which text a cell is.
        let columns: [String]
        let width: Int
        let rows: AnyEquatableBox
        let widthGeneration: Int
        let measureGeneration: UInt8
        let clearGeneration: Int
        let sizeClearGeneration: Int

        /// The stamp of rows read in `context`, or `nil` where they cannot be
        /// told from others (`rows` is `nil`), or there is no render cache to
        /// say what was written.
        @MainActor
        init?(count: Int, columns: [String], rows: AnyEquatableBox?, context: RenderContext) {
            guard let rows, let cache = context.renderCache else { return nil }
            self.count = count
            self.columns = columns
            width = context.availableWidth
            self.rows = rows
            widthGeneration = TerminalWidthTraits.generation
            measureGeneration = context.generationIgnoringIdealWidth
            clearGeneration = cache.clearGeneration
            sizeClearGeneration = cache.sizeClearGeneration
        }
    }

    /// Each cell's reading, by its slot (row by row), `nil` until read.
    ///
    /// In blocks, each made when a slot of its own is first written: a burst's
    /// first key makes the memo before it looks for its match, which may be
    /// the next row, and one array of a slot for every cell cost it a write to
    /// each of them.
    struct Readings {
        private static let blockBits = 10

        /// Each block's slots, or no slots until one is written.
        private var blocks: [[TypeSelectReading?]]

        init(slots: Int) {
            blocks = Array(repeating: [], count: (slots + (1 << Self.blockBits) - 1) >> Self.blockBits)
        }

        subscript(slot: Int) -> TypeSelectReading? {
            get {
                let block = slot >> Self.blockBits
                return blocks[block].isEmpty ? nil : blocks[block][slot & ((1 << Self.blockBits) - 1)]
            }
            set {
                let block = slot >> Self.blockBits
                if blocks[block].isEmpty { blocks[block] = Array(repeating: nil, count: 1 << Self.blockBits) }
                blocks[block][slot & ((1 << Self.blockBits) - 1)] = newValue
            }
        }
    }

    let stamp: Stamp
    var readings: Readings

    /// The leases of the scans that read ``readings``, one a key of the
    /// burst. The memo is kept outside the render cache and learns that a
    /// row's text moved only from a size clear (``Stamp/sizeClearGeneration``),
    /// which a row's observed change makes — so the scopes the scans armed
    /// must live as long as the memo does. Without them a row read off the
    /// window, watched by nothing once the frame that read it had gone, was
    /// renamed unseen, and the burst's next key matched the old name
    /// (`ObservationLeaseHolderScanTests`). A flat list, as the ladder's.
    var leases: [ObservationLease] = []

    init(stamp: Stamp, slots: Int) {
        self.stamp = stamp
        readings = Readings(slots: slots)
    }
}
