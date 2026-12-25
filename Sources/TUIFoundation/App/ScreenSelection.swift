//  🖥️ TUI — A Terminal UI framework for Swift
//  ScreenSelection.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

// MARK: - Screen selection

/// TUI's own selection of what is drawn on the screen — the selection a
/// terminal would make, if the app were not reporting the mouse.
///
/// A TUI app reports the mouse, so the terminal's own selection needs a
/// modifier held (or none works at all: Apple Terminal has no bypass). So
/// TUI selects by itself. A drag that no control uses — over the page's
/// background, over plain text, over a scroll view's content — selects the
/// cells it crosses, in reading order as a terminal does, clipped to the pane
/// it started in (a scroll view, a split view's column, else the content
/// area), and to the interior of the innermost bordered container it started
/// in (``TextSelectionScope/container``, unless the app said
/// ``TextSelectionScope/pane``), until the drag goes well past it
/// (``HeldPress``). A double-click selects a word; a triple-click the line it is on, in
/// its context — the run of text between the box's walls or wide gaps either
/// side, as macOS selects a line of the text view clicked rather than of the
/// window; a quadruple-click the whole row. A drag with
/// Option (or ⌘ in iTerm2, which reports it the same way) selects a
/// rectangle, as both terminals' own block selection does. The status bar and
/// the app header are never selected.
///
/// What is selected is CHARACTERS, read from the page as drawn, not views:
/// wide characters once, trailing blanks dropped, rows joined with line
/// breaks. The HIGHLIGHT keeps to the text it crosses: each `Text` files its
/// frame as it is drawn, and a row's highlight is the frames the selection
/// crosses there, so a padded card's padding and the gap between two texts
/// side by side are not highlighted, though their blanks are copied;
/// drawing that is no text is highlighted as before
/// (``highlightedSpans(of:frames:pictures:cells:)``). The text is fixed when
/// the drag ends; the highlight goes as soon as the cells under it no longer
/// read that text, and with it the selection's
/// keys — for good, unless the page itself moved, when both come back with it.
///
/// **Copying** is Ctrl-C — the app's ⌘C, resolved through `commandKey` — while
/// a selection is drawn, through the app's ``ClipboardWriter``, whose status-bar
/// line says what became of it. ⌘C itself never reaches an app: the terminal
/// takes it for its own (here empty) selection. A scene can opt into copying
/// on release (``Scene/textSelectionCopiesOnRelease(_:)``). Escape, any click
/// and a resize clear the selection.
///
/// A notification's text selects too, on the notification rather than the page
/// under it (``Toast``).
///
/// Costs nothing per frame while nothing is selected but keeping a reference
/// to the frame's lines and regions (the arrays are shared, not copied) —
/// and, in the drawing, a region per `Text` (`FrameBuffer.filingTextFrame(context:)`).
package final class ScreenSelection {
    // Not `Sendable`: the dispatcher's events, the input chain's keys and the
    // run loop's frame all run on the main actor.

    /// A cell. The pointer's and the hit regions' are the screen's; a
    /// selection keeps its own in the content area's, the page's, so it stays
    /// on the text it selected when the bar above the page changes height.
    package struct Point: Equatable {
        package var x: Int
        package var y: Int
    }

    /// A rectangle of cells, in the coordinates its ``Point``s are in.
    package struct Rect: Equatable {
        var x: Int
        var y: Int
        var width: Int
        var height: Int

        func clamping(_ point: Point) -> Point {
            Point(
                x: min(max(point.x, x), x + max(0, width - 1)),
                y: min(max(point.y, y), y + max(0, height - 1)))
        }

        func contains(_ point: Point) -> Bool {
            point.x >= x && point.x < x + width && point.y >= y && point.y < y + height
        }

        /// The least rectangle over both.
        func union(_ other: Self) -> Self {
            let left = min(x, other.x)
            let top = min(y, other.y)
            return Self(
                x: left, y: top, width: max(x + width, other.x + other.width) - left,
                height: max(y + height, other.y + other.height) - top)
        }

        func intersection(_ other: Self) -> Self? {
            let left = max(x, other.x)
            let top = max(y, other.y)
            let right = min(x + width, other.x + other.width)
            let bottom = min(y + height, other.y + other.height)
            guard right > left, bottom > top else { return nil }
            return Self(x: left, y: top, width: right - left, height: bottom - top)
        }
    }

    /// How the selection grows from its anchor.
    enum Shape: Equatable {
        /// From the anchor to the head in reading order, whole rows between —
        /// a terminal's ordinary selection.
        case stream
        /// The rectangle with the anchor and the head at opposite corners —
        /// a terminal's block selection.
        case rectangle
    }

    /// What the ends snap to: a drag's cells, a double-click's words, a
    /// triple-click's lines in context, a quadruple-click's rows or bordered
    /// box interior.
    package enum Unit: Equatable {
        case character
        case word
        case line
        case row
        case box
    }

    /// One selection.
    package struct Selection: Equatable {
        package var anchor: Point
        package var head: Point
        var clip: Rect
        var shape: Shape
        package var unit: Unit
        /// The text selected, as last read.
        package var text: String
        /// Whether the highlight is drawn: while the cells under it read
        /// ``text``.
        package var isHighlighted = true
        /// The content area the highlight was last drawn in, the screen's —
        /// what a highlight that went may come back in; `nil` once it is gone
        /// for good (``ScreenSelection/takeFrame(_:width:palette:top:underPresentation:)``).
        package var shownIn: Rect?
        /// Whether a drag is still making it.
        package var isMaking = true
        /// Whether Shift was held at the drag's last step: a rectangle's
        /// corners swap roles each time it goes down or comes up
        /// (``ScreenSelection/extend(to:shift:)``).
        var shiftHeld = false
        /// Where the moving corner is from the pointer: none until Shift
        /// swaps the corners, then the distance from the pointer to the
        /// corner it took over.
        var pointerOffset = Point(x: 0, y: 0)
        /// The notification it is on (``Toast/id``), whose coordinates the rest
        /// is then in; `nil` for one on the page, a sheet or an alert.
        package var toast: String?
    }

    /// The selection, if there is one. Reading this resolves any deferred drag
    /// text so callers inspecting `current?.text` mid-drag see the latest
    /// pointer position without making every pointer event re-parse the screen.
    package var current: Selection? {
        get {
            if _textNeedsRefresh { refreshText() }
            return _current
        }
        set {
            _current = newValue
            _textNeedsRefresh = false
            _verifiedLines = nil
        }
    }

    /// ``current``'s storage: private, under the `package` accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary").
    private var _current: Selection?

    /// Whether a drag moved the selection since ``Selection/text`` was last
    /// read from the frame's lines.
    private var _textNeedsRefresh = false

    /// The covered lines from the last frame where a finished selection's text
    /// matched: if the next frame's covered lines are equal (an O(1) pointer
    /// check when rows come from a memo), ``takeFrame`` skips re-parsing them.
    private var _verifiedLines: (toast: String?, rows: Range<Int>, lines: [String])?

    /// The selection without forcing a deferred text refresh: used by the frame
    /// pass, which parses each row once and shares its cell cache with the
    /// highlight.
    package var selectionForFrame: Selection? {
        get { _current }
        set {
            _current = newValue
            if newValue == nil {
                _textNeedsRefresh = false
                _verifiedLines = nil
            }
        }
    }

    /// Marks the deferred drag text as up to date after the frame pass read it.
    package func markTextFresh() {
        _textNeedsRefresh = false
    }

    /// Whether `selection`'s covered rows in `lines` are identical to the last
    /// frame where its finished text was verified.
    package func matchesVerifiedLines(for selection: Selection, in lines: [String]) -> Bool {
        guard let verified = _verifiedLines, verified.toast == selection.toast else { return false }
        let rows = Self.coveredRows(of: selection, lineCount: lines.count)
        guard rows == verified.rows else { return false }
        for (offset, row) in rows.enumerated() where lines[row] != verified.lines[offset] {
            return false
        }
        return true
    }

    /// Remembers the covered rows of `lines` that matched a finished selection.
    package func recordVerifiedLines(for selection: Selection, in lines: [String]) {
        let rows = Self.coveredRows(of: selection, lineCount: lines.count)
        _verifiedLines = (selection.toast, rows, Array(lines[rows]))
    }

    /// Drops any remembered verified lines (when the selection changed or lost
    /// its highlight).
    package func clearVerifiedLines() {
        _verifiedLines = nil
    }

    private static func coveredRows(of selection: Selection, lineCount: Int) -> Range<Int> {
        let low: Int
        let high: Int
        if selection.unit == .box {
            low = selection.clip.y
            high = selection.clip.y + selection.clip.height
        } else {
            low = min(selection.anchor.y, selection.head.y)
            high = max(selection.anchor.y, selection.head.y) + 1
        }
        let start = max(0, min(low, lineCount))
        let end = max(start, min(high, lineCount))
        return start..<end
    }

    /// The last frame's composited content, each line as written: what a
    /// selection reads. A reference to the frame's own array, kept every frame.
    package var frameLines: [String] { get { _frameLines } set { _frameLines = newValue } }

    /// ``frameLines``'s storage: private, under the `package` accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary").
    private var _frameLines: [String] = []

    /// The last frame's regions, in the page's coordinates: where its texts
    /// and pictures are drawn, which the highlight keeps to
    /// (``highlightedSpans(of:frames:pictures:cells:)``). A reference to the
    /// frame's own array, kept every frame, as ``frameLines`` is.
    package var frameRegions: [HitTestRegion] { get { _frameRegions } set { _frameRegions = newValue } }

    /// ``frameRegions``'s storage: private, under the `package` accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary").
    private var _frameRegions: [HitTestRegion] = []

    /// What the last frame presented over the page, the selection's own menu
    /// apart.
    package var presented: [PresentedSurface] { get { _presented } set { _presented = newValue } }

    /// ``presented``'s storage: private, under the `package` accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary").
    private var _presented: [PresentedSurface] = []

    /// The cells of the sheet, the cover or the alert in front in the last
    /// frame, in the page's coordinates.
    package var surface: HitTestRegion? { get { _surface } set { _surface = newValue } }

    /// ``surface``'s storage: private, under the `package` accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary").
    private var _surface: HitTestRegion?

    /// The notifications of the last frame that nothing covers, the one drawn
    /// on top last.
    package var toasts: [Toast] { get { _toasts } set { _toasts = newValue } }

    /// ``toasts``'s storage: private, under the `package` accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary").
    private var _toasts: [Toast] = []

    /// The notification the focus is on, or on a button of, by its ``Toast/id``:
    /// asked as the copy key is pressed.
    package var focusedToast: () -> String? { get { _focusedToast } set { _focusedToast = newValue } }

    /// ``focusedToast``'s storage: private, under the `package` accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary").
    private var _focusedToast: () -> String? = { nil }

    /// Whether a presentation has the input, so that nothing beside it is to
    /// be selected.
    package var pageIsCovered: Bool { get { _pageIsCovered } set { _pageIsCovered = newValue } }

    /// ``pageIsCovered``'s storage: private, under the `package` accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary").
    private var _pageIsCovered = false

    /// The last frame's content width.
    package var frameWidth: Int { get { _frameWidth } set { _frameWidth = newValue } }

    /// ``frameWidth``'s storage: private, under the `package` accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary").
    private var _frameWidth = 0

    /// The screen row the last frame's content area starts at: the rows the
    /// window's top bar takes above it. What turns the screen's coordinates,
    /// which the pointer reports, into the page's.
    package var frameTop: Int { get { _frameTop } set { _frameTop = newValue } }

    /// ``frameTop``'s storage: private, under the `package` accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary").
    private var _frameTop = 0

    /// Whether a drag's release copies the selection — the scene's
    /// ``Scene/textSelectionCopiesOnRelease(_:)``.
    package var copiesOnRelease: Bool { get { _copiesOnRelease } set { _copiesOnRelease = newValue } }

    /// ``copiesOnRelease``'s storage: private, under the `package` accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary").
    private var _copiesOnRelease = false

    /// The key that copies: the app's ⌘C, resolved through the scene's
    /// `commandKey` (``adopt(commandKey:copiesOnRelease:)``). `nil` where the
    /// scene's ⌘ stand-in is `.unavailable`.
    package var copyTrigger: KeyboardShortcut.Trigger? { get { _copyTrigger } set { _copyTrigger = newValue } }

    /// ``copyTrigger``'s storage: private, under the `package` accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary").
    private var _copyTrigger: KeyboardShortcut.Trigger? = KeyboardShortcut("c", modifiers: .control).trigger

    /// The binding ``copyTrigger`` was resolved through.
    package var adoptedCommandKey: CommandKeyBinding? { get { _adoptedCommandKey } set { _adoptedCommandKey = newValue } }

    /// ``adoptedCommandKey``'s storage: private, under the `package` accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary").
    private var _adoptedCommandKey: CommandKeyBinding?

    /// The open menu's highlight, kept across its frames; made when it first
    /// opens (``presentMenu(over:context:)``).
    package var menuController: MenuPopupController? { get { _menuController } set { _menuController = newValue } }

    /// ``menuController``'s storage: private, under the `package` accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary").
    private var _menuController: MenuPopupController?

    /// Whether the menu presented since its section was last taken down.
    package var menuNeedsTeardown: Bool { get { _menuNeedsTeardown } set { _menuNeedsTeardown = newValue } }

    /// ``menuNeedsTeardown``'s storage: private, under the `package` accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary").
    private var _menuNeedsTeardown = false

    /// The menu, as the press that opens it hands it to the dispatcher for the
    /// rest of its gesture (``MouseEventDispatcher/pressOpenedPopup(_:)``):
    /// open while it is anchored, which is while the window draws it, and
    /// closed as Escape and its backdrop close it. Built once, weakly, as
    /// ``MenuPopupState/openedPopup`` is.
    private(set) lazy var openedPopup = MouseEventDispatcher.OpenedPopup(
        isOpen: { [weak self] in self?.menuAnchor != nil },
        close: { [weak self] in self?.closeMenu() })

    /// Copies text, with more forms of it beside (its styling as HTML): the
    /// app's ``ClipboardWriter``, announcing the result.
    var copy: (String, [ClipboardRepresentation]) -> Void = { _, _ in }

    /// Where the selection's context menu was opened — the cell right-clicked
    /// inside the selection — while it is open; `nil` when it is not.
    package var menuAnchor: Point? { _menuAnchor }

    /// ``menuAnchor``'s storage: private, under the `package` accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary").
    private var _menuAnchor: Point?

    /// Whether anything is selected.
    package var hasSelection: Bool { _current != nil }

    /// The content area of the last frame, in the screen's coordinates.
    package var contentArea: Rect { Rect(x: 0, y: frameTop, width: frameWidth, height: frameLines.count) }

    /// Where a drag that starts at `point`, and nothing else takes, may select:
    /// the text of the notification there, the sheet, the cover or the alert
    /// there, or the content area with none up. `nil` beside one that has the
    /// input, and on a notification with no text. All in the screen's coordinates.
    func area(at point: Point) -> Rect? {
        let onPage = onPage(point)
        if let toast = toast(at: onPage) {
            return toast.text.flatMap { text in
                Rect(
                    x: toast.frame.x + text.x, y: toast.frame.y + text.y + frameTop, width: text.width,
                    height: text.height
                ).intersection(contentArea)
            }
        }
        if let surface, surface.contains(x: onPage.x, y: onPage.y) {
            return Rect(x: surface.offsetX, y: surface.offsetY + frameTop, width: surface.width, height: surface.height)
                .intersection(contentArea)
        }
        return pageIsCovered ? nil : contentArea
    }

    /// `point`, a cell of the screen, as a cell of the page.
    private func onPage(_ point: Point) -> Point { Point(x: point.x, y: point.y - frameTop) }
}

// MARK: - Making a selection

extension ScreenSelection {
    /// Starts a selection at `point`, clipped to `clip` — both the screen's.
    ///
    /// A drag from a notification's glyph, or the blanks round its text, starts
    /// at the text's nearest cell.
    func begin(at point: Point, clip: Rect, shape: Shape, unit: Unit, shift: Bool = false) {
        guard var clip = clip.intersection(contentArea) else { return }
        let toast = toast(at: onPage(point))
        let start = toast != nil && unit == .character ? clip.clamping(point) : point
        guard clip.contains(start) else { return }
        clip.x -= toast?.frame.x ?? 0
        clip.y -= frameTop + (toast?.frame.y ?? 0)
        let anchor = toast?.onSurface(onPage(start)) ?? onPage(start)
        current = Selection(
            anchor: anchor, head: anchor, clip: clip, shape: shape, unit: unit, text: "",
            shownIn: contentArea, shiftHeld: shift, toast: toast?.id)
        refreshText()
    }

    /// Moves the head of the selection being made to `point`, a cell of the
    /// screen, clamped to its clip.
    ///
    /// A stream dragged past the clip's bottom runs to the end of its last row,
    /// and past its top to the start of its first, as a terminal's selection
    /// does at the edge of the screen and a Mac's does past the end of a text.
    ///
    /// A rectangle's corners swap roles when Shift goes down or comes up
    /// during the drag: the corner that stood still moves with the pointer
    /// from then on, by as much as the pointer moves, and the one the pointer
    /// was dragging stays where it is — so either side of a rectangle can be
    /// adjusted in one drag, as in macOS's own area selection.
    ///
    /// TUI-specific in its trigger: a Mac's screenshot selection moves a
    /// rectangle with Space, which a terminal reports to no mouse gesture.
    func extend(to point: Point, shift: Bool = false) {
        guard var selection = _current, selection.isMaking else { return }
        var point = onSurface(onPage(point), of: selection)
        let clip = selection.clip
        if selection.shape == .rectangle {
            if shift != selection.shiftHeld {
                selection.shiftHeld = shift
                swap(&selection.anchor, &selection.head)
                selection.pointerOffset = Point(x: selection.head.x - point.x, y: selection.head.y - point.y)
            }
            point = Point(x: point.x + selection.pointerOffset.x, y: point.y + selection.pointerOffset.y)
        }
        if selection.shape == .stream, point.y >= clip.y + clip.height {
            selection.head = Point(x: clip.x + clip.width - 1, y: clip.y + clip.height - 1)
        } else if selection.shape == .stream, point.y < clip.y {
            selection.head = Point(x: clip.x, y: clip.y)
        } else {
            selection.head = clip.clamping(point)
        }
        _current = selection
        _textNeedsRefresh = true
        _verifiedLines = nil
    }

    /// Widens the clip of the selection being made to `clip`, the screen's:
    /// a drag that left a bordered container's interior far enough
    /// (``HeldPress``). The anchor stays; the next ``extend(to:shift:)``
    /// clamps the head to the new clip. Never past a notification's text.
    func widen(to clip: Rect) {
        guard var selection = _current, selection.isMaking, selection.toast == nil,
            var clip = clip.intersection(contentArea)
        else { return }
        clip.y -= frameTop
        selection.clip = clip
        _current = selection
        _textNeedsRefresh = true
        _verifiedLines = nil
    }

    /// Ends the drag making the selection, and copies it if the scene asks.
    func finish() {
        guard var selection = _current, selection.isMaking else { return }
        selection.isMaking = false
        _current = selection
        refreshText()
        if copiesOnRelease, let text = _current?.text, !text.isEmpty { copy(text, representations()) }
    }

    /// Drops the selection, and its menu with it.
    package func clear() {
        _current = nil
        _textNeedsRefresh = false
        _verifiedLines = nil
        _menuAnchor = nil
    }

    /// Whether `point`, a cell of the screen, is one of the cells the highlight
    /// is drawn on.
    func highlights(_ point: Point) -> Bool {
        guard let selection = current, selection.isHighlighted, !selection.isMaking,
            // Not the page's, under a notification.
            toast(at: onPage(point))?.id == selection.toast
        else { return false }
        let point = onSurface(onPage(point), of: selection)
        let lines = lines(of: selection)
        guard point.y >= 0, point.y < lines.count else { return false }
        var cache: [Int: [Character?]] = [:]
        let regions = regions(of: selection)
        let spans = Self.highlightedSpans(
            of: selection, frames: regions.textFrames, pictures: regions.pictureRects
        ) { row in
            if let cached = cache[row] { return cached }
            let cells = row >= 0 && row < lines.count ? Self.cells(of: lines[row]) : []
            cache[row] = cells
            return cells
        }
        return spans.first { $0.row == point.y }?.spans.contains { $0.contains(point.x) } ?? false
    }

    /// Opens the selection's context menu at `point`, if `point` is on the
    /// highlight: a right-click there offers Copy, as a Mac's text does.
    /// Elsewhere the press is someone else's — an app's own `.contextMenu`.
    func openMenu(at point: Point) -> Bool {
        guard highlights(point) else { return false }
        _menuAnchor = onPage(point)
        return true
    }

    /// What a left press does to the selection: ends it, as a click does on
    /// a Mac — unless its menu is open, whose rows and dismiss backdrop take
    /// the press, and which keeps the selection it is about.
    func notePress() {
        if menuAnchor == nil { clear() }
    }

    /// Closes the selection's context menu, keeping the selection.
    package func closeMenu() {
        _menuAnchor = nil
    }

    /// Copies the selection's text, as Ctrl-C does. `false` with nothing
    /// selected, so the key goes on.
    package func copySelection() -> Bool {
        guard let text = current?.text else { return false }
        copy(text, representations())
        return true
    }

    /// Re-reads the selection's text from the last frame.
    private func refreshText() {
        _textNeedsRefresh = false
        guard var selection = _current else { return }
        selection.text = Self.text(of: selection, in: lines(of: selection))
        _current = selection
    }
}

// MARK: - Reading cells

extension ScreenSelection {
    /// A line taken apart into cells: each cell's character, `nil` for the
    /// second cell of a wide one. A picture's placeholder cells read as blanks.
    package static func cells(of line: String) -> [Character?] {
        var cells: [Character?] = []
        line.forEachANSISegment { segment in
            guard case .visible(let character) = segment else { return true }
            let width = character.terminalWidth
            guard width > 0 else { return true }
            let isPicture =
                character.unicodeScalars.first == Unicode.Scalar.terminalImagePlaceholder
            cells.append(isPicture ? " " : character)
            for _ in 1..<width { cells.append(nil) }
            return true
        }
        return cells
    }

    /// Whether the cell at `point`, a cell of the screen, of the last frame
    /// shows text: a character that is not a blank, and not one of the
    /// box-drawing characters a border or a rule is drawn with. A press there
    /// on a list row is the text's.
    func isText(at point: Point) -> Bool {
        let page = onPage(point)
        let toast = toast(at: page)
        let point = toast?.onSurface(page) ?? page
        let lines = toast?.lines ?? frameLines
        guard point.y >= 0, point.y < lines.count, point.x >= 0 else { return false }
        let cells = Self.cells(of: lines[point.y])
        guard point.x < cells.count else { return false }
        var column = point.x
        // A wide character's second cell is the character's.
        while column > 0, cells[column] == nil { column -= 1 }
        guard let character = cells[column], !character.isWhitespace else { return false }
        let scalar = character.unicodeScalars.first?.value ?? 0
        return !(0x2500...0x259F).contains(scalar)
    }

    /// The columns `selection` covers on row `row`, snapped outwards to whole
    /// wide characters, or `nil` for a row it does not reach.
    package static func columns(of selection: Selection, onRow row: Int, cells: [Character?]) -> Range<Int>? {
        let (start, end) = ends(of: selection, cells: { _ in cells })
        let clip = selection.clip
        guard row >= start.y, row <= end.y else { return nil }
        let clipEnd = clip.x + clip.width
        var range: Range<Int>
        switch selection.shape {
        case .rectangle:
            range = min(start.x, end.x)..<(max(start.x, end.x) + 1)
        case .stream:
            let left = row == start.y ? start.x : clip.x
            let right = row == end.y ? end.x + 1 : clipEnd
            range = left..<max(left, right)
        }
        range = max(range.lowerBound, clip.x)..<min(range.upperBound, clipEnd)
        // A wide character's second cell takes its first with it, and the
        // first takes the second.
        var lower = range.lowerBound
        while lower > 0, lower < cells.count, cells[lower] == nil { lower -= 1 }
        var upper = range.upperBound
        while upper < cells.count, upper > 0, cells[upper] == nil { upper += 1 }
        return lower < upper ? lower..<upper : nil
    }

    /// The selection's two ends in reading order — or, for a rectangle, its
    /// top and bottom rows — with its unit applied.
    package static func ends(of selection: Selection, cells: (Int) -> [Character?]) -> (Point, Point) {
        var (start, end) = (selection.anchor, selection.head)
        if selection.shape == .stream, (end.y, end.x) < (start.y, start.x) { swap(&start, &end) }
        if selection.shape == .rectangle, end.y < start.y { swap(&start.y, &end.y) }
        switch selection.unit {
        case .character:
            break
        case .row:
            start.x = selection.clip.x
            end.x = selection.clip.x + selection.clip.width - 1
        case .word:
            start.x = wordBounds(at: start.x, in: cells(start.y), clip: selection.clip).lowerBound
            end.x = wordBounds(at: end.x, in: cells(end.y), clip: selection.clip).upperBound - 1
        case .line:
            start.x = lineBounds(at: start.x, in: cells(start.y), clip: selection.clip).lowerBound
            end.x = lineBounds(at: end.x, in: cells(end.y), clip: selection.clip).upperBound - 1
        case .box:
            start = Point(x: selection.clip.x, y: selection.clip.y)
            end = Point(
                x: max(selection.clip.x, selection.clip.x + selection.clip.width - 1),
                y: max(selection.clip.y, selection.clip.y + selection.clip.height - 1))
        }
        return (start, end)
    }

    /// The line of text around `column` in its context — what a triple-click
    /// selects: the run between the nearest walls either side (a box's border,
    /// a divider, a block element) or gaps of three blanks or more, which part
    /// a page's columns, trimmed of the blanks at its ends. A click on a wall
    /// or a blank between runs takes the clip's whole row, as a quadruple-click
    /// does.
    ///
    /// On a contact card, `│  Ada Lovelace     │`, a line is `Ada Lovelace`:
    /// not the card's padding, and not its walls.
    static func lineBounds(at column: Int, in cells: [Character?], clip: Rect) -> Range<Int> {
        let lower = clip.x
        let upper = min(clip.x + clip.width, cells.count)
        let row = lower..<max(lower, upper)
        guard column >= lower, column < upper else { return row }
        func character(_ index: Int) -> Character? {
            // A wide character's second cell is the character's.
            var index = index
            while index > lower, cells[index] == nil { index -= 1 }
            return cells[index]
        }
        func isWall(_ index: Int) -> Bool {
            guard let scalar = character(index)?.unicodeScalars.first else { return false }
            return (0x2500...0x259F).contains(scalar.value)
        }
        func isBlank(_ index: Int) -> Bool { character(index)?.isWhitespace ?? true }
        /// Whether `index` starts a gap of three blanks or more running `step`
        /// away from the click.
        func isGap(_ index: Int, step: Int) -> Bool {
            (0..<3).allSatisfy { offset in
                let cell = index + offset * step
                return cell >= lower && cell < upper && isBlank(cell)
            }
        }
        guard !isWall(column), !isBlank(column) else { return row }
        var start = column
        while start > lower, !isWall(start - 1), !isGap(start - 1, step: -1) { start -= 1 }
        var end = column + 1
        while end < upper, !isWall(end), !isGap(end, step: 1) { end += 1 }
        while start < end, isBlank(start) { start += 1 }
        while end > start, isBlank(end - 1) { end -= 1 }
        return start..<end
    }

    /// The run of cells around `column` of one kind — a word, the blanks
    /// between words, or a run of other marks — within the clip: what a
    /// double-click selects. On a web address, the address
    /// (``urlBounds(at:in:clip:)``).
    static func wordBounds(at column: Int, in cells: [Character?], clip: Rect) -> Range<Int> {
        let lower = clip.x
        let upper = min(clip.x + clip.width, cells.count)
        guard column >= lower, column < upper else { return column..<(column + 1) }
        if let address = urlBounds(at: column, in: cells, clip: clip) { return address }
        func kind(_ index: Int) -> WordBoundary.Kind {
            // A wide character's second cell is the character's.
            var index = index
            while index > lower, cells[index] == nil { index -= 1 }
            guard let character = cells[index] else { return .mark }
            return WordBoundary.kind(of: character)
        }
        let wanted = kind(column)
        var start = column
        while start > lower, kind(start - 1) == wanted { start -= 1 }
        var end = column + 1
        while end < upper, kind(end) == wanted { end += 1 }
        return start..<end
    }

    /// The text `selection` covers in `lines`: wide characters once, each
    /// row's trailing blanks dropped, rows joined with line breaks.
    package static func text(of selection: Selection, in lines: [String]) -> String {
        var cache: [Int: [Character?]] = [:]
        return text(of: selection) { row in
            if let cached = cache[row] { return cached }
            let cells = row >= 0 && row < lines.count ? Self.cells(of: lines[row]) : []
            cache[row] = cells
            return cells
        }
    }

    /// The text `selection` covers, reading each row's cells through `cellsOf`
    /// so callers can share a single per-frame row cache with the highlight.
    package static func text(of selection: Selection, cells cellsOf: (Int) -> [Character?]) -> String {
        let (start, end) = ends(of: selection, cells: cellsOf)
        var rows: [String] = []
        for row in start.y...max(start.y, end.y) {
            var resolved = selection
            (resolved.anchor, resolved.head) = (start, end)
            resolved.unit = .character
            let cells = cellsOf(row)
            guard let columns = Self.columns(of: resolved, onRow: row, cells: cells) else { continue }
            var text = ""
            for column in columns where column < cells.count {
                if let character = cells[column] { text.append(character) }
            }
            while text.last == " " { text.removeLast() }
            rows.append(text)
        }
        return rows.joined(separator: "\n")
    }
}

// MARK: - Field text layout

// Field text's selection look, shared with the text inputs (``FieldTextLayout``).
// The conformance is a block of its own so that it stays with the type and the
// protocol, while the drawing that uses it is in ScreenSelection+Frame.swift,
// planned for another module (the module split's owns-neither rule: a
// conformance in a module that owns neither its type nor its protocol fails at
// run time).
extension ScreenSelection: FieldTextLayout {}
